import Foundation
import Testing
@testable import PRInspectorCore

/// The pull request window as lenses (Figma rows F.8, F.14 and F.16): the lens chosen, and the
/// Files and Description panels, each hidden, docked or floating, kept as window state.
@Suite struct PullRequestWindowArrangementTests {
    /// A suite of its own, never the app's defaults.
    private func isolatedDefaults() -> (UserDefaults, String) {
        let name = "pr-inspector-arrangement-test-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func aFirstWindowShowsTheChangesWithTheDescriptionDocked() {
        let first = PullRequestWindowArrangement.firstChoice
        #expect(first.lens == .changes)
        #expect(first.place(of: .files) == .hidden)
        #expect(first.place(of: .description) == .docked)
    }

    @Test func thePanelButtonsMoveAPanelBetweenItsThreePlaces() {
        let first = PullRequestWindowArrangement.firstChoice
        #expect(first.floating(.description).place(of: .description) == .floating, "detach floats it")
        #expect(first.floating(.description).docking(.description).place(of: .description) == .docked, "the pin docks it")
        #expect(first.hiding(.description).place(of: .description) == .hidden, "close hides it")
        #expect(first.docking(.files).place(of: .files) == .docked)
        #expect(first.floating(.files).place(of: .description) == .docked, "one panel's button leaves the other alone")
    }

    @Test func aHiddenPanelComesBackWhereItWas() {
        let floated = PullRequestWindowArrangement.firstChoice.floating(.files)
        let closed = floated.hiding(.files)
        #expect(closed.place(of: .files) == .hidden)
        #expect(closed.toggling(.files).place(of: .files) == .floating, "the title bar's button brings it back floating")
        #expect(closed.showing(.files).place(of: .files) == .floating)
        #expect(PullRequestWindowArrangement.firstChoice.toggling(.files).place(of: .files) == .docked,
                "a panel never shown comes docked")
        #expect(floated.toggling(.files).place(of: .files) == .hidden, "the button hides a panel that shows")
    }

    @Test func theDescriptionPanelIsNotDrawnBesideTheDescriptionLens() {
        let first = PullRequestWindowArrangement.firstChoice
        #expect(first.draws(.description))
        let onDescription = first.choosing(.description)
        #expect(!onDescription.draws(.description), "the lens shows the description itself")
        #expect(!onDescription.canToggle(.description))
        #expect(onDescription.place(of: .description) == .docked, "it is still docked, for when another lens is chosen")
        #expect(onDescription.choosing(.checks).draws(.description))
        #expect(onDescription.docking(.files).draws(.files), "Files shows beside every lens")
    }

    @Test func theLastArrangementLeftIsTheNextWindows() throws {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PullRequestWindowArrangement.remembered(in: defaults) == .firstChoice, "nothing left yet")
        let left = PullRequestWindowArrangement.firstChoice.choosing(.conversation).floating(.files).hiding(.description)
        left.remember(in: defaults)
        #expect(PullRequestWindowArrangement.remembered(in: defaults) == left)
        let data = try #require(defaults.data(forKey: PullRequestWindowArrangement.rememberedKey))
        #expect(String(decoding: data, as: UTF8.self)
                == #"{"description":{"floats":false,"isShown":false},"files":{"floats":true,"isShown":true},"lens":"conversation"}"#)
    }

    @Test func somethingUnreadableOpensAsAFirstWindow() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data(#"{"lens":"timeline","files":{"isShown":true,"floats":false},"description":{"isShown":true,"floats":false}}"#.utf8),
                     forKey: PullRequestWindowArrangement.rememberedKey)
        #expect(PullRequestWindowArrangement.remembered(in: defaults) == .firstChoice, "a lens that no longer exists")
        defaults.set("changes", forKey: PullRequestWindowArrangement.rememberedKey)
        #expect(PullRequestWindowArrangement.remembered(in: defaults) == .firstChoice, "not the arrangement at all")
    }

    @Test func theDiffModeAndTheArrangementAreKeptApart() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        DiffMode.inline.remember(in: defaults)
        PullRequestWindowArrangement.firstChoice.choosing(.checks).remember(in: defaults)
        #expect(DiffMode.remembered(in: defaults) == .inline)
        #expect(PullRequestWindowArrangement.remembered(in: defaults).lens == .checks)
    }
}

/// What the header and each lens show, from what the index holds.
@Suite struct PullRequestWindowLensContentTests {
    let world = MockWorld.standard
    let now = MockWorld.now

    private var example: PullRequest { world.index.pullRequest(MockWorld.workedExample)! }

    @Test func theLensesAreTheFiveProposedInOrder() {
        #expect(PullRequestWindowLens.allCases.map(\.title) == ["Description", "Changes", "Checks", "Conversation", "Commits"])
    }

    @Test func eachLensCountsWhatItShows() {
        let pr = example
        #expect(PullRequestWindowLens.description.count(for: pr) == nil)
        #expect(PullRequestWindowLens.changes.count(for: pr) == pr.files.count)
        #expect(PullRequestWindowLens.checks.count(for: pr) == pr.checks.count)
        #expect(PullRequestWindowLens.conversation.count(for: pr) == pr.commentTotal)
        #expect(PullRequestWindowLens.commits.count(for: pr) == pr.commits.count)
    }

    @Test func aLensCountsNothingBeforeItsPartIsFetched() {
        var pr = example
        pr.provenance.checks = .notFetched
        pr.provenance.files = .notFetched
        #expect(PullRequestWindowLens.checks.count(for: pr) == nil)
        #expect(PullRequestWindowLens.commits.count(for: pr) == nil)
    }

    @Test func eachFactIsNamedAsTheListsColumnsNameIt() {
        for fact in PullRequestWindowFact.allCases {
            let names = fact.column.title.components(separatedBy: " \u{00B7} ")
            #expect(names.contains(fact.name), "\(fact.name) is a name in the column \(fact.column.title)")
        }
    }

    @Test func mergeIsLeftOutOnceThereIsNothingToMerge() {
        var pr = example
        let open = PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now)
        #expect(PullRequestWindowFact.facts(of: open) == [.opened, .reviewers, .status, .merge, .review, .checks])
        pr.state = .merged
        let merged = PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now)
        #expect(PullRequestWindowFact.facts(of: merged) == [.opened, .reviewers, .status, .review, .checks])
    }

    @Test func checksReadRunningThenFailedThenPassedThenTheRest() {
        func check(_ name: String, _ state: CheckState) -> Check { Check(name: name, state: state, isRequired: false) }
        let checks = [check("lint", .passed), check("e2e", .failed), check("docs", .skipped), check("build", .running),
                      check("deploy", .queued), check("unit", .passed), check("old", .cancelled)]
        #expect(PullRequestWindowChecks.ordered(checks).map(\.name) == ["build", "deploy", "e2e", "lint", "unit", "old", "docs"],
                "running and queued, failed, passed, cancelled, skipped; each in the order the index holds them")
        #expect(PullRequestWindowChecks.ordered(example.checks).count == example.checks.count, "none is lost")
    }

    @Test func aChecksTimeIsHowLongItRanOrHasBeenRunning() {
        let finished = Check(name: "unit", state: .passed, isRequired: true, startedAt: now.addingTimeInterval(-300),
                             finishedAt: now.addingTimeInterval(-205))
        #expect(PullRequestWindowChecks.timeText(finished, now: now) == "1m 35s")
        let running = Check(name: "e2e", state: .running, isRequired: true, startedAt: now.addingTimeInterval(-240))
        #expect(PullRequestWindowChecks.timeText(running, now: now) == "running for 4m")
        #expect(PullRequestWindowChecks.timeText(Check(name: "queued", state: .queued, isRequired: false), now: now) == nil)
        #expect(PullRequestWindowChecks.durationText(45) == "45s")
        #expect(PullRequestWindowChecks.durationText(3840) == "1h 4m")
        #expect(PullRequestWindowChecks.durationText(7200) == "2h")
    }

    @Test func theConversationIsEverythingOldestFirstWithoutTheTimelinesEchoes() {
        let pr = example
        let items = pr.conversation
        #expect(items.map(\.date) == items.map(\.date).sorted(), "oldest first")
        let comments = items.filter { if case .comment = $0 { true } else { false } }
        let reviews = items.filter { if case .review = $0 { true } else { false } }
        let threads = items.filter { if case .thread = $0 { true } else { false } }
        #expect(comments.count == pr.comments.count)
        #expect(reviews.count == pr.reviews.count)
        #expect(threads.count == pr.reviewThreads.count)
        for item in items {
            if case .event(let event) = item {
                #expect(event.kind != .commented && event.kind != .reviewed,
                        "a comment or review is there itself, so its timeline line is not")
            }
        }
        #expect(items.count == pr.comments.count + pr.reviews.count + pr.reviewThreads.count
                + pr.timeline.count { $0.kind != .commented && $0.kind != .reviewed })
    }

    @Test func thingsAtTheSameMomentKeepTheirOrder() {
        let ada = MockCast.adaPark
        let comment = IssueComment(id: "c1", author: ada, body: "First", createdAt: now)
        let review = Review(id: "r1", reviewer: ada, state: .approved, submittedAt: now)
        let event = TimelineEvent(id: "e1", kind: .labelAdded, actor: ada, occurredAt: now, summary: "Ada Park added a label")
        var pr = example
        pr.comments = [comment]
        pr.reviews = [review]
        pr.reviewThreads = []
        pr.timeline = [event]
        #expect(pr.conversation.map(\.id) == ["comment:c1", "review:r1", "event:e1"])
    }

    @Test func aCommitsBodyIsItsMessageAfterTheSubject() {
        let ada = MockCast.adaPark
        let plain = Commit(id: String(repeating: "a", count: 40), message: "Fix the clock", author: ada, authoredAt: now)
        #expect(plain.messageBody.isEmpty)
        let long = Commit(id: String(repeating: "b", count: 40), message: "Fix the clock\n\nUse the injected one.\nCo-authored-by: Sam Rivera\n",
                          author: ada, authoredAt: now)
        #expect(long.subject == "Fix the clock")
        #expect(long.messageBody == "Use the injected one.\nCo-authored-by: Sam Rivera")
    }

    @Test func aPullRequestsCommitsAndOneCommitAndAnIssueHaveAddresses() {
        let api = Repository(fullName: "acme/api")!
        let reference = PullRequestReference(repository: api, number: 4826)
        let hash = "0123456789abcdef0123456789abcdef01234567"
        #expect(GitHubAddress.commits(reference).absoluteString == "https://github.com/acme/api/pull/4826/commits")
        #expect(GitHubAddress.commit(hash, in: reference).absoluteString
                == "https://github.com/acme/api/pull/4826/commits/0123456789abcdef0123456789abcdef01234567")
        #expect(GitHubAddress.issue(4710, in: api).absoluteString == "https://github.com/acme/api/issues/4710")
        let addresses = PullRequestAddresses(example)
        #expect(addresses.commits == GitHubAddress.commits(example.reference))
        #expect(addresses.commit(hash) == GitHubAddress.commit(hash, in: example.reference))
    }
}
