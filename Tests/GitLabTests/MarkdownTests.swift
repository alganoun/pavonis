import FakeGitLab
import Foundation
import Testing

@testable import GitLab

/// Descriptions and comments as blocks. All made up.
@Suite struct MarkdownTests {
    private static let secret = "0123456789abcdef0123456789abcdef"
    private static let page = "https://gitlab.example:8443/atelier/web"

    private func blocks(_ text: String) throws -> [Markdown.Block] {
        Markdown(text, page: try #require(URL(string: Self.page))).blocks
    }

    /// The text of a block that is text only.
    private func text(_ markdown: String) throws -> AttributedString {
        let blocks = try blocks(markdown)
        #expect(blocks.count == 1, "\(blocks)")
        guard case .text(let text) = try #require(blocks.first) else {
            Testing.Issue.record("\(blocks)")
            return ""
        }
        return text
    }

    private func words(_ text: AttributedString) -> String { String(text.characters) }

    /// Each linked part of a text, with where it leads.
    private func links(_ text: AttributedString) -> [String] {
        text.runs.compactMap { run in run.link.map { "\(String(text[run.range].characters)) \($0.absoluteString)" } }
    }

    /// A block in a few words, to compare a whole document at once.
    private func outline(_ blocks: [Markdown.Block]) -> [String] {
        blocks.map { block in
            switch block {
            case .heading(let level, let text): "h\(level) \(words(text))"
            case .text(let text): words(text)
            case .image(let image): "image \(image.alt)"
            case .code(let code, let language): "code \(language ?? "-") \(code)"
            case .quote(let inside): "quote \(outline(inside))"
            case .list(let items): "list \(items.map { "\(marker($0.marker)) \(outline($0.blocks))" })"
            case .table(let table): "table \(table.header.map(words)) \(table.rows.map { $0.map(words) })"
            case .rule: "rule"
            }
        }
    }

    private func marker(_ marker: Markdown.Marker) -> String {
        switch marker {
        case .bullet: "-"
        case .number(let number): "\(number)."
        case .box(let isDone, _): isDone ? "[x]" : "[ ]"
        }
    }

    @Test func headingsParagraphsQuotesCodeAndRules() throws {
        let read = try blocks(
            """
            # Un

            ### Trois **gras**

            Une ligne
            puis sa suite.\u{20}\u{20}
            À la ligne.

            > Citation
            >
            > - dedans

            ```swift
            let a = 1

            let b = 2
            ```

            ---
            """)
        #expect(
            outline(read) == [
                "h1 Un", "h3 Trois gras", "Une ligne puis sa suite.\nÀ la ligne.",
                #"quote ["Citation", "list [\"- [\\\"dedans\\\"]\"]"]"#, "code swift let a = 1\n\nlet b = 2", "rule",
            ])
    }

    @Test func theStylesAndNothingElseStayOnTheText() throws {
        let styled = try text("*a* **b** `c` ~~d~~ e")
        let styles = styled.runs.compactMap { run in
            run.inlinePresentationIntent.map { "\(String(styled[run.range].characters)) \($0.rawValue)" }
        }
        #expect(styles == ["a 1", "b 2", "c 4", "d 32"])
        #expect(styled.runs.allSatisfy { $0.presentationIntent == nil && $0.imageURL == nil })
    }

    @Test func listsNestAndTaskBoxesAreMarks() throws {
        let read = try blocks(
            """
            - [x] fait
            - [X] fait aussi
            - [ ] **à faire**
            - [ ]
            - pas [x] une case
            - [x]collé

            3. trois
            4. quatre
               - a

                 suite
            """)
        #expect(
            outline(read) == [
                #"list ["[x] [\"fait\"]", "[x] [\"fait aussi\"]", "[ ] [\"à faire\"]", "[ ] []", "#
                    + #""- [\"pas [x] une case\"]", "- [\"[x]collé\"]"]"#,
                #"list ["3. [\"trois\"]", "4. [\"quatre\", \"list [\\\"- [\\\\\\\"a\\\\\\\", "#
                    + #"\\\\\\\"suite\\\\\\\"]\\\"]\"]"]"#,
            ])
    }

    /// The lines of the boxes of a text, in their order.
    private func lines(_ blocks: [Markdown.Block]) -> [Int] {
        blocks.flatMap { block -> [Int] in
            switch block {
            case .quote(let inside): lines(inside)
            case .list(let items):
                items.flatMap { item in
                    if case .box(_, let line) = item.marker { [line] + lines(item.blocks) } else { lines(item.blocks) }
                }
            default: []
            }
        }
    }

    @Test(arguments: [
        ("- [ ] a\n- [x] b", [1, 2]),
        ("Un\r\n\r\n- [ ] a\r\n- [x] b\r\n  - [ ] c", [3, 4, 5]),
        ("Un\r\r- [ ] a\r- [x] b\r", [3, 4]),
        ("\n\n\n- [ ] a\n\n\n- [x] b", [4, 7]),
        ("- a\n  - [ ] b\n    - [x] c\n- [ ] d", [2, 3, 4]),
        ("> - [ ] a\n\n> > 1. [ ] b\n> > 10. [x] c", [1, 3, 4]),
        ("<details>\n<summary>s</summary>\n\n- [ ] a\n\n</details>\n\n<!-- c\n-->\n- [ ] b", [4, 10]),
        ("-\n  [ ] a\n-\t[x] a", [2, 3]),
        ("\u{FEFF}- [ ] é\n- [x] 👍", [1, 2]),
        ("a\u{2028}b\u{85}c\u{c}d\n\n- [ ] a", [3]),
        ("```\n- [ ] a\n```\n- [ ] b", [4]),
        ("<p>x</p>\n- [ ] a", []),
        ("- \\[ ] a\n- &#91; ] b", []),
        ("- [ ]<br>a\n- [x]**b**", [1, 2]),
        ("> - [a]: /u \"t\"\n> [b]: <v>\n> [ ] a\n> - [ ] b", [3, 4]),
        ("- [a]: /u \"long\n  [ ] title\"\n  [ ] a", []),
    ])
    func aBoxKnowsTheLineOfItsSource(_ markdown: String, _ expected: [Int]) throws {
        #expect(lines(try blocks(markdown)) == expected)
        let count = markdown.utf8.split(omittingEmptySubsequences: false) { $0 == 10 || $0 == 13 }.count
        for line in 0...count + 1 {
            let toggled = Markdown.toggling(boxAt: line, in: markdown)
            #expect((toggled != nil) == expected.contains(line), "line \(line)")
            guard let toggled else { continue }
            // One byte changes, and the same call puts it back.
            #expect(zip(toggled.utf8, markdown.utf8).filter { $0 != $1 }.count == 1)
            let read = try blocks(toggled)
            #expect(toggled.utf8.count == markdown.utf8.count && lines(read) == expected)
            let back = try #require(Markdown.toggling(boxAt: line, in: toggled))
            #expect(Array(back.utf8) == Array(markdown.replacing("[X]", with: "[x]").utf8))
        }
    }

    @Test func togglingTicksOneBoxAndNothingElse() {
        let text = "# T\r\n\r\n- [ ] un [ ]\r\n- [X] deux\r\n"
        #expect(Markdown.toggling(boxAt: 3, in: text) == "# T\r\n\r\n- [x] un [ ]\r\n- [X] deux\r\n")
        #expect(Markdown.toggling(boxAt: 4, in: text) == "# T\r\n\r\n- [ ] un [ ]\r\n- [ ] deux\r\n")
        #expect(Markdown.toggling(boxAt: 1, in: text) == nil)
    }

    /// The parser says the line of the definition, which reads as a ticked box.
    @Test func aDefinitionIsNeverTakenForABox() {
        let text = "- [x]: /u\n  [ ] a"
        #expect(Markdown.toggling(boxAt: 1, in: text) == nil)
        #expect(Markdown.toggling(boxAt: 2, in: text) == "- [x]: /u\n  [x] a")
    }

    @Test func emptyCellsAndRowsStayInTheirPlace() throws {
        let read = try blocks(
            """
            | A | B | C |
            |:--|:-:|--:|
            | 1 |   | 3 |
            |   |   |   |
            |   | **5** | #6 |
            """)
        guard case .table(let table) = try #require(read.first) else {
            Testing.Issue.record("\(read)")
            return
        }
        #expect(table.columns == [.left, .center, .right])
        #expect(table.header.map(words) == ["A", "B", "C"])
        #expect(table.rows.map { $0.map(words) } == [["1", "", "3"], ["", "", ""], ["", "5", "#6"]])
        #expect(links(table.rows[2][2]) == ["#6 \(Self.page)/-/issues/6"])
    }

    @Test func anImageCutsItsParagraphAndItsSizeIsDropped() throws {
        let read = try blocks("avant ![un écran](/uploads/\(Self.secret)/e.png){width=300 height=20} après")
        #expect(outline(read) == ["avant", "image un écran", "après"])
        let upload = Markdown.Upload(secret: Self.secret, name: "e.png")
        #expect(read[1] == .image(.init(source: .upload(upload), alt: "un écran")))
    }

    @Test(arguments: [
        "/uploads/0123456789abcdef0123456789abcdef/a%20b.png",
        "https://gitlab.example:8443/atelier/web/uploads/0123456789abcdef0123456789abcdef/a%20b.png",
        "https://gitlab.example:8443/-/project/42/uploads/0123456789abcdef0123456789abcdef/a%20b.png",
    ])
    func aFileOfTheProjectIsAnUpload(_ address: String) throws {
        let upload = Markdown.Upload(secret: Self.secret, name: "a b.png")
        #expect(try blocks("![](\(address))") == [.image(.init(source: .upload(upload), alt: ""))])
    }

    @Test(arguments: [
        ("https://elsewhere.example/uploads/0123456789abcdef0123456789abcdef/a.png", nil),
        ("https://gitlab.example:8443/other/uploads/0123456789abcdef0123456789abcdef/a.png", nil),
        ("/uploads/short/a.png", "https://gitlab.example:8443/uploads/short/a.png"),
        ("docs/a.png", "https://gitlab.example:8443/atelier/web/-/blob/HEAD/docs/a.png"),
    ])
    func anyOtherImageIsNotOne(_ address: String, _ whole: String?) throws {
        let url = try #require(URL(string: whole ?? address))
        #expect(try blocks("![a](\(address))") == [.image(.init(source: .web(url), alt: "a"))])
    }

    @Test func anImageInAHeadingOrACellIsALinkWithItsText() throws {
        let read = try blocks("# T ![a](/x.png)\n\n| ![b](/y.png) |\n|---|")
        guard case .heading(_, let heading) = read.first, case .table(let table) = read.last else {
            Testing.Issue.record("\(read)")
            return
        }
        #expect(words(heading) == "T a" && links(heading) == ["a https://gitlab.example:8443/x.png"])
        #expect(links(table.header[0]) == ["b https://gitlab.example:8443/y.png"])
    }

    @Test func referencesBecomeLinks() throws {
        let read = try text(
            "#12, (!328) **#3** outils/api#4 et a.b/c-d/e_f!5. @jules ~bug #012 a#1 /#2 &#38;#3 outils#4 #12ab")
        #expect(
            links(read) == [
                "#12 \(Self.page)/-/issues/12", "!328 \(Self.page)/-/merge_requests/328",
                "#3 \(Self.page)/-/issues/3", "outils/api#4 https://gitlab.example:8443/outils/api/-/issues/4",
                "a.b/c-d/e_f!5 https://gitlab.example:8443/a.b/c-d/e_f/-/merge_requests/5",
            ])
        #expect(words(read).hasSuffix("@jules ~bug #012 a#1 /#2 &#3 outils#4 #12ab"), "\(words(read))")
        #expect(try links(text("**a**#1")) == [], "the letter before is in another run")
    }

    @Test func thereIsNoReferenceInCodeNorInALink() throws {
        let read = try text("`#1` [voir #2](https://docs.example/a#3) https://docs.example/x#4")
        #expect(
            links(read) == [
                "voir #2 https://docs.example/a#3", "https://docs.example/x#4 https://docs.example/x#4",
            ])
        #expect(try blocks("```\n#1\n```") == [.code("#1", language: nil)])
    }

    @Test func linksBecomeWholeAddresses() throws {
        let read = try text(
            "[a](/uploads/\(Self.secret)/a.pdf) [b](/help) [c](docs/a.md) [d](../e) www.docs.example")
        #expect(
            links(read) == [
                "a \(Self.page)/uploads/\(Self.secret)/a.pdf", "b https://gitlab.example:8443/help",
                "c \(Self.page)/-/blob/HEAD/docs/a.md", "d \(Self.page)/-/blob/e",
                "www.docs.example http://www.docs.example",
            ])
    }

    @Test(arguments: ["#ancre", "javascript:alert(1)", "file:///etc/passwd", "mailto:a@b.example", "data:text/plain,a"])
    func aLinkThatIsNotOfTheWebKeepsOnlyItsText(_ address: String) throws {
        let read = try text("[texte](\(address))")
        #expect(words(read) == "texte" && links(read) == [])
        let image = try blocks("![texte](\(address))")
        #expect(outline(image) == ["texte"])
    }

    @Test func htmlKeepsBreaksImagesAndText() throws {
        let read = try blocks(
            """
            a<br>b <!-- caché --> <span class="x">c</span> &amp; d

            <details>
            <summary>Plus &lt;ici&gt; &#233;&#x41;</summary>

            dedans

            </details>

            <!-- tout
            un bloc -->

            <p>avant <img alt="vue" src="/uploads/\(Self.secret)/v.png" width="30"> après</p>
            """)
        #expect(outline(read) == ["a\nb  c & d", "Plus <ici> éA", "dedans", "avant", "image vue", "après"])
    }

    @Test(arguments: [
        "", "   \n\n", "```\njamais fermé", "**jamais fermé", "[a](", "![", "<details>", "<!-- jamais fermé",
        "<a b='", "| a |\n|--", "> ", "- ", "#", "&#99999999999;", "[x]", "![a]()", "<img>",
        String(repeating: "> ", count: 3000) + "fond", String(repeating: "- ", count: 3000) + "fond",
        String(repeating: "a", count: 200_000) + "#1", String(repeating: "<a ", count: 20_000),
        String(repeating: "#1", count: 20_000),
    ])
    func whatIsBrokenIsStillRead(_ markdown: String) throws {
        let clock = ContinuousClock()
        var read: [Markdown.Block] = []
        let time = try clock.measure { read = try blocks(markdown) }
        #expect(time < .seconds(5), "\(time)")
        #expect(read.count < 100)
    }

    @Test func theMadeUpDescriptionHasEveryElement() async throws {
        try await FakeGitLab.with { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let issues = try await reader.tickets(now: FakeGitLab.now).issues
            let issue = try #require(issues.first { $0.iid == 1843 })
            let page = try #require(issue.projectPage)
            #expect(page.absoluteString == "https://gitlab.example/atelier/web")
            let read = Markdown(try #require(issue.description), page: page).blocks
            let kinds = read.map { block in
                switch block {
                case .heading(let level, _): "h\(level)"
                case .text: "text"
                case .image: "image"
                case .code: "code"
                case .quote: "quote"
                case .list: "list"
                case .table: "table"
                case .rule: "rule"
                }
            }
            #expect(
                kinds == [
                    "h2", "text", "h3", "list", "list", "quote", "code", "table", "rule", "image", "image", "text",
                    "text",
                ])
        }
    }
}
