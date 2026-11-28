import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// Starred on Top and the order title rows are dragged into: `ListOrdering` and the parts of
/// `ListTree` that use it.
@Suite struct ListOrderingTests {
    let world = MockWorld.standard
    var open: [PullRequest] { world.pullRequests.filter { $0.state == .open } }

    func status(_ pr: PullRequest) -> StatusSentence { pr.statusSentence(for: world.viewer, now: world.now) }

    func tree(_ grouping: ListGrouping, _ ordering: ListOrdering = .standard) -> ListTree {
        ListTree(grouping: grouping, pullRequests: open, viewer: world.viewer, status: status, ordering: ordering)
    }

    let orgThenRepository = ListGrouping(.organization, then: .repository)
    let starredWeb = Stars([.repository("acme/web")])

    var everyGrouping: [ListGrouping] {
        [.none] + ListGrouping.Property.allCases.flatMap { first in
            [ListGrouping(first)] + first.secondLevelChoices.map { ListGrouping(first, then: $0) }
        }
    }

    func names(_ groups: [ListGroup]) -> [String] { groups.map(\.orderKey) }

    // MARK: Nothing changes without it

    /// With Starred on Top off and no order, every grouping draws exactly the rows it drew
    /// before, even with stars set.
    @Test func theStandardOrderingChangesNothing() {
        for grouping in everyGrouping {
            let before = ListTree(grouping: grouping, pullRequests: open, viewer: world.viewer, status: status)
            let after = tree(grouping, ListOrdering(starredOnTop: false, stars: starredWeb))
            #expect(before.rows(closed: []).map(\.id) == after.rows(closed: []).map(\.id), "\(grouping)")
            #expect(after.rows(closed: []).allSatisfy { !$0.startsAfterStarred })
        }
    }

    // MARK: Starred on Top

    @Test func starredRepositoriesComeFirstInsideTheirOrganization() throws {
        let stars = Stars([.repository("acme/web"), .repository("globex/docs")])
        let tree = tree(orgThenRepository, ListOrdering(starredOnTop: true, stars: stars))
        // Organizations keep their order: acme does not rise or fall for a starred repository.
        #expect(names(tree.groups) == ["acme", "globex"])
        let acme = try #require(tree.groups.first)
        #expect(names(acme.children) == ["acme/web", "acme/api", "acme/docs", "acme/infra"])
        #expect(acme.children.map(\.isStarred) == [true, false, false, false])
        #expect(acme.children.map(\.startsAfterStarred) == [false, true, false, false])
        let globex = tree.groups[1]
        #expect(names(globex.children) == ["globex/docs", "globex/billing"])
        // The line is drawn above the first of the rest, as a row of the list.
        let rows = tree.rows(closed: [])
        let marked = rows.filter(\.startsAfterStarred).map(\.id)
        #expect(marked == [.group("organization:acme|repository:acme/api"), .group("organization:globex|repository:globex/billing")])
    }

    @Test func aBandWithNothingStarredHasNoLine() {
        let tree = tree(orgThenRepository, ListOrdering(starredOnTop: true, stars: .none))
        #expect(tree.rows(closed: []).allSatisfy { !$0.startsAfterStarred })
        #expect(tree.rows(closed: []).map(\.id) == self.tree(orgThenRepository).rows(closed: []).map(\.id))
    }

    @Test func repositoriesAtTheTopLevelAreStarredFirstToo() {
        let tree = tree(ListGrouping(.repository), ListOrdering(starredOnTop: true, stars: starredWeb))
        #expect(tree.groups.first?.orderKey == "acme/web")
        #expect(tree.groups.dropFirst().first?.startsAfterStarred == true)
    }

    @Test func aFlatListPutsPullRequestsFromStarredRepositoriesFirst() throws {
        let plain = tree(.none)
        let tree = tree(.none, ListOrdering(starredOnTop: true, stars: starredWeb))
        let starredCount = open.count { $0.repository.fullName == "acme/web" }
        #expect(starredCount > 0)
        #expect(tree.ordered.prefix(starredCount).allSatisfy { $0.repository.fullName == "acme/web" })
        #expect(tree.ordered.dropFirst(starredCount).allSatisfy { $0.repository.fullName != "acme/web" })
        // Each band keeps the order the list had.
        #expect(tree.ordered.filter { $0.repository.fullName == "acme/web" }.map(\.id)
                == plain.ordered.filter { $0.repository.fullName == "acme/web" }.map(\.id))
        let rows = tree.rows(closed: [])
        #expect(rows.filter(\.startsAfterStarred).map(\.id) == [.pullRequest(tree.ordered[starredCount].id)])
    }

    @Test func notGroupedByRepositoryPullRequestsAreStarredFirstInsideEachGroup() throws {
        let tree = tree(ListGrouping(.author), ListOrdering(starredOnTop: true, stars: starredWeb))
        // Groups keep their order.
        #expect(names(tree.groups) == names(self.tree(ListGrouping(.author)).groups))
        var lines = 0
        for group in tree.groups {
            let flags = group.pullRequests.map { $0.repository.fullName == "acme/web" }
            // Every starred one before every other.
            #expect(flags == flags.sorted { $0 && !$1 }, "\(group.id)")
            if flags.contains(true) && flags.contains(false) { lines += 1 }
        }
        #expect(lines > 0)
        #expect(tree.rows(closed: []).filter(\.startsAfterStarred).count == lines)
    }

    @Test func groupedByRepositoryBelowAnotherLevelTheRepositoriesMove() throws {
        let tree = tree(ListGrouping(.status, then: .repository), ListOrdering(starredOnTop: true, stars: starredWeb))
        for status in tree.groups where status.children.contains(where: { $0.orderKey == "acme/web" }) {
            #expect(status.children.first?.orderKey == "acme/web")
        }
    }

    // MARK: A dragged order

    @Test func anOrderOfOneKindAppliesWhereverItsRowsAppear() throws {
        let ordering = ListOrdering(groupOrder: [.repository: ["acme/web", "ACME/API"]])
        let nested = tree(orgThenRepository, ordering)
        // Named ones first in their order, ignoring case, then the rest by name.
        #expect(names(nested.groups[0].children) == ["acme/web", "acme/api", "acme/docs", "acme/infra"])
        #expect(names(nested.groups[1].children) == ["globex/billing", "globex/docs"])
        let top = tree(ListGrouping(.repository), ordering)
        #expect(Array(names(top.groups).prefix(2)) == ["acme/web", "acme/api"])
    }

    @Test func organizationsAuthorsAndStatusesTakeAnOrderToo() {
        #expect(names(tree(orgThenRepository, ListOrdering(groupOrder: [.organization: ["globex"]])).groups) == ["globex", "acme"])
        let statuses = names(tree(ListGrouping(.status)).groups)
        let last = statuses.last!
        #expect(names(tree(ListGrouping(.status), ListOrdering(groupOrder: [.status: [last]])).groups).first == last)
        let authors = names(tree(ListGrouping(.author)).groups)
        #expect(names(tree(ListGrouping(.author), ListOrdering(groupOrder: [.author: [authors[2]]])).groups).first == authors[2])
    }

    @Test func anOrderFromAViewDropsKindsTheListDoesNotKnow() {
        let view = SavedFilterView(groupBy: ["organization"], starredOnTop: true,
                                   groupOrder: ["repository": ["acme/web"], "label": ["bug"]])
        let ordering = ListOrdering(view: view, stars: starredWeb)
        #expect(ordering.starredOnTop && ordering.groupOrder == [.repository: ["acme/web"]])
    }

    // MARK: Dragging

    @Test func dropPositionsCountAmongSiblings() throws {
        let tree = tree(orgThenRepository)
        let web = "organization:acme|repository:acme/web"
        // acme's repositories: api, docs, infra, web. Dropping web where it is changes nothing.
        #expect(tree.siblings(of: web).map(\.orderKey) == ["acme/api", "acme/docs", "acme/infra", "acme/web"])
        #expect(tree.placement(moving: web, to: 3) == nil)
        #expect(tree.placement(moving: web, to: 4) == nil)
        #expect(tree.placement(moving: web, to: 9) == nil)
        #expect(tree.placement(moving: web, to: 0) == .before("acme/api"))
        let moved = try #require(tree.groupOrder(afterMoving: web, to: 0))
        #expect(moved.property == .repository)
        #expect(moved.order == ["acme/web", "acme/api", "acme/docs", "acme/infra"])
        // A drop after the last.
        let api = "organization:acme|repository:acme/api"
        #expect(tree.placement(moving: api, to: 4) == .after("acme/web"))
        #expect(tree.groupOrder(afterMoving: api, to: 4)?.order == ["acme/docs", "acme/infra", "acme/web", "acme/api"])
    }

    @Test func aDragKeepsTheOrderOfOtherParentsAndAddsToIt() throws {
        let ordering = ListOrdering(groupOrder: [.repository: ["globex/docs", "acme/infra"]])
        let tree = tree(orgThenRepository, ordering)
        #expect(names(tree.groups[0].children) == ["acme/infra", "acme/api", "acme/docs", "acme/web"])
        let moved = try #require(tree.groupOrder(afterMoving: "organization:acme|repository:acme/web", to: 1))
        #expect(moved.order == ["globex/docs", "acme/infra", "acme/web", "acme/api", "acme/docs"])
        let after = self.tree(orgThenRepository, ListOrdering(groupOrder: [.repository: moved.order]))
        #expect(names(after.groups[0].children) == ["acme/infra", "acme/web", "acme/api", "acme/docs"])
        #expect(names(after.groups[1].children) == ["globex/docs", "globex/billing"])
    }

    @Test func withStarredOnTopADragStaysInItsBand() throws {
        let stars = Stars([.repository("acme/web"), .repository("acme/docs")])
        let tree = tree(orgThenRepository, ListOrdering(starredOnTop: true, stars: stars))
        // Starred: docs, web. The rest: api, infra.
        #expect(names(tree.groups[0].children) == ["acme/docs", "acme/web", "acme/api", "acme/infra"])
        let web = "organization:acme|repository:acme/web", infra = "organization:acme|repository:acme/infra"
        // Within the starred band.
        #expect(tree.placement(moving: web, to: 0) == .before("acme/docs"))
        // Across the line, either way, is not offered.
        #expect(tree.placement(moving: web, to: 3) == nil)
        #expect(tree.placement(moving: web, to: 4) == nil)
        #expect(tree.placement(moving: infra, to: 0) == nil)
        #expect(tree.placement(moving: infra, to: 1) == nil)
        // The first place of the rest is offered.
        #expect(tree.placement(moving: infra, to: 2) == .before("acme/api"))
        // The order written is the one without bands, so turning Starred on Top off later
        // does not leave the starred rows stuck first.
        let moved = try #require(tree.groupOrder(afterMoving: infra, to: 2))
        #expect(moved.order == ["acme/infra", "acme/api", "acme/docs", "acme/web"])
        let after = self.tree(orgThenRepository, ListOrdering(starredOnTop: true, stars: stars, groupOrder: [.repository: moved.order]))
        #expect(names(after.groups[0].children) == ["acme/docs", "acme/web", "acme/infra", "acme/api"])
        let off = self.tree(orgThenRepository, ListOrdering(starredOnTop: false, stars: stars, groupOrder: [.repository: moved.order]))
        #expect(names(off.groups[0].children) == ["acme/infra", "acme/api", "acme/docs", "acme/web"])
    }

    @Test func movingKeepsEveryKeyOnceIgnoringCase() {
        let order = ListOrdering.moving("acme/web", to: .after("ACME/API"), in: ["Acme/Web", "acme/api"],
                                        siblingsInOrder: ["acme/web", "acme/api", "acme/docs"])
        #expect(order == ["acme/api", "acme/web", "acme/docs"])
    }

    @Test func theLandingLineIsAboveATargetOrBelowTheLastRowItHolds() throws {
        let tree = tree(orgThenRepository)
        let api = "organization:acme|repository:acme/api", web = "organization:acme|repository:acme/web"
        let line = try #require(tree.landingLine(moving: web, to: 0, closed: []))
        #expect(line.row == .group(api) && !line.below)
        // After the last repository, which is open: below its last pull request.
        let below = try #require(tree.landingLine(moving: api, to: 4, closed: []))
        #expect(below.row == .pullRequest(try #require(tree.group(id: web)?.pullRequests.last).id) && below.below)
        // Closed: below its own title row.
        let closed = try #require(tree.landingLine(moving: api, to: 4, closed: [web]))
        #expect(closed.row == .group(web) && closed.below)
        #expect(tree.landingLine(moving: api, to: 0, closed: []) == nil)
    }
}
