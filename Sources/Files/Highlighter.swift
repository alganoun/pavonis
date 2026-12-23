public enum TokenKind: Sendable { case keyword, type, function, string, number, comment }

/// A piece of the text that has a color of its own.
public struct Token: Equatable, Sendable {
    /// In UTF-16 units.
    public let range: Range<Int>
    public let kind: TokenKind

    public init(range: Range<Int>, kind: TokenKind) { (self.range, self.kind) = (range, kind) }
}

extension Language {
    /// In the order of the text, one after another. The rest is plain. In time linear with the text.
    public func tokens(in text: String) -> [Token] {
        var lexer = Lexer(language: self, units: Array(text.utf16))
        lexer.read()
        return lexer.tokens
    }
}

/// Reads UTF-16 units once, from the start to the end.
private struct Lexer {
    let language: Language
    let units: [UInt16]
    private(set) var tokens: [Token] = []
    private var at = 0
    /// For `new Payment(`.
    private var lastWord = ""

    init(language: Language, units: [UInt16]) {
        (self.language, self.units) = (language, units)
    }

    mutating func read() {
        switch language.form {
        case .code: code()
        case .markup: markup()
        case .markdown: markdown()
        }
    }

    // MARK: - Code

    private mutating func code() {
        while at < units.count {
            let unit = units[at]
            if let block = language.blockComment, has(block.open, at: at) {
                add(.comment, to: end(of: block.close, from: at + block.open.count))
            } else if language.lineComments.contains(where: { has($0, at: at) }),
                !language.commentsStandApart || at == 0 || isSpace(at - 1) || units[at - 1] == Self.semicolon
            {
                add(.comment, to: lineEnd(from: at))
            } else if let quote = language.quotes.first(where: { has($0.mark, at: at) }), let end = string(quote) {
                add(.string, to: end)
            } else if isDigit(unit) {
                number()
            } else if isLetter(at) || unit == Self.underscore || unit == Self.dollar && isMark(unit) {
                word()
            } else {
                // A backslash keeps the next character from opening a string or a comment, as in `/\/*/`.
                at += unit == Self.backslash ? 2 : 1
            }
        }
    }

    /// Where the string that opens here ends. Nil when it is none.
    private func string(_ quote: Language.Quote) -> Int? {
        if quote.standsApart, at > 0, isWordUnit(at - 1) { return nil }
        var end = at + quote.mark.count
        if quote.isCharacter {
            guard end < units.count else { return nil }
            if units[end] != Self.backslash {
                // One character, of one or two units.
                let close = end + (UTF16.isLeadSurrogate(units[end]) ? 2 : 1)
                return has(quote.mark, at: close) ? close + 1 : nil
            }
        }
        while end < units.count {
            if quote.escapes, units[end] == Self.backslash {
                end += 2
            } else if has(quote.mark, at: end) {
                return end + quote.mark.count
            } else if !quote.spansLines, units[end] == Self.newline {
                break
            } else {
                end += 1
            }
            // The longest escape of a character, `'\u{10FFFF}'`.
            if quote.isCharacter, end - at > 11 { return nil }
        }
        return quote.isCharacter ? nil : min(end, units.count)
    }

    /// With what follows its digits: `0xFF`, `1_000`, `2.5e-3`, `10px`.
    private mutating func number() {
        let isHex = at + 1 < units.count && units[at] == Self.zero && units[at + 1] | 0x20 == Self.x
        var end = at + 1
        while end < units.count {
            let unit = units[end]
            let isNextDigit = end + 1 < units.count && isDigit(units[end + 1])
            if isWordUnit(end) {
                end += 1
            } else if unit == Self.dot, isNextDigit {
                end += 2
            } else if unit == Self.plus || unit == Self.minus, !isHex, units[end - 1] | 0x20 == Self.e, isNextDigit {
                end += 2
            } else {
                break
            }
        }
        add(.number, to: end)
    }

    private mutating func word() {
        var end = at + 1
        while end < units.count, isWordUnit(end) || isMark(units[end]) { end += 1 }
        let word = String(decoding: units[at..<end], as: UTF16.self)
        if let kind = kind(of: word, end: end) { tokens.append(Token(range: at..<end, kind: kind)) }
        lastWord = word
        at = end
    }

    private func kind(of word: String, end: Int) -> TokenKind? {
        if isKey(end) { return .function }
        let known = language.anyCase ? word.lowercased() : word
        // Not `..` or `...`.
        let isMember = at > 0 && units[at - 1] == Self.dot && !(at > 1 && units[at - 2] == Self.dot)
        if !isMember, language.keywords.contains(known) { return .keyword }
        if language.types.contains(known) { return .type }
        let next = end < units.count ? units[end] : 0
        if language.capitalizedIsType, word.first?.isUppercase == true {
            if next == Self.dot { return nil }
            if next != Self.parenthesis || language.constructsByName || lastWord == "new" { return .type }
        }
        return next == Self.parenthesis ? .function : nil
    }

    private func isKey(_ end: Int) -> Bool {
        guard let mark = language.keyMark?.utf16.first else { return false }
        var next = end
        while next < units.count, units[next] == Self.space || units[next] == Self.tab { next += 1 }
        guard next < units.count, units[next] == mark else { return false }
        guard next + 1 < units.count else { return true }
        // Not `::` nor `==`.
        return units[next + 1] != mark && (!language.keyNeedsSpace || isSpace(next + 1))
    }

    // MARK: - Markup

    private mutating func markup() {
        while at < units.count {
            if let block = language.blockComment, has(block.open, at: at) {
                add(.comment, to: end(of: block.close, from: at + block.open.count))
            } else if units[at] == Self.less, at + 1 < units.count,
                isLetter(at + 1) || [Self.slash, Self.bang, Self.question].contains(units[at + 1])
            {
                tag()
            } else {
                at += 1
            }
        }
    }

    private mutating func tag() {
        at += 1
        let isClosing = units[at] == Self.slash
        while at < units.count, [Self.slash, Self.bang, Self.question].contains(units[at]) { at += 1 }
        let name = name()
        if !name.isEmpty { tokens.append(Token(range: at - name.utf16.count..<at, kind: .keyword)) }
        while at < units.count, units[at] != Self.greater, units[at] != Self.less {
            if let quote = language.quotes.first(where: { has($0.mark, at: at) }), let end = string(quote) {
                add(.string, to: end)
            } else if units[at] == Self.equals {
                at += 1
                // A value without quotes is plain.
                while at < units.count, isSpace(at) { at += 1 }
                while at < units.count, !isSpace(at), units[at] != Self.greater,
                    !language.quotes.contains(where: { has($0.mark, at: at) })
                {
                    at += 1
                }
            } else if isLetter(at) {
                let start = at
                if !self.name().isEmpty { tokens.append(Token(range: start..<at, kind: .function)) }
            } else {
                at += 1
            }
        }
        let isOpen = at < units.count && units[at] == Self.greater && units[at - 1] != Self.slash
        if isOpen, !isClosing { embedded(in: name.lowercased()) }
    }

    /// The name of a tag or of an attribute.
    private mutating func name() -> String {
        let start = at
        while at < units.count, isWordUnit(at) || [Self.minus, Self.colon, Self.dot].contains(units[at]) { at += 1 }
        return String(decoding: units[start..<at], as: UTF16.self)
    }

    /// What a `script` or a `style` holds is not markup: it has the colors of its own language.
    private mutating func embedded(in tag: String) {
        guard language.holdsCode, tag == "script" || tag == "style" else { return }
        let start = at + 1
        let close = Array("</\(tag)".utf16)
        var end = start
        while end < units.count, !has(close, at: end) { end += 1 }
        var inside = Lexer(language: tag == "script" ? .typeScript : .css, units: Array(units[start..<end]))
        inside.read()
        tokens += inside.tokens.map {
            Token(range: $0.range.lowerBound + start..<$0.range.upperBound + start, kind: $0.kind)
        }
        at = end
    }

    // MARK: - Markdown

    /// Line by line: a heading, a fenced block, else the code between backticks.
    private mutating func markdown() {
        while at < units.count {
            let end = lineEnd(from: at)
            let first = indented(at)
            if let fence = fence(at: first) {
                add(.string, from: first, to: closing(fence, after: end))
                at += 1
                continue
            }
            let level = run(of: Self.hash, at: first)
            if 1...6 ~= level, first + level == end || isSpace(first + level) {
                add(.keyword, from: first, to: end)
            } else {
                inlineCode(to: end)
            }
            at = end + 1
        }
    }

    /// After up to three spaces.
    private func indented(_ start: Int) -> Int {
        start + min(run(of: Self.space, at: start), 3)
    }

    private func fence(at start: Int) -> (mark: UInt16, length: Int)? {
        for mark in [Self.backtick, Self.tilde] {
            let length = run(of: mark, at: start)
            // With a backtick further on the line, it is code within the line.
            let rest = start + length..<lineEnd(from: start)
            if length >= 3, mark == Self.tilde || !units[rest].contains(mark) { return (mark, length) }
        }
        return nil
    }

    /// The end of the line that closes the block, else of the text.
    private func closing(_ fence: (mark: UInt16, length: Int), after opening: Int) -> Int {
        var end = opening
        while end < units.count {
            let start = indented(end + 1)
            end = lineEnd(from: end + 1)
            let length = run(of: fence.mark, at: start)
            if length >= fence.length, (start + length..<end).allSatisfy({ isSpace($0) }) { break }
        }
        return min(end, units.count)
    }

    private mutating func inlineCode(to end: Int) {
        while at < end {
            let length = run(of: Self.backtick, at: at)
            guard length > 0 else {
                at += units[at] == Self.backslash ? 2 : 1
                continue
            }
            var close = at + length
            while close < end {
                let other = run(of: Self.backtick, at: close)
                if other == length { break }
                close += max(other, 1)
            }
            if close < end { add(.string, to: close + length) } else { at += length }
        }
    }

    // MARK: - The units

    private mutating func add(_ kind: TokenKind, from start: Int? = nil, to end: Int) {
        let start = start ?? at
        let end = min(end, units.count)
        if start < end { tokens.append(Token(range: start..<end, kind: kind)) }
        at = end
    }

    private func has(_ mark: [UInt16], at start: Int) -> Bool {
        guard start + mark.count <= units.count else { return false }
        for offset in mark.indices where units[start + offset] != mark[offset] { return false }
        return true
    }

    /// After the next `mark`, else the end of the text.
    private func end(of mark: [UInt16], from start: Int) -> Int {
        var start = start
        while start < units.count, !has(mark, at: start) { start += 1 }
        return start + mark.count
    }

    private func lineEnd(from start: Int) -> Int {
        var end = start
        while end < units.count, units[end] != Self.newline { end += 1 }
        return end
    }

    private func run(of unit: UInt16, at start: Int) -> Int {
        var end = start
        while end < units.count, units[end] == unit { end += 1 }
        return end - start
    }

    /// Not an emoji: both halves of one are surrogates, which are no scalars.
    private func isLetter(_ index: Int) -> Bool {
        let unit = units[index]
        if unit < 128 { return 65...90 ~= unit || 97...122 ~= unit }
        return Unicode.Scalar(unit)?.properties.isAlphabetic == true
    }

    private func isDigit(_ unit: UInt16) -> Bool { 48...57 ~= unit }

    private func isWordUnit(_ index: Int) -> Bool {
        isLetter(index) || isDigit(units[index]) || units[index] == Self.underscore
    }

    private func isMark(_ unit: UInt16) -> Bool {
        language.wordMarks.utf16.contains(unit)
    }

    private func isSpace(_ index: Int) -> Bool {
        index >= units.count || [Self.space, Self.tab, Self.newline, 13].contains(units[index])
    }

    private static let tab: UInt16 = 9
    private static let newline: UInt16 = 10
    private static let space: UInt16 = 32
    private static let bang: UInt16 = 33
    private static let hash: UInt16 = 35
    private static let dollar: UInt16 = 36
    private static let parenthesis: UInt16 = 40
    private static let plus: UInt16 = 43
    private static let minus: UInt16 = 45
    private static let dot: UInt16 = 46
    private static let slash: UInt16 = 47
    private static let zero: UInt16 = 48
    private static let colon: UInt16 = 58
    private static let semicolon: UInt16 = 59
    private static let less: UInt16 = 60
    private static let equals: UInt16 = 61
    private static let greater: UInt16 = 62
    private static let question: UInt16 = 63
    private static let backslash: UInt16 = 92
    private static let underscore: UInt16 = 95
    private static let backtick: UInt16 = 96
    private static let e: UInt16 = 101
    private static let x: UInt16 = 120
    private static let tilde: UInt16 = 126
}
