import Foundation

/// A description or a comment of GitLab, as blocks that a view can draw. Foundation reads the syntax; here its answer is
/// put back into a tree, with what GitLab adds: its references, the addresses of its project and a bit of HTML.
public struct Markdown: Equatable, Sendable {
    public indirect enum Block: Equatable, Sendable {
        case heading(level: Int, AttributedString)
        case text(AttributedString)
        case image(Image)
        case code(String, language: String?)
        case quote([Block])
        case list([Item])
        case table(Table)
        case rule
    }

    public struct Item: Equatable, Sendable {
        public let marker: Marker
        public let blocks: [Block]

        public init(marker: Marker, blocks: [Block]) { (self.marker, self.blocks) = (marker, blocks) }
    }

    public enum Marker: Equatable, Sendable {
        case bullet
        case number(Int)
        /// A task box, with the line of the source that it is on, from 1: see `toggling`.
        case box(isDone: Bool, line: Int)
    }

    public struct Table: Equatable, Sendable {
        public let columns: [PresentationIntent.TableColumn.Alignment]
        public let header: [AttributedString]
        public let rows: [[AttributedString]]
    }

    public struct Image: Equatable, Sendable {
        public enum Source: Equatable, Sendable {
            /// A file of the project, read with the token.
            case upload(Upload)
            /// On a server that would learn who reads the ticket, so it is not asked.
            case web(URL)
        }

        public let source: Source
        public let alt: String

        public init(source: Source, alt: String) { (self.source, self.alt) = (source, alt) }
    }

    public struct Upload: Hashable, Sendable {
        public let secret: String
        public let name: String

        public init(secret: String, name: String) { (self.secret, self.name) = (secret, name) }
    }

    public let blocks: [Block]

    /// `page` is the web address of the project, where its relative links lead.
    public init(_ text: String, page: URL) {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .full
        options.appliesSourcePositionAttributes = true
        guard var parsed = try? AttributedString(markdown: text, options: options) else {
            blocks = [.text(AttributedString(text))]
            return
        }
        let boxes = Self.boxes(in: text, parsed)
        // With their positions, stretches of text that are one without them stay apart, as two tags of HTML do.
        parsed.markdownSourcePosition = nil
        let runs = parsed.runs.map { run in
            Run(
                text: String(parsed[run.range].characters),
                path: run.presentationIntent?.components.reversed() ?? [],
                intent: run.inlinePresentationIntent ?? [], link: run.link, image: run.imageURL)
        }
        blocks = Builder(page: page, boxes: boxes).blocks(runs[...], depth: 0)
    }

    /// The text with the task box of this line ticked or not, and nothing else changed. Nil when the line has no box.
    public static func toggling(boxAt line: Int, in text: String) -> String? {
        guard hasBox(at: line, in: Markdown(text, page: URL(filePath: "/")).blocks),
            case .box(let mark) = lineStarts(in: text)[line]
        else { return nil }
        var toggled = text
        toggled.replaceSubrange(mark...mark, with: text[mark] == " " ? "x" : " ")
        return toggled
    }

    private static func hasBox(at line: Int, in blocks: [Block]) -> Bool {
        blocks.contains { block in
            switch block {
            case .quote(let inside): hasBox(at: line, in: inside)
            case .list(let items):
                items.contains { item in
                    if case .box(_, line) = item.marker { true } else { hasBox(at: line, in: item.blocks) }
                }
            default: false
            }
        }
    }

    /// What a line starts with, after the marks of quotes and lists.
    private enum LineStart {
        /// A box, with the place of what is between its brackets.
        case box(mark: String.Index)
        /// A whole link reference definition. The parser takes it out of its paragraph, and then counts the lines of
        /// what follows as if it had never been there.
        case definition
    }

    /// By the number of the line. A line ends at `\n`, `\r\n` or `\r`, as the parser counts them.
    private static func lineStarts(in text: String) -> [Int: LineStart] {
        let lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }
        let definition =
            /\[(?:[^\[\]\\]|\\.)+\]:[ \t]*(?:<[^<>]*>|[^ \t<]+)(?:[ \t]+(?:"[^"]*"|'[^']*'|\([^()]*\)))?[ \t]*/
        var starts: [Int: LineStart] = [:]
        for (number, line) in zip(1..., lines) {
            // The first one is a byte order mark.
            let rest = line.drop { "\u{FEFF} \t>*+-.)0123456789".contains($0) }
            if rest.prefixMatch(of: /\[[ xX]\](?!:)/) != nil {
                starts[number] = .box(mark: rest.index(after: rest.startIndex))
            } else if rest.wholeMatch(of: definition) != nil {
                starts[number] = .definition
            }
        }
        return starts
    }

    /// The line of the box of each list item that has one, by the identity of the item. The source must have the box
    /// there: `\[ ]` reads as one, and is not one.
    private static func boxes(in text: String, _ parsed: AttributedString) -> [Int: Int] {
        let starts = lineStarts(in: text)
        var lines: [Int: Int] = [:]
        var seen: Set<Int> = []
        for run in parsed.runs {
            for component in run.presentationIntent?.components ?? [] {
                // The first run of an item says where it starts.
                guard case .listItem = component.kind, seen.insert(component.identity).inserted,
                    var line = run.markdownSourcePosition?.startLine
                else { continue }
                while case .definition = starts[line] { line += 1 }
                if case .box = starts[line] { lines[component.identity] = line }
            }
        }
        return lines
    }
}

/// A stretch of text that the parser read, with the blocks that hold it from the outermost.
private struct Run {
    var text: String
    let path: [PresentationIntent.IntentType]
    let intent: InlinePresentationIntent
    let link: URL?
    let image: URL?

    func block(_ depth: Int) -> PresentationIntent.IntentType? { path.indices.contains(depth) ? path[depth] : nil }
}

/// What a paragraph holds: an image cuts its text in two.
private enum Piece {
    case text(AttributedString)
    case image(Markdown.Image)
}

private struct Builder {
    let page: URL
    /// The line of the box of a list item, by its identity.
    let boxes: [Int: Int]

    /// Blocks nested deeper than this are shown as text: a view for each level would end the stack.
    private static let deepest = 32

    func blocks(_ runs: ArraySlice<Run>, depth: Int) -> [Markdown.Block] {
        groups(runs, at: depth).flatMap { group -> [Markdown.Block] in
            // Without a block of its own, it is HTML.
            guard let block = group.first?.block(depth), depth < Self.deepest else { return paragraph(group) }
            switch block.kind {
            case .header(let level):
                let text = line(group)
                return text.characters.isEmpty ? [] : [.heading(level: level, text)]
            case .codeBlock(let language):
                var code = group.map(\.text).joined()
                if code.hasSuffix("\n") { code.removeLast() }
                return [.code(code, language: language)]
            case .thematicBreak: return [.rule]
            case .blockQuote: return [.quote(blocks(group, depth: depth + 1))]
            case .unorderedList: return [.list(items(group, depth: depth + 1, isNumbered: false))]
            case .orderedList: return [.list(items(group, depth: depth + 1, isNumbered: true))]
            case .table(let columns): return [.table(table(group, columns: columns.map(\.alignment), depth: depth + 1))]
            default: return paragraph(group)
            }
        }
    }

    /// The runs of each block at `depth`, in their order.
    private func groups(_ runs: ArraySlice<Run>, at depth: Int) -> [ArraySlice<Run>] {
        var groups: [ArraySlice<Run>] = []
        var start = runs.startIndex
        for index in runs.indices.dropFirst()
        where runs[index].block(depth)?.identity != runs[start].block(depth)?.identity {
            groups.append(runs[start..<index])
            start = index
        }
        if start < runs.endIndex { groups.append(runs[start...]) }
        return groups
    }

    private func items(_ runs: ArraySlice<Run>, depth: Int, isNumbered: Bool) -> [Markdown.Item] {
        groups(runs, at: depth).map { item in
            var content = Array(item)
            var marker = Markdown.Marker.bullet
            let own = content.first?.block(depth)
            if isNumbered, case .listItem(let number) = own?.kind { marker = .number(number) }
            // A task box stays as text at the start of its item.
            if let first = content.first, first.intent.isEmpty, first.link == nil,
                first.block(depth + 1)?.kind == .paragraph,
                let box = first.text.prefixMatch(of: /\[([ xX])\](?: |$)/),
                let line = own.flatMap({ boxes[$0.identity] })
            {
                marker = .box(isDone: box.1 != " ", line: line)
                content[0].text.removeSubrange(box.range)
            }
            return Markdown.Item(marker: marker, blocks: blocks(content[...], depth: depth + 1))
        }
    }

    /// Empty cells and rows have no run, so each one is put by its numbers.
    private func table(
        _ runs: ArraySlice<Run>, columns: [PresentationIntent.TableColumn.Alignment], depth: Int
    ) -> Markdown.Table {
        let empty = columns.map { _ in AttributedString() }
        var header = empty
        var rows: [[AttributedString]] = []
        for cell in groups(runs, at: depth + 1) {
            guard case .tableCell(let column) = cell.first?.block(depth + 1)?.kind, columns.indices.contains(column)
            else { continue }
            if case .tableRow(let number) = cell.first?.block(depth)?.kind, number > 0 {
                while rows.count < number { rows.append(empty) }
                rows[number - 1][column] = line(cell)
            } else {
                header[column] = line(cell)
            }
        }
        return Markdown.Table(columns: columns, header: header, rows: rows)
    }

    private func paragraph(_ runs: ArraySlice<Run>) -> [Markdown.Block] {
        pieces(runs, splittingAtImages: true).compactMap { piece in
            switch piece {
            case .image(let image): return .image(image)
            case .text(let text):
                let text = trimmed(text)
                return text.characters.isEmpty ? nil : .text(text)
            }
        }
    }

    /// The text of a heading or a cell, where an image is a link.
    private func line(_ runs: ArraySlice<Run>) -> AttributedString {
        var line = AttributedString()
        for case .text(let text) in pieces(runs, splittingAtImages: false) { line += text }
        return trimmed(line)
    }

    private func trimmed(_ text: AttributedString) -> AttributedString {
        let characters = text.characters
        guard let first = characters.firstIndex(where: { !$0.isWhitespace }),
            let last = characters.lastIndex(where: { !$0.isWhitespace })
        else { return AttributedString() }
        return AttributedString(text[first...last])
    }

    private func pieces(_ runs: ArraySlice<Run>, splittingAtImages: Bool) -> [Piece] {
        var pieces: [Piece] = []
        var text = AttributedString()
        var followsImage = false

        func append(image address: URL?, _ written: String, alt: String, link: URL?) {
            let url = address ?? self.address(written)
            if splittingAtImages, link == nil, let url {
                pieces.append(.text(text))
                pieces.append(.image(Markdown.Image(source: source(of: url), alt: alt)))
                text = AttributedString()
            } else {
                add(alt.isEmpty ? "image" : alt, [], link: link.map { self.address($0.relativeString) } ?? url, &text)
            }
        }

        for run in runs {
            if !run.intent.isDisjoint(with: [.inlineHTML, .blockHTML]) {
                for part in HTML.parts(of: run.text) {
                    switch part {
                    case .text(let written): addReferences(written, run.intent, &text)
                    case .lineBreak: add("\n", [], link: nil, &text)
                    case .image(let source, let alt): append(image: nil, source, alt: alt, link: run.link)
                    }
                }
                followsImage = false
            } else if let image = run.image {
                let alt = run.text == "\u{FFFC}" ? "" : run.text
                append(image: nil, image.relativeString, alt: alt, link: run.link)
                followsImage = true
            } else {
                var written = run.text.replacing("\u{FFFC}", with: "image")
                // GitLab writes the size of an image after it.
                if followsImage {
                    written.trimPrefix(/\{\s*(?:(?:width|height)="?[0-9.]+(?:px|%)?"?\s*)+\}/)
                }
                followsImage = false
                if let link = run.link {
                    add(written, run.intent, link: address(link.relativeString), &text)
                } else {
                    addReferences(written, run.intent, &text)
                }
            }
        }
        pieces.append(.text(text))
        return pieces
    }

    /// Only the style and the link are kept: the rest says where the text was, which its block says now.
    private func add(
        _ written: some StringProtocol, _ intent: InlinePresentationIntent, link: URL?, _ text: inout AttributedString
    ) {
        guard !written.isEmpty else { return }
        var added = AttributedString(String(written))
        let style = intent.intersection([.emphasized, .stronglyEmphasized, .code, .strikethrough])
        if !style.isEmpty { added.inlinePresentationIntent = style }
        added.link = link
        text += added
    }

    /// `#12`, `!328` and those of another project become links, but not in code.
    private func addReferences(_ written: String, _ intent: InlinePresentationIntent, _ text: inout AttributedString) {
        guard !intent.contains(.code) else { return add(written, intent, link: nil, &text) }
        var done = written.startIndex
        for match in written.matches(of: /[#!]([1-9][0-9]*)/) {
            if let next = written[match.range.upperBound...].first, next.isLetter || next.isNumber || next == "_" {
                continue
            }
            // The path of another project is written just before the sign.
            var start = match.range.lowerBound
            while start > done {
                let before = written.index(before: start)
                let character = written[before]
                guard character.isLetter || character.isNumber || "_.-/".contains(character) else { break }
                start = before
            }
            let path = written[start..<match.range.lowerBound].drop { ".-".contains($0) }
            let project = path.wholeMatch(of: /[^\/]+(?:\/[^\/]+)+/) == nil ? nil : String(path)
            if project == nil {
                let before = written[..<match.range.lowerBound].last ?? text.characters.last
                if let before, before.isLetter || before.isNumber || before == "/" || before == "&" { continue }
            }
            let linked = project == nil ? match.range.lowerBound : path.startIndex
            let kind = written[match.range.lowerBound] == "#" ? "issues" : "merge_requests"
            let root = project.flatMap { URL(string: "/" + $0, relativeTo: page)?.absoluteURL } ?? page
            add(written[done..<linked], intent, link: nil, &text)
            add(
                written[linked..<match.range.upperBound], intent,
                link: root.appending(path: "-/\(kind)/\(match.1)"), &text)
            done = match.range.upperBound
        }
        add(written[done...], intent, link: nil, &text)
    }

    /// Where a link leads, as a browser would read it from a file of the project. Nil for an anchor and for anything but
    /// the web.
    private func address(_ link: String) -> URL? {
        guard !link.hasPrefix("#") else { return nil }
        let url =
            if link.wholeMatch(of: /\/uploads\/[0-9a-f]{32}\/.+/) != nil {
                URL(string: page.absoluteString + link)
            } else {
                URL(string: link, relativeTo: URL(string: page.absoluteString + "/-/blob/HEAD/"))?.absoluteURL
            }
        guard let url, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    private func source(of url: URL) -> Markdown.Image.Source {
        let parts = url.pathComponents
        guard url.host()?.lowercased() == page.host()?.lowercased(), url.port == page.port, parts.count >= 4,
            parts[parts.count - 3] == "uploads"
        else { return .web(url) }
        let (before, secret, name) = (Array(parts.dropLast(3)), parts[parts.count - 2], parts[parts.count - 1])
        let isByNumber =
            before.count == 4 && before[1] == "-" && before[2] == "project" && Int(before[3]) != nil
        guard before == page.pathComponents || isByNumber, secret.wholeMatch(of: /[0-9a-f]{32}/) != nil,
            ![".", ".."].contains(name), !name.contains("/")
        else { return .web(url) }
        return .upload(Markdown.Upload(secret: secret, name: name))
    }
}

/// The HTML that people write in Markdown: line breaks and images are kept, and the text of the other tags.
private enum HTML {
    enum Part {
        case text(String)
        case lineBreak
        case image(source: String, alt: String)
    }

    static func parts(of written: String) -> [Part] {
        let html = written.replacing(/<!--(?s:.*?)(?:-->|$)|<![^>]*>/, with: "").replacing(/[ \t]*\n\s*/, with: "\n")
        let tag =
            /<(\/?)([A-Za-z][A-Za-z0-9\-]*)((?:\s+[^\s"'<>\/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'<>]+))?)*)\s*\/?>/
        var parts: [Part] = []
        var done = html.startIndex
        for match in html.matches(of: tag) {
            parts.append(.text(decoded(html[done..<match.range.lowerBound])))
            done = match.range.upperBound
            switch match.2.lowercased() {
            case "br": parts.append(.lineBreak)
            case "img" where match.1.isEmpty:
                let attributes = attributes(of: match.3)
                if let source = attributes["src"] {
                    parts.append(.image(source: source, alt: attributes["alt"] ?? ""))
                }
            default: break
            }
        }
        parts.append(.text(decoded(html[done...])))
        return parts
    }

    private static func attributes(of written: Substring) -> [String: String] {
        let attribute = /([^\s"'<>\/=]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+))/
        return Dictionary(
            written.matches(of: attribute).map { match in
                (match.1.lowercased(), decoded(match.2 ?? match.3 ?? match.4 ?? ""))
            }, uniquingKeysWith: { first, _ in first })
    }

    private static func decoded(_ text: Substring) -> String {
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}"]
        return String(
            text.replacing(/&(#[0-9]+|#[xX][0-9A-Fa-f]+|[A-Za-z]+);/) { match in
                let name = match.1
                if let character = named[String(name)] { return character }
                let number =
                    name.hasPrefix("#x") || name.hasPrefix("#X")
                    ? UInt32(name.dropFirst(2), radix: 16) : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
                return number.flatMap(Unicode.Scalar.init).map { String($0) } ?? String(match.0)
            })
    }
}
