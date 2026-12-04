import PRInspectorCore
import SwiftUI

/// The pull request's body, drawn natively from its markdown as one selectable text with
/// `MarkdownTextView`, so a selection can cross blocks (MAC-72).
///
/// Its images come from `images`. When it shows, it asks the library for the ones it has no
/// entry for. That is a request, never a fetch: the library's source decides.
struct PullRequestDescription: View {
    let pullRequest: PullRequest
    var images: DescriptionImageLibrary?

    var body: some View {
        let blocks = MarkdownBlock.parse(pullRequest.body)
        if blocks.isEmpty {
            Text("No description provided.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let document = MarkdownDocument(blocks: blocks)
            MarkdownTextView(document: document, images: images?.images ?? [:])
                // TextKit leaves out the space above the first paragraph, which a heading had.
                .padding(.top, startsWithHeading(blocks) ? 2 : 0)
                .task(id: document.images) {
                    guard !document.images.isEmpty else { return }
                    images?.want(document.images, for: pullRequest.id)
                }
        }
    }

    private func startsWithHeading(_ blocks: [MarkdownBlock]) -> Bool {
        if case .heading = blocks.first { return true }
        return false
    }
}
