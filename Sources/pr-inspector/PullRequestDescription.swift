import PRInspectorCore
import SwiftUI

/// The pull request's body, drawn natively from its markdown as one selectable text with
/// `MarkdownTextView`, so a selection can cross blocks (MAC-72).
///
/// Its images come from `images`. When it shows, it asks the library for the ones it has no
/// entry for. That is a request, never a fetch: the library's source decides. A click on an
/// image, or on its alt text, opens it large in `DescriptionImagePreview`.
struct PullRequestDescription: View {
    let pullRequest: PullRequest
    var images: DescriptionImageLibrary?
    var build: BuildInfo = .current

    @State private var preview: PreviewTarget?

    struct PreviewTarget: Identifiable {
        let image: MarkdownImage
        var id: String { image.key }
    }

    var body: some View {
        let blocks = MarkdownBlock.parse(pullRequest.body)
        if blocks.isEmpty {
            Text("No description provided.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let document = MarkdownDocument(blocks: blocks)
            MarkdownTextView(document: document, images: images?.images ?? [:]) { key in
                if let image = document.images.first(where: { $0.key == key }) { preview = PreviewTarget(image: image) }
            }
            // TextKit leaves out the space above the first paragraph, which a heading had.
            .padding(.top, startsWithHeading(blocks) ? 2 : 0)
            .task(id: document.images) {
                guard !document.images.isEmpty else { return }
                images?.want(document.images, for: pullRequest.id)
            }
            .sheet(item: $preview) { target in
                DescriptionImagePreview(image: target.image, state: images?.images[target.image.key],
                                        steps: images?.steps[target.image.key] ?? [], sourceName: images?.sourceName ?? "None",
                                        build: build) { preview = nil }
            }
        }
    }

    private func startsWithHeading(_ blocks: [MarkdownBlock]) -> Bool {
        if case .heading = blocks.first { return true }
        return false
    }
}
