import CloudAgents
import GitLab
import SwiftUI

/// The settings of the cloud agents: one repository at a time, with its services and what the Keychain holds for them.
struct CloudSettingsPage: View {
    let model: AppModel

    var body: some View {
        // Its content never says how small the window can be: a text that wraps would ask for a very high one.
        GeometryReader { area in
            if model.cloud.hasUnreadableSettings {
                UnreadableSettings(cloud: model.cloud)
            } else {
                ScrollView {
                    RepositoryForm(model: model, isNarrow: area.size.width < Theme.Page.narrow)
                        .padding(.horizontal, Theme.CloudSettings.margin)
                        .padding(.top, Theme.CloudSettings.top)
                        .padding(.bottom, Theme.CloudSettings.bottom)
                }
                // Each repository has a page of its own, from its top.
                .id(model.cloudSettings.chosen)
            }
        }
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .background { PageKeys(takesOnlyBack: true) { _ in model.closeCloudSettings() } }
        .onDisappear { model.cloudSettings.forgetSecrets() }
    }
}

private struct RepositoryForm: View {
    let model: AppModel
    let isNarrow: Bool
    @FocusState private var isNaming: Bool

    private var editor: CloudSettingsEditor { model.cloudSettings }

    var body: some View {
        @Bindable var editor = editor
        // Side by side, or one under the other in a small window.
        let columns =
            isNarrow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.CloudSettings.cardGap))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.CloudSettings.columnGap))
        return VStack(alignment: .leading, spacing: 0) {
            header
            if let problem = editor.problem {
                Text(verbatim: problem)
                    .foregroundStyle(Theme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.bottom, Theme.CloudSettings.titleBottom)
            }
            Group {
                HStack(spacing: Theme.CloudSettings.columnGap) {
                    SettingsField("Hôte GitLab", text: $editor.draft.host, prompt: "gitlab.com").focused($isNaming)
                    SettingsField("Chemin du projet", text: $editor.draft.path, prompt: "groupe/projet")
                }
                .padding(.bottom, Theme.CloudSettings.fieldsBottom)
                columns {
                    LabelsCard(draft: $editor.draft)
                    VStack(spacing: Theme.CloudSettings.cardGap) {
                        CursorCard(draft: $editor.draft)
                        KeychainCard(
                            cloud: model.cloud, host: editor.draft.knownHost, token: $editor.token, key: $editor.key)
                    }
                }
            }
            .disabled(editor.isSaving)
            .onSubmit { save() }
            state
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .padding(.top, Theme.CloudSettings.sectionGap)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .autocorrectionDisabled()
        .onAppear { isNaming = editor.chosen == .new }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.x3) {
            Text(verbatim: editor.title)
                .font(Typeface.text(Theme.Cloud.title, .semibold))
                .tracking(Theme.Cloud.titleTracking)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("Enregistrer") { save() }
                .buttonStyle(CardButtonStyle(isMain: true))
                .keyboardShortcut("s")
                .help("Enregistrer (⌘S)")
                .disabled(!editor.isChanged || editor.isSaving)
        }
        .frame(height: Theme.Card.button)
        .padding(.bottom, Theme.CloudSettings.titleBottom)
    }

    private func save() { Task { await editor.save() } }

    /// Whether what was saved works, as the sidebar says it.
    @ViewBuilder private var state: some View {
        let draft = editor.draft
        let sources = model.cloud.sources.filter { editor.chosen == .repository($0.repository) }
        if editor.settings(of: editor.chosen) != nil, !draft.hasLabels, !draft.hasCursor {
            Text("Rien n’est coché : une fois enregistré, Pavonis ne suivra plus les agents de ce dépôt.")
        } else {
            VStack(alignment: .leading, spacing: Theme.CloudSettings.labelGap) {
                ForEach(sources) { Text(verbatim: $0.line).help($0.help) }
            }
        }
    }
}

extension CloudSettingsEditor {
    /// What the page and the list call the repository on screen.
    fileprivate var title: String {
        switch chosen {
        case .repository(let repository): repository.project
        case .new: "Nouveau dépôt"
        }
    }
}

// MARK: The services

private struct LabelsCard: View {
    @Binding var draft: CloudDraft

    /// In the order of the board. Pavonis finds the others by itself.
    private static let statuses: [CloudAgentStatus] = [.queued, .running, .finished, .needsInput, .error, .cancelled]

    var body: some View {
        SettingsCard {
            ServiceTitle(name: "Forge labels", service: .gitLab, isOn: $draft.hasLabels)
            Group {
                HStack(spacing: Theme.CloudSettings.columnGap) {
                    SettingsField("Label déclencheur", text: $draft.trigger, prompt: "Obligatoire")
                    SettingsField("Label de suivi", text: $draft.follow, prompt: "Facultatif")
                }
                .padding(.top, Theme.CloudSettings.sectionGap)
                Text("Label GitLab → statut Pavonis")
                    .foregroundStyle(Theme.muted)
                    .font(Typeface.text(Theme.TextSize.label))
                    .frame(height: Theme.CloudSettings.caption)
                    .padding(.vertical, Theme.CloudSettings.captionTop)
                VStack(spacing: Theme.CloudSettings.rowGap) {
                    ForEach(Self.statuses, id: \.self) { row($0) }
                }
                SettingsField("Compte du bot", text: $draft.bot, prompt: "Obligatoire")
                    .help("Son nom d’utilisateur, ou un texte qu’il écrit dans chacun de ses commentaires")
                    .padding(.top, Theme.CloudSettings.sectionGap)
            }
            .disabled(!draft.hasLabels)
            .opacity(draft.hasLabels ? 1 : 0.5)
            SettingsNote(
                "Label non reconnu → Inconnu. Seul le label de demande de réponse déclenche l’alerte. "
                    + "Sépare par une virgule les labels d’un même statut.")
        }
    }

    private func row(_ status: CloudAgentStatus) -> some View {
        HStack(spacing: 0) {
            SettingsInput(
                name: "Labels du statut \(status.words)", text: $draft[status], prompt: "Facultatif",
                height: Theme.CloudSettings.statusField, isCode: true)
            Image(systemName: "chevron.right")
                .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                .frame(width: Theme.CloudSettings.arrow)
                .accessibilityHidden(true)
            HStack(spacing: Theme.Space.x1) {
                CloudStatusIcon(status: status)
                Text(status.words)
                    .font(Typeface.text(Theme.TextSize.label, status == .needsInput ? .semibold : .medium))
                    .foregroundStyle(status.color)
            }
            .lineLimit(1)
            .frame(width: Theme.CloudSettings.status, alignment: .leading)
            .accessibilityHidden(true)
        }
    }
}

private struct CursorCard: View {
    @Binding var draft: CloudDraft

    var body: some View {
        SettingsCard {
            ServiceTitle(name: "API", service: .cursor, isOn: $draft.hasCursor)
            Group {
                SettingsField("Branche de départ", text: $draft.branch, prompt: "Celle par défaut du dépôt")
                    .padding(.top, Theme.CloudSettings.sectionGap)
                Toggle("Créer une MR automatiquement", isOn: $draft.opensMergeRequest)
                    .toggleStyle(SettingsBox())
                    .padding(.top, Theme.CloudSettings.sectionGap)
            }
            .disabled(!draft.hasCursor)
            .opacity(draft.hasCursor ? 1 : 0.5)
            SettingsNote("Cursor ne fournit pas de statut « Réponse attendue ». IDLE signifie que le run est terminé.")
        }
    }
}

private struct ServiceTitle: View {
    let name: String
    let service: CloudService
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 0) {
            Toggle(name, isOn: $isOn)
                .toggleStyle(SettingsBox())
                .font(Typeface.text(Theme.Page.text, .semibold))
            Spacer(minLength: Theme.Space.x2)
            CloudServiceChip(service: service, fill: Theme.CloudSettings.cardEdge)
        }
        .frame(height: Theme.CloudSettings.cardTitle)
    }
}

// MARK: The Keychain

private struct KeychainCard: View {
    let cloud: CloudFollowing
    /// Nil while what is typed cannot be one.
    let host: String?
    @Binding var token: String
    @Binding var key: String

    var body: some View {
        SettingsCard {
            Text("Trousseau macOS")
                .font(Typeface.text(Theme.Page.text, .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(height: Theme.CloudSettings.cardTitle)
            VStack(spacing: Theme.CloudSettings.secretGap) {
                if let host {
                    SecretRow(
                        cloud: cloud, secret: .gitLab(host: host), name: "Token GitLab · \(host)", prompt: "glpat-…",
                        typed: $token)
                }
                SecretRow(cloud: cloud, secret: .cursor, name: "Clé API · Cursor", prompt: "Clé", typed: $key)
            }
            .padding(.top, Theme.CloudSettings.sectionGap)
            SettingsNote(
                "Le token GitLab sert aussi aux tickets des espaces de ce serveur. Une valeur enregistrée n’est jamais affichée."
            )
        }
    }
}

/// Whether the Keychain has a secret, which is never read here. One that is missing can be typed, and is saved with the
/// page.
private struct SecretRow: View {
    let cloud: CloudFollowing
    let secret: CloudFollowing.Secret
    let name: String
    let prompt: String
    @Binding var typed: String
    /// Nil until the Keychain has answered.
    @State private var isKept: Bool?
    @State private var problem: String?
    @State private var isWorking = false

    private struct Place: Equatable {
        let secret: CloudFollowing.Secret
        let edition: Int
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.CloudSettings.lockGap) {
            Image(systemName: isKept == true ? "lock" : "lock.open")
                .font(.system(size: Theme.CloudSettings.lock, weight: .medium))
                .frame(width: Theme.CloudSettings.lock, height: Theme.CloudSettings.secret)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.CloudSettings.labelGap) {
                HStack(spacing: Theme.Space.x2) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: name)
                            .font(Typeface.text(Theme.TextSize.body, .semibold))
                            .truncationMode(.middle)
                            .help(name)
                        Text(isKept.map { $0 ? "Dans le Trousseau" : "Absent" } ?? "…")
                            .font(Typeface.text(Theme.TextSize.label))
                            .foregroundStyle(Theme.muted)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if isKept == true {
                        Button("Retirer") { remove() }
                            .buttonStyle(CardButtonStyle())
                            .accessibilityLabel("Retirer : \(name)")
                    }
                }
                .frame(height: Theme.CloudSettings.secret)
                if isKept == false {
                    SettingsInput(
                        name: name, text: $typed, prompt: prompt, height: Theme.CloudSettings.statusField,
                        isSecret: true)
                }
                if let problem {
                    Text(verbatim: problem)
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(isWorking)
        .task(id: Place(secret: secret, edition: cloud.edition)) {
            let isKept = await cloud.has(secret)
            if !Task.isCancelled { self.isKept = isKept }
        }
    }

    private func remove() {
        (isWorking, problem) = (true, nil)
        Task {
            defer { isWorking = false }
            do { try await cloud.remove(secret) } catch {
                problem = (error as? GitLabProblem)?.keychainWords ?? error.localizedDescription
            }
        }
    }
}

// MARK: What the cards are made of

private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(Theme.CloudSettings.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.CloudSettings.cardFill, in: shape)
            .overlay { shape.strokeBorder(Theme.CloudSettings.cardEdge) }
            // VoiceOver reads one card after the other, not across the two columns.
            .accessibilityElement(children: .contain)
    }
}

private struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Typeface.text(Theme.TextSize.label))
            .lineSpacing(Theme.CloudSettings.lineSpacing)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Theme.CloudSettings.captionTop)
    }
}

/// A field under its name.
private struct SettingsField: View {
    let name: String
    @Binding var text: String
    let prompt: String

    init(_ name: String, text: Binding<String>, prompt: String) {
        (self.name, _text, self.prompt) = (name, text, prompt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.CloudSettings.labelGap) {
            Text(name)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.rowText)
                .lineLimit(1)
                .frame(height: Theme.CloudSettings.label)
                .accessibilityHidden(true)
            SettingsInput(name: name, text: $text, prompt: prompt)
        }
    }
}

private struct SettingsInput: View {
    /// For VoiceOver.
    let name: String
    @Binding var text: String
    let prompt: String
    var height = Theme.CloudSettings.field
    var isCode = false
    var isSecret = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button)
        Group {
            if isSecret {
                SecureField(name, text: $text, prompt: placeholder)
            } else {
                TextField(name, text: $text, prompt: placeholder)
            }
        }
        .labelsHidden()
        .accessibilityLabel(name)
        .textFieldStyle(.plain)
        .font(isCode ? Typeface.code(Theme.TextSize.label) : Typeface.text(Theme.TextSize.body))
        .focused($isFocused)
        .padding(.horizontal, Theme.CloudSettings.fieldInset)
        .frame(height: height)
        .background(Theme.CloudSettings.fieldFill, in: shape)
        .overlay { shape.strokeBorder(isFocused ? Theme.accent : Theme.CloudSettings.fieldEdge) }
        .contentShape(shape)
        .onTapGesture { isFocused = true }
    }

    private var placeholder: Text { Text(prompt).foregroundStyle(Theme.idle) }
}

/// A box in the colors of the theme: that of macOS has the ones of the system.
private struct SettingsBox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Page.boxRadius)
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: Theme.Page.markerGap) {
                shape.fill(configuration.isOn ? Theme.accent : Theme.CloudSettings.fieldFill)
                    .overlay { if !configuration.isOn { shape.strokeBorder(Theme.idle) } }
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: Theme.TextSize.secondary, weight: .bold))
                                .foregroundStyle(Theme.surface)
                        }
                    }
                    .frame(width: Theme.Page.box, height: Theme.Page.box)
                configuration.label
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}

/// The file was changed by hand and says nothing that can be read. Nothing is written over it.
private struct UnreadableSettings: View {
    let cloud: CloudFollowing

    var body: some View {
        WelcomeCard(
            title: "Réglages illisibles",
            text:
                "Le fichier des agents cloud contient une erreur. Pavonis ne l’a pas changé. Corrige-le, ou retire-le "
                + "pour repartir de zéro."
        ) {
            HStack(spacing: Theme.Card.spacing) {
                if let file = cloud.file {
                    Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        .buttonStyle(CardButtonStyle())
                }
                Button("Relire") { cloud.reload() }.buttonStyle(CardButtonStyle(isMain: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: The sidebar and the title bar

/// In place of the sidebar: the repositories, and a new one.
struct CloudRepositories: View {
    let model: AppModel

    private var editor: CloudSettingsEditor { model.cloudSettings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Row.spacing) {
                Text("Dépôts")
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, Theme.Tickets.viewsTitleX)
                    .padding(.bottom, Theme.Row.spacing)
                    .accessibilityAddTraits(.isHeader)
                ForEach(editor.repositories, id: \.self) { repository in
                    let row = CloudSettingsEditor.Row.repository(repository)
                    let settings = editor.settings(of: row)
                    RepositoryRow(
                        title: repository.project, icon: "folder", help: "\(repository.host)/\(repository.project)",
                        services: [
                            settings?.labels == nil ? nil : .gitLab, settings?.cursor == nil ? nil : .cursor,
                        ].compactMap(\.self),
                        isSelected: editor.chosen == row
                    ) { editor.choose(row) }
                }
                RepositoryRow(
                    title: "Ajouter un dépôt", icon: "plus", help: "Ajouter un dépôt", services: [],
                    isSelected: editor.chosen == .new
                ) { editor.choose(.new) }
                Theme.border.frame(height: Theme.Bar.line).padding(.top, Theme.CloudSettings.lineTop)
                Text(
                    "Le mode local reste disponible. Pour le cloud, active GitLab si le bot du projet lance l’agent, ou l’API "
                        + "directe si tu utilises ta propre clé."
                )
                .font(Typeface.text(Theme.TextSize.label))
                .lineSpacing(Theme.CloudSettings.lineSpacing)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Tickets.viewsTitleX)
                .padding(.top, Theme.CloudSettings.noteTop)
            }
            .padding(.horizontal, Theme.Row.margin)
            .padding(.top, Theme.CloudSettings.listTop)
            .padding(.bottom, Theme.Row.margin)
        }
        .scrollBounceBehavior(.basedOnSize)
        // A scroll view that touches the title bar would leave its height twice.
        .padding(.top, Theme.Bar.line)
        .disabled(editor.isSaving || model.cloud.hasUnreadableSettings)
    }
}

private struct RepositoryRow: View {
    let title: String
    let icon: String
    let help: String
    let services: [CloudService]
    let isSelected: Bool
    let choose: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: Theme.Tickets.viewIcon, weight: .medium))
                    .frame(width: Theme.Row.terminalIcon)
                    .padding(.leading, Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
                Text(verbatim: title)
                    .font(Typeface.text(Theme.TextSize.body))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, Theme.Row.terminalTextX - Theme.Row.iconCentre - Theme.Row.terminalIcon / 2)
                Spacer(minLength: Theme.Space.x2)
                HStack(spacing: Theme.Space.x2) {
                    ForEach(services, id: \.self) { CloudServiceIcon(service: $0) }
                }
                .padding(.trailing, Theme.Row.shortcutTrailing)
            }
            .foregroundStyle(isSelected ? Theme.text : Theme.rowText)
            .frame(height: Theme.Row.terminalHeight)
            .background { RowBackground(isSelected: isSelected, isHovered: isHovered) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(([title] + services.map(\.words)).joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// « Réglages › Agents cloud », in place of the title of the session.
struct CloudSettingsTitle: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: "gearshape")
                .font(.system(size: Theme.iconSize, weight: .medium))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            Text("Réglages").font(Typeface.text(Theme.TextSize.body, .semibold)).foregroundStyle(Theme.text)
            Image(systemName: "chevron.right")
                .font(.system(size: Theme.TextSize.secondary, weight: .medium))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            Text("Agents cloud").font(Typeface.text(Theme.TextSize.body)).foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
        .accessibilityElement(children: .combine)
    }
}
