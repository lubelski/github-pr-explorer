import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The badge, which names the status, and the detail line a list row shows beside it.
@Suite struct StatusBadgeTests {
    typealias Fixture = StatusSentenceTests
    typealias Badge = StatusSentence.Badge

    @Test func everyStateHasABadge() {
        let expected: [StatusSentence.State: Badge] = [
            .merged: .merged, .closed: .closed, .draft: .draft, .inMergeQueue: .merging,
            .mergeConflicts: .mergeConflicts, .requiredChecksFailed: .checkFailed,
            .changesRequested: .changesRequested, .checksRunning: .running, .checksQueued: .running,
            .optionalChecksFailed: .failing, .threadsUnresolved: .threads, .waitingOnReviewers: .waitingOnReview,
            .needsReview: .needsReviewer, .behindBase: .behind, .mergeabilityUnknown: .checking, .readyToMerge: .ready,
        ]
        #expect(Set(expected.keys) == Set(StatusSentence.State.allCases))
        for (state, badge) in expected {
            #expect(Badge(state) == badge, "\(state)")
            #expect(badge.states.contains(state))
        }
    }

    @Test func everyBadgeIsShownBySomeState() {
        for badge in Badge.allCases {
            #expect(!badge.states.isEmpty, "\(badge)")
        }
    }

    /// One name per status, the one the design gives, used everywhere a status is named.
    @Test func eachStatusHasOneName() {
        let names: [Badge: String] = [
            .draft: "Draft", .merging: "In merge queue", .mergeConflicts: "Merge conflicts", .checkFailed: "Check failed",
            .changesRequested: "Changes requested", .running: "Checks running", .failing: "Optional check failed",
            .threads: "Threads unresolved", .waitingOnReview: "Waiting on review", .needsReviewer: "Needs a reviewer",
            .behind: "Behind base", .checking: "Checking conflicts", .ready: "Ready to merge", .merged: "Merged", .closed: "Closed",
        ]
        #expect(Set(names.keys) == Set(Badge.allCases))
        for badge in Badge.allCases {
            #expect(badge.name == names[badge], "\(badge)")
            #expect(!badge.meaning.isEmpty)
        }
        #expect(Set(Badge.allCases.map(\.name)).count == Badge.allCases.count)
    }

    @Test func badgeFollowsTheSentence() {
        var pr = Fixture.ready()
        #expect(Fixture.status(pr).badge == .ready)
        pr.checks[1].state = .failed
        #expect(Fixture.status(pr).badge == .checkFailed)
        pr.mergeState.mergeability = .conflicting
        #expect(Fixture.status(pr).badge == .mergeConflicts, "a conflict comes before a failed check")
        pr.isDraft = true
        #expect(Fixture.status(pr).badge == .draft)
    }

    @Test func waitingSplitsOnWhetherAnyoneWasAsked() {
        var pr = Fixture.ready()
        pr.reviews = []
        pr.reviewDecision = .reviewRequired
        #expect(Fixture.status(pr).badge == .needsReviewer)
        pr.reviewRequests = [ReviewRequest(reviewer: .person(MockCast.maxChen), requestedAt: Fixture.now)]
        #expect(Fixture.status(pr).badge == .waitingOnReview)
    }

    @Test func tones() {
        #expect(Badge.ready.tone == .positive)
        #expect(Badge.mergeConflicts.tone == .negative)
        #expect(Badge.checkFailed.tone == .negative)
        #expect(Badge.changesRequested.tone == .negative)
        #expect(Badge.running.tone == .progress)
        #expect(Badge.waitingOnReview.tone == .attention)
        #expect(Badge.needsReviewer.tone == .attention)
        #expect(Badge.draft.tone == .neutral)
        #expect(Badge.merged.tone == .done)
    }

    // MARK: Detail

    @Test func checkFailedDetailNamesTheCheckAndTheRest() {
        var pr = Fixture.ready()
        pr.checks[1].state = .failed
        pr.reviewThreads = [Fixture.unresolvedThread("t1"), Fixture.unresolvedThread("t2"), Fixture.unresolvedThread("t3")]
        #expect(Fixture.status(pr).detail == "e2e-chrome, 3 threads unresolved")
        pr.checks[0].state = .failed
        pr.reviewThreads = []
        #expect(Fixture.status(pr).detail == "lint and e2e-chrome")
    }

    @Test func mergeConflictsDetailListsTheRestWithoutRepeatingTheBadge() {
        var pr = Fixture.ready()
        pr.mergeState.mergeability = .conflicting
        pr.reviewThreads = [Fixture.unresolvedThread("t1")]
        #expect(Fixture.status(pr).detail == "1 thread unresolved")
        pr.checks[0].state = .failed
        pr.reviewDecision = .changesRequested
        #expect(Fixture.status(pr).detail == "lint failed, changes requested, 1 thread unresolved")
        pr = Fixture.ready()
        pr.mergeState.mergeability = .conflicting
        #expect(Fixture.status(pr).detail == "With main")
    }

    @Test func detailLeavesOutTheRequestFromTheViewer() {
        var pr = Fixture.ready()
        pr.checks[1].state = .failed
        pr.reviewRequests = [ReviewRequest(reviewer: .team(MockCast.securityTeam), requestedAt: Fixture.now)]
        let status = Fixture.status(pr)
        #expect(status.sentence.hasSuffix("Review requested from you."))
        #expect(status.detail == "e2e-chrome")
        #expect(status.headerDetail == "e2e-chrome · Review requested from you")
    }

    @Test func readyDetailSaysHowItGotThere() {
        var pr = Fixture.ready()
        #expect(Fixture.status(pr).detail == "Approved, 3 checks passed")
        pr.reviewDecision = nil
        pr.checks = [pr.checks[0]]
        #expect(Fixture.status(pr).detail == "No review required, 1 check passed")
        pr.checks = []
        #expect(Fixture.status(pr).detail == "No review required, no checks")
    }

    @Test func draftDetailListsWhatElseWasFound() {
        var pr = Fixture.ready()
        pr.isDraft = true
        #expect(Fixture.status(pr).detail == "Not ready for review")
        #expect(Fixture.status(pr).detailLeadBadge == nil)
        pr.mergeState.mergeability = .conflicting
        pr.reviewThreads = [Fixture.unresolvedThread("t1")]
        pr.reviewRequests = [ReviewRequest(reviewer: .person(Fixture.viewer.person), requestedAt: Fixture.now)]
        #expect(Fixture.status(pr).detail == "Merge conflicts, 1 thread unresolved, waiting on @robin-quill")
    }

    @Test func aDraftWithConflictsLeadsWithThemInTheirTone() {
        var pr = Fixture.ready()
        pr.isDraft = true
        pr.mergeState.mergeability = .conflicting
        let status = Fixture.status(pr)
        #expect(status.badge == .draft)
        #expect(status.detail == "Merge conflicts")
        #expect(status.detailLeadBadge == .mergeConflicts)
        #expect(status.detailLeadBadge?.tone == .negative)
    }

    @Test func eachStateSaysWhatItsBadgeDoesNot() {
        var pr = Fixture.ready()
        pr.mergeState.mergeQueuePosition = 2
        #expect(Fixture.status(pr).detail == "Position 2")

        pr = Fixture.ready()
        pr.reviewDecision = .changesRequested
        pr.reviews.append(Review(id: "r2", reviewer: MockCast.maxChen, state: .changesRequested, submittedAt: Fixture.now))
        #expect(Fixture.status(pr).detail == "By Max Chen")
        pr.reviewThreads = [Fixture.unresolvedThread("t1")]
        #expect(Fixture.status(pr).detail == "1 thread unresolved")

        pr = Fixture.ready()
        pr.checks[0].state = .running
        pr.checks[0].startedAt = Fixture.now.addingTimeInterval(-12 * 60)
        #expect(Fixture.status(pr).detail == "Started 12 min ago")
        pr.reviewThreads = [Fixture.unresolvedThread("t1")]
        #expect(Fixture.status(pr).detail == "Started 12 min ago, 1 thread unresolved")

        pr = Fixture.ready()
        pr.checks[1] = Check(name: "e2e-chrome", state: .queued, isRequired: true)
        #expect(Fixture.status(pr).detail == "1 check queued, none started")

        pr = Fixture.ready()
        pr.checks[2].state = .failed
        #expect(Fixture.status(pr).detail == "e2e-firefox")

        pr = Fixture.ready()
        pr.reviewThreads = [Fixture.unresolvedThread("t1"), Fixture.unresolvedThread("t2")]
        #expect(Fixture.status(pr).detail == "2 threads")

        pr = Fixture.ready()
        pr.reviewRequests = [ReviewRequest(reviewer: .person(MockCast.adaPark), requestedAt: Fixture.now)]
        #expect(Fixture.status(pr).detail == "Asked of Ada Park")
        pr.reviewRequests.append(ReviewRequest(reviewer: .team(MockCast.webPlatformTeam), requestedAt: Fixture.now))
        #expect(Fixture.status(pr).detail == "Asked of Ada Park and @acme/web-platform")
        pr.reviewRequests.append(ReviewRequest(reviewer: .person(Fixture.viewer.person), requestedAt: Fixture.now))
        #expect(Fixture.status(pr).detail == "Asked of Ada Park and 2 others")
        pr.reviewRequests = [ReviewRequest(reviewer: .person(Fixture.viewer.person), requestedAt: Fixture.now)]
        #expect(Fixture.status(pr).detail == "Asked of you")

        pr = Fixture.ready()
        pr.reviews = []
        pr.reviewDecision = .reviewRequired
        #expect(Fixture.status(pr).detail == "Nobody has been asked")

        pr = Fixture.ready()
        pr.mergeState.isBehindBase = true
        #expect(Fixture.status(pr).detail == "main has moved on")

        pr = Fixture.ready()
        pr.mergeState.mergeability = .unknown
        #expect(Fixture.status(pr).detail == "Waiting on GitHub")

        pr.state = .merged
        #expect(Fixture.status(pr).detail == "Merged")
        #expect(Fixture.status(pr).headerDetail == "")
    }

    /// The detail never starts with the badge's own name.
    @Test func detailNeverRepeatsTheBadge() {
        let world = MockWorld.standard
        for pr in world.pullRequests where pr.state == .open {
            let status = pr.statusSentence(for: world.viewer, now: world.now)
            #expect(!status.detail.lowercased().hasPrefix(status.badge.name.lowercased()), "\(pr.reference): \(status.detail)")
        }
    }

    @Test func everyOpenPullRequestInTheMockWorldHasADetail() {
        let world = MockWorld.standard
        for pr in world.pullRequests where pr.state == .open {
            let status = pr.statusSentence(for: world.viewer, now: world.now)
            #expect(!status.detail.isEmpty, "\(pr.reference)")
            #expect(!status.detail.contains("Review requested from you"), "\(pr.reference)")
        }
    }
}
