import Foundation

/// One thing that a folder holds.
public struct FolderEntry: Equatable, Sendable {
    public let name: String
    /// Also for a link to a folder.
    public let isFolder: Bool

    public init(name: String, isFolder: Bool) { (self.name, self.isFolder) = (name, isFolder) }

    /// Folders first, then files, each in the order of the Finder. Nil when the folder cannot be read. `.git` and
    /// `.DS_Store` are left out; other hidden files are shown.
    public static func all(in folder: String) -> [FolderEntry]? {
        read(folder)?.map { FolderEntry(name: $0.name, isFolder: $0.isFolder) }.sorted { one, other in
            guard one.isFolder == other.isFolder else { return one.isFolder }
            return one.name.localizedStandardCompare(other.name) == .orderedAscending
        }
    }

    /// The files under a folder that git does not list, breadth first, as paths from it. Stops at `limit`, and when the
    /// task is cancelled. Links to folders and hidden folders are not entered.
    public static func walk(_ folder: String, limit: Int) -> (files: [String], isWhole: Bool) {
        walk(folder, limit: limit, home: NSHomeDirectory())
    }

    static func walk(_ folder: String, limit: Int, home: String) -> (files: [String], isWhole: Bool) {
        // macOS asks the user before a program opens these.
        let asked = Set(
            ["Library", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"]
                .map { "\(FolderEvents.realPath(home))/\($0)" })
        let real = FolderEvents.realPath(folder)
        let top = real == "/" ? "" : real
        var files: [String] = []
        var folders = [""]
        var next = 0
        while next < folders.count {
            guard !Task.isCancelled else { return (files, false) }
            let inside = folders[next]
            next += 1
            for found in read("\(top)/\(inside)") ?? [] {
                let path = inside.isEmpty ? found.name : "\(inside)/\(found.name)"
                if !found.isFolder {
                    guard files.count < limit else { return (files, false) }
                    files.append(path)
                } else if !found.isLink, !found.name.hasPrefix("."), !asked.contains("\(top)/\(path)") {
                    folders.append(path)
                }
            }
        }
        return (files, true)
    }

    /// In the order of the disk. The type comes with the name, so that only a link costs a `stat`.
    private static func read(_ folder: String) -> [(name: String, isFolder: Bool, isLink: Bool)]? {
        guard let directory = opendir(folder) else { return nil }
        defer { closedir(directory) }
        var found: [(name: String, isFolder: Bool, isLink: Bool)] = []
        while let next = readdir(directory) {
            let length = Int(next.pointee.d_namlen)
            let name = withUnsafeBytes(of: &next.pointee.d_name) { String(decoding: $0.prefix(length), as: UTF8.self) }
            guard ![".", "..", ".git", ".DS_Store"].contains(name) else { continue }
            let type = Int32(next.pointee.d_type)
            var (isFolder, isLink) = (type == DT_DIR, type == DT_LNK)
            if type == DT_LNK || type == DT_UNKNOWN {
                let path = "\(folder)/\(name)"
                var info = stat()
                isFolder = stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
                if type == DT_UNKNOWN { isLink = lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK }
            }
            found.append((name, isFolder, isLink))
        }
        return found
    }
}
