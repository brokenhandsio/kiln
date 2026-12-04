import Markdown
import RegexBuilder

/// HTML escaping helpers shared by the renderer.
enum HTMLEscaping {
    /// Escape text appearing in element content.
    static func text(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.count)
        for character in string {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            default: result.append(character)
            }
        }
        return result
    }

    /// Escape a value appearing inside a double-quoted attribute.
    static func attribute(_ string: String) -> String {
        text(string).replacing("\"", with: "&quot;")
    }
}

/// A `MarkupWalker` that renders a parsed markdown tree to HTML.
///
/// It extends what `swift-markdown`'s built-in `HTMLFormatter` does in two ways
/// Kiln needs: it escapes text/code content, and it adds slugged `id`s plus
/// optional permalink anchors to headings while collecting them for the table
/// of contents.
struct HTMLRenderer: MarkupWalker {
    private(set) var result = ""
    private(set) var headings: [TOCEntry] = []
    /// Raw `<a>` destinations encountered (before link rewriting), for link checking.
    private(set) var links: [String] = []
    /// Raw `<img>` sources encountered (before rewriting), for link checking.
    private(set) var images: [String] = []

    private let slugger: Slugger
    private let toc: TableOfContentsOptions
    private let linkResolver: LinkResolver?

    private var inTableHead = false
    private var tableColumnAlignments: [Table.ColumnAlignment?]? = nil
    private var currentTableColumn = 0

    init(slugger: Slugger, tocOptions: TableOfContentsOptions, linkResolver: LinkResolver? = nil) {
        self.slugger = slugger
        self.toc = tocOptions
        self.linkResolver = linkResolver
    }

    /// Rewrite a relative link/asset destination via the resolver, if present.
    private func resolved(_ destination: String) -> String {
        linkResolver?.resolve(destination) ?? destination
    }

    // MARK: Block elements

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        result += "<blockquote>\n"
        descendInto(blockQuote)
        result += "</blockquote>\n"
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        let languageAttr: String
        if let language = codeBlock.language, !language.isEmpty {
            languageAttr = " class=\"language-\(HTMLEscaping.attribute(language))\""
        } else {
            languageAttr = ""
        }
        result += "<pre><code\(languageAttr)>\(HTMLEscaping.text(codeBlock.code))</code></pre>\n"
    }

    mutating func visitHeading(_ heading: Heading) {
        let title = heading.plainText
        let id = slugger.slug(for: title)
        headings.append(TOCEntry(level: heading.level, id: id, title: title))

        result += "<h\(heading.level) id=\"\(HTMLEscaping.attribute(id))\">"
        descendInto(heading)
        if toc.permalink {
            result += "<a class=\"headerlink\" href=\"#\(HTMLEscaping.attribute(id))\" title=\"Permanent link\">\(HTMLEscaping.text(toc.permalinkSymbol))</a>"
        }
        result += "</h\(heading.level)>\n"
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) {
        result += "<hr />\n"
    }

    private let htmlHeadingRegex = {
        let level = Reference(Substring.self)

        return Regex {
            "<h"
            Capture(CharacterClass.anyOf("123456"), as: level)
            Capture { ZeroOrMore(.any, .reluctant) }
            ">"
            Capture { ZeroOrMore(.any, .reluctant) }
            "</h"
            level
            ">"
        }
    }()

    private let htmlTagRegex = /<[^>]+>/
    private let htmlIdAttributeRegex = /(?:^|\s)id\s*=\s*["']?([^"'\s>]+)["']?/

    mutating func processHTMLForTOCEntries(_ html: String) -> String {
        html.replacing(htmlHeadingRegex) { (match: Regex<(Substring, Substring, Substring, Substring)>.Match) -> String in
            let headingLevel = String(match.output.1)

            guard let headingLevel = Int(headingLevel) else {
                return String(match.output.0)
            }

            let rawAttributes = String(match.output.2)
            let rawContent = String(match.output.3)
            
            // Removes potential child HTML tags from heading
            let headingTitle = rawContent.replacing(htmlTagRegex, with: "")
            
            var newAttributes = rawAttributes
            
            var id: String

            // If an ID is defined by the user, we should use it. Otherwise, we must generate one.
            if let idMatch = rawAttributes.firstMatch(of: htmlIdAttributeRegex) {
                id = String(idMatch.output.1)
            } else {
                id = slugger.slug(for: headingTitle)
                
                newAttributes += " id=\"\(HTMLEscaping.attribute(id))\""
            }

            headings.append(TOCEntry(level: headingLevel, id: id, title: headingTitle))            
            
            // Re-build heading tag with its id attribute
            var headingResult = "<h\(headingLevel)\(newAttributes)>"
            headingResult += rawContent
            if toc.permalink {
                headingResult += "<a class=\"headerlink\" href=\"#\(HTMLEscaping.attribute(id))\" title=\"Permanent link\">\(HTMLEscaping.text(toc.permalinkSymbol))</a>"
            }
            headingResult += "</h\(headingLevel)>\n"

            return headingResult
        }
    }

    mutating func visitInlineHTML(_ inlineHTML: InlineHTML) {
        let updatedHTML = processHTMLForTOCEntries(inlineHTML.rawHTML)

        result += updatedHTML
    }
    
    mutating func visitHTMLBlock(_ html: HTMLBlock) {
        let updatedHTML = processHTMLForTOCEntries(html.rawHTML)

        result += updatedHTML
        if !updatedHTML.hasSuffix("\n") { result += "\n" }
    }

    /// Whether the list currently being rendered is *loose*.
    ///
    /// CommonMark wraps a list item's text in `<p>` only for a loose list: one
    /// whose items are separated by a blank line, or with an item whose direct
    /// children are. swift-markdown doesn't keep cmark's tight flag, so it is
    /// recovered here from source ranges.
    private var inLooseList = false

    private static func isLoose(_ list: any ListItemContainer) -> Bool {
        let items = Array(list.listItems)
        if zip(items, items.dropFirst()).contains(where: isBlankLineBetween) { return true }
        return items.contains { item in
            let children = Array(item.children)
            return zip(children, children.dropFirst()).contains(where: isBlankLineBetween)
        }
    }

    private static func isBlankLineBetween(_ first: any Markup, _ second: any Markup) -> Bool {
        guard let end = lastContentLine(of: first), let start = second.range?.lowerBound.line else { return false }
        return start > end + 1
    }

    /// The last line holding content in `markup`. A container's range runs on
    /// over any blank lines that follow it (ending at column 1 of the next line),
    /// so this measures its leaf blocks instead.
    private static func lastContentLine(of markup: any Markup) -> Int? {
        let blocks = markup.children.filter { $0 is any BlockMarkup }
        if !blocks.isEmpty {
            return blocks.compactMap(lastContentLine).max()
        }
        guard let end = markup.range?.upperBound else { return nil }
        return end.column == 1 ? end.line - 1 : end.line
    }

    mutating func visitListItem(_ listItem: ListItem) {
        result += "<li>"
        if let checkbox = listItem.checkbox {
            result += "<input type=\"checkbox\" disabled=\"\""
            if checkbox == .checked { result += " checked=\"\"" }
            result += " /> "
        }
        descendInto(listItem)
        result += "</li>\n"
    }

    mutating func visitOrderedList(_ orderedList: OrderedList) {
        let start = orderedList.startIndex != 1 ? " start=\"\(orderedList.startIndex)\"" : ""
        result += "<ol\(start)>\n"
        let enclosing = inLooseList
        inLooseList = Self.isLoose(orderedList)
        descendInto(orderedList)
        inLooseList = enclosing
        result += "</ol>\n"
    }

    mutating func visitUnorderedList(_ unorderedList: UnorderedList) {
        result += "<ul>\n"
        let enclosing = inLooseList
        inLooseList = Self.isLoose(unorderedList)
        descendInto(unorderedList)
        inLooseList = enclosing
        result += "</ul>\n"
    }

    mutating func visitParagraph(_ paragraph: Paragraph) {
        // A tight list item's text is emitted bare, as CommonMark requires.
        if paragraph.parent is ListItem, !inLooseList {
            descendInto(paragraph)
            return
        }
        result += "<p>"
        descendInto(paragraph)
        result += "</p>\n"
    }

    mutating func visitTable(_ table: Table) {
        result += "<table>\n"
        tableColumnAlignments = table.columnAlignments
        descendInto(table)
        tableColumnAlignments = nil
        result += "</table>\n"
    }

    mutating func visitTableHead(_ tableHead: Table.Head) {
        result += "<thead>\n<tr>\n"
        inTableHead = true
        currentTableColumn = 0
        descendInto(tableHead)
        inTableHead = false
        result += "</tr>\n</thead>\n"
    }

    mutating func visitTableBody(_ tableBody: Table.Body) {
        if !tableBody.isEmpty {
            result += "<tbody>\n"
            descendInto(tableBody)
            result += "</tbody>\n"
        }
    }

    mutating func visitTableRow(_ tableRow: Table.Row) {
        result += "<tr>\n"
        currentTableColumn = 0
        descendInto(tableRow)
        result += "</tr>\n"
    }

    mutating func visitTableCell(_ tableCell: Table.Cell) {
        guard let alignments = tableColumnAlignments, currentTableColumn < alignments.count else { return }
        guard tableCell.colspan > 0 && tableCell.rowspan > 0 else { return }

        let element = inTableHead ? "th" : "td"
        result += "<\(element)"
        if let alignment = alignments[currentTableColumn] {
            result += " align=\"\(alignment)\""
        }
        currentTableColumn += 1
        if tableCell.rowspan > 1 { result += " rowspan=\"\(tableCell.rowspan)\"" }
        if tableCell.colspan > 1 { result += " colspan=\"\(tableCell.colspan)\"" }
        result += ">"
        descendInto(tableCell)
        result += "</\(element)>\n"
    }

    // MARK: Inline elements

    private mutating func printInline(tag: String, _ content: any Markup) {
        result += "<\(tag)>"
        descendInto(content)
        result += "</\(tag)>"
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        result += "<code>\(HTMLEscaping.text(inlineCode.code))</code>"
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) { printInline(tag: "em", emphasis) }
    mutating func visitStrong(_ strong: Strong) { printInline(tag: "strong", strong) }
    mutating func visitStrikethrough(_ strikethrough: Strikethrough) { printInline(tag: "del", strikethrough) }

    mutating func visitImage(_ image: Image) {
        result += "<img"
        if let source = image.source, !source.isEmpty {
            images.append(source)
            result += " src=\"\(HTMLEscaping.attribute(resolved(source)))\""
        }
        let alt = image.plainText
        if !alt.isEmpty {
            result += " alt=\"\(HTMLEscaping.attribute(alt))\""
        }
        if let title = image.title, !title.isEmpty {
            result += " title=\"\(HTMLEscaping.attribute(title))\""
        }
        // Defer off-screen images and decode off the main thread, improving LCP
        // and not blocking rendering (a Core Web Vitals win).
        result += " loading=\"lazy\" decoding=\"async\" />"
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) { result += "<br />\n" }
    mutating func visitSoftBreak(_ softBreak: SoftBreak) { result += "\n" }

    mutating func visitLink(_ link: Link) {
        result += "<a"
        if let destination = link.destination {
            links.append(destination)
            result += " href=\"\(HTMLEscaping.attribute(resolved(destination)))\""
        }
        result += ">"
        descendInto(link)
        result += "</a>"
    }

    mutating func visitText(_ text: Text) {
        result += HTMLEscaping.text(text.string)
    }

    mutating func visitSymbolLink(_ symbolLink: SymbolLink) {
        if let destination = symbolLink.destination {
            result += "<code>\(HTMLEscaping.text(destination))</code>"
        }
    }
}
