import Foundation

/// The server of one Codex session, which its terminal uses too. While it runs it follows which conversation the
/// terminal shows. It reads that one only while someone watches.
public actor CodexLink {
    private let socket: String
    /// Where the script that starts Codex says how it went.
    private let journal: URL
    private var connection: CodexSocket?
    private var isRunning = false
    private var version: String?
    private var threads = CodexThreads()
    private var thread: CodexThread?
    /// Codex said what it has open.
    private var isGreeted = false
    /// The conversation whose events come to this connection.
    private var followed: String?
    /// What came for a conversation while its history was read.
    private var early: [Said]?
    private var problem: ConversationProblem?
    /// Codex did not say at the start what it has open: nothing can be read on this connection.
    private var isUnknown = false
    /// The first message of a conversation came while its history was asked for.
    private var hasBegun = false
    /// The conversations that this link took up: the server says it as when the terminal does.
    private var taken: [String: Int] = [:]
    private var watcher: (id: UUID, states: AsyncStream<ConversationState>.Continuation)?
    /// The messages being sent while nobody watches: each needs the conversation on screen.
    private var sending = 0
    private var isPublishing = false
    private var made = 0
    private var calls: [Int: CheckedContinuation<Said, any Error>] = [:]

    /// One message of the server. It is read once, then never changed.
    private struct Said: @unchecked Sendable {
        let object: [String: Any]
        var method: String? { object["method"] as? String }
        var parameters: [String: Any] { object["params"] as? [String: Any] ?? [:] }
        var thread: String? { parameters["threadId"] as? String }
    }

    private struct Refusal: Error {
        let code: Int
        let message: String
        /// A conversation without a first message has no history yet.
        var isEmpty: Bool { message.contains("no rollout") || message.contains("not materialized") }
    }

    public init(socket: String, journal: URL) { (self.socket, self.journal) = (socket, journal) }

    // MARK: The server

    /// Stays connected until cancelled, or until Codex says that its server did not start.
    public func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        while !Task.isCancelled {
            if let connection = CodexSocket(socket), await connection.open() {
                await follow(connection)
            } else if (try? String(contentsOf: journal, encoding: .utf8))?.contains("failed") == true {
                problem = .notStarted
                publish()
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Its session has ended, and its server with it.
    public func end() {
        guard connection == nil, thread == nil, problem == nil else { return }
        problem = .ended
        publish()
    }

    private func follow(_ connection: CodexSocket) async {
        self.connection = connection
        (threads, problem, isUnknown, isGreeted) = (CodexThreads(), nil, false, false)
        let greeting = Task { await self.greet() }
        await withTaskCancellationHandler {
            for await data in connection.messages {
                guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    changed()
                    continue
                }
                receive(Said(object: object))
            }
        } onCancel: {
            connection.close()
        }
        connection.close()
        greeting.cancel()
        self.connection = nil
        let waiting = calls
        calls = [:]
        for call in waiting.values { call.resume(throwing: DeliveryProblem.noAnswer) }
        // What was read stays. What it asked is asked again on the next connection.
        (followed, early, taken) = (nil, nil, [:])
        thread?.forgetRequests()
        if thread == nil { problem = .ended }
        publish()
    }

    private func greet() async {
        do {
            let me: [String: Any] = ["name": "pavonis", "title": "Pavonis", "version": "1"]
            let said = try await call(
                "initialize", ["clientInfo": me, "capabilities": ["experimentalApi": true]])
            // « codex-tui/0.180.0 (Mac OS …) »
            version = (said["userAgent"] as? String)?.split(separator: "/").dropFirst().first
                .flatMap { $0.split(separator: " ").first.map(String.init) }
            send(["method": "initialized"])
            guard let loaded = try await call("thread/loaded/list", [:])["data"] as? [String] else {
                throw CodexThread.Unreadable()
            }
            for id in loaded where !threads.knows(id) { try await learn(id) }
            threads.settle()
            isGreeted = true
            publish()
            await showThread()
        } catch {
            isUnknown = true
            explain(error)
        }
    }

    private func learn(_ id: String) async throws {
        guard let found = try await call("thread/read", ["threadId": id])["thread"] as? [String: Any] else {
            throw CodexThread.Unreadable()
        }
        threads.add(found)
    }

    // MARK: What it says

    private func receive(_ said: Said) {
        guard let method = said.method else {
            guard let id = said.object["id"] as? Int, let call = calls.removeValue(forKey: id) else { return }
            if let error = said.object["error"] as? [String: Any] {
                call.resume(
                    throwing: Refusal(
                        code: error["code"] as? Int ?? 0, message: error["message"] as? String ?? "Codex"))
            } else {
                call.resume(returning: said)
            }
            return
        }
        switch method {
        case "thread/started":
            if let found = said.parameters["thread"] as? [String: Any], let id = found["id"] as? String,
                threads.add(found)
            {
                show(id)
            }
        case "thread/closed":
            if let id = said.thread { close(id) }
        case "thread/goal/cleared", "thread/goal/updated":
            guard let id = said.thread else { return }
            if let count = taken[id] {
                taken[id] = count > 1 ? count - 1 : nil
            } else {
                show(id)
            }
        case "thread/readState/changed":
            let state = said.parameters["readState"] as? [String: Any]
            if let id = said.thread, state?["firstUnread"] is NSNull { show(id) }
        case "thread/status/changed":
            let status = said.parameters["status"] as? [String: Any]
            // Its first message gives it a history.
            if let id = said.thread, id == threads.shown, followed != id, status?["type"] as? String == "active" {
                hasBegun = true
                Task { await self.showThread() }
            }
        default:
            guard let id = said.thread, id == followed || id == threads.shown else { return }
            if early != nil { early?.append(said) } else if id == followed { apply(said) }
        }
    }

    private func apply(_ said: Said) {
        guard let method = said.method, said.thread == followed, thread != nil else { return }
        do {
            if let id = said.object["id"] {
                try thread?.ask(id, method, said.parameters)
            } else {
                try thread?.apply(method, said.parameters)
            }
            publish()
        } catch { changed() }
    }

    // MARK: The conversation

    private func show(_ id: String) {
        guard threads.shown != id || !threads.knows(id) else { return }
        guard threads.knows(id) else {
            Task {
                try? await self.learn(id)
                self.threads.show(id)
                await self.showThread()
            }
            return
        }
        threads.show(id)
        // The one before goes at once.
        publish()
        Task { await self.showThread() }
    }

    private func close(_ id: String) {
        let shown = threads.shown
        threads.close(id)
        if followed == id { followed = nil }
        if threads.shown != shown {
            publish()
            Task { await self.showThread() }
        }
    }

    /// Reads the conversation on screen, for who watches, and lets the one before go: Codex keeps what is followed.
    private func showThread() async {
        guard connection != nil, early == nil else { return }
        while let id = wanted, followed != id {
            (early, hasBegun) = ([], false)
            defer { early = nil }
            await letGo()
            do {
                var read = CodexThread(id: id)
                do {
                    taken[id, default: 0] += 1
                    _ = try await call("thread/resume", ["threadId": id, "excludeTurns": true])
                    followed = id
                    var cursor: String?
                    repeat {
                        var page: [String: Any] = [
                            "threadId": id, "limit": 50, "itemsView": "full", "sortDirection": "asc",
                        ]
                        page["cursor"] = cursor
                        let said = try await call("thread/turns/list", page)
                        guard let turns = said["data"] as? [[String: Any]] else { throw CodexThread.Unreadable() }
                        try read.add(turns: turns)
                        cursor = turns.isEmpty ? nil : said["nextCursor"] as? String
                    } while cursor != nil
                } catch let refusal as Refusal where refusal.isEmpty {
                    taken[id] = nil
                    if wanted != id || hasBegun { continue }
                    // Its first message is followed by a change of its status.
                    (thread, problem) = (read, nil)
                    publish()
                    return
                }
                guard wanted == id else { continue }
                (thread, problem) = (read, nil)
                let came = early ?? []
                early = nil
                for said in came { apply(said) }
            } catch {
                explain(error)
                return
            }
        }
        // It is known, and nobody watches or nothing is open.
        if wanted == nil { await letGo() }
        publish()
    }

    /// The one on screen, while someone watches or sends.
    private var wanted: String? { watcher == nil && sending == 0 ? nil : threads.shown }

    private func letGo() async {
        guard let id = followed else { return }
        followed = nil
        taken[id] = nil
        _ = try? await call("thread/unsubscribe", ["threadId": id])
    }

    private func explain(_ error: any Error) {
        // The end of the connection says it itself.
        if connection != nil, !(error is CancellationError) { changed() }
    }

    private func changed() {
        problem = .changed(version: version)
        publish()
    }

    // MARK: Who watches

    /// What it reads from now on, for one page at a time.
    public func watch() -> AsyncStream<ConversationState> {
        let id = UUID()
        let (states, inbox) = AsyncStream<ConversationState>.makeStream(bufferingPolicy: .bufferingNewest(1))
        watcher?.states.finish()
        watcher = (id, inbox)
        inbox.onTermination = { _ in Task { await self.stopWatching(id) } }
        // All of it is read again: what was not understood may be over.
        if case .changed = problem, !isUnknown { (problem, followed) = (nil, nil) }
        inbox.yield(state)
        Task { await self.showThread() }
        return states
    }

    private func stopWatching(_ id: UUID) async {
        guard watcher?.id == id else { return }
        watcher = nil
        await showThread()
    }

    private var state: ConversationState {
        var state = ConversationState()
        // Only the one on screen. After the end of its server, nothing changes any more.
        if let thread, connection == nil || thread.conversation.id == threads.shown {
            state.conversation = thread.conversation
            state.question = thread.requests.first?.question
        }
        state.isRead = state.conversation != nil || isGreeted && threads.shown == nil
        state.problem = threads.isUnsure && connection != nil ? .unsure : problem
        return state
    }

    /// Text comes in small pieces: the page gets them together.
    private func publish() {
        guard !isPublishing, watcher != nil else { return }
        isPublishing = true
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            self.isPublishing = false
            self.watcher?.states.yield(self.state)
        }
    }

    // MARK: What it is told

    public func answer(_ question: PendingQuestion, _ answer: HeldQuestion.Answer) throws {
        guard connection != nil, thread?.conversation.id == threads.shown, let asked = thread?.requests.first,
            asked.question?.id == question.id,
            let result = asked.result(answer)
        else { throw DeliveryProblem.noAnswer }
        send(["id": asked.isNumber ? (Int(asked.id) ?? 0) as Any : asked.id, "result": result])
    }

    /// Gives a message to the conversation on screen: to the turn that goes on, else it starts one.
    public func send(_ text: String) async throws {
        // While someone watches, it is the one that the page shows, and no other.
        let isAlone = watcher == nil
        if isAlone { sending += 1 }
        defer {
            if isAlone {
                sending -= 1
                Task { await self.showThread() }
            }
        }
        if isAlone {
            await showThread()
            // It may be being read already.
            while early != nil { try await Task.sleep(for: .milliseconds(20)) }
        }
        guard connection != nil, let id = threads.shown, thread?.conversation.id == id else {
            throw DeliveryProblem.noAnswer
        }
        let input: [[String: Any]] = [["type": "text", "text": text, "text_elements": [Any]()]]
        try await deliver {
            if self.followed == id, let turn = self.thread?.turn {
                do {
                    _ = try await self.call(
                        "turn/steer", ["threadId": id, "expectedTurnId": turn, "input": input])
                    return
                } catch is Refusal {
                    // The turn has just ended.
                }
            }
            _ = try await self.call("turn/start", ["threadId": id, "input": input])
        }
    }

    public func stop() async throws {
        guard let id = followed, let turn = thread?.turn else { throw DeliveryProblem.noAnswer }
        try await deliver { _ = try await self.call("turn/interrupt", ["threadId": id, "turnId": turn]) }
    }

    private func deliver(_ body: () async throws -> Void) async throws {
        do { try await body() } catch let refusal as Refusal { throw DeliveryProblem.refused(refusal.message) }
    }

    /// Asks the server and gives what it answers.
    private func call(_ method: String, _ parameters: [String: Any]) async throws -> [String: Any] {
        guard connection != nil else { throw DeliveryProblem.noAnswer }
        made += 1
        let id = made
        let limit = Task {
            try await Task.sleep(for: .seconds(15))
            self.giveUp(id)
        }
        defer { limit.cancel() }
        let said = try await withCheckedThrowingContinuation { (call: CheckedContinuation<Said, any Error>) in
            calls[id] = call
            send(["id": id, "method": method, "params": parameters])
        }
        guard let result = said.object["result"] as? [String: Any] else { throw CodexThread.Unreadable() }
        return result
    }

    private func giveUp(_ id: Int) { calls.removeValue(forKey: id)?.resume(throwing: DeliveryProblem.noAnswer) }

    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
        connection?.send(data)
    }
}
