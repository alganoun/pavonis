import Foundation

/// How the code of one language is colored. The names are shown to the user.
public struct Language: Sendable, Equatable {
    struct Quote: Sendable, Equatable {
        /// Opens the string and closes it.
        let mark: [UInt16]
        var spansLines = false
        var escapes = true
        /// Not a string right after a letter or a digit, where it is an apostrophe or a mark.
        var standsApart = false
        /// Holds one character: else it is no string, such as a lifetime in Rust.
        var isCharacter = false

        init(
            _ mark: String, spansLines: Bool = false, escapes: Bool = true, standsApart: Bool = false,
            isCharacter: Bool = false
        ) {
            self.mark = Array(mark.utf16)
            (self.spansLines, self.escapes) = (spansLines, escapes)
            (self.standsApart, self.isCharacter) = (standsApart, isCharacter)
        }
    }

    struct Block: Sendable, Equatable {
        let open: [UInt16]
        let close: [UInt16]

        init(_ open: String, _ close: String) {
            (self.open, self.close) = (Array(open.utf16), Array(close.utf16))
        }
    }

    enum Form: Sendable { case code, markup, markdown }

    public internal(set) var name: String
    var extensions: [String]
    /// Whole names of files.
    var files: [String] = []
    var lineComments: [[UInt16]] = []
    /// A line comment starts only at the start of a line or after a space: `${#name}` and `a#b` are none.
    var commentsStandApart = false
    var blockComment: Block?
    /// The longest first, where one starts another.
    var quotes: [Quote] = []
    var keywords: Set<String> = []
    var types: Set<String> = []
    /// Keywords and types are written in any case. Those of the table are in small letters.
    var anyCase = false
    var capitalizedIsType = false
    /// A capitalized word followed by `(` makes one, so it stays a type.
    var constructsByName = false
    /// The mark after a key.
    var keyMark: Character?
    /// The mark of a key has a space after it, unlike in `nginx:latest` or `a:hover`.
    var keyNeedsSpace = false
    /// What a word may hold besides letters, digits and `_`.
    var wordMarks = ""
    var form = Form.code
    /// In markup, what a `script` and a `style` hold is code.
    var holdsCode = false

    public static func of(path: String) -> Language? {
        let name = (path as NSString).lastPathComponent
        let suffix = (name as NSString).pathExtension.lowercased()
        return all.first { $0.files.contains(name) } ?? all.first { $0.extensions.contains(suffix) }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func marks(_ marks: String...) -> [[UInt16]] { marks.map { Array($0.utf16) } }
}

extension Language {
    static let typeScript: Language = {
        var it = Language(name: "TypeScript", extensions: ["ts", "tsx", "mts", "cts"])
        it.lineComments = marks("//")
        it.blockComment = Block("/*", "*/")
        it.quotes = [Quote("\""), Quote("'", standsApart: true), Quote("`", spansLines: true)]
        it.keywords = words(
            """
            abstract as asserts async await break case catch class const continue debugger declare default delete do
            else enum export extends false finally for from function get if implements import in infer instanceof
            interface is keyof let namespace new null of override private protected public readonly return satisfies
            set static super switch this throw true try type typeof undefined var while with yield
            """)
        it.types = words("any bigint boolean never number object string symbol unknown void")
        it.capitalizedIsType = true
        it.wordMarks = "$"
        return it
    }()

    static let javaScript: Language = {
        var it = typeScript
        (it.name, it.extensions) = ("JavaScript", ["js", "jsx", "mjs", "cjs"])
        it.types = []
        it.keywords.insert("void")
        return it
    }()

    static let css: Language = {
        var it = Language(name: "CSS", extensions: ["css"])
        it.blockComment = Block("/*", "*/")
        it.quotes = [Quote("\""), Quote("'")]
        it.keywords = words(
            "charset container font-face from important import keyframes layer media namespace page supports to")
        it.keyMark = ":"
        it.keyNeedsSpace = true
        it.wordMarks = "-"
        return it
    }()

    private static let cLike: Language = {
        var it = Language(name: "C", extensions: ["c", "h"])
        it.lineComments = marks("//")
        it.blockComment = Block("/*", "*/")
        it.quotes = [Quote("\""), Quote("'")]
        it.keywords = words(
            """
            auto break case const continue default define do else endif enum extern for goto if ifdef ifndef include
            inline pragma register restrict return sizeof static struct switch typedef union volatile while NULL
            """)
        it.types = words(
            """
            bool char double float int long short signed unsigned void size_t int8_t int16_t int32_t int64_t uint8_t
            uint16_t uint32_t uint64_t
            """)
        return it
    }()

    static let all: [Language] = [
        typeScript,
        javaScript,
        {
            var it = Language(name: "Swift", extensions: ["swift"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"\"\"", spansLines: true), Quote("\"")]
            it.keywords = words(
                """
                actor any as associatedtype async await borrowing break case catch class consuming continue default
                defer deinit do else enum extension fallthrough false fileprivate final for func get guard if import in
                indirect init inout internal is isolated lazy let macro mutating nil nonisolated open operator override
                package private protocol public repeat required rethrows return self Self sending set some static struct
                subscript super switch throw throws true try typealias unowned var weak where while
                """)
            it.capitalizedIsType = true
            it.constructsByName = true
            return it
        }(),
        {
            var it = Language(name: "Python", extensions: ["py", "pyi"])
            it.lineComments = marks("#")
            it.quotes = [
                Quote("\"\"\"", spansLines: true), Quote("'''", spansLines: true), Quote("\""), Quote("'"),
            ]
            it.keywords = words(
                """
                False None True and as assert async await break case class continue def del elif else except finally
                for from global if import in is lambda match nonlocal not or pass raise return try while with yield
                """)
            it.types = words("bool bytes dict float frozenset int list object set str tuple")
            it.capitalizedIsType = true
            it.constructsByName = true
            return it
        }(),
        {
            var it = Language(name: "Ruby", extensions: ["rb", "rake", "gemspec"])
            it.files = ["Gemfile", "Rakefile"]
            it.lineComments = marks("#")
            it.blockComment = Block("=begin", "=end")
            it.quotes = [Quote("\"", spansLines: true), Quote("'", spansLines: true)]
            it.keywords = words(
                """
                BEGIN END alias and begin break case class def defined do else elsif end ensure false for if in module
                next nil not or redo require require_relative rescue retry return self super then true undef unless
                until when while yield
                """)
            it.capitalizedIsType = true
            return it
        }(),
        {
            var it = Language(name: "PHP", extensions: ["php"])
            it.lineComments = marks("//", "#")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"", spansLines: true), Quote("'", spansLines: true)]
            it.keywords = words(
                """
                $this abstract and as break case catch class clone const continue declare default do echo else elseif
                enum extends false final finally fn for foreach function global if implements include include_once
                instanceof interface isset list match namespace new null or print private protected public readonly
                require require_once return static switch throw trait true try unset use var while yield
                """)
            it.types = words("array bool callable float int iterable mixed never object string void")
            it.capitalizedIsType = true
            it.wordMarks = "$"
            return it
        }(),
        {
            var it = Language(name: "Go", extensions: ["go"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\""), Quote("'"), Quote("`", spansLines: true, escapes: false)]
            it.keywords = words(
                """
                break case chan const continue default defer else fallthrough false for func go goto if import
                interface iota map nil package range return select struct switch true type var
                """)
            it.types = words(
                """
                any bool byte comparable complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune
                string uint uint8 uint16 uint32 uint64 uintptr
                """)
            it.capitalizedIsType = true
            return it
        }(),
        {
            var it = Language(name: "Rust", extensions: ["rs"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"", spansLines: true), Quote("'", isCharacter: true)]
            it.keywords = words(
                """
                Self as async await break const continue crate dyn else enum extern false fn for if impl in let loop
                match mod move mut pub ref return self static struct super trait true type union unsafe use where while
                """)
            it.types = words("bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize")
            it.capitalizedIsType = true
            it.constructsByName = true
            return it
        }(),
        {
            var it = Language(name: "Java", extensions: ["java"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"\"\"", spansLines: true), Quote("\""), Quote("'")]
            it.keywords = words(
                """
                abstract assert break case catch class const continue default do else enum extends false final finally
                for goto if implements import instanceof interface native new null package permits private protected
                public record return sealed static strictfp super switch synchronized this throw throws transient true
                try var volatile while yield
                """)
            it.types = words("boolean byte char double float int long short void")
            it.capitalizedIsType = true
            return it
        }(),
        {
            var it = Language(name: "Kotlin", extensions: ["kt", "kts"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"\"\"", spansLines: true, escapes: false), Quote("\""), Quote("'")]
            it.keywords = words(
                """
                abstract as break by catch class companion const constructor continue data do else enum false final
                finally for fun if import in init inline interface internal is lateinit null object open operator out
                override package private protected public return sealed super suspend this throw true try typealias val
                var vararg when where while
                """)
            it.capitalizedIsType = true
            it.constructsByName = true
            return it
        }(),
        cLike,
        {
            var it = cLike
            (it.name, it.extensions) = ("C++", ["cpp", "cc", "cxx", "hpp", "hh", "hxx"])
            it.keywords.formUnion(
                words(
                    """
                    alignas alignof catch class co_await co_return co_yield concept consteval constexpr constinit
                    const_cast decltype delete dynamic_cast explicit export false final friend mutable namespace new
                    noexcept nullptr operator override private protected public reinterpret_cast requires static_assert
                    static_cast template this thread_local throw true try typeid typename using virtual
                    """))
            it.types.formUnion(words("char8_t char16_t char32_t wchar_t"))
            it.capitalizedIsType = true
            it.constructsByName = true
            return it
        }(),
        {
            var it = cLike
            (it.name, it.extensions) = ("Objective-C", ["m", "mm"])
            it.keywords.formUnion(
                words(
                    """
                    autoreleasepool catch class dynamic end finally implementation import interface nil Nil NO
                    nonatomic optional property protocol readonly readwrite required selector self strong super
                    synthesize throw try weak YES
                    """))
            it.types.formUnion(words("id instancetype BOOL SEL IMP"))
            it.capitalizedIsType = true
            return it
        }(),
        {
            var it = Language(name: "C#", extensions: ["cs"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"\"\"", spansLines: true, escapes: false), Quote("\""), Quote("'")]
            it.keywords = words(
                """
                abstract as async await base break case catch checked class const continue default delegate do else
                enum event explicit extern false finally fixed for foreach get goto if implicit in init interface
                internal is lock namespace new null operator out override params partial private protected public
                readonly record ref return sealed set sizeof stackalloc static struct switch this throw true try typeof
                unchecked unsafe using var virtual volatile when where while yield
                """)
            it.types = words(
                "bool byte char decimal double dynamic float int long nint object sbyte short string uint ulong ushort void"
            )
            it.capitalizedIsType = true
            return it
        }(),
        {
            var it = Language(name: "Shell", extensions: ["sh", "bash", "zsh"])
            it.files = [".bashrc", ".bash_profile", ".zshrc", ".zprofile", ".zshenv", ".profile"]
            it.lineComments = marks("#")
            it.commentsStandApart = true
            it.quotes = [Quote("\"", spansLines: true), Quote("'", spansLines: true, escapes: false)]
            it.keywords = words(
                """
                alias break case continue declare do done elif else esac eval exec exit export fi for function if in
                local readonly return select set shift source then trap unset until while
                """)
            it.wordMarks = "$-"
            return it
        }(),
        {
            var it = Language(name: "SQL", extensions: ["sql"])
            it.lineComments = marks("--")
            it.blockComment = Block("/*", "*/")
            it.quotes = [
                Quote("'", spansLines: true, escapes: false), Quote("\"", escapes: false),
                Quote("`", escapes: false),
            ]
            it.keywords = words(
                """
                add all alter and as asc begin between by case check column commit constraint create cross default
                delete desc distinct drop else end exists false foreign from full group having if in index inner insert
                intersect into is join key left like limit not null offset on or order outer primary references
                returning right rollback select set table then transaction trigger true union unique update using values
                view when where with
                """)
            it.types = words(
                """
                bigint blob boolean char date datetime decimal double float int integer json jsonb numeric real serial
                smallint text timestamp timestamptz uuid varchar
                """)
            it.anyCase = true
            return it
        }(),
        css,
        {
            var it = css
            (it.name, it.extensions) = ("SCSS", ["scss"])
            it.lineComments = marks("//")
            it.keywords.formUnion(
                words(
                    "at-root debug each else error extend for forward function if include mixin return use warn while"))
            it.wordMarks = "-$"
            return it
        }(),
        markup("HTML", ["html", "htm", "xhtml"], holdsCode: true),
        markup("XML", ["xml", "svg", "plist", "xsd", "xsl", "xib", "storyboard", "entitlements"]),
        markup("Vue", ["vue"], holdsCode: true),
        {
            var it = Language(name: "JSON", extensions: ["json", "jsonc"])
            it.lineComments = marks("//")
            it.blockComment = Block("/*", "*/")
            it.quotes = [Quote("\"")]
            it.keywords = words("true false null")
            return it
        }(),
        {
            var it = Language(name: "YAML", extensions: ["yaml", "yml"])
            it.lineComments = marks("#")
            it.commentsStandApart = true
            it.quotes = [
                Quote("\"", spansLines: true, standsApart: true), Quote("'", escapes: false, standsApart: true),
            ]
            it.keywords = words("true false null yes no on off")
            it.keyMark = ":"
            it.keyNeedsSpace = true
            it.wordMarks = "-"
            return it
        }(),
        {
            var it = Language(name: "TOML", extensions: ["toml"])
            it.lineComments = marks("#")
            it.quotes = [
                Quote("\"\"\"", spansLines: true), Quote("'''", spansLines: true, escapes: false), Quote("\""),
                Quote("'", escapes: false),
            ]
            it.keywords = words("true false")
            it.keyMark = "="
            it.wordMarks = "-"
            return it
        }(),
        {
            var it = Language(name: "Markdown", extensions: ["md", "markdown", "mdx"])
            it.form = .markdown
            return it
        }(),
        {
            var it = Language(name: "Dockerfile", extensions: ["dockerfile"])
            it.files = ["Dockerfile", "Containerfile"]
            it.lineComments = marks("#")
            it.commentsStandApart = true
            it.quotes = [Quote("\""), Quote("'", standsApart: true)]
            it.keywords = words(
                """
                ADD ARG AS CMD COPY ENTRYPOINT ENV EXPOSE FROM HEALTHCHECK LABEL MAINTAINER ONBUILD RUN SHELL STOPSIGNAL
                USER VOLUME WORKDIR
                """)
            it.wordMarks = "-"
            return it
        }(),
        {
            var it = Language(name: "Makefile", extensions: ["mk"])
            it.files = ["Makefile", "makefile", "GNUmakefile"]
            it.lineComments = marks("#")
            it.commentsStandApart = true
            it.quotes = [Quote("\""), Quote("'", standsApart: true)]
            it.keywords = words(
                "define else endef endif export ifdef ifeq ifndef ifneq include override unexport vpath")
            it.wordMarks = "-"
            return it
        }(),
    ]

    private static func markup(_ name: String, _ extensions: [String], holdsCode: Bool = false) -> Language {
        var it = Language(name: name, extensions: extensions)
        it.blockComment = Block("<!--", "-->")
        it.quotes = [Quote("\"", spansLines: true, escapes: false), Quote("'", spansLines: true, escapes: false)]
        it.form = .markup
        it.holdsCode = holdsCode
        return it
    }
}
