import AppKit
import Git
import GitLab
import SwiftUI

/// What the folder of a session changes: on the left the files and the commits, on the right the diff of the chosen one.
struct ChangesScreen: View {
    let model: AppModel
    let review: BranchReview
    let item: SessionItem
    let selector: SpaceSelector
    let copy: (String) -> Void
    let openPage: (URL) -> Void
    /// How many rows of the list are in sight, for Page Up and Page Down.
    @State private var page = 1

    /// The merge request of the branch, and the last reading of its project.
    private struct Following: Equatable {
        let space: String
        let iid: Int
        let readAt: Date?
    }

    private var request: MergeRequest? { model.request(of: item.address) }

    private var following: Following? {
        guard let request, let space = model.space(of: item.address)?.id else { return nil }
        return Following(space: space, iid: request.iid, readAt: model.tickets.entries[space]?.tickets?.readAt)
    }

    var body: some View {
        Group {
            if let problem = review.problem {
                FileMessage(text: problem.words)
            } else if let changes = review.changes {
                VStack(spacing: 0) {
                    GeometryReader { room in
                        let width = min(
                            Theme.Changes.list,
                            max(Theme.Changes.listMin, room.size.width * Theme.Changes.listShare))
                        HStack(spacing: 0) {
                            if !review.isListHidden {
                                ChangesList(review: review, changes: changes, page: $page) {
                                    GuideView(model: model, review: review, item: item, openPage: openPage)
                                }
                                .frame(width: width)
                                Theme.border.frame(width: Theme.Bar.line)
                            }
                            VStack(spacing: 0) {
                                DiffBar(review: review, changes: changes)
                                Theme.border.frame(height: Theme.Bar.line)
                                diff(changes).frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .overlay(alignment: .topTrailing) {
                                        if review.isNotesListOpen { NotesList(review: review) }
                                    }
                                if item.takesMessages || !review.notes.isEmpty || request != nil {
                                    Theme.border.frame(height: Theme.Bar.line)
                                    ContinueBar(model: model, review: review, item: item)
                                }
                            }
                        }
                    }
                    if !changes.files.isEmpty {
                        Theme.border.frame(height: Theme.Bar.line)
                        ReviewBar(review: review)
                    }
                }
            } else {
                AfterAWhile { FileMessage(text: "Lecture des modifications…") }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Under the line that is drawn over the top.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .background {
            // Not while something else has the keys. Coming back, the list takes them again.
            if !selector.isOpen {
                FileKeys(
                    focus: review.listFocus,
                    press: { key in
                        if key == .escape { leave() } else { review.press(key, page: page) }
                    }, review: { review.press($0) })
            }
        }
        // Else the list and the card would both ask for the keys on coming back.
        .onDisappear { review.closeNote() }
        .task(id: following) {
            guard let following else { return }
            await model.tickets.readRequest(following.iid, in: following.space)?.value
            await model.tickets.followRequest(following.iid, in: following.space)
        }
        // The root can be another one when a shell leaves its repository.
        .task(id: item.path) {
            let model = model
            await review.follow(folder: item.path) { await model.gitEnvironment() }
        }
    }

    /// Closes the list of the notes, else goes back to the terminal.
    private func leave() {
        if review.isNotesListOpen { review.isNotesListOpen = false } else { _ = model.toggleChanges() }
    }

    @ViewBuilder private func diff(_ changes: BranchChanges) -> some View {
        if let diff = review.diff, !diff.text.rows.isEmpty {
            let place = review.writingPlace
            DiffView(
                diff: diff, pointed: Set(review.guide?.points.map(\.line) ?? []), jump: review.jump,
                noted: Set(review.noteRows.keys),
                card: place.isThere
                    ? review.writing.map { .init(note: $0.id, row: place.row, opening: review.openings) } : nil,
                note: { review.openNote(at: $0) }, cardContent: { NoteCard(review: review) },
                place: review.place, keep: { review.place = $0 }, copy: copy, leave: leave,
                review: { review.press($0) })
        } else if case .commit = review.diff?.shown {
            FileMessage(text: "Ce commit ne change aucun fichier.")
        } else if changes.files.isEmpty {
            FileMessage(
                text: changes.base.name == "HEAD"
                    ? "Aucune modification depuis le dernier commit."
                    : "Aucune modification par rapport à \(changes.base.shownName).")
        } else if review.shown == nil {
            FileMessage(text: "Choisis un fichier dans la liste.")
        } else {
            Color.clear
        }
    }
}

extension BranchReview.Problem {
    /// What the page says in place of the changes.
    var words: String {
        switch self {
        case .notARepository: "Ce dossier n’est pas dans un dépôt git."
        case .noGit: "La commande « git » est introuvable dans le PATH de ton shell."
        case .refused(let words): "git a refusé. Il dit : \(words)"
        }
    }
}

extension BranchChanges.Base {
    /// Without the remote, which the tooltip of the title bar says.
    var shownName: String { name.hasPrefix("origin/") ? String(name.dropFirst("origin/".count)) : name }
}

// MARK: The list

private struct ChangesList<Guide: View>: View {
    let review: BranchReview
    let changes: BranchChanges
    @Binding var page: Int
    @ViewBuilder let guide: Guide

    var body: some View {
        VStack(spacing: 0) {
            // Without its icons where they would cut its words.
            ViewThatFits(in: .horizontal) {
                tabs(icons: true)
                tabs(icons: false)
            }
            .padding(.horizontal, Theme.Changes.switchInset)
            .frame(height: Theme.Changes.bar)
            .background(Theme.Changes.listBarFill)
            Theme.border.frame(height: Theme.Bar.line)
            switch review.tab {
            case .guide: guide
            case .files:
                rows(changes.files, height: Theme.Files.row, label: "Fichiers changés") {
                    ChangedFileRow(file: $0, review: review)
                }
            case .commits:
                if changes.commits.isEmpty {
                    FileMessage(
                        text: changes.base.name == "HEAD"
                            ? "Aucun commit à montrer." : "Aucun commit depuis \(changes.base.shownName).")
                } else {
                    rows(changes.commits, height: Theme.Changes.commit, label: "Commits") {
                        CommitRow(commit: $0, review: review)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.Changes.listFill)
    }

    private func tabs(icons: Bool) -> some View {
        func choice(_ tab: BranchReview.Tab, _ title: String, _ icon: String)
            -> SegmentedSwitch<BranchReview.Tab>.Choice
        {
            .init(value: tab, title: title, icon: icons ? icon : nil)
        }
        return SegmentedSwitch(
            choices: [
                choice(.guide, "Guide", "book"),
                choice(.files, "Fichiers \(changes.files.count)", "list.bullet"),
                choice(.commits, "Commits \(changes.commits.count)", "circle.and.line.horizontal"),
            ],
            chosen: review.tab, height: Theme.Tickets.stagesHeight, chosenHeight: Theme.Tickets.stageChosen
        ) { review.open($0) }
    }

    /// The chosen one, by the id of its row.
    private var chosen: String? {
        switch review.shown {
        case .file(let path): path
        case .commit(let hash): hash
        case .all, .request, nil: nil
        }
    }

    private func rows<Element: Identifiable<String>>(
        _ elements: [Element], height: CGFloat, label: String, @ViewBuilder row: @escaping (Element) -> some View
    ) -> some View {
        ScrollViewReader { scroller in
            ScrollView {
                // Lazy: there can be 5,000.
                LazyVStack(spacing: Theme.Files.rowGap) {
                    ForEach(elements) { row($0) }
                }
                .padding(Theme.Files.rowMargin)
            }
            .accessibilityLabel(label)
            .onScrollGeometryChange(for: Int.self) { geometry in
                Int(geometry.containerSize.height / (height + Theme.Files.rowGap))
            } action: { _, count in
                page = count
            }
            .onAppear {
                if let chosen { scroller.scrollTo(chosen) }
            }
            .onChange(of: review.shown) {
                if let chosen { scroller.scrollTo(chosen) }
            }
        }
    }
}

/// The mark of a file, its name and its folder, then what it gains and loses.
private struct ChangedFileRow: View {
    let file: ChangedFile
    let review: BranchReview

    var body: some View {
        let name = (file.path as NSString).lastPathComponent
        let folder = file.path.folder
        let isChosen = review.shown == .file(file.path)
        let reading = review.reading(of: file)
        FileLine(isSelected: isChosen) {
            FileMark(status: file.status)
                .frame(width: Theme.Files.icon)
                .padding(.leading, Theme.Files.iconX)
            Text(verbatim: name)
                .foregroundStyle(reading == .read ? Theme.muted : Theme.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
                .padding(.leading, Theme.Files.nameX - Theme.Files.iconX - Theme.Files.icon)
            Text(verbatim: folder)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .truncationMode(.head)
                .padding(.leading, Theme.Space.x2)
            Spacer(minLength: Theme.Space.x2)
            LineCounts(added: file.added, removed: file.removed)
                .layoutPriority(2)
            // Its room is there without a mark too, so that the counts stay aligned.
            ReadMark(reading: reading) { review.unmark(file.path) }
                .padding(.leading, Theme.Space.x1)
        }
        .help(file.shownPath)
        .onTapGesture { review.click(.file(file.path)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [name, folder, file.status.words, spokenCounts, reading.words].filter { !$0.isEmpty }
                .joined(separator: ", ")
        )
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { review.click(.file(file.path)) }
        .accessibilityActions {
            if reading == .read {
                Button(ReadMark.unmarkWords) { review.unmark(file.path) }
            }
        }
    }

    private var spokenCounts: String {
        guard let added = file.added, let removed = file.removed else { return "binaire" }
        return "\(added) lignes ajoutées, \(removed) supprimées"
    }
}

/// At the end of the row of a file: a check that unmarks it once it is read, a dot when it has to be read again.
private struct ReadMark: View {
    static let unmarkWords = "Marquer comme non relu"

    let reading: ReadingMarks.Reading
    let unmark: () -> Void

    var body: some View {
        let width = Theme.Changes.markSlot
        switch reading {
        case .toRead:
            Color.clear.frame(width: width)
        case .read:
            Button(action: unmark) {
                Image(systemName: "checkmark")
                    .font(.system(size: Theme.Changes.markIcon, weight: .semibold))
                    .foregroundStyle(Theme.working)
                    .frame(width: width, height: Theme.Files.row)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Self.unmarkWords)
        case .toReadAgain:
            Circle()
                .fill(Theme.waiting)
                .frame(width: Theme.Files.dot, height: Theme.Files.dot)
                .frame(width: width)
                .help("À relire")
        }
    }
}

extension ReadingMarks.Reading {
    /// What VoiceOver adds to the row of the file.
    fileprivate var words: String {
        switch self {
        case .toRead: ""
        case .read: "relu"
        case .toReadAgain: "à relire"
        }
    }
}

private struct CommitRow: View {
    let commit: BranchChanges.Commit
    let review: BranchReview

    var body: some View {
        let isChosen = review.shown == .commit(commit.id)
        let date = commit.date.dayAndTime
        FileLine(isSelected: isChosen, height: Theme.Changes.commit) {
            VStack(alignment: .leading, spacing: Theme.Space.x1) {
                Text(verbatim: commit.subject)
                    .lineLimit(1)
                HStack(spacing: Theme.Space.x2) {
                    Text(verbatim: commit.id.shortHash)
                        .font(Typeface.code(Theme.TextSize.secondary))
                        .fixedSize()
                    Text(verbatim: commit.author).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(date).fixedSize()
                }
                .font(Typeface.text(Theme.TextSize.secondary))
                .foregroundStyle(Theme.muted)
            }
            .padding(.leading, Theme.Files.iconX)
        }
        .help("\(commit.subject)\n\(commit.id.shortHash)")
        .onTapGesture { review.click(.commit(commit.id)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(commit.subject), \(commit.id.shortHash), \(commit.author), \(date)")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { review.click(.commit(commit.id)) }
    }
}

/// « +3 -2 », or that the file is binary.
struct LineCounts: View {
    let added: Int?
    let removed: Int?
    var gap = Theme.Space.x2

    var body: some View {
        HStack(spacing: gap) {
            if let added, let removed {
                Text(verbatim: "+\(added)").foregroundStyle(Theme.working)
                Text(verbatim: "-\(removed)").foregroundStyle(Theme.error)
            } else {
                Text("binaire").foregroundStyle(Theme.muted)
            }
        }
        .font(Typeface.code(Theme.TextSize.label))
        .fixedSize()
    }
}

extension ChangedFile {
    /// With the path it had, for a renamed file.
    var shownPath: String { oldPath.map { "\($0) → \(path)" } ?? path }
}

// MARK: The diff

/// Above the diff: what it is of, the button that shows all the files, and the one that hides the list.
private struct DiffBar: View {
    let review: BranchReview
    let changes: BranchChanges

    var body: some View {
        let icon = Theme.Changes.icon
        let button = Theme.Space.x6
        let isAll = review.shown == .all
        let grow = review.isListHidden ? "Afficher la liste" : "Agrandir le diff"
        HStack(spacing: 0) {
            // What is on screen, which can be behind the choice.
            if let shown = review.diff?.shown {
                Image(systemName: "doc")
                    .font(.system(size: icon))
                    .foregroundStyle(Theme.muted)
                    .frame(width: icon)
                    .padding(.leading, Theme.Changes.iconCentre - icon / 2)
                    .accessibilityHidden(true)
                what(shown)
                    .padding(.leading, Theme.Changes.pathX - Theme.Changes.iconCentre - icon / 2)
            }
            Spacer(minLength: Theme.Space.x2)
            NotesButton(review: review)
                .padding(.trailing, Theme.Changes.actionGap)
            Button {
                review.toggleAll()
            } label: {
                HStack(spacing: Theme.Tickets.switchIconGap) {
                    Image(systemName: "list.bullet").font(.system(size: icon))
                    Text("Tous les fichiers")
                }
                .foregroundStyle(isAll ? Theme.text : Theme.muted)
                .frame(height: button)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityAddTraits(isAll ? .isSelected : [])
            Theme.border.frame(width: Theme.Bar.line, height: Theme.Changes.separator)
                .padding(.horizontal, Theme.Changes.actionGap)
            Button {
                review.isListHidden.toggle()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: icon, weight: .medium))
                    .foregroundStyle(review.isListHidden ? Theme.text : Theme.muted)
                    .frame(width: button, height: button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(grow)
            .accessibilityLabel(grow)
        }
        .padding(.trailing, Theme.Changes.expandCentre - button / 2)
        .frame(height: Theme.Changes.bar)
    }

    @ViewBuilder private func what(_ shown: BranchReview.Shown) -> some View {
        switch shown {
        case .file(let path):
            if let file = changes.files.first(where: { $0.path == path }) {
                named(Self.name(of: file), help: file.shownPath, added: file.added, removed: file.removed)
            }
        case .all:
            let count = changes.files.count
            named(
                AttributedString("\(count) fichier\(count > 1 ? "s" : "")"), help: nil,
                added: changes.added, removed: changes.removed)
        case .commit(let hash):
            if let commit = changes.commits.first(where: { $0.id == hash }) {
                HStack(spacing: Theme.Changes.countGap) {
                    Text(verbatim: hash.shortHash)
                        .font(Typeface.code(Theme.TextSize.body))
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                    Text(verbatim: commit.subject).lineLimit(1).truncationMode(.middle).help(commit.subject)
                }
            }
        case .request: EmptyView()
        }
    }

    private func named(_ name: AttributedString, help: String?, added: Int?, removed: Int?) -> some View {
        HStack(spacing: Theme.Changes.countsGap) {
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(help ?? "")
            LineCounts(added: added, removed: removed, gap: Theme.Changes.countGap)
        }
    }

    /// The folder in muted, then the name, after the path it had for a renamed file.
    private static func name(of file: ChangedFile) -> AttributedString {
        let name = (file.path as NSString).lastPathComponent
        var folder = AttributedString(
            (file.oldPath.map { "\($0) → " } ?? "") + String(file.path.dropLast(name.count)))
        folder.foregroundColor = Theme.muted
        var end = AttributedString(name)
        end.foregroundColor = Theme.text
        return folder + end
    }
}

extension BranchChanges {
    /// The lines that all the files gain and lose. A binary file has none.
    var added: Int { files.reduce(0) { $0 + ($1.added ?? 0) } }
    var removed: Int { files.reduce(0) { $0 + ($1.removed ?? 0) } }
}

// MARK: The title bar

/// The mark of the changes, as the boards draw it: that of a merge request.
struct ChangesIcon: View {
    var body: some View {
        MergeRequestShape()
            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            .frame(width: Theme.Bar.branchIcon, height: Theme.Bar.branchIcon)
            .accessibilityHidden(true)
    }
}

/// The way back, the ticket of the session, then what it is called and what its changes add up to.
struct ChangesTitle: View {
    let item: SessionItem
    let model: AppModel
    let width: CGFloat

    var body: some View {
        let button = Theme.Space.x6
        HStack(spacing: Theme.Bar.titleGap) {
            Button {
                _ = model.toggleChanges()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: Theme.iconSize, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(width: button, height: button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Retour au terminal (Échap)")
            .accessibilityLabel("Retour au terminal")
            if let row = model.ticket(of: item.address) {
                TicketStatusIcon(group: row.group).help(row.group.title)
                Text(verbatim: "#\(row.issue.iid)")
                    .font(Typeface.code(Theme.TextSize.body))
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                Image(systemName: "chevron.right")
                    .font(.system(size: Theme.TextSize.secondary, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            ChangesIcon().foregroundStyle(Theme.working)
            Text(verbatim: item.title)
                .font(Typeface.text(Theme.TextSize.body, .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .help("\(item.title)\n\(item.folder)")
            if let changes = model.review(of: item.address).changes {
                LineCounts(added: changes.added, removed: changes.removed)
            }
        }
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        // Else macOS gives the label of the button to the texts beside it.
        .accessibilityElement(children: .contain)
    }

    /// What it would take with its whole title, to share the title bar with the branch.
    static func wanted(_ item: SessionItem, _ model: AppModel) -> CGFloat {
        let gap = Theme.Bar.titleGap
        var width = Theme.Space.x6 + gap + Theme.Bar.branchIcon + gap + textWidth(item.title, medium: true)
        if let row = model.ticket(of: item.address) {
            width += Theme.Tickets.statusWidth + textWidth("#\(row.issue.iid)") + Theme.TextSize.body + 3 * gap
        }
        if let changes = model.review(of: item.address).changes {
            let size = Theme.TextSize.label
            width += gap + textWidth("+\(changes.added)", size: size) + Theme.Space.x2
            width += textWidth("-\(changes.removed)", size: size)
        }
        return width
    }

    static func textWidth(_ text: String, medium: Bool = false, size: CGFloat = Theme.TextSize.body) -> CGFloat {
        let font = medium ? NSFont(name: Typeface.textName(.medium), size: size) : nil
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? Typeface.nsCode(size)]
        return (text as NSString).size(withAttributes: attributes).width.rounded(.up)
    }
}

/// At the right of the title bar: the branch of the folder, and what it is compared with when that is another one.
struct ChangesBranch: View {
    let branch: String
    let base: BranchChanges.Base?
    let width: CGFloat

    /// The base, when it is a branch and not only the last commit.
    private static func other(_ base: BranchChanges.Base?) -> BranchChanges.Base? {
        base.flatMap { $0.name == "HEAD" ? nil : $0 }
    }

    var body: some View {
        let icon = Theme.Bar.branchIcon
        let other = Self.other(base)
        let told = [branch, other.map { "\($0.name) · \($0.commit.shortHash)" }].compactMap(\.self)
        HStack(spacing: Theme.Changes.branchGap) {
            BranchShape()
                .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: icon, height: icon)
            Text(verbatim: branch)
                .foregroundStyle(Theme.rowText)
                .lineLimit(1)
                .truncationMode(.middle)
            if let other {
                Text(verbatim: "→ \(Self.name(other, beside: branch))")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .font(Typeface.code(Theme.TextSize.body))
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: width, alignment: .trailing)
        .fixedSize(horizontal: false, vertical: true)
        .help(told.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Branche \(branch)" + (other.map { ", comparée à \(Self.name($0, beside: branch))" } ?? ""))
    }

    /// With its remote when the branch has the same name: « main → main » would say nothing.
    private static func name(_ base: BranchChanges.Base, beside branch: String) -> String {
        base.shownName == branch ? base.name : base.shownName
    }

    static func wanted(_ branch: String, _ base: BranchChanges.Base?) -> CGFloat {
        let text = [branch, other(base).map { "→ \(name($0, beside: branch))" }].compactMap(\.self)
        return Theme.Bar.branchIcon
            + text.reduce(0) { $0 + Theme.Changes.branchGap + ChangesTitle.textWidth($1) }
    }
}
