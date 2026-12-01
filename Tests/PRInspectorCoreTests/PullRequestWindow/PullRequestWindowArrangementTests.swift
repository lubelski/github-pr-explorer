import Foundation
import Testing
@testable import PRInspectorCore

/// The pull request window as a main area and a sidebar (Figma row G.4): which tab is in which
/// area and chosen there, whether the sidebar shows and how wide it is, kept as window state.
@Suite struct PullRequestWindowArrangementTests {
    typealias Arrangement = PullRequestWindowArrangement

    /// A suite of its own, never the app's defaults.
    private func isolatedDefaults() -> (UserDefaults, String) {
        let name = "pr-inspector-arrangement-test-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func aFirstWindowHasDescriptionInTheSidebarAndTheRestInTheMainArea() {
        let first = Arrangement.firstChoice
        #expect(first.tabs(in: .main) == [.changes, .checks, .conversation, .commits])
        #expect(first.tabs(in: .sidebar) == [.description])
        #expect(first.chosen(in: .main) == .changes)
        #expect(first.chosen(in: .sidebar) == .description)
        #expect(first.showsSidebar)
        #expect(!first.showsFiles)
        #expect(first.sidebarWidth == nil)
        #expect(first.isVisible(.changes) && first.isVisible(.description) && !first.isVisible(.checks))
    }

    @Test func aTabDraggedToTheOtherStripLivesThereAndIsChosen() throws {
        let moved = try #require(Arrangement.firstChoice.moving(.checks, to: .sidebar, at: 1))
        #expect(moved.tabs(in: .sidebar) == [.description, .checks], "after Description, as G.4 draws it")
        #expect(moved.tabs(in: .main) == [.changes, .conversation, .commits])
        #expect(moved.chosen(in: .sidebar) == .checks)
        #expect(moved.chosen(in: .main) == .changes, "the main area keeps its choice")
        #expect(moved.area(of: .checks) == .sidebar)
        let back = try #require(moved.moving(.checks, to: .main, at: 1))
        #expect(back.tabs(in: .main) == [.changes, .checks, .conversation, .commits])
        #expect(back.chosen(in: .main) == .checks)
        #expect(back.chosen(in: .sidebar) == .description, "the sidebar chooses the tab before the one that left")
    }

    @Test func theAreaATabLeftChoosesTheOneBeforeIt() throws {
        let onCommits = Arrangement.firstChoice.choosing(.commits)
        let moved = try #require(onCommits.moving(.commits, to: .sidebar))
        #expect(moved.chosen(in: .main) == .conversation)
        let onChanges = try #require(Arrangement.firstChoice.moving(.changes, to: .sidebar))
        #expect(onChanges.chosen(in: .main) == .checks, "the first tab left, so the new first")
    }

    @Test func theMainAreasLastTabCannotLeave() throws {
        var arrangement = Arrangement.firstChoice
        for lens in [PullRequestWindowLens.checks, .conversation, .commits] {
            arrangement = try #require(arrangement.moving(lens, to: .sidebar))
        }
        #expect(arrangement.tabs(in: .main) == [.changes])
        #expect(!arrangement.canMove(.changes, to: .sidebar))
        #expect(arrangement.moving(.changes, to: .sidebar) == nil, "refused, so the main area is never empty")
        #expect(arrangement.canMove(.changes, to: .main), "it can still move within its own strip")
    }

    @Test func theSidebarsLastTabMayLeaveAndTheSidebarHides() throws {
        let emptied = try #require(Arrangement.firstChoice.moving(.description, to: .main, at: 0))
        #expect(emptied.tabs(in: .sidebar).isEmpty)
        #expect(!emptied.showsSidebar, "nothing in it to show")
        #expect(emptied.chosen(in: .sidebar) == nil)
        #expect(emptied.tabs(in: .main) == [.description, .changes, .checks, .conversation, .commits])
        #expect(emptied.chosen(in: .main) == .description)
        let shown = emptied.togglingSidebar()
        #expect(shown.showsSidebar)
        #expect(shown.tabs(in: .sidebar) == [.description], "the toggle brings it back holding Description")
        #expect(shown.chosen(in: .main) == .changes)
    }

    @Test func aTabDroppedBesideItselfStaysAndOtherwiseReorders() throws {
        let first = Arrangement.firstChoice
        #expect(first.moving(.checks, to: .main, at: 1)?.tabs(in: .main) == first.tabs(in: .main), "just before itself")
        #expect(first.moving(.checks, to: .main, at: 2)?.tabs(in: .main) == first.tabs(in: .main), "just after itself")
        #expect(first.moving(.checks, to: .main, at: 4)?.tabs(in: .main) == [.changes, .conversation, .commits, .checks])
        #expect(first.moving(.commits, to: .main, at: 0)?.tabs(in: .main) == [.commits, .changes, .checks, .conversation])
    }

    @Test func choosingATabInAHiddenSidebarShowsIt() {
        let hidden = Arrangement.firstChoice.togglingSidebar()
        #expect(!hidden.showsSidebar)
        #expect(!hidden.isVisible(.description))
        let chosen = hidden.choosing(.description)
        #expect(chosen.showsSidebar, "Command-1 reaches Description wherever it lives")
        #expect(chosen.isVisible(.description))
        #expect(hidden.choosing(.checks).showsSidebar == false, "a main area tab leaves the sidebar as it was")
        #expect(PullRequestWindowLens.allCases.map(\.commandNumber) == [1, 2, 3, 4, 5])
    }

    @Test func theDropPositionIsBeforeTheFirstTabWhoseMiddleIsPast() {
        let middles: [Double] = [50, 140, 240]
        #expect(PullRequestWindowTabDrop.position(atX: 10, middles: middles) == 0)
        #expect(PullRequestWindowTabDrop.position(atX: 100, middles: middles) == 1)
        #expect(PullRequestWindowTabDrop.position(atX: 300, middles: middles) == 3)
        #expect(PullRequestWindowTabDrop.position(atX: 10, middles: []) == 0)
    }

    @Test func theSidebarKeepsItsWidthWhereItFitsAndGivesWayToTheMainArea() {
        typealias Widths = PullRequestWindowAreaWidths
        #expect(Widths.sidebar(wanted: nil, in: 1440, handle: 9) == Widths.sidebarFirstWidth(for: 1440))
        #expect(Widths.sidebar(wanted: nil, in: 900, handle: 9) == 340, "it fits at the window's least width")
        #expect(Widths.sidebar(wanted: 700, in: 1440, handle: 9) == 700)
        #expect(Widths.sidebar(wanted: 700, in: 900, handle: 9) == 900 - 9 - Widths.mainLeast, "the main area keeps its least")
        #expect(Widths.sidebar(wanted: 100, in: 1440, handle: 9) == Widths.sidebarLeast)
    }

    @Test func theLastArrangementLeftIsTheNextWindows() throws {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(Arrangement.remembered(in: defaults) == .firstChoice, "nothing left yet")
        let left = try #require(Arrangement.firstChoice.moving(.changes, to: .sidebar))
            .choosing(.conversation).withSidebarWidth(480).showingFiles(true)
        left.remember(in: defaults)
        #expect(Arrangement.remembered(in: defaults) == left)
        let data = try #require(defaults.data(forKey: Arrangement.rememberedKey))
        #expect(String(decoding: data, as: UTF8.self)
                == #"{"main":["checks","conversation","commits"],"mainChoice":"conversation","showsFiles":true,"showsSidebar":true,"#
                + #""sidebar":["description","changes"],"sidebarChoice":"changes","sidebarWidth":480}"#)
    }

    @Test func aWindowLeftWithThePanelsOpensAsAFirstWindow() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data(#"{"description":{"floats":false,"isShown":false},"files":{"floats":true,"isShown":true},"lens":"conversation"}"#.utf8),
                     forKey: Arrangement.rememberedKey)
        #expect(Arrangement.remembered(in: defaults) == .firstChoice)
    }

    @Test func somethingUnreadableOpensAsAFirstWindow() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        func reads(_ json: String) -> Arrangement {
            defaults.set(Data(json.utf8), forKey: Arrangement.rememberedKey)
            return Arrangement.remembered(in: defaults)
        }
        #expect(reads(#"{"main":["changes","checks","conversation","timeline"],"mainChoice":"changes","showsSidebar":true,"sidebar":["description"],"sidebarChoice":"description"}"#)
                == .firstChoice, "a lens that no longer exists")
        #expect(reads(#"{"main":["changes","checks","conversation"],"mainChoice":"changes","showsSidebar":true,"sidebar":["description"],"sidebarChoice":"description"}"#)
                == .firstChoice, "a lens missing")
        #expect(reads(#"{"main":["changes","checks","conversation","commits","changes"],"mainChoice":"changes","showsSidebar":true,"sidebar":["description"],"sidebarChoice":"description"}"#)
                == .firstChoice, "a lens twice")
        #expect(reads(#"{"main":[],"mainChoice":"changes","showsSidebar":true,"sidebar":["description","changes","checks","conversation","commits"],"sidebarChoice":"description"}"#)
                == .firstChoice, "an empty main area")
        #expect(reads(#"{"main":["changes","checks","conversation","commits"],"mainChoice":"description","showsSidebar":true,"sidebar":["description"],"sidebarChoice":"description"}"#)
                == .firstChoice, "a choice that is not in its area")
        defaults.set("changes", forKey: Arrangement.rememberedKey)
        #expect(Arrangement.remembered(in: defaults) == .firstChoice, "not the arrangement at all")
    }

    @Test func theDiffModeAndTheArrangementAreKeptApart() {
        let (defaults, name) = isolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        DiffMode.inline.remember(in: defaults)
        Arrangement.firstChoice.choosing(.checks).remember(in: defaults)
        #expect(DiffMode.remembered(in: defaults) == .inline)
        #expect(Arrangement.remembered(in: defaults).chosen(in: .main) == .checks)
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
