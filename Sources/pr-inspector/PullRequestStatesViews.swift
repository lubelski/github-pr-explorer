import PRInspectorCore
import SwiftUI

// The four states of a pull request (`PullRequestStates`) as the windows draw them: each value a
// symbol and words, never color alone, as Figma rows F.3 and F.7 draw them. A filled circle in
// the value's color, or an empty one for a value with nothing to say, such as Draft, Unknown,
// No rule or No checks.

extension PullRequestStateTone {
    var color: Color {
        switch self {
        case .positive: .green
        case .negative: .red
        case .progress: .blue
        case .attention: .orange
        case .neutral: .secondary
        case .done: .purple
        }
    }
}

/// One state's value: its symbol in its tone's color, then its words. It is never truncated:
/// whatever sits beside it gives way first. In a column of the list, which cannot give way, it
/// `truncates` its words instead, never its symbol, and the states' hover readout has them whole.
struct PullRequestStateLabel: View {
    let text: String
    let tone: PullRequestStateTone
    var size: CGFloat = 11
    var truncates = false

    var body: some View {
        HStack(spacing: 3) {
            Text(verbatim: tone.symbol)
                .font(.system(size: size * 0.75))
                .foregroundStyle(tone.color)
                .layoutPriority(1)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.system(size: size))
                .foregroundStyle(tone == .neutral ? Color.secondary : Color.primary)
        }
        .lineLimit(1)
        .fixedSize(horizontal: !truncates, vertical: true)
    }
}

/// The checks: each count that is not zero with its own symbol, running first, then failed, then
/// passed, or "No checks".
struct PullRequestChecksLabel: View {
    let checks: PullRequestStates.Checks
    var size: CGFloat = 11
    /// Whether the counts may go onto a second line when they do not fit, as in the details
    /// pane's narrow rail. On a row they never wrap.
    var wraps = false

    var body: some View {
        if wraps {
            PullRequestWindowWrappingRow(spacing: 7) { labels }
        } else {
            HStack(spacing: 7) { labels }
                .fixedSize()
        }
    }

    @ViewBuilder private var labels: some View {
        if checks.counts.isEmpty {
            PullRequestStateLabel(text: PullRequestStates.Checks.Value.none.name, tone: .neutral, size: size)
        }
        ForEach(checks.counts) { count in
            PullRequestStateLabel(text: count.text, tone: count.value.tone, size: size)
        }
    }
}

extension PullRequestStates {
    /// The status's words on a row: "In merge queue" with its position where it has one.
    var statusLabel: PullRequestStateLabel { PullRequestStateLabel(text: statusText, tone: status.tone) }

    /// The merge's words, or nil once merged or closed.
    var mergeLabel: PullRequestStateLabel? { merge.map { PullRequestStateLabel(text: $0.name, tone: $0.tone) } }

    /// The review's words: "Review required · requested from you".
    var reviewWords: String {
        isReviewRequestedFromViewer ? "\(review.name) \u{00B7} \(PullRequestStates.requestedFromYouName.lowercased())" : review.name
    }
}

/// What resting the pointer on a row's states shows: each state named, with its value and what
/// that means, how long it has had its status, and the checks that were skipped or cancelled.
struct PullRequestStatesReadout: View {
    let states: PullRequestStates
    /// "5 h, since it was opened", or nil.
    var time: String?
    /// The target branch, so merge can say what it is about.
    let baseBranch: String

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 7) {
            row("Status", PullRequestStateLabel(text: states.statusText, tone: states.status.tone, size: 12),
                detail: [states.status.meaning, time].compactMap { $0 }.joined(separator: ". "))
            if let merge = states.merge {
                row("Merge", PullRequestStateLabel(text: merge.words(base: baseBranch), tone: merge.tone, size: 12),
                    detail: merge.meaning)
            } else {
                row("Merge", PullRequestStateLabel(text: PullRequestStates.noMergeName, tone: .neutral, size: 12), detail: nil)
            }
            row("Review", PullRequestStateLabel(text: states.reviewWords, tone: states.review.tone, size: 12),
                detail: states.review.meaning)
            row("Checks", PullRequestChecksLabel(checks: states.checks, size: 12),
                detail: states.checks.otherText.map { "Also \($0)." })
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding(12)
    }

    private func row(_ name: String, _ value: some View, detail: String?) -> some View {
        GridRow {
            Text(name.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                value
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The four states in a line that wraps, for the pull request window's header where the status
/// badge was: status, merge, review, checks. With an address for the checks, a click on them
/// opens it.
struct PullRequestStatesLine: View {
    let states: PullRequestStates
    let baseBranch: String
    var checksAddress: URL?
    @Environment(\.gitHubOpener) private var gitHubOpener

    var body: some View {
        PullRequestWindowWrappingRow(spacing: 10) {
            states.statusLabel
            if let merge = states.merge {
                PullRequestStateLabel(text: merge.words(base: baseBranch), tone: merge.tone)
                    .help(merge.meaning)
            }
            PullRequestStateLabel(text: states.reviewWords, tone: states.review.tone)
                .help(states.review.meaning)
            checks
                .help(states.checks.otherText.map { "Also \($0)" } ?? "Checks on the latest commit")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(states.text)
        .accessibilityActions {
            if let checksAddress {
                Button("Open Checks on GitHub") { gitHubOpener.open(checksAddress) }
            }
        }
    }

    @ViewBuilder private var checks: some View {
        if let checksAddress {
            GitHubLink(address: checksAddress) { PullRequestChecksLabel(checks: states.checks) }
        } else {
            PullRequestChecksLabel(checks: states.checks)
        }
    }
}
