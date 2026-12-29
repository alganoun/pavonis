import Foundation
import Testing

@testable import Pavonis

@MainActor
@Suite struct AppUpdatesTests {
    /// An app that is only an Info.plist, with settings of its own.
    private func withApp(_ info: [String: Any], _ body: (() throws -> Bundle) throws -> Void) throws {
        let identifier = "pavonis-test-\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appending(path: identifier)
        defer {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults.standard.removePersistentDomain(forName: identifier)
        }
        let info = info.merging(["CFBundleIdentifier": identifier, "CFBundleVersion": "1.0.0"]) { $1 }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        var copies = 0
        // `Bundle` gives the same object for the same path.
        try body {
            copies += 1
            let contents = folder.appending(path: "\(copies)/Pavonis.app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try data.write(to: contents.appending(path: "Info.plist"))
            return try #require(Bundle(url: contents.deletingLastPathComponent()))
        }
    }

    @Test func anAppWithoutAnAddressHasNoUpdates() throws {
        try withApp([:]) { app in
            let app = try app()
            #expect(AppUpdates(of: app) == nil)
        }
    }

    @Test func theCheckOfTheDayStaysOffOnceTurnedOff() throws {
        let info: [String: Any] = ["SUFeedURL": "https://updates.invalid/appcast.xml", "SUEnableAutomaticChecks": true]
        try withApp(info) { app in
            let updates = try #require(AppUpdates(of: try app()))
            #expect(updates.checksEachDay && updates.found == nil)
            updates.checksEachDay = false
            let next = try #require(AppUpdates(of: try app()))
            #expect(!next.checksEachDay)
        }
    }
}
