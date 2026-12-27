import CloudAgents
import FakeServer
import Foundation
import Synchronization
import Testing

@testable import Pavonis

/// What Claude Code and Codex say of their quota, from made-up samples of their answers.
@Suite struct AgentQuotaTests {
    private func claude(_ limits: String) -> String {
        """
        {"type":"system","subtype":"init"}
        {"type":"assistant","message":{},"usage_report":{"session":{},"rate_limits":\(limits)}}
        {"type":"result","is_error":false}
        """
    }

    @Test func readsTheWindowsOfClaudeCode() throws {
        let windows = try QuotaReader.claudeWindows(
            status: 0,
            output: claude(
                """
                {"limits":[{"kind":"session","percent":6.4,"resets_at":"2026-12-27T13:30:00+00:00","scope":null},\
                {"kind":"weekly_all","percent":3,"resets_at":null},\
                {"kind":"weekly_scoped","percent":91,"resets_at":"2026-12-31T17:00:00.123456+00:00",\
                "scope":{"model":{"display_name":"Fable"}}},\
                {"kind":"monthly_new","percent":50}],"extra_usage":null}
                """))
        #expect(
            windows == [
                QuotaWindow(kind: .fiveHours, usedPercent: 6, resetsAt: Date(timeIntervalSince1970: 1_798_378_200)),
                QuotaWindow(kind: .week, usedPercent: 3, resetsAt: nil),
                QuotaWindow(
                    kind: .weekOf("Fable"), usedPercent: 91, resetsAt: Date(timeIntervalSince1970: 1_798_736_400)),
            ])
    }

    @Test func claudeCodeWithoutWindowsSaysNone() throws {
        for output in [claude("null"), claude("{\"limits\":null}"), "{\"type\":\"result\",\"is_error\":false}"] {
            #expect(try QuotaReader.claudeWindows(status: 0, output: output) == [], "\(output)")
        }
    }

    @Test func claudeCodeThatFailsIsNotAnEmptyAnswer() {
        for (status, output) in [
            (1, claude("null")), (0, ""), (0, "Unknown command"), (0, "{\"type\":\"result\",\"is_error\":true}"),
        ] {
            #expect(throws: QuotaProblem.self, "\(status) \(output)") {
                try QuotaReader.claudeWindows(status: Int32(status), output: output)
            }
        }
    }

    @Test func readsTheWindowsOfCodex() throws {
        let line = """
            {"id":2,"result":{"rateLimits":{"limitId":"codex",\
            "primary":{"usedPercent":34,"windowDurationMins":300,"resetsAt":1798393230},\
            "secondary":{"usedPercent":12.6,"windowDurationMins":10080,"resetsAt":null},"planType":"plus"}}}
            """
        #expect(QuotaReader.isCodexAnswer(line))
        #expect(
            try QuotaReader.codexWindows(line) == [
                QuotaWindow(kind: .fiveHours, usedPercent: 34, resetsAt: Date(timeIntervalSince1970: 1_798_393_230)),
                QuotaWindow(kind: .week, usedPercent: 13, resetsAt: nil),
            ])
        let other = """
            {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":1,"windowDurationMins":1440},\
            "secondary":{"usedPercent":2,"windowDurationMins":null}}}}
            """
        #expect(try QuotaReader.codexWindows(other).map(\.kind) == [.other(minutes: 1440), .other(minutes: nil)])
        let none = "{\"id\":2,\"result\":{\"rateLimits\":{\"primary\":null,\"secondary\":null}}}"
        #expect(try QuotaReader.codexWindows(none) == [])
    }

    @Test func codexSaysNothingBeforeItsAnswer() {
        for line in [
            "{\"id\":1,\"result\":{}}", "{\"method\":\"account/updated\",\"params\":{}}",
            "{\"id\":2,\"method\":\"item/asked\"}", "warning",
        ] {
            #expect(!QuotaReader.isCodexAnswer(line), "\(line)")
        }
    }

    @Test func anApiKeyHasNoWindowAndAnyOtherErrorIsAFailure() throws {
        func error(_ message: String) -> String { "{\"id\":2,\"error\":{\"code\":-32600,\"message\":\"\(message)\"}}" }
        #expect(try QuotaReader.codexWindows(error("chatgpt authentication required to read rate limits")) == [])
        for line in [error("failed to fetch codex rate limits"), "{\"id\":2}", nil] {
            #expect(throws: QuotaProblem.self, "\(line ?? "no line")") { try QuotaReader.codexWindows(line) }
        }
    }

    @Test func aWindowIsCloseFrom75AndCriticalFrom90() {
        let levels = [74, 75, 89, 90].map { QuotaWindow(kind: .week, usedPercent: $0, resetsAt: nil).level }
        #expect(levels == [.normal, .close, .close, .critical])
    }
}

/// Running the programs, with scripts in their place: a real one is never found.
@Suite struct QuotaReaderTests {
    /// A folder that holds this script under the name of Codex, and the variables that lead to it.
    private func withCodex(_ script: String, _ body: (URL, [String: String]) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pavonis-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let codex = folder.appending(path: "codex")
        try "#!/bin/sh\n\(script)\n".write(to: codex, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.path)
        try await body(folder, ["PATH": "\(folder.path):/bin", "FOLDER": folder.path])
    }

    @Test func aProgramThatEndsWithoutAnsweringIsAFailure() async throws {
        // Also before it has read what it is sent.
        try await withCodex("exit 0") { _, environment in
            for _ in 1...20 {
                await #expect(throws: QuotaProblem.self) {
                    try await QuotaReader.read(.codex, environment: environment)
                }
            }
        }
        await #expect(throws: QuotaProblem.self) {
            try await QuotaReader.read(.codex, environment: ["PATH": "/nowhere"])
        }
    }

    @Test func aReadThatIsCancelledEndsItsProgram() async throws {
        try await withCodex("echo $$ > \"$FOLDER/pid\"; exec sleep 60") { folder, environment in
            let read = Task { try await QuotaReader.read(.codex, environment: environment) }
            var pid: pid_t?
            let deadline = ContinuousClock.now + .seconds(10)
            while pid == nil {
                try #require(ContinuousClock.now < deadline, "the program started")
                try await Task.sleep(for: .milliseconds(5))
                pid = (try? String(contentsOf: folder.appending(path: "pid"), encoding: .utf8))
                    .flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
            read.cancel()
            await #expect(throws: CancellationError.self) { try await read.value }
            #expect(kill(try #require(pid), 0) != 0, "the program still runs")
        }
    }
}

/// When the programs are asked, and what is kept of their answers, with a reader that asks none.
@MainActor @Suite struct AgentQuotasTests {
    private final class Fake: Sendable {
        struct State {
            var now = Date(timeIntervalSince1970: 1_000_000)
            var asked: [AgentProgram] = []
            /// Nil fails.
            var windows: [QuotaWindow]? = []
        }

        let state = Mutex(State())
        let clock = ManualClock()

        @MainActor func quotas() -> AgentQuotas {
            AgentQuotas(
                pace: PollingPace(visible: .seconds(300), hidden: .seconds(1800), clock: clock),
                now: { self.state.withLock { $0.now } },
                read: { program, _ in
                    try self.state.withLock { state in
                        state.asked.append(program)
                        guard let windows = state.windows else { throw QuotaProblem() }
                        return windows
                    }
                })
        }

        var asked: [AgentProgram] { state.withLock { $0.asked } }
        var now: Date { state.withLock { $0.now } }
        func answer(_ windows: [QuotaWindow]?) { state.withLock { $0.windows = windows } }

        /// Both the time of day and the clock of the pauses.
        func advance(by seconds: Int) {
            state.withLock { $0.now += TimeInterval(seconds) }
            clock.advance(by: .seconds(seconds))
        }
    }

    private func eventually(_ what: Testing.Comment, _ isTrue: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(ContinuousClock.now < deadline, what)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// One run of `follow`, from its first round until it pauses, for as long as `body` runs.
    private func following(
        _ quotas: AgentQuotas, _ programs: Set<AgentProgram>, _ fake: Fake, _ body: () async throws -> Void = {}
    ) async throws {
        let task = Task { await quotas.follow(programs) { [:] } }
        try await fake.clock.sleeping()
        try await body()
        task.cancel()
        await task.value
        try await fake.clock.sleeping(\.isEmpty)
    }

    private func window(_ percent: Int, resetsAt: Date? = nil) -> QuotaWindow {
        QuotaWindow(kind: .fiveHours, usedPercent: percent, resetsAt: resetsAt)
    }

    @Test func aNewRunDoesNotAskAgainWhatWasJustRead() async throws {
        let (fake, start) = (Fake(), Date(timeIntervalSince1970: 1_000_000))
        fake.answer([window(10)])
        let quotas = fake.quotas()
        try await following(quotas, [.claudeCode], fake)
        #expect(fake.asked == [.claudeCode])
        #expect(quotas.readings[.claudeCode] == .init(windows: [window(10)], readAt: start))

        fake.advance(by: 200)
        try await following(quotas, [.claudeCode, .codex], fake) {
            #expect(fake.asked == [.claudeCode, .codex])
            // Five minutes later, the pause ends and both are asked.
            fake.advance(by: 300)
            try await eventually("both again") { fake.asked == [.claudeCode, .codex, .claudeCode, .codex] }
        }
    }

    @Test func aHiddenWindowAsksLessOften() async throws {
        let fake = Fake()
        let quotas = fake.quotas()
        try await following(quotas, [.codex], fake) {
            quotas.setHidden(true)
            try await fake.clock.sleeping { $0 == [.seconds(1800)] }
            fake.advance(by: 300)
            #expect(fake.asked == [.codex])
            quotas.setHidden(false)
            try await eventually("read on coming back") { fake.asked == [.codex, .codex] }
        }
    }

    @Test func aFailureOrAnEmptyAnswerKeepsWhatWasRead() async throws {
        let fake = Fake()
        fake.answer([window(10)])
        let quotas = fake.quotas()
        let first = fake.now
        try await following(quotas, [.claudeCode], fake)
        fake.answer(nil)
        fake.advance(by: 300)
        try await following(quotas, [.claudeCode], fake)
        #expect(quotas.readings[.claudeCode] == .init(windows: [window(10)], readAt: first, hasFailed: true))

        fake.answer([])
        fake.advance(by: 300)
        try await following(quotas, [.claudeCode], fake)
        #expect(quotas.readings[.claudeCode] == .init(windows: [window(10)], readAt: first))
        #expect(fake.asked.count == 3)
    }

    @Test func aWindowThatHasStartedAgainGoes() async throws {
        let fake = Fake()
        let soon = window(80, resetsAt: fake.now + 400)
        let later = QuotaWindow(kind: .week, usedPercent: 5, resetsAt: fake.now + 100_000)
        fake.answer([soon, later])
        let quotas = fake.quotas()
        try await following(quotas, [.claudeCode], fake)
        #expect(quotas.readings[.claudeCode]?.windows == [soon, later])
        fake.answer(nil)
        fake.advance(by: 400)
        try await following(quotas, [.claudeCode], fake)
        #expect(quotas.readings[.claudeCode]?.windows == [later])
    }

    @Test func aReadCutOffChangesNothing() async throws {
        let started = Mutex(false)
        let quotas = AgentQuotas(read: { _, _ in
            started.withLock { $0 = true }
            try await Task.sleep(for: .seconds(60))
            return []
        })
        let task = Task { await quotas.follow([.claudeCode]) { [:] } }
        try await eventually("asked") { started.withLock { $0 } }
        task.cancel()
        await task.value
        #expect(quotas.readings.isEmpty)
    }

    @Test func withoutAProgramNothingIsAsked() async {
        let fake = Fake()
        await fake.quotas().follow([]) { [:] }
        #expect(fake.asked.isEmpty)
    }
}
