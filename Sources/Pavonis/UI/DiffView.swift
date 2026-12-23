import AppKit
import Files
import SwiftUI

/// A diff, to read, select and copy: an AppKit view.
struct DiffView: NSViewRepresentable {
    let diff: BranchReview.Diff
    /// The lines that the guide points at.
    var pointed: Set<ReviewGuide.Line> = []
    var jump: BranchReview.Jump?
    /// The rows that have a note.
    var noted: Set<Int> = []
    /// Where the open note is written.
    var card: DiffContainer.Card?
    /// Opens the note of a row.
    var note: (Int) -> Void = { _ in }
    /// What the card holds. Asked for once for each note. Nil for a diff without notes.
    var cardContent: (() -> NoteCard)?
    let place: TextPlace?
    /// The row to start at, without a place.
    var start = 0
    /// Whether the diff has the keys of the page. False when a list beside it has them.
    var takesKeys = false
    /// Told where the reader is when the diff leaves the screen.
    let keep: (TextPlace) -> Void
    let copy: (String) -> Void
    /// Esc.
    let leave: () -> Void
    var review: ((ReviewKey) -> Void)?

    func makeNSView(context: Context) -> DiffContainer {
        let view = DiffContainer()
        // One from before is not made again.
        view.jump = jump
        updateNSView(view, context: context)
        if cardContent != nil { view.offerNotes() }
        if let place { view.pending = place.path == diff.shown.key ? place : nil } else { view.start(at: start) }
        return view
    }

    func updateNSView(_ view: DiffContainer, context: Context) {
        (view.keep, view.text.copyText, view.text.leave, view.note) = (keep, copy, leave, note)
        view.text.review = review.map { review in
            { [weak view] key in if key == .note { view?.noteAtCursor() } else { review(key) } }
        }
        view.show(diff)
        (view.pointed, view.noted) = (pointed, noted)
        if let jump, jump != view.jump {
            view.jump = jump
            view.go(to: jump.line)
        }
        if let cardContent { view.show(card, cardContent) }
        if takesKeys, !view.takesKeys {
            // SwiftUI is still putting the window together.
            DispatchQueue.main.async { view.window?.makeFirstResponder(view.text) }
        }
        view.takesKeys = takesKeys
    }

    static func dismantleNSView(_ view: DiffContainer, coordinator: ()) {
        if let place = view.place { view.keep(place) }
    }
}

/// The text scrolls over the backgrounds of its rows. Their numbers and signs are left of it, so that they stay when
/// it scrolls sideways.
final class DiffContainer: NSView {
    let text = CodeTextView.reading()
    fileprivate let scroll = NSScrollView()
    private let backdrop = DiffRows(isOver: false)
    /// Over the text: a selection without the keys is not seen through, and would hide them.
    private let headings = DiffRows(isOver: true)
    private(set) var diff: BranchReview.Diff?
    /// The top of each row, then the bottom of the last one: their heights are fixed, so no question to TextKit.
    private(set) var tops: [CGFloat] = [0]
    var keep: (TextPlace) -> Void = { _ in }
    var pointed: Set<ReviewGuide.Line> = [] {
        didSet { if pointed != oldValue { redraw() } }
    }
    var noted: Set<Int> = [] {
        didSet { if noted != oldValue { redraw() } }
    }
    var note: (Int) -> Void = { _ in }
    /// The row under the mouse, which shows its « + » also when it does not change.
    fileprivate private(set) var hovered: Int? {
        didSet { if hovered != oldValue { redraw() } }
    }

    /// Where the open note is written.
    struct Card: Equatable {
        let note: UUID
        /// Nil when its line is gone: the card then stays at the top.
        let row: Int?
        /// A new number brings the line in sight again.
        var opening = 0
    }
    private(set) var card: Card?
    private(set) var cardView: NSView?

    /// The last one that was made.
    var jump: BranchReview.Jump?
    /// Put back once the view has a size.
    var pending: TextPlace?
    /// Whether it has the keys of its page, as it was told last.
    var takesKeys = false

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        text.textContainerInset = .zero
        // Else a font with leading would make a row higher than it is counted.
        text.layoutManager?.usesFontLeading = false
        text.copied = { [weak self] in self?.diff?.text.code(in: $0) ?? "" }
        // Seen through and without its own ink: else macOS shows the clear letters of a heading beside the drawn ones.
        text.selectedTextAttributes = [
            .backgroundColor: NSColor.selectedTextBackgroundColor.withAlphaComponent(Theme.Changes.selection)
        ]
        scroll.hold(text)
        addSubview(backdrop)
        addSubview(scroll)
        addSubview(headings)
        for rows in [backdrop, headings] { (rows.owner, rows.clipsToBounds) = (self, true) }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
    }

    /// For a diff that can have notes.
    func offerNotes() {
        text.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Écrire une note sur la ligne du curseur") { [weak self] in
                self?.noteAtCursor()
                return true
            }
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let x = Theme.Changes.codeX + 2 * shift
        scroll.frame = CGRect(x: x, y: 0, width: max(bounds.width - x, 0), height: bounds.height)
        scroll.fit(text)
        backdrop.frame = CGRect(x: 0, y: 0, width: bounds.width, height: scroll.contentSize.height)
        // Not over the bar at the right.
        headings.frame = CGRect(x: 0, y: 0, width: x + scroll.contentSize.width, height: scroll.contentSize.height)
        if let pending, bounds.height > 0 {
            self.pending = nil
            restore(pending)
        }
        placeCard()
        redraw()
    }

    /// What each column of numbers takes over its usual room.
    fileprivate var shift: CGFloat {
        CGFloat(max((diff?.text.digits ?? 0) - Theme.Changes.digits, 0)) * LineNumbers.digit
    }

    var place: TextPlace? {
        diff.map {
            TextPlace(path: $0.shown.key, origin: scroll.contentView.bounds.origin, selection: text.selectedRange())
        }
    }

    /// Puts a row at the top once the view has a size.
    func start(at row: Int) {
        guard let diff, diff.text.rows.indices.contains(row) else { return }
        pending = TextPlace(
            path: diff.shown.key, origin: CGPoint(x: 0, y: tops[row]),
            selection: NSRange(location: diff.text.starts[row], length: 0))
    }

    private func restore(_ place: TextPlace) {
        if NSMaxRange(place.selection) <= (diff?.text.starts.last ?? 0) { text.setSelectedRange(place.selection) }
        scrollTo(place.origin)
    }

    private func scrollTo(_ origin: CGPoint) {
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    /// Selects a line and puts it in the middle of what is in sight.
    func go(to line: ReviewGuide.Line) {
        guard let diff, let row = diff.text.rows.firstIndex(where: { $0.line == line }) else { return }
        let start = diff.text.starts[row]
        text.setSelectedRange(NSRange(location: start, length: diff.text.starts[row + 1] - start - 1))
        let height = scroll.contentView.bounds.height
        let y = (tops[row] + tops[row + 1] - height) / 2
        scrollTo(CGPoint(x: 0, y: max(min(y, tops[tops.count - 1] - height), 0)))
    }

    /// The row at this height of the text.
    private func row(atHeight y: CGFloat) -> Int {
        var (low, high) = (0, max(tops.count - 2, 0))
        while low < high {
            let middle = (low + high + 1) / 2
            if tops[middle] <= y { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The row at the top of what is in sight, and how far it is scrolled past.
    var topRow: (row: Int, past: CGFloat) {
        let y = scroll.contentView.bounds.minY
        let found = row(atHeight: y)
        return (found, y - tops[found])
    }

    /// The rows in sight, each with its place in this view.
    func rowsInSight() -> [(row: Int, y: CGFloat, height: CGFloat)] {
        let origin = scroll.contentView.bounds.minY
        var found: [(row: Int, y: CGFloat, height: CGFloat)] = []
        var row = row(atHeight: origin)
        while row < tops.count - 1, tops[row] - origin < backdrop.bounds.height {
            found.append((row, tops[row] - origin, tops[row + 1] - tops[row]))
            row += 1
        }
        return found
    }

    func show(_ new: BranchReview.Diff) {
        guard let storage = text.textStorage, new != diff else { return }
        let old = diff
        diff = new
        text.setAccessibilityLabel(Self.label(new.shown))
        var tops: [CGFloat] = [0]
        tops.reserveCapacity(new.text.rows.count + 1)
        for row in new.text.rows { tops.append(tops[tops.count - 1] + Look(row.kind).height) }

        // The reader keeps their line only when they look at the same thing.
        guard let old, old.shown == new.shown else {
            self.tops = tops
            // At the top before the text comes: else TextKit lays it out down to where the one before was.
            text.setSelectedRange(NSRange(location: 0, length: 0))
            scroll.contentView.scroll(to: .zero)
            storage.beginEditing()
            storage.setAttributedString(NSAttributedString(string: new.text.string))
            style(0..<new.text.rows.count, of: new.text, in: storage)
            paint(NSRange(location: 0, length: storage.length), new.text.tokens[...], of: new.text, in: storage)
            storage.endEditing()
            // AppKit moves it to the end with the text.
            text.setSelectedRange(NSRange(location: 0, length: 0))
            layOut()
            return
        }
        let change = TextChange(from: old.text.string, to: new.text.string)
        let top = topRow
        let x = scroll.contentView.bounds.minX
        let selection = change.selection(text.selectedRange())
        self.tops = tops
        storage.beginEditing()
        storage.replaceCharacters(
            in: change.oldRange, with: (new.text.string as NSString).substring(with: change.newRange))
        let colors = change.colors(from: old.text.tokens, to: new.text.tokens)
        paint(colors.range, colors.tokens, of: new.text, in: storage)
        let (before, after) = (old.text.rows, new.text.rows)
        style(change.lead..<max(after.count - change.trail, change.lead), of: new.text, in: storage)
        // A line that reads the same can be a row of another kind, such as the name of a file in a list of files.
        let kept =
            (0..<change.lead).map { ($0, $0) }
            + (0..<change.trail).map { (before.count - 1 - $0, after.count - 1 - $0) }
        for (one, other) in kept
        where one >= 0 && other >= 0 && Look(before[one].kind) != Look(after[other].kind) {
            style(other..<other + 1, of: new.text, in: storage)
            let line = NSRange(
                location: new.text.starts[other], length: new.text.starts[other + 1] - new.text.starts[other])
            paint(line, new.text.tokens.filter { line.contains($0.range.lowerBound) }[...], of: new.text, in: storage)
        }
        storage.endEditing()
        layOut()
        text.setSelectedRange(selection ?? NSRange(location: min(change.newRange.location, storage.length), length: 0))
        let row = min(max(change.line(top.row), 0), tops.count - 1)
        scrollTo(CGPoint(x: x, y: max(tops[row] + top.past, 0)))
    }

    /// All of the text, by characters, as soon as it changes, as `CodeContainer` does.
    private func layOut() {
        text.layoutManager?.ensureLayout(
            forCharacterRange: NSRange(location: 0, length: text.textStorage?.length ?? 0))
        text.sizeToFit()
        needsLayout = true
        redraw()
    }

    /// Sets the font and the height of these rows.
    private func style(_ rows: Range<Int>, of diff: DiffText, in storage: NSTextStorage) {
        var first = rows.lowerBound
        while first < rows.upperBound {
            let look = Look(diff.rows[first].kind)
            var end = first + 1
            while end < rows.upperBound, Look(diff.rows[end].kind) == look { end += 1 }
            storage.addAttributes(
                look.attributes,
                range: NSRange(location: diff.starts[first], length: diff.starts[end] - diff.starts[first]))
            first = end
        }
    }

    /// The colors of a part of the text: those of its rows, then those of the code.
    private func paint(_ range: NSRange, _ tokens: ArraySlice<Token>, of diff: DiffText, in storage: NSTextStorage) {
        guard range.length > 0, !diff.rows.isEmpty else { return }
        var row = diff.row(at: range.location)
        while row < diff.rows.count, diff.starts[row] < NSMaxRange(range) {
            let line = NSRange(location: diff.starts[row], length: diff.starts[row + 1] - diff.starts[row])
            storage.addAttribute(
                .foregroundColor, value: Look(diff.rows[row].kind).ink, range: NSIntersectionRange(line, range))
            row += 1
        }
        for token in tokens {
            storage.addAttribute(
                .foregroundColor, value: NSColor(Theme.Files.ink(token.kind)),
                range: NSRange(location: token.range.lowerBound, length: token.range.count))
        }
    }

    @objc private func scrolled() {
        hovered = nil
        placeCard()
        redraw()
    }

    // MARK: Notes

    override func mouseMoved(with event: NSEvent) { hovered = row(under: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    /// The row of code at a place of this view.
    private func row(under point: CGPoint) -> Int? {
        let y = point.y + scroll.contentView.bounds.minY
        guard let diff, !diff.parts.isEmpty, point.y >= 0, y < tops[tops.count - 1] else { return nil }
        let row = row(atHeight: y)
        return diff.text.rows[row].line == nil ? nil : row
    }

    /// A click left of the numbers.
    fileprivate func click(at point: CGPoint) {
        if point.x < Theme.Changes.noteZone, let row = row(under: point) { note(row) }
    }

    /// On the line of the cursor when it is in sight, else on the first line in sight that changes.
    func noteAtCursor() {
        guard let rows = diff?.text.rows, !rows.isEmpty, let cursor = diff?.text.row(at: text.selectedRange().location)
        else { return }
        let seen = rowsInSight().map(\.row)
        let chosen = seen.contains(cursor) && rows[cursor].line != nil
        if let row = chosen ? cursor : seen.first(where: { [.added, .removed].contains(rows[$0].kind) }) { note(row) }
    }

    /// Opens the card, moves it with its line, or takes it away and gives the keys back to the diff.
    func show(_ new: Card?, _ content: () -> NoteCard) {
        guard new != card else { return }
        let old = card
        card = new
        if new?.note != old?.note {
            let hadKeys = (window?.firstResponder as? NSView).map { view in
                cardView.map(view.isDescendant) ?? false
            }
            cardView?.removeFromSuperview()
            cardView = nil
            if new != nil {
                let view = NSHostingView(rootView: content())
                addSubview(view)
                cardView = view
                bringCardLineInSight()
            } else if hadKeys == true {
                window?.makeFirstResponder(text)
            }
        } else if new?.opening != old?.opening {
            bringCardLineInSight()
        }
        placeCard()
    }

    private func bringCardLineInSight() {
        guard let row = card?.row, bounds.height > 0 else { return }
        let sight = scroll.contentView.bounds
        guard tops[row] < sight.minY || tops[row + 1] > sight.maxY else { return }
        let y = (tops[row] + tops[row + 1] - sight.height) / 2
        scrollTo(CGPoint(x: sight.minX, y: max(min(y, tops[tops.count - 1] - sight.height), 0)))
    }

    /// Under its line, or over it when there is no room. It stays in sight when its line is scrolled away.
    private func placeCard() {
        guard let cardView, let card else { return }
        let (size, gap) = (Theme.Changes.noteCard, Theme.Changes.noteGap)
        let x = scroll.frame.minX
        let width = min(size.width, max(bounds.width - x - 2 * gap, 0))
        var y = gap
        if let row = card.row, row + 1 < tops.count {
            let origin = scroll.contentView.bounds.minY
            y = tops[row + 1] - origin + gap
            if y + size.height + gap > bounds.height { y = tops[row] - origin - gap - size.height }
        }
        y = max(min(y, bounds.height - size.height - gap), gap)
        cardView.frame = CGRect(x: x, y: y, width: width, height: size.height)
    }

    private func redraw() { (backdrop.needsDisplay, headings.needsDisplay) = (true, true) }

    private static func label(_ shown: BranchReview.Shown) -> String {
        switch shown {
        case .file(let path): "Diff de \((path as NSString).lastPathComponent)"
        case .all: "Diff de tous les fichiers"
        case .commit(let hash): "Diff du commit \(hash.shortHash)"
        case .request(let iid): "Diff de la merge request \(iid)"
        }
    }
}

extension String {
    /// The start of the hash of a commit, as git shows it.
    var shortHash: String { String(prefix(7)) }
}

/// What a row looks like in the text. The names of the files and the headings of the hunks are drawn over it, in a
/// place that does not scroll sideways, so their own letters are clear.
private enum Look {
    case file, hunk, code, note

    init(_ kind: DiffText.Kind) {
        self =
            switch kind {
            case .file: .file
            case .hunk: .hunk
            case .context, .added, .removed: .code
            case .note: .note
            }
    }

    var height: CGFloat {
        switch self {
        case .file: Theme.Changes.file
        case .hunk: Theme.Changes.hunk
        case .code: Theme.Changes.code
        case .note: Theme.Changes.note
        }
    }

    var ink: NSColor {
        switch self {
        case .file, .hunk: .clear
        case .code: NSColor(Theme.text)
        case .note: NSColor(Theme.muted)
        }
    }

    var attributes: [NSAttributedString.Key: Any] {
        let font = Typeface.nsCode(Theme.TextSize.body)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        style.lineBreakMode = .byClipping
        let natural = NSLayoutManager().defaultLineHeight(for: font)
        return [.font: font, .paragraphStyle: style, .baselineOffset: (height - natural) / 2]
    }
}

/// The backgrounds of the rows in sight, over the whole width, with what stays at the left of the text.
private final class DiffRows: NSView {
    weak var owner: DiffContainer?
    /// Draws only the headings, over the text. Else all the rest, under it.
    private let isOver: Bool

    override var isFlipped: Bool { true }

    init(isOver: Bool) {
        self.isOver = isOver
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// The mouse goes to the text under the headings.
    override func hitTest(_ point: NSPoint) -> NSView? { isOver ? nil : super.hitTest(point) }

    override func mouseDown(with event: NSEvent) {
        if let owner { owner.click(at: owner.convert(event.locationInWindow, from: nil)) }
    }

    /// Over the numbers too, the wheel scrolls the diff.
    override func scrollWheel(with event: NSEvent) { owner?.scroll.scrollWheel(with: event) }

    override func draw(_ dirtyRect: NSRect) {
        guard let owner, let diff = owner.diff?.text else { return }
        let shift = owner.shift
        let hasNotes =
            switch owner.diff?.shown {
            case .commit, .request: false
            case .file, .all, nil: true
            }
        let code = Typeface.nsCode(Theme.TextSize.body)
        let small = Typeface.nsCode(Theme.TextSize.secondary)
        for (index, y, height) in owner.rowsInSight() {
            let row = diff.rows[index]
            let frame = CGRect(x: 0, y: y, width: bounds.width, height: height)
            guard frame.intersects(dirtyRect) else { continue }
            func fill(_ color: Color, _ rect: CGRect) {
                NSColor(color).setFill()
                rect.fill()
            }
            /// Draws a text in the middle of the row. `at` is its left side, or what `anchor` says of its width.
            func draw(_ text: String, at x: CGFloat, _ color: Color, _ font: NSFont, anchor: CGFloat = 0) {
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(color)]
                let size = (text as NSString).size(withAttributes: attributes)
                (text as NSString).draw(
                    at: CGPoint(x: x - anchor * size.width, y: y + (height - size.height) / 2),
                    withAttributes: attributes)
            }
            func numbers(_ color: Color) {
                if let old = row.old {
                    draw("\(old)", at: Theme.Changes.oldRight + shift, color, LineNumbers.font, anchor: 1)
                }
                if let new = row.new {
                    draw("\(new)", at: Theme.Changes.newRight + 2 * shift, color, LineNumbers.font, anchor: 1)
                }
            }
            func change(_ back: Color, _ bar: Color, _ number: Color, _ sign: String, _ ink: Color) {
                fill(back, frame)
                fill(bar, CGRect(x: 0, y: y, width: Theme.Changes.changeBar, height: height))
                numbers(number)
                draw(sign, at: Theme.Changes.signCentre + 2 * shift, ink, code, anchor: 0.5)
                note()
            }
            /// What opens the note of the row. A commit and a merge request take none.
            func note() {
                let (centre, middle) = (Theme.Changes.plusCentre, y + height / 2)
                if owner.noted.contains(index) {
                    let size = Theme.Changes.noteIcon
                    let look = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
                        .applying(.init(paletteColors: [NSColor(Theme.done)]))
                    guard
                        let icon = NSImage(systemSymbolName: "text.bubble.fill", accessibilityDescription: nil)?
                            .withSymbolConfiguration(look)
                    else { return }
                    icon.draw(
                        in: CGRect(
                            x: centre - icon.size.width / 2, y: middle - icon.size.height / 2, width: icon.size.width,
                            height: icon.size.height),
                        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                } else if hasNotes, row.kind != .context || owner.hovered == index {
                    let half = Theme.Changes.plus / 2
                    let path = NSBezierPath()
                    path.move(to: CGPoint(x: centre - half, y: middle))
                    path.line(to: CGPoint(x: centre + half, y: middle))
                    path.move(to: CGPoint(x: centre, y: middle - half))
                    path.line(to: CGPoint(x: centre, y: middle + half))
                    path.lineWidth = 1.2
                    NSColor(Theme.Changes.plusInk).setStroke()
                    path.stroke()
                }
            }
            switch row.kind {
            case .file(let file) where isOver:
                draw(file.path, at: Theme.Changes.headingX + 2 * shift, Theme.text, code)
            case .hunk where isOver:
                let start = diff.starts[index]
                let heading = (diff.string as NSString).substring(
                    with: NSRange(location: start, length: diff.starts[index + 1] - start - 1))
                draw(heading, at: Theme.Changes.headingX + 2 * shift, Theme.Changes.hunkInk, small)
            case _ where isOver:
                guard let line = row.line, owner.pointed.contains(line) else { break }
                let (dot, right) = (Theme.Changes.pointDot, bounds.width - Theme.Changes.pointTrailing)
                let name = line.shown
                let width = (name as NSString).size(withAttributes: [.font: small]).width
                let x = right - width - Theme.Changes.pointGap - dot
                // A long line does not go through it.
                fill(
                    row.kind == .added
                        ? Theme.Changes.addedFill : row.kind == .removed ? Theme.Changes.removedFill : Theme.surface,
                    CGRect(x: x - Theme.Space.x2, y: y, width: bounds.width - x + Theme.Space.x2, height: height))
                NSColor(Theme.Changes.point).setFill()
                NSBezierPath(ovalIn: CGRect(x: x, y: y + (height - dot) / 2, width: dot, height: dot)).fill()
                draw(name, at: right, Theme.Changes.point, small, anchor: 1)
            case .file:
                fill(Theme.rail, frame)
                fill(Theme.border, CGRect(x: 0, y: y, width: bounds.width, height: Theme.Bar.line))
                fill(
                    Theme.border,
                    CGRect(x: 0, y: frame.maxY - Theme.Bar.line, width: bounds.width, height: Theme.Bar.line))
            case .hunk:
                fill(Theme.Changes.hunkFill, frame)
                draw("···", at: Theme.Changes.dotsCentre + 2 * shift, Theme.Changes.hunkInk, small, anchor: 0.5)
            case .added:
                change(
                    Theme.Changes.addedFill, Theme.Changes.addedBar, Theme.Changes.addedNumber, "+", Theme.working)
            case .removed:
                change(
                    Theme.Changes.removedFill, Theme.Changes.removedBar, Theme.Changes.removedNumber, "-",
                    Theme.error)
            case .context:
                numbers(Theme.Files.number)
                note()
            case .note: break
            }
        }
    }
}
