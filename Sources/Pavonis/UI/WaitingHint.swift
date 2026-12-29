import AppKit
import Observation
import SwiftUI

/// The answers that wait in rows the user cannot see. Each list starts with the nearest row.
struct WaitingOutOfSight: Equatable {
    private(set) var above: [String] = []
    private(set) var below: [String] = []

    /// Nothing is out of sight until a row is known to be in sight. `covered` are the rows in sight that a hint would
    /// cover: they count only when there is one, which their own answer does not call for.
    init(sessions: [String], visible: Set<String>, covered: Set<String> = [], waiting: Set<String>) {
        guard let first = sessions.firstIndex(where: visible.contains),
            let last = sessions.lastIndex(where: visible.contains)
        else { return }
        let hiddenAbove = sessions[..<first].reversed().filter(waiting.contains)
        let hiddenBelow = sessions[(last + 1)...].filter(waiting.contains)
        let shown = sessions[first...last]
        if !hiddenAbove.isEmpty {
            above = shown.prefix(while: covered.contains).reversed().filter(waiting.contains) + hiddenAbove
        }
        if !hiddenBelow.isEmpty {
            below = shown.reversed().prefix(while: covered.contains).reversed().filter(waiting.contains) + hiddenBelow
        }
    }
}

/// The rows of the list that are in sight, written by the rows and read by the hints only: a row that scrolls
/// redraws no other row.
@MainActor
@Observable
final class VisibleRows {
    struct Row: Equatable {
        let address: String
        /// Where a hint would be drawn, if there is one.
        let isCovered: Bool
    }

    /// By the view that saw it: a row that changes section has two for a moment.
    private var rows: [ObjectIdentifier: Row] = [:]
    var addresses: Set<String> { Set(rows.values.map(\.address)) }
    var covered: Set<String> { Set(rows.values.filter(\.isCovered).map(\.address)) }

    func set(_ row: Row?, seenBy view: NSView) {
        let id = ObjectIdentifier(view)
        if rows[id] != row { rows[id] = row }
    }
}

extension AppModel {
    /// The waiting sessions of the current section that the user cannot see.
    func waitingOutOfSight(_ rows: VisibleRows) -> WaitingOutOfSight {
        let sessions = current?.sessions ?? []
        return WaitingOutOfSight(
            sessions: sessions, visible: rows.addresses, covered: rows.covered,
            waiting: Set(sessions.filter { items[$0]?.status == .waiting }))
    }
}

/// Above or below the list: the nearest answer that waits out of sight. It is drawn over the list, so no row moves.
struct WaitingHint: View {
    let edge: VerticalEdge
    let model: AppModel
    let visible: VisibleRows
    /// Shows a row of the list. Choosing it does not scroll to it when it is next to the rows in sight.
    let reveal: (String) -> Void

    var body: some View {
        let hidden = model.waitingOutOfSight(visible)
        let addresses = edge == .top ? hidden.above : hidden.below
        if let address = addresses.first, let item = model.items[address] {
            Button {
                // Also from a page in place of the terminal, whatever session is under it.
                model.show(session: address)
                reveal(address)
            } label: {
                HStack(spacing: Theme.Space.x2) {
                    Image(systemName: edge == .top ? "chevron.up" : "chevron.down")
                        .font(.system(size: Theme.TextSize.label, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                    StatusIcon(status: .waiting)
                    Text(item.title)
                        .font(Typeface.text(Theme.TextSize.label, .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if addresses.count > 1 {
                        Text("+\(addresses.count - 1)")
                            .font(Typeface.text(Theme.TextSize.secondary))
                            .foregroundStyle(Theme.muted)
                            .monospacedDigit()
                    }
                }
                .padding(.horizontal, Theme.Space.x3)
                .frame(height: Theme.Row.hintHeight)
                .background(Theme.raised, in: .rect(cornerRadius: Theme.Radius.row))
                .overlay { RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.waitingEdge) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(Theme.Row.margin)
            .accessibilityLabel(
                edge == .top ? SidebarTexts.waitingAbove(item.title) : SidebarTexts.waitingBelow(item.title))
        }
    }
}

extension View {
    /// Tells `rows` whether this row of the list is in sight.
    func tracksVisibility(of address: String, in rows: VisibleRows) -> some View {
        background(RowVisibility(address: address, rows: rows))
    }
}

/// Reads where a row is in the table of the list: SwiftUI does not say which rows of a `List` are in sight. The
/// hints at both ends of the list cover its rows, so a row under one is in sight but `isCovered`.
struct RowVisibility: NSViewRepresentable {
    let address: String
    let rows: VisibleRows

    final class Probe: NSView {
        var address = ""
        var rows: VisibleRows?
        var isInSight: Bool { rows?.addresses.contains(address) == true }
        private var table: NSTableView?
        private var observers: [any NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            var cell: NSView = self
            while let parent = cell.superview, !(parent is NSTableView) { cell = parent }
            table = cell.superview as? NSTableView
            guard window != nil, let table, let clip = table.enclosingScrollView?.contentView else {
                rows?.set(nil, seenBy: self)
                return
            }
            clip.postsBoundsChangedNotifications = true
            clip.postsFrameChangedNotifications = true
            cell.postsFrameChangedNotifications = true
            for (name, object) in [
                (NSView.boundsDidChangeNotification, clip), (NSView.frameDidChangeNotification, clip),
                (NSView.frameDidChangeNotification, cell),
            ] {
                observers.append(
                    NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
                        [weak self] _ in
                        MainActor.assumeIsolated { self?.update() }
                    })
            }
            update()
        }

        override func layout() {
            super.layout()
            update()
        }

        /// A cell of the list can be used again for another row.
        func show(_ address: String, in rows: VisibleRows) {
            (self.address, self.rows) = (address, rows)
            update()
        }

        func update() {
            guard let table, let scroll = table.enclosingScrollView, window != nil, !address.isEmpty else { return }
            // The clip view goes under the insets or stops at them, depending on the window.
            let insets = scroll.contentInsets
            var open = scroll.bounds
            open.origin.y += insets.top
            open.size.height -= insets.top + insets.bottom
            let sight = table.convert(open.intersection(scroll.contentView.frame), from: scroll)
            let mine = table.convert(bounds, from: self)
            let shown = mine.intersection(sight)
            let isVisible = !shown.isNull && shown.height >= mine.height / 2
            let uncovered = sight.insetBy(dx: 0, dy: Theme.Row.margin + Theme.Row.hintHeight)
            let isCovered = mine.midY < uncovered.minY || mine.midY > uncovered.maxY
            rows?.set(isVisible ? VisibleRows.Row(address: address, isCovered: isCovered) : nil, seenBy: self)
        }

        private func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        // Not while SwiftUI is updating: this changes what the hints read.
        DispatchQueue.main.async { probe.show(address, in: rows) }
    }

    static func dismantleNSView(_ probe: Probe, coordinator: ()) { probe.rows?.set(nil, seenBy: probe) }
}
