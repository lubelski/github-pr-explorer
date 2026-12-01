import Foundation
import Testing
@testable import PRInspectorCore

/// The main window: the time in status and its durations, the merge state's words, and the
/// list's count. What a row shows is in `PullRequestTableRowTests`.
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

    // MARK: Merge

    @Test func mergeSaysWhichBranchItIsAbout() {
        #expect(PullRequestStates.Merge.conflicts.words(base: "main") == "Conflicts with main")
        #expect(PullRequestStates.Merge.behind.words(base: "release/2026.12") == "Behind release/2026.12")
        #expect(PullRequestStates.Merge.clean.words(base: "main") == "Clean")
        #expect(PullRequestStates.Merge.unknown.words(base: "main") == "Unknown")
    }

    // MARK: The header

    @Test func headerCount() {
        #expect(ListAndDetailsHeader.count(1) == "1 pull request")
        #expect(ListAndDetailsHeader.count(14) == "14 pull requests")
    }
}
