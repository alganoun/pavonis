import Synchronization
import os

/// The two waits that the user feels, as signposts of the subsystem `dev.pavonis`: a session that opens, and a key that
/// comes back. Instruments shows them with its instrument os_signpost, and `scripts/latency.py` makes figures of them.
///
/// They are always there, as each one takes less than a microsecond.
enum Signposts {
    /// One wait at a time of each kind: the last one that the user started.
    private struct Wait {
        enum Step { case asked, arrived, taken }
        let name: StaticString
        var step = Step.asked
        /// How many frames end after the output was taken, up to the one that shows it.
        var frames: Int
        let interval: OSSignpostIntervalState
    }

    private struct Waits {
        var opening: Wait?
        var key: Wait?
    }

    private static let signposter = OSSignposter(subsystem: "dev.pavonis", category: "latency")
    private static let waits = Mutex(Waits())

    // MARK: What the user does, said by `PerformanceCheck`, which does it in their place

    static func clicked() { signposter.emitEvent("Click") }
    static func pressed() { signposter.emitEvent("Key") }

    // MARK: What the app does

    /// Ends at the second frame after the first output: the new terminal draws once while it is empty, just before.
    static func opens() {
        waits.withLock { waits in
            end(&waits.key)
            end(&waits.opening)
            waits.opening = begin("Switch", frames: 2)
        }
    }

    /// Ends at the first frame after the next output, which is the echo when the program says nothing else. About one
    /// time in five, that frame was started just before the echo came, and the next one shows it: `scripts/latency.py`
    /// finds the right one with the signposts of SwiftTerm.
    static func keySent() {
        waits.withLock { waits in
            end(&waits.key)
            waits.key = begin("Echo", frames: 1)
        }
    }

    /// From any thread, for each piece of output.
    static func bytesArrived() {
        waits.withLock { waits in
            if waits.opening?.step == .asked {
                waits.opening?.step = .arrived
                signposter.emitEvent("First bytes")
            }
            if waits.key?.step == .asked {
                waits.key?.step = .arrived
                signposter.emitEvent("Echo bytes")
            }
        }
    }

    /// Runs `work`, which gives output to the terminal.
    static func decoding(_ work: () -> Void) {
        let isAwaited = waits.withLock { $0.opening?.step == .arrived || $0.key?.step == .arrived }
        guard isAwaited else { return work() }
        signposter.withIntervalSignpost("Decoding", around: work)
        waits.withLock { waits in
            if waits.opening?.step == .arrived { waits.opening?.step = .taken }
            if waits.key?.step == .arrived { waits.key?.step = .taken }
        }
    }

    /// From a thread of Metal, when the graphics card has ended a frame. The display shows it at its next refresh.
    static func frameEnded() {
        signposter.emitEvent("Frame")
        waits.withLock { waits in
            countFrame(of: &waits.opening)
            countFrame(of: &waits.key)
        }
    }

    private static func countFrame(of wait: inout Wait?) {
        guard wait?.step == .taken else { return }
        wait?.frames -= 1
        if wait?.frames == 0 { end(&wait) }
    }

    private static func begin(_ name: StaticString, frames: Int) -> Wait {
        Wait(
            name: name, frames: frames,
            interval: signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    /// Also a wait that nothing ended, when the user went on without it.
    private static func end(_ wait: inout Wait?) {
        guard let ended = wait else { return }
        wait = nil
        signposter.endInterval(
            ended.name, ended.interval, "\(ended.step == .taken ? "shown" : "left", privacy: .public)")
    }
}
