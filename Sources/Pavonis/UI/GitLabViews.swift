import GitLab
import HerdrCore
import SwiftUI

/// « GitLab · à jour », at the bottom of the sidebar. Only for a space that has a project.
struct GitLabLine: View {
    let space: Space
    let tickets: SpaceTickets
    let dialogs: Dialogs

    var body: some View {
        if let entry = tickets.entries[space.id] {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Circle().fill(color(of: entry)).frame(width: Theme.GitLab.dot, height: Theme.GitLab.dot)
                        .padding(.trailing, Theme.GitLab.textX - Theme.GitLab.inset - Theme.GitLab.dot)
                    Text(GitLabTexts.problem(state(of: entry))).lineLimit(1)
                    Spacer(minLength: Theme.Space.x2)
                    refresh(entry)
                }
                .frame(height: Theme.GitLab.height)
                .help(help(of: entry))
                if case .failed(let problem) = entry.reading { explanation(of: problem, entry) }
            }
            .font(Typeface.text(Theme.TextSize.secondary))
            .foregroundStyle(Theme.muted)
            .padding(.leading, Theme.GitLab.inset)
            .padding(.trailing, Theme.GitLab.refreshTrailing)
            .overlay(alignment: .top) {
                Theme.border.frame(height: Theme.Bar.line).padding(.horizontal, Theme.Row.margin)
            }
        }
    }

    private func refresh(_ entry: SpaceTickets.Entry) -> some View {
        Button {
            tickets.read(space.id)
        } label: {
            Image(systemName: "arrow.clockwise").font(.system(size: Theme.Bar.buttonIcon, weight: .medium))
                .frame(width: Theme.Space.x6, height: Theme.Space.x6).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(entry.reading == .running)
        .help(GitLabProjectTexts.refreshTickets)
        .accessibilityLabel(GitLabProjectTexts.refreshTickets)
    }

    private func explanation(of problem: GitLabProblem, _ entry: SpaceTickets.Entry) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x1) {
            Text(problem.advice).foregroundStyle(Theme.text)
            if let kept = entry.tickets { Text(GitLabProjectTexts.lastRead(kept.readAt.dayAndTime)) }
            if problem.isInSettings {
                Button(GitLabProjectTexts.setUpProject) { dialogs.sheet = .project(of: space) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .underline()
            }
        }
        .layoutPriority(1)
        .padding(.leading, Theme.GitLab.textX - Theme.GitLab.inset)
        .padding(.bottom, Theme.Space.x3)
    }

    private func color(of entry: SpaceTickets.Entry) -> Color {
        switch entry.reading {
        case .notYet, .running: Theme.muted
        case .done: entry.tickets?.inboxProblem == nil ? Theme.working : Theme.waiting
        case .failed: Theme.error
        }
    }

    private func state(of entry: SpaceTickets.Entry) -> String {
        switch entry.reading {
        case .notYet: GitLabProjectTexts.notReadYet
        case .running: GitLabProjectTexts.reading
        case .done:
            entry.tickets?.inboxProblem == nil ? GitLabProjectTexts.upToDate : GitLabProjectTexts.inboxIncomplete
        case .failed(let problem): problem.title
        }
    }

    private func help(of entry: SpaceTickets.Entry) -> String {
        let project = "\(entry.settings.project.host)/\(entry.settings.project.path)"
        guard let kept = entry.tickets else { return project }
        return project + "\n" + GitLabProjectTexts.ticketsRead(kept.issues.count, kept.readAt.dayAndTime)
    }
}

struct ProjectDraft: Equatable {
    var host: String
    var path: String
    /// Empty to keep the token of the host.
    var token: String

    enum Problem: LocalizedError, Equatable {
        case project(GitLabProject.Mistake), token

        var errorDescription: String? {
            switch self {
            case .project(let mistake): mistake.advice
            case .token: GitLabProjectTexts.notAToken
            }
        }
    }

    struct Verified {
        let draft: ProjectDraft
        let labels: [GitLab.Label]
        var settings: ProjectSettings

        init(draft: ProjectDraft, project: GitLabProject, labels: [GitLab.Label], keeping previous: ProjectSettings?) {
            self.draft = draft
            self.labels = labels
            settings = previous.flatMap { $0.project == project ? $0 : nil } ?? ProjectSettings(project: project)
        }
    }

    init(host: String = "", path: String = "", token: String = "") {
        (self.host, self.path, self.token) = (host, path, token)
    }

    var knownHost: String? { try? GitLabProject(host: host, path: "any/project").host }

    func checked() throws(Problem) -> (project: GitLabProject, token: GitLabToken?) {
        let project: GitLabProject
        do { project = try GitLabProject(host: host, path: path) } catch { throw .project(error) }
        guard !token.isEmpty else { return (project, nil) }
        guard let token = GitLabToken(token) else { throw .token }
        return (project, token)
    }
}

struct ProjectSheet: View {
    let space: Space
    let tickets: SpaceTickets
    private let original: ProjectSettings?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProjectDraft
    /// What was tried and works. Any change of the fields after it must be tried again.
    @State private var checked: ProjectDraft.Verified?
    @State private var hasToken = false
    @State private var problem: String?
    @State private var working = false

    init(space: Space, tickets: SpaceTickets) {
        self.space = space
        self.tickets = tickets
        let entry = tickets.entries[space.id]
        original = entry?.settings
        let project = entry?.settings.project
        let draft = ProjectDraft(host: project?.host ?? "", path: project?.path ?? "")
        _draft = State(initialValue: draft)
        // The labels can be set again without a network.
        _checked = State(
            initialValue: entry.flatMap { entry in
                entry.tickets.map {
                    ProjectDraft.Verified(
                        draft: draft, project: entry.settings.project, labels: $0.labels, keeping: entry.settings)
                }
            })
    }

    private var isVerified: Bool { checked?.draft == draft }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x3) {
            Text(GitLabProjectTexts.title(space: space.name)).sheetTitle()
            Form {
                TextField(GitLabProjectTexts.host, text: $draft.host, prompt: Text(GitLabProjectTexts.hostExample))
                TextField(GitLabProjectTexts.path, text: $draft.path, prompt: Text(GitLabProjectTexts.pathExample))
                HStack {
                    SecureField(
                        GitLabProjectTexts.token, text: $draft.token,
                        prompt: Text(hasToken ? GitLabProjectTexts.tokenIsInKeychain : GitLabProjectTexts.tokenExample))
                    if hasToken { Button(GitLabProjectTexts.removeToken) { run { try await removeToken() } } }
                }
            }
            .onSubmit { run(next) }
            Text(GitLabProjectTexts.tokenExplanation)
                .font(Typeface.text(Theme.TextSize.secondary)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if isVerified, let verified = checked {
                LabelList(
                    labels: verified.labels,
                    rules: Binding(
                        get: { checked?.settings.labels ?? verified.settings.labels },
                        set: { checked?.settings.labels = $0 }))
                Toggle(
                    GitLabProjectTexts.allowChanges,
                    isOn: Binding(
                        get: { checked?.settings.allowsWriting ?? false },
                        set: { checked?.settings.allowsWriting = $0 })
                )
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            if let problem { Text(problem).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if tickets.entries[space.id] != nil {
                    Button(GitLabProjectTexts.removeProject, role: .destructive) {
                        run {
                            try await tickets.remove(space.id)
                            dismiss()
                        }
                    }
                }
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button(CommonTexts.cancel, role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(isVerified ? CommonTexts.save : GitLabProjectTexts.check) { run(next) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(draft.host.isEmpty || draft.path.isEmpty)
            }
        }
        .sheetSurface(width: 480)
        .disabled(working)
        .interactiveDismissDisabled(working)
        .task(id: draft.knownHost) {
            guard let host = draft.knownHost else { return hasToken = false }
            let found = await tickets.hasToken(for: host)
            if !Task.isCancelled { hasToken = found }
        }
    }

    private func next() async throws {
        let draft = draft
        let (project, token) = try draft.checked()
        guard let checked, checked.draft == draft else {
            let previous = checked?.settings
            let labels = try await tickets.check(project, token: token)
            self.checked = ProjectDraft.Verified(
                draft: draft, project: project, labels: labels,
                keeping: previous?.project == project ? previous : original)
            return
        }
        try await tickets.save(checked.settings, token: token, for: space.id)
        dismiss()
    }

    private func removeToken() async throws {
        guard let host = draft.knownHost else { return }
        try await tickets.removeToken(for: host)
        hasToken = false
        checked = nil
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !working else { return }
        (working, problem) = (true, nil)
        Task {
            defer { working = false }
            do { try await action() } catch let error as GitLabProblem {
                problem = GitLabTexts.problem(error.title) + ". " + error.advice
            } catch { problem = error.localizedDescription }
        }
    }
}

private struct LabelList: View {
    let labels: [GitLab.Label]
    @Binding var rules: LabelRules
    @State private var search = ""

    private var shown: [GitLab.Label] {
        search.isEmpty ? labels : labels.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x2) {
            Text(labels.isEmpty ? GitLabProjectTexts.foundWithoutLabel : GitLabProjectTexts.foundWithLabels)
                .font(Typeface.text(Theme.TextSize.body, .medium))
            if !labels.isEmpty {
                TextField(GitLabProjectTexts.searchLabel, text: $search)
                ScrollView {
                    LazyVStack(spacing: Theme.Space.x1) { ForEach(shown) { row($0) } }
                        .padding(Theme.Space.x2)
                }
                .frame(height: Theme.GitLab.labelsHeight)
                .background(Theme.surface, in: .rect(cornerRadius: Theme.Radius.card))
                .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.border) }
            }
        }
    }

    private func row(_ label: GitLab.Label) -> some View {
        HStack(spacing: Theme.Space.x2) {
            Text(label.name).font(Typeface.code(Theme.TextSize.label)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Picker(label.name, selection: $rules.meanings[label.name]) {
                Text(GitLabProjectTexts.plainLabel).tag(LabelMeaning?.none)
                ForEach(LabelMeaning.groups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.meanings, id: \.self) { Text($0.title).tag(LabelMeaning?.some($0)) }
                    }
                }
            }
            .labelsHidden()
            .frame(width: Theme.GitLab.meaningWidth)
        }
    }
}
