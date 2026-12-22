import CoreServices
import Foundation

/// What changes on the disk, as macOS tells it.
public enum FolderEvents {
    /// The paths that change under some folders, until the stream is dropped. The folders must be real paths, as
    /// `realPath` gives them. When macOS lost count, or a folder itself came or went, the folders are reported.
    public static func changes(under folders: [String]) -> AsyncStream<[String]> {
        // Unbounded: no path may be lost by a reader that is late.
        AsyncStream { continuation in
            let watcher = Watcher(folders) { continuation.yield($0) }
            continuation.onTermination = { _ in watcher.stop() }
            if !watcher.start() { continuation.finish() }
        }
    }

    /// Without any link, as FSEvents and git give paths. Foundation takes `/private` away. As given for what is not
    /// there.
    public static func realPath(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }
}

/// One FSEvents stream. After `start`, everything happens on `queue`.
private final class Watcher: @unchecked Sendable {
    private let folders: [String]
    private let report: @Sendable ([String]) -> Void
    private let queue = DispatchQueue(label: "pavonis.files.events", qos: .utility)
    private var stream: FSEventStreamRef?

    init(_ folders: [String], report: @escaping @Sendable ([String]) -> Void) {
        (self.folders, self.report) = (folders, report)
    }

    /// Watching from the return on. False when macOS will not.
    func start() -> Bool {
        // The stream holds no reference: `stop` keeps the watcher until no more events can come.
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil,
            copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            let flags = Array(UnsafeBufferPointer(start: flags, count: count))
            Unmanaged<Watcher>.fromOpaque(info).takeUnretainedValue().receive(paths, flags)
        }
        let options =
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
            | kFSEventStreamCreateFlagUseCFTypes
        guard
            let stream = FSEventStreamCreate(
                nil, callback, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
                FSEventStreamCreateFlags(options))
        else { return false }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        return FSEventStreamStart(stream)
    }

    func stop() {
        queue.async { [self] in
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private func receive(_ paths: [String], _ flags: [FSEventStreamEventFlags]) {
        let lost = FSEventStreamEventFlags(
            kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged)
        report(flags.contains { $0 & lost != 0 } ? folders + paths : paths)
    }
}
