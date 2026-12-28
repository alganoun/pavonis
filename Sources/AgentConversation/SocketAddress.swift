import Foundation

/// The path of a socket, as the system wants it.
struct SocketAddress {
    private var address = sockaddr_un()

    /// Nil when the path is too long.
    init?(_ path: String) {
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    }

    func connect(_ fd: Int32) -> Bool { with { Darwin.connect(fd, $0, $1) } == 0 }

    func bind(_ fd: Int32) -> Bool { with { Darwin.bind(fd, $0, $1) } == 0 }

    /// Writes all of it. False when nobody reads there any more.
    static func write(_ data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return true }
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.write(fd, start + sent, bytes.count - sent)
                if count > 0 { sent += count } else if errno != EINTR { return false }
            }
            return true
        }
    }

    private func with(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        withUnsafePointer(to: address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}
