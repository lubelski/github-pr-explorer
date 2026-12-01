import PRInspectorCore
import SwiftUI

// The main window's details pane: the selected pull request's title and the opening of its
// description on the left, and a rail of cards on the right. No diff. It began as the
// `listAndDetailsWindow` experiment; see `planning/experiments/listAndDetailsWindow.md`.

/// The details of one pull request.
struct PullRequestDetails: View {
    let model: AppModel
    let pullRequest: PullRequest
    /// The pull request window's opener, which the app always sets. Nil only where nothing set it.
    @Environment(\.pullRequestWindowOpener) private var opener

    static let railWidth: CGFloat = 236

    var body: some View {
        let description = ListAndDetailsDescription(body: pullRequest.body)
        HStack(alignment: .top, spacing: 0) {
            // The title and the description scroll together, by themselves.
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    titleBlock
                    if description.hasText {
                        MarkdownTextView(document: MarkdownDocument(blocks: description.blocks))
                            .font(Style.body)
                    } else {
                        Text(ListAndDetailsDescription.emptyText)
                            .font(Style.body)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.leading, 24)
                .padding(.trailing, 20)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            ScrollView(.vertical) {
                ListAndDetailsRail(model: model, pullRequest: pullRequest, images: description.images, opener: opener)
                    .padding(.trailing, 20)
                    .padding(.leading, 4)
                    .padding(.vertical, 20)
            }
            .frame(width: Self.railWidth + 24)
        }
        .background(Style.surface)
    }

    private var titleBlock: some View {
        let author = model.index.viewer.isViewer(pullRequest.author) ? "you" : model.shorthands.name(for: pullRequest.author).text
        let repository = model.shorthands.name(for: pullRequest.repository).text
        return VStack(alignment: .leading, spacing: 6) {
            Text(pullRequest.title)
                .font(.system(size: 19, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Text(verbatim: "\(repository) #\(pullRequest.number) \u{00B7} \(author)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

/// The rail: Open in Window and Approve, then Code Change, Status, the description's images, and
/// Where it changes.
struct ListAndDetailsRail: View {
    let model: AppModel
    let pullRequest: PullRequest
    let images: [ListAndDetailsDescription.Image]
    let opener: PullRequestWindowOpener?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if let opener {
                        Button {
                            opener.open(pullRequest.id)
                        } label: {
                            Label("Open in Window", systemImage: "arrow.up.forward.app")
                        }
                        .help("Open this pull request in a window of its own, with its diff")
                    }
                    // Disabled, as the main window's action buttons are: the app reads pull
                    // requests and does not write to GitHub yet. The line below says so, and so
                    // does the tooltip.
                    Button("Approve") {}
                        .buttonStyle(.borderedProminent)
                        .disabled(true)
                        .help(ReadOnlyNote.help)
                }
                .controlSize(.small)
                Text(ReadOnlyNote.short)
                    .font(Style.secondary)
                    .foregroundStyle(.secondary)
                    .help(ReadOnlyNote.help)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            codeChange
            status
            if !images.isEmpty { imagesCard }
            whereItChanges
        }
        .frame(width: PullRequestDetails.railWidth, alignment: .leading)
    }

    // MARK: Cards

    private var codeChange: some View {
        let change = ListAndDetailsCodeChange(pullRequest.files)
        return ListAndDetailsCard(title: "Code Change", help: PullRequestFileKind.explanation) {
            ForEach(change.kinds) { kind in
                ListAndDetailsLinesRow(name: kind.kind.title, additions: kind.additions, deletions: kind.deletions, files: kind.files,
                                       help: PullRequestFileKind.explanation)
            }
            if change.kinds.count > 1 || change.kinds.isEmpty {
                Divider().padding(.vertical, 2)
                ListAndDetailsLinesRow(name: "All", additions: change.additions, deletions: change.deletions, files: change.files)
            }
        }
    }

    /// The four states, one to a line, where the badge's reasons were until 2026-11-30.
    private var status: some View {
        let card = ListAndDetailsStatusCard(pullRequest: pullRequest, states: model.states(for: pullRequest), now: model.now)
        let states = card.states
        return ListAndDetailsCard(title: "Status") {
            ListAndDetailsStateRow(name: "Status", help: states.status.meaning) {
                PullRequestStateLabel(text: card.status, tone: states.status.tone, size: 12)
            }
            ListAndDetailsStateRow(name: "Merge", help: states.merge?.meaning ?? "") {
                PullRequestStateLabel(text: card.merge, tone: states.merge?.tone ?? .neutral, size: 12)
            }
            ListAndDetailsStateRow(name: "Review", help: states.review.meaning) {
                PullRequestStateLabel(text: states.review.name, tone: states.review.tone, size: 12)
            }
            if states.isReviewRequestedFromViewer {
                Text(PullRequestStates.requestedFromYouName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.leading, ListAndDetailsStateNameWidth.value + 8)
            }
            ListAndDetailsStateRow(name: "Checks", help: card.otherChecks.map { "Also \($0)" } ?? "Checks on the latest commit") {
                PullRequestChecksLabel(checks: states.checks, size: 12, wraps: true)
            }
        }
    }

    private var imagesCard: some View {
        ListAndDetailsCard(title: "Images in the Description") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(images) { image in
                    // A view never calls the network, so the copy is a placeholder named by the
                    // image's alt text.
                    Text(image.caption)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(4)
                        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary.opacity(0.6)))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Style.hairline))
                        .help(image.alt.isEmpty ? image.url : "\(image.alt)\n\(image.url)")
                }
            }
        }
    }

    private var whereItChanges: some View {
        let shown = ListAndDetailsFolder.shown(pullRequest.files)
        return ListAndDetailsCard(title: "Where It Changes") {
            if shown.folders.isEmpty {
                Text("No files changed")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
            ForEach(shown.folders) { folder in
                ListAndDetailsLinesRow(name: folder.path, additions: folder.additions, deletions: folder.deletions,
                                       files: folder.files, truncation: .head)
            }
            if let more = ListAndDetailsFolder.moreText(shown.more) {
                Text(more)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// A card of the rail: a small heading in capitals, then its rows.
struct ListAndDetailsCard<Content: View>: View {
    let title: String
    /// A tooltip for the heading, or nil.
    var help: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)
                .help(help ?? "")
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "App   +210 −180  14": a name, its lines and its file count.
struct ListAndDetailsLinesRow: View {
    let name: String
    let additions: Int
    let deletions: Int
    let files: Int
    var truncation: Text.TruncationMode = .tail
    /// The tooltip on the row. The name by default, so a cut name can be read in full.
    var help: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(name)
                .lineLimit(1)
                .truncationMode(truncation)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(help ?? name)
            Group {
                Text(verbatim: "+\(additions)").foregroundStyle(Style.added)
                Text(verbatim: "\u{2212}\(deletions)").foregroundStyle(Style.removed)
                Text(verbatim: "\(files)").foregroundStyle(.tertiary)
                    .frame(minWidth: 18, alignment: .trailing)
            }
            .monospacedDigit()
            .fixedSize()
        }
        .font(.system(size: 12))
    }
}

/// "Checks   ● 19 passed": a state's name and its value, the values lined up after the names.
struct ListAndDetailsStateRow<Value: View>: View {
    let name: String
    let help: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .frame(width: ListAndDetailsStateNameWidth.value, alignment: .leading)
            value
                .help(help)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12))
    }
}

/// The width of a state's name in the Status card, wide enough for the longest, "Review" or
/// "Checks", so the values line up.
enum ListAndDetailsStateNameWidth {
    static let value: CGFloat = 52
}
