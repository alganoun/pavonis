import Files
import Git
import SwiftUI

/// The files of the folder of a session: the file that is chosen, and on its right the tree.
struct FilesScreen: View {
    let model: AppModel
    let browser: FileBrowser
    let item: SessionItem
    let selector: SpaceSelector
    let copy: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let problem = browser.rootProblem, problem != .empty {
                    FileMessage(text: problem == .gone ? FilesTexts.folderIsGone : FilesTexts.folderNotAllowed)
                } else {
                    file
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            FileExplorer(model: model, browser: browser, selector: selector, copy: copy)
        }
        // Under the line that is drawn over the top.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        // The root can be another one when a shell leaves its repository.
        .task(id: item.path) {
            let model = model
            await browser.follow(folder: item.path) { await model.gitEnvironment() }
        }
    }

    private var file: some View {
        VStack(spacing: 0) {
            BranchBar(branch: model.branch, folder: browser.root, language: browser.content.document?.language)
            if let path = browser.content.path {
                PathBar(path: path, document: browser.content.document, copy: copy).id(path)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if let document = browser.content.document { FileFooter(file: document.file) }
        }
    }

    @ViewBuilder private var content: some View {
        switch browser.content {
        case .none: FileMessage(text: FilesTexts.chooseInExplorer)
        case .reading: Color.clear
        case .text(let document):
            CodeView(
                document: document, place: browser.textPlace, keep: { browser.textPlace = $0 }, copy: copy,
                leave: { _ = model.toggleFiles() })
        case .problem(_, let problem): FileMessage(text: problem.words)
        }
    }
}

extension Int {
    /// "14 Mo" or "14 MB".
    var formattedFileSize: String {
        Int64(self).formatted(.byteCount(style: .file).locale(AppLanguage.current.locale))
    }
}

struct FileMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            .padding(Theme.Space.x6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The branch, or the folder without git, and the language of the file.
private struct BranchBar: View {
    let branch: String?
    let folder: String?
    let language: String?

    var body: some View {
        let shown = branch ?? (folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "")
        let icon = Theme.Bar.branchIcon
        HStack(spacing: 0) {
            Group {
                if branch != nil {
                    BranchShape().stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        .frame(width: icon, height: icon)
                } else {
                    Image(systemName: "folder").font(.system(size: Theme.Files.icon))
                }
            }
            .frame(width: icon)
            .padding(.leading, Theme.Files.branchCentre - icon / 2)
            .accessibilityHidden(true)
            Text(verbatim: shown)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, Theme.Files.branchX - Theme.Files.branchCentre - icon / 2)
                .help(shown)
                .accessibilityLabel(branch == nil ? FilesTexts.folder(shown) : SessionBarTexts.branch(shown))
            Spacer(minLength: Theme.Space.x2)
            if let language {
                Text(language)
                    .font(Typeface.text(Theme.TextSize.secondary))
                    .foregroundStyle(Theme.rowText)
                    .padding(.horizontal, Theme.Files.chipInset)
                    .frame(height: Theme.Files.chipHeight)
                    .background(Theme.raised, in: .rect(cornerRadius: Theme.Files.chipRadius))
                    .overlay { RoundedRectangle(cornerRadius: Theme.Files.chipRadius).strokeBorder(Theme.border) }
                    .fixedSize()
                    .accessibilityLabel(FilesTexts.codeLanguage(language))
            }
        }
        .font(Typeface.code(Theme.TextSize.body))
        .foregroundStyle(Theme.muted)
        .padding(.trailing, Theme.Files.chipTrailing)
        .frame(height: Theme.Files.branchBar)
    }
}

/// The path of the file on screen, and the button that copies its text.
private struct PathBar: View {
    let path: String
    let document: TextDocument?
    let copy: (String) -> Void
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        let icon = Theme.Files.icon
        let button = Theme.Space.x6
        let isPartial = document?.file.isWhole == false
        let text = document?.copyable
        let help = isPartial ? FilesTexts.tooLongToCopy : FilesTexts.copyText
        HStack(spacing: 0) {
            Image(systemName: "doc")
                .font(.system(size: icon))
                .foregroundStyle(Theme.muted)
                .frame(width: icon)
                .padding(.leading, Theme.Files.pathCentre - icon / 2)
                .accessibilityHidden(true)
            Text(verbatim: path)
                .font(Typeface.code(Theme.TextSize.body))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.leading, Theme.Files.pathX - Theme.Files.pathCentre - icon / 2)
                .help(path)
            Spacer(minLength: Theme.Space.x2)
            Button {
                guard let text else { return }
                copy(text)
                copies += 1
                isCopied = true
            } label: {
                Image(systemName: isCopied ? "checkmark" : "square.on.square")
                    .font(.system(size: icon, weight: .medium))
                    .frame(width: button, height: button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(text == nil)
            .help(help)
            .accessibilityLabel(isCopied ? FilesTexts.textCopied : FilesTexts.copyText)
        }
        .foregroundStyle(Theme.text)
        .padding(.trailing, Theme.Files.copyCentre - button / 2)
        .frame(height: Theme.Files.pathBar)
        .background(Theme.rail)
        .task(id: copies) {
            guard isCopied, (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            isCopied = false
        }
    }
}

/// When the file was last written, and how it is written.
private struct FileFooter: View {
    let file: TextFile

    private var told: String {
        guard file.isWhole else {
            return FilesTexts.startOfFile(
                read: file.text.utf8.count.formattedFileSize, of: file.size.formattedFileSize)
        }
        let isToday = Calendar.current.isDateInToday(file.modifiedAt)
        let when = file.modifiedAt.dayAndTime
        return isToday ? FilesTexts.modifiedToday(at: when) : FilesTexts.modified(on: when)
    }

    private var lineEnding: String? {
        file.lineEnding.map {
            switch $0 {
            case .lf: "LF"
            case .crlf: "CRLF"
            case .cr: "CR"
            case .mixed: FilesTexts.mixedLineEndings
            }
        }
    }

    private var encoding: String {
        switch file.encoding {
        case .utf8: "UTF-8"
        case .utf16: "UTF-16"
        case .latin1: "Latin-1"
        }
    }

    var body: some View {
        let icon = Theme.Files.icon
        HStack(spacing: 0) {
            Image(systemName: file.isWhole ? "checkmark" : "scissors")
                .font(.system(size: icon, weight: .medium))
                .frame(width: icon)
                .padding(.leading, Theme.Files.checkCentre - icon / 2)
                .accessibilityHidden(true)
            Text(told)
                .lineLimit(1)
                .padding(.leading, Theme.Files.footerX - Theme.Files.checkCentre - icon / 2)
            Spacer(minLength: Theme.Space.x2)
            HStack(spacing: Theme.Files.footerGap) {
                if let lineEnding { Text(lineEnding) }
                Text(encoding)
            }
            .font(Typeface.code(Theme.TextSize.label))
            .fixedSize()
        }
        .foregroundStyle(Theme.muted)
        .padding(.trailing, Theme.Files.footerTrailing)
        .frame(height: Theme.Files.footer)
    }
}

/// In the title bar: the file and what the session is on.
struct FilesTitle: View {
    let item: SessionItem
    let model: AppModel
    let width: CGFloat

    var body: some View {
        let path = model.files(of: item.address).content.path
        let name = path.map { ($0 as NSString).lastPathComponent } ?? SidebarTexts.files
        HStack(spacing: Theme.Bar.titleGap) {
            Image(systemName: path == nil ? "folder" : "doc").foregroundStyle(Theme.muted).accessibilityHidden(true)
            Text(verbatim: name)
                .font(Typeface.text(Theme.TextSize.body, .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(path ?? name)
            Text("/").foregroundStyle(Theme.muted).layoutPriority(1).accessibilityHidden(true)
            Group {
                if let row = model.ticket(of: item.address) {
                    Text(verbatim: "#\(row.issue.iid)").font(Typeface.code(Theme.TextSize.body)).layoutPriority(1)
                } else {
                    Text(verbatim: item.title).lineLimit(1)
                }
            }
            .foregroundStyle(Theme.muted)
        }
        .font(Typeface.text(Theme.TextSize.body))
        .foregroundStyle(Theme.text)
        .frame(maxWidth: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Theme.Bar.titleInset)
    }
}
