import CoreGraphics
import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The window as one stack of panes, behind the `paneStackWindow` experiment: the chain of
/// selections, what each navigation row opens, releasing, what is remembered, which motion a
/// change takes, the favorites' order, and the one rule for where each pane sits.
@Suite struct WindowNavigationTests {
    @Test func eachNavigationRowOpensItsPane() {
        #expect(NavigationRow.favorite(.savedFilter("needs-my-review")).pane == .savedFilter(id: "needs-my-review"))
        #expect(NavigationRow.favorite(.repository("acme/api")).pane == .repository(fullName: "acme/api"))
        #expect(NavigationRow.allPullRequests.pane == .savedFilter(id: SavedFilter.everythingID))
        #expect(NavigationRow.collection(.repositories).pane == .collection(.repositories))
        #expect(NavigationRow.settings.pane == .settings, "Settings is a selection like any other row")
        #expect(NavigationRow.collections.map(\.id) == [
            "allPullRequests", "collection:savedFilters", "collection:repositories", "collection:people", "settings",
        ])
    }

    @Test func entriesReadBack() {
        let panes: [WindowPane] = [
            .collection(.people), .savedFilter(id: "everything"), .repository(fullName: "globex/billing"),
            .author(login: "ada-park"), .pullRequest(id: "PR_kwDO_1"), .listOverview,
            .groupOverview(id: "organization:acme|repository:acme/api"), .settings, .settingsSection(id: "layouts"),
        ]
        for pane in panes { #expect(WindowPane(entry: pane.entry) == pane) }
        #expect(WindowPane(entry: "collection:home") == nil)
        #expect(WindowPane(entry: "file:auth/session.ts") == nil, "the page's own panes are not window panes")
        #expect(WindowPane(entry: "filter:") == nil)
        #expect(WindowPane(entry: "overview:other") == nil)
        #expect(WindowPane(entry: "settings:other") == nil)
        #expect(WindowPane(entry: "settingsSection:") == nil)
        #expect(WindowPane.settings.kind == .settingsList && WindowPane.settings.isList)
        #expect(WindowPane.settingsSection(id: "general").kind == .settingsSection)
        #expect(!WindowPane.settingsSection(id: "general").isList && !WindowPane.settings.isPullRequestList)
        #expect(WindowPane.pullRequest(id: "x").kind == .page)
        #expect(WindowPane.collection(.repositories).kind == .collectionList)
        #expect(WindowPane.savedFilter(id: "mine").kind == .pullRequestList)
        #expect(WindowPane.groupOverview(id: "x").kind == .overview)
        #expect(WindowPane.repository(fullName: "acme/api").isPullRequestList)
        #expect(!WindowPane.collection(.repositories).isPullRequestList)
        #expect(WindowPane.collection(.repositories).isList && !WindowPane.listOverview.isList)
    }

    @Test func aPaneIsASelectionMadeVisible() {
        var navigation = WindowNavigation()
        #expect(navigation.isAtBase)
        #expect(navigation.selection(at: 0) == nil, "nothing selected, nothing open")
        navigation.select(.collection(.repositories), at: 0)
        navigation.select(.repository(fullName: "acme/api"), at: 1)
        navigation.select(.pullRequest(id: "PR_1"), at: 2)
        #expect(navigation.depth == 3)
        #expect(navigation.pageDepth == 3)
        #expect(navigation.openPullRequestID == "PR_1")
        // Each pane's selection is the pane over it: the same entry, one fact.
        #expect(navigation.selection(at: 0) == "collection:repositories")
        #expect(navigation.selection(at: 1) == "repository:acme/api")
        #expect(navigation.selection(at: 2) == "pullRequest:PR_1")
        #expect(navigation.selection(at: 3) == nil, "the top pane has nothing selected")
    }

    @Test func selectingASiblingReplacesThePaneAndClosesWhatIsAbove() {
        var navigation = WindowNavigation()
        navigation.select(.collection(.savedFilters), at: 0)
        navigation.select(.savedFilter(id: "mine"), at: 1)
        navigation.select(.pullRequest(id: "PR_1"), at: 2)
        navigation.select(.pullRequest(id: "PR_2"), at: 2)
        #expect(navigation.entries == ["collection:savedFilters", "filter:mine", "pullRequest:PR_2"])
        navigation.select(.collection(.people), at: 0)
        #expect(navigation.entries == ["collection:people"])
    }

    @Test func releasingASelectionClosesItsPaneAndEveryPaneAbove() {
        var navigation = WindowNavigation()
        navigation.select(.collection(.repositories), at: 0)
        navigation.select(.repository(fullName: "acme/api"), at: 1)
        navigation.select(.pullRequest(id: "PR_1"), at: 2)
        navigation.release(at: 1)
        #expect(navigation.entries == ["collection:repositories"])
        navigation.release(at: 5)
        #expect(navigation.entries == ["collection:repositories"], "a depth above the top changes nothing")
        navigation.release(at: 0)
        #expect(navigation.isAtBase)
    }

    @Test func aClickOnTheSelectedRowReleasesIt() {
        var navigation = WindowNavigation()
        navigation.toggle(.savedFilter(id: "mine"), at: 0)
        navigation.toggle(.pullRequest(id: "PR_1"), at: 1)
        #expect(navigation.depth == 2)
        navigation.toggle(.pullRequest(id: "PR_2"), at: 1)
        #expect(navigation.openPullRequestID == "PR_2", "another row swaps")
        navigation.toggle(.pullRequest(id: "PR_2"), at: 1)
        #expect(navigation.entries == ["filter:mine"], "the selected row again releases it")
        navigation.select(.pullRequest(id: "PR_3"), at: 1)
        navigation.toggle(.savedFilter(id: "mine"), at: 0)
        #expect(navigation.isAtBase, "releasing a lower selection closes everything above it")
    }

    /// Settings is a row of the navigation list, its sections a list, and each section a pane.
    @Test func settingsIsAChainOfSelectionsLikeAnyOther() {
        var navigation = WindowNavigation()
        navigation.select(.savedFilter(id: "mine"), at: 0)
        navigation.select(.pullRequest(id: "PR_1"), at: 1)
        navigation.toggle(NavigationRow.settings.pane, at: 0)
        #expect(navigation.entries == ["settings:sections"], "selecting Settings replaces the sibling's panes")
        navigation.toggle(.settingsSection(id: "general"), at: 1)
        #expect(navigation.entries == ["settings:sections", "settingsSection:general"])
        navigation.toggle(.settingsSection(id: "layouts"), at: 1)
        #expect(navigation.entries == ["settings:sections", "settingsSection:layouts"], "another section swaps")
        #expect(WindowStackMotion.between(["settings:sections", "settingsSection:general"], navigation.entries) == .sibling(level: 2))
        navigation.toggle(.settingsSection(id: "layouts"), at: 1)
        #expect(navigation.entries == ["settings:sections"], "a second click releases the section")
        navigation.select(.settingsSection(id: "debugging"), at: 1)
        navigation.releaseTop()
        #expect(navigation.entries == ["settings:sections"], "Escape releases one level")
        navigation.toggle(.settings, at: 0)
        #expect(navigation.isAtBase)
        let rows = NavigationRow.collections
        navigation.select(.settings, at: 0)
        #expect(NavigationRow.selected(in: rows, navigation: navigation) == .settings)
        #expect(WindowNavigation(storedValue: navigation.storedValue) == navigation, "remembered across launches")
    }

    @Test func escapeReleasesTheTopmostSelectionOneLevelAtATime() {
        var navigation = WindowNavigation()
        navigation.select(.savedFilter(id: "mine"), at: 0)
        navigation.select(.groupOverview(id: "repository:acme/api"), at: 1)
        var released = navigation.releaseTop()
        #expect(released)
        #expect(navigation.entries == ["filter:mine"])
        released = navigation.releaseTop()
        #expect(released)
        released = navigation.releaseTop()
        #expect(!released, "at the base Escape means what it meant before")
    }

    @Test func isRememberedAndValidated() throws {
        var navigation = WindowNavigation()
        navigation.select(.savedFilter(id: "gone"), at: 0)
        navigation.select(.pullRequest(id: "PR_1"), at: 1)
        let stored = navigation.storedValue
        #expect(WindowNavigation(storedValue: stored) == navigation)
        #expect(WindowNavigation(storedValue: "not json") == nil)
        // What the first build wrote, with a cursor per pane, reads as its entries.
        let old = try #require(WindowNavigation(storedValue: #"{"cursors":{"navigation":"x"},"entries":["collection:people"]}"#))
        #expect(old.entries == ["collection:people"])
        let checked = navigation.validated { pane, _ in
            if case .savedFilter(let id) = pane { return id != "gone" }
            return true
        }
        #expect(checked.isAtBase)
        let depths = navigation.validated { _, depth in depth < 2 }
        #expect(depths.entries == ["filter:gone"], "each pane is checked with its depth")
    }

    @Test func arrowKeysMoveThroughRows() {
        let rows = ["a", "b", "c"]
        #expect(WindowNavigation.row(movingFrom: nil, by: 1, in: rows) == "a")
        #expect(WindowNavigation.row(movingFrom: nil, by: -1, in: rows) == "c")
        #expect(WindowNavigation.row(movingFrom: "a", by: 1, in: rows) == "b")
        #expect(WindowNavigation.row(movingFrom: "c", by: 1, in: rows) == "c", "stops at the end")
        #expect(WindowNavigation.row(movingFrom: "x", by: 1, in: rows) == "a")
        #expect(WindowNavigation.row(movingFrom: "a", by: 1, in: []) == nil)
    }

    @Test func theNavigationListMarksTheRowWhosePaneIsOpen() {
        let rows = [NavigationRow.favorite(.savedFilter("everything"))] + NavigationRow.collections
        var navigation = WindowNavigation()
        #expect(NavigationRow.selected(in: rows, navigation: navigation) == nil)
        navigation.select(.savedFilter(id: "everything"), at: 0)
        #expect(NavigationRow.selected(in: rows, navigation: navigation) == .favorite(.savedFilter("everything")))
        navigation.select(.collection(.people), at: 0)
        #expect(NavigationRow.selected(in: rows, navigation: navigation) == .collection(.people))
    }
}

/// The second principle: the motion is chosen from the stack before and after, in one place.
@Suite struct WindowStackMotionTests {
    typealias Motion = WindowStackMotion

    @Test func deeperShallowerSiblingOrUnchanged() {
        let list = ["filter:mine"], page = ["filter:mine", "pullRequest:1"]
        #expect(Motion.between(list, list) == .unchanged)
        #expect(Motion.between([], list) == .deeper)
        #expect(Motion.between(list, page) == .deeper)
        #expect(Motion.between(list, page + ["file:a.ts", "thread:t"]) == .deeper, "a thread opened from the page with its diff")
        #expect(Motion.between(page, list) == .shallower)
        #expect(Motion.between(page + ["file:a.ts"], []) == .shallower)
        // Arrowing through a list with a page open is a run of swaps.
        #expect(Motion.between(page, ["filter:mine", "pullRequest:2"]) == .sibling(level: 2))
        // Another file with the diff open.
        #expect(Motion.between(page + ["file:a.ts"], page + ["file:b.ts"]) == .sibling(level: 3))
        // A sibling that also closes what was above the old one is still a swap at its level.
        #expect(Motion.between(page + ["file:a.ts"], ["filter:mine", "pullRequest:2"]) == .sibling(level: 2))
        #expect(Motion.between(["collection:people"], ["filter:mine"]) == .sibling(level: 1))
    }
}

@Suite struct FavoritesTests {
    let stars = Stars([.savedFilter("a"), .repository("acme/x"), .savedFilter("gone"), .repository("acme/y")])
    let filters: Set<String> = ["a", "everything"]

    @Test func starsWhoseSavedFilterIsGoneAreNotShown() {
        #expect(Favorites.visible(stars, savedFilterIDs: filters) == [.savedFilter("a"), .repository("acme/x"), .repository("acme/y")])
        #expect(Favorites.visible(.none, savedFilterIDs: filters).isEmpty)
    }

    /// Moves as the store's `moveStar` does, so the tests check the order a drag leaves.
    func moved(_ star: Star, to visibleIndex: Int) -> [Star]? {
        guard let position = Favorites.filePosition(moving: star, toVisibleIndex: visibleIndex, stars: stars, savedFilterIDs: filters)
        else { return nil }
        var all = stars.entries
        all.removeAll { $0 == star }
        all.insert(star, at: position - 1)
        return all
    }

    @Test func aDragMovesTheStarInTheFile() throws {
        let first = try #require(moved(.repository("acme/y"), to: 0))
        #expect(Favorites.visible(Stars(first), savedFilterIDs: filters) == [.repository("acme/y"), .savedFilter("a"), .repository("acme/x")])
        let last = try #require(moved(.savedFilter("a"), to: 2))
        #expect(Favorites.visible(Stars(last), savedFilterIDs: filters) == [.repository("acme/x"), .repository("acme/y"), .savedFilter("a")])
        let middle = try #require(moved(.savedFilter("a"), to: 1))
        #expect(middle == [.repository("acme/x"), .savedFilter("a"), .savedFilter("gone"), .repository("acme/y")],
                "a star that is not shown keeps its place beside its neighbors")
    }

    @Test func aDragThatChangesNothingWritesNothing() {
        #expect(moved(.repository("acme/x"), to: 1) == nil)
        #expect(moved(.savedFilter("gone"), to: 0) == nil, "a star not shown cannot be dragged")
        #expect(moved(.repository("acme/z"), to: 0) == nil)
    }

    @Test func positionsPastTheEndClampToTheLast() throws {
        let last = try #require(moved(.savedFilter("a"), to: 99))
        #expect(last.last == .savedFilter("a"))
    }
}

