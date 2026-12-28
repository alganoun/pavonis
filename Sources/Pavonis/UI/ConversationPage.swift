import AgentConversation
import Files
import SwiftUI

/// A session of an agent as what was said and done in it, over its terminal. It is answered and written to here too.
struct ConversationPage: View {
    let model: AppModel
    let item: SessionItem
    let feed: ConversationFeed
    /// False while something else in the window has the keyboard, such as the space selector.
    let takesKeys: Bool
    let openPage: (URL) -> Void
    /// The top of the files of the session, once found.
    @State private var root: String?

    var body: some View {
        let conversation = feed.state.conversation
        Group {
            if let problem = feed.state.problem {
                WelcomeCard(title: "Conversation illisible ici", text: problem.words(for: name)) {
                    Button {
                        _ = model.toggleConversation()
                    } label: {
                        Label("Voir le terminal", systemImage: "apple.terminal")
                    }
                    .buttonStyle(CardButtonStyle(isMain: true))
                    .keyboardShortcut(takesKeys ? .cancelAction : nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    ConversationColumn(model: model, item: item, feed: feed, root: root, takesKeys: takesKeys)
                    if item.takesMessages { MessageField(model: model, item: item, takesKeys: takesKeys) }
                }
            }
        }
        // Each conversation from its end, with its rows closed.
        .id(conversation?.id)
        // Under the line. A scroll view that touches the title bar would draw its text behind the title.
        .padding(.top, Theme.Bar.line)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Bar.line) }
        .environment(\.openURL, OpenURLAction { follow($0) })
        .task { await feed.follow() }
        .task(id: item.path) { root = await FileDisk.place(of: item.path).root }
    }

    private var name: String { AgentProgram(feed.program).name }

    private func follow(_ url: URL) -> OpenURLAction.Result {
        switch ConversationLink(url, root: root) {
        case .web(let address): openPage(address)
        case .file(let path): if let root { model.showFile(path, root: root) }
        case nil: break
        }
        return .handled
    }
}

private struct ConversationColumn: View {
    let model: AppModel
    let item: SessionItem
    let feed: ConversationFeed
    let root: String?
    let takesKeys: Bool
    private var conversation: Conversation? { feed.state.conversation }
    @State private var drawn = Theme.Conversation.blocks
    /// The rows that are open, by their item.
    @State private var open: Set<Int> = []

    var body: some View {
        PageColumn(
            top: Theme.Conversation.top, margin: Theme.Conversation.margin, takesKeys: takesKeys, leavesList: true,
            followsEnd: true, back: { _ = model.toggleConversation() }
        ) {
            column
        }
    }

    @ViewBuilder private var column: some View {
        let items = conversation?.items ?? []
        let blocks = ConversationBlock.all(items)
        let asks = item.status == .waiting && item.isLive
        if conversation?.beganBefore == true {
            note("Cette conversation a commencé avant son journal. Le début est dans le terminal.")
                .padding(.bottom, Theme.Conversation.blockGap)
        }
        if feed.state.isRead, items.isEmpty, !asks { note("Rien n’a encore été dit.") }
        if blocks.count > drawn {
            EarlierButton { drawn += Theme.Conversation.blocks }
                .frame(maxWidth: .infinity)
                .padding(.bottom, Theme.Conversation.blockGap)
        }
        let shown = Array(blocks.suffix(drawn))
        ForEach(Array(zip(shown, [nil] + shown.map(Optional.some))), id: \.0.id) { block, above in
            view(of: block).padding(.top, above.map { gap(above: block, under: $0) } ?? 0)
        }
        if asks {
            Group {
                if let journal = item.journal, let asked = model.conversations.pending(in: journal, feed) {
                    QuestionCard(asked: asked) {
                        model.conversations.answer(asked, in: journal, feed, $0)
                    } openTerminal: {
                        model.answer(item.address)
                    }
                    // Another question starts without the choices of this one.
                    .id(asked.question.id)
                } else {
                    RequestCard(request: conversation?.request) { model.answer(item.address) }
                }
            }
            .padding(.top, blocks.isEmpty ? 0 : Theme.Conversation.blockGap)
        } else if conversation?.isWorking != true || !item.isLive {
            actions(ConversationBlock.changedFiles(items))
        }
    }

    private func gap(above block: ConversationBlock, under other: ConversationBlock) -> CGFloat {
        if case .agent = other.content { return Theme.Conversation.textTop }
        if case .agent = block.content { return Theme.Conversation.agentTop }
        return Theme.Conversation.blockGap
    }

    @ViewBuilder private func view(of block: ConversationBlock) -> some View {
        switch block.content {
        case .prompt(let text, let images): Bubble(text: text, images: images)
        case .agent(let at): AgentLine(program: AgentProgram(feed.program), at: at)
        case .text(let message): MessageText(message: message)
        case .tools(let rows): ToolCard(rows: rows, isLive: item.isLive, open: $open)
        case .notice(let notice):
            if case .failed = notice {
                note(notice.words).foregroundStyle(Theme.error)
            } else {
                note(notice.words)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Typeface.text(Theme.TextSize.label))
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
    }

    /// What a turn that changed files leads to.
    @ViewBuilder private func actions(_ changed: [String]) -> some View {
        if let root {
            let files = changed.map(FolderEvents.realPath).filter { $0.hasPrefix(root + "/") }
            if !files.isEmpty {
                HStack(spacing: Theme.Conversation.buttonGap) {
                    ForEach(files.prefix(3), id: \.self) { file in
                        Button {
                            model.showFile(file, root: root)
                        } label: {
                            Label("Voir \((file as NSString).lastPathComponent)", systemImage: "doc")
                        }
                    }
                    if model.branches[item.path] != nil {
                        Button {
                            _ = model.toggleChanges()
                        } label: {
                            Label {
                                Text("Examiner le diff")
                            } icon: {
                                ChangesIcon()
                            }
                        }
                    }
                }
                .buttonStyle(CardButtonStyle())
                .padding(.top, Theme.Conversation.blockGap)
            }
        }
    }
}

/// Draws more of what came before, and leaves what is read where it is.
private struct EarlierButton: View {
    let more: () -> Void
    @Environment(PageScroll.self) private var scroll

    var body: some View {
        Button("Afficher ce qui précède") {
            scroll.addAbove()
            more()
        }
        .buttonStyle(CardButtonStyle())
    }
}

/// A message of the user.
private struct Bubble: View {
    let text: String
    let images: Int

    var body: some View {
        AtTheRight(share: Theme.Conversation.bubbleShare) {
            VStack(alignment: .trailing, spacing: Theme.Conversation.imagesTop) {
                Text(verbatim: text)
                    .font(Typeface.text(Theme.Page.text))
                    .lineSpacing(Theme.Page.lineSpacing)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if images > 0 {
                    Text(verbatim: "\(images) image\(images > 1 ? "s" : "")")
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, Theme.Conversation.bubbleSides)
            .padding(.vertical, Theme.Conversation.bubbleEnds)
            .background(
                Theme.Conversation.bubble,
                in: UnevenRoundedRectangle(
                    topLeadingRadius: Theme.Conversation.bubbleRadius,
                    bottomLeadingRadius: Theme.Conversation.bubbleRadius,
                    bottomTrailingRadius: Theme.Conversation.bubbleCorner,
                    topTrailingRadius: Theme.Conversation.bubbleRadius))
        }
    }
}

/// Its view at the right, as wide as it likes up to a share of the room.
private struct AtTheRight: Layout {
    let share: CGFloat

    private func size(_ subviews: Subviews, in width: CGFloat?) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: width.map { $0 * share }, height: nil)) ?? .zero
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = size(subviews, in: proposal.width)
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = size(subviews, in: bounds.width)
        subviews.first?.place(
            at: CGPoint(x: bounds.maxX, y: bounds.minY), anchor: .topTrailing, proposal: ProposedViewSize(size))
    }
}

private struct AgentLine: View {
    let program: AgentProgram
    let at: Date

    var body: some View {
        HStack(spacing: 0) {
            AgentLogo(program: program, isSelected: false)
                .padding(.trailing, Theme.Conversation.nameGap)
            Text(verbatim: program.name)
                .font(Typeface.text(Theme.TextSize.body, .semibold))
                .padding(.trailing, Theme.Conversation.timeGap)
            Text(verbatim: at.clockTime)
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
        }
        .frame(height: Theme.Conversation.agentLine)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct MessageText: View {
    let message: Conversation.Message
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Conversation.textTop) {
            MarkdownView(text: message.text, page: ConversationLink.project)
            if message.hasGap {
                Text("Il manque une partie de ce message : elle est dans le terminal.")
                    .font(Typeface.text(Theme.TextSize.label))
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

private struct ToolCard: View {
    let rows: [ConversationBlock.Row]
    /// Nothing runs in a session that has ended.
    let isLive: Bool
    @Binding var open: Set<Int>

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Conversation.cardRadius)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                self.row(!isLive && row.tool.state == .running ? row.tool.with(.stopped) : row.tool, id: row.id)
            }
        }
        .padding(.vertical, Theme.Conversation.cardEnds)
        .background(Theme.raised, in: shape)
        .overlay { shape.strokeBorder(Theme.border) }
    }

    @ViewBuilder private func row(_ tool: Conversation.Tool, id: Int) -> some View {
        let detail = tool.detail
        Button {
            if detail != nil { open.formSymmetricDifference([id]) }
        } label: {
            HStack(spacing: 0) {
                ToolMark(state: tool.state)
                    .frame(width: Theme.Conversation.mark)
                    .padding(.leading, Theme.Conversation.markCentre - Theme.Conversation.mark / 2)
                Text(verbatim: tool.call.title)
                    .font(Typeface.text(Theme.Conversation.rowText))
                    .padding(
                        .leading,
                        Theme.Conversation.titleX - Theme.Conversation.markCentre - Theme.Conversation.mark / 2)
                Spacer(minLength: Theme.Space.x3)
                if let side = tool.side {
                    Text(verbatim: side)
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                }
            }
            .lineLimit(1)
            .padding(.trailing, Theme.Conversation.sideTrailing)
            .frame(height: Theme.Conversation.row)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(tool.call.title)
        .accessibilityLabel([tool.call.title, tool.side].compactMap(\.self).joined(separator: ", "))
        if let detail, open.contains(id) {
            Detail(text: detail.text, isCut: detail.isCut)
                .padding(.leading, Theme.Conversation.titleX)
                .padding(.trailing, Theme.Conversation.sideTrailing)
                .padding(.bottom, Theme.Conversation.detailBottom)
        }
    }
}

private struct ToolMark: View {
    let state: Conversation.Tool.State

    var body: some View {
        switch state {
        case .running: Spinner()
        case .done: symbol("checkmark", Theme.working)
        case .failed, .denied: symbol("xmark", Theme.error)
        case .stopped:
            RoundedRectangle(cornerRadius: Theme.Conversation.stoppedRadius).fill(Theme.idle)
                .frame(width: Theme.Conversation.stopped, height: Theme.Conversation.stopped)
                .accessibilityHidden(true)
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: Theme.iconSize, weight: .medium))
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

/// A turning arc, still when the user reduces motion.
private struct Spinner: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isTurned = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(Theme.working, style: StrokeStyle(lineWidth: Theme.Conversation.spinnerLine, lineCap: .round))
            .frame(width: Theme.Conversation.spinner, height: Theme.Conversation.spinner)
            .rotationEffect(.degrees(isTurned ? 270 : -90))
            .animation(isStill ? nil : .linear(duration: 1).repeatForever(autoreverses: false), value: isTurned)
            .onAppear { isTurned = !isStill }
            .accessibilityHidden(true)
    }
}

/// What a tool said, or what a permission is asked for, as it was written.
struct Detail: View {
    let text: String
    var isCut = false

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
        let isLong = lines > Theme.Conversation.detailLines
        VStack(alignment: .leading, spacing: Theme.Space.x1) {
            ScrollView(isLong ? [.horizontal, .vertical] : .horizontal) {
                Text(verbatim: text)
                    .font(Typeface.code(Theme.TextSize.label))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(Theme.Conversation.detailInset)
            }
            .defaultScrollAnchor(.topLeading)
            .frame(
                height: isLong ? CGFloat(Theme.Conversation.detailLines) * Theme.Conversation.detailLine : nil
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.Radius.button))
            if isCut {
                Text("coupé").font(Typeface.text(Theme.TextSize.secondary)).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// What the agent waits for, when only its terminal can answer.
private struct RequestCard: View {
    /// Nil when the journal does not say what it is.
    let request: Conversation.Request?
    let answer: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Conversation.requestGap) {
            if let request {
                content(request.call)
                if let agent = request.agentType {
                    Text("Demandé par un sous-agent (\(agent)).")
                        .font(Typeface.text(Theme.TextSize.label))
                        .foregroundStyle(Theme.muted)
                }
            } else {
                Text("Sa question est dans son terminal.")
            }
            TerminalAnswerButton(isMain: true, action: answer)
        }
        .waitingCard()
    }

    @ViewBuilder private func content(_ call: ToolCall) -> some View {
        switch call.action {
        case .ask(let questions):
            ForEach(questions.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: Theme.Conversation.optionGap) {
                    Text(verbatim: questions[index].text).fontWeight(.semibold)
                    ForEach(questions[index].options.indices, id: \.self) { option in
                        let choice = questions[index].options[option]
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x2) {
                            Text(verbatim: "•").foregroundStyle(Theme.muted).accessibilityHidden(true)
                            Text(verbatim: choice.label)
                            if let description = choice.description {
                                Text(verbatim: description).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        case .plan(let plan):
            Text("Approuver ce plan ?").fontWeight(.semibold)
            Detail(text: plan)
        default:
            Text(verbatim: call.permission).fontWeight(.semibold)
            if case .run(let command, _) = call.action { Detail(text: command) }
        }
    }
}
