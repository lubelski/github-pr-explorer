import Foundation
import Testing
@testable import PRInspectorCore

/// The four states of a pull request, each read by itself, with no order of precedence between
/// them (`PullRequestStates`).
@Suite struct PullRequestStatesTests {
    static let now = MockWorld.now
    static let viewer = MockCast.viewer

    /// An open pull request that merges cleanly, is approved and has three checks that passed.
    /// Each test changes what it is about.
    static func clean() -> PullRequest {
        PullRequest(
            id: "fixture", repository: MockCast.api, number: 1, title: "Fixture", author: MockCast.samRivera,
            headBranch: "fixture", headCommitID: String(repeating: "a", count: 40),
            createdAt: now.addingTimeInterval(-86_400), updatedAt: now.addingTimeInterval(-3600),
            reviewDecision: .approved,
            checks: [
                Check(name: "lint", state: .passed, isRequired: true),
                Check(name: "e2e-chrome", state: .passed, isRequired: true),
                Check(name: "e2e-firefox", state: .passed, isRequired: false),
            ],
            provenance: .uniform(.mock, fetchedAt: now)
        )
    }

    static func states(_ pr: PullRequest) -> PullRequestStates { pr.states(for: viewer) }

    @Test func aCleanApprovedPullRequest() {
        let states = Self.states(Self.clean())
        #expect(states.status == .open)
        #expect(states.merge == .clean)
        #expect(states.review == .approved)
        #expect(states.checks == PullRequestStates.Checks(passed: 3))
        #expect(states.text == "Open · Clean · Approved · 3 passed")
    }

    /// The case behind the change: one badge said only "Draft".
    @Test func aDraftWithConflictsAndFailedChecksSaysAllOfIt() {
        var pr = Self.clean()
        pr.isDraft = true
        pr.mergeState.mergeability = .conflicting
        pr.reviewDecision = .reviewRequired
        pr.checks[0].state = .failed
        pr.checks[1].state = .failed
        let states = Self.states(pr)
        #expect(states.status == .draft)
        #expect(states.merge == .conflicts)
        #expect(states.review == .reviewRequired)
        #expect(states.checks.failed == 2 && states.checks.passed == 1)
        #expect(states.text == "Draft · Conflicts · Review required · 2 failed, 1 passed")
    }

    @Test func statusFollowsTheLife() {
        var pr = Self.clean()
        pr.mergeState.mergeQueuePosition = 2
        #expect(Self.states(pr).status == .inMergeQueue)
        #expect(Self.states(pr).statusText == "In merge queue, position 2")
        pr.state = .merged
        #expect(Self.states(pr).status == .merged)
        #expect(Self.states(pr).merge == nil)
        #expect(Self.states(pr).mergeQueuePosition == nil)
        pr.state = .closed
        pr.isDraft = true
        #expect(Self.states(pr).status == .closed)
        #expect(Self.states(pr).text.hasPrefix("Closed · Approved"))
    }

    /// GitHub not having worked out mergeability yet is merge "unknown". Conflicts outrank
    /// behind, which GitHub reports only once it knows the branch can merge.
    @Test func mergeReadsMergeability() {
        var pr = Self.clean()
        pr.mergeState = MergeState(mergeability: .unknown)
        #expect(Self.states(pr).merge == .unknown)
        pr.mergeState = MergeState(mergeability: .mergeable, isBehindBase: true)
        #expect(Self.states(pr).merge == .behind)
        pr.mergeState = MergeState(mergeability: .conflicting, isBehindBase: true)
        #expect(Self.states(pr).merge == .conflicts)
    }

    @Test func reviewIsGitHubsDecisionAndRequestedFromYouBesideIt() {
        var pr = Self.clean()
        pr.reviewDecision = nil
        #expect(Self.states(pr).review == .noRule)
        pr.reviewDecision = .changesRequested
        #expect(Self.states(pr).review == .changesRequested)
        pr.reviewRequests = [ReviewRequest(reviewer: .person(MockCast.viewer.person), requestedAt: Self.now)]
        let states = Self.states(pr)
        #expect(states.isReviewRequestedFromViewer)
        #expect(states.reviewText == "Changes requested, requested from you")
    }

    /// Checks are counts, running first, then failed, then passed. Queued counts as running.
    /// Skipped and cancelled are counted apart.
    @Test func checksAreCountsInTheOrderTheyChange() {
        var pr = Self.clean()
        pr.checks = [
            Check(name: "a", state: .passed, isRequired: true), Check(name: "b", state: .failed, isRequired: false),
            Check(name: "c", state: .running, isRequired: true), Check(name: "d", state: .queued, isRequired: true),
            Check(name: "e", state: .skipped, isRequired: false), Check(name: "f", state: .cancelled, isRequired: false),
        ]
        let checks = Self.states(pr).checks
        #expect(checks.text == "2 running, 1 failed, 1 passed")
        #expect(checks.otherText == "1 skipped, 1 cancelled")
        #expect(checks.values == [.running, .failed, .passed])
        #expect(checks.mix.name == "Running, failed, passed")
        pr.checks = [Check(name: "e", state: .skipped, isRequired: false)]
        #expect(Self.states(pr).checks.values == [.none])
        #expect(Self.states(pr).checks.text == "No checks")
        #expect(Self.states(pr).checks.mix.name == "No checks")
    }

    /// Every state has words and a symbol, so color is never the only sign.
    @Test func everyValueHasWordsAndASymbol() {
        let tones = PullRequestStates.Status.allCases.map(\.tone) + PullRequestStates.Merge.allCases.map(\.tone)
            + PullRequestStates.Review.allCases.map(\.tone) + PullRequestStates.Checks.Value.allCases.map(\.tone)
        #expect(tones.allSatisfy { !$0.symbol.isEmpty })
        #expect(PullRequestStateTone.neutral.symbol != PullRequestStateTone.positive.symbol)
        let names = PullRequestStates.Status.allCases.map(\.name) + PullRequestStates.Merge.allCases.map(\.name)
            + PullRequestStates.Review.allCases.map(\.name) + PullRequestStates.Checks.Value.allCases.map(\.name)
        #expect(names.allSatisfy { !$0.isEmpty })
        #expect(PullRequestStates.Checks.Mix.allCases.count == 8)
        #expect(Set(PullRequestStates.Checks.Mix.allCases.map(\.key)).count == 8)
    }

    /// Across the mock world every status turns up, merged and closed among them.
    @Test func theMockWorldHasEachStatus() {
        let world = MockWorld.standard
        #expect(Set(world.pullRequests.map { $0.states(for: world.viewer).status }) == Set(PullRequestStates.Status.allCases))
    }
}
