import Foundation
import Testing
@testable import PRInspectorCore

/// The list as a table of tall rows: its columns and what a click on a header does to the sort,
/// the reviewers and their states, faces, the size total, how long ago, the comment total and
/// the last push, a row's cells, and how tall a row is.
@Suite struct PullRequestTableRowTests {
    let now = MockWorld.now
    let ada = Person(login: "ada-park", displayName: "Ada Park")
    let sam = Person(login: "sam-rivera", displayName: "Sam Rivera")
    let lee = Person(login: "lee-chen", displayName: "Lee Chen")
    let max = Person(login: "max-chen", displayName: "Max Chen")
    let security = Team(organization: "acme", slug: "security", members: [])

    func ago(minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    /// An open pull request by Ada Park with nothing on it, to be filled in.
    func pullRequest() -> PullRequest {
        PullRequest(id: "PR_1", repository: Repository(fullName: "acme/web")!, number: 9112,
                    title: "Checkout: move the address form to the new field components", author: ada,
                    baseBranch: "main", headBranch: "ada/address-form", headCommitID: "abc",
                    createdAt: ago(minutes: 60 * 24 * 2), updatedAt: ago(minutes: 30),
                    provenance: .uniform(.mock, fetchedAt: now))
    }

    func review(_ person: Person, _ state: ReviewState, minutes: Double, body: String = "") -> Review {
        Review(id: "\(person.login)-\(minutes)", reviewer: person, state: state, submittedAt: ago(minutes: minutes), body: body)
    }

    // MARK: Columns

    @Test func theColumnsAreF7s() {
        #expect(PullRequestTableColumn.allCases.map(\.title) == [
            "Pull Request", "Size", "Opened", "Reviewers", "Status \u{00B7} Merge", "Review \u{00B7} Comments", "Checks \u{00B7} Last Push",
        ])
        #expect(PullRequestTableColumn.allCases.map(\.sortKey) == [nil, .size, .created, nil, .status, .review, .checks])
        #expect(PullRequestTableColumn.showing(.created) == .opened)
        #expect(PullRequestTableColumn.showing(.updated) == nil, "no column shows when it last changed")
        #expect(PullRequestTableColumn.showing(.merge) == nil, "merge sorts only from the view editor")
    }

    @Test func aHeaderClickPutsItsKeyFirstAndKeepsTheRest() {
        let arrangement = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.size, .ascending)],
                                          grouping: ListGrouping(by: .repository))
        let bySize = arrangement.sortedFromHeader(by: .size)
        #expect(bySize.sortLevels == [ListSortLevel(.size), ListSortLevel(.status)])
        #expect(bySize.grouping == arrangement.grouping)
        let byCreated = arrangement.sortedFromHeader(by: .created)
        #expect(byCreated.sortLevels == [ListSortLevel(.created), ListSortLevel(.status), ListSortLevel(.size, .ascending)])
        #expect(ListArrangement.standard.sortedFromHeader(by: .checks).sortLevels == [ListSortLevel(.checks)])
    }

    @Test func aSecondClickOnTheSameHeaderTurnsItAround() {
        let once = ListArrangement.standard.sortedFromHeader(by: .created)
        let twice = once.sortedFromHeader(by: .created)
        #expect(twice.sortLevels == [ListSortLevel(.created, .ascending)])
        #expect(twice.sortedFromHeader(by: .created).sortLevels == [ListSortLevel(.created, .descending)])
    }

    // MARK: Reviewers

    @Test func reviewersAreWhoActedThenWhoIsAsked() {
        var pr = pullRequest()
        pr.reviewRequests = [
            ReviewRequest(reviewer: .person(lee), requestedAt: ago(minutes: 100)),
            ReviewRequest(reviewer: .team(security), requestedAt: ago(minutes: 100), isCodeOwnerRequest: true),
        ]
        pr.reviews = [
            review(sam, .commented, minutes: 90),
            review(max, .approved, minutes: 80),
            review(sam, .changesRequested, minutes: 70),
        ]
        let reviewers = PullRequestReviewer.of(pr)
        #expect(reviewers.map(\.name.text) == ["sam-rivera", "max-chen", "lee-chen", "@acme/security"])
        #expect(reviewers.map(\.state) == [.changesRequested, .approved, .requested, .requested])
        #expect(reviewers.map(\.isTeam) == [false, false, false, true])
        #expect(PullRequestReviewer.countText(reviewers) == "3 people \u{00B7} 1 team")
    }

    @Test func aCommentAfterAnApprovalLeavesItApproved() {
        var pr = pullRequest()
        pr.reviews = [review(sam, .changesRequested, minutes: 90), review(sam, .approved, minutes: 60), review(sam, .commented, minutes: 30)]
        #expect(PullRequestReviewer.of(pr).map(\.state) == [.approved])
        pr.reviews = [review(lee, .commented, minutes: 90), review(lee, .commented, minutes: 30)]
        #expect(PullRequestReviewer.of(pr).map(\.state) == [.commented])
    }

    @Test func someoneAskedAgainAfterReviewingIsAsked() {
        var pr = pullRequest()
        pr.reviews = [review(sam, .changesRequested, minutes: 90)]
        pr.reviewRequests = [ReviewRequest(reviewer: .person(sam), requestedAt: ago(minutes: 10))]
        let reviewers = PullRequestReviewer.of(pr)
        #expect(reviewers.count == 1)
        #expect(reviewers.first?.state == .requested)
    }

    @Test func theAuthorIsNotTheirOwnReviewer() {
        var pr = pullRequest()
        pr.reviews = [review(ada, .commented, minutes: 20, body: "Answering the questions above")]
        #expect(PullRequestReviewer.of(pr).isEmpty)
        #expect(PullRequestReviewer.countText([]) == nil)
    }

    @Test func reviewersAreNamedByLoginOrShorthand() {
        var pr = pullRequest()
        pr.reviewRequests = [ReviewRequest(reviewer: .person(sam), requestedAt: ago(minutes: 10))]
        let shorthands = Shorthands([Shorthand(kind: .person, target: "sam-rivera", shorthand: "Sam")])
        let reviewer = PullRequestReviewer.of(pr, shorthands: shorthands).first
        #expect(reviewer?.name.text == "Sam")
        #expect(reviewer?.name.fullName == "sam-rivera")
        #expect(PullRequestReviewer.countText(PullRequestReviewer.of(pr)) == "1 person")
    }

    @Test(arguments: PullRequestReviewerState.allCases)
    func everyReviewerStateIsInGitHubsWords(_ state: PullRequestReviewerState) {
        #expect(["Changes requested", "Approved", "Commented", "Requested"].contains(state.name))
    }

    // MARK: Faces

    @Test func facesAreInitialsOnAColorThatStays() {
        #expect(PullRequestFace(person: ada).initials == "AP")
        #expect(PullRequestFace(person: Person(login: "deps-update-bot", displayName: "deps-update-bot", isBot: true)).initials == "DU")
        #expect(PullRequestFace(person: Person(login: "tomwhite", displayName: "tomwhite")).initials == "T")
        #expect(PullRequestFace(team: Team(organization: "acme", slug: "design-systems", members: [])).initials == "DS")
        #expect(PullRequestFace(team: security).kind == .team)
        // The same on every launch, which Swift's own hashing is not.
        #expect(PullRequestFace(person: ada).colorIndex == 2)
        #expect(PullRequestFace(team: security).colorIndex == 0)
        #expect(PullRequestFace(person: Person(login: "Ada-Park", displayName: "Ada")).colorIndex == PullRequestFace(person: ada).colorIndex)
    }

    // MARK: Size

    @Test func sizeIsGitHubsCountOrTheFilesOnceFetched() {
        var pr = pullRequest()
        pr.additions = 127
        pr.deletions = 663
        pr.files = [ChangedFile(path: "a.swift", changeKind: .modified, additions: 1, deletions: 0, patch: nil)]
        #expect(PullRequestSizeTotal(pr).files == 1)
        pr.changedFileCount = 97
        #expect(PullRequestSizeTotal(pr) == PullRequestSizeTotal(files: 97, additions: 127, deletions: 663))
        #expect(PullRequestSizeTotal(pr).words == "97 files changed, 127 lines added and 663 removed")
        #expect(PullRequestSizeTotal(pr).removedText == "\u{2212}663")
        pr.changedFileCount = nil
        pr.provenance.files = .notFetched
        #expect(PullRequestSizeTotal(pr).files == nil, "files not fetched yet are not counted as none")
        #expect(PullRequestSizeTotal(pr).words == "127 lines added and 663 removed")
    }

    // MARK: How long ago

    static let ages: [(TimeInterval, String)] = [
        (20, "just now"), (5 * 60, "5m ago"), (3 * 3600, "3h ago"), (47 * 86400, "47d ago"),
        (59 * 86400, "59d ago"), (300 * 86400, "10mo ago"), (800 * 86400, "2y ago"),
    ]

    @Test(arguments: ages)
    func agesAreShort(_ seconds: TimeInterval, _ text: String) {
        #expect(PullRequestAge.ago(now.addingTimeInterval(-seconds), now: now) == text)
    }

    @Test func aTimeAfterNowIsJustNow() {
        #expect(PullRequestAge.ago(now.addingTimeInterval(60), now: now) == "just now")
    }

    // MARK: Comments and the last push

    @Test func theCommentTotalIsGitHubsOrCountedAsGitHubCounts() {
        var pr = pullRequest()
        pr.comments = [IssueComment(id: "c1", author: sam, body: "Looks close", createdAt: ago(minutes: 30))]
        pr.reviewThreads = [ReviewThread(id: "t1", path: "a.swift", line: 3, quotedLine: "let a = 1", comments: [
            ReviewComment(id: "r1", author: sam, body: "Why?", createdAt: ago(minutes: 20)),
            ReviewComment(id: "r2", author: ada, body: "Because", createdAt: ago(minutes: 10)),
        ])]
        pr.reviews = [review(sam, .commented, minutes: 20, body: "A few questions"), review(lee, .approved, minutes: 5)]
        #expect(pr.commentTotal == 4, "one conversation comment, two on a line, one review with a body")
        pr.commentCount = 136
        #expect(pr.commentTotal == 136)
        pr.commentCount = nil
        pr.provenance.timeline = .notFetched
        #expect(pr.commentTotal == nil)
    }

    @Test func theLastPushIsThePushNotTheLastUpdate() {
        var pr = pullRequest()
        #expect(pr.lastPushAt == nil)
        pr.commits = [Commit(id: String(repeating: "a", count: 40), message: "First", author: ada, authoredAt: ago(minutes: 600))]
        #expect(pr.lastPushAt == ago(minutes: 600))
        pr.timeline = [
            TimelineEvent(id: "e1", kind: .pushedCommits, actor: ada, occurredAt: ago(minutes: 300), summary: ""),
            TimelineEvent(id: "e2", kind: .forcePushed, actor: ada, occurredAt: ago(minutes: 180), summary: ""),
            TimelineEvent(id: "e3", kind: .commented, actor: sam, occurredAt: ago(minutes: 5), summary: ""),
        ]
        #expect(pr.lastPushAt == ago(minutes: 180))
    }

    // MARK: A row

    @Test func aRowHasEveryCell() {
        var pr = pullRequest()
        pr.labels = [Label(name: "checkout", color: "0e8a16"), Label(name: "ui", color: "1d76db")]
        pr.additions = 210
        pr.deletions = 180
        pr.changedFileCount = 14
        pr.commentCount = 1
        pr.reviewRequests = [ReviewRequest(reviewer: .person(sam), requestedAt: ago(minutes: 100))]
        pr.timeline = [TimelineEvent(id: "e1", kind: .pushedCommits, actor: ada, occurredAt: ago(minutes: 180), summary: "")]
        let shorthands = Shorthands([Shorthand(kind: .repository, target: "acme/web", shorthand: "Web")])
        let row = PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now, shorthands: shorthands)
        #expect(row.repository?.text == "Web")
        #expect(row.number == "#9112")
        #expect(row.title == pr.title)
        #expect(row.branches == "ada/address-form \u{2192} main")
        #expect(row.labels == ["checkout", "ui"])
        #expect(row.size == PullRequestSizeTotal(files: 14, additions: 210, deletions: 180))
        #expect(row.authorName.text == "ada-park")
        #expect(row.authorFace.initials == "AP")
        #expect(row.opened == "2d ago")
        #expect(row.reviewers.map(\.state) == [.requested])
        #expect(row.reviewerCount == "1 person")
        #expect(row.comments == "1 comment")
        #expect(row.lastPush == "pushed 3h ago")
        #expect(row.states == pr.states(for: MockCast.viewer))
    }

    @Test func aRowSaysWhatItDoesNotKnowByLeavingItOut() {
        var pr = pullRequest()
        pr.provenance = Provenance(metadata: .notFetched, checks: .notFetched, reviews: .notFetched,
                                   files: .notFetched, threads: .notFetched, timeline: .notFetched)
        let row = PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now)
        #expect(row.comments == nil)
        #expect(row.lastPush == nil)
        #expect(row.size.files == nil)
        pr.commentCount = 0
        #expect(PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now).comments == "No comments")
    }

    // MARK: Heights

    @Test func aRowIsAsTallAsItsTallestCell() {
        let pr = pullRequest()
        let plain = PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now)
        typealias M = PullRequestTableMetrics
        // One line of title and no labels: the Pull Request cell is the tallest.
        #expect(M.rowHeight(plain, titleLines: 1) == M.pullRequestCell(titleLines: 1, hasLabels: false) + M.rowPadding * 2)
        #expect(M.rowHeight(plain, titleLines: 2) == M.pullRequestCell(titleLines: 2, hasLabels: false) + M.rowPadding * 2)
        // A title never takes more than two lines.
        #expect(M.rowHeight(plain, titleLines: 5) == M.rowHeight(plain, titleLines: 2))

        var checked = plain
        checked.states.checks = PullRequestStates.Checks(running: 17, failed: 31, passed: 4)
        checked.lastPush = "pushed 26d ago"
        checked.lastPushAt = ago(minutes: 1)
        #expect(M.rowHeight(checked, titleLines: 1) == M.checksCell(countLines: 3, hasLastPush: true) + M.rowPadding * 2)
        #expect(M.checksCell(countLines: 0, hasLastPush: false) == M.stateLine, "No checks takes one line")
        // A column turned off adds nothing to the row's height; the Pull Request column always counts.
        #expect(M.rowHeight(checked, titleLines: 1, hiding: [.checksAndLastPush]) < M.rowHeight(checked, titleLines: 1))
        #expect(M.rowHeight(checked, titleLines: 1, hiding: Set(PullRequestTableColumn.allCases))
                == M.pullRequestCell(titleLines: 1, hasLabels: false) + M.rowPadding * 2)
    }

    // MARK: The hard set

    @Test func theHardSetsRowsReadAsDrawn() throws {
        let world = MockWorld.hardCases
        func row(_ hardCase: MockHardCase) throws -> PullRequestTableRow {
            let pr = try #require(world.index.pullRequest(hardCase.reference))
            return PullRequestTableRow(pullRequest: pr, states: pr.states(for: world.viewer), now: world.now)
        }
        let many = try row(.manyReviewers)
        #expect(many.reviewerCount == "13 people \u{00B7} 6 teams")
        #expect(many.reviewers.first?.state == .commented, "who has acted comes before who is asked")
        #expect(many.reviewers.contains { $0.name.text == world.viewer.person.login && $0.state == .requested })

        #expect(try row(.lastPushedLongAgo).lastPush == "pushed 26d ago")
        #expect(try row(.hundredsOfFiles).size.files == 412)
        #expect(try row(.repeatedEditsInTestsAndDocs).size.files == 97)
        let tenMonths = try row(.openTenMonths)
        #expect(tenMonths.opened == "10mo ago")
        #expect(try #require(world.index.pullRequest(MockHardCase.openTenMonths.reference)).commentTotal ?? 0 >= 136)
        let stacked = try row(.stacked)
        #expect(stacked.baseBranch != "main", "the top of a stack targets the branch below it")
        #expect(try row(.longBranchIntoOtherTarget).branches.hasSuffix("\u{2192} release/2026.12"))
    }
}
