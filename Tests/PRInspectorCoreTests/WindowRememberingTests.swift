import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// What the windows before this one remembered, carried over once.
@Suite struct CarriedWindowStateTests {
    typealias Tabbed = EarlierWindowState.TabbedWindow
    typealias Stack = EarlierWindowState.StackWindow

    let stars = Stars([.savedFilter(SavedFilter.mine.id)])

    @Test func aStarredTabOpensFromItsFavoriteWithItsSelection() {
        let carried = RememberedWindowState.carried(
            from: EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.mine.id, selection: "pull-request:PR_1")),
            stars: stars)
        #expect(carried.navigation.entries == ["filter:mine", "pullRequest:PR_1"])
    }

    @Test func anotherTabOpensThroughSavedFiltersAndEverythingFromItsRow() {
        // A title row selected in the tabbed window opens the list with nothing selected.
        let other = RememberedWindowState.carried(
            from: EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.needsMyReview.id, selection: "group:repository:acme/api")),
            stars: stars)
        #expect(other.navigation.entries == ["collection:savedFilters", "filter:needs-my-review"])
        // A fixed view from before saved filters reads as the saved filter that took its place.
        let fixed = RememberedWindowState.carried(from: EarlierWindowState(tabbed: Tabbed(listView: "mine")), stars: stars)
        #expect(fixed.navigation.entries == ["filter:mine"])
        let everything = RememberedWindowState.carried(from: EarlierWindowState(tabbed: Tabbed(listView: "everything")), stars: stars)
        #expect(everything.navigation.entries == ["filter:everything"])
    }

    @Test func theTabbedWindowComesFirstThenTheStack() {
        let stackNavigation = WindowNavigation(entries: ["collection:repositories", "repository:acme/api"])
        let earlier = EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.mine.id),
                                         stack: Stack(navigation: stackNavigation.storedValue))
        #expect(RememberedWindowState.carried(from: earlier, stars: stars).navigation.entries == ["filter:mine"])
        let onlyStack = RememberedWindowState.carried(from: EarlierWindowState(stack: earlier.stack), stars: stars)
        #expect(onlyStack.navigation == stackNavigation)
    }

    @Test func nothingRememberedOpensAllPullRequests() {
        let carried = RememberedWindowState.carried(from: EarlierWindowState(), stars: Stars())
        #expect(carried == RememberedWindowState(navigation: WindowNavigation(entries: ["filter:everything"])))
    }
}
