import AppKit
import Git
import SwiftUI

/// On the right of the files page: the tree of the folder, or what a search finds.
struct FileExplorer: View {
    let model: AppModel
    let browser: FileBrowser
    let selector: SpaceSelector
    let copy: (String) -> Void
    /// How many rows are in sight, for Page Up and Page Down.
    @State private var page = 1
    /// A new tree is at its top before it is put back where it was, which must not be kept as its place.
    @State private var isPlaced = false

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: Theme.Files.headerContent)
                .frame(height: Theme.Files.header, alignment: .top)
            if let search = browser.search, !search.text.isEmpty { results(search) } else { tree }
        }
        .frame(width: Theme.Files.explorer)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.leading, Theme.Bar.line)
        .background(Theme.rail)
        .overlay(alignment: .leading) { Theme.border.frame(width: Theme.Bar.line) }
        .background {
            // Not while something else has the keys. Coming back, it takes them again.
            if !selector.isOpen, browser.search == nil {
                FileKeys(focus: browser.treeFocus) { key in
                    if key == .escape { _ = model.toggleFiles() } else { browser.press(key, page: page) }
                }
            }
        }
    }

    private var header: some View {
        let button = Theme.Space.x6
        return HStack(spacing: Theme.Space.x2) {
            if browser.search != nil {
                SearchField(
                    name: "Rechercher un fichier", text: browser.search?.text ?? "",
                    onChange: browser.type, onMove: browser.movePointed, onChoose: browser.takeResult,
                    onCancel: browser.closeSearch, holdsKeyboard: false
                )
                .frame(maxWidth: .infinity)
                // A new field takes the keys.
                .id(browser.searchFocus)
            } else {
                Text("Explorateur")
                    .font(Typeface.text(Theme.Files.titleSize, .medium))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            Button {
                browser.openSearch()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: Theme.iconSize, weight: .medium))
                    .frame(width: button, height: button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f")
            .help("Rechercher un fichier (⌘F)")
            .accessibilityLabel("Rechercher un fichier")
        }
        .foregroundStyle(Theme.text)
        .padding(.leading, Theme.Files.titleX)
        .padding(.trailing, Theme.Files.magnifierCentre - button / 2)
    }

    private var tree: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: Theme.Files.rowGap) {
                    ForEach(browser.rows) { row in
                        FileRowView(row: row, isSelected: browser.selection == row.path, browser: browser, copy: copy)
                    }
                }
                .padding(.horizontal, Theme.Files.rowMargin)
                .padding(.bottom, Theme.Files.rowMargin)
                if browser.rootProblem == .empty {
                    Text("Ce dossier est vide.").foregroundStyle(Theme.muted)
                }
            }
            .accessibilityLabel("Fichiers")
            .onScrollGeometryChange(for: [Int].self) { geometry in
                let pitch = Theme.Files.row + Theme.Files.rowGap
                return [
                    Int((geometry.contentOffset.y + geometry.contentInsets.top) / pitch),
                    Int(geometry.containerSize.height / pitch),
                ]
            } action: { _, place in
                page = place[1]
                if isPlaced, browser.rows.indices.contains(place[0]) { browser.treeTop = browser.rows[place[0]].path }
            }
            .onAppear {
                isPlaced = false
                if let top = browser.treeTop { scroller.scrollTo(top, anchor: .top) }
                DispatchQueue.main.async { isPlaced = true }
            }
            .onChange(of: browser.selection) { _, path in
                if let path { scroller.scrollTo(path) }
            }
            .onChange(of: browser.reveals) {
                if let path = browser.selection { scroller.scrollTo(path, anchor: .center) }
            }
        }
    }

    @ViewBuilder private func results(_ search: FileSearch) -> some View {
        if search.isPartial {
            Text("Seuls les 20 000 premiers fichiers sont cherchés.")
                .font(Typeface.text(Theme.TextSize.secondary))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, Theme.Files.titleX)
                .padding(.bottom, Theme.Space.x2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if search.results.isEmpty, search.answered == search.text {
            Text("Aucun fichier trouvé").foregroundStyle(Theme.muted)
        }
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: Theme.Files.rowGap) {
                    ForEach(search.results, id: \.self) { path in
                        FileResultView(path: path, isPointed: search.pointed == path, browser: browser, copy: copy)
                    }
                }
                .padding(.horizontal, Theme.Files.rowMargin)
                .padding(.bottom, Theme.Files.rowMargin)
            }
            .accessibilityLabel("Fichiers trouvés")
            .onChange(of: search.pointed) { _, path in
                if let path { scroller.scrollTo(path) }
            }
        }
    }
}

/// A folder or a file of the tree.
private struct FileRowView: View {
    let row: FileRow
    let isSelected: Bool
    let browser: FileBrowser
    let copy: (String) -> Void

    var body: some View {
        let inset = CGFloat(row.depth) * Theme.Files.indent
        FileLine(isSelected: isSelected) {
            Image(systemName: row.isFolder ? "folder" : "doc")
                .font(.system(size: Theme.Files.icon))
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Files.icon)
                .padding(.leading, Theme.Files.iconX + inset)
            Text(verbatim: row.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, Theme.Files.nameX - Theme.Files.iconX - Theme.Files.icon)
            Spacer(minLength: Theme.Space.x2)
            if let mark = row.mark {
                FileMark(status: mark)
            } else if row.holdsChanges, !row.isOpen {
                Circle().fill(Theme.working).frame(width: Theme.Files.dot, height: Theme.Files.dot)
                    .help("Contient des changements")
            }
        }
        .opacity(row.isIgnored ? Theme.Files.ignoredOpacity : 1)
        .help(browser.fullPath(row.path))
        .onTapGesture { browser.click(row) }
        .contextMenu { PathActions(path: row.path, browser: browser, copy: copy) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(row.isFolder ? (row.isOpen ? "ouvert" : "fermé") : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.click(row) }
    }

    private var spoken: String {
        let changes = row.holdsChanges && !row.isOpen ? "Contient des changements" : nil
        return [row.name, row.mark?.words ?? changes].compactMap(\.self).joined(separator: ", ")
    }
}

/// A file that a search found: its name, then its folder.
private struct FileResultView: View {
    let path: String
    let isPointed: Bool
    let browser: FileBrowser
    let copy: (String) -> Void

    var body: some View {
        let name = (path as NSString).lastPathComponent
        let mark = browser.marks[path]
        FileLine(isSelected: isPointed) {
            Text(verbatim: name)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
                .padding(.leading, Theme.Files.iconX)
            Text(verbatim: path.folder)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.head)
                .padding(.leading, Theme.Space.x2)
            Spacer(minLength: Theme.Space.x2)
            if let mark { FileMark(status: mark) }
        }
        .help(browser.fullPath(path))
        .onTapGesture { browser.point(path) }
        .contextMenu { PathActions(path: path, browser: browser, copy: copy) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([name, path.folder, mark?.words ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isPointed ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.point(path) }
    }
}

/// What a row of the tree, a result and a row of the changes share.
struct FileLine<Content: View>: View {
    let isSelected: Bool
    var height = Theme.Files.row
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 0) { content }
            .font(Typeface.text(Theme.TextSize.body))
            .foregroundStyle(Theme.text)
            .padding(.trailing, Theme.Files.markTrailing)
            .frame(height: height)
            .background(
                isSelected ? Theme.Files.selected : isHovered ? Theme.hover : .clear,
                in: .rect(cornerRadius: Theme.Radius.button)
            )
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

private struct PathActions: View {
    let path: String
    let browser: FileBrowser
    let copy: (String) -> Void

    var body: some View {
        Button("Copier le chemin") { copy(browser.fullPath(path)) }
        Button("Copier le chemin relatif") { copy(path) }
    }
}

struct FileMark: View {
    let status: FileStatuses.Status

    var body: some View {
        Text(verbatim: status.letter)
            .font(Typeface.code(Theme.TextSize.label))
            .foregroundStyle(status.color)
            .fixedSize()
            .help(status.words)
    }
}

extension FileStatuses.Status {
    var letter: String {
        switch self {
        case .modified: "M"
        case .added: "A"
        case .untracked: "?"
        case .deleted: "D"
        case .renamed: "R"
        case .conflicted: "!"
        }
    }

    var words: String {
        switch self {
        case .modified: "Modifié"
        case .added: "Ajouté"
        case .untracked: "Nouveau, pas encore suivi par git"
        case .deleted: "Supprimé"
        case .renamed: "Renommé"
        case .conflicted: "En conflit"
        }
    }

    var color: Color {
        switch self {
        case .modified, .renamed: Theme.working
        case .added, .untracked: Theme.done
        case .deleted: Theme.error
        case .conflicted: Theme.waiting
        }
    }
}

/// Gives the keys of the window to the tree, as `BoardKeys` does for the board.
struct FileKeys: NSViewRepresentable {
    /// A new number takes the keys back.
    let focus: Int
    let press: (TreeKey) -> Void
    /// The keys of a review, for the changes.
    var review: ((ReviewKey) -> Void)?

    final class Catcher: NSView {
        var press: (TreeKey) -> Void = { _ in }
        var review: ((ReviewKey) -> Void)?
        var focus = 0

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI is still putting the window together.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window else { return }
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else {
                return super.keyDown(with: event)
            }
            if ReviewKey.take(event, for: review) { return }
            let key: TreeKey? =
                switch event.specialKey {
                case .upArrow: .up
                case .downArrow: .down
                case .leftArrow: .left
                case .rightArrow: .right
                case .carriageReturn, .enter: .enter
                case .pageUp: .pageUp
                case .pageDown: .pageDown
                case .home: .home
                case .end: .end
                default: event.charactersIgnoringModifiers == "\u{1b}" ? .escape : nil
                }
            if let key { press(key) } else { super.keyDown(with: event) }
        }
    }

    func makeNSView(context: Context) -> Catcher {
        let view = Catcher()
        (view.press, view.review, view.focus) = (press, review, focus)
        return view
    }

    func updateNSView(_ view: Catcher, context: Context) {
        (view.press, view.review) = (press, review)
        guard view.focus != focus else { return }
        view.focus = focus
        view.window?.makeFirstResponder(view)
    }
}
