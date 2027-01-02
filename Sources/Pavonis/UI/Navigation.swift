import AppKit
import SwiftUI

/// The sidebar and its selector, for the menus and the window.
@MainActor
@Observable
final class SidebarState {
    var columns = NavigationSplitViewVisibility.all {
        // Whoever changes it, the page of the changes no longer has to give it back.
        didSet { if columns != oldValue { restores = false } }
    }
    /// The page of the changes hid the sidebar, which comes back when it closes.
    @ObservationIgnored private var restores = false
    /// The one of the window. It stays while the sidebar is hidden.
    private(set) var width = Theme.sidebarWidth
    /// The keys go to the list of the sessions as soon as it is there.
    var wantsSessionList = false
    let selector: SpaceSelector
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        selector = SpaceSelector(model: model)
    }

    /// The page of the changes has the whole window.
    func follow(_ page: Page) {
        if page != .changes {
            if restores { columns = .all }
        } else if columns != .detailOnly {
            columns = .detailOnly
            restores = true
        }
    }

    func toggleSelector() {
        // These settings have the place of its button.
        if model.page == .cloudSettings { model.closeSettings() }
        columns = .all
        selector.toggle()
    }

    /// As the sidebar was drawn.
    func measured(_ width: CGFloat) { if width > 0, width != self.width { self.width = width } }

    /// Moves the edge of the sidebar, as the mouse does. macOS keeps where it is.
    func setWidth(_ width: CGFloat) {
        columns = .all
        // A hidden sidebar is not back yet.
        DispatchQueue.main.async { [self] in
            model.host.container.window?.contentView?.first(NSSplitView.self)?.setPosition(width, ofDividerAt: 0)
        }
    }

    /// Sends the keys to the list of the sessions. The session on screen stays as it is, also when it is open to type
    /// in, and so does the page of a cloud agent, whose row is in the list.
    func takeKeyboard() {
        columns = .all
        // From the tickets and the settings, the list is not there yet: it takes the keys when it comes.
        wantsSessionList = [.tickets, .cloudSettings].contains(model.page)
        if model.page.cloudAgent == nil { model.page = .agents }
        guard !wantsSessionList else { return }
        // A hidden sidebar is not back yet.
        DispatchQueue.main.async { [self] in
            guard let window = model.host.container.window, let list = window.contentView?.first(NSTableView.self)
            else { return }
            window.makeFirstResponder(list)
        }
    }
}

/// Gives the keys to the list of the window when this comes on screen with it.
struct ListFocus: NSViewRepresentable {
    var taken: () -> Void = {}

    final class Finder: NSView {
        var taken: () -> Void = {}

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // SwiftUI is still putting the window together.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window, let list = window.contentView?.first(NSTableView.self) else { return }
                window.makeFirstResponder(list)
                taken()
            }
        }
    }

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.taken = taken
        return view
    }

    func updateNSView(_ view: Finder, context: Context) {}
}

/// Says when its row is clicked, and leaves the click to the list.
struct RowClicks: NSViewRepresentable {
    let clicked: () -> Void

    final class Watcher: NSView {
        var clicked: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    // With Control, it is a right click.
                    guard let self, event.window === self.window, !event.modifierFlags.contains(.control),
                        self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)),
                        self.isInSight(at: event.locationInWindow)
                    else { return }
                    self.clicked()
                }
                return event
            }
        }

        /// Nothing is drawn over the list there, such as the hint that an agent waits.
        private func isInSight(at place: CGPoint) -> Bool {
            let list = sequence(first: self as NSView, next: \.superview).first { $0 is NSTableView }
            guard let list, let hit = window?.contentView?.superview?.hitTest(place) else { return false }
            return hit.isDescendant(of: list)
        }
    }

    func makeNSView(context: Context) -> Watcher {
        let view = Watcher()
        view.clicked = clicked
        return view
    }

    func updateNSView(_ view: Watcher, context: Context) { view.clicked = clicked }
}

extension NSView {
    /// The window has one split view, and one table: the list of the sessions, or the one of the tickets.
    fileprivate func first<V: NSView>(_ type: V.Type) -> V? {
        (self as? V) ?? subviews.lazy.compactMap { $0.first(type) }.first
    }
}

/// The menus that make the mouse optional. A shortcut that has nothing to do beeps: its item is not disabled, since
/// macOS would then hand the key to the terminal, which sends it to a program that uses the kitty protocol.
struct NavigationCommands: Commands {
    let model: AppModel
    let dialogs: Dialogs
    let sidebar: SidebarState

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button(MenuBarTexts.settings) {
                sidebar.selector.close()
                model.openSettings(.appearance)
            }
            .keyboardShortcut(",")
            .disabled(dialogs.isAsking)
        }
        CommandMenu(MenuBarTexts.go) {
            Group {
                Button(MenuBarTexts.search) { sidebar.selector.toggleSearch() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button(MenuBarTexts.changeSpace) { sidebar.toggleSelector() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Button(model.page == .tickets ? MenuBarTexts.agents : MenuBarTexts.tickets) {
                    sidebar.selector.close()
                    model.page = model.page == .tickets ? .agents : .tickets
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                Button(MenuBarTexts.inbox) { go { model.toggleInbox() } }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Button(model.page == .files ? MenuBarTexts.terminal : MenuBarTexts.files) { go { model.toggleFiles() } }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Button(model.page == .activity ? MenuBarTexts.terminal : MenuBarTexts.activity) {
                    sidebar.selector.close()
                    model.toggleActivity()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                Button(model.page == .changes ? MenuBarTexts.terminal : MenuBarTexts.changes) {
                    go { model.toggleChanges() }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                Button(model.page == .conversation ? MenuBarTexts.terminal : MenuBarTexts.conversation) {
                    go { model.toggleConversation() }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                Button(MenuBarTexts.nextWaiting) { go { model.showNextWaiting() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button(MenuBarTexts.previousSession) { go { model.showSession(-1) } }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button(MenuBarTexts.nextSession) { go { model.showSession(1) } }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Divider()
                Button(model.ticketBeside == nil ? MenuBarTexts.showTicket : MenuBarTexts.hideTicket) {
                    go { dialogs.toggleTicketPanel(in: model) }
                }
                .keyboardShortcut("t", modifiers: [.command, .control])
                Button(MenuBarTexts.sessionList) { sidebar.takeKeyboard() }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button(MenuBarTexts.typeInSession) { go { model.typeInShown() } }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            }
            .disabled(dialogs.isAsking)
        }
        CommandMenu(MenuBarTexts.space) {
            if let space = model.currentSpace {
                SpaceActions(space: space, model: model, dialogs: dialogs, leaving: { sidebar.selector.close() })
                    .disabled(dialogs.isAsking)
            } else {
                Button(MenuBarTexts.noSpace) {}.disabled(true)
            }
        }
    }

    private func go(_ move: () -> Bool) {
        sidebar.selector.close()
        if !move() { NSSound.beep() }
    }
}
