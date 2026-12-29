import AppKit
import GitLab
import SwiftUI

/// Reads the files of the project of a space, for the images of a description or a comment. Two that read the same
/// project are equal, so that a new one does not draw the text again.
struct UploadReader: Equatable {
    let tickets: SpaceTickets
    let space: String

    static func == (one: Self, other: Self) -> Bool { one.tickets === other.tickets && one.space == other.space }

    @MainActor
    func read(_ upload: Markdown.Upload) async throws -> Data { try await tickets.image(upload, in: space) }
}

extension EnvironmentValues {
    /// Nil where there is no project to read from.
    @Entry var uploads: UploadReader?
    @Entry var markdownStyle = MarkdownStyle.page
    /// Nil where the boxes cannot be ticked: in a comment, beside a terminal, and while writing is off.
    @Entry var boxTick: BoxTick?
}

/// The size of the text of a description or a comment, and what is added between its lines.
struct MarkdownStyle {
    let size: CGFloat
    let lineSpacing: CGFloat

    static let page = MarkdownStyle(size: Theme.Page.text, lineSpacing: Theme.Page.lineSpacing)
    /// Beside a terminal.
    static let panel = MarkdownStyle(size: Theme.TextSize.body, lineSpacing: Theme.Panel.lineSpacing)
}

/// A description or a comment. Its text can be selected, and its links go through `openURL`.
struct MarkdownView: View {
    let text: String
    /// The web address of the project.
    let page: URL

    var body: some View { Blocks(blocks: Markdown(text, page: page).blocks).tint(Theme.done) }
}

private struct Blocks: View {
    let blocks: [Markdown.Block]
    var spacing = Theme.Page.blockGap

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(blocks.indices, id: \.self) { index in
                BlockView(block: blocks[index], isFirst: index == 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BlockView: View {
    let block: Markdown.Block
    let isFirst: Bool

    var body: some View {
        switch block {
        case .heading(let level, let text):
            MarkdownText(
                text: text, size: level == 1 ? Theme.Page.heading : level == 2 ? Theme.TextSize.card : nil,
                weight: .semibold
            )
            .padding(.top, isFirst ? 0 : Theme.Page.headingTop)
            .padding(.bottom, -Theme.Space.x1)
            .accessibilityAddTraits(.isHeader)
        case .text(let text): MarkdownText(text: text)
        case .image(let image):
            switch image.source {
            case .upload(let upload): UploadImage(upload: upload, alt: image.alt).id(upload)
            case .web(let url): WebImage(url: url, alt: image.alt)
            }
        case .code(let code, _): CodeBlock(code: code)
        case .quote(let blocks):
            Blocks(blocks: blocks)
                .foregroundStyle(Theme.muted)
                .padding(.leading, Theme.Page.quoteBar + Theme.Page.quoteGap)
                .overlay(alignment: .leading) { Theme.border.frame(width: Theme.Page.quoteBar) }
        case .list(let items):
            VStack(alignment: .leading, spacing: Theme.Page.itemGap) {
                ForEach(items.indices, id: \.self) { ItemView(item: items[$0]) }
            }
        case .table(let table): TableView(table: table)
        case .rule: Theme.border.frame(height: Theme.Bar.line)
        }
    }
}

/// Text with the fonts of Pavonis, with room between its lines.
private struct MarkdownText: View {
    let text: AttributedString
    /// Nil for the one of the text around.
    var size: CGFloat?
    var weight = Font.Weight.regular
    @Environment(\.markdownStyle) private var style

    var body: some View {
        Text(styled)
            .lineSpacing(style.lineSpacing)
            .padding(.vertical, style.lineSpacing / 2)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private var styled: AttributedString {
        var styled = text
        let size = size ?? style.size
        for run in text.runs {
            let intent = run.inlinePresentationIntent ?? []
            let weight = intent.contains(.stronglyEmphasized) ? .semibold : weight
            if intent.contains(.code) {
                styled[run.range].font = Typeface.code(size - Theme.Page.text + Theme.Page.code)
                styled[run.range].backgroundColor = Theme.hover
            } else if intent.contains(.emphasized) {
                styled[run.range].font = Typeface.italic(size, weight)
            } else {
                styled[run.range].font = Typeface.text(size, weight)
            }
            if intent.contains(.strikethrough) { styled[run.range].strikethroughStyle = .single }
            // SwiftUI would make a bold and an italic of its own of these.
            styled[run.range].inlinePresentationIntent = nil
        }
        return styled
    }
}

/// A list item: its bullet, its number or its box, which is a control only where `boxTick` says so.
private struct ItemView: View {
    let item: Markdown.Item
    @Environment(\.markdownStyle) private var style
    @Environment(\.boxTick) private var tick

    private var isDone: Bool { if case .box(true, _) = item.marker { true } else { false } }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Page.markerGap) {
            marker
                .frame(minWidth: Theme.Page.box)
                // In the middle of the first line.
                .frame(height: style.size + style.lineSpacing + 4)
            Blocks(blocks: item.blocks, spacing: Theme.Page.itemGap)
                .foregroundStyle(isDone ? Theme.muted : Theme.text)
        }
    }

    @ViewBuilder private var marker: some View {
        switch item.marker {
        case .bullet:
            Text(verbatim: "•").font(Typeface.text(style.size)).foregroundStyle(Theme.muted)
        case .number(let number):
            Text(verbatim: "\(number).").font(Typeface.text(style.size)).monospacedDigit()
                .foregroundStyle(Theme.muted)
        case .box(let isDone, let line):
            if let tick {
                Button {
                    tick.toggle(line: line)
                } label: {
                    box(isDone).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(isDone ? MarkdownTexts.uncheck : MarkdownTexts.check)
                .accessibilityLabel(isDone ? MarkdownTexts.done : MarkdownTexts.toDo)
                .accessibilityAddTraits(.isToggle)
            } else {
                box(isDone)
                    .accessibilityElement()
                    .accessibilityLabel(isDone ? MarkdownTexts.done : MarkdownTexts.toDo)
            }
        }
    }

    private func box(_ isDone: Bool) -> some View {
        RoundedRectangle(cornerRadius: Theme.Page.boxRadius)
            .strokeBorder(Theme.muted, lineWidth: Theme.Page.boxLine)
            .overlay {
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: Theme.TextSize.secondary, weight: .bold))
                        .foregroundStyle(Theme.working)
                }
            }
            .frame(width: Theme.Page.box, height: Theme.Page.box)
    }
}

/// A long line scrolls sideways, as code is read by its lines.
private struct CodeBlock: View {
    let code: String

    var body: some View {
        ScrollView(.horizontal) {
            Text(verbatim: code)
                .font(Typeface.code(Theme.Page.code))
                .textSelection(.enabled)
                .fixedSize()
                .padding(Theme.Page.codeInset)
        }
        // Else it is as tall as it likes.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

/// A wide table scrolls sideways.
private struct TableView: View {
    let table: Markdown.Table

    var body: some View {
        ScrollView(.horizontal) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(table.columns.indices, id: \.self) { column in
                        cell(table.header[column], column, weight: .semibold)
                            // The whole cell, so that the header has no hole.
                            .background(Theme.raised)
                            .gridColumnAlignment(alignment(of: column))
                    }
                }
                ForEach(table.rows.indices, id: \.self) { row in
                    Theme.border.frame(height: Theme.Bar.line).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(table.columns.indices, id: \.self) { cell(table.rows[row][$0], $0) }
                    }
                }
            }
            .clipShape(.rect(cornerRadius: Theme.Radius.button))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.button).strokeBorder(Theme.border) }
        }
    }

    private func cell(_ text: AttributedString, _ column: Int, weight: Font.Weight = .regular) -> some View {
        AtMost(width: Theme.Page.cellWidth) { MarkdownText(text: text, weight: weight) }
            .padding(.horizontal, Theme.Page.cellInset)
            .padding(.vertical, Theme.Page.cellHeight)
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment(of: column), vertical: .center))
    }

    private func alignment(of column: Int) -> HorizontalAlignment {
        switch table.columns[column] {
        case .center: .center
        case .right: .trailing
        default: .leading
        }
    }
}

/// At most `width` wide: in a view that scrolls sideways, nothing else stops a long text from taking one line.
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let offered = ProposedViewSize(width: min(proposal.width ?? width, width), height: proposal.height)
        return subviews.first?.sizeThatFits(offered) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// An image of the project, at most at its own size. One that cannot be shown says so and touches nothing else.
private struct UploadImage: View {
    let upload: Markdown.Upload
    let alt: String
    @Environment(\.uploads) private var uploads
    @State private var image: NSImage?
    @State private var hasFailed = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: image.size.width)
                    .clipShape(.rect(cornerRadius: Theme.Radius.button))
                    .accessibilityLabel(alt.isEmpty ? MarkdownTexts.image : alt)
            } else {
                VStack(spacing: Theme.Space.x2) {
                    if hasFailed {
                        Image(systemName: "photo.badge.exclamationmark")
                        Text(MarkdownTexts.unreadableImage)
                        if !alt.isEmpty { Text(verbatim: alt).lineLimit(2).textSelection(.enabled) }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .padding(Theme.Space.x3)
                .frame(maxWidth: Theme.Page.placeholder.width)
                .frame(height: Theme.Page.placeholder.height)
                .background(Theme.raised, in: .rect(cornerRadius: Theme.Radius.button))
                .accessibilityElement(children: .combine)
            }
        }
        .task {
            guard image == nil else { return }
            // Without a project to read from, it cannot come: it must not spin for ever.
            if let uploads {
                do { image = NSImage(data: try await uploads.read(upload)) } catch is CancellationError {
                    return
                } catch {}
            }
            hasFailed = image == nil
        }
    }
}

/// Not downloaded: its server would learn who reads the ticket. The user can follow the link.
private struct WebImage: View {
    let url: URL
    let alt: String
    @Environment(\.markdownStyle) private var style

    var body: some View {
        Link(destination: url) {
            Label {
                Text(verbatim: alt.isEmpty ? MarkdownTexts.image : alt).underline()
            } icon: {
                Image(systemName: "photo")
            }
            .font(Typeface.text(style.size))
        }
        .foregroundStyle(Theme.done)
        .help(url.absoluteString)
    }
}
