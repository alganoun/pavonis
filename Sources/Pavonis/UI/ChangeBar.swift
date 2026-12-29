import GitLab
import SwiftUI

/// A change of a ticket in words.
struct ChangeWords {
    let rules: LabelRules

    /// One line for each thing that `differences` changes from `old` to `new`.
    func lines(_ differences: [TicketDifference], from old: Issue, to new: Issue) -> [String] {
        let status = { (issue: Issue) in
            rules.status(of: issue).map { LabelMeaning.status($0).title } ?? TicketGroup.contradictory.title
        }
        let (before, after) = (status(old), status(new))
        var lines = before == after ? [] : [TicketChangeTexts.status(from: before, to: after)]
        // Said by the line of the status.
        let isShown = { (label: String) in
            if before != after, case .status = rules.meanings[label] { false } else { true }
        }
        for difference in differences {
            switch difference {
            case .state: break
            case .labels(let added, let removed):
                lines += added.filter(isShown).map { "+ \($0)" } + removed.filter(isShown).map { "− \($0)" }
            case .assignees(let from, let to):
                lines.append(TicketChangeTexts.assignee(from: names(from), to: names(to)))
            case .description(let removed, let added): lines += description(removed: removed, added: added)
            case .title(_, let to): lines.append(TicketChangeTexts.title(to))
            case .milestone(let from, let to): lines.append(TicketChangeTexts.milestone(from: goal(from), to: goal(to)))
            case .epic(let from, let to): lines.append(TicketChangeTexts.epic(from: goal(from), to: goal(to)))
            case .dueDate(let from, let to): lines.append(TicketChangeTexts.dueDate(from: day(from), to: day(to)))
            }
        }
        return lines
    }

    private func names(_ people: [Person]) -> String {
        people.isEmpty ? GitLabTexts.nobody : people.map(\.name).joined(separator: ", ")
    }

    private func goal(_ title: String?) -> String { title ?? TicketChangeTexts.noGoal }

    private func day(_ text: String?) -> String { text?.writtenDay(.abbreviated) ?? TicketChangeTexts.noDate }

    /// The boxes when only boxes were ticked, else the fact that the text changed.
    private func description(removed: [String], added: [String]) -> [String] {
        let box = { (line: String) -> (isDone: Bool, text: String)? in
            line.wholeMatch(of: /[\s>]*(?:[-*+]|[0-9]+[.)])\s+\[([ xX])\]\s+(.*)/).map {
                ($0.1 != " ", String($0.2))
            }
        }
        let (before, after) = (removed.compactMap(box), added.compactMap(box))
        guard !added.isEmpty, after.count == added.count, before.count == removed.count,
            before.map(\.text).sorted() == after.map(\.text).sorted()
        else { return [TicketChangeTexts.descriptionChanged] }
        return after.map { "\($0.isDone ? "☑" : "☐") \($0.text)" }
    }
}

/// The change that the user prepared, at the bottom of the tickets page, until it is sent or taken away. Its texts
/// have a number of lines at most: macOS measures the least height of the window at almost no width.
struct ChangeBar: View {
    let change: PendingChange
    let rules: LabelRules
    /// False while something else takes ⌘↩, such as the comment being typed.
    let takesReturn: Bool
    let send: () -> Void
    let cancel: () -> Void
    let undo: () -> Void

    private var issue: Issue { change.draft.base }
    private var words: ChangeWords { ChangeWords(rules: rules) }
    private var toSend: [String] {
        words.lines(change.draft.differences, from: change.draft.base, to: change.draft.wanted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x2) {
            HStack(spacing: Theme.Space.x2) {
                Text(verbatim: title)
                    .font(Typeface.text(Theme.TextSize.body, .semibold))
                    .foregroundStyle(isWarning ? Theme.waiting : Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: Theme.Space.x2)
                HStack(spacing: Theme.Space.x2) { buttons }
                    .buttonStyle(CardButtonStyle())
                    .fixedSize()
            }
            details
        }
        .font(Typeface.text(Theme.TextSize.body))
        .padding(.horizontal, Theme.Change.inset)
        .padding(.vertical, Theme.Change.padding)
        .background(Theme.raised)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(TicketChangeTexts.change(ofTicket: issue.iid))
    }

    private var isWarning: Bool { if case .changed = change.step { true } else { false } }

    private var title: String {
        switch change.step {
        case .ready, .running, .failed: "#\(issue.iid) · \(issue.title)"
        case .changed: TicketChangeTexts.changedInGitLab(issue.iid)
        case .sent: TicketChangeTexts.sent(issue.iid)
        }
    }

    @ViewBuilder private var details: some View {
        switch change.step {
        case .ready, .running: lines(toSend)
        case .failed(let problem):
            note(problem.writeMessage, Theme.error)
            lines(toSend)
        case .changed(let meanwhile):
            lines(
                words.lines(
                    TicketDifference.between(meanwhile.seen, issue), from: meanwhile.seen, to: issue))
            if meanwhile.dropsText {
                note(TicketChangeTexts.droppedBoxes, Theme.waiting)
            }
            if change.draft.isEmpty {
                note(TicketChangeTexts.nothingToSend, Theme.muted)
            } else {
                note(TicketChangeTexts.toSend, Theme.muted)
                lines(toSend)
            }
        case .sent(let receipt):
            if !receipt.missing.isEmpty {
                note(TicketChangeTexts.notTaken, Theme.waiting)
                lines(words.lines(receipt.missing, from: change.draft.base, to: change.draft.wanted))
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        switch change.step {
        case .ready, .failed:
            Button(CommonTexts.cancel, action: cancel)
            Button(change.step == .ready ? GitLabTexts.send : CommonTexts.tryAgain, action: send)
                .buttonStyle(CardButtonStyle(isMain: true))
                // Trying again after a failure is chosen with the mouse, once its reason is read.
                .keyboardShortcut(takesReturn && change.step == .ready ? .init(.return, modifiers: .command) : nil)
                .help(change.step == .ready ? TicketChangeTexts.sendWithShortcut : CommonTexts.tryAgain)
        case .running:
            ProgressView().controlSize(.small)
            Text(GitLabTexts.sending).foregroundStyle(Theme.muted)
        case .changed:
            Button(CommonTexts.cancel, action: cancel)
            if !change.draft.isEmpty {
                Button(TicketChangeTexts.sendAnyway, action: send).buttonStyle(CardButtonStyle(isMain: true))
            }
        case .sent(let receipt):
            if !receipt.undo.isEmpty { Button(GitLabTexts.undo, action: undo) }
            Button(action: cancel) {
                Image(systemName: "xmark")
            }
            .help(CommonTexts.close)
            .accessibilityLabel(CommonTexts.close)
        }
    }

    /// A few lines side by side, and how many more there are.
    private func lines(_ all: [String]) -> some View {
        let shown = all.prefix(Theme.Change.lines)
        return Wrapping(spacing: Theme.Space.x4) {
            ForEach(shown.indices, id: \.self) { Text(verbatim: shown[$0]).lineLimit(1).help(shown[$0]) }
            if all.count > shown.count {
                Text(verbatim: TicketChangeTexts.more(all.count - shown.count)).foregroundStyle(Theme.muted)
            }
        }
    }

    private func note(_ text: String, _ color: Color) -> some View {
        Text(text).foregroundStyle(color).lineLimit(2).help(text).textSelection(.enabled)
    }
}
