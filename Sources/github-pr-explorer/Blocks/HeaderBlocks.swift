import GitHubPRExplorerCore
import SwiftUI

// The header as two blocks, "Title and status" and "Actions", for a layout that places them.
// A layout that places neither keeps the fixed `PageHeader` above the tabs, drawn as before.

/// The card a header block sits in: the page's surface with a rounded edge, and no title row.
struct HeaderBlockCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: Style.cornerRadius).fill(Style.surface))
            .overlay(RoundedRectangle(cornerRadius: Style.cornerRadius).strokeBorder(Style.hairline, lineWidth: 1))
            .accessibilityElement(children: .contain)
    }
}

/// The repository and number, the title, and the status line. Small, the title keeps to one
/// line.
struct TitleAndStatusBlock: View {
    let pullRequest: PullRequest
    let size: BlockSize
    let context: BlockContext
    @Environment(\.shorthands) private var shorthands

    var body: some View {
        let pr = pullRequest
        let status = pr.statusSentence(for: context.viewer, now: context.now)
        VStack(alignment: .leading, spacing: size == .large ? 4 : 2) {
            ShortenedName(shorthands.reference(of: pr))
                .font(.system(size: size == .large ? 12 : 11))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text(pr.title)
                .font(.system(size: size == .large ? 19 : 15, weight: .semibold))
                .lineLimit(size == .large ? 3 : 1)
                .fixedSize(horizontal: false, vertical: size == .large)
                .textSelection(.enabled)
                .help(pr.title)
            StatusLine(status: status)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The review buttons and the line under them, disabled with the same read-only note as the
/// fixed header. In a narrow column the buttons wrap. Small, they are smaller and the line
/// under them is left out, with its words in the tooltip.
struct ActionsBlock: View {
    let pullRequest: PullRequest
    let size: BlockSize

    var body: some View {
        let note = pullRequest.mergeUnavailableReason.map { "\($0) · \(ReadOnlyNote.short)" } ?? ReadOnlyNote.short
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { approve; requestChanges; comment; merge }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) { approve; requestChanges }
                    HStack(spacing: 8) { comment; merge }
                }
                VStack(alignment: .leading, spacing: 6) { approve; requestChanges; comment; merge }
            }
            .controlSize(size == .large ? .large : .small)
            .disabled(true)
            .help(size == .large ? ReadOnlyNote.help : "\(note). \(ReadOnlyNote.help)")
            if size == .large {
                Text(note)
                    .font(Style.secondary)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var approve: some View { Button("Approve") {}.buttonStyle(.borderedProminent).fixedSize() }
    private var requestChanges: some View { Button("Request changes") {}.fixedSize() }
    private var comment: some View { Button("Comment") {}.fixedSize() }
    private var merge: some View {
        Button("Merge") {}
            .fixedSize()
            .help(pullRequest.mergeUnavailableReason ?? ReadOnlyNote.help)
    }
}
