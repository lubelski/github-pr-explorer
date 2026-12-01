import Foundation
import Testing
@testable import PRInspectorCore

/// The main window's list and details: what a row shows, the four states and the time in status,
/// the pill's segments and its shorter forms, the folders that change, the description without
/// its images, and the rail's cards.
@Suite struct ListAndDetailsSummaryTests {
    let now = MockWorld.now
    let ada = Person(login: "ada-park", displayName: "Ada Park")
    let sam = Person(login: "sam-rivera", displayName: "Sam Rivera")

    func file(_ path: String, _ additions: Int = 1, _ deletions: Int = 0) -> ChangedFile {
        ChangedFile(path: path, changeKind: .modified, additions: additions, deletions: deletions, patch: nil)
    }

    func ago(minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    /// An open pull request from the mock world with nothing that dates a status, to be filled in.
    func pullRequest() -> PullRequest {
        var pr = MockWorld.standard.pullRequests.first { $0.state == .open }!
        pr.repository = Repository(fullName: "acme/web")!
        pr.number = 9112
        pr.title = "Checkout: move the address form to the new field components"
        pr.author = ada
        pr.createdAt = ago(minutes: 60 * 24 * 3)
        pr.updatedAt = ago(minutes: 30)
        pr.checks = []
        pr.reviews = []
        pr.reviewRequests = []
        pr.reviewThreads = []
        pr.timeline = []
        pr.commits = []
        pr.files = []
        return pr
    }

    func states(_ pr: PullRequest) -> PullRequestStates { pr.states(for: MockCast.viewer) }

    // MARK: Durations

    static let durations: [(TimeInterval, String)] = [
        (20, "<1 min"), (60, "1 min"), (40 * 60, "40 min"), (59 * 60 + 59, "59 min"),
        (3600, "1 h"), (5 * 3600 + 1800, "5 h"), (24 * 3600, "1 d"), (13 * 86400, "13 d"), (21 * 86400, "3 w"),
    ]

    @Test(arguments: durations)
    func durationText(_ seconds: TimeInterval, _ text: String) {
        #expect(ListAndDetailsDuration.text(seconds) == text)
    }

    // MARK: Time in status

    @Test func openCountsFromReadyForReviewOrOpening() {
        var pr = pullRequest()
        let opened = ListAndDetailsTimeInStatus.of(pr, status: .open, now: now)
        #expect(opened.since == pr.createdAt)
        #expect(opened.basis == "since it was opened")
        #expect(!opened.isEstimate)
        pr.timeline = [TimelineEvent(id: "e1", kind: .readyForReview, actor: ada, occurredAt: ago(minutes: 300), summary: "")]
        let ready = ListAndDetailsTimeInStatus.of(pr, status: .open, now: now)
        #expect(ready.since == ago(minutes: 300))
        #expect(ready.basis == "since it was marked ready for review")
        #expect(ListAndDetailsDuration.text(ready.seconds(now: now)) == "5 h")
    }

    @Test func aDraftCountsFromBecomingOne() {
        var pr = pullRequest()
        pr.isDraft = true
        #expect(ListAndDetailsTimeInStatus.of(pr, status: .draft, now: now).basis == "since it was opened as a draft")
        pr.timeline = [TimelineEvent(id: "e1", kind: .convertedToDraft, actor: ada, occurredAt: ago(minutes: 70), summary: "")]
        #expect(ListAndDetailsTimeInStatus.of(pr, status: .draft, now: now).since == ago(minutes: 70))
    }

    @Test func theMergeQueueCountsFromJoiningOrTheLastPushAndSaysSo() {
        var pr = pullRequest()
        pr.timeline = [TimelineEvent(id: "e1", kind: .pushedCommits, actor: ada, occurredAt: ago(minutes: 70), summary: "")]
        let time = ListAndDetailsTimeInStatus.of(pr, status: .inMergeQueue, now: now)
        #expect(time.since == ago(minutes: 70))
        #expect(time.isEstimate)
        pr.timeline.append(TimelineEvent(id: "e2", kind: .addedToMergeQueue, actor: ada, occurredAt: ago(minutes: 20), summary: ""))
        #expect(ListAndDetailsTimeInStatus.of(pr, status: .inMergeQueue, now: now).since == ago(minutes: 20))
        // With no push either, the last update.
        pr.timeline = []
        #expect(ListAndDetailsTimeInStatus.of(pr, status: .inMergeQueue, now: now).since == pr.updatedAt)
    }

    @Test func aTimeAfterNowIsNow() {
        var pr = pullRequest()
        pr.createdAt = now.addingTimeInterval(600)
        let time = ListAndDetailsTimeInStatus.of(pr, status: .open, now: now)
        #expect(time.seconds(now: now) == 0)
    }

    // MARK: The pill

    @Test func segmentsByKindLeaveOutKindsWithNoLines() {
        let files = [
            file("app/checkout/address/AddressForm.tsx", 100, 80),
            file("app/checkout/summary/Summary.tsx", 28, 0),
            file("app/checkout/address/AddressForm.test.tsx", 71, 4),
            file("docs/checkout.md", 13, 3),
            file("assets/logo.png", 0, 0),
        ]
        let segments = ListAndDetailsPillSegment.segments(files)
        #expect(segments.map(\.kind) == [.application, .tests, .docs])
        #expect(segments.map { $0.text(.full) } == ["App +128/\u{2212}80", "Tests +71/\u{2212}4", "Docs +13/\u{2212}3"])
    }

    @Test func shorterFormsShortenTheNumbersThenTheLabels() {
        let segment = ListAndDetailsPillSegment(kind: .other, additions: 1420, deletions: 12_388)
        #expect(segment.text(.full) == "Other +1420/\u{2212}12388")
        #expect(segment.text(.shortNumbers) == "Other +1.4k/\u{2212}12k")
        #expect(segment.text(.initial) == "O +1.4k/\u{2212}12k")
        // Small numbers are the same in every form, and a whole thousand has no decimal.
        #expect(ListAndDetailsPillSegment(kind: .tests, additions: 2000, deletions: 9).text(.shortNumbers) == "Tests +2k/\u{2212}9")
    }

    // MARK: A row

    @Test func aRowHasThreeLines() {
        var pr = pullRequest()
        pr.files = [file("app/a.tsx", 210, 180), file("tests/a.test.tsx", 40, 0)]
        pr.reviews = [Review(id: "r1", reviewer: sam, state: .approved, submittedAt: ago(minutes: 300))]
        pr.timeline = [TimelineEvent(id: "e1", kind: .readyForReview, actor: ada, occurredAt: ago(minutes: 300), summary: "")]
        let row = ListAndDetailsRow(pullRequest: pr, states: states(pr), now: now, repositoryName: "Web")
        #expect(row.title == pr.title)
        #expect(row.states == states(pr))
        // The time is worked out, for the states' hover readout.
        #expect(row.timeText == "5 h")
        #expect(row.whoAndWhere == "Web #9112 \u{00B7} Ada Park")
        #expect(row.segments.map(\.kind) == [.application, .tests])
    }

    @Test func aRowWithNoLinesChangedHasAnEmptyPill() {
        let row = ListAndDetailsRow(pullRequest: pullRequest(), states: states(pullRequest()), now: now)
        #expect(row.segments.isEmpty)
        #expect(row.whoAndWhere == "acme/web #9112 \u{00B7} Ada Park")
    }

    // MARK: Where it changes

    @Test func foldersMostChangedFirstThenMore() {
        let files = [
            file("app/checkout/address/A.tsx", 100, 100),
            file("app/checkout/address/B.tsx", 64, 38),
            file("app/checkout/summary/S.tsx", 46, 42),
            file("api/__generated__/client.ts", 540, 410),
            file("README.md", 1, 1),
            file("docs/a.md", 1, 0),
        ]
        let all = ListAndDetailsFolder.folders(files)
        #expect(all.map(\.path) == ["api/__generated__/", "app/checkout/address/", "app/checkout/summary/", "Top level", "docs/"])
        #expect(all[1] == ListAndDetailsFolder(path: "app/checkout/address/", additions: 164, deletions: 138, files: 2))
        let shown = ListAndDetailsFolder.shown(files, limit: 3)
        #expect(shown.folders.count == 3)
        #expect(shown.more == 2)
        #expect(ListAndDetailsFolder.moreText(shown.more) == "2 more folders")
        #expect(ListAndDetailsFolder.moreText(1) == "1 more folder")
        #expect(ListAndDetailsFolder.moreText(0) == nil)
    }

    // MARK: The description

    @Test func descriptionKeepsItsTextAndTakesOutItsImages() {
        let body = """
        Moves the checkout address form to the shared field components.

        ![Before](https://assets.acme.example/before.png)
        ![](https://assets.acme.example/after.png)

        ## Background

        Validation text now matches.
        """
        let description = ListAndDetailsDescription(body: body)
        #expect(description.hasText)
        #expect(description.images.map(\.caption) == ["Before", "Image"])
        #expect(!description.blocks.contains { if case .image = $0 { true } else { false } })
        if case .paragraph(let text)? = description.blocks.first {
            #expect(text == "Moves the checkout address form to the shared field components.")
        } else {
            Issue.record("the description starts with its first paragraph")
        }
    }

    @Test func emptyDescriptionHasNoText() {
        #expect(!ListAndDetailsDescription(body: "").hasText)
        #expect(!ListAndDetailsDescription(body: "![Only](https://assets.acme.example/x.png)").hasText)
    }

    // MARK: The rail's cards

    @Test func codeChangeTotals() {
        let change = ListAndDetailsCodeChange([file("app/a.tsx", 210, 180), file("tests/a.test.tsx", 40, 0), file("app/b.tsx", 1, 1)])
        #expect(change.kinds.map(\.kind) == [.application, .tests])
        #expect(change.additions == 251)
        #expect(change.deletions == 181)
        #expect(change.files == 3)
    }

    @Test func statusCard() {
        var pr = pullRequest()
        pr.reviewDecision = .approved
        pr.mergeState = MergeState(mergeability: .mergeable)
        pr.checks = (0..<19).map { Check(name: "c\($0)", state: .passed, isRequired: true) }
        var card = ListAndDetailsStatusCard(pullRequest: pr, states: states(pr), now: now)
        #expect(card.status == "Open for 3 d")
        #expect(card.merge == "Clean")
        #expect(card.review == "Approved")
        #expect(card.checks == "19 passed")
        #expect(card.otherChecks == nil)

        pr.checks.append(Check(name: "e2e", state: .failed, isRequired: true))
        pr.checks.append(Check(name: "docs", state: .skipped, isRequired: false))
        pr.mergeState = MergeState(mergeability: .conflicting)
        pr.reviewDecision = .reviewRequired
        pr.reviewRequests = [ReviewRequest(reviewer: .person(MockCast.viewer.person), requestedAt: ago(minutes: 5))]
        card = ListAndDetailsStatusCard(pullRequest: pr, states: states(pr), now: now)
        #expect(card.merge == "Conflicts with main")
        #expect(card.review == "Review required, requested from you")
        #expect(card.checks == "1 failed, 19 passed")
        #expect(card.otherChecks == "1 skipped")

        pr.state = .merged
        #expect(ListAndDetailsStatusCard(pullRequest: pr, states: states(pr), now: now).merge == "Not open")
    }

    @Test func headerCount() {
        #expect(ListAndDetailsHeader.count(1) == "1 pull request")
        #expect(ListAndDetailsHeader.count(14) == "14 pull requests")
    }
}
