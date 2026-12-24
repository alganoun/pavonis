import Foundation
import GitLab
import Testing

@testable import CloudAgents

@Suite struct LabelConfigTests {
    private func decode(_ data: Data) throws -> LabelConfig { try JSONDecoder().decode(LabelConfig.self, from: data) }

    @Test func decodesTheFullExample() throws {
        let json = """
            {
              "host": "gitlab.example", "project": "group/subgroup/project",
              "triggerLabel": "agent::start",
              "followLabel": "cloud-agent",
              "statuses": { "agent::working": "running", "agent::question": "needsInput" },
              "botMarker": "my-agent"
            }
            """
        let config = try decode(Data(json.utf8))
        #expect(config.repository == Repository(host: "gitlab.example", project: "group/subgroup/project"))
        #expect(config.triggerLabel == "agent::start")
        #expect(config.followLabel == "cloud-agent")
        #expect(config.statuses == ["agent::working": .running, "agent::question": .needsInput])
        #expect(config.botMarker == "my-agent")
    }

    @Test(
        arguments: [
            ("host", ""), ("host", "  "), ("host", "https://forge.test"), ("host", "forge.test/api"),
            ("project", ""), ("project", " "), ("project", "/atelier/web"), ("project", "atelier/web/"),
            ("triggerLabel", ""), ("triggerLabel", " "), ("botMarker", ""), ("botMarker", "\n"),
            ("followLabel", ""), ("followLabel", " "),
        ] as [(String, String)])
    func rejectsAValueThatCannotWorkAndNamesItsKey(key: String, value: String) throws {
        let error = try #require(throws: DecodingError.self) { try decode(configJSON([key: value])) }
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Not a corrupted value: \(error)")
            return
        }
        #expect(context.codingPath.map(\.stringValue) == [key])
    }

    @Test func rejectsAStatusThatDoesNotExist() throws {
        let json = #"{"host":"a.test","project":"a/b","triggerLabel":"go","botMarker":"bot","statuses":{"x":"runing"}}"#
        #expect(throws: DecodingError.self) { try decode(Data(json.utf8)) }
    }

    @Test func rejectsAMissingKey() throws {
        let json = #"{"host":"a.test","project":"a/b","triggerLabel":"go","statuses":{}}"#
        #expect(throws: DecodingError.self) { try decode(Data(json.utf8)) }
    }

    @Test func theFollowLabelIsOptionalAndNeverAStatus() throws {
        #expect(try sampleConfig().followLabel == nil)
        let config = try decode(configJSON(["followLabel": "agent::done"]))
        #expect(config.status(of: ["agent::start", "agent::done"]) == .queued)
        #expect(config.status(of: ["agent::working", "agent::done"]) == .running)
    }

    private func file(_ entries: [Data]) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        let list = entries.map { String(decoding: $0, as: UTF8.self) }.joined(separator: ",")
        try Data("[\(list)]".utf8).write(to: file)
        return file
    }

    @Test func readsTheSettingsFile() throws {
        let file = try file([configJSON(), configJSON(["project": "atelier/api"])])
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try CloudSettings.read(file).map(\.repository.project) == ["atelier/web", "atelier/api"])
    }

    @Test func namesTheWrongKeyOfTheSettingsFile() throws {
        let file = try file([configJSON(), configJSON(["botMarker": " "])])
        defer { try? FileManager.default.removeItem(at: file) }
        let error = try #require(throws: DecodingError.self) { try CloudSettings.read(file) }
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Not a corrupted value: \(error)")
            return
        }
        #expect(context.codingPath.map(\.intValue) == [1, nil])
        #expect(context.codingPath.last?.stringValue == "botMarker")
    }

    @Test func aRepositoryHasLabelsCursorOrBoth() throws {
        let alone = Data(#"{"host":"forge.test","project":"atelier/search","cursor":{}}"#.utf8)
        var both = try #require(JSONSerialization.jsonObject(with: configJSON()) as? [String: Any])
        both["cursor"] = ["startingBranch": "main", "opensMergeRequest": false]
        let file = try file([configJSON(), alone, JSONSerialization.data(withJSONObject: both)])
        defer { try? FileManager.default.removeItem(at: file) }
        let settings = try CloudSettings.read(file)
        #expect(settings.map { $0.labels == nil } == [false, true, false])
        #expect(
            settings.map(\.cursor) == [
                nil, CursorConfig(startingBranch: nil, opensMergeRequest: true),
                CursorConfig(startingBranch: "main", opensMergeRequest: false),
            ])
    }

    @Test(arguments: [
        (#"{"host":"forge.test","project":"atelier/web"}"#, "triggerLabel"),
        (#"{"host":"forge.test","project":"atelier/web","cursor":{},"botMarker":"bot"}"#, "triggerLabel"),
        (#"{"host":"https://forge.test","project":"atelier/web","cursor":{}}"#, "host"),
        (#"{"host":"forge.test","project":"/atelier/web","cursor":{}}"#, "project"),
        (#"{"host":"forge.test","project":"atelier/web","cursor":{"startingBranch":" "}}"#, "startingBranch"),
    ])
    func namesTheKeyOfARepositoryThatIsMissingOrWrong(entry: String, key: String) throws {
        let error = try #require(throws: DecodingError.self) {
            try JSONDecoder().decode(CloudSettings.self, from: Data(entry.utf8))
        }
        switch error {
        case .keyNotFound(let missing, _): #expect(missing.stringValue == key)
        case .dataCorrupted(let context): #expect(context.codingPath.last?.stringValue == key)
        default: throw error
        }
    }

    // MARK: Writing the file

    private func entry(_ project: String, cursor: CursorConfig? = CursorConfig()) -> CloudSettings {
        CloudSettings(repository: Repository(host: "forge.test", project: project), cursor: cursor)
    }

    @Test func writesWhatItCanReadBackAndKeepsTheOthersInTheirPlace() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Neither the file nor its folder is there yet.
        let file = folder.appending(path: "Cloud agents/one.json")
        let web = Repository(host: "forge.test", project: "atelier/web")
        let full = CloudSettings(
            repository: web,
            labels: LabelConfig(
                repository: web, triggerLabel: "agent::start", followLabel: "cloud-agent",
                statuses: ["agent::working": .running, "agent::done": .finished, "merged": .finished],
                botMarker: "bot"),
            cursor: CursorConfig(startingBranch: "main", opensMergeRequest: false))
        #expect(try CloudSettings.replace(nil, with: full, in: file) == [full])
        #expect(try CloudSettings.replace(nil, with: entry("atelier/api"), in: file).count == 2)
        #expect(try CloudSettings.read(file) == [full, entry("atelier/api")])

        _ = try CloudSettings.replace(web, with: entry("atelier/site"), in: file)
        #expect(try CloudSettings.read(file) == [entry("atelier/site"), entry("atelier/api")])
        _ = try CloudSettings.replace(entry("atelier/site").repository, with: nil, in: file)
        #expect(try CloudSettings.read(file) == [entry("atelier/api")])
    }

    @Test func aRefusedWriteLeavesTheFileAsItIs() throws {
        let file = try file([configJSON()])
        defer { try? FileManager.default.removeItem(at: file) }
        func expectUntouched(_ body: () throws -> Void) throws {
            let before = try Data(contentsOf: file)
            #expect(throws: (any Error).self) { try body() }
            #expect(try Data(contentsOf: file) == before)
        }
        let known = try #require(try CloudSettings.read(file).first?.repository)
        try expectUntouched {
            _ = try CloudSettings.replace(
                nil, with: CloudSettings(repository: known, cursor: CursorConfig()), in: file)
        }
        // Without any service, it could not be read back.
        try expectUntouched { _ = try CloudSettings.replace(nil, with: entry("atelier/api", cursor: nil), in: file) }
        try Data("{".utf8).write(to: file)
        try expectUntouched { _ = try CloudSettings.replace(nil, with: entry("atelier/api"), in: file) }
    }

    @Test func saysWhenThereIsNoSettingsFile() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        #expect(throws: CocoaError.self) { try CloudSettings.read(file) }
    }

    @Test func aTriggerLabelAloneMeansQueued() throws {
        #expect(try sampleConfig().status(of: ["agent::start"]) == .queued)
        #expect(try sampleConfig().status(of: ["bug", "agent::start"]) == .queued)
    }

    @Test func aStatusLabelWithTheTriggerLabelGivesThatStatus() throws {
        #expect(try sampleConfig().status(of: ["agent::start", "agent::working"]) == .running)
        #expect(try sampleConfig().status(of: ["agent::start", "agent::question", "bug"]) == .needsInput)
    }

    @Test func aStatusLabelAloneGivesThatStatus() throws {
        #expect(try sampleConfig().status(of: ["agent::done"]) == .finished)
    }

    @Test func contradictingLabelsAreUnknownAndNotQueued() throws {
        #expect(try sampleConfig().status(of: ["agent::start", "agent::working", "agent::done"]) == .unknown)
        #expect(try sampleConfig().status(of: ["agent::working", "agent::done"]) == .unknown)
    }

    @Test func noTriggerAndNoKnownLabelIsUnknown() throws {
        #expect(try sampleConfig().status(of: ["bug", "urgent"]) == .unknown)
        #expect(try sampleConfig().status(of: [String]()) == .unknown)
    }

    // MARK: History

    /// `+label` adds it and `-label` takes it off, at a second of 1970. Their numbers are in the order given.
    private func events(_ changes: (Int, String?)...) throws -> [LabelEvent] {
        let objects = changes.enumerated().map { id, change -> [String: Any] in
            var object: [String: Any] = [
                "id": id, "created_at": change.0, "action": change.1?.first == "-" ? "remove" : "add",
            ]
            // A label that was deleted since is null.
            object["label"] = change.1.map { ["name": String($0.dropFirst())] } ?? NSNull()
            return object
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode([LabelEvent].self, from: JSONSerialization.data(withJSONObject: objects))
    }

    private func step(_ status: CloudAgentStatus, _ second: Int) -> CloudAgent.Step {
        .init(status: status, date: Date(timeIntervalSince1970: Double(second)))
    }

    private func history(_ events: [LabelEvent]) throws -> [CloudAgent.Step] {
        try sampleConfig().history(of: events)
    }

    @Test func theHistoryFollowsTheLabelsFromTheStart() throws {
        let events = try events(
            (10, "+agent::start"), (20, "-agent::start"), (20, "+agent::working"), (30, "-agent::working"),
            (30, "+agent::question"))
        #expect(try history(events) == [step(.queued, 10), step(.running, 20), step(.needsInput, 30)])
        // In any order: the time and then the number of each event decide.
        #expect(try history(events.reversed()) == history(events))
    }

    @Test func thereIsNoHistoryWithoutAStart() throws {
        #expect(try history([]) == [])
        #expect(try history(events((10, "+agent::working"), (20, "-agent::start"))) == [])
    }

    @Test func labelsFromBeforeTheStartCountAndGiveNoStep() throws {
        let events = try events((5, "+agent::done"), (7, "+bug"), (10, "+agent::start"))
        // The new one of the scope takes off the old one, without an event that says so.
        #expect(try history(events) == [step(.queued, 10)])
        let unscoped = try self.events((5, "+agent::working"), (10, "+go"), (10, "+agent::start"))
        #expect(try history(unscoped) == [step(.queued, 10)])
    }

    @Test func aScopeEndsAtTheLastColons() throws {
        let config = try decode(
            configJSON(["triggerLabel": "team::agent::start", "followLabel": "cloud-agent"]))
        let events = try events((10, "+team::agent::start"), (20, "+team::other"), (30, "+team::agent::stop"))
        // `team::other` is of the scope `team`: it takes off nothing of `team::agent`.
        #expect(config.history(of: events) == [step(.queued, 10), step(.unknown, 30)])
    }

    /// The bot takes off a label and puts the next one a moment later.
    @Test func whatSaysNothingForAMomentIsNoStep() throws {
        let events = try events(
            (10, "+agent::start"), (20, "-agent::start"), (21, "+agent::working"), (30, "-agent::working"),
            (31, "+agent::working"), (40, "-agent::working"), (41, "+agent::done"))
        #expect(try history(events) == [step(.queued, 10), step(.running, 21), step(.finished, 41)])
    }

    @Test func whatSaysNothingAtTheEndStaysWithItsFirstDate() throws {
        let events = try events(
            (10, "+agent::start"), (20, "+agent::working"), (30, "-agent::working"), (40, "+bug"))
        #expect(try history(events) == [step(.queued, 10), step(.running, 20), step(.unknown, 30)])
    }

    @Test func aSecondStartGoesOnTheSameHistory() throws {
        let events = try events(
            (10, "+agent::start"), (20, "+agent::question"), (30, "+agent::start"), (40, "+agent::working"))
        #expect(
            try history(events)
                == [step(.queued, 10), step(.needsInput, 20), step(.queued, 30), step(.running, 40)])
    }

    @Test func labelsThatContradictEachOtherAreUnknownUntilOneIsTakenOff() throws {
        // Without a scope, so that one label does not take off the other.
        let json = """
            {"host":"a.test","project":"a/b","triggerLabel":"go","botMarker":"bot",
             "statuses":{"working":"running","asking":"needsInput"}}
            """
        let config = try decode(Data(json.utf8))
        let both = try events((10, "+go"), (20, "+working"), (30, "+asking"))
        #expect(config.history(of: both) == [step(.queued, 10), step(.running, 20), step(.unknown, 30)])
        let one = try events((10, "+go"), (20, "+working"), (30, "+asking"), (40, "-working"))
        #expect(config.history(of: one) == [step(.queued, 10), step(.running, 20), step(.needsInput, 40)])
    }

    @Test func aDeletedLabelIsSkipped() throws {
        let events = try events((10, "+agent::start"), (20, nil), (30, "+agent::working"))
        #expect(try history(events) == [step(.queued, 10), step(.running, 30)])
    }
}
