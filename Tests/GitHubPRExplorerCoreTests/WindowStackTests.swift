import CoreGraphics
import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The window as one stack of panes, behind the `paneStackWindow` experiment: what each
/// navigation row opens, going back, what is remembered, the favorites' order, and the rule
/// for how far each covered pane peeks out.
@Suite struct WindowNavigationTests {
    @Test func eachNavigationRowOpensItsPane() {
        #expect(NavigationRow.favorite(.savedFilter("needs-my-review")).pane == .savedFilter(id: "needs-my-review"))
        #expect(NavigationRow.favorite(.repository("acme/api")).pane == .repository(fullName: "acme/api"))
        #expect(NavigationRow.allPullRequests.pane == .savedFilter(id: SavedFilter.everythingID))
        #expect(NavigationRow.collection(.repositories).pane == .collection(.repositories))
        #expect(NavigationRow.collection(.savedFilters).pane == .collection(.savedFilters))
        #expect(NavigationRow.collection(.people).pane == .collection(.people))
        #expect(NavigationRow.settings.pane == nil, "Settings opens the Settings window, not a pane")
        // No Home row, and Settings is just another row, last.
        #expect(NavigationRow.collections.map(\.id) == [
            "allPullRequests", "collection:savedFilters", "collection:repositories", "collection:people", "settings",
        ])
    }

    @Test func entriesReadBack() {
        let panes: [WindowPane] = [
            .collection(.people), .savedFilter(id: "everything"), .repository(fullName: "globex/billing"),
            .author(login: "ada-park"), .pullRequest(id: "PR_kwDO_1"),
        ]
        for pane in panes { #expect(WindowPane(entry: pane.entry) == pane) }
        #expect(WindowPane(entry: "collection:home") == nil)
        #expect(WindowPane(entry: "file:auth/session.ts") == nil, "the page's own panes are not window panes")
        #expect(WindowPane(entry: "filter:") == nil)
        #expect(WindowPane.pullRequest(id: "x").layoutKind == .page)
        #expect(WindowPane.collection(.repositories).layoutKind == .list)
        #expect(WindowPane.repository(fullName: "acme/api").isPullRequestList)
        #expect(!WindowPane.collection(.repositories).isPullRequestList)
    }

    @Test func drillingInAndGoingBack() {
        var navigation = WindowNavigation()
        #expect(navigation.isAtBase)
        #expect(navigation.top == nil)
        navigation.open(.collection(.repositories), from: 0)
        navigation.open(.repository(fullName: "acme/api"), from: 1)
        navigation.open(.pullRequest(id: "PR_1"), from: 2)
        #expect(navigation.depth == 3)
        #expect(navigation.pageDepth == 3)
        #expect(navigation.openPullRequestID == "PR_1")
        // Each pane keeps what it opened as its selection.
        #expect(navigation.cursor(at: 0) == "collection:repositories")
        #expect(navigation.cursor(at: 1) == "repository:acme/api")
        #expect(navigation.cursor(at: 2) == "pullRequest:PR_1")

        // A live list under the page: choosing another pull request replaces the page.
        navigation.open(.pullRequest(id: "PR_2"), from: 2)
        #expect(navigation.depth == 3)
        #expect(navigation.openPullRequestID == "PR_2")

        // Escape closes one pane at a time, down to the navigation list.
        var wentBack = navigation.goBack()
        #expect(wentBack)
        #expect(navigation.top == .repository(fullName: "acme/api"))
        #expect(navigation.cursor(at: 2) == "pullRequest:PR_2", "the list keeps its selection")
        navigation.goBack()
        navigation.goBack()
        #expect(navigation.isAtBase)
        wentBack = navigation.goBack()
        #expect(!wentBack, "at the base Escape means what it meant before")
        #expect(navigation.cursor(at: 0) == "collection:repositories", "the navigation list keeps its selection")
    }

    @Test func aClickOnAPeekGoesBackToItsPane() {
        var navigation = WindowNavigation()
        navigation.open(.collection(.savedFilters), from: 0)
        navigation.open(.savedFilter(id: "mine"), from: 1)
        navigation.open(.pullRequest(id: "PR_1"), from: 2)
        navigation.goBack(to: 0)
        #expect(navigation.isAtBase)
        #expect(navigation.cursor(at: 0) == "collection:savedFilters")
        // Choosing another row of the navigation list replaces everything above it.
        navigation.open(.collection(.savedFilters), from: 0)
        navigation.open(.savedFilter(id: "mine"), from: 1)
        navigation.open(.collection(.people), from: 0)
        #expect(navigation.depth == 1)
        #expect(navigation.top == .collection(.people))
    }

    @Test func aPaneReopenedRightAfterGoingBackKeepsItsSelection() {
        var navigation = WindowNavigation()
        navigation.open(.collection(.people), from: 0)
        navigation.setCursor("ada-park", at: 1)
        navigation.goBack()
        navigation.open(.collection(.people), from: 0)
        #expect(navigation.cursor(at: 1) == "ada-park")
        // Another pane chosen in between forgets it, so remembered state does not grow.
        navigation.open(.collection(.repositories), from: 0)
        navigation.open(.collection(.people), from: 0)
        #expect(navigation.cursor(at: 1) == nil)
    }

    @Test func isRememberedAndValidated() {
        var navigation = WindowNavigation()
        navigation.open(.savedFilter(id: "gone"), from: 0)
        navigation.open(.pullRequest(id: "PR_1"), from: 1)
        let stored = navigation.storedValue
        #expect(WindowNavigation(storedValue: stored) == navigation)
        #expect(WindowNavigation(storedValue: "not json") == nil)
        // A saved filter deleted since: the stack opens at the navigation list.
        let checked = navigation.validated { pane in
            if case .savedFilter(let id) = pane { return id != "gone" }
            return true
        }
        #expect(checked.isAtBase)
        let kept = navigation.validated { if case .pullRequest = $0 { false } else { true } }
        #expect(kept.entries == ["filter:gone"], "a pull request gone from the index leaves its list open")
    }

    @Test func arrowKeysMoveThroughRows() {
        let rows = ["a", "b", "c"]
        #expect(WindowNavigation.row(movingFrom: nil, by: 1, in: rows) == "a")
        #expect(WindowNavigation.row(movingFrom: nil, by: -1, in: rows) == "c")
        #expect(WindowNavigation.row(movingFrom: "a", by: 1, in: rows) == "b")
        #expect(WindowNavigation.row(movingFrom: "c", by: 1, in: rows) == "c", "stops at the end")
        #expect(WindowNavigation.row(movingFrom: "a", by: -1, in: rows) == "a")
        #expect(WindowNavigation.row(movingFrom: "x", by: 1, in: rows) == "a")
        #expect(WindowNavigation.row(movingFrom: "a", by: 1, in: []) == nil)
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

@Suite struct WindowStackLayoutTests {
    typealias Layout = WindowStackLayout
    let peek = WindowStackLayout.peek

    @Test func theNavigationListAloneFillsTheWindow() {
        let widths = Layout.widths([.navigation], available: 900)
        #expect(widths.strips.isEmpty)
        #expect(widths.top == 900)
    }

    @Test func aListSitsBesideTheFullNavigationListAtEveryWidth() {
        for width in stride(from: CGFloat(900), through: 2400, by: 50) {
            let widths = Layout.widths([.navigation, .list], available: width)
            #expect(widths.strips == [200])
            #expect(widths.peeking == [false])
        }
    }

    @Test func aPullRequestOpenFromAFavorite() {
        // The smallest window: the navigation list peeks, and the list gives a little so the
        // page keeps its 600 points.
        let small = Layout.widths([.navigation, .list, .page], available: 900)
        #expect(small.strips == [peek, 252])
        #expect(small.top == 600)
        #expect(small.peeking == [true, false])
        // From 1100 everything shows in full.
        for width in [CGFloat(1100), 1280, 1480, 1920] {
            #expect(Layout.widths([.navigation, .list, .page], available: width).strips == [200, 300])
        }
    }

    @Test func theDrillThroughRepositoriesPeeksTheNavigationList() {
        let panes: [Layout.Pane] = [.navigation, .list, .list, .page]
        // Figma row 21 draws this at 1280: the navigation list is a 48-point peek.
        let figma = Layout.widths(panes, available: 1280)
        #expect(figma.strips == [peek, 300, 300])
        #expect(figma.top == 632)
        #expect(figma.peeking == [true, false, false])
        #expect(Layout.widths(panes, available: 1480).strips == [200, 300, 300])
        let small = Layout.widths(panes, available: 900)
        #expect(small.strips == [peek, peek, 204])
        #expect(small.top == 600)
    }

    @Test func theDiffOnTop() {
        let panes: [Layout.Pane] = [.navigation, .list, .page, .diff]
        let usual = Layout.widths(panes, available: 1480)
        #expect(usual.strips == [peek, peek, 300])
        #expect(usual.top == 1084)
        #expect(!usual.treeIsRail)
        let wide = Layout.widths(panes, available: 1920)
        #expect(wide.strips == [200, 300, 300])
        #expect(!wide.treeIsRail)
        // At the smallest window the diff wants more than there is, and the peek wins.
        let small = Layout.widths(panes, available: 900)
        #expect(small.strips == [peek, peek, peek])
        #expect(small.top == 900 - 3 * peek)
        #expect(small.treeIsRail)
        // Side by side, the page peeks and the tree is a rail, as today.
        let sideBySide = Layout.widths(panes, available: 1480, diffMode: .sideBySide)
        #expect(sideBySide.strips == [peek, 300, peek])
        #expect(sideBySide.treeIsRail)
    }

    @Test func aThreadOverTheDiffIsItsOwnWidth() {
        let panes: [Layout.Pane] = [.navigation, .list, .page, .diff, .thread]
        let usual = Layout.widths(panes, available: 1480)
        #expect(usual.top == Layout.threadWidth)
        #expect(usual.strips == [peek, peek, 300, 664], "what the thread does not need goes to the diff beside it")
        let small = Layout.widths(panes, available: 900)
        #expect(small.strips == [peek, peek, peek, 336])
        #expect(small.top == Layout.threadWidth)
    }

    @Test func everyCoveredPanePeeksAtLeast48PointsAndNothingLeavesTheWindow() {
        let stacks: [[Layout.Pane]] = [
            [.navigation, .list], [.navigation, .list, .page], [.navigation, .list, .list],
            [.navigation, .list, .list, .page], [.navigation, .list, .page, .diff],
            [.navigation, .list, .list, .page, .diff], [.navigation, .list, .page, .diff, .thread],
            [.navigation, .list, .list, .page, .diff, .thread],
        ]
        for panes in stacks {
            for mode in DiffMode.allCases {
                for width in stride(from: CGFloat(900), through: 2600, by: 10) {
                    let widths = Layout.widths(panes, available: width, diffMode: mode)
                    #expect(widths.strips.count == panes.count - 1)
                    #expect(widths.strips.allSatisfy { $0 >= peek }, "\(panes) at \(width): \(widths.strips)")
                    #expect(widths.strips.reduce(0, +) + widths.top == width)
                    #expect(widths.top >= Layout.threadWidth || panes.last == .list || panes.last == .page,
                            "\(panes) at \(width): the top pane has \(widths.top)")
                }
            }
        }
    }

    // The Files tab as the diff's navigation: the page keeps its file list showing beside the
    // diff, and the diff has no tree of its own.

    @Test func theDiffBesideTheFileList() {
        let panes: [Layout.Pane] = [.navigation, .list, .fileListPage, .fileListDiff]
        for mode in DiffMode.allCases {
            // Wide enough for everything in full.
            let wide = Layout.widths(panes, available: 1920, diffMode: mode)
            #expect(wide.strips == [200, 300, Layout.fileListWidth])
            #expect(wide.top == 1160)
            #expect(!wide.treeIsRail, "the diff has no tree here")
            let usual = Layout.widths(panes, available: 1480, diffMode: mode)
            #expect(usual.strips == [200, 300, 260])
            #expect(usual.top == 720)
            // Figma's 1280: the navigation list and the list fold to peeks, oldest first, and
            // the file list stays whole.
            let figma = Layout.widths(panes, available: 1280, diffMode: mode)
            #expect(figma.strips == [peek, peek, 260])
            #expect(figma.peeking == [true, true, false])
            #expect(figma.top == 924)
            // The smallest window: the file list gives way last, so the diff keeps 720.
            let small = Layout.widths(panes, available: 900, diffMode: mode)
            #expect(small.strips == [peek, peek, 84])
            #expect(small.peeking == [true, true, false])
            #expect(small.top == 720)
        }
    }

    @Test func whereTheDiffMeetsThePeekThePeekWins() {
        let panes: [Layout.Pane] = [.navigation, .list, .list, .fileListPage, .fileListDiff]
        for mode in DiffMode.allCases {
            let small = Layout.widths(panes, available: 900, diffMode: mode)
            #expect(small.strips == [peek, peek, peek, peek], "the file list narrows to the peek and no further")
            #expect(small.top == 900 - 4 * peek)
            let figma = Layout.widths(panes, available: 1280, diffMode: mode)
            #expect(figma.strips == [peek, peek, peek, 260])
        }
    }

    @Test func aThreadOverTheDiffBesideTheFileList() {
        let panes: [Layout.Pane] = [.navigation, .list, .fileListPage, .fileListDiff, .thread]
        for mode in DiffMode.allCases {
            let usual = Layout.widths(panes, available: 1480, diffMode: mode)
            #expect(usual.strips == [200, 300, 260, 300])
            #expect(usual.top == Layout.threadWidth)
            let wide = Layout.widths(panes, available: 1920, diffMode: mode)
            #expect(wide.strips == [200, 300, 260, 740], "what the thread does not need goes to the diff beside it")
            let small = Layout.widths(panes, available: 900, diffMode: mode)
            #expect(small.strips == [peek, peek, peek, 336])
            #expect(small.top == Layout.threadWidth)
        }
    }

    @Test func theFileListStacksKeepEveryPeekAndStayInTheWindow() {
        let stacks: [[Layout.Pane]] = [
            [.navigation, .list, .fileListPage], [.navigation, .list, .fileListPage, .fileListDiff],
            [.navigation, .list, .list, .fileListPage, .fileListDiff],
            [.navigation, .list, .fileListPage, .fileListDiff, .thread],
            [.navigation, .list, .list, .fileListPage, .fileListDiff, .thread],
        ]
        for panes in stacks {
            for mode in DiffMode.allCases {
                for width in stride(from: CGFloat(900), through: 2600, by: 10) {
                    let widths = Layout.widths(panes, available: width, diffMode: mode)
                    #expect(widths.strips.allSatisfy { $0 >= peek }, "\(panes) at \(width): \(widths.strips)")
                    #expect(widths.strips.reduce(0, +) + widths.top == width)
                    #expect(!widths.treeIsRail)
                    if panes.last == .fileListDiff, let fileList = widths.strips.last {
                        // The diff gets its 720 unless every strip under it is already a peek.
                        #expect(widths.top >= Layout.fileListDiffMinimumWidth || fileList == peek, "\(panes) at \(width)")
                        #expect(fileList <= Layout.fileListWidth)
                    }
                }
            }
        }
    }

    @Test func olderPanesGiveWayFirst() {
        // The strips give way oldest first: the navigation list folds before a list does.
        let strips = Layout.stripWidths(preferred: [200, 300, 300], available: 1000, topMinimum: 600)
        #expect(strips == [peek, peek, 300])
        let tight = Layout.stripWidths(preferred: [200, 300, 300], available: 700, topMinimum: 600)
        #expect(tight == [peek, peek, peek], "never less than the peek, even when the top gets less than it asks")
        // A strip asked narrower than the peek keeps its width.
        #expect(Layout.stripWidths(preferred: [20, 300], available: 700, topMinimum: 600) == [20, 80])
    }
}
