import AppKit
import HerdrCore
import Observation
import Synchronization

/// Shows one session at a time, to watch it or to type in it.
@MainActor
@Observable
final class TerminalHost {
    enum Phase: Equatable {
        case empty, opening, live, ended, failed(String)
        /// The connection is gone, not the program: the last screen stays.
        case disconnected
    }

    /// What the shown session accepts.
    enum Access { case watching, typing }

    /// How a session is opened.
    enum Opening {
        case watching
        /// To type in it, also when another window uses it: the user asked for that.
        case typing
        /// To type in it, unless another window uses it. That window then keeps its size and the keys.
        case typingIfFree
    }

    private(set) var phase = Phase.empty
    private(set) var access = Access.watching
    /// Another window had the session when it was opened here. False again once its size changes: that window may have
    /// left it, and Core does not say.
    private(set) var isUsedElsewhere = false
    /// The shown session was open to type in, also once its connection is lost.
    @ObservationIgnored private(set) var wasTypedIn = false
    /// The user typed something for its program, which may not have got it.
    @ObservationIgnored private(set) var hasKeys = false
    /// Something is shown over the terminal. It keeps its size, but gets no key, click nor dropped file.
    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            container.isHidden = isCovered
            if !isCovered { containerResized() }
        }
    }
    /// Keys typed before that, while Core opens the session, are dropped.
    var takesKeys: Bool { access == .typing && phase == .live && !isCovered }
    /// The one Core announced, whoever set it, also when typing: the window only asks for a size.
    private(set) var grid: Grid?
    /// Whether the shown Claude Code has nothing half typed. False when that is not sure.
    var hasEmptyPrompt: Bool { phase == .live && engine?.hasEmptyPrompt == true }
    /// From the request to the first screen handed to the engine.
    private(set) var openingTime: Duration?
    /// The normal one, also of the next sessions. When typing, the program gets the grid that fills the window with it.
    @ObservationIgnored var font = TerminalFont() {
        didSet {
            guard font != oldValue, let engine else { return }
            engine.font = font
            fit()
            containerResized()
        }
    }

    @ObservationIgnored let container = TerminalContainer()
    @ObservationIgnored private var engine: TerminalEngine?
    @ObservationIgnored private var attachment: Attachment?
    @ObservationIgnored private var refit: Task<Void, Never>?

    private let metal: Bool
    @ObservationIgnored private var keyMonitor: Any?
    /// Says whether it kept a key of the window, which then goes nowhere else.
    @ObservationIgnored var holdsKey: ((NSEvent) -> Bool)?
    /// Asked when a session opened to type in is about to take the keys. True when a panel keeps them: it gives them to
    /// the terminal when it closes.
    @ObservationIgnored var keepsKeyboard: (() -> Bool)?
    /// Says whether there is a terminal with this number, once it is shown.
    @ObservationIgnored var onCommandNumber: ((Int) -> Bool)?

    init(metal: Bool) {
        self.metal = metal
        container.onResize = { [weak self] in self?.containerResized() }
        container.onFocus = { [weak self] in self?.attachment?.focus($0) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, let window = container.window, event.window === window else { return event }
            if holdsKey?(event) == true { return nil }
            guard event.type == .keyDown else { return event }
            let engine = engine.flatMap { window.firstResponder === $0.view ? $0 : nil }
            if engine?.takesCommandNumber(event) != true, choosesByPlace(event) { return nil }
            // Also one that is dropped, as its program is gone: the next program must not get the rest.
            if engine != nil { hasKeys = true }
            return engine.map { $0.prepare(event) } ?? event
        }
    }

    /// The menu has ⌘1 to ⌘9 but looks for the digit, which an AZERTY key types only with Shift.
    func choosesByPlace(_ event: NSEvent) -> Bool {
        guard let number = event.commandNumber, event.charactersIgnoringModifiers != "\(number)" else { return false }
        return onCommandNumber?(number) ?? false
    }

    isolated deinit { keyMonitor.map(NSEvent.removeMonitor) }

    /// With `afterLoss`, the connection was lost and is back: the size waits for the first key of the user, and the
    /// keyboard stays where they moved it meanwhile.
    func show(
        _ record: TerminalRecord, on connection: CoreConnection, _ opening: Opening, afterLoss: Bool = false
    ) {
        Signposts.opens()
        clear()
        phase = .opening
        access = opening == .watching ? .watching : .typing
        let start = ContinuousClock.now
        let attachment = Attachment { [weak self] attachment, events in
            self?.receive(events, from: attachment, start: start)
        }
        self.attachment = attachment
        // Core mostly answers before the new terminal is ready.
        if access == .watching { watch(record.address, on: connection, with: attachment) }
        let engine = TerminalEngine(metal: metal, font: font)
        self.engine = engine
        if access == .typing { type(in: record, on: connection, with: attachment, opening, afterLoss: afterLoss) }
        container.show(engine.view)
        // The window then shows the new terminal with its text, never empty.
        attachment.deliver()
        if grid != nil { engine.drawNow() }
        guard access == .typing else { return }

        engine.onInput = { [weak self] in
            if case .keys = $0 {
                guard let self, !isCovered else { return }
                hasKeys = true
            }
            attachment.send($0)
        }
        guard let window = container.window, !isCovered else { return }
        let isFree = window.firstResponder == nil || window.firstResponder === window
        // ↑ and ↓ go from session to session in the list, which keeps them.
        let isInList = opening == .typingIfFree && window.firstResponder is NSTableView
        if afterLoss ? isFree : !isInList { giveKeyboard(to: engine, in: window) }
    }

    /// Opens what carries the keys, then the screen, which so comes with the size of the window. Also away from the main
    /// thread, which has the layout of the window to compute after a click.
    private func type(
        in record: TerminalRecord, on connection: CoreConnection, with attachment: Attachment, _ opening: Opening,
        afterLoss: Bool
    ) {
        let current = Grid(cols: record.cols, rows: record.rows)
        let now = windowGrid ?? current
        Task.detached(priority: .userInitiated) { [weak self] in
            var size = now
            if opening == .typing {
                // Once the window has its layout, and nil when the session is already closed: to type in it, even for a
                // moment, would take the size that another window gave it.
                guard let settled = await self?.size(for: attachment) else { return }
                size = settled ?? current
            }
            // Core does not say who uses a session, but a resumed stream gets the size that it asks for only when nobody
            // does. A size that the session has already would tell nothing: one row less does.
            var asked = size
            if opening == .typingIfFree, size == current { asked.rows -= 1 }
            do {
                // Its output is not read: without credit Core stops sending it, which holds up nothing else.
                let input = try await connection.attach(
                    record.address, size: asked, resumed: afterLoss || opening == .typingIfFree
                ) {
                    switch $0 {
                    case .closed, .disconnected: attachment.push($0)
                    case .output, .resize: break
                    }
                }
                let given = Grid(cols: input.terminal.cols, rows: input.terminal.rows)
                let isUsedElsewhere = opening == .typingIfFree && given != asked
                if isUsedElsewhere {
                    input.close()
                } else {
                    // Also when it has that size: Core then knows that this window uses it, before its first key.
                    if opening == .typingIfFree { input.resize(to: size) }
                    attachment.opened(input)
                }
                // Before the first output, which comes the same way.
                DispatchQueue.main.async { [size] in
                    self?.opened(attachment, at: size, isUsedElsewhere: isUsedElsewhere)
                }
                self?.watch(record.address, on: connection, with: attachment)
            } catch {
                await self?.failed(attachment, error)
            }
        }
    }

    /// Nil when another session is shown. Inside, nil as long as the window has no size.
    private func size(for attachment: Attachment) -> Grid?? {
        self.attachment === attachment ? .some(windowGrid) : nil
    }

    private func opened(_ attachment: Attachment, at size: Grid, isUsedElsewhere: Bool) {
        guard self.attachment === attachment else { return }
        self.isUsedElsewhere = isUsedElsewhere
        guard !isUsedElsewhere else {
            engine?.onInput = nil
            return access = .watching
        }
        wasTypedIn = true
        if container.isFocused { attachment.focus(true) }
        // The window changed meanwhile.
        if let now = windowGrid, now != size, !isCovered { attachment.resize(to: now) }
    }

    /// Asks away from the main thread, which first computes the layout of the window after a click. The user may have
    /// moved on when Core answers: the stream is then closed.
    private nonisolated func watch(_ address: String, on connection: CoreConnection, with attachment: Attachment) {
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                attachment.opened(try await connection.observe(address) { attachment.push($0) })
            } catch {
                await self?.failed(attachment, error)
            }
        }
    }

    private func failed(_ attachment: Attachment, _ error: any Error) {
        guard self.attachment === attachment else { return }
        end(error as? CoreError == .disconnected ? .disconnected : .failed(error.localizedDescription))
    }

    /// Not while a panel is open, which gives them when it closes.
    private func giveKeyboard(to engine: TerminalEngine, in window: NSWindow) {
        if keepsKeyboard?() != true { window.makeFirstResponder(engine.view) }
    }

    /// Sends the keys of the window to the session that the user chose.
    func takeKeyboardForChoice() {
        if let engine, let window = container.window, !isCovered { giveKeyboard(to: engine, in: window) }
    }

    /// Sends the keys of the window here, if a session is shown.
    func takeKeyboard() {
        if let engine, !isCovered { container.window?.makeFirstResponder(engine.view) }
    }

    /// Sends them back here, if the user types in the session and nothing else can be typed in.
    /// SwiftUI leaves the keys to a selected text for a while after it took the text off the screen.
    func takeKeyboardIfFree() {
        guard takesKeys, let window = container.window else { return }
        let isReadOnlyText = (window.firstResponder as? NSTextView)?.isEditable == false
        if window.firstResponder === window || isReadOnlyText { takeKeyboard() }
    }

    func clear() {
        end(.empty)
        // Before the stream closes: Core does not tell the program that it loses the focus with it.
        container.show(nil)
        attachment?.close()
        attachment = nil
        refit?.cancel()
        engine = nil
        grid = nil
        openingTime = nil
        isUsedElsewhere = false
        wasTypedIn = false
        hasKeys = false
    }

    /// The core is going away. The shown program may outlive the others for a moment, but takes no more keys.
    func disconnected() { if phase == .opening || phase == .live { end(.disconnected) } }

    /// From here on nothing reads what is typed.
    private func end(_ phase: Phase) {
        self.phase = phase
        access = .watching
        engine?.onInput = nil
    }

    private func receive(_ events: [StreamEvent], from attachment: Attachment, start: ContinuousClock.Instant) {
        // Late output of the session shown before must never reach the new view.
        guard attachment === self.attachment, let engine else { return }
        for event in events {
            switch event {
            case .resize(let grid):
                if self.grid != nil { isUsedElsewhere = false }
                self.grid = grid
                fit()
                container.scroll.restart()
            case .output(let data):
                let isFirst = phase == .opening
                Signposts.decoding {
                    engine.feed(data) { [weak self] taken in
                        attachment.consumed(taken)
                        guard isFirst else { return }
                        DispatchQueue.main.async { self?.firstScreenTaken(from: attachment, start: start) }
                    }
                }
            case .closed: end(.ended)
            case .disconnected: end(.disconnected)
            }
        }
        followCursor()
    }

    private func followCursor() {
        if let engine, container.scroll.hidesSome { container.scroll.follow(engine.cursor) }
    }

    private func firstScreenTaken(from attachment: Attachment, start: ContinuousClock.Instant) {
        guard attachment === self.attachment, phase == .opening else { return }
        phase = .live
        openingTime = ContinuousClock.now - start
    }

    private func fit() {
        guard let engine, let grid else { return }
        let size = container.contentSize
        if size.width > 0, size.height > 0 { engine.fit(grid, in: size) }
    }

    /// What the window asks for when typing. Nil as long as it has no size or the engine cannot tell.
    private var windowGrid: Grid? {
        let size = container.contentSize
        guard size.width > 0, size.height > 0, let grid = engine?.grid(filling: size) else { return nil }
        let least = TerminalStyle.minGrid
        return Grid(cols: max(grid.cols, least.cols), rows: max(grid.rows, least.rows))
    }

    /// Nothing can paint the screen again.
    private var keepsLastScreen: Bool { phase == .ended || phase == .disconnected }

    /// When typing, Core takes the new size and paints the screen again if that changes it.
    /// Otherwise the grid stays, and only its font follows.
    /// Once the user stops dragging: there is no point in doing it for every pixel. Under a page, which can be wider than
    /// the terminal, it waits for the end of that page.
    private func containerResized() {
        followCursor()
        refit?.cancel()
        guard engine != nil, !keepsLastScreen, !isCovered else { return }
        refit = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let engine, !keepsLastScreen, !isCovered else { return }
            if access == .typing, let size = windowGrid {
                attachment?.resize(to: size)
                if size != grid { return }
            }
            guard engine.needsRefit(in: container.contentSize) else { return }
            fit()
            followCursor()
        }
    }
}

/// Carries a stream's events to the main thread, in order and grouped, and what is typed the other way.
///
/// The screen always comes from a stream that watches, also when typing: there Core announces every size in its
/// place in the output and then paints the whole screen. A stream to type in gets neither.
private final class Attachment: Sendable {
    private struct State {
        var events: [StreamEvent] = []
        var scheduled = false
        var stream: ObservedStream?
        /// Only when typing.
        var input: InteractiveStream?
        var closed = false
        /// Bytes taken before Core's answer gave the stream.
        var early = 0
    }

    private let state = Mutex(State())
    private let receive: @MainActor @Sendable (Attachment, [StreamEvent]) -> Void

    init(receive: @escaping @MainActor @Sendable (Attachment, [StreamEvent]) -> Void) { self.receive = receive }

    func push(_ event: StreamEvent) {
        let schedule = state.withLock { state -> Bool in
            guard !state.closed else { return false }
            state.events.append(event)
            if case .output = event { Signposts.bytesArrived() }
            defer { state.scheduled = true }
            return !state.scheduled
        }
        guard schedule else { return }
        DispatchQueue.main.async { [self] in
            state.withLock { $0.scheduled = false }
            deliver()
        }
    }

    /// Hands over what came so far, if anything did.
    @MainActor func deliver() {
        let events = state.withLock { state in
            defer { state.events = [] }
            return state.events
        }
        if !events.isEmpty { receive(self, events) }
    }

    func opened(_ input: InteractiveStream) {
        let closed = state.withLock { state in
            state.input = input
            return state.closed
        }
        if closed { input.close() }
    }

    func opened(_ stream: ObservedStream) {
        let (closed, early) = state.withLock { state in
            state.stream = stream
            return (state.closed, state.early)
        }
        if closed { stream.close() } else if early > 0 { stream.consumed(early) }
    }

    func consumed(_ bytes: Int) {
        let stream = state.withLock { state in
            if state.stream == nil { state.early += bytes }
            return state.stream
        }
        stream?.consumed(bytes)
    }

    /// Nil when the session is only watched, and until Core has answered. What is typed then is dropped: kept, it
    /// would reach the program later, when the user no longer expects it.
    private var input: InteractiveStream? { state.withLock { $0.input } }

    func send(_ input: TerminalInput) {
        switch input {
        case .keys(let data):
            guard let input = self.input else { return }
            Signposts.keySent()
            input.send(keys: data)
        case .reply(let data): self.input?.reply(data)
        }
    }

    func focus(_ focused: Bool) { input?.focus(focused) }

    func resize(to grid: Grid) { input?.resize(to: grid) }

    func close() {
        let (stream, input) = state.withLock { state in
            state.closed = true
            state.events = []
            return (state.stream, state.input)
        }
        input?.close()
        stream?.close()
    }
}

final class TerminalContainer: NSView {
    var onResize: (() -> Void)?
    var onFocus: ((Bool) -> Void)?
    /// Whether keys go to the terminal: its view is the first responder of the key window.
    private(set) var isFocused = false { didSet { if isFocused != oldValue { onFocus?(isFocused) } } }
    private var firstResponder: NSKeyValueObservation?
    let scroll = TerminalScroll()
    var shownView: NSView? { scroll.documentView }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = TerminalStyle.background.cgColor
        clipsToBounds = true
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var contentSize: CGSize {
        let insets = Theme.terminalInsets
        return CGSize(
            width: bounds.width - insets.left - insets.right, height: bounds.height - insets.top - insets.bottom)
    }

    func show(_ view: NSView?) {
        scroll.show(view)
        updateFocus()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        // The terminal takes half a point more than it needs, which is nothing to scroll.
        scroll.frame = CGRect(
            x: Theme.terminalInsets.left, y: Theme.terminalInsets.top, width: max(0, contentSize.width + 1),
            height: max(0, contentSize.height + 1))
        if changed { onResize?() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let window { center.addObserver(self, selector: #selector(updateFocus), name: name, object: window) }
        }
        firstResponder = window?.observe(\.firstResponder) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.updateFocus() }
        }
        updateFocus()
    }

    @objc private func updateFocus() {
        guard let window, window.isKeyWindow, let view = shownView else { return isFocused = false }
        isFocused = window.firstResponder === view
    }
}
