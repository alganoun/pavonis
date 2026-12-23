import GitLab
import SwiftUI

/// The pipeline of a merge request: how it ended, the jobs that say the most, and how many there are of each kind.
struct PipelineCard: View {
    let pipeline: Pipeline
    /// Nil when the project does not show them.
    let jobs: [Job]?
    let openPage: (URL) -> Void
    @State private var isOpen = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        let sorted = PipelineStatus.sorted(jobs ?? [])
        VStack(spacing: 0) {
            header(count: sorted.count)
            LazyVStack(spacing: 0) {
                ForEach(isOpen ? sorted[...] : sorted.prefix(Theme.Request.jobsShown)) { job in
                    line
                    JobRow(job: job, openPage: openPage)
                }
            }
            .background(Theme.surface)
            if !sorted.isEmpty {
                counts(PipelineStatus.counts(of: sorted))
            } else if jobs == nil {
                line
                Text("GitLab ne montre pas les jobs à ton compte.")
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, Theme.Request.jobIconCentre - Theme.Request.icon / 2)
                    .frame(height: Theme.Request.cardFooter)
            }
        }
        .font(Typeface.text(Theme.TextSize.body))
        .background(Theme.rail)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.border) }
    }

    private var line: some View { Theme.border.frame(height: Theme.Bar.line) }

    private func header(count: Int) -> some View {
        HStack(spacing: Theme.Page.valueGap) {
            Button {
                if pipeline.webUrl.isWebPage { openPage(pipeline.webUrl) }
            } label: {
                HStack(spacing: Theme.Page.valueGap) {
                    PipelineIcon(status: pipeline.state)
                    Text(verbatim: pipeline.state.pipelineTitle).font(Typeface.text(Theme.TextSize.body, .semibold))
                    Text(verbatim: facts)
                        .font(Typeface.text(Theme.TextSize.label))
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Ouvrir le pipeline dans GitLab")
            Spacer(minLength: 0)
            if count > Theme.Request.jobsShown {
                Button {
                    isOpen.toggle()
                } label: {
                    HStack(spacing: Theme.Page.valueGap) {
                        Text(verbatim: isOpen ? "Voir moins de jobs" : "Voir les \(count) jobs")
                        Image(systemName: "chevron.right")
                            .font(.system(size: Theme.TextSize.secondary, weight: .semibold))
                            .rotationEffect(isOpen ? .degrees(90) : .zero)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .lineLimit(1)
        .padding(.leading, Theme.Request.jobIconCentre - Theme.Request.icon / 2)
        .padding(.trailing, Theme.Request.cardTrailing)
        .frame(height: Theme.Request.cardHeader)
    }

    /// Its number, and how long it took, or since when it runs.
    private var facts: String {
        let time =
            pipeline.duration.map(\.writtenDuration)
            ?? (pipeline.state.isMoving ? pipeline.startedAt.map { "depuis \($0.dayAndTime)" } : nil)
        return ["#\(pipeline.id)", time].compactMap(\.self).joined(separator: " · ")
    }

    private func counts(_ counts: [(status: PipelineStatus, count: Int)]) -> some View {
        // As many columns as on the board, or more when there are more kinds of jobs.
        let empty = max(Theme.Request.countColumns - counts.count, 0)
        return HStack(spacing: 0) {
            ForEach(counts, id: \.status) { status, count in
                HStack(spacing: Theme.Page.valueGap) {
                    PipelineIcon(status: status)
                    Text(verbatim: "\(count)").fontWeight(.medium).monospacedDigit()
                    Text(status.title(of: count)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(Text(verbatim: "\(count) \(status.title(of: count))"))
                .accessibilityElement(children: .combine)
            }
            ForEach(0..<empty, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
        }
        .padding(.leading, Theme.Request.countLeading)
        .frame(height: Theme.Request.cardFooter)
        .overlay(alignment: .top) { line }
    }
}

/// A job. A click opens its log in GitLab.
private struct JobRow: View {
    let job: Job
    let openPage: (URL) -> Void
    @State private var isHovered = false

    var body: some View {
        let page = job.webUrl.flatMap { $0.isWebPage ? $0 : nil }
        Button {
            if let page { openPage(page) }
        } label: {
            HStack(spacing: 0) {
                PipelineIcon(status: job.state)
                Text(verbatim: job.name)
                    .font(Typeface.code(Theme.TextSize.label))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, Theme.Request.jobNameX - Theme.Request.jobIconCentre - Theme.Request.icon / 2)
                Spacer(minLength: Theme.Space.x3)
                Group {
                    Text(verbatim: job.stage)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: Theme.Request.stageWidth, alignment: .leading)
                    Text(verbatim: job.duration.map(\.writtenDuration) ?? "")
                        .monospacedDigit()
                        .fixedSize()
                        .frame(width: Theme.Request.durationWidth, alignment: .trailing)
                }
                .font(Typeface.text(Theme.TextSize.label))
                .foregroundStyle(Theme.muted)
            }
            .padding(.leading, Theme.Request.jobIconCentre - Theme.Request.icon / 2)
            .padding(.trailing, Theme.Request.jobTrailing)
            .frame(height: Theme.Request.job)
            .background(isHovered && page != nil ? Theme.hover : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(page == nil)
        .onHover { isHovered = $0 }
        .help("\(job.name) · \(job.state.title(of: 1))\nOuvrir dans GitLab")
        .accessibilityLabel(
            [job.name, job.state.title(of: 1), job.stage, job.duration.map(\.writtenDuration)].compactMap(\.self)
                .joined(separator: ", "))
    }
}

/// Each status has its own drawing, so that none needs its color.
struct PipelineIcon: View {
    let status: PipelineStatus

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: Theme.Request.icon))
            .foregroundStyle(color)
            .frame(width: Theme.Request.icon, height: Theme.Request.icon)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch status {
        case .passed: "checkmark.circle"
        case .failed: "xmark.circle"
        case .tolerated: "exclamationmark.circle"
        case .running: "circle.dotted.circle"
        case .waiting: "clock"
        case .manual: "play.circle"
        case .skipped: "minus.circle"
        case .canceled: "slash.circle"
        }
    }

    private var color: Color {
        switch status {
        case .passed: Theme.working
        case .failed: Theme.error
        case .tolerated: Theme.waiting
        case .running, .manual: Theme.done
        case .waiting, .skipped, .canceled: Theme.muted
        }
    }
}

/// Under the changes of a session: the merge request of its branch and its pipeline. A click opens its page.
struct RequestLink: View {
    let request: MergeRequest
    let reading: RequestReading?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Page.valueGap) {
                if reading?.problem == nil, let pipeline = reading?.details?.pipeline {
                    PipelineIcon(status: pipeline.state)
                } else {
                    RequestIcon(state: request.state)
                }
                Text(verbatim: words).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.right").font(.system(size: Theme.TextSize.secondary, weight: .semibold))
            }
            .foregroundStyle(Theme.muted)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Ouvrir la merge request « \(request.title) »")
    }

    private var words: String {
        // What was read before is not said as if it were true now.
        if let problem = reading?.problem { return "!\(request.iid) · GitLab · \(problem.title)" }
        let details = reading?.details
        let jobs = details?.jobs.map { $0.count == 1 ? "1 job" : "\($0.count) jobs" }
        let pipeline = details.map { $0.pipeline?.state.pipelineTitle ?? "Aucun pipeline visible" }
        return ["!\(request.iid)", pipeline, details?.pipeline == nil ? nil : jobs].compactMap(\.self)
            .joined(separator: " · ")
    }
}
