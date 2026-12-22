import Testing

@testable import Files

@Suite struct HighlighterTests {
    /// Each colored piece with its color, in the order of the text.
    private func colors(_ text: String, as path: String) throws -> [String] {
        let language = try #require(Language.of(path: path))
        let units = Array(text.utf16)
        return language.tokens(in: text).map {
            "\($0.kind) \(String(decoding: units[$0.range], as: UTF16.self))"
        }
    }

    @Test func theBoard() throws {
        let code = """
            import { Payment } from "./types";

            export function refundableAmount(
              payment: Payment,
              refunded: number,
              fee: number,
            ): number {
              const net = payment.total - fee;
              return Math.max(0, net - refunded);
            }
            """
        #expect(
            try colors(code, as: "src/refund.ts") == [
                "keyword import", "type Payment", "keyword from", "string \"./types\"",
                "keyword export", "keyword function", "function refundableAmount",
                "type Payment", "type number", "type number", "type number",
                "keyword const", "keyword return", "function max", "number 0",
            ])
    }

    @Test(arguments: [
        ("a.ts", "TypeScript"), ("a.TSX", "TypeScript"), ("a.cjs", "JavaScript"), ("a.swift", "Swift"),
        ("a.py", "Python"), ("a.rb", "Ruby"), ("a.php", "PHP"), ("a.go", "Go"), ("a.rs", "Rust"),
        ("a.java", "Java"), ("a.kt", "Kotlin"), ("a.c", "C"), ("a.hpp", "C++"), ("a.m", "Objective-C"),
        ("a.cs", "C#"), ("a.zsh", "Shell"), ("a.sql", "SQL"), ("a.css", "CSS"), ("a.scss", "SCSS"),
        ("a.html", "HTML"), ("a.svg", "XML"), ("Info.plist", "XML"), ("a.vue", "Vue"), ("a.jsonc", "JSON"),
        ("a.yml", "YAML"), ("Cargo.toml", "TOML"), ("README.md", "Markdown"), ("x/Dockerfile", "Dockerfile"),
        ("x/Makefile", "Makefile"),
    ])
    func aFileIsKnownByItsName(path: String, name: String) {
        #expect(Language.of(path: path)?.name == name)
    }

    @Test func anUnknownNameHasNoLanguage() {
        #expect(Language.of(path: "a.bin") == nil)
        #expect(Language.of(path: "LICENSE") == nil)
    }

    @Test func aWordAfterADotIsNoKeywordButARangeIsNoDot() throws {
        #expect(
            try colors("a.return; b?.delete(); [...new Set()]", as: "a.ts") == [
                "function delete", "keyword new", "type Set",
            ])
        #expect(try colors("0..<self.count", as: "a.swift") == ["number 0", "keyword self"])
    }

    @Test func aCapitalizedWordIsATypeUnlessItIsUsedOtherwise() throws {
        #expect(
            try colors("Math.pi; React(x); new Date(); let a: Box", as: "a.ts") == [
                "function React", "keyword new", "type Date", "keyword let", "type Box",
            ])
        #expect(try colors("Refund(of: x)", as: "a.swift") == ["type Refund"])
        #expect(try colors("Console.WriteLine(x)", as: "a.cs") == ["function WriteLine"])
    }

    @Test func numbersOfEveryShapeAndNoneInAWord() throws {
        #expect(
            try colors("0xFF 0b10 1_000 2.5e-3 1E+9 10n v2 utf8 1..2", as: "a.ts") == [
                "number 0xFF", "number 0b10", "number 1_000", "number 2.5e-3", "number 1E+9", "number 10n",
                "number 1", "number 2",
            ])
        // In hexadecimal, `E` is a digit and the sign is a sum.
        #expect(try colors("0x1E+2", as: "a.c") == ["number 0x1E", "number 2"])
    }

    @Test func anUnclosedStringEndsWithItsLineAndAnUnclosedCommentWithTheText() throws {
        #expect(try colors("\"open\nconst", as: "a.ts") == ["string \"open", "keyword const"])
        #expect(try colors("`open\nconst", as: "a.ts") == ["string `open\nconst"])
        #expect(try colors("x /* open\nconst", as: "a.ts") == ["comment /* open\nconst"])
    }

    @Test func aBackslashKeepsTheNextCharacter() throws {
        #expect(try colors(#""a\"b" 'c\\' 1"#, as: "a.ts") == [#"string "a\"b""#, #"string 'c\\'"#, "number 1"])
        #expect(try colors(#"x.replace(/\/*$/, "")"#, as: "a.js") == ["function replace", #"string """#])
        #expect(try colors(#"'C:\' 1"#, as: "a.sh") == [#"string 'C:\'"#, "number 1"])
    }

    @Test func anApostropheOrAMarkOfInchesOpensNoString() throws {
        #expect(try colors("<p>don't</p>; const", as: "a.tsx") == ["keyword const"])
        #expect(
            try colors("a: it's 5\" long\nb: 'x'", as: "a.yml") == [
                "function a", "number 5", "function b", "string 'x'",
            ])
        #expect(try colors("x = f'a' + 'b'", as: "a.py") == ["string 'a'", "string 'b'"])
    }

    @Test func aLifetimeOfRustIsNoCharacter() throws {
        #expect(
            try colors("fn f<'a>(x: &'a str) -> char { 'x'; '\\n'; '\\u{1F600}'; '😀' }", as: "a.rs") == [
                "keyword fn", "type str", "type char", "string 'x'", "string '\\n'", "string '\\u{1F600}'",
                "string '😀'",
            ])
    }

    @Test func aMarkOfCommentInsideAWordIsNone() throws {
        #expect(try colors("echo ${#list} a#b $# # end", as: "a.sh") == ["comment # end"])
        #expect(try colors("url: http://x/#a # end", as: "a.yaml") == ["function url", "comment # end"])
    }

    @Test func aKeyHasTheColorOfAFunction() throws {
        #expect(
            try colors("image: nginx:latest\non:\n  runs-on: x", as: "ci.yml") == [
                "function image", "function on", "function runs-on",
            ])
        #expect(try colors("a:hover { font-size: 10px }", as: "a.css") == ["function font-size", "number 10px"])
        #expect(try colors("name = \"x\"\nif a == b", as: "a.toml") == ["function name", "string \"x\""])
        #expect(try colors("{\"a\": true}", as: "a.json") == ["string \"a\"", "keyword true"])
    }

    @Test func keywordsOfSQLAreInAnyCase() throws {
        #expect(
            try colors("Select 'a''b' FROM t -- all", as: "a.sql") == [
                "keyword Select", "string 'a'", "string 'b'", "keyword FROM", "comment -- all",
            ])
    }

    @Test func markupColorsTagsAttributesStringsAndComments() throws {
        let page = "<!-- c --><a href=\"u\" data-id=5 hidden>it's \"plain\" 3 < 4</a><br/>"
        #expect(
            try colors(page, as: "a.html") == [
                "comment <!-- c -->", "keyword a", "function href", "string \"u\"", "function data-id",
                "function hidden", "keyword a", "keyword br",
            ])
    }

    @Test func aScriptAndAStyleHaveTheColorsOfTheirCode() throws {
        let page = "<script setup lang=\"ts\">const a = x<y</script><style>a { top: 0 }</style><p>const</p>"
        #expect(
            try colors(page, as: "a.vue") == [
                "keyword script", "function setup", "function lang", "string \"ts\"", "keyword const", "keyword script",
                "keyword style", "function top", "number 0", "keyword style", "keyword p", "keyword p",
            ])
    }

    @Test func markdownColorsHeadingsAndCode() throws {
        let page = """
            # Title 1
            #tag, `a` and ``b ` c`` but ` alone, 42 "x"
            ```ts
            const a
            # not a title
            ```
            ```inline``` text
              ~~~
            open
            """
        #expect(
            try colors(page, as: "a.md") == [
                "keyword # Title 1", "string `a`", "string ``b ` c``", "string ```ts\nconst a\n# not a title\n```",
                "string ```inline```", "string ~~~\nopen",
            ])
    }

    @Test(arguments: [
        "a.ts", "a.swift", "a.py", "a.rb", "a.rs", "a.c", "a.sh", "a.sql", "a.css", "a.html", "a.vue", "a.yml",
        "a.toml", "a.md", "a.php", "Makefile",
    ])
    func piecesStayInTheTextAndNeverOverlap(path: String) throws {
        let language = try #require(Language.of(path: path))
        let pieces = [
            "\"", "'", "`", "```", "\\", "/*", "*/", "//", "#", "<!--", "-->", "<", ">", "</", "script", "=", "\n", " ",
            "a", "é", "😀", "1", ".", "e+", "0x", ":", "(", "$", "-", "~~~", "=begin", "\r\n",
        ]
        var generator = Seeded(state: 72)
        let odd = ["", "\"", "'", "\\", "\"\\", "'\\", "<", "</", "<a", "<a b=", "<script>", "```", "`", "0x", "1e+"]
        let random = (0..<300).map { _ in
            (0..<Int.random(in: 1...40, using: &generator))
                .compactMap { _ in pieces.randomElement(using: &generator) }.joined()
        }
        for text in odd + random {
            var end = 0
            for token in language.tokens(in: text) {
                #expect(token.range.lowerBound >= end && !token.range.isEmpty, "\(text.debugDescription)")
                end = token.range.upperBound
            }
            #expect(end <= text.utf16.count, "\(text.debugDescription)")
        }
    }
}

/// The same texts at each run.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}
