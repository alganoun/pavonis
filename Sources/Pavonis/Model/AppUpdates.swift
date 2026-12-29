import Foundation
import Observation
import Sparkle

/// Finds and installs the next version of Pavonis, with Sparkle. The address of the updates and the key that signs them
/// are in the Info.plist of the app: see scripts/bundle.sh.
@MainActor
@Observable
final class AppUpdates: NSObject {
    /// The version that the check of the day found, until the user has answered.
    private(set) var found: String?
    private(set) var canCheck = false
    var checksEachDay: Bool { didSet { updater.automaticallyChecksForUpdates = checksEachDay } }

    @ObservationIgnored private let updater: SPUUpdater
    @ObservationIgnored private let quiet: QuietDriver
    @ObservationIgnored private var watch: NSKeyValueObservation?

    /// Nil when the app was built without an address for its updates.
    init?(of app: Bundle = .main) {
        guard app.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        quiet = QuietDriver()
        updater = SPUUpdater(
            hostBundle: app, applicationBundle: app,
            userDriver: SPUStandardUserDriver(hostBundle: app, delegate: quiet), delegate: nil)
        checksEachDay = updater.automaticallyChecksForUpdates
        super.init()
        quiet.found = { [weak self] in self?.found = $0 }
    }

    /// From here on, looks once a day.
    func start() {
        watch = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            MainActor.assumeIsolated { self?.canCheck = change.newValue ?? false }
        }
        do { try updater.start() } catch { NSLog("Updates cannot start: %@", error.localizedDescription) }
    }

    /// Opens the window of the update, or says that there is none.
    func check() { updater.checkForUpdates() }
}

/// Keeps the check of the day from opening a window. It would take the keys that the user types for an agent, and Return
/// would install the update.
@MainActor
private final class QuietDriver: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    var found: (String?) -> Void = { _ in }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate { found(update.displayVersionString) }
    }

    func standardUserDriverWillFinishUpdateSession() { found(nil) }
}
