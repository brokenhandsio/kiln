import Testing
import Foundation
@testable import Kiln

@Suite("End-to-end build")
struct BuildTests {
    /// Build the bundled fixture docs into a fresh temporary directory.
    func buildFixture(linkChecking: LinkChecking = .warn, basePath: String = "", indexFallbackPages: Bool = false, languages: [Language]? = nil) async throws -> URL {
        guard let fixtures = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            Issue.record("Could not locate the Fixtures resource")
            throw ContentError.contentDirectoryNotFound("Fixtures")
        }
        let contentDirectory = fixtures.appendingPathComponent("docs")
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("kiln-test-\(UUID().uuidString)")

        let site = KilnSite(
            name: "Fixture Docs",
            url: "https://fixture.example.com",
            basePath: basePath,
            description: "Fixture site description.",
            image: "assets/card.png",
            twitterSite: "@fixture",
            theme: .default(favicons: [
                .init(type: .ico, path: "assets/customFaviconName.ico"),
                .init(type: .ico),
                .init(type: .svg, path: "assets/customFaviconName.svg"),
                .init(type: .svg),
                .init(type: .png(.x16), path: "assets/customFaviconName16.png"),
                .init(type: .png(.x16)),
                .init(type: .png(.x32), path: "assets/customFaviconName32.png"),
                .init(type: .png(.x32)),
                .init(type: .png(.x180), path: "assets/customFaviconName180.png"),
                .init(type: .png(.x180)),
                .init(path: "assets/customFaviconName.unknown"),
            ]),
            carbonAds: .init(serve: "TESTSERVE", placement: "fixture"),
            languages: languages ?? [
                .init(.english, isDefault: true),
                .init(.german, navTranslations: ["Section": "Abschnitt"],
                      localisation: .init(searchPlaceholder: "Suchen", tableOfContentsTitle: "Auf dieser Seite",
                                          mainNavigation: "Hauptnavigation")),
            ],
            indexFallbackPages: indexFallbackPages
        ) {
            Page("Home", "index.md")
            Page("Landing", "landing.md")
            Section("Section") {
                Page("Page", "section/page.md")
            }
        }

        try await Kiln.build(site, contentDirectory: contentDirectory, outputDirectory: output, linkChecking: linkChecking)
        return output
    }

    func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    @Test("Generates the expected file layout")
    func fileLayout() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let expectedFiles = [
            "index.html",
            "section/page/index.html",
            "de/index.html",
            "de/section/page/index.html",
            "search/search_index.json",
            "de/search/search_index.json",
            "404.html",
            "de/404.html",
            "_kiln/css/theme.css",
            "sitemap.xml",
        ]
        for file in expectedFiles {
            let url = output.appendingPathComponent(file)
            #expect(FileManager.default.fileExists(atPath: url.path), "Missing \(file)")
        }
    }

    @Test("Default and translated pages contain the right content")
    func localisedContent() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let home = try read(output.appendingPathComponent("index.html"))
        #expect(home.contains("Welcome to the test fixture site."))
        #expect(home.contains("admonition tip"))

        let germanHome = try read(output.appendingPathComponent("de/index.html"))
        #expect(germanHome.contains("Willkommen auf der Test-Seite."))
        // Section title is translated in the German navigation.
        #expect(germanHome.contains("Abschnitt"))
    }

    @Test("Missing translations fall back to the default language with a banner")
    func fallback() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let germanPage = try read(output.appendingPathComponent("de/section/page/index.html"))
        // The page has no German translation, so English content is shown…
        #expect(germanPage.contains("This page has no German translation"))
        // …and the reader is told it's a fallback.
        #expect(germanPage.contains("kiln-fallback"))
        // By default a fallback page is noindex (duplicate/thin localised content).
        #expect(germanPage.contains("<meta name=\"robots\" content=\"noindex\">"))
        // The default-language original is always indexable.
        let englishPage = try read(output.appendingPathComponent("section/page/index.html"))
        #expect(!englishPage.contains("noindex"))
    }

    @Test("RTL languages set dir=rtl and wrap fallback content LTR")
    func rightToLeftDirection() async throws {
        let output = try await buildFixture(languages: [
            .init(.english, isDefault: true),
            .init(.arabic),
        ])
        defer { try? FileManager.default.removeItem(at: output) }

        // The default (English) shell is explicitly left-to-right.
        let englishHome = try read(output.appendingPathComponent("index.html"))
        #expect(englishHome.contains("<html lang=\"en\" dir=\"ltr\">"))

        // The Arabic shell is right-to-left…
        let arabicHome = try read(output.appendingPathComponent("ar/index.html"))
        #expect(arabicHome.contains("<html lang=\"ar\" dir=\"rtl\">"))
        // …but with no Arabic translation the English content is served in an
        // LTR subtree so it still reads naturally inside the RTL page.
        #expect(arabicHome.contains("kiln-fallback"))
        #expect(arabicHome.contains("<div class=\"kiln-fallback-content\" lang=\"en\" dir=\"ltr\">"))
    }

    @Test("indexFallbackPages opts fallback pages back into indexing")
    func indexFallbackPagesOverride() async throws {
        let output = try await buildFixture(indexFallbackPages: true)
        defer { try? FileManager.default.removeItem(at: output) }

        let germanPage = try read(output.appendingPathComponent("de/section/page/index.html"))
        // With the override, the fallback page is no longer noindex…
        #expect(!germanPage.contains("noindex"))
        // …but it is still a self-canonical, real URL (so it can be indexed).
        #expect(germanPage.contains("<link rel=\"canonical\" href=\"https://fixture.example.com/de/section/page/\">"))
    }

    @Test("Per-page front matter can hide the sidebar and TOC rails")
    func chromeFlags() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        // A normal page shows both chrome rails (default-on ⇒ docs unchanged).
        let home = try read(output.appendingPathComponent("index.html"))
        #expect(home.contains("class=\"kiln-sidebar\""))
        #expect(home.contains("<aside class=\"kiln-toc\">"))
        #expect(!home.contains("kiln-no-sidebar"))
        #expect(!home.contains("kiln-no-toc"))

        // The landing page sets `sidebar: false` / `toc: false`: both asides are
        // gone and the layout reflows to full width.
        let landing = try read(output.appendingPathComponent("landing/index.html"))
        #expect(!landing.contains("class=\"kiln-sidebar\""))
        #expect(!landing.contains("<aside class=\"kiln-toc\">"))
        #expect(landing.contains("kiln-no-sidebar"))
        #expect(landing.contains("kiln-no-toc"))
    }

    @Test("Pages include SEO and social-card meta tags")
    func seoMetaTags() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let home = try read(output.appendingPathComponent("index.html"))
        // Canonical + description (falls back to the site description).
        #expect(home.contains("<link rel=\"canonical\" href=\"https://fixture.example.com/\">"))
        #expect(home.contains("<meta name=\"description\" content=\"Fixture site description.\">"))
        // Open Graph.
        #expect(home.contains("<meta property=\"og:type\" content=\"website\">"))
        #expect(home.contains("<meta property=\"og:title\" content=\"Fixture Docs\">"))
        #expect(home.contains("<meta property=\"og:url\" content=\"https://fixture.example.com/\">"))
        #expect(home.contains("<meta property=\"og:image\" content=\"https://fixture.example.com/assets/card.png\">"))
        // Twitter card.
        #expect(home.contains("<meta name=\"twitter:card\" content=\"summary_large_image\">"))
        #expect(home.contains("<meta name=\"twitter:site\" content=\"@fixture\">"))

        // Per-page front matter overrides the description and image.
        let page = try read(output.appendingPathComponent("section/page/index.html"))
        #expect(page.contains("<meta name=\"description\" content=\"A page with its own social preview image.\">"))
        #expect(page.contains("<meta property=\"og:image\" content=\"https://fixture.example.com/assets/page-card.png\">"))
        #expect(page.contains("<meta property=\"og:type\" content=\"article\">"))
    }

    @Test("Intra-doc .md links are rewritten to pretty, locale-aware URLs")
    func linkRewriting() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let page = try read(output.appendingPathComponent("section/page/index.html"))
        #expect(page.contains("href=\"/\""))                       // ../index.md → /
        #expect(page.contains("href=\"/#section-one\""))           // ../index.md#section-one

        // The German build of the same (fallback) page points at German URLs.
        let germanPage = try read(output.appendingPathComponent("de/section/page/index.html"))
        #expect(germanPage.contains("href=\"/de/\""))
    }

    @Test("UI strings are localised per language, falling back to English")
    func localisedStrings() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        // German page uses the provided overrides…
        let germanHome = try read(output.appendingPathComponent("de/index.html"))
        #expect(germanHome.contains("placeholder=\"Suchen\""))
        #expect(germanHome.contains("Auf dieser Seite") || !germanHome.contains("kiln-toc-title"))
        // …and unset strings fall back to English.
        #expect(germanHome.contains("data-no-results=\"No results found\""))

        // English page uses the built-in defaults.
        let englishHome = try read(output.appendingPathComponent("index.html"))
        #expect(englishHome.contains("placeholder=\"Search\""))

        // Landmark aria-labels are localised too, falling back to English when unset.
        #expect(germanHome.contains("aria-label=\"Hauptnavigation\""))
        #expect(!germanHome.contains("aria-label=\"Main navigation\""))
        #expect(germanHome.contains("aria-label=\"Previous and Next pages navigation\""))
        #expect(englishHome.contains("aria-label=\"Main navigation\""))

        // Search exposes the accessible combobox/listbox wiring and a live-region
        // result count (falling back to English when unset).
        #expect(englishHome.contains("role=\"combobox\""))
        #expect(englishHome.contains("aria-controls=\"kiln-search-results\""))
        #expect(englishHome.contains("id=\"kiln-search-results\" role=\"listbox\""))
        #expect(englishHome.contains("id=\"kiln-search-status\""))
        #expect(englishHome.contains("data-results-count=\"{count} results available\""))
        #expect(englishHome.contains("data-prompt=\"Enter your search…\""))
    }

    @Test("Carbon ads slot is emitted when configured")
    func carbonAds() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }
        let home = try read(output.appendingPathComponent("index.html"))
        #expect(home.contains("id=\"kiln-carbon\""))
        #expect(home.contains("data-serve=\"TESTSERVE\""))
        #expect(home.contains("data-placement=\"fixture\""))
    }

    @Test("Strict link checking passes — the fixture's internal links are all valid")
    func strictLinkCheckingPasses() async throws {
        let output = try await buildFixture(linkChecking: .error)
        try? FileManager.default.removeItem(at: output)
        // Reaching here without throwing means no broken internal links were found.
    }

    @Test("Generates AI/agent-friendly output (llms.txt, llms-full.txt, raw markdown)")
    func aiOutputs() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        // llms.txt index.
        let llms = try read(output.appendingPathComponent("llms.txt"))
        #expect(llms.hasPrefix("# Fixture Docs\n"))
        #expect(llms.contains("> Fixture site description."))
        #expect(llms.contains("- [Home](https://fixture.example.com/index.md)"))
        #expect(llms.contains("## Section"))
        #expect(llms.contains("https://fixture.example.com/section/page/index.md"))

        // Full corpus contains the page bodies.
        let full = try read(output.appendingPathComponent("llms-full.txt"))
        #expect(full.contains("Welcome to the test fixture site."))
        #expect(full.contains("This page has no German translation"))

        // Per-page raw markdown next to the HTML (default + localised).
        #expect(try read(output.appendingPathComponent("index.md")).contains("# Home"))
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("section/page/index.md").path))
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("de/index.md").path))

        // Each HTML page advertises its markdown alternate.
        let home = try read(output.appendingPathComponent("index.html"))
        #expect(home.contains("<link rel=\"alternate\" type=\"text/markdown\" href=\"/index.md\">"))

        // Best-effort translation discovery: the root index links other languages'
        // llms.txt under a "Translations" heading, and each language has its own.
        #expect(llms.contains("## Translations"))
        #expect(llms.contains("https://fixture.example.com/de/llms.txt"))
        let germanLLMS = try read(output.appendingPathComponent("de/llms.txt"))
        #expect(germanLLMS.contains("## Translations"))
        #expect(germanLLMS.contains("https://fixture.example.com/llms.txt"))  // links back to default
        #expect(germanLLMS.contains("/de/section/page/index.md"))             // localised page links
        // Only the default language gets the full corpus (avoids N× duplication).
        #expect(!FileManager.default.fileExists(atPath: output.appendingPathComponent("de/llms-full.txt").path))
    }

    @Test("robots.txt points at the sitemap")
    func robots() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }
        let robots = try read(output.appendingPathComponent("robots.txt"))
        #expect(robots.contains("Sitemap: https://fixture.example.com/sitemap.xml"))
    }

    @Test("Unversioned sites emit no versioning artifacts (backward compatible)")
    func unversioned() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        #expect(!FileManager.default.fileExists(atPath: output.appendingPathComponent("versions.json").path))
        let home = try read(output.appendingPathComponent("index.html"))
        #expect(home.contains("window.kilnVersionBase = \"\""))
        #expect(!home.contains("kiln-version-switcher"))
        #expect(!home.contains("kiln-version-notice"))
        #expect(!home.contains("noindex"))
    }

    @Test("A configured base path prefixes every root-relative link")
    func basePath() async throws {
        let output = try await buildFixture(basePath: "/docs")
        defer { try? FileManager.default.removeItem(at: output) }

        // On-disk layout is unchanged — the base path is a serving prefix, so the
        // output is deployed into the subdirectory, not nested under one.
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("index.html").path))
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("_kiln/css/theme.css").path))

        let home = try read(output.appendingPathComponent("index.html"))
        // Theme assets, search index, and version base all carry the prefix.
        #expect(home.contains("href=\"/docs/_kiln/css/theme.css\""))
        #expect(home.contains("src=\"/docs/_kiln/js/theme.js\""))
        #expect(home.contains("window.kilnSearchIndex = \"/docs/search/search_index.json\""))
        #expect(home.contains("window.kilnVersionBase = \"/docs\""))
        // The logo home link and a nav link into a page.
        #expect(home.contains("href=\"/docs/\""))
        #expect(home.contains("href=\"/docs/section/page/\""))
        // No stray root-absolute theme/asset links leaked through.
        #expect(!home.contains("href=\"/_kiln/"))
        #expect(!home.contains("src=\"/_kiln/"))

        // Canonical/sitemap absolute URLs combine the host with the base path.
        #expect(home.contains("<link rel=\"canonical\" href=\"https://fixture.example.com/docs/\">"))
        let sitemap = try read(output.appendingPathComponent("sitemap.xml"))
        #expect(sitemap.contains("<loc>https://fixture.example.com/docs/</loc>"))
        #expect(sitemap.contains("<loc>https://fixture.example.com/docs/section/page/</loc>"))

        // The 404 page (served from any depth) also points back into the subpath.
        let notFound = try read(output.appendingPathComponent("404.html"))
        #expect(notFound.contains("href=\"/docs/_kiln/css/theme.css\""))
        #expect(notFound.contains("href=\"/docs/\""))
    }

    @Test("Search index lists pages")
    func searchIndex() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let data = try Data(contentsOf: output.appendingPathComponent("search/search_index.json"))
        let index = try JSONDecoder().decode(SearchIndex.self, from: data)
        // The fixture nav has three pages: Home, Landing, and Section › Page.
        #expect(index.docs.count == 3)
        #expect(index.docs.contains { $0.title == "Home" })
    }

    @Test("Pages include favicons")
    func favicons() async throws {
        let output = try await buildFixture()
        defer { try? FileManager.default.removeItem(at: output) }

        let home = try read(output.appendingPathComponent("index.html"))
        // SVG.
        #expect(home.contains("<link rel=\"icon\" sizes=\"any\" type=\"image/svg+xml\" href=\"/assets/favicon.svg\">"))
        #expect(home.contains("<link rel=\"icon\" sizes=\"any\" type=\"image/svg+xml\" href=\"/assets/customFaviconName.svg\">"))
        // ICO.
        #expect(home.contains("<link rel=\"icon\" sizes=\"any\" href=\"/assets/favicon.ico\">"))
        #expect(home.contains("<link rel=\"icon\" sizes=\"any\" href=\"/assets/customFaviconName.ico\">"))
        // PNG 16
        #expect(home.contains("<link rel=\"icon\" sizes=\"16x16\" type=\"image/png\" href=\"/assets/favicon-16.png\">"))
        #expect(home.contains("<link rel=\"icon\" sizes=\"16x16\" type=\"image/png\" href=\"/assets/customFaviconName16.png\">"))
        // PNG 32
        #expect(home.contains("<link rel=\"icon\" sizes=\"32x32\" type=\"image/png\" href=\"/assets/favicon-32.png\">"))
        #expect(home.contains("<link rel=\"icon\" sizes=\"32x32\" type=\"image/png\" href=\"/assets/customFaviconName32.png\">"))
        // PNG 180
        #expect(home.contains("<link rel=\"apple-touch-icon\" sizes=\"180x180\" href=\"/assets/favicon-180.png\">"))
        #expect(home.contains("<link rel=\"apple-touch-icon\" sizes=\"180x180\" href=\"/assets/customFaviconName180.png\">"))
        // Unknown type
        #expect(home.contains("<link rel=\"icon\" href=\"/assets/customFaviconName.unknown\">"))
    }

    @Test("extraCSS files are folded into theme.css instead of copied as separate files")
    func extraCssMergedIntoTheme() async throws {
        let fileManager = FileManager.default
        let content = fileManager.temporaryDirectory
            .appendingPathComponent("kiln-extra-css-content-\(UUID().uuidString)")
        let output = fileManager.temporaryDirectory
            .appendingPathComponent("kiln-extra-css-output-\(UUID().uuidString)")
        defer {
            try? fileManager.removeItem(at: content)
            try? fileManager.removeItem(at: output)
        }

        try fileManager.createDirectory(
            at: content.appendingPathComponent("assets"),
            withIntermediateDirectories: true
        )
        
        try "body { --kiln-test: folded; }".write(
            to: content.appendingPathComponent("assets/custom.css"),
            atomically: true, encoding: .utf8
        )
        
        try "# Home\n".write(
            to: content.appendingPathComponent("index.md"),
            atomically: true, encoding: .utf8
        )

        let site = KilnSite(
            name: "Extra CSS",
            url: "https://fixture.example.com",
            extraCSS: ["assets/custom.css"]
        ) {
            Page("Home", "index.md")
        }

        try await Kiln.build(
            site,
            contentDirectory: content,
            outputDirectory: output
        )

        // The extra CSS contents land in the merged theme stylesheet…
        let themeCSS = try read(output.appendingPathComponent("_kiln/css/theme.css"))
        #expect(themeCSS.contains("--kiln-test: folded"))
        // …and never reach the output as their own file or as a link tag.
        #expect(!fileManager.fileExists(atPath: output.appendingPathComponent("assets/custom.css").path))
        let home = try read(output.appendingPathComponent("index.html"))
        #expect(!home.contains("assets/custom.css"))
    }
}
