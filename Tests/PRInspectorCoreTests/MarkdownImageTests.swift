import Foundation
import Testing
@testable import PRInspectorCore

struct MarkdownImageTests {
    let asset = "9aa2ff49-0099-48d4-98d2-047b8327f1bc"

    @Test func htmlImagesAreImages() {
        let blocks = MarkdownBlock.parse("""
            Before the change:

            <img width="720" alt="The old header" src="https://github.com/user-attachments/assets/\(asset)" />
            """)
        #expect(blocks == [
            .paragraph("Before the change:"),
            .image(MarkdownImage(alt: "The old header", url: "https://github.com/user-attachments/assets/\(asset)", width: 720)),
        ])
    }

    @Test func aLineOfOnlyImagesIsOneBlockForEach() {
        let blocks = MarkdownBlock.parse("""
            <p align="center"><img src="https://assets.acme.example/a.png" height=200><img src='https://assets.acme.example/b.png' alt="B &amp; C"></p>
            ![one](https://assets.acme.example/1.png) ![two](<https://assets.acme.example/2.png> "Two")
            """)
        #expect(blocks == [
            .image(MarkdownImage(alt: "", url: "https://assets.acme.example/a.png", height: 200)),
            .image(MarkdownImage(alt: "B & C", url: "https://assets.acme.example/b.png")),
            .image(MarkdownImage(alt: "one", url: "https://assets.acme.example/1.png")),
            .image(MarkdownImage(alt: "two", url: "https://assets.acme.example/2.png")),
        ])
    }

    @Test func anImageAmongWordsStaysText() {
        let blocks = MarkdownBlock.parse("See ![the chart](https://assets.acme.example/c.png) for more.\n![a](https://assets.acme.example/a.png) and words")
        #expect(blocks.count == 1)
        guard case .paragraph = blocks[0] else { Issue.record("expected a paragraph"); return }
    }

    @Test func otherHTMLIsStillDropped() {
        let blocks = MarkdownBlock.parse("<details>\n<summary>Logs</summary>\n\nok\n</details>\n<img alt=\"no source\">")
        #expect(blocks == [.summary("Logs"), .paragraph("ok")])
    }

    @Test func assetIDsMatchAcrossGitHubsAddresses() {
        let upload = MarkdownImage(alt: "", url: "https://github.com/user-attachments/assets/\(asset.uppercased())")
        let signed = "https://private-user-images.githubusercontent.com/1/704686096-\(asset).png?jwt=abc.def.ghi"
        #expect(upload.assetID == asset)
        #expect(MarkdownImage.assetID(in: signed) == asset)
        #expect(upload.key == asset)
        let elsewhere = MarkdownImage(alt: "", url: "https://assets.acme.example/a.png")
        #expect(elsewhere.assetID == nil)
        #expect(elsewhere.key == elsewhere.url)
        #expect(MarkdownImage.assetID(in: "https://github.com/user-attachments/assets/not-a-uuid") == nil)
        #expect(MarkdownImage.assetID(in: "https://github.com/acme/api/assets/\(asset)") == nil)
    }

    @Test func aDocumentListsEachImageOnce() {
        let document = MarkdownDocument(markdown: """
            ![a](https://github.com/user-attachments/assets/\(asset))
            text
            <img src="https://github.com/user-attachments/assets/\(asset)">
            ![b](https://assets.acme.example/b.png)
            """)
        #expect(document.images.map(\.alt) == ["a", "b"])
    }
}
