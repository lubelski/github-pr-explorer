import PRInspectorCore
import SwiftUI

/// The pull request window's header: who and where, in the list row's words (Figma row F.14).
/// The repository with its number beside it, very light, the title, the branch and its target,
/// then the named facts: opened, reviewers, status, merge, review and checks, each with its name
/// over it, the list's column names, so a dot is never read alone. The four states are drawn as
/// F.14 draws them; the owner left them open on purpose: "there is still something off bout
/// these 4 statuses but I don't want to block forward progress on it."
///
/// What it names on GitHub opens with a plain click (`GitHubLink`): the repository, the number,
/// the branch and its target, the author, each reviewer's face and the checks.
///
/// The facts sit beside the title where the title still fits on two lines there, and under it
/// where it would not, so a long title is never squeezed into a narrow column.
struct PullRequestWindowHeader: View {
    let row: PullRequestTableRow

    var body: some View {
        PullRequestWindowHeaderLayout {
            titleBlock
            PullRequestWindowWrappingRow(spacing: 24, lineSpacing: 10) {
                ForEach(PullRequestWindowFact.facts(of: row)) { fact in
                    PullRequestWindowFactView(fact: fact) { value(of: fact) }
                }
            }
            .layoutProbe("window.facts")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Style.surface)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let repository = row.repository {
                    GitHubLink(address: row.addresses.repository) {
                        Text(repository.text).foregroundStyle(.secondary)
                    }
                    .help(repository.help ?? "Open the repository on GitHub")
                }
                GitHubLink(address: row.addresses.pullRequest) {
                    Text(row.number).foregroundStyle(.tertiary)
                }
                .help("Open this pull request on GitHub")
            }
            .font(.system(size: 11.5))
            .lineLimit(1)
            Text(row.title)
                .font(.system(size: PullRequestWindowHeaderLayout.titleSize, weight: .semibold))
                .lineLimit(PullRequestWindowHeaderLayout.titleLineLimit)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .help(row.title)
                .layoutProbe("window.title", text: .init(size: PullRequestWindowHeaderLayout.titleSize, weight: .semibold))
            // The arrow always shows, and the branch and the target give way evenly around it.
            HStack(spacing: 4) {
                GitHubLink(address: row.addresses.headBranch) { Text(row.headBranch).truncationMode(.middle) }
                    .help("Open the branch \(row.headBranch) on GitHub")
                Text(verbatim: "\u{2192}").fixedSize()
                GitHubLink(address: row.addresses.baseBranch) { Text(row.baseBranch).truncationMode(.middle) }
                    .help("Open the branch \(row.baseBranch) on GitHub")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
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

/// Puts the facts beside the title when the title still fits on two lines in what is left, and
/// under it when it would not. Its first view is the title's block, its second the facts.
struct PullRequestWindowHeaderLayout: Layout {
    static let titleSize: CGFloat = 16
    /// A title longer than this many lines at the window's width is cut at its end; its tooltip
    /// has it whole. The 242-character title of the hard set takes three at the least width.
    static let titleLineLimit = 3
    /// About one line of the title.
    static let titleLine: CGFloat = 20
    /// The title is never narrower than this beside the facts.
    static let leastTitleWidth: CGFloat = 320
    let gap: CGFloat = 32
    let rowGap: CGFloat = 10

    /// The title's width when the facts fit beside it, or nil when they go under it.
    private func titleWidthBeside(_ subviews: Subviews, width: CGFloat) -> CGFloat? {
        guard subviews.count == 2 else { return nil }
        let facts = subviews[1].sizeThatFits(.unspecified)
        let titleWidth = width - facts.width - gap
        guard titleWidth >= Self.leastTitleWidth else { return nil }
        let oneLine = subviews[0].sizeThatFits(.unspecified).height
        let wrapped = subviews[0].sizeThatFits(ProposedViewSize(width: titleWidth, height: nil)).height
        return wrapped <= oneLine + Self.titleLine + 1 ? titleWidth : nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let facts = subviews[1].sizeThatFits(.unspecified)
        guard let width = proposal.width, width.isFinite else {
            let title = subviews[0].sizeThatFits(.unspecified)
            return CGSize(width: title.width + gap + facts.width, height: max(title.height, facts.height))
        }
        if let titleWidth = titleWidthBeside(subviews, width: width) {
            let title = subviews[0].sizeThatFits(ProposedViewSize(width: titleWidth, height: nil))
            return CGSize(width: width, height: max(title.height, facts.height))
        }
        let title = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let wrapped = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: title.height + rowGap + wrapped.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        if let titleWidth = titleWidthBeside(subviews, width: bounds.width) {
            let facts = subviews[1].sizeThatFits(.unspecified)
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: titleWidth, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.maxX - facts.width, y: bounds.minY + 2), proposal: .unspecified)
        } else {
            let title = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + title.height + rowGap),
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
