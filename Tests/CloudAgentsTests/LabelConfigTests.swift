import CloudAgents
import Foundation
import Testing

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
        #expect(try LabelConfig.read(file).map(\.repository.project) == ["atelier/web", "atelier/api"])
    }

    @Test func namesTheWrongKeyOfTheSettingsFile() throws {
        let file = try file([configJSON(), configJSON(["botMarker": " "])])
        defer { try? FileManager.default.removeItem(at: file) }
        let error = try #require(throws: DecodingError.self) { try LabelConfig.read(file) }
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Not a corrupted value: \(error)")
            return
        }
        #expect(context.codingPath.map(\.intValue) == [1, nil])
        #expect(context.codingPath.last?.stringValue == "botMarker")
    }

    @Test func saysWhenThereIsNoSettingsFile() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        #expect(throws: CocoaError.self) { try LabelConfig.read(file) }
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
}
