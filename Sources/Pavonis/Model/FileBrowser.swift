import Files
import Foundation
import Git
import Observation

/// A search among the names of the files.
struct FileSearch: Equatable {
    var text = ""
    var results: [String] = []
    /// The result that Return takes.
    var pointed: String?
    /// The text that `results` answers. Nil while the files are not read.
    var answered: String?
    /// Only the first files were looked in.
    var isPartial = false
}

/// A key of the tree.
enum TreeKey { case up, down, left, right, enter, pageUp, pageDown, home, end, escape }

/// What the files page shows for one session, and what the user had open there. It reads and watches only while
/// `follow` runs.
@MainActor
@Observable
final class FileBrowser {
    enum RootProblem { case gone, refused, empty }

    /// The top of the tree, as a real path. Nil until it is found.
    private(set) var root: String?
    private(set) var rows: [FileRow] = []
    private(set) var rootProblem: RootProblem?
    /// The chosen row of the tree.
    private(set) var selection: String?
    private(set) var content = FileContent.none
    private(set) var search: FileSearch?
    /// What git says, by path.
    private(set) var marks: [String: FileStatuses.Status] = [:]
    /// Counts the times the chosen row must come into sight.
    private(set) var reveals = 0
    /// Counts the times the tree takes the keys, and the search field.
    private(set) var treeFocus = 0
    private(set) var searchFocus = 0

    /// The first row in sight, and where the text was.
    @ObservationIgnored var treeTop: String?
    @ObservationIgnored var textPlace: TextPlace?

    @ObservationIgnored private var listings: [String: [FolderEntry]] = [:]
    @ObservationIgnored private var statuses: FileStatuses?
    @ObservationIgnored private var gitDirectory: String?
    @ObservationIgnored private var open: Set<String> = []
    /// Once the user has opened or closed a folder, none opens by itself.
    @ObservationIgnored private var hasToggled = false
    @ObservationIgnored private var hasAnswered = false
    /// The file to show, which can be ahead of `content`.
    @ObservationIgnored private var chosen: String?
    @ObservationIgnored private var reads = 0
    @ObservationIgnored private var filters = 0
    @ObservationIgnored private var index: FileIndex?
    /// To show once `follow` has found this root.
    @ObservationIgnored private var wanted: (path: String, root: String)?

    /// What waits to be read, and what wakes the two readers. Git has its own: the disk never waits for it.
    @ObservationIgnored private var changes = FileChanges()
    @ObservationIgnored private var wantsNames = false
    @ObservationIgnored private var disk: AsyncStream<Void>.Continuation?
    @ObservationIgnored private var slow: AsyncStream<Void>.Continuation?

    /// The folders whose content is drawn.
    private var drawn: Set<String> { Set(rows.filter(\.isOpen).map(\.path) + [""]) }

    /// Reads what is on screen, then what changes, until cancelled.
    func follow(folder: String, environment: @escaping @Sendable () async -> [String: String]) async {
        let place = await FileDisk.place(of: folder)
        guard !Task.isCancelled else { return }
        if place.root != root { reset(to: place.root) }
        if let wanted, wanted.root == place.root { reveal(wanted.path) }
        wanted = nil
        gitDirectory = place.gitDirectory
        // What git said before no longer holds.
        if gitDirectory == nil, statuses != nil { (statuses, marks) = (nil, [:]) }
        let root = place.root
        var watched = [root]
        if let gitDirectory, !gitDirectory.hasPrefix(root + "/") { watched.append(gitDirectory) }
        // Before the first read, so that nothing is lost in between.
        let events = FolderEvents.changes(under: watched)

        let (diskWake, disk) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let (slowWake, slow) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        (self.disk, self.slow) = (disk, slow)
        changes = FileChanges(folders: drawn, file: chosen != nil, git: gitDirectory != nil)
        wantsNames = search != nil
        disk.yield()
        slow.yield()

        async let reading: Void = readDisk(diskWake)
        async let asking: Void = askGit(slowWake, environment)
        for await paths in events {
            let new = FileChanges(
                paths, root: root, gitDirectory: gitDirectory, statuses: statuses, open: drawn, file: chosen)
            guard !new.isEmpty else { continue }
            changes.formUnion(new)
            // A search lists the files anew when one came or went.
            if search != nil { wantsNames = true }
            if !new.folders.isEmpty || new.file { disk.yield() }
            if new.git || wantsNames { slow.yield() }
        }
        disk.finish()
        slow.finish()
        _ = await (reading, asking)
    }

    private func reset(to root: String) {
        self.root = root
        (rows, listings, open, statuses, marks) = ([], [:], [], nil, [:])
        (selection, chosen, content, search, index) = (nil, nil, .none, nil, nil)
        (rootProblem, treeTop, textPlace) = (nil, nil, nil)
        (hasToggled, hasAnswered) = (false, false)
        reads += 1
        filters += 1
    }

    private func readDisk(_ wake: AsyncStream<Void>) async {
        for await _ in wake {
            // A reader that is cancelled must not take what waits for the next one.
            guard !Task.isCancelled else { return }
            let (folders, file) = (changes.folders, changes.file)
            (changes.folders, changes.file) = ([], false)
            if !folders.isEmpty { await list(folders) }
            if file, !Task.isCancelled { await read() }
        }
    }

    private func askGit(_ wake: AsyncStream<Void>, _ environment: @escaping @Sendable () async -> [String: String])
        async
    {
        for await _ in wake {
            if wantsNames, !Task.isCancelled {
                wantsNames = false
                await readNames(environment)
            }
            if changes.git, !Task.isCancelled {
                changes.git = false
                await readStatuses(environment)
            }
        }
    }

    private func list(_ folders: Set<String>) async {
        guard let root else { return }
        let found = await FileDisk.list(folders, in: root)
        guard root == self.root, !Task.isCancelled else { return }
        for folder in folders { listings[folder] = found.listings[folder] }
        guard folders.contains("") else { return rebuild() }
        let isRead = found.listings[""] != nil
        // Before the rows: a root that is gone has none, not even the deleted files that git still lists.
        let isGone = !isRead && !found.hasRoot
        if isGone != (rootProblem == .gone) { rootProblem = isGone ? .gone : nil }
        rebuild()
        // After them: an empty folder is one without rows.
        let problem: RootProblem? = isGone ? .gone : !isRead ? .refused : rows.isEmpty ? .empty : nil
        if rootProblem != problem { rootProblem = problem }
    }

    private func readStatuses(_ environment: @Sendable () async -> [String: String]) async {
        guard let root else { return }
        var found: FileStatuses?
        do {
            found = try await FileStatuses.read(in: root, environment: await environment())
        } catch {
            // What git said before stays: the next change asks again.
            return
        }
        guard root == self.root, !Task.isCancelled else { return }
        // Git can put the top elsewhere, and its paths would then be others.
        if found?.top != root { found = nil }
        guard found != statuses else { return }
        statuses = found
        let new = found?.files ?? [:]
        if new != marks { marks = new }
        var opened: Set<String> = []
        if found != nil, !hasAnswered {
            hasAnswered = true
            if !hasToggled, new.count <= 50 {
                opened = Set(new.keys.flatMap(\.folders)).subtracting(open)
                open.formUnion(opened)
            }
        }
        rebuild()
        if rootProblem == .empty, !rows.isEmpty { rootProblem = nil }
        if !opened.isEmpty { await list(opened) }
    }

    private func rebuild() {
        let new = rootProblem == .gone ? [] : FileTree.rows(listings: listings, statuses: statuses, open: open)
        if new != rows { rows = new }
    }

    // MARK: The tree

    /// Selects a row. A file is shown.
    func select(_ path: String) {
        selection = path
        if rows.first(where: { $0.path == path })?.isFolder == false { show(path) }
    }

    /// A click on a row, which also opens or closes a folder.
    func click(_ row: FileRow) {
        treeFocus += 1
        select(row.path)
        if row.isFolder { toggle(row.path) }
    }

    func toggle(_ folder: String) {
        hasToggled = true
        if open.remove(folder) != nil {
            if selection?.hasPrefix(folder + "/") == true { selection = folder }
            rebuild()
        } else {
            open.insert(folder)
            rebuild()
            // With the folders that were left open in it.
            let shown = drawn.filter { $0 == folder || $0.hasPrefix(folder + "/") }
            Task { await list(shown) }
        }
    }

    /// `page` is how many rows are in sight. Esc is not one of the tree's.
    func press(_ key: TreeKey, page: Int) {
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex { $0.path == selection }
        let row = index.map { rows[$0] }
        func go(_ to: Int) { select(rows[min(max(to, 0), rows.count - 1)].path) }
        switch key {
        case .up: go(index.map { $0 - 1 } ?? 0)
        case .down: go(index.map { $0 + 1 } ?? 0)
        case .pageUp: go((index ?? 0) - max(page - 1, 1))
        case .pageDown: go((index ?? 0) + max(page - 1, 1))
        case .home: go(0)
        case .end: go(rows.count - 1)
        case .right:
            guard let index, let row, row.isFolder else { return }
            if !row.isOpen {
                toggle(row.path)
            } else if rows.indices.contains(index + 1), rows[index + 1].depth > row.depth {
                go(index + 1)
            }
        case .left:
            guard let row else { return }
            if row.isOpen {
                toggle(row.path)
            } else if row.depth > 0 {
                select(row.path.folder)
            }
        case .enter:
            if let row, row.isFolder { toggle(row.path) }
        case .escape: break
        }
    }

    // MARK: The file

    /// The one before stays on screen until this one is read.
    private func show(_ path: String) {
        chosen = path
        if content == .none { content = .reading(path) }
        Task { await read() }
    }

    private func read() async {
        guard let root, let chosen else { return }
        reads += 1
        let number = reads
        let new = await FileDisk.read(chosen, in: root, shown: content.document)
        // A slow read never replaces a later choice.
        guard number == reads, chosen == self.chosen else { return }
        if new != content { content = new }
    }

    /// The full path of a row.
    func fullPath(_ path: String) -> String { (root ?? "").child(path) }

    // MARK: The search

    func openSearch() {
        searchFocus += 1
        guard search == nil else { return }
        search = FileSearch()
        wantsNames = true
        slow?.yield()
    }

    func closeSearch() {
        (search, index) = (nil, nil)
        filters += 1
    }

    private func readNames(_ environment: @Sendable () async -> [String: String]) async {
        guard let root, search != nil else { return }
        let isInGit = gitDirectory != nil
        let found = await FileDisk.names(in: root, environment: isInGit ? await environment() : nil)
        guard root == self.root, search != nil, !Task.isCancelled else { return }
        index = found.index
        if search?.isPartial != !found.isWhole { search?.isPartial = !found.isWhole }
        await filter()
    }

    func type(_ text: String) {
        guard search?.text != text else { return }
        search?.text = text
        search?.pointed = nil
        Task { await filter() }
    }

    private func filter() async {
        guard let index, let text = search?.text else { return }
        filters += 1
        let number = filters
        let results = await FileDisk.matches(text, in: index)
        // A later text wins.
        guard number == filters, var new = search else { return }
        (new.results, new.answered) = (results, text)
        if new.pointed.map(results.contains) != true { new.pointed = results.first }
        if new != search { search = new }
    }

    /// ↑ ↓ in the results, which shows the file.
    func movePointed(_ step: Int) {
        guard let results = search?.results, !results.isEmpty else { return }
        let index = search?.pointed.flatMap(results.firstIndex) ?? -step
        point(results[min(max(index + step, 0), results.count - 1)])
    }

    func point(_ path: String) {
        search?.pointed = path
        selection = path
        show(path)
    }

    /// Return: the search closes on its file, chosen in the tree, with its folders open.
    func takeResult() {
        guard let search else { return }
        // Return can come before the answer to the last letter.
        let results = search.answered == search.text ? search.results : index?.matches(search.text) ?? []
        guard let path = search.pointed.flatMap({ results.contains($0) ? $0 : nil }) ?? results.first else { return }
        closeSearch()
        reveal(path)
    }

    /// Shows a file that was found from elsewhere, by its path from `root`, also before the page is on screen.
    func open(_ path: String, in root: String) {
        closeSearch()
        if root == self.root { reveal(path) } else { wanted = (path, root) }
    }

    private func reveal(_ path: String) {
        hasToggled = true
        // Not where the tree was, if it comes on screen only after this.
        treeTop = path
        let folders = path.folders
        open.formUnion(folders)
        selection = path
        show(path)
        rebuild()
        Task {
            await list(Set(folders + [""]))
            reveals += 1
        }
    }
}

/// What the browser and the search read, away from the main thread.
enum FileDisk {
    @concurrent static func place(of folder: String) async -> (root: String, gitDirectory: String?) {
        let folder = FolderEvents.realPath(folder)
        // A folder that is gone is not one of the repository around it.
        guard FileManager.default.fileExists(atPath: folder), let found = GitBranch.worktree(holding: folder) else {
            return (folder, nil)
        }
        return (FolderEvents.realPath(found.top), FolderEvents.realPath(found.gitDirectory))
    }

    /// A folder that cannot be read has no listing.
    @concurrent static func list(_ folders: Set<String>, in root: String) async -> (
        listings: [String: [FolderEntry]], hasRoot: Bool
    ) {
        var listings: [String: [FolderEntry]] = [:]
        for folder in folders {
            listings[folder] = FolderEntry.all(in: folder.isEmpty ? root : root.child(folder))
        }
        return (listings, FileManager.default.fileExists(atPath: root))
    }

    /// `shown` comes back as it is when its file did not change, so that it is not colored again.
    @concurrent static func read(_ path: String, in root: String, shown: TextDocument?) async -> FileContent {
        do throws(FileProblem) {
            let file = try TextFile.read(root.child(path))
            if let shown, shown.path == path, shown.file == file { return .text(shown) }
            return .text(TextDocument(path: path, file: file))
        } catch {
            return .problem(path, error)
        }
    }

    /// The files that a search looks in. Git lists them in a repository, which `environment` says it is.
    @concurrent static func names(in root: String, environment: [String: String]?) async -> (
        index: FileIndex, isWhole: Bool
    ) {
        if let environment, let files = try? await FileStatuses.list(in: root, environment: environment) {
            return (FileIndex(files), true)
        }
        let (files, isWhole) = FolderEntry.walk(root, limit: 20_000)
        return (FileIndex(files), isWhole)
    }

    @concurrent static func matches(_ text: String, in index: FileIndex) async -> [String] { index.matches(text) }
}
