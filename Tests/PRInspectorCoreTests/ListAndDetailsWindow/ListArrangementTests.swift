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

    // Updated: d, a, b=c (tie), e. Created: e newest. Sizes differ. States set by hand.
    static let a = pr("acme/api", 1, author: ada, created: 10, updated: 2, size: 40)
    static let b = pr("acme/web", 2, author: sam, created: 30, updated: 5, size: 300)
    static let c = pr("acme/api", 3, author: lee, created: 20, updated: 5, size: 40)
    static let d = pr("acme/web", 4, author: ada, created: 40, updated: 1, size: 5)
    static let e = pr("acme/docs", 5, author: sam, created: 1, updated: 8, size: 1000)
    static let all = [a, b, c, d, e]

    static let states: [String: PullRequestStates] = [
        a.id: PullRequestStates(status: .open, merge: .clean, review: .approved, checks: .init(passed: 3)),
        b.id: PullRequestStates(status: .open, merge: .conflicts, review: .reviewRequired, checks: .init(failed: 1, passed: 2)),
        c.id: PullRequestStates(status: .open, merge: .clean, review: .approved, checks: .init(passed: 3)),
        d.id: PullRequestStates(status: .draft, merge: .clean, review: .noRule, checks: .init()),
        e.id: PullRequestStates(status: .open, merge: .behind, review: .reviewRequired, checks: .init(running: 2, passed: 1)),
    ]

    var filterContext: FilterContext {
        FilterContext(viewer: Self.viewer) { pr in Self.states[pr.id] ?? pr.states(for: Self.viewer) }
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
        // Each state in the order of its values, ties falling back to updated: the draft before
        // the open ones for status.
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.status)])) == [4, 1, 3, 2, 5])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.status, .ascending)])) == [1, 3, 2, 5, 4])
        // Merge: clean, conflicts, behind.
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.merge)])) == [4, 1, 3, 2, 5])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.merge, .ascending)])) == [5, 2, 4, 1, 3])
        // Review: approved, changes requested, review required, no rule.
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.review)])) == [1, 3, 2, 5, 4])
        // Checks: running first, then failed, then passed, then none.
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.checks)])) == [5, 2, 1, 3, 4])
        #expect(numbers(ListArrangement(sortLevels: [ListSortLevel(.checks, .ascending)])) == [4, 1, 3, 2, 5])
    }

    @Test func laterLevelsBreakTies() {
        // Merge first: a, c and d are clean. Then size, smallest first: d, then a and c tie at
        // 40. Then created, oldest first: c (20 h) before a (10 h).
        let arrangement = ListArrangement(sortLevels: [ListSortLevel(.merge), ListSortLevel(.size, .ascending),
                                                       ListSortLevel(.created, .ascending)])
        #expect(numbers(arrangement) == [4, 3, 1, 2, 5])
        // Without the third level the fallback decides, and it is the same every time.
        let two = ListArrangement(sortLevels: [ListSortLevel(.merge), ListSortLevel(.size, .ascending)])
        #expect(numbers(two) == [4, 1, 3, 2, 5])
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

    @Test func byEachState() {
        #expect(groups(ListGrouping(by: .status)).map(\.0) == ["Draft", "Open"])
        #expect(groups(ListGrouping(by: .status)).map(\.1) == [[4], [1, 3, 2, 5]])
        let merge = groups(ListGrouping(by: .merge))
        #expect(merge.map(\.0) == ["Clean", "Conflicts", "Behind"])
        #expect(merge[0].1 == [4, 1, 3])
        #expect(groups(ListGrouping(by: .merge, order: .name)).map(\.0) == ["Behind", "Clean", "Conflicts"])
        #expect(groups(ListGrouping(by: .merge, order: .count)).map(\.0) == ["Clean", "Behind", "Conflicts"])
        #expect(groups(ListGrouping(by: .review)).map(\.0) == ["Approved", "Review required", "No rule"])
        // Checks group by which counts are not zero, so each group says all its checks have.
        #expect(groups(ListGrouping(by: .checks)).map(\.0) == ["Running, passed", "Failed, passed", "Passed", "No checks"])
        let ids = ListArrangement(grouping: ListGrouping(by: .checks)).arranged(Self.all, context: context).groups?.map(\.id)
        #expect(ids == ["checks:running-passed", "checks:failed-passed", "checks:passed", "checks:none"])
    }

    @Test func mergedAndClosedGroupLastByMerge() {
        var merged = Self.pr("acme/api", 9, created: 50, updated: 3)
        merged.state = .merged
        let arranged = ListArrangement(grouping: ListGrouping(by: .merge)).arranged(Self.all + [merged], context: context)
        #expect(arranged.groups?.last?.title == "Not open")
        #expect(arranged.groups?.last?.id == "merge:none")
    }

    @Test func theCountIsOfPullRequestsNotGroups() {
        let arranged = ListArrangement(grouping: ListGrouping(by: .repository)).arranged(Self.all, context: context)
        #expect(arranged.count == 5)
        #expect(arranged.pullRequests.map(\.number) == [1, 3, 5, 4, 2])
        #expect(arranged.group(containing: Self.e.id)?.title == "acme/docs")
        #expect(arranged.groups?.first?.accessibilityLabel == "acme/api, 2 pull requests")
    }

    @Test func aRowLeavesOutTheRepositoryItsHeadingSays() {
        let states = Self.a.states(for: Self.viewer)
        func row(_ grouping: ListGroupKey) -> PullRequestTableRow {
            PullRequestTableRow(pullRequest: Self.a, states: states, now: Self.base,
                                omitting: ListArrangement(grouping: ListGrouping(by: grouping)).rowOmits)
        }
        #expect(row(.none).repository?.text == "acme/api")
        #expect(row(.repository).repository == nil)
        #expect(row(.repository).number == "#1")
        // Grouped by author, the Opened column stays whole.
        #expect(row(.author).repository?.text == "acme/api")
        #expect(row(.author).authorName.text == Self.a.author.login)
        #expect(row(.status).repository?.text == "acme/api")
        #expect(row(.checks).repository?.text == "acme/api")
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
        #expect(arranged.words == "Sorted by Status, draft first, then Updated, oldest first. Grouped by Repository, the most pull requests first, starting closed.")
        #expect(ListSortLevel(.size).words == "Size of Change, largest first")
        #expect(ListSortLevel(.size, .ascending).words == "Size of Change, smallest first")
        #expect(ListSortLevel(.created).words == "Created, newest first")
        #expect(ListSortLevel(.status, .ascending).words == "Status, closed first")
        #expect(ListSortLevel(.checks).words == "Checks, running first")
        #expect(ListSortLevel(.merge, .ascending).words == "Merge, not open first")
        #expect(ListGrouping(by: .status).words == "Grouped by Status, in the order of their values, starting open")
        #expect(ListGrouping(by: .author).words == "Grouped by Author, in name order, starting open")
    }

    @Test func eachGroupingHasItsOrdersAndADefault() {
        for key in ListGroupKey.allCases where key != .none {
            #expect(key.orders.contains(key.defaultOrder))
            #expect(key.orders.contains(.natural) == key.isState)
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
