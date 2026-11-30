import Foundation
import Testing
@testable import PRInspectorCore

/// The navigation list's rows, and where a dragged list goes.
@Suite struct NavigationListRowTests {
    @Test func pullRequestsComesFirstThenEveryListInOrderWithoutEverythingAgain() {
        let rows = NavigationListRow.rows(savedFilters: [.everything, .needsMyReview, .mine])
        #expect(rows == [.pullRequests, .list(id: SavedFilter.needsMyReview.id), .list(id: SavedFilter.mine.id)])
        #expect(rows.map(\.id) == ["everything", "needs-my-review", "mine"])
        #expect(NavigationListRow.rows(savedFilters: [.everything]) == [.pullRequests])
        #expect(NavigationListRow.rows(savedFilters: []) == [.pullRequests])
    }

    @Test func everythingIsTitledPullRequests() {
        #expect(NavigationListRow.title(of: .everything) == "Pull Requests")
        #expect(NavigationListRow.title(of: .mine) == SavedFilter.mine.name)
    }

    @Test func aDragBecomesAPositionInTheFile() {
        let ids = ["a", "b", "c", "d"]
        // Down: SwiftUI's destination counts the place before the move.
        #expect(NavigationListRow.filePosition(moving: [0], to: 3, in: ids)! == ("a", 3))
        #expect(NavigationListRow.filePosition(moving: [0], to: 4, in: ids)! == ("a", 4))
        // Up.
        #expect(NavigationListRow.filePosition(moving: [3], to: 0, in: ids)! == ("d", 1))
        #expect(NavigationListRow.filePosition(moving: [2], to: 1, in: ids)! == ("c", 2))
        // Onto itself, or just after itself, moves nothing.
        #expect(NavigationListRow.filePosition(moving: [1], to: 1, in: ids) == nil)
        #expect(NavigationListRow.filePosition(moving: [1], to: 2, in: ids) == nil)
        // Several at once, or out of range, is not a move this list makes.
        #expect(NavigationListRow.filePosition(moving: [0, 1], to: 3, in: ids) == nil)
        #expect(NavigationListRow.filePosition(moving: [7], to: 0, in: ids) == nil)
    }
}

/// What the window remembers, and how a value from an earlier window opens.
@Suite struct MainWindowSelectionTests {
    private func stored(_ entries: [String]) -> String {
        String(data: try! JSONEncoder().encode(["entries": entries]), encoding: .utf8)!
    }

    @Test func itIsKeptAsAChainOfEntriesAndReadsBack() {
        let selection = MainWindowSelection(listID: "mine", pullRequestID: "PR_1")
        #expect(selection.storedValue == #"{"entries":["filter:mine","pullRequest:PR_1"]}"#)
        #expect(MainWindowSelection.remembered(selection.storedValue) == selection)
        #expect(MainWindowSelection.pullRequests.storedValue == #"{"entries":["filter:everything"]}"#)
        #expect(MainWindowSelection.remembered(MainWindowSelection.pullRequests.storedValue) == .pullRequests)
    }

    @Test func nothingOrSomethingUnreadableIsNil() {
        #expect(MainWindowSelection.remembered(nil) == nil)
        #expect(MainWindowSelection.remembered("not json") == nil)
    }

    @Test func aListChosenFromTheNavigationListOrFromSavedFiltersOpensOnThatList() {
        #expect(MainWindowSelection.remembered(stored(["filter:mine"])) == MainWindowSelection(listID: "mine"))
        #expect(MainWindowSelection.remembered(stored(["collection:savedFilters", "filter:mine", "pullRequest:PR_7"]))
            == MainWindowSelection(listID: "mine", pullRequestID: "PR_7"))
    }

    @Test func savedFiltersRepositoriesPeopleOrNothingOpenOnPullRequests() {
        for entries in [[], ["collection:savedFilters"], ["collection:repositories"], ["collection:people"],
                        ["collection:repositories", "repository:acme/api"], ["collection:people", "author:ada-park"],
                        ["settings:sections", "settingsSection:general"], ["overview:list"]] {
            #expect(MainWindowSelection.remembered(stored(entries)) == .pullRequests, "\(entries)")
        }
    }

    @Test func aFavoriteRepositoryOpensOnPullRequestsAndKeepsThePullRequest() {
        // A starred repository's favorite opened the repository directly, under the navigation list.
        #expect(MainWindowSelection.remembered(stored(["repository:acme/api", "pullRequest:PR_3"]))
            == MainWindowSelection(pullRequestID: "PR_3"))
        #expect(MainWindowSelection.remembered(stored(["collection:people", "author:ada-park", "pullRequest:PR_4"]))
            == MainWindowSelection(pullRequestID: "PR_4"))
    }

    @Test func aListThatIsGoneGivesWayToPullRequestsKeepingThePullRequest() {
        let ids: Set = ["everything", "mine"]
        let kept = MainWindowSelection(listID: "mine", pullRequestID: "PR_1")
        #expect(kept.validated(listIDs: ids) == kept)
        #expect(MainWindowSelection(listID: "gone", pullRequestID: "PR_1").validated(listIDs: ids)
            == MainWindowSelection(pullRequestID: "PR_1"))
        #expect(MainWindowSelection.pullRequests.validated(listIDs: []) == .pullRequests)
    }
}

/// What the windows before the one window remembered, carried over once.
@Suite struct CarriedWindowStateTests {
    typealias Tabbed = EarlierWindowState.TabbedWindow
    typealias Stack = EarlierWindowState.StackWindow

    @Test func aTabOpensOnItsListWithItsSelection() {
        let carried = MainWindowSelection.carried(
            from: EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.mine.id, selection: "pull-request:PR_1")))
        #expect(carried == MainWindowSelection(listID: "mine", pullRequestID: "PR_1"))
        // A title row selected in the tabbed window opens the list with nothing selected.
        let other = MainWindowSelection.carried(
            from: EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.needsMyReview.id, selection: "group:repository:acme/api")))
        #expect(other == MainWindowSelection(listID: "needs-my-review"))
    }

    @Test func aFixedViewFromBeforeSavedFiltersReadsAsItsSavedFilter() {
        #expect(MainWindowSelection.carried(from: EarlierWindowState(tabbed: Tabbed(listView: "mine"))).listID == "mine")
        #expect(MainWindowSelection.carried(from: EarlierWindowState(tabbed: Tabbed(listView: "needsMyReview"))).listID == "needs-my-review")
        #expect(MainWindowSelection.carried(from: EarlierWindowState(tabbed: Tabbed(listView: "everything"))) == .pullRequests)
    }

    @Test func theTabbedWindowComesFirstThenTheStack() {
        let stack = Stack(navigation: #"{"entries":["collection:repositories","repository:acme/api","pullRequest:PR_2"]}"#)
        let earlier = EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.mine.id), stack: stack)
        #expect(MainWindowSelection.carried(from: earlier) == MainWindowSelection(listID: "mine"))
        #expect(MainWindowSelection.carried(from: EarlierWindowState(stack: stack)) == MainWindowSelection(pullRequestID: "PR_2"))
    }

    @Test func nothingRememberedOpensPullRequests() {
        #expect(MainWindowSelection.carried(from: EarlierWindowState()) == .pullRequests)
    }
}
