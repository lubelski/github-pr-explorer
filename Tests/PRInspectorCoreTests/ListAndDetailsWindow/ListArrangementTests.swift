import Foundation
import Testing
@testable import PRInspectorCore

/// Sorting and grouping a list (`ListArrangement.arranged`), which groups are open
/// (`ListGroupDisclosure`), and the plain words for both.
@Suite struct ListArrangementTests {
    static let base = Date(timeIntervalSince1970: 1_764_000_000)
    static let ada = Person(login: "ada-park", displayName: "Ada Park")
    static let sam = Person(login: "sam-rivera", displayName: "Sam Rivera")
    static let lee = Person(login: "lee-chen", displayName: "Lee Chen")
    static let viewer = Viewer(person: sam, teams: [])

    /// A placeholder pull request: `hours` old when opened and `updated` hours ago when last
    /// changed, with `size` lines changed.
    static func pr(_ repository: String, _ number: Int, author: Person = ada, created: Double, updated: Double, size: Int = 0) -> PullRequest {
        PullRequest(id: "\(repository)#\(number)", repository: Repository(fullName: repository)!, number: number, title: "Change \(number)",
                    author: author, headBranch: "change-\(number)", headCommitID: "abc\(number)",
                    createdAt: base.addingTimeInterval(-created * 3600), updatedAt: base.addingTimeInterval(-updated * 3600),
                    additions: size / 2, deletions: size - size / 2, provenance: .uniform(.mock, fetchedAt: base))
    }

    // Updated: d, a, b=c (tie), e. Created: e newest. Sizes differ. Statuses set by hand.
    static let a = pr("acme/api", 1, author: ada, created: 10, updated: 2, size: 40)
    static let b = pr("acme/web", 2, author: sam, created: 30, updated: 5, size: 300)
    static let c = pr("acme/api", 3, author: lee, created: 20, updated: 5, size: 40)
    static let d = pr("acme/web", 4, author: ada, created: 40, updated: 1, size: 5)
    static let e = pr("acme/docs", 5, author: sam, created: 1, updated: 8, size: 1000)
    static let all = [a, b, c, d, e]

    static let statuses: [String: StatusSentence.Badge] = [
        a.id: .ready, b.id: .mergeConflicts, c.id: .ready, d.id: .draft, e.id: .waitingOnReview,
    ]

    static func badge(_ pr: PullRequest) -> StatusSentence.Badge { statuses[pr.id] ?? .ready }

    var filterContext: FilterContext {
        FilterContext(viewer: Self.viewer) { pr in
            var sentence = pr.statusSentence(for: Self.viewer, now: Self.base)
            sentence.state = Self.badge(pr).states[0]
            return sentence
        }
    }

    var context: ListArrangementContext { ListArrangementContext(filter: filterContext) }

    func numbers(_ arrangement: ListArrangement, _ pullRequests: [PullRequest] = all) -> [Int] {
        arrangement.sorted(pullRequests, context: filterContext).map(\.number)
    }

    // MARK: Sorting

    @Test func noLevelsIsTodaysOrder() {
        // Most recently updated first, then by repository and number: b (acme/web) after c (acme/api).
        #expect(numbers(.standard) == [4, 1, 3, 2, 5])
        // And it is the index's own order, whatever order they come in.
        let index = InMemoryPullRequestIndex(pullRequests: Self.all.reversed(), viewer: Self.viewer)
        #expect(ListArrangement.standard.sorted(Self.all.shuffled(), context: filterContext) == index.allPullRequests)
    }

    @Test func eachKeyAndDirection() {
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.updated)])) == [4, 1, 3, 2, 5])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.updated, .ascending)])) == [5, 3, 2, 1, 4])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.created)])) == [5, 1, 3, 2, 4])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.created, .ascending)])) == [4, 2, 3, 1, 5])
        // Size: a and c tie at 40 and fall back to updated (equal) then reference: acme/api#1, #3.
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.size)])) == [5, 2, 1, 3, 4])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.size, .ascending)])) == [4, 1, 3, 2, 5])
        // Status, most urgent first, in the order of urgency, not the precedence: conflicts,
        // waiting on review, the two ready ones, which fall back to updated, then the draft.
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.status)])) == [2, 5, 1, 3, 4])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.status, .ascending)])) == [4, 1, 3, 5, 2])
    }

    @Test func laterLevelsBreakTies() {
        // Status first: a and c are both ready. Then size, smallest first: a and c tie at 40.
        // Then created, oldest first: c (20 h) before a (10 h).
        let arrangement = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.size, .ascending),
                                                       ListSortLevel(.created, .ascending)])
        #expect(numbers(arrangement) == [2, 5, 3, 1, 4])
        // Without the third level the fallback decides, and it is the same every time.
        let two = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.size, .ascending)])
        #expect(numbers(two) == [2, 5, 1, 3, 4])
    }

    @Test func theFallbackIsStableWhateverTheInputOrder() {
        // b and c tie on updated; with a level that ties them too, they still come out c, b.
        let tied = ListArrangement(sortLevels: [ListSortLevel(.updated)])
        for _ in 0..<20 {
            let shuffled = Self.all.shuffled()
            #expect(tied.sorted(shuffled, context: filterContext).map(\.number) == [4, 1, 3, 2, 5])
            #expect(ListArrangement.standard.sorted(shuffled, context: filterContext).map(\.number) == [4, 1, 3, 2, 5])
        }
    }

    // MARK: Grouping

    func groups(_ grouping: ListGrouping, sort: [ListSortLevel] = []) -> [(String, [Int])] {
        let arranged = ListArrangement(sortLevels: sort, grouping: grouping).arranged(Self.all, context: context)
        return (arranged.groups ?? []).map { ($0.title, $0.pullRequests.map(\.number)) }
    }

    @Test func notGroupedHasNoGroups() {
        let arranged = ListArrangement.standard.arranged(Self.all, context: context)
        #expect(arranged.groups == nil)
        #expect(arranged.count == 5)
        #expect(arranged.pullRequests.map(\.number) == [4, 1, 3, 2, 5])
    }

    @Test func byRepository() {
        let named = groups(ListGrouping(by: .repository))
        #expect(named.map(\.0) == ["acme/api", "acme/docs", "acme/web"])
        #expect(named.map(\.1) == [[1, 3], [5], [4, 2]])
        // Most pull requests first, ties in name order.
        #expect(groups(ListGrouping(by: .repository, order: .count)).map(\.0) == ["acme/api", "acme/web", "acme/docs"])
        // The sort applies inside each group.
        #expect(groups(ListGrouping(by: .repository), sort: [ListSortLevel(.size)]).map(\.1) == [[1, 3], [5], [2, 4]])
    }

    @Test func byRepositoryUsesShorthandsForNamesAndTheirOrder() {
        let shorthands = Shorthands([Shorthand(kind: .repository, target: "acme/web", shorthand: "Apex")])
        let arranged = ListArrangement(grouping: ListGrouping(by: .repository))
            .arranged(Self.all, context: ListArrangementContext(filter: filterContext, shorthands: shorthands))
        #expect(arranged.groups?.map(\.title) == ["acme/api", "acme/docs", "Apex"])
        #expect(arranged.groups?.map(\.id) == ["repository:acme/api", "repository:acme/docs", "repository:acme/web"])
    }

    @Test func byAuthor() {
        // The signed-in person first, named You, then by name.
        let named = groups(ListGrouping(by: .author))
        #expect(named.map(\.0) == ["You", "Ada Park", "Lee Chen"])
        #expect(named.map(\.1) == [[2, 5], [4, 1], [3]])
        let counted = groups(ListGrouping(by: .author, order: .count))
        #expect(counted.map(\.0) == ["You", "Ada Park", "Lee Chen"])
    }

    @Test func byStatus() {
        let ordered = groups(ListGrouping(by: .status))
        #expect(ordered.map(\.0) == ["Merge conflicts", "Waiting on review", "Ready to merge", "Draft"])
        #expect(ordered[2].1 == [1, 3])
        #expect(groups(ListGrouping(by: .status, order: .name)).map(\.0) == ["Draft", "Merge conflicts", "Ready to merge", "Waiting on review"])
        #expect(groups(ListGrouping(by: .status, order: .count)).map(\.0) == ["Ready to merge", "Draft", "Merge conflicts", "Waiting on review"])
    }

    @Test func theCountIsOfPullRequestsNotGroups() {
        let arranged = ListArrangement(grouping: ListGrouping(by: .repository)).arranged(Self.all, context: context)
        #expect(arranged.count == 5)
        #expect(arranged.pullRequests.map(\.number) == [1, 3, 5, 4, 2])
        #expect(arranged.group(containing: Self.e.id)?.title == "acme/docs")
        #expect(arranged.groups?.first?.accessibilityLabel == "acme/api, 2 pull requests")
    }

    @Test func aRowLeavesOutWhatItsHeadingSays() {
        let status = StatusSentence(pullRequest: Self.a, viewer: Self.viewer, now: Self.base)
        func line(_ grouping: ListGroupKey) -> String {
            ListAndDetailsRow(pullRequest: Self.a, status: status, now: Self.base,
                              omitting: ListArrangement(grouping: ListGrouping(by: grouping)).rowOmits).whoAndWhere
        }
        #expect(line(.none) == "acme/api #1 \u{00B7} Ada Park")
        #expect(line(.repository) == "#1 \u{00B7} Ada Park")
        #expect(line(.author) == "acme/api #1")
        #expect(line(.status) == "acme/api #1 \u{00B7} Ada Park")
    }

    // MARK: Which groups are open

    @Test func groupsStartAsTheListSaysAndRememberClicks() {
        var disclosure = ListGroupDisclosure()
        let open = ListGrouping(by: .repository), closed = ListGrouping(by: .repository, startsOpen: false)
        #expect(disclosure.isOpen("repository:acme/api", in: "mine", grouping: open))
        #expect(!disclosure.isOpen("repository:acme/api", in: "mine", grouping: closed))
        disclosure.toggle("repository:acme/api", in: "mine", grouping: open)
        #expect(!disclosure.isOpen("repository:acme/api", in: "mine", grouping: open))
        // Remembered by list and group: another list, or another group, is as it starts.
        #expect(disclosure.isOpen("repository:acme/api", in: "pull-requests", grouping: open))
        #expect(disclosure.isOpen("repository:acme/web", in: "mine", grouping: open))
    }

    @Test func theSelectionIsShownWhenItsGroupOnlyStartedClosed() {
        let closed = ListGrouping(by: .repository, startsOpen: false)
        let arranged = ListArrangement(grouping: closed).arranged(Self.all, context: context)
        var disclosure = ListGroupDisclosure()
        let revealed1 = disclosure.revealSelection(Self.e.id, in: arranged, listID: "mine", grouping: closed)
        #expect(revealed1)
        #expect(disclosure.isOpen("repository:acme/docs", in: "mine", grouping: closed))
        #expect(!disclosure.isOpen("repository:acme/api", in: "mine", grouping: closed))
        // A group the person closed stays closed, selection or not.
        disclosure.set(false, "repository:acme/docs", in: "mine")
        let revealed2 = disclosure.revealSelection(Self.e.id, in: arranged, listID: "mine", grouping: closed)
        #expect(!revealed2)
        #expect(!disclosure.isOpen("repository:acme/docs", in: "mine", grouping: closed))
        // Groups that start open need nothing.
        var other = ListGroupDisclosure()
        let revealed3 = other.revealSelection(Self.e.id, in: arranged, listID: "mine", grouping: ListGrouping(by: .repository))
        #expect(!revealed3)
        let revealed4 = other.revealSelection(nil, in: arranged, listID: "mine", grouping: closed)
        #expect(!revealed4)
    }

    // MARK: Plain words

    @Test func plainWords() {
        #expect(ListArrangement.standard.words == "Sorted most recently updated first. Not grouped.")
        let arranged = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.updated, .ascending)],
                                       grouping: ListGrouping(by: .repository, order: .count, startsOpen: false))
        #expect(arranged.words == "Sorted by Status, most urgent first, then Updated, oldest first. Grouped by Repository, the most pull requests first, starting closed.")
        #expect(ListSortLevel(.size).words == "Size of Change, largest first")
        #expect(ListSortLevel(.size, .ascending).words == "Size of Change, smallest first")
        #expect(ListSortLevel(.created).words == "Created, newest first")
        #expect(ListSortLevel(.status, .ascending).words == "Status, least urgent first")
        #expect(ListGrouping(by: .status).words == "Grouped by Status, in status order, starting open")
        #expect(ListGrouping(by: .author).words == "Grouped by Author, in name order, starting open")
    }

    @Test func eachGroupingHasItsOrdersAndADefault() {
        for key in ListGroupKey.allCases where key != .none {
            #expect(key.orders.contains(key.defaultOrder))
            #expect(key.orders.contains(.status) == (key == .status))
        }
        #expect(ListGroupKey.none.orders.isEmpty)
    }
}

/// What the list's header and the window's list take from the chosen list.
@Suite struct ListArrangementStateTests {
    @Test func theHeaderLineAddsTheDescription() {
        var mine = SavedFilter.mine
        mine.description = "What I opened"
        mine.arrangement = ListArrangement(grouping: ListGrouping(by: .author))
        var state = ListFilterState(lists: [.everything, .needsMyReview, mine], chosenID: mine.id)
        #expect(state.headerLine(matching: 12, open: 218) == "12 pull requests \u{00B7} What I opened")
        #expect(state.arrangement.grouping.by == .author)
        state.choose(SavedFilter.needsMyReview.id)
        #expect(state.headerLine(matching: 53, open: 218) == "53 pull requests", "no description, the line as before")
        #expect(state.arrangement.isStandard)
        // Pull Requests' own arrangement comes with it, and a filtered count still reads "of".
        state.takeIn([.everything(arranged: ListArrangement(sortLevels: [ListSortLevel(.size)])), .needsMyReview, mine])
        state.choose(SavedFilter.pullRequestsID)
        state.apply(PullRequestFilter([FilterCondition(field: .author, values: ["@me"])]))
        #expect(state.headerLine(matching: 12, open: 218) == "12 of 218 pull requests")
        #expect(state.arrangement.sortLevels == [ListSortLevel(.size)])
    }
}

/// The order of urgency that sorting and grouping by status use, apart from the precedence.
@Suite struct StatusUrgencyOrderTests {
    @Test func everyStatusHasOnePlace() {
        // A new status fails here until it is given a place in the order.
        let order = StatusSentence.Badge.urgencyOrder
        #expect(order.count == StatusSentence.Badge.allCases.count)
        #expect(Set(order) == Set(StatusSentence.Badge.allCases))
    }

    @Test func blockedFirstThenWaitingThenFineOrParked() {
        #expect(StatusSentence.Badge.urgencyOrder == [
            .mergeConflicts, .checkFailed, .changesRequested, .threads, .failing, .behind,
            .needsReviewer, .waitingOnReview, .running, .ready, .merging, .draft, .merged, .closed,
        ])
        #expect(StatusSentence.Badge.mergeConflicts.urgencyRank == 0)
        // The precedence, which picks the one status shown, is left as it was.
        #expect(StatusSentence.Badge.allCases.first == .draft)
    }
}
