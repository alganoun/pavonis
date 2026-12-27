import Files
import Foundation
import Git

/// One row of the tree of the files. Paths are from the root of the tree, and "" is the root.
struct FileRow: Equatable, Identifiable, Sendable {
    let path: String
    let depth: Int
    let isFolder: Bool
    var isOpen = false
    /// What git says of it.
    var mark: FileStatuses.Status?
    /// Of a folder: git says something of a file that it holds.
    var holdsChanges = false
    var isIgnored = false

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
}

extension String {
    /// The folders that hold this path, from the root down, without the root.
    var folders: [String] {
        var found: [String] = []
        for index in indices where self[index] == "/" { found.append(String(self[..<index])) }
        return found
    }

    /// The folder that holds this path.
    var folder: String { lastIndex(of: "/").map { String(self[..<$0]) } ?? "" }

    /// The path of `name` in this folder.
    func child(_ name: String) -> String { isEmpty ? name : "\(self)/\(name)" }
}

enum FileTree {
    /// What is drawn: the root, and under each open folder what it holds. A deleted file stays in its folder, even when
    /// the folder is gone too.
    static func rows(listings: [String: [FolderEntry]], statuses: FileStatuses?, open: Set<String>) -> [FileRow] {
        let changes = statuses?.files ?? [:]
        let changed = Set(changes.keys.flatMap(\.folders))
        var deleted: [String: Set<FolderEntry.Name>] = [:]
        for (path, status) in changes where status == .deleted {
            var path = path
            var isFolder = false
            while !path.isEmpty {
                let name = FolderEntry.Name(text: (path as NSString).lastPathComponent, isFolder: isFolder)
                (path, isFolder) = (path.folder, true)
                deleted[path, default: []].insert(name)
            }
        }

        var rows: [FileRow] = []
        func add(_ folder: String, depth: Int, isIgnored: Bool) {
            var entries = listings[folder] ?? []
            if let gone = deleted[folder] {
                let there = Set(entries.map(\.name))
                for name in gone where !there.contains(name.text) {
                    let entry = FolderEntry(name: name.text, isFolder: name.isFolder)
                    entries.insert(entry, at: place(of: entry, in: entries))
                }
            }
            for entry in entries {
                let path = folder.child(entry.name)
                var row = FileRow(path: path, depth: depth, isFolder: entry.isFolder)
                row.mark = changes[path]
                row.isIgnored = isIgnored || statuses?.ignored.contains(path) == true
                row.isOpen = entry.isFolder && open.contains(path)
                row.holdsChanges = entry.isFolder && changed.contains(path)
                rows.append(row)
                if row.isOpen { add(path, depth: depth + 1, isIgnored: row.isIgnored) }
            }
        }
        add("", depth: 0, isIgnored: false)
        return rows
    }

    /// Where an entry goes among others that are in order: folders first, then as the Finder orders names.
    private static func place(of entry: FolderEntry, in entries: [FolderEntry]) -> Int {
        var (low, high) = (0, entries.count)
        while low < high {
            let middle = (low + high) / 2
            let other = entries[middle]
            let isBefore =
                other.isFolder == entry.isFolder
                ? other.name.localizedStandardCompare(entry.name) == .orderedAscending : other.isFolder
            if isBefore { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

extension FolderEntry {
    fileprivate struct Name: Hashable {
        let text: String
        let isFolder: Bool
    }
}

/// The files that a search looks in, put in order and folded once, so that each letter only compares bytes.
struct FileIndex: Sendable {
    private struct File: Sendable {
        let path: String
        let folded: [UInt8]
        /// Where its name starts in `folded`.
        let name: Int
    }

    private let files: [File]
    var count: Int { files.count }

    init(_ paths: [String]) {
        files = paths.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { path in
            let folded = Self.fold(path)
            return File(path: path, folded: folded, name: folded.lastIndex(of: UInt8(ascii: "/")).map { $0 + 1 } ?? 0)
        }
    }

    /// Those whose name holds the text, or whose path when the text has a `/`. Names that start with it come first,
    /// then by path. Case and accents do not count. Nothing for no text.
    func matches(_ text: String) -> [String] {
        let text = Self.fold(text)
        guard !text.isEmpty else { return [] }
        let inPath = text.contains(UInt8(ascii: "/"))
        var first: [String] = []
        var others: [String] = []
        for file in files {
            if file.folded[file.name...].starts(with: text) {
                first.append(file.path)
            } else if Self.holds(file.folded, from: inPath ? 0 : file.name, text) {
                others.append(file.path)
            }
        }
        return first + others
    }

    private static func holds(_ bytes: [UInt8], from start: Int, _ text: [UInt8]) -> Bool {
        bytes.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return false }
            return memmem(base + start, bytes.count - start, text, text.count) != nil
        }
    }

    /// Composed, so that the same letter always has the same bytes.
    private static func fold(_ text: String) -> [UInt8] {
        Array(
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .precomposedStringWithCanonicalMapping.utf8)
    }
}

/// What a batch of changes on the disk makes read again.
struct FileChanges: Equatable, Sendable {
    /// Open folders to list again.
    var folders: Set<String> = []
    /// The file on screen.
    var file = false
    /// What git says.
    var git = false

    var isEmpty: Bool { folders.isEmpty && !file && !git }

    init(folders: Set<String> = [], file: Bool = false, git: Bool = false) {
        (self.folders, self.file, self.git) = (folders, file, git)
    }

    /// `paths` are real paths, as macOS reports them. `open` are the folders whose content is drawn, with the root.
    /// An agent that builds changes many files: what nobody can see is dropped.
    init(
        _ paths: [String], root: String, gitDirectory: String?, statuses: FileStatuses?, open: Set<String>,
        file shown: String?
    ) {
        // "/" already ends with one.
        let inside = root == "/" ? root : root + "/"
        for path in paths {
            if let gitDirectory, path == gitDirectory || path.hasPrefix(gitDirectory + "/") {
                // Itself when macOS lost count.
                if path == gitDirectory
                    || ["index", "HEAD", "logs/HEAD"].contains(path.dropFirst(gitDirectory.count + 1))
                {
                    git = true
                }
            } else if path == root || root.hasPrefix(path + "/") {
                folders.formUnion(open)
                file = shown != nil
                git = gitDirectory != nil
            } else if path.hasPrefix(inside) {
                add(String(path.dropFirst(inside.count)), gitDirectory != nil, statuses, open, shown)
            }
        }
    }

    private mutating func add(
        _ path: String, _ isInGit: Bool, _ statuses: FileStatuses?, _ open: Set<String>, _ shown: String?
    ) {
        // The git of a repository inside.
        guard !path.split(separator: "/").contains(".git") else { return }
        let parent = path.folder
        if isInGit {
            if statuses?.isIgnored(path) == true {
                guard open.contains(parent) || path == shown else { return }
            } else {
                git = true
            }
        }
        if open.contains(parent) { folders.insert(parent) }
        // A folder that is renamed or removed says nothing of what it holds.
        folders.formUnion(open.filter { $0 == path || $0.hasPrefix(path + "/") })
        if let shown, shown == path || shown.hasPrefix(path + "/") { file = true }
    }

    mutating func formUnion(_ other: FileChanges) {
        folders.formUnion(other.folders)
        file = file || other.file
        git = git || other.git
    }
}
