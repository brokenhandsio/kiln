import Testing
@testable import Kiln

@Suite("Markdown rendering")
struct MarkdownTests {
    let renderer = MarkdownRenderer()

    @Test("Images render with alt and are lazy-loaded")
    func imageLazyLoading() {
        let result = renderer.render("![A diagram](/img/diagram.png)")
        #expect(result.html.contains("<img"))
        #expect(result.html.contains("src=\"/img/diagram.png\""))
        #expect(result.html.contains("alt=\"A diagram\""))
        #expect(result.html.contains("loading=\"lazy\""))
        #expect(result.html.contains("decoding=\"async\""))
    }

    @Test("Admonitions render with kind and title")
    func admonitionWithTitle() {
        let result = renderer.render("""
        !!! tip "Heads up"
            Body text here.
        """)
        #expect(result.html.contains("<div class=\"admonition tip\">"))
        #expect(result.html.contains("<p class=\"admonition-title\">Heads up</p>"))
        #expect(result.html.contains("Body text here."))
    }

    @Test("Admonitions without a title use the capitalised kind")
    func admonitionDefaultTitle() {
        let result = renderer.render("""
        !!! warning
            Careful!
        """)
        #expect(result.html.contains("<div class=\"admonition warning\">"))
        #expect(result.html.contains("<p class=\"admonition-title\">Warning</p>"))
    }

    @Test("Collapsible admonitions render as details/summary")
    func collapsibleAdmonition() {
        let result = renderer.render("""
        ???+ info "More"
            Hidden detail.
        """)
        #expect(result.html.contains("<details class=\"admonition info\" open>"))
        #expect(result.html.contains("<summary class=\"admonition-title\">More</summary>"))
    }

    @Test("Headings from Markdown get slugged ids, permalinks and a table of contents")
    func headingsAndTOC() {
        let result = renderer.render("""
        # Title

        ## First Section

        ### Nested

        ## Second Section
        """)
        #expect(result.html.contains("<h2 id=\"first-section\">"))
        #expect(result.html.contains("class=\"headerlink\""))
        #expect(result.firstHeading == "Title")

        // toc covers levels 2...3 by default: two top-level entries, one nested.
        #expect(result.tableOfContents.count == 2)
        #expect(result.tableOfContents.first?.id == "first-section")
        #expect(result.tableOfContents.first?.children.first?.title == "Nested")
    }

    @Test("Headings from HTML get slugged ids, permalinks and a table of contents")
    func headingsAndTOCFromHTMLBlock() {
        let result = renderer.render("""
        <header>
            <h1>Main title</h1>
            <p>subtitle</p>
        </header>
        <section>
            <h2 id="double-quoted-id" class="some-class">Some <strong>big</strong> section</h2>
            <section>
                <h3 test>Some sub-section</h3>
                <p>Some content</p>
            </section>
        </section>
        <section>
            <h2 id='single-quoted-id' class="some-class">Single-quoted ID section</h2>
            <section>
                <h3 id=unquoted-id>Sub-section with unquoted id</h3>
                <p>Some content</p>
            </section>
        </section>
        <section>
            <h2>Another <strong>big</strong> section</h2>
            <section>
                <h3 test>Another sub-section</h3>
                <p>Another paragraph</p>
            </section>
        </section>
        """)
        #expect(result.html.contains("<h1 id=\"main-title\">Main title<a class=\"headerlink\" href=\"#main-title\" title=\"Permanent link\">#</a></h1>"))
        #expect(result.html.contains("<h2 id=\"double-quoted-id\" class=\"some-class\">Some <strong>big</strong> section<a class=\"headerlink\" href=\"#double-quoted-id\" title=\"Permanent link\">#</a></h2>"))
        #expect(result.html.contains("<h3 test id=\"some-sub-section\">Some sub-section<a class=\"headerlink\" href=\"#some-sub-section\" title=\"Permanent link\">#</a></h3>"))
        #expect(result.html.contains("<h2 id='single-quoted-id' class=\"some-class\">Single-quoted ID section<a class=\"headerlink\" href=\"#single-quoted-id\" title=\"Permanent link\">#</a></h2>"))
        #expect(result.html.contains("<h3 id=unquoted-id>Sub-section with unquoted id<a class=\"headerlink\" href=\"#unquoted-id\" title=\"Permanent link\">#</a></h3>"))
        #expect(result.html.contains("<h2 id=\"another-big-section\">Another <strong>big</strong> section<a class=\"headerlink\" href=\"#another-big-section\" title=\"Permanent link\">#</a></h2>"))
        #expect(result.html.contains("<h3 test id=\"another-sub-section\">Another sub-section<a class=\"headerlink\" href=\"#another-sub-section\" title=\"Permanent link\">#</a></h3>"))

        // toc covers levels 2...3 by default: two top-level entries, two nested.
        #expect(result.tableOfContents.count == 3)
        #expect(result.tableOfContents.first?.id == "double-quoted-id")
        #expect(result.tableOfContents.first?.children.first?.title == "Some sub-section")
        #expect(result.tableOfContents[1].id == "single-quoted-id")
        #expect(result.tableOfContents[1].children.first?.title == "Sub-section with unquoted id")
        #expect(result.tableOfContents.last?.id == "another-big-section")
        #expect(result.tableOfContents.last?.children.first?.title == "Another sub-section")
    }

    @Test("Tables render as HTML tables")
    func tables() {
        let result = renderer.render("""
        | A | B |
        | - | - |
        | 1 | 2 |
        """)
        #expect(result.html.contains("<table>"))
        #expect(result.html.contains("<th>A</th>"))
        #expect(result.html.contains("<td>1</td>"))
    }

    @Test("HTML special characters in text and code are escaped")
    func escaping() {
        // Note: `<tag>` in prose is valid CommonMark raw HTML, so we use
        // characters that are unambiguously text: `<` followed by a space, and
        // a bare ampersand.
        let result = renderer.render("A `<tag>` and a comparison a < b and x & y.")
        #expect(result.html.contains("<code>&lt;tag&gt;</code>"))
        #expect(result.html.contains("a &lt; b"))
        #expect(result.html.contains("x &amp; y"))
    }

    @Test("Code blocks carry a language class")
    func codeBlockLanguage() {
        let result = renderer.render("""
        ```swift
        let x = 1
        ```
        """)
        #expect(result.html.contains("<code class=\"language-swift\">"))
    }

    @Test("Tight list items are not wrapped in paragraphs")
    func tightList() {
        let result = renderer.render("""
        - One
        - Two
        """)
        #expect(result.html.contains("<li>One</li>"))
        #expect(result.html.contains("<li>Two</li>"))
        #expect(!result.html.contains("<li><p>"))
    }

    @Test("A blank line between items makes a list loose")
    func looseListBlankLine() {
        let result = renderer.render("""
        1. One

        2. Two
        """)
        #expect(result.html.contains("<li><p>One</p>"))
        #expect(result.html.contains("<li><p>Two</p>"))
    }

    @Test("An item with several blocks makes the whole list loose")
    func looseListMultipleBlocks() {
        let result = renderer.render("""
        - One

          More about one.
        - Two
        """)
        #expect(result.html.contains("<li><p>One</p>"))
        #expect(result.html.contains("<p>More about one.</p>"))
        #expect(result.html.contains("<li><p>Two</p>"))
    }

    @Test("A tight list nested in a loose one stays tight")
    func nestedTightInLoose() {
        let result = renderer.render("""
        - Outer one

        - Outer two
          - Inner a
          - Inner b
        """)
        #expect(result.html.contains("<li><p>Outer one</p>"))
        #expect(result.html.contains("<li>Inner a</li>"))
        #expect(result.html.contains("<li>Inner b</li>"))
    }

    @Test("An item holding a nested list, with no blank line, stays tight")
    func nestedListKeepsTight() {
        let result = renderer.render("""
        - Outer
          - Inner
        - Next
        """)
        #expect(!result.html.contains("<p>"))
        #expect(result.html.contains("<li>Inner</li>"))
        #expect(result.html.contains("<li>Next</li>"))
    }

    @Test("A blank line inside a code block doesn't loosen the list")
    func codeBlockBlankLineKeepsTight() {
        let result = renderer.render("""
        - One
          ```
          a

          b
          ```
        - Two
        """)
        #expect(!result.html.contains("<li><p>"))
        #expect(result.html.contains("<li>Two</li>"))
    }
}

@Suite("Slugger")
struct SluggerTests {
    @Test("Produces GitHub-style slugs")
    func basic() {
        let slugger = Slugger()
        #expect(slugger.slug(for: "Hello, World!") == "hello-world")
    }

    @Test("Disambiguates repeated headings")
    func unique() {
        let slugger = Slugger()
        #expect(slugger.slug(for: "Overview") == "overview")
        #expect(slugger.slug(for: "Overview") == "overview-1")
        #expect(slugger.slug(for: "Overview") == "overview-2")
    }
}
