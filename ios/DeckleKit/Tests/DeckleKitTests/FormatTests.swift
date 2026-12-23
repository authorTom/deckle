import XCTest
@testable import DeckleKit

final class FormatTests: XCTestCase {
    @MainActor func testPlainWordsForSearchResults() {
        XCTAssertEqual(Library.plain("## Next\n- [ ] Read [[Folder/Quotes.xlsx|the quotes]] and **decide**"), "Next\nRead the quotes and decide")
        XCTAssertEqual(Library.plain("See ![Net cost](Net%20cost.png) or [site](https://a.b/c"), "See Net cost or site")
        XCTAssertEqual(Library.plain("cut off ![Net cost"), "cut off Net cost")
    }

    // MARK: Merging

    /// The same cases the web app's merge is tested against.
    func testMergesRecordsAsTheWebAppDoes() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "merge", withExtension: "json", subdirectory: "Fixtures"))
        for c in try XCTUnwrap(JSONValue.parse(Data(contentsOf: url))?.array) {
            XCTAssertEqual(Merge.json(base: c["base"], mine: c["mine"], theirs: c["theirs"]), c["expected"], c["name"]?.string ?? "")
        }
    }

    func testMergesNoteText() {
        let base = "# Plan\n\none\ntwo\nthree\n"
        XCTAssertEqual(Merge.text(base: base, mine: "# Plan\n\nONE\ntwo\nthree\n", theirs: "# Plan\n\none\ntwo\nthree\nfour\n"),
                       "# Plan\n\nONE\ntwo\nthree\nfour\n")
        XCTAssertEqual(Merge.text(base: "a\nb\nc", mine: "a\nc", theirs: "a\nb\nc\nd"), "a\nc\nd")
        // Added in the same place: both kept.
        XCTAssertEqual(Merge.text(base: "a\n", mine: "a\nmine\n", theirs: "a\ntheirs\n"), "a\ntheirs\nmine\n")
        // The same line changed two ways: someone has to choose.
        XCTAssertNil(Merge.text(base: "a\nb\nc", mine: "a\nB\nc", theirs: "a\nbee\nc"))
        XCTAssertNil(Merge.text(base: "a\nb\nc", mine: "a\nc", theirs: "a\nbee\nc"))
        XCTAssertEqual(Merge.text(base: "a\nb", mine: "a\nB", theirs: "a\nB"), "a\nB")
    }

    func testComparesVersions() {
        XCTAssertEqual(DiffLine.compare("a\nb\nc", "a\nx\nc\nd").map { "\($0.kind) \($0.text)" },
                       ["same a", "removed b", "added x", "same c", "added d"])
    }

    // MARK: Front matter

    func testReadsAndEditsFrontMatter() {
        let note = "---\ntitle: \"A: b\"\ntags: [x, 'y z']\nrefs:\n  - one\n  - two\n# comment\nnested:\n  deep: 1\n---\n\n# Hi\n"
        let fields = FrontMatter.fields(note)
        XCTAssertEqual(fields["title"], .text("A: b"))
        XCTAssertEqual(fields["tags"], .list(["x", "y z"]))
        XCTAssertEqual(fields["refs"], .list(["one", "two"]))
        XCTAssertEqual(FrontMatter.split(note).body, "\n# Hi\n")

        let edited = FrontMatter.setting([("refs", nil), ("tags", .list(["a, b"])), ("status", .text("done")), ("n", .number(2))], in: note)
        XCTAssertEqual(edited, "---\ntitle: \"A: b\"\ntags: [\"a, b\"]\n# comment\nnested:\n  deep: 1\nstatus: done\nn: 2\n---\n\n# Hi\n")
    }

    func testLeavesARuleAtTheTopAlone() {
        XCTAssertEqual(FrontMatter.split("---\n\nJust text\n\n---\nmore").block, "")
        XCTAssertEqual(FrontMatter.setting([("a", .text("1"))], in: "# Hi\n"), "---\na: \"1\"\n---\n\n# Hi\n")
    }

    func testReadsWindowsLineEndings() {
        XCTAssertEqual(FrontMatter.fields("---\r\nstatus: active\r\n---\r\nbody")["status"], .text("active"))
        XCTAssertEqual(FrontMatter.split("---\r\nstatus: active\r\n---\r\nbody").body, "body")
    }

    // MARK: Dates

    func testRepeatsLandInTheFuture() {
        XCTAssertEqual(Days.next(after: "2026-12-01", Recurrence(.daily), today: "2026-12-23"), "2026-12-24")
        XCTAssertEqual(Days.next(after: "2026-12-23", Recurrence(.weekly, every: 2), today: "2026-12-23"), "2027-01-06")
        XCTAssertEqual(Days.next(after: "2026-01-31", Recurrence(.monthly), today: "2026-01-31"), "2026-02-28")
        XCTAssertEqual(Days.next(after: "2024-02-29", Recurrence(.yearly), today: "2024-03-01"), "2025-02-28")
    }

    // MARK: Paths

    func testNamesAndPaths() {
        XCTAssertEqual(Paths.clean("  a/b:c?  ", or: "x"), "abc")
        XCTAssertEqual(Paths.clean("..hidden", or: "x"), "hidden")
        XCTAssertEqual(Paths.clean("///", or: "Untitled"), "Untitled")
        XCTAssertEqual(Paths.unique("A/report.final.pdf") { ["A/report.final.pdf", "A/report.final 1.pdf"].contains($0) }, "A/report.final 2.pdf")
        XCTAssertEqual(Paths.ancestors("a/b/c.md"), ["a", "a/b"])
        XCTAssertEqual(Paths.source(for: "P/Attachments/my (1).png", from: "P/n.md"), "Attachments/my%20%281%29.png")
        XCTAssertEqual(Paths.resolve(source: "Attachments/my%20%281%29.png", from: "P/n.md"), "P/Attachments/my (1).png")
        XCTAssertEqual(Paths.resolve(source: "../x.png", from: "P/Q/n.md"), "P/x.png")
        XCTAssertNil(Paths.resolve(source: "https://example.com/x.png", from: "n.md"))
        XCTAssertNil(Paths.resolve(source: "../../x.png", from: "P/n.md"))
    }

    func testResolvesWikilinksNearestFirst() {
        let r = Wikilinks.Resolver(paths: ["A/Index.md", "B/Index.md", "B/n.md", "Q3 report.pdf"])
        XCTAssertEqual(r.path(for: "Index", from: "B/n.md"), "B/Index.md")
        XCTAssertEqual(r.path(for: "a/index"), "A/Index.md")
        XCTAssertEqual(r.path(for: "Q3 report.pdf"), "Q3 report.pdf")
        XCTAssertNil(r.path(for: "Nowhere"))
        XCTAssertEqual(r.target(for: "A/Index.md", from: "B/n.md"), "A/Index")
        XCTAssertEqual(Wikilinks.links(in: "see [[Index|the index]] and [[n]]").map(\.target), ["Index", "n"])
    }

    func testReadsTypedAddresses() {
        XCTAssertEqual(DeckleServer.address(from: "192.168.1.5:8080/")?.absoluteString, "http://192.168.1.5:8080")
        XCTAssertEqual(DeckleServer.address(from: "nas")?.absoluteString, "http://nas")
        XCTAssertEqual(DeckleServer.address(from: "deckle.example.com")?.absoluteString, "https://deckle.example.com")
        XCTAssertEqual(DeckleServer.address(from: " http://nas.tail.ts.net:8080 ")?.absoluteString, "http://nas.tail.ts.net:8080")
        XCTAssertNil(DeckleServer.address(from: "ftp://nas"))
        XCTAssertNil(DeckleServer.address(from: "not an address"))
    }

    func testBookmarkAddresses() {
        XCTAssertEqual(Bookmark.normalise("example.com/a"), "https://example.com/a")
        XCTAssertNil(Bookmark.normalise("javascript:alert(1)"))
        XCTAssertNil(Bookmark.normalise("two words"))
        XCTAssertEqual(Bookmark.domain("https://www.example.co.uk/x"), "example.co.uk")
    }

    // MARK: Run logs

    func testFindsAnUnansweredQuestion() {
        let log = "# Run log — X\n\n- **2026-12-23 10:00** · hermes — Started.\n- **2026-12-23 10:05** · hermes — **Question:** Which one?\n  A or B\n"
        XCTAssertEqual(RunLog.openQuestion(log), "Which one?\nA or B")
        XCTAssertEqual(RunLog.items(log).first, .init(id: 0, when: "2026-12-23 10:00", who: "hermes", text: "Started."))
        XCTAssertNil(RunLog.openQuestion(RunLog.adding(RunLog.line("**Answer:** A", at: Date()), to: log, title: "X")))
    }

    // MARK: Markdown

    func testParsesBlocks() {
        let text = """
        # Title
        A line
        carried on.

        - one
          - nested
        - [x] done
        - [ ] not yet

        3. three
        4. four

        > quoted
        > # inside

        ```swift
        let a = 1

        ```
        | A | B |
        | --- | ---: |
        | 1 | x \\| y |
        | 2 |

        ![Chart](charts/a%20b.png)

        ---
        """
        XCTAssertEqual(MarkdownBlock.parse(text), [
            .heading(level: 1, text: "Title"),
            .paragraph("A line carried on."),
            .list([
                .init(marker: .bullet, blocks: [.paragraph("one"), .list([.init(marker: .bullet, blocks: [.paragraph("nested")])])]),
                .init(marker: .check(done: true, line: 6), blocks: [.paragraph("done")]),
                .init(marker: .check(done: false, line: 7), blocks: [.paragraph("not yet")]),
            ]),
            .list([.init(marker: .number(3), blocks: [.paragraph("three")]), .init(marker: .number(4), blocks: [.paragraph("four")])]),
            .quote([.paragraph("quoted"), .heading(level: 1, text: "inside")]),
            .code(language: "swift", text: "let a = 1\n"),
            .table(header: ["A", "B"], alignments: [.leading, .trailing], rows: [["1", "x | y"], ["2", ""]]),
            .image(alt: "Chart", source: "charts/a%20b.png"),
            .rule,
        ])
    }

    func testTicksACheckbox() {
        let text = "- [ ] a\n- [x] b"
        XCTAssertEqual(MarkdownBlock.toggling(checkboxAt: 0, in: text), "- [x] a\n- [x] b")
        XCTAssertEqual(MarkdownBlock.toggling(checkboxAt: 1, in: text), "- [ ] a\n- [ ] b")
        XCTAssertEqual(MarkdownBlock.toggling(checkboxAt: 9, in: text), text)
    }

    /// Whatever is in a note, reading it must finish and must not crash.
    func testSurvivesOddMarkdown() {
        for text in ["", "\n\n", "-", "- ", "- - a", "1.", "```", "> ", "|", "|\n|-|", "#", "- [ ]", "* * *", "[", "![](", "- a\n\n\n- b\n   c",
                     "  - a\n - b\n- c", "\t- x", "- ```\n  code\n", "---", "a\n---", "- > q\n- 1. x"] {
            _ = MarkdownBlock.parse(text)
        }
    }
}
