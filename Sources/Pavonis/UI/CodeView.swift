import AppKit
import Files
import SwiftUI

/// Where the reader is in a file.
struct TextPlace: Equatable {
    var path: String
    var origin: CGPoint
    var selection: NSRange
}

/// The text of a file, to read, select and copy: an AppKit view.
struct CodeView: NSViewRepresentable {
    let document: TextDocument
    let place: TextPlace?
    /// Told where the reader is when the text leaves the screen.
    let keep: (TextPlace) -> Void
    let copy: (String) -> Void
    /// Esc.
    let leave: () -> Void

    func makeNSView(context: Context) -> CodeContainer {
        let view = CodeContainer()
        view.pending = place?.path == document.path ? place : nil
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: CodeContainer, context: Context) {
        (view.keep, view.text.copyText, view.text.leave) = (keep, copy, leave)
        view.show(document)
    }

    static func dismantleNSView(_ view: CodeContainer, coordinator: ()) {
        if let place = view.place { view.keep(place) }
    }
}

/// A read-only text whose copies go where the window says.
final class CodeTextView: NSTextView {
    var copyText: (String) -> Void = { _ in }
    var leave: () -> Void = {}
    override func copy(_ sender: Any?) {
        let selected = selectedRange()
        if selected.length > 0 { copyText((string as NSString).substring(with: selected)) }
    }

    /// AppKit scrolls then to the line that it had at the top, without the space above the first one. No line of ours
    /// moves in a resize.
    override func viewDidEndLiveResize() {
        let origin = enclosingScrollView?.contentView.bounds.origin
        super.viewDidEndLiveResize()
        if let origin, let scroll = enclosingScrollView {
            scroll.contentView.scroll(to: origin)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\u{1b}" { leave() } else { super.keyDown(with: event) }
    }
}

/// The numbers of the lines, which stay in place when the text scrolls sideways.
final class CodeContainer: NSView {
    let text: CodeTextView
    private let scroll = NSScrollView()
    private let container: NSTextContainer
    private let gutter = LineNumbers()
    private(set) var document: TextDocument?
    private var lines = TextLines([])
    var keep: (TextPlace) -> Void = { _ in }
    /// Put back once the view has a size.
    var pending: TextPlace?

    override var isFlipped: Bool { true }

    init() {
        let storage = NSTextStorage()
        // Contiguous: else TextKit guesses the height of what it has not laid out, at less than half of ours, and a
        // scroll lands on another line.
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let endless = CGFloat.greatestFiniteMagnitude
        container = NSTextContainer(size: CGSize(width: endless, height: endless))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        text = CodeTextView(frame: .zero, textContainer: container)
        super.init(frame: .zero)
        configureText()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        addSubview(scroll)
        addSubview(gutter)
        gutter.owner = self
        gutter.clipsToBounds = true
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func configureText() {
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = false
        text.drawsBackground = false
        text.usesFontPanel = false
        text.usesFindBar = false
        text.isAutomaticLinkDetectionEnabled = false
        text.isAutomaticDataDetectionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isContinuousSpellCheckingEnabled = false
        text.isGrammarCheckingEnabled = false
        text.smartInsertDeleteEnabled = false
        text.isHorizontallyResizable = true
        text.isVerticallyResizable = true
        text.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainerInset = CGSize(width: 0, height: Theme.Files.codeTop)
    }

    override func layout() {
        super.layout()
        let width = gutterWidth
        scroll.frame = CGRect(x: width, y: 0, width: max(bounds.width - width, 0), height: bounds.height)
        // Asked for before the text gets the width of the room: a view as wide as the room without the vertical bar
        // would need the other bar too.
        let needed = text.layoutManager?.usedRect(for: container).width ?? 0
        let bar = NSScroller.scrollerWidth(for: .regular, scrollerStyle: scroll.scrollerStyle)
        let isOverlay = scroll.scrollerStyle == .overlay
        scroll.hasHorizontalScroller = needed > scroll.bounds.width - (isOverlay ? 0 : bar)
        scroll.tile()
        text.minSize = scroll.contentSize
        text.sizeToFit()
        // Not beside the bar at the bottom, where there is no line.
        gutter.frame = CGRect(x: 0, y: 0, width: width, height: scroll.contentSize.height)
        if let pending, bounds.height > 0 {
            self.pending = nil
            restore(pending)
        }
        gutter.needsDisplay = true
    }

    /// Where the text starts, which grows with the numbers of more than three digits.
    private var gutterWidth: CGFloat {
        Theme.Files.codeX + CGFloat(max(String(lines.count).count - 3, 0)) * LineNumbers.digit
    }

    var place: TextPlace? {
        document.map {
            TextPlace(path: $0.path, origin: scroll.contentView.bounds.origin, selection: text.selectedRange())
        }
    }

    private func restore(_ place: TextPlace) {
        if NSMaxRange(place.selection) <= lines.length { text.setSelectedRange(place.selection) }
        scrollTo(place.origin)
    }

    /// All of the text, by characters, as soon as it changes. Left to whatever asks by place, a view that already
    /// held a text takes a time that grows as the square of the lines: 7 s to reach the end of 2 MB, for 0.3 s.
    private func layOut() {
        text.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: 0, length: lines.length))
        text.sizeToFit()
    }

    private func scrollTo(_ origin: CGPoint) {
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// The line at the top of what is in sight, and how far it is scrolled past.
    var topLine: (line: Int, past: CGFloat) {
        let y = scroll.contentView.bounds.minY - Theme.Files.codeTop
        guard y > 0, let layout = text.layoutManager, let container = text.textContainer, lines.length > 0 else {
            return (0, min(y, 0))
        }
        let glyph = layout.glyphIndex(for: CGPoint(x: 0, y: y), in: container)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return (lines.line(at: layout.characterIndexForGlyph(at: glyph)), y - fragment.minY)
    }

    /// Where the top of a line is, in the text view.
    private func top(of line: Int) -> CGFloat {
        guard let layout = text.layoutManager, lines.length > 0 else { return Theme.Files.codeTop }
        let glyph = layout.glyphIndexForCharacter(at: min(lines.start(of: line), lines.length - 1))
        return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + Theme.Files.codeTop
    }

    func show(_ new: TextDocument) {
        guard let storage = text.textStorage else { return }
        let old = document
        document = new
        text.setAccessibilityLabel("Contenu de \((new.path as NSString).lastPathComponent)")
        guard let old, old.path == new.path else {
            // At the top before the text comes: else TextKit lays it out down to where the file before was.
            text.setSelectedRange(NSRange(location: 0, length: 0))
            scroll.contentView.scroll(to: .zero)
            storage.setAttributedString(NSAttributedString(string: new.file.text, attributes: Self.plain))
            lines = TextLines(Array(new.file.text.utf16))
            color(new.tokens[...], in: storage)
            layOut()
            redraw()
            return
        }
        guard old.file.text != new.file.text else { return }
        update(storage, from: old, to: new)
    }

    /// Only the lines that differ are replaced. The line at the top stays there, and the selection stays, unless they
    /// were changed.
    private func update(_ storage: NSTextStorage, from old: TextDocument, to new: TextDocument) {
        let change = TextChange(from: old.file.text, to: new.file.text)
        let top = topLine
        let x = scroll.contentView.bounds.minX
        let selection = change.selection(text.selectedRange())
        let part = (new.file.text as NSString).substring(with: change.newRange)
        storage.beginEditing()
        storage.replaceCharacters(in: change.oldRange, with: NSAttributedString(string: part, attributes: Self.plain))
        let colors = change.colors(from: old.tokens, to: new.tokens)
        storage.addAttribute(.foregroundColor, value: Self.ink(nil), range: colors.range)
        color(colors.tokens, in: storage)
        storage.endEditing()
        lines = change.newLines
        layOut()
        text.setSelectedRange(selection ?? NSRange(location: min(change.newRange.location, lines.length), length: 0))
        redraw()
        let line = change.line(top.line)
        scrollTo(CGPoint(x: x, y: max(self.top(of: line) + top.past, 0)))
    }

    private func redraw() {
        needsLayout = true
        gutter.needsDisplay = true
    }

    private func color(_ tokens: ArraySlice<Token>, in storage: NSTextStorage) {
        storage.beginEditing()
        for token in tokens {
            storage.addAttribute(
                .foregroundColor, value: Self.ink(token.kind),
                range: NSRange(location: token.range.lowerBound, length: token.range.count))
        }
        storage.endEditing()
    }

    @objc private func scrolled() { gutter.needsDisplay = true }

    private static func ink(_ kind: TokenKind?) -> NSColor {
        NSColor(kind.map(Theme.Files.ink) ?? Theme.text)
    }

    /// Every line has the same height, whatever its letters, so that the numbers are beside them.
    private static let plain: [NSAttributedString.Key: Any] = {
        let font = Typeface.nsCode(Theme.TextSize.body)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Theme.Files.line
        style.maximumLineHeight = Theme.Files.line
        style.lineBreakMode = .byClipping
        let natural = NSLayoutManager().defaultLineHeight(for: font)
        return [
            .font: font, .paragraphStyle: style, .foregroundColor: NSColor(Theme.text),
            .baselineOffset: (Theme.Files.line - natural) / 2,
        ]
    }()

    /// The numbers of the lines in sight.
    func numbers() -> [(number: Int, middle: CGFloat)] {
        let origin = scroll.contentView.bounds.minY
        let first = topLine.line
        var found: [(number: Int, middle: CGFloat)] = []
        var line = first
        while line < lines.count {
            let y = (lines.length == 0 ? Theme.Files.codeTop : top(of: line)) - origin
            guard y < gutter.bounds.height else { break }
            found.append((line + 1, y + Theme.Files.line / 2))
            line += 1
        }
        return found
    }
}

private final class LineNumbers: NSView {
    weak var owner: CodeContainer?

    static let font = Typeface.nsCode(Theme.Files.numberSize)
    static let digit = ("0" as NSString).size(withAttributes: [.font: font]).width

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.font, .foregroundColor: NSColor(Theme.Files.number),
        ]
        for line in owner?.numbers() ?? [] {
            let text = "\(line.number)" as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(x: bounds.width - Theme.Files.numberGap - size.width, y: line.middle - size.height / 2),
                withAttributes: attributes)
        }
    }
}
