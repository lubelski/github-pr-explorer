import PRInspectorCore
import SwiftUI

/// The pull request window's header: where and who, in the list row's words (Figma rows G.3 and
/// G.4). From the left, the branch and its target, then the named facts right after it: opened,
/// reviewers, status, merge, review and checks, each with its name over it, the list's column
/// names, so a dot is never read alone. At the right end what acts on the whole pull request:
/// Approve with its menu, then the sidebar toggle. The repository, number and title are in the
/// title bar above it. The four states are drawn as F.14 draws them; the owner left them open
/// on purpose: "there is still something off bout these 4 statuses but I don't want to block
/// forward progress on it."
///
/// What it names on GitHub opens with a plain click (`GitHubLink`): the branch and its target,
/// the author, each reviewer's face and the checks.
///
/// When the window is too narrow for the facts on one line, they wrap under themselves, and
/// the branch and the actions stay on the first line.
struct PullRequestWindowHeader<Actions: View>: View {
    let row: PullRequestTableRow
    @ViewBuilder let actions: () -> Actions

    /// The branch and its target are never wider than this, so the facts keep their room; each
    /// gives way in its middle.
    static var widestBranch: CGFloat { 300 }

    var body: some View {
        // The branch and the actions sit on the facts' first line, so when the facts wrap, what
        // stayed the same stays where it was.
        HStack(alignment: .top, spacing: 20) {
            branch
                // Its own width up to the widest, not the widest whatever it says.
                .frame(maxWidth: Self.widestBranch, alignment: .leading)
                .fixedSize()
                .frame(height: PullRequestWindowFactMetrics.height)
            PullRequestWindowWrappingRow(spacing: 20, lineSpacing: 10) {
                ForEach(PullRequestWindowFact.facts(of: row)) { fact in
                    PullRequestWindowFactView(fact: fact) { value(of: fact) }
                }
            }
            .layoutProbe("window.facts")
            HStack(spacing: 12) { actions() }
                .fixedSize()
                .frame(height: PullRequestWindowFactMetrics.height)
                .layoutProbe("window.actions")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.surface)
    }

    /// The arrow always shows, and the branch and the target give way evenly around it.
    private var branch: some View {
        HStack(spacing: 4) {
            GitHubLink(address: row.addresses.headBranch) { Text(row.headBranch).truncationMode(.middle) }
                .help("Open the branch \(row.headBranch) on GitHub")
            Text(verbatim: "\u{2192}").fixedSize()
            GitHubLink(address: row.addresses.baseBranch) { Text(row.baseBranch).truncationMode(.middle) }
                .help("Open the branch \(row.baseBranch) on GitHub")
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .layoutProbe("window.branch")
    }

    @ViewBuilder
    private func value(of fact: PullRequestWindowFact) -> some View {
        let states = row.states
        switch fact {
        case .opened:
            GitHubLink(address: row.addresses.author) {
                HStack(spacing: 5) {
                    PullRequestFaceView(face: row.authorFace, size: PullRequestWindowFactMetrics.faceSize)
                    Text(row.authorName.text)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                }
            }
            .help("\(row.authorName.help ?? PullRequestTableDates.person(row.author)), opened \(PullRequestTableDates.text(row.openedAt))")
            Text(row.opened)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        case .reviewers:
            PullRequestWindowReviewers(row: row)
        case .status:
            PullRequestStateLabel(text: states.statusText, tone: states.status.tone, size: PullRequestWindowFactMetrics.valueSize)
                .help(states.status.meaning)
        case .merge:
            if let merge = states.merge {
                PullRequestStateLabel(text: merge.name, tone: merge.tone, size: PullRequestWindowFactMetrics.valueSize)
                    .help("\(merge.words(base: row.baseBranch)). \(merge.meaning)")
            }
        case .review:
            PullRequestStateLabel(text: states.reviewWords, tone: states.review.tone, size: PullRequestWindowFactMetrics.valueSize)
                .help(states.review.meaning)
        case .checks:
            GitHubLink(address: row.addresses.checks) {
                PullRequestChecksLabel(checks: states.checks, size: PullRequestWindowFactMetrics.valueSize)
            }
            .help(states.checks.otherText.map { "Open the checks on GitHub. Also \($0)." } ?? "Open the checks on GitHub")
        }
    }
}

/// The sizes a fact's value is drawn at.
enum PullRequestWindowFactMetrics {
    static let valueSize: CGFloat = 12.5
    static let faceSize: CGFloat = 18
    /// A fact's whole height, its name over its value: one line of the header.
    static let height: CGFloat = 36
}

/// One named fact: its name in small capitals, the list's column name, over its value.
struct PullRequestWindowFactView<Value: View>: View {
    let fact: PullRequestWindowFact
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(fact.name.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .kerning(0.3)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) { value() }
                .frame(height: 20)
        }
        .fixedSize()
        .frame(height: PullRequestWindowFactMetrics.height, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(fact.name)
    }
}

/// The reviewers as the row draws them: a stack of faces, at most five, then how many people
/// and teams. Each face opens its person or team on GitHub, and resting the pointer on the
/// stack lists everyone with their state in GitHub's words.
struct PullRequestWindowReviewers: View {
    let row: PullRequestTableRow

    var body: some View {
        let size = PullRequestWindowFactMetrics.faceSize
        if row.reviewers.isEmpty {
            Text("None")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .help("No one is asked to review, and no one has reviewed")
        } else {
            let shown = Array(row.reviewers.prefix(PullRequestTableReviewersCell.mostFaces))
            PullRequestFaceStack(faces: shown.map(\.face), size: size)
                // A link over each face, laid out as the stack is, the first on top.
                .overlay(alignment: .leading) {
                    HStack(spacing: -size * 0.3) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { position, reviewer in
                            GitHubLink(address: reviewer.address) {
                                Color.clear
                                    .frame(width: size, height: size)
                                    .contentShape(reviewer.isTeam ? AnyShape(RoundedRectangle(cornerRadius: size * 0.26)) : AnyShape(Circle()))
                            }
                            .help("\(reviewer.name.text), \(reviewer.state.name.lowercased())")
                            .zIndex(Double(shown.count - position))
                        }
                    }
                }
                .hoverReadout { PullRequestReviewersReadout(reviewers: row.reviewers) }
            if let count = row.reviewerCount {
                Text(count)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
