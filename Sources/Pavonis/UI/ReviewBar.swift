import AppKit
import SwiftUI

/// The keys that go through the files of a review, as typed letters.
enum ReviewKey {
    case next, previous, read
    /// Writes a note on the line of the cursor, in the diff only.
    case note

    /// Gives `press` the key of a review that an event is, and says whether it was one. V held down is taken and does
    /// nothing: it must not mark one file after the other.
    static func take(_ event: NSEvent, for press: ((ReviewKey) -> Void)?) -> Bool {
        guard let press, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let key: ReviewKey? =
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "j": .next
            case "k": .previous
            case "v": .read
            case "n": .note
            default: nil
            }
        guard let key else { return false }
        if key != .read || !event.isARepeat { press(key) }
        return true
    }
}

extension BranchReview {
    func press(_ key: ReviewKey) {
        switch key {
        case .next: step(1)
        case .previous: step(-1)
        case .read: readAndGoOn()
        case .note: break
        }
    }
}

/// Under the whole page of the changes: how far the review is, and what goes through its files.
struct ReviewBar: View {
    let review: BranchReview

    var body: some View {
        // Without their words, which only say what the arrows say, the steps fit in the smallest window.
        ViewThatFits(in: .horizontal) {
            bar(words: true)
            bar(words: false)
        }
        .frame(height: Theme.Changes.reviewBar)
        .background(Theme.Changes.reviewFill)
    }

    private func bar(words: Bool) -> some View {
        let readings = review.readings
        let position = review.position
        return HStack(spacing: 0) {
            HStack(spacing: Theme.Changes.progressGap) {
                ReviewSegments(readings: readings)
                Text(told)
                    .font(Typeface.text(Theme.Changes.progressSize))
                    .monospacedDigit()
                    .foregroundStyle(Theme.rowText)
                    .fixedSize()
            }
            .padding(.leading, Theme.Changes.reviewLeading)
            .layoutPriority(1)
            Spacer(minLength: Theme.Space.x3)
            step(-1, from: position, of: readings.count, words: words)
            Text(verbatim: "\(position.map { "\($0 + 1)" } ?? "–") / \(readings.count)")
                .font(Typeface.code(Theme.TextSize.secondary))
                .foregroundStyle(Theme.muted)
                .fixedSize()
                .padding(.horizontal, Theme.Changes.counterGap)
                .accessibilityLabel(
                    position.map { ReviewBarTexts.spokenPosition($0 + 1, of: readings.count) }
                        ?? ReviewBarTexts.noFileShown)
            step(1, from: position, of: readings.count, words: words)
            Theme.border.frame(width: Theme.Bar.line, height: Theme.Changes.separator)
                .padding(.leading, Theme.Changes.beforeRead)
                .padding(.trailing, Theme.Changes.afterRead)
            readButton(readings, at: position)
        }
        .padding(.trailing, Theme.Changes.reviewTrailing)
    }

    /// « 1 sur 2 fichiers relus », then what has to be read again.
    private var told: AttributedString {
        let progress = review.progress
        var told = AttributedString(ReviewBarTexts.reviewed(progress.read, of: progress.total))
        if progress.again > 0 {
            var again = AttributedString(ReviewBarTexts.toReviewAgain(progress.again))
            again.foregroundColor = Theme.waiting
            told += again
        }
        return told
    }

    private func step(_ by: Int, from position: Int?, of count: Int, words: Bool) -> some View {
        let isNext = by > 0
        let name = isNext ? ReviewBarTexts.nextFile : ReviewBarTexts.previousFile
        let key = isNext ? "J" : "K"
        let arrow = Image(systemName: isNext ? "chevron.right" : "chevron.left")
            .font(.system(size: Theme.Changes.arrow, weight: .semibold))
        return Button {
            review.step(by)
        } label: {
            HStack(spacing: Theme.Changes.arrowGap) {
                if !isNext { arrow }
                HStack(spacing: Theme.Changes.keyGap) {
                    if words {
                        Text(isNext ? ReviewBarTexts.next : ReviewBarTexts.previous)
                            .font(Typeface.text(Theme.TextSize.body))
                    }
                    KeyCap(key: key, fill: Theme.raised, edge: Theme.border)
                }
                if isNext { arrow }
            }
            .foregroundStyle(Theme.muted)
            .frame(height: Theme.Changes.readHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(position.map { !(0..<count).contains($0 + by) } ?? false)
        .help("\(name) (\(key))")
        .accessibilityLabel(name)
    }

    private func readButton(_ readings: [ReadingMarks.Reading], at position: Int?) -> some View {
        let isLeft = readings.indices.contains { $0 != position && readings[$0] != .read }
        let isRead = position.map { readings[$0] == .read } ?? false
        let isLast = position != nil && !isLeft
        let title = isLast ? ReviewBarTexts.reviewedButton : ReviewBarTexts.reviewedAndNext
        return Button {
            review.readAndGoOn()
        } label: {
            HStack(spacing: 0) {
                Image(systemName: "checkmark").font(.system(size: Theme.Changes.arrow, weight: .semibold))
                Text(title)
                    .padding(.leading, Theme.Changes.checkGap)
                    .padding(.trailing, Theme.Changes.keyGap)
                KeyCap(key: "V", fill: .clear, edge: Theme.Changes.keyEdgeOnMain)
            }
            .frame(minWidth: Theme.Changes.readWidth - 2 * Theme.Changes.readInset)
        }
        .buttonStyle(PrimaryButtonStyle(height: Theme.Changes.readHeight, inset: Theme.Changes.readInset))
        .fixedSize()
        .disabled(position == nil || (isRead && !isLeft))
        .help(isLast ? ReviewBarTexts.markAsReviewed : ReviewBarTexts.markAsReviewedAndGoOn)
        .accessibilityLabel(title)
    }
}

/// One segment for each file, in the order of the list. When they would be too narrow, one for each state.
private struct ReviewSegments: View {
    let readings: [ReadingMarks.Reading]

    var body: some View {
        let gap = Theme.Goal.barGap
        let count = CGFloat(readings.count)
        let wanted = min(count * (Theme.Changes.segment + gap) - gap, Theme.Changes.segments)
        Canvas { context, size in
            var counts = readings.map { ($0, 1) }
            if count * (Theme.Goal.bar + gap) - gap > size.width {
                counts = [ReadingMarks.Reading.read, .toReadAgain, .toRead]
                    .map { state in (state, readings.count { $0 == state }) }
                    .filter { $0.1 > 0 }
            }
            var x: CGFloat = 0
            for segment in ProgressBar.parts(of: counts, in: size.width) {
                let box = CGRect(x: x, y: 0, width: segment.width, height: size.height)
                context.fill(Path(roundedRect: box, cornerRadius: size.height / 2), with: .color(color(segment.part)))
                x += segment.width + gap
            }
        }
        // Narrower when the words need the room.
        .frame(minWidth: 3 * (Theme.Goal.bar + gap), idealWidth: wanted, maxWidth: wanted)
        .frame(height: Theme.Changes.segmentHeight)
        .accessibilityHidden(true)
    }

    private func color(_ reading: ReadingMarks.Reading) -> Color {
        switch reading {
        case .toRead: Theme.Changes.segmentFill
        case .read: Theme.working
        case .toReadAgain: Theme.waiting
        }
    }
}

/// The letter of a key, in a box.
private struct KeyCap: View {
    let key: String
    let fill: Color
    let edge: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Changes.keyRadius)
        Text(verbatim: key)
            .font(Typeface.code(Theme.Changes.keySize))
            .frame(width: Theme.Changes.keyWidth, height: Theme.Changes.keyHeight)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(edge) }
            .accessibilityHidden(true)
    }
}
