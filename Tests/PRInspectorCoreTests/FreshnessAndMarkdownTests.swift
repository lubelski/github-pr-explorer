import Foundation
import Testing
@testable import PRInspectorCore

/// Freshness, ages, and the description's markdown, worked out without SwiftUI.
@Suite struct FreshnessAndMarkdownTests {
    let world = MockWorld.standard
    var workedExample: PullRequest { world.index.pullRequest(MockWorld.workedExample)! }

    // MARK: Freshness

    @Test func freshnessUsesTheOldestSection() {
        let freshness = Freshness(provenance: workedExample.provenance, now: world.now)
        #expect(freshness.summary == "Synced 3 min ago")
        #expect(freshness.details.first == "files: 3 min ago, local clone")
        #expect(freshness.details.last == "timeline: 10 s ago, push")
    }

    @Test func relativeAges() {
        #expect(RelativeAge.ago(4) == "4 s ago")
        #expect(RelativeAge.ago(12 * 60 + 5) == "12 min ago")
        #expect(RelativeAge.ago(2 * 3600 + 59 * 60) == "2 h ago")
        #expect(RelativeAge.ago(3 * 86_400) == "3 d ago")
        #expect(RelativeAge.ago(-5) == "0 s ago")
        #expect(RelativeAge.duration(372) == "6 min 12 s")
        #expect(RelativeAge.duration(3900) == "1 h 5 min")
    }

    // MARK: Markdown

    @Test func workedExampleBodyHasAParagraphAndATaskList() {
        let blocks = MarkdownBlock.parse(workedExample.body)
        #expect(blocks.count == 5)
        guard case .paragraph(let text) = blocks[0] else { Issue.record("expected a paragraph"); return }
        #expect(text.hasPrefix("Session refresh lives in each route handler"))
        #expect(blocks[1] == .listItem(text: "Move the refresh into `authenticate`", checked: true, ordinal: nil, depth: 0))
        #expect(blocks[4] == .listItem(text: "Check the single sign-on callback on staging", checked: false, ordinal: nil, depth: 0))
    }

    @Test func richBodyBlocks() {
        let blocks = MarkdownBlock.parse(MockGenerated.richBody)
        #expect(blocks.first == .heading(level: 2, text: "What changed"))
        #expect(blocks.contains(.table(rows: [
            ["Column", "Before", "After"], ["Date", "Fixed width", "Fits content"],
            ["Amount", "Left aligned", "Right aligned"], ["Status", "Text", "Badge"],
        ])))
        #expect(blocks.contains(.image(MarkdownImage(alt: "The reports table with the sticky header",
                                                    url: "https://assets.acme.example/pull-requests/reports-header.png"))))
        #expect(blocks.contains(.summary("Why not a CSS-only fix")))
        #expect(blocks.contains(.code(language: "tsx", text: "<ReportsTable columns={columns} rows={rows} stickyHeader />")))
        #expect(!blocks.contains { if case .paragraph(let text) = $0 { text.contains("<details>") } else { false } })
        // Every kind of block, so the renders and the text selection see each one.
        #expect(blocks.contains(.heading(level: 3, text: "How to check it")))
        #expect(blocks.contains(.listItem(text: "Scroll the table and watch the header.", checked: nil, ordinal: 2, depth: 0)))
        #expect(blocks.contains(.listItem(text: "It should stay put, with the column menu still reachable.", checked: nil, ordinal: nil, depth: 1)))
        #expect(blocks.contains { if case .quote(let text) = $0 { text.hasPrefix("Ada Park asked") } else { false } })
        #expect(blocks.contains(.rule))
        #expect(blocks.last == .paragraph("The totals row is a follow-up."))
    }

    @Test func numberedItemsQuotesAndEmpty() {
        let blocks = MarkdownBlock.parse("1. One\n2. Two\n  - nested\n\n> quoted\n> more\n\n---")
        #expect(blocks == [
            .listItem(text: "One", checked: nil, ordinal: 1, depth: 0),
            .listItem(text: "Two", checked: nil, ordinal: 2, depth: 0),
            .listItem(text: "nested", checked: nil, ordinal: nil, depth: 1),
            .quote("quoted more"),
            .rule,
        ])
        #expect(MarkdownBlock.parse("").isEmpty)
        #expect(MarkdownBlock.parse("  \n\n").isEmpty)
    }
}
