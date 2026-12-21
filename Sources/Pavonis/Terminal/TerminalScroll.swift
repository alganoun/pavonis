import AppKit
import SwiftTerm

struct TerminalCursor: Equatable {
    /// From the top left of the grid.
    var cell = CGRect.zero
    /// How many lines have left the grid by its top so far. Nil when the program has the whole screen and keeps none.
    var linesGone: Int?
}

/// Shows the part of a terminal that fits when its text cannot be made smaller, and keeps the cursor in it.
final class TerminalScroll: NSScrollView {
    /// Lines kept in view under the cursor: an agent draws the rest of its input box there.
    static let linesUnderCursor: CGFloat = 5

    private var cursor = TerminalCursor()
    /// The user can hold one direction, such as the end of long lines, while the other goes on following.
    private var follows = (x: true, y: true)
    /// The gesture on the trackpad has scrolled the grid.
    private var isScrollingGrid = false

    init() {
        super.init(frame: .zero)
        contentView = TopLeftClip()
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        verticalScrollElasticity = .none
        horizontalScrollElasticity = .none
        // The bars, when the user drags them.
        NotificationCenter.default.addObserver(
            self, selector: #selector(userScrolled), name: NSScrollView.didLiveScrollNotification, object: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ view: NSView?) {
        documentView = view
        restart()
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    /// The grid is another one: a place in the last one means nothing.
    func restart() {
        cursor = TerminalCursor()
        follows = (true, true)
    }

    /// What there is to scroll. Rounding, for which the terminal keeps half a point, is not.
    private var outOfView: CGSize {
        let (whole, seen) = (documentView?.frame.size ?? .zero, contentView.bounds.size)
        return CGSize(width: max(0, whole.width - seen.width), height: max(0, whole.height - seen.height))
    }
    var hidesSome: Bool { outOfView != .zero }

    func follow(_ cursor: TerminalCursor) {
        if !follows.y, let before = self.cursor.linesGone, let now = cursor.linesGone, now > before {
            keepText(movedUp: now - before, by: cursor.cell.height)
        }
        self.cursor = cursor
        followCursor()
    }

    /// The text that the user reads goes up with the grid, and then into the lines that the terminal keeps above it,
    /// where the terminal holds it by itself.
    private func keepText(movedUp lines: Int, by height: CGFloat) {
        guard !showsEarlierLines else { return }
        let place = contentView.bounds.origin
        let top = place.y - CGFloat(lines) * height
        scroll(to: CGPoint(x: place.x, y: top))
        if top < 0 { (documentView as? TerminalView)?.scrollUp(lines: Int(-top / height)) }
    }

    private func followCursor() {
        var place = contentView.bounds.origin
        let (needed, inView) = (needed, inView)
        if follows.x, !inView.x { place.x = needed.minX }
        if follows.y, !inView.y { place.y = needed.maxY - contentView.bounds.height }
        scroll(to: place)
    }

    /// As much as possible of what is before the cursor on its line, and a few lines under it.
    private var needed: CGRect {
        let (whole, seen) = (documentView?.frame.size ?? .zero, contentView.bounds.size)
        let cursor = cursor.cell
        let left = max(0, cursor.maxX - seen.width)
        let bottom = min(whole.height, cursor.maxY + cursor.height * Self.linesUnderCursor)
        return CGRect(x: left, y: cursor.minY, width: cursor.maxX - left, height: bottom - cursor.minY)
    }

    private var inView: (x: Bool, y: Bool) {
        // Places are rounded to pixels.
        let (needed, seen) = (needed, contentView.bounds.insetBy(dx: -1, dy: -1))
        return (
            seen.minX <= needed.minX && needed.maxX <= seen.maxX, seen.minY <= needed.minY && needed.maxY <= seen.maxY
        )
    }

    private func scroll(to place: CGPoint) {
        let bounds = contentView.constrainBoundsRect(CGRect(origin: place, size: contentView.bounds.size))
        guard bounds.origin != contentView.bounds.origin else { return }
        contentView.scroll(to: bounds.origin)
        reflectScrolledClipView(contentView)
    }

    /// Whoever scrolls away from the cursor stays there, until they come back to it.
    @objc func userScrolled() { follows = inView }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        followCursor()
    }

    /// SwiftTerm keeps the wheel to itself, and its `scrollWheel` is not open.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard hit != nil, hidesSome, NSApplication.shared.currentEvent?.type == .scrollWheel else { return hit }
        return self
    }

    /// The lines that the terminal keeps above its grid come after the top of the grid.
    override func scrollWheel(with event: NSEvent) {
        let (place, up) = (contentView.bounds.origin, event.scrollingDeltaY > 0)
        if !event.phase.isDisjoint(with: [.mayBegin, .began]) { isScrollingGrid = false }
        let isSideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        if !isSideways, up ? place.y <= 0 : place.y >= outOfView.height || showsEarlierLines {
            // What is left of a flick that scrolled the grid would turn into keys for the program.
            if event.momentumPhase.isEmpty || !isScrollingGrid { documentView?.scrollWheel(with: event) }
            return
        }
        isScrollingGrid = true
        let step = event.hasPreciseScrollingDeltas ? 1 : max(1, cursor.cell.height)
        scroll(
            to: CGPoint(x: place.x - event.scrollingDeltaX * step, y: place.y - event.scrollingDeltaY * step))
        userScrolled()
        flashScrollers()
    }

    private var showsEarlierLines: Bool {
        (documentView as? TerminalView).map { $0.canScroll && $0.scrollPosition < 1 } ?? false
    }
}

/// A terminal smaller than the window stays at the top left.
private final class TopLeftClip: NSClipView {
    override var isFlipped: Bool { true }
}
