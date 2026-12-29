import HerdrCore
import SwiftUI

/// What the program of a session says about itself, or that it has ended. This is the only place that decides it.
enum SessionStatus: CaseIterable {
    case waiting, working, done, error, idle
    /// The program is gone. `done` is the end of a turn, in a program that still runs.
    case ended

    /// Nil when the program says nothing: silence is never read as waiting.
    init?(_ record: TerminalRecord) {
        guard record.isLive else {
            self = .ended
            return
        }
        switch record.status?.state {
        case "blocked": self = .waiting
        case "working": self = .working
        case "done": self = .done
        case "error": self = .error
        case "idle": self = .idle
        // Codex asks whether to trust a folder in a record, before it has a status.
        case nil where record.records?.values.contains { $0.state == "blocked" } == true: self = .waiting
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .waiting: StatusTexts.waiting
        case .working: StatusTexts.working
        case .done: StatusTexts.done
        case .error: StatusTexts.error
        case .idle: StatusTexts.idle
        case .ended: StatusTexts.ended
        }
    }

    var color: Color {
        switch self {
        case .waiting: Theme.waiting
        case .working: Theme.working
        case .done: Theme.done
        case .error: Theme.error
        case .idle: Theme.idle
        case .ended: Theme.muted
        }
    }

    /// In a row, only what asks for the user has a color.
    var rowColor: Color {
        switch self {
        case .waiting, .done, .error: color
        case .working, .idle, .ended: Theme.muted
        }
    }
}

/// Pavonis' own icons, each with its own outline, so that none needs its color. Without a status, a plain terminal.
struct StatusIcon: View {
    let status: SessionStatus?
    var size = Theme.iconSize

    var body: some View {
        StatusShape(status: status)
            .stroke(
                status?.color ?? Theme.muted,
                style: StrokeStyle(lineWidth: 1.55 * size / 16, lineCap: .round, lineJoin: .round)
            )
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The status of the shown session, above its terminal.
struct StatusPill: View {
    let status: SessionStatus

    var body: some View {
        HStack(spacing: 6) {
            StatusIcon(status: status)
            Text(status.label)
        }
        .font(Typeface.text(Theme.TextSize.label, .medium))
        .foregroundStyle(status.color)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, Theme.Space.x1)
        .background(status.color.opacity(0.1), in: .capsule)
    }
}

private struct StatusShape: Shape {
    let status: SessionStatus?

    /// Drawn on the 16 x 16 grid of the mockup, then scaled.
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func line(_ points: (CGFloat, CGFloat)...) { path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) }
        switch status {
        case .waiting:  // a question in a speech bubble
            path.move(to: CGPoint(x: 3.5, y: 12))
            path.addArc(tangent1End: CGPoint(x: 2, y: 12), tangent2End: CGPoint(x: 2, y: 2), radius: 1.5)
            path.addArc(tangent1End: CGPoint(x: 2, y: 2), tangent2End: CGPoint(x: 14, y: 2), radius: 2)
            path.addArc(tangent1End: CGPoint(x: 14, y: 2), tangent2End: CGPoint(x: 14, y: 12), radius: 2)
            path.addArc(tangent1End: CGPoint(x: 14, y: 12), tangent2End: CGPoint(x: 7, y: 12), radius: 2)
            path.addLine(to: CGPoint(x: 7, y: 12))
            path.addLine(to: CGPoint(x: 3.5, y: 14.5))
            path.closeSubpath()
            line((8, 4.5), (8, 7))
            line((8, 9.5), (8.01, 9.5))
        case .working:  // a pulse
            line((1, 8), (4, 8), (6.3, 3), (9.6, 13), (11.9, 8), (15, 8))
        case .done:  // a check mark
            line((2.1, 8.3), (6.1, 12.3), (13.9, 3.8))
        case .error:  // a warning triangle
            line((8, 1.7), (15, 14), (1, 14))
            path.closeSubpath()
            line((8, 6), (8, 9))
            line((8, 11.5), (8.01, 11.5))
        case .idle:  // an empty ring
            path.addEllipse(in: CGRect(x: 4, y: 4, width: 8, height: 8))
        case .ended:  // a crossed-out square
            path.addRoundedRect(in: CGRect(x: 2, y: 2, width: 12, height: 12), cornerSize: CGSize(width: 2, height: 2))
            line((5.5, 5.5), (10.5, 10.5))
            line((10.5, 5.5), (5.5, 10.5))
        case nil:  // a prompt in a window
            path.addRoundedRect(
                in: CGRect(x: 1.5, y: 2.5, width: 13, height: 11), cornerSize: CGSize(width: 2, height: 2))
            line((4.5, 6), (6.5, 8), (4.5, 10))
            line((8.5, 10.5), (11.5, 10.5))
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 16, y: rect.height / 16))
    }
}
