import AppKit
import HerdrCore
import SwiftUI

/// Which panel is open over the window, the one of the spaces or the search, and where the button of the spaces is. The
/// window owns it: both are wider than the sidebar. While one is open, no page takes the keys.
@MainActor
@Observable
final class SpaceSelector {
    private enum Panel {
        case spaces
        case search(Search)
    }

    private var panel: Panel?
    var isOpen: Bool { panel != nil }
    var showsSpaces: Bool { if case .spaces = panel { true } else { false } }
    /// Nil while its panel is closed.
    var search: Search? { if case .search(let search) = panel { search } else { nil } }
    /// The button, in the coordinates of the window.
    var anchor = CGRect.zero
    /// The number of the last opening. Each one has a panel and a field of its own, also when it follows another at once.
    private(set) var opening = 0
    /// Where the keys were before the panel.
    @ObservationIgnored private var origin: KeyboardPlace?
    /// The keys typed since the panel was asked for, in order. Nil once its field has them.
    @ObservationIgnored private var held: [NSEvent]?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        model.host.holdsKey = { [weak self] in self?.hold($0) ?? false }
        model.host.keepsKeyboard = { [weak self] in self?.keepFromNewTerminal() ?? false }
    }

    func toggle() {
        if showsSpaces { close() } else { open(.spaces) }
    }

    func toggleSearch() {
        if search != nil { close() } else { open(.search(Search(model: model))) }
    }

    private func open(_ new: Panel) {
        if panel == nil { origin = model.host.container.window.flatMap { KeyboardPlace(in: $0, page: model.page) } }
        panel = new
        opening += 1
        held = []
    }

    /// Before the field of the panel is on screen, a key would still go to the session, or to the page.
    private func hold(_ event: NSEvent) -> Bool {
        guard held != nil else { return false }
        held?.append(event)
        return true
    }

    /// A session can open to type in under the panel, such as a new terminal that took a moment to start. What is being
    /// typed is still for the panel. The session gets the keys when it closes, in place of what had them before.
    private func keepFromNewTerminal() -> Bool {
        guard isOpen else { return false }
        origin = nil
        return true
    }

    /// Has the field of an opening take the keys, with those typed since. Not when that panel is closed by then.
    func giveKeyboard(to opening: Int, take: () -> Void) {
        guard isOpen, opening == self.opening else { return }
        take()
        let keys = held ?? []
        held = nil
        // As if typed now: Esc or a shortcut among them changes where the next ones go.
        for key in keys { NSApplication.shared.sendEvent(key) }
    }

    enum Leaving {
        /// The keys go back to where they were.
        case back
        /// Something was chosen: they go to the terminal, or to the page that shows it.
        case chosen
        /// Something else in the window has just taken them.
        case taken
    }

    /// A sheet has keys of its own, and gives them back to the terminal when it closes.
    func close(_ leaving: Leaving = .back) {
        guard isOpen else { return }
        let origin = origin
        (panel, held, self.origin) = (nil, nil, nil)
        guard leaving != .taken else { return }
        if leaving == .back, origin?.restore(on: model.page) == true { return }
        // Not left in the field of the panel, which is still there. A page takes them once this is closed.
        model.host.container.window?.makeFirstResponder(nil)
        if model.page == .agents { model.host.takeKeyboard() }
    }
}

/// What had the keys of the window, on which page, and what was selected in it.
@MainActor
private struct KeyboardPlace {
    private weak var view: NSView?
    private let page: Page
    private let selection: NSRange?

    init?(in window: NSWindow, page: Page) {
        guard let responder = window.firstResponder as? NSView else { return nil }
        let text = responder as? NSTextView
        // The window has one editor for all of its fields.
        view = text?.isFieldEditor == true ? text?.delegate as? NSView : responder
        selection = text?.selectedRange()
        self.page = page
    }

    /// False when it is gone, or under another page.
    func restore(on page: Page) -> Bool {
        guard page == self.page, let view, let window = view.window, window.makeFirstResponder(view) else {
            return false
        }
        if let selection, let text = window.firstResponder as? NSTextView,
            selection.upperBound <= text.string.utf16.count
        {
            text.setSelectedRange(selection)
        }
        return true
    }
}

extension NSWindow {
    /// Gives the keys to a page that comes back, unless a text in it is being written.
    func giveKeyboard(to page: NSView) {
        if (firstResponder as? NSTextView)?.isEditable != true { makeFirstResponder(page) }
    }
}

extension AppModel {
    func activity(of section: SpaceList.Section) -> SpaceActivity {
        SpaceActivity(section.sessions.compactMap { items[$0] })
    }
}

private enum Measure {
    static let buttonHeight: CGFloat = 42
    static let panelWidth: CGFloat = 318
    /// Between the button and the panel.
    static let gap: CGFloat = 5
    /// Left below the panel in the smallest window.
    static let bottomMargin: CGFloat = 10
    static let groupHeight: CGFloat = 33
    static let bottomHeight: CGFloat = 46
    static let rowHeight: CGFloat = 54
    static let rowGap: CGFloat = 4
    /// Kept free on the right of a name for the menu.
    static let menuWidth: CGFloat = 26
    static let listPadding = EdgeInsets(top: 2, leading: 6, bottom: 6, trailing: 6)
    static let listMaxHeight: CGFloat = 302
}

/// The square with the first letter of a space. "Hors espace" has a tray on grey.
struct SpaceMark: View {
    let space: Space?
    let color: Color
    let size: CGFloat

    /// The color comes from the position in the list, so that two neighbours never look alike.
    init(space: Space?, in spaces: [Space], size: CGFloat) {
        self.space = space
        self.size = size
        let position = space.flatMap { space in spaces.firstIndex { $0.id == space.id } }
        color = position.map { Theme.marks[$0 % Theme.marks.count] } ?? Theme.neutralMark
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3)
            .fill(color)
            .strokeBorder(Theme.markEdge)
            .overlay {
                if let space {
                    Text(space.name.first.map { String($0).uppercased() } ?? "")
                        .font(Typeface.text(Theme.TextSize.body, .semibold))
                        .foregroundStyle(Theme.markInk)
                } else {
                    Image(systemName: "tray")
                        .font(.system(size: Theme.TextSize.body))
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The waiting answers of a space.
private struct WaitingBadge: View {
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            StatusIcon(status: .waiting)
            Text("\(count)").monospacedDigit()
        }
        .font(Typeface.text(Theme.TextSize.label, .medium))
        .foregroundStyle(Theme.waiting)
        .padding(.horizontal, 7)
        .padding(.vertical, 1)
        .background(Theme.waiting.opacity(0.1), in: .rect(cornerRadius: 6))
    }
}

/// The current space, at the top of the sidebar. It opens the panel.
struct SpaceButton: View {
    let section: SpaceList.Section
    let model: AppModel
    let dialogs: Dialogs
    let selector: SpaceSelector
    @State private var isHovered = false

    private var name: String { SpaceSearch.name(of: section) }

    var body: some View {
        let activity = model.activity(of: section)
        let isLit = isHovered || selector.showsSpaces
        Button {
            selector.toggle()
        } label: {
            HStack(spacing: 10) {
                SpaceMark(space: section.space, in: model.spaces, size: 26)
                Text(name)
                    .font(Typeface.text(Theme.TextSize.body + 1, .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if activity.waiting > 0 { WaitingBadge(count: activity.waiting) }
                Image(systemName: "chevron.down")
                    .font(.system(size: Theme.TextSize.label, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .rotationEffect(selector.showsSpaces ? .degrees(180) : .zero)
            }
            .padding(7)
            .frame(height: Measure.buttonHeight)
            .background(isLit ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.Radius.row))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(isLit ? Theme.edge : .clear) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            selector.anchor = $0
        }
        .help(SpaceTexts.changeSpaceWithShortcut)
        .accessibilityLabel(
            [SpaceTexts.changeSpace, name, activity.waitingText].compactMap(\.self).joined(separator: ", ")
        )
        .contextMenu {
            if let space = section.space { SpaceActions(space: space, model: model, dialogs: dialogs) }
        }
    }
}

/// The panel with its search field, drawn over the window under the button. A click anywhere else closes it.
struct SpacePanel: View {
    let selector: SpaceSelector
    let model: AppModel
    let dialogs: Dialogs
    @State private var search: SpaceSearch
    /// The last place of the mouse that moved a choice. Scrolling, or opening under a still mouse, also makes
    /// rows pass under it: they must not take the choice.
    @State private var mouse = NSEvent.mouseLocation

    init(selector: SpaceSelector, model: AppModel, dialogs: Dialogs) {
        self.selector = selector
        self.model = model
        self.dialogs = dialogs
        _search = State(initialValue: SpaceSearch(current: model.current?.id))
    }

    private var results: [SpaceList.Section] { search.results(in: model.sections) }

    var body: some View {
        GeometryReader { window in
            let origin = window.frame(in: .global).origin
            let top = selector.anchor.maxY - origin.y + Measure.gap
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(.rect).onTapGesture { selector.close() }
                panel(room: window.size.height - top - Measure.bottomMargin)
                    .frame(width: Measure.panelWidth)
                    .offset(x: selector.anchor.minX - origin.x, y: top)
            }
        }
        .onChange(of: model.current?.id) { _, id in search.current = id }
    }

    /// `room` is what is left under the button: the list gives way first.
    private func panel(room: CGFloat) -> some View {
        let fixed = Theme.Search.field + Measure.groupHeight + Measure.bottomHeight + 2
        return ScrollViewReader { scroller in
            VStack(spacing: 0) {
                searchRow(scroller)
                line
                HStack(spacing: 7) {
                    Text(SpaceTexts.spaces)
                    Text("\(results.count)").foregroundStyle(Theme.idle).monospacedDigit()
                }
                .font(Typeface.text(Theme.TextSize.secondary, .medium))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 15)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Measure.groupHeight, alignment: .bottom)
                list(room: room - fixed)
                line
                newSpace
            }
            .floatingPanel()
        }
    }

    private var line: some View { Rectangle().fill(Theme.border).frame(height: 1) }

    private func searchRow(_ scroller: ScrollViewProxy) -> some View {
        PanelSearchRow {
            SearchField(
                name: SpaceTexts.searchSpace,
                onChange: { search.search($0, in: model.sections) },
                onMove: { move($0, scroller) },
                onChoose: {
                    if let target = search.target(in: model.sections) { choose(target.id) }
                },
                onCancel: { selector.close() },
                // Someone else took the keyboard, for instance the list of the sessions with ⌥⌘←: it stays there.
                // The search is another panel, which this must not close.
                onLostKeyboard: { if selector.showsSpaces { selector.close(.taken) } },
                takeKeyboard: { [opening = selector.opening] in selector.giveKeyboard(to: opening, take: $0) }
            )
        }
    }

    @ViewBuilder private func list(room: CGFloat) -> some View {
        if results.isEmpty {
            Text(SpaceTexts.noSpaceFound)
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
                .padding(.bottom, 32)
        } else {
            let count = CGFloat(results.count)
            let content =
                count * Measure.rowHeight + (count - 1) * Measure.rowGap + Measure.listPadding.top
                + Measure.listPadding.bottom
            let target = search.target(in: model.sections)?.id
            ScrollView {
                VStack(spacing: Measure.rowGap) {
                    ForEach(results) { section in
                        SpaceRow(
                            section: section, model: model, dialogs: dialogs, selector: selector,
                            isPointed: section.id == target, isCurrent: section.id == model.current?.id,
                            choose: { choose(section.id) }, hover: { hover(section.id) }
                        )
                        .id(section.id)
                    }
                }
                .padding(Measure.listPadding)
            }
            .frame(height: max(0, min(content, Measure.listMaxHeight, room)))
            .accessibilityLabel(SpaceTexts.spaces)
        }
    }

    private var newSpace: some View {
        HStack {
            Button {
                selector.close()
                dialogs.sheet = .create
            } label: {
                Label(SpaceTexts.newSpace, systemImage: "plus")
                    .font(Typeface.text(Theme.TextSize.label + 0.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!model.isOnline)
            Spacer()
            Text("↑ ↓  ↵")
                .font(Typeface.code(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .padding(.trailing, 15)
                .accessibilityHidden(true)
        }
        .padding(6)
        .frame(height: Measure.bottomHeight)
    }

    private func choose(_ id: String) {
        // First: closing hands the keys to the terminal that this opens.
        model.show(section: id)
        selector.close(.chosen)
    }

    private func hover(_ id: String) {
        let now = NSEvent.mouseLocation
        guard now != mouse else { return }
        mouse = now
        search.point(id)
    }

    private func move(_ step: Int, _ scroller: ScrollViewProxy) {
        search.move(step, in: model.sections)
        guard let target = search.target(in: model.sections) else { return }
        scroller.scrollTo(target.id)
        announce(SpaceSearch.name(of: target))
    }
}

/// The first row of a panel: the magnifier, its field, and the key that closes it.
struct PanelSearchRow<Field: View>: View {
    @ViewBuilder let field: Field

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: Theme.TextSize.body + 2))
                .foregroundStyle(Theme.muted)
            field.frame(maxWidth: .infinity)
            Text(SpaceTexts.escapeKey)
                .font(Typeface.text(Theme.TextSize.secondary))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border) }
        }
        .padding(.horizontal, 14)
        .frame(height: Theme.Search.field)
    }
}

extension View {
    /// The background, the edge and the shadow of a panel over the window.
    func floatingPanel() -> some View {
        background(Theme.raised, in: .rect(cornerRadius: Theme.Radius.panel))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.panel).strokeBorder(Theme.panelEdge) }
            .clipShape(.rect(cornerRadius: Theme.Radius.panel))
            .shadow(color: Theme.shadow, radius: 20, y: 14)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }

    /// Has VoiceOver say what the arrows point, as the focus stays in the field.
    func announce(_ text: String) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

private struct SpaceRow: View {
    let section: SpaceList.Section
    let model: AppModel
    let dialogs: Dialogs
    let selector: SpaceSelector
    let isPointed: Bool
    let isCurrent: Bool
    let choose: () -> Void
    let hover: () -> Void

    var body: some View {
        let activity = model.activity(of: section)
        let name = SpaceSearch.name(of: section)
        Button(action: choose) {
            HStack(spacing: 11) {
                SpaceMark(space: section.space, in: model.spaces, size: 29)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(name)
                            .font(Typeface.text(Theme.TextSize.body, .medium))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if isCurrent {
                            Image(systemName: "checkmark")
                                .font(.system(size: Theme.TextSize.body, weight: .semibold))
                                .foregroundStyle(Theme.text)
                        }
                    }
                    .padding(.trailing, section.space == nil ? 0 : Measure.menuWidth)
                    // On a line of its own: next to the check mark and the menu, its text would be cut.
                    stats(activity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([name, activity.text, activity.waitingText].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            if let space = section.space { menu(space) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(height: Measure.rowHeight)
        .background(isPointed ? Theme.pointed : .clear, in: .rect(cornerRadius: Theme.Radius.row))
        .onContinuousHover { if case .active = $0 { hover() } }
        .contextMenu {
            if let space = section.space { actions(space) }
        }
    }

    private func menu(_ space: Space) -> some View {
        Menu {
            actions(space)
        } label: {
            // Transparent rather than hidden, which would also hide the menu from VoiceOver.
            Image(systemName: "ellipsis")
                .foregroundStyle(isPointed ? Theme.muted : .clear)
                .frame(width: Measure.menuWidth, height: 20, alignment: .trailing)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!model.isOnline)
        .accessibilityLabel(SpaceTexts.actions(of: space.name))
    }

    private func actions(_ space: Space) -> some View {
        SpaceActions(space: space, model: model, dialogs: dialogs, leaving: { selector.close() })
    }

    private func stats(_ activity: SpaceActivity) -> some View {
        HStack(spacing: 6) {
            if activity.working > 0 { StatusIcon(status: .working) }
            Text(activity.text)
            if let waiting = activity.waitingText {
                StatusIcon(status: .waiting).padding(.leading, 7)
                Text(waiting).foregroundStyle(Theme.waiting).layoutPriority(1)
            }
        }
        .font(Typeface.text(Theme.TextSize.secondary))
        .foregroundStyle(Theme.muted)
        .lineLimit(1)
    }
}

/// A field for searching a list. The keys that move the choice come from the field itself, as commands of the text
/// system, so that an input method keeps the ones it uses.
struct SearchField: NSViewRepresentable {
    /// What it searches: its placeholder and what VoiceOver reads.
    var name: String
    /// What it holds when it comes.
    var text = ""
    var onChange: (String) -> Void
    var onMove: (Int) -> Void
    var onChoose: () -> Void
    var onCancel: () -> Void
    var onLostKeyboard: () -> Void = {}
    /// Runs what gives it the keys, once it is in the window, or does not.
    var takeKeyboard: (() -> Void) -> Void = { $0() }
    /// Takes the keys back after a click. False lets a click in another text keep them.
    var holdsKeyboard = true

    final class Field: NSTextField {
        var takeKeyboard: (() -> Void) -> Void = { $0() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // The view is not in place yet: SwiftUI is still putting the panel together.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                takeKeyboard { window.makeFirstResponder(self) }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: SearchField

        init(_ field: SearchField) { self.field = field }

        func controlTextDidChange(_ note: Notification) {
            if let text = note.object as? NSTextField { field.onChange(text.stringValue) }
        }

        func controlTextDidEndEditing(_ note: Notification) {
            // A click in the panel takes the focus for a moment. That is not leaving it.
            if field.holdsKeyboard, NSEvent.pressedMouseButtons != 0 {
                if let text = note.object as? NSTextField {
                    DispatchQueue.main.async { text.window?.makeFirstResponder(text) }
                }
                return
            }
            field.onLostKeyboard()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp(_:)): field.onMove(-1)
            case #selector(NSResponder.moveDown(_:)): field.onMove(1)
            case #selector(NSResponder.insertNewline(_:)): field.onChoose()
            case #selector(NSResponder.cancelOperation(_:)): field.onCancel()
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let font = Typeface.nsText(Theme.TextSize.body + 1)
        let field = Field()
        field.delegate = context.coordinator
        field.takeKeyboard = takeKeyboard
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.stringValue = text
        field.textColor = NSColor(Theme.text)
        field.placeholderAttributedString = NSAttributedString(
            string: name + "…", attributes: [.font: font, .foregroundColor: NSColor(Theme.muted)])
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.setAccessibilityLabel(name)
        return field
    }

    func updateNSView(_ view: Field, context: Context) { context.coordinator.field = self }
}
