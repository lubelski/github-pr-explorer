import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The main window as a chain of selections: what each navigation row opens, releasing, what
/// is remembered, and the favorites' order.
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

    /// The fixed rows come first and the favorites after them, so the fixed rows start at the
    /// top whether or not anything is starred.
    @Test func favoritesComeAfterTheFixedRows() {
        #expect(NavigationRow.rows(favorites: []) == NavigationRow.collections, "nothing starred, only the fixed rows")
        let stars: [Star] = [.repository("acme/api"), .savedFilter("needs-my-review")]
        let rows = NavigationRow.rows(favorites: stars)
        #expect(Array(rows.prefix(NavigationRow.collections.count)) == NavigationRow.collections)
        #expect(Array(rows.suffix(2)) == stars.map(NavigationRow.favorite), "the favorites follow, in the file's order")
        // A starred Everything and All Pull Requests open the same pane; the fixed row, drawn first, is marked.
        var navigation = WindowNavigation()
        navigation.select(.savedFilter(id: SavedFilter.everythingID), at: 0)
        let withEverything = NavigationRow.rows(favorites: [.savedFilter(SavedFilter.everythingID)])
        #expect(NavigationRow.selected(in: withEverything, navigation: navigation) == .allPullRequests)
    }

    @Test func entriesReadBack() {
        let panes: [WindowPane] = [
            .collection(.people), .savedFilter(id: "everything"), .repository(fullName: "globex/billing"),
            .author(login: "ada-park"), .pullRequest(id: "PR_kwDO_1"), .settings, .settingsSection(id: "layouts"),
        ]
        for pane in panes { #expect(WindowPane(entry: pane.entry) == pane) }
        #expect(WindowPane(entry: "collection:home") == nil)
        #expect(WindowPane(entry: "file:auth/session.ts") == nil, "the page's own panes are not window panes")
        #expect(WindowPane(entry: "filter:") == nil)
        #expect(WindowPane(entry: "overview:other") == nil)
        #expect(WindowPane(entry: "settings:other") == nil)
        #expect(WindowPane(entry: "settingsSection:") == nil)
        // The overviews the window before this one had read as nothing.
        #expect(WindowPane(entry: "overview:list") == nil)
        #expect(WindowPane(entry: "group:repository:acme/api") == nil)
    }

    @Test func aPaneIsASelectionMadeVisible() {
        var navigation = WindowNavigation()
        #expect(navigation.entries.isEmpty)
        #expect(navigation.selection(at: 0) == nil, "nothing selected, nothing open")
        navigation.select(.collection(.repositories), at: 0)
        navigation.select(.repository(fullName: "acme/api"), at: 1)
        navigation.select(.pullRequest(id: "PR_1"), at: 2)
        #expect(navigation.depth == 3)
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
        #expect(navigation.entries.isEmpty)
    }

    /// Settings is a row of the navigation list, its sections a list, and each section a pane.
    @Test func settingsIsAChainOfSelectionsLikeAnyOther() {
        var navigation = WindowNavigation()
        navigation.select(.savedFilter(id: "mine"), at: 0)
        navigation.select(.pullRequest(id: "PR_1"), at: 1)
        navigation.select(NavigationRow.settings.pane, at: 0)
        #expect(navigation.entries == ["settings:sections"], "selecting Settings replaces the sibling's panes")
        navigation.select(.settingsSection(id: "general"), at: 1)
        #expect(navigation.entries == ["settings:sections", "settingsSection:general"])
        navigation.select(.settingsSection(id: "layouts"), at: 1)
        #expect(navigation.entries == ["settings:sections", "settingsSection:layouts"], "another section swaps")
        navigation.release(at: 1)
        #expect(navigation.entries == ["settings:sections"], "releasing the list's selection closes the section")
        navigation.release(at: 0)
        #expect(navigation.entries.isEmpty)
        let rows = NavigationRow.collections
        navigation.select(.settings, at: 0)
        #expect(NavigationRow.selected(in: rows, navigation: navigation) == .settings)
        #expect(WindowNavigation(storedValue: navigation.storedValue) == navigation, "remembered across launches")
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
        #expect(checked.entries.isEmpty)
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

