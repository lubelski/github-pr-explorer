import PRInspectorCore
import SwiftUI

/// The pull request's body, drawn natively from its markdown as one selectable text with
/// `MarkdownTextView`, so a selection can cross blocks (MAC-72).
struct PullRequestDescription: View {
    let pullRequest: PullRequest

    var body: some View {
        let blocks = MarkdownBlock.parse(pullRequest.body)
        if blocks.isEmpty {
            Text("No description provided.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            MarkdownTextView(document: MarkdownDocument(blocks: blocks))
                // TextKit leaves out the space above the first paragraph, which a heading had.
                .padding(.top, startsWithHeading(blocks) ? 2 : 0)
        }
    }

    private func startsWithHeading(_ blocks: [MarkdownBlock]) -> Bool {
        if case .heading = blocks.first { return true }
        return false
    }
}
