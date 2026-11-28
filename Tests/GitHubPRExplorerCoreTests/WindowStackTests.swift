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

@Suite struct WindowStackLayoutTests {
    typealias Layout = WindowStackLayout
    typealias Kind = WindowStackLayout.Kind
    let floor = WindowStackLayout.peekFloor
    let standard = WindowGeometry()

    func place(_ kinds: [Kind], _ width: CGFloat, mode: DiffMode = .inline, geometry: WindowGeometry = WindowGeometry())
        -> Layout.Placement {
        geometry.place(kinds, windowWidth: width, mode: mode)
    }

    @Test func theNumbersAreTheDefaults() {
        #expect(floor == 48)
        #expect(standard.width(.navigation) == 200)
        #expect(standard.width(.pullRequestList) == 380)
        #expect(standard.width(.collectionList) == 300)
        #expect(standard.width(.page) == nil, "the page reaches to the window's edge")
        #expect(standard.width(.settingsList) == 220)
        #expect(standard.width(.settingsSection) == nil, "a section reaches to the window's edge")
        #expect(Layout.leastWidth(.page) == 760)
        #expect(Layout.leastWidth(.settingsList) == 180)
        #expect(Layout.leastWidth(.settingsSection) == 560)
    }

    @Test func theNavigationListAloneIsItsOwnWidth() {
        let placement = place([.navigation], 900)
        #expect(placement.leadingEdges == [0])
        #expect(placement.drawnWidths == [200])
        #expect(placement.topTrailingEdge == 200, "the space beside it is empty")
    }

    @Test func aListSitsBesideTheWholeNavigationList() {
        for width in stride(from: CGFloat(900), through: 2400, by: 50) {
            let placement = place([.navigation, .pullRequestList], width)
            #expect(placement.visibleWidths == [200, 380])
            #expect(placement.drawnWidths == [200, 380])
        }
    }

    @Test func aPullRequestOpenFromAList() {
        let wide = place([.navigation, .pullRequestList, .page], 1480)
        #expect(wide.visibleWidths == [200, 380, 900])
        // 200 + 380 + 760 is 60 over: the navigation list gives up only that.
        let figma = place([.navigation, .pullRequestList, .page], 1280)
        #expect(figma.visibleWidths == [140, 380, 760])
        let small = place([.navigation, .pullRequestList, .page], 900)
        // 440 over: the navigation list to the floor, then the list the rest.
        #expect(small.visibleWidths == [floor, 92, 760])
        #expect(small.drawnWidths[1] == 380, "the list keeps its own width under the page")
    }

    @Test func coveredPanesGiveWayOldestFirstEachToTheFloorBeforeTheNext() {
        // 200 + 300 + 380 + 760 = 1640.
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        #expect(place(kinds, 1640).visibleWidths == [200, 300, 380, 760])
        #expect(place(kinds, 1560).visibleWidths == [120, 300, 380, 760], "only as much as is needed")
        #expect(place(kinds, 1280).visibleWidths == [floor, 92, 380, 760])
        #expect(place(kinds, 1000).visibleWidths == [floor, floor, 144, 760])
        // The smallest window: every list at the floor, and the page gets what is left.
        #expect(place(kinds, 900).visibleWidths == [floor, floor, floor, 756])
    }

    @Test func thePageIsDrawnAsWideAsItWasOnTop() {
        let page = place([.navigation, .pullRequestList, .page], 1480)
        let diff = place([.navigation, .pullRequestList, .page, .diff], 1480)
        // The diff makes older panes give way, but the page under it keeps the width it had.
        #expect(diff.visibleWidths[0] == floor)
        #expect(diff.drawnWidths[2] == page.drawnWidths[2])
        #expect(diff.leadingEdges[2] < page.leadingEdges[2])
    }

    @Test func aThreadDoesNotChangeTheDiffUnderIt() {
        for mode in DiffMode.allCases {
            for width in stride(from: CGFloat(900), through: 2600, by: 20) {
                let diff = place([.navigation, .pullRequestList, .page, .diff], width, mode: mode)
                let thread = place([.navigation, .pullRequestList, .page, .diff, .thread], width, mode: mode)
                #expect(thread.drawnWidths[3] == diff.drawnWidths[3], "\(width): the diff is not reflowed by its thread")
                #expect(Layout.treeIsRail(diffWidth: thread.drawnWidths[3], mode: mode)
                        == Layout.treeIsRail(diffWidth: diff.drawnWidths[3], mode: mode))
                #expect(thread.visibleWidths.last == Layout.threadWidth || thread.visibleWidths.dropLast().allSatisfy { $0 == floor })
            }
        }
    }

    @Test func theDiffBesideTheFileList() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .fileListPage, .fileListDiff]
        for mode in DiffMode.allCases {
            let wide = place(kinds, 1920, mode: mode)
            #expect(wide.visibleWidths == [200, 380, 260, 1080])
            let figma = place(kinds, 1280, mode: mode)
            #expect(figma.visibleWidths == [floor, 252, 260, 720])
            let small = place(kinds, 900, mode: mode)
            #expect(small.visibleWidths == [floor, floor, 84, 720], "the file list gives way last")
        }
    }

    @Test func settingsAndASection() {
        let list = place([.navigation, .settingsList], 1280)
        #expect(list.visibleWidths == [200, 220])
        #expect(list.topTrailingEdge == 420, "the space beside the list is empty")
        let kinds: [Kind] = [.navigation, .settingsList, .settingsSection]
        #expect(place(kinds, 1280).visibleWidths == [200, 220, 860])
        // 200 + 220 + 560 = 980: at the smallest window the navigation list gives way 80 points.
        #expect(place(kinds, 900).visibleWidths == [120, 220, 560])
        #expect(place(kinds, 900).drawnWidths[1] == 220, "the list keeps its own width")
        var dragged = WindowGeometry()
        dragged.setWidth(100, for: .settingsList)
        #expect(dragged.width(.settingsList) == Layout.settingsListLeastWidth)
    }

    @Test func aListDraggedWiderThanTheWindowIsNotCapped() {
        var geometry = WindowGeometry()
        geometry.setWidth(3000, for: .pullRequestList)
        #expect(geometry.width(.pullRequestList) == 3000)
        let placement = place([.navigation, .pullRequestList], 1280, geometry: geometry)
        #expect(placement.visibleWidths == [floor, 1280 - floor], "the covered list gives way to the floor, no further")
        #expect(placement.drawnWidths[1] == 3000)
        geometry.setWidth(10, for: .pullRequestList)
        #expect(geometry.width(.pullRequestList) == Layout.pullRequestListLeastWidth, "never under the least")
        geometry.resetWidth(.pullRequestList)
        #expect(geometry.width(.pullRequestList) == 380)
        geometry.setWidth(500, for: .page)
        #expect(geometry.width(.page) == nil, "only a list has a width of its own")
    }

    @Test func aDraggedPeekIsFromTheFloorToTheFullWidth() {
        var geometry = WindowGeometry()
        geometry.setPeek(10, for: .pullRequestList, fullWidth: 380)
        #expect(geometry.peek(.pullRequestList, mode: .inline) == floor)
        geometry.setPeek(900, for: .pullRequestList, fullWidth: 380)
        #expect(geometry.peek(.pullRequestList, mode: .inline) == 380)
        geometry.setPeek(120, for: .pullRequestList, fullWidth: 380)
        #expect(place([.navigation, .pullRequestList, .page], 1480, geometry: geometry).visibleWidths == [200, 120, 1160])
        geometry.resetPeek(.pullRequestList)
        #expect(geometry.peek(.pullRequestList, mode: .inline) == nil, "a list shows whole by default")
        geometry.setPeek(520, for: .page, fullWidth: 1000)
        #expect(place([.navigation, .pullRequestList, .page, .diff], 1920, geometry: geometry).visibleWidths[2] == 520)
        // Side by side, the page shows its floor unless the person set a peek.
        #expect(WindowGeometry().peek(.page, mode: .sideBySide) == floor)
    }

    static let stacks: [[Kind]] = [
        [.navigation], [.navigation, .collectionList], [.navigation, .pullRequestList],
        [.navigation, .pullRequestList, .page], [.navigation, .pullRequestList, .overview],
        [.navigation, .collectionList, .pullRequestList], [.navigation, .collectionList, .pullRequestList, .page],
        [.navigation, .collectionList, .pullRequestList, .overview],
        [.navigation, .pullRequestList, .page, .diff], [.navigation, .pullRequestList, .page, .diff, .thread],
        [.navigation, .collectionList, .pullRequestList, .page, .diff, .thread],
        [.navigation, .pullRequestList, .fileListPage, .fileListDiff],
        [.navigation, .collectionList, .pullRequestList, .fileListPage, .fileListDiff, .thread],
        [.navigation, .settingsList], [.navigation, .settingsList, .settingsSection],
    ]

    @Test func everyCoveredPaneShowsAtLeastTheFloorAndNothingLeavesTheWindow() {
        for kinds in Self.stacks {
            for mode in DiffMode.allCases {
                for width in stride(from: CGFloat(900), through: 2600, by: 10) {
                    let placement = place(kinds, width, mode: mode)
                    let covered = placement.visibleWidths.dropLast()
                    #expect(covered.allSatisfy { $0 >= floor }, "\(kinds) at \(width): \(placement.visibleWidths)")
                    #expect(placement.visibleWidths.reduce(0, +) <= width + 0.001, "\(kinds) at \(width)")
                    if !(kinds.last?.isList ?? false) {
                        #expect(abs(placement.visibleWidths.reduce(0, +) - width) < 0.001, "the top reaches the edge")
                    }
                    for index in covered.indices {
                        #expect(placement.drawnWidths[index] >= placement.visibleWidths[index], "no gap under a pane")
                    }
                }
            }
        }
    }

    @Test func theResultChangesContinuouslyAsTheWindowWidens() {
        var dragged = WindowGeometry()
        dragged.setWidth(700, for: .pullRequestList)
        dragged.setPeek(150, for: .navigation, fullWidth: 200)
        for geometry in [WindowGeometry(), dragged] {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    var before = place(kinds, 900, mode: mode, geometry: geometry)
                    for width in stride(from: CGFloat(901), through: 2600, by: 1) {
                        let after = place(kinds, width, mode: mode, geometry: geometry)
                        for values in [\Layout.Placement.leadingEdges, \.visibleWidths, \.drawnWidths] {
                            for (old, new) in zip(before[keyPath: values], after[keyPath: values]) {
                                #expect(abs(new - old) <= 1.001, "\(kinds) at \(width): \(old) to \(new)")
                            }
                        }
                        before = after
                    }
                }
            }
        }
    }

    /// The third principle as the rule states it: every pane is laid out at the width it had on
    /// top, however much of it a pane over it hides. A list is its own width; any other pane is
    /// as wide as when it was the top of the panes under it. Nothing a pane draws (the page's
    /// header, its tab strip, a list's search field, the diff's header) is given its visible
    /// width, so covering it only hides it.
    @Test func coveringNeverChangesTheWidthAPaneIsLaidOutTo() {
        var dragged = WindowGeometry()
        dragged.setWidth(700, for: .pullRequestList)
        dragged.setPeek(150, for: .page, fullWidth: 900)
        for geometry in [WindowGeometry(), dragged] {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 25) {
                        let whole = place(kinds, width, mode: mode, geometry: geometry)
                        for index in kinds.indices.dropLast() {
                            let onTop = place(Array(kinds[...index]), width, mode: mode, geometry: geometry)
                            #expect(whole.drawnWidths[index] == onTop.drawnWidths[index],
                                    "\(kinds) at \(width): pane \(index) is \(whole.drawnWidths[index]) covered, \(onTop.drawnWidths[index]) on top")
                            #expect(whole.drawnWidths[index] >= whole.visibleWidths[index])
                        }
                    }
                }
            }
        }
        // The case from the four-deep render: three lists under a page at 1280 leave the page its
        // least, 760, on top and under the diff alike.
        let page = place([.navigation, .collectionList, .pullRequestList, .page], 1280)
        let covered = place([.navigation, .collectionList, .pullRequestList, .page, .diff], 1280)
        #expect(page.drawnWidths[3] == 760)
        #expect(covered.drawnWidths[3] == 760)
        #expect(covered.visibleWidths[3] == 196)
    }

    @Test func thePlainRule() {
        typealias Pane = Layout.Pane
        let list = Pane(ownWidth: 300, preferredPeek: nil, need: 300)
        let page = Pane(ownWidth: nil, preferredPeek: 300, need: 600)
        // A peek asked narrower than the floor keeps its width.
        let thin = Pane(ownWidth: 300, preferredPeek: 20, need: 300)
        #expect(Layout.place([thin, page], windowWidth: 700).visibleWidths == [20, 680])
        #expect(Layout.place([list, list, page], windowWidth: 700).visibleWidths == [floor, 52, 600], "the second gives only what is still needed")
        #expect(Layout.place([], windowWidth: 700).leadingEdges.isEmpty)
    }
}
