import Foundation
import Testing

@testable import Files

@Suite struct TextFileTests {
    private func withFile(_ bytes: [UInt8], _ body: (String) throws -> Void) throws {
        let path = NSTemporaryDirectory() + "pavonis-text-\(UUID().uuidString)"
        try Data(bytes).write(to: URL(filePath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        try body(path)
    }

    private func read(_ bytes: [UInt8], limit: Int = 2_000_000) throws -> TextFile {
        let path = NSTemporaryDirectory() + "pavonis-text-\(UUID().uuidString)"
        try Data(bytes).write(to: URL(filePath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        return try TextFile.read(path, limit: limit)
    }

    private func read(_ text: String, limit: Int = 2_000_000) throws -> TextFile {
        try read(Array(text.utf8), limit: limit)
    }

    @Test func aFileHasItsTextItsSizeAndItsDate() throws {
        try withFile(Array("été\n".utf8)) { path in
            let date = Date(timeIntervalSince1970: 1_700_000_000.5)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
            let file = try TextFile.read(path)
            #expect(file.text == "été\n")
            #expect(file.encoding == .utf8)
            #expect(file.size == 6)
            #expect(file.isWhole)
            #expect(abs(file.modifiedAt.timeIntervalSince(date)) < 0.001)
        }
    }

    @Test(arguments: [
        ("", "", nil),
        ("one", "one", nil),
        ("a\nb\n", "a\nb\n", TextFile.LineEnding.lf),
        ("a\r\nb\r\n", "a\nb\n", .crlf),
        ("a\rb\r", "a\nb\n", .cr),
        ("a\r\n\r\nb", "a\n\nb", .crlf),
        ("a\r\nb\n", "a\nb\n", .mixed),
        ("a\r\rb\n", "a\n\nb\n", .mixed),
        ("a\n\r", "a\n\n", .mixed),
    ])
    func allLineEndsAreOneOnTheScreen(written: String, shown: String, ending: TextFile.LineEnding?) throws {
        let file = try read(written)
        #expect(file.text == shown)
        #expect(file.lineEnding == ending)
    }

    @Test func theMarkOfUTF8IsNotInTheText() throws {
        let file = try read([0xEF, 0xBB, 0xBF] + Array("a".utf8))
        #expect(file.text == "a")
        #expect(file.encoding == .utf8)
        #expect(file.size == 4)
    }

    @Test(
        arguments: [
            [0xFF, 0xFE, 0x61, 0x00, 0x0D, 0x00, 0x0A, 0x00, 0x3D, 0xD8, 0x00, 0xDE],
            [0xFE, 0xFF, 0x00, 0x61, 0x00, 0x0D, 0x00, 0x0A, 0xD8, 0x3D, 0xDE, 0x00],
        ] as [[UInt8]])
    func readsUTF16InBothOrders(bytes: [UInt8]) throws {
        let file = try read(bytes)
        #expect(file.text == "a\n😀")
        #expect(file.encoding == .utf16)
        #expect(file.lineEnding == .crlf)
    }

    @Test func whatIsNotUTF8IsLatin1() throws {
        // "é€" as Windows-1252 writes it, and a byte that it gives no meaning.
        #expect(try read([0xE9, 0x80]).text == "é€")
        #expect(try read([0xE9, 0x80]).encoding == .latin1)
        #expect(try read([0xE9, 0x81]).text == "é\u{81}")
    }

    @Test func aNulByteMakesItNoText() {
        #expect(throws: FileProblem.notText(size: 3)) { try read([0x61, 0x00, 0x62]) }
    }

    @Test func aLongFileIsCutAfterItsLastWholeLine() throws {
        let file = try read("one\ntwo\nthree\n", limit: 10)
        #expect(file.text == "one\ntwo\n")
        #expect(!file.isWhole)
        #expect(file.size == 14)
        #expect(try read("one\ntwo\n", limit: 8).isWhole)
        // The cut falls between the two units of a line end.
        let windows = try read("one\r\ntwo\r\n", limit: 9)
        #expect(windows.text == "one\n")
        #expect(windows.lineEnding == .crlf)
        #expect(try read("one\rtwo\rthree", limit: 9).text == "one\ntwo\n")
    }

    @Test(arguments: [1, 2, 3, 4])
    func aLongLineIsCutAtAWholeCharacter(limit: Int) throws {
        // Bytes: a, é on two, € on three.
        let file = try read("aé€", limit: limit)
        #expect(file.text == (limit < 3 ? "a" : "aé"))
        #expect(file.encoding == .utf8)
        #expect(!file.isWhole)
    }

    @Test func aCutLeavesNoHalfOfAPairInUTF16() throws {
        // a, then an emoji of two units.
        let file = try read([0xFF, 0xFE, 0x61, 0x00, 0x3D, 0xD8, 0x00, 0xDE], limit: 6)
        #expect(file.text == "a")
        #expect(file.encoding == .utf16)
        #expect(!file.isWhole)
    }

    @Test func aFileLongerThanWhatIsReadAtOnceIsReadWhole() throws {
        let text = String(repeating: "0123456789\n", count: 20_000)
        #expect(try read(text).text == text)
    }

    @Test func whatIsNotThereOrNotAFileSaysSo() throws {
        let folder = NSTemporaryDirectory()
        #expect(throws: FileProblem.gone) { try TextFile.read(folder + "pavonis-nothing-\(UUID().uuidString)") }
        #expect(throws: FileProblem.isFolder) { try TextFile.read(folder) }
        try withFile([]) { path in
            #expect(throws: FileProblem.gone) { try TextFile.read(path + "/below") }
        }
    }

    @Test func aFileThatMayNotBeReadGivesTheWordsOfTheSystem() throws {
        try withFile([0x61]) { path in
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
            #expect(throws: FileProblem.refused("Permission denied")) { try TextFile.read(path) }
        }
    }

    /// Nobody writes in the pipe: opening it in the usual way would wait for ever.
    @Test(.timeLimit(.minutes(1))) func aPipeASocketAndADeviceAreNeverWaitedFor() throws {
        let pipe = NSTemporaryDirectory() + "pavonis-pipe-\(UUID().uuidString)"
        try #require(mkfifo(pipe, 0o600) == 0)
        defer { unlink(pipe) }
        #expect(throws: FileProblem.notText(size: 0)) { try TextFile.read(pipe) }
        #expect(throws: FileProblem.notText(size: 0)) { try TextFile.read("/dev/null") }

        // A short path: that of a socket has little room.
        let socketPath = "/tmp/pavonis-\(UUID().uuidString.prefix(8))"
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        defer {
            close(socket)
            unlink(socketPath)
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: socketPath.utf8) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        try #require(bound == 0)
        #expect(throws: FileProblem.notText(size: 0)) { try TextFile.read(socketPath) }
    }
}
