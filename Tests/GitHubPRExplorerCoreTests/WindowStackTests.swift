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

    /// Two lists of widths are the same to a thousandth of a point.
    func same(_ a: [CGFloat], _ b: [CGFloat]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.001 }
    }

    /// `room` shared in proportion to `weights`, out of `total`.
    func part(_ room: CGFloat, of weights: [CGFloat], total: CGFloat) -> [CGFloat] {
        weights.map { room * $0 / total }
    }

    /// The ratio of two covered panes' visible widths.
    func ratio(_ placement: Layout.Placement, _ a: Int, _ b: Int) -> CGFloat {
        placement.visibleWidths[a] / placement.visibleWidths[b]
    }

    @Test func theNumbersAreTheDefaults() {
        #expect(floor == 48)
        #expect(standard.width(.navigation) == 200)
        #expect(standard.width(.pullRequestList) == 380)
        #expect(standard.width(.collectionList) == 300)
        #expect(standard.width(.page) == nil, "the page reaches to the window's edge")
        #expect(standard.width(.settingsList) == 220)
        #expect(standard.width(.settingsSection) == nil, "a section reaches to the window's edge")
        #expect(standard.ownWidth(.thread) == 420, "a thread has a width of its own")
        #expect(standard.ownWidth(.diff) == nil)
        #expect(Kind.thread.hasOwnWidth && !Kind.thread.isList && Kind.pullRequestList.hasOwnWidth && !Kind.page.hasOwnWidth)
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
        #expect(wide.visibleWidths == [200, 380, 900], "with room, the lists show whole and do not grow")
        // 200 + 380 + 760 is 60 over: both lists give way, in proportion.
        let figma = place([.navigation, .pullRequestList, .page], 1280)
        #expect(same(figma.visibleWidths, part(520, of: [200, 380], total: 580) + [760]))
        let small = place([.navigation, .pullRequestList, .page], 900)
        #expect(same(small.visibleWidths, part(140, of: [200, 380], total: 580) + [760]))
        #expect(small.drawnWidths[1] == 380, "the list keeps its own width under the page")
    }

    @Test func coveredPanesShrinkTogetherInProportionEachNoFurtherThanTheFloor() {
        // 200 + 300 + 380 + 760 = 1640.
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        #expect(place(kinds, 1640).visibleWidths == [200, 300, 380, 760])
        let some = place(kinds, 1560)
        #expect(same(some.visibleWidths, part(800, of: [200, 300, 380], total: 880) + [760]))
        #expect(abs(ratio(some, 0, 2) - 200 / 380) < 0.0001, "the proportions hold")
        // At 1000 the room is 240: in proportion the navigation list would show 54.5, the list
        // of things 81.8 and the pull requests 103.6, all above the floor.
        #expect(same(place(kinds, 1000).visibleWidths, part(240, of: [200, 300, 380], total: 880) + [760]))
        // At 920 the room is 160: the navigation list reaches the floor and drops out, and the
        // other two share the other 112 in proportion.
        #expect(same(place(kinds, 920).visibleWidths, [48, 112 * 300 / 680, 112 * 380 / 680, 760]))
        // The smallest window: every list at the floor, and the page gets what is left.
        #expect(same(place(kinds, 900).visibleWidths, [floor, floor, floor, 756]))
    }

    @Test func thePageIsDrawnAsWideAsItWasOnTop() {
        let page = place([.navigation, .pullRequestList, .page], 1480)
        let diff = place([.navigation, .pullRequestList, .page, .diff], 1480)
        // The diff makes the panes under it give way together, but the page keeps its width.
        #expect(same(Array(diff.visibleWidths.prefix(3)), part(540, of: [200, 380, 300], total: 880)))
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
                #expect(thread.drawnWidths[4] == Layout.threadWidth, "a thread is its own width")
                // Until it is placed, a thread rests at the window's trailing edge, and the diff
                // shows the room beside it.
                #expect(abs(thread.topTrailingEdge - width) < 0.001 || thread.visibleWidths.dropLast().allSatisfy { $0 == floor })
            }
        }
    }

    @Test func theDiffBesideTheFileList() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .fileListPage, .fileListDiff]
        for mode in DiffMode.allCases {
            let wide = place(kinds, 1920, mode: mode)
            #expect(wide.visibleWidths == [200, 380, 260, 1080])
            let figma = place(kinds, 1280, mode: mode)
            #expect(same(figma.visibleWidths, part(560, of: [200, 380, 260], total: 840) + [720]))
            // At the smallest window the navigation list reaches the floor first.
            let small = place(kinds, 900, mode: mode)
            #expect(same(small.visibleWidths, [48, 132 * 380 / 640, 132 * 260 / 640, 720]))
        }
    }

    @Test func settingsAndASection() {
        let list = place([.navigation, .settingsList], 1280)
        #expect(list.visibleWidths == [200, 220])
        #expect(list.topTrailingEdge == 420, "the space beside the list is empty")
        let kinds: [Kind] = [.navigation, .settingsList, .settingsSection]
        #expect(place(kinds, 1280).visibleWidths == [200, 220, 860])
        // 200 + 220 + 560 = 980: at the smallest window the two lists give way 80 points together.
        #expect(same(place(kinds, 900).visibleWidths, part(340, of: [200, 220], total: 420) + [560]))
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
        #expect(placement.visibleWidths == [floor, 1280 - floor], "wider than the room, it sits at the leading limit")
        #expect(placement.drawnWidths[1] == 3000)
        geometry.setWidth(10, for: .pullRequestList)
        #expect(geometry.width(.pullRequestList) == Layout.pullRequestListLeastWidth, "never under the least")
        geometry.resetWidth(.pullRequestList)
        #expect(geometry.width(.pullRequestList) == 380)
        geometry.setWidth(500, for: .page)
        #expect(geometry.width(.page) == nil, "only a list has a width it can be dragged to")
    }

    // MARK: The driving edge

    /// Drags the driving edge of `kinds` from where it is by `translation`, as one drag.
    func drag(_ kinds: [Kind], _ width: CGFloat, by translation: CGFloat, mode: DiffMode = .inline,
              from geometry: WindowGeometry = WindowGeometry()) -> WindowGeometry {
        var dragged = geometry
        dragged.drive(kinds, windowWidth: width, mode: mode, start: place(kinds, width, mode: mode, geometry: geometry),
                      by: translation)
        return dragged
    }

    @Test func aPageThatFillsIsResizedAndThePanesUnderItKeepTheirProportions() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        // At 1480 the page starts at 580, the lists whole. Wider to the leading side:
        let wider = place(kinds, 1480, geometry: drag(kinds, 1480, by: -200))
        #expect(same(wider.visibleWidths, part(380, of: [200, 380], total: 580) + [1100]))
        #expect(abs(ratio(wider, 0, 1) - 200 / 380) < 0.0001)
        // Narrower: the lists already show whole, so the edge stops there.
        #expect(place(kinds, 1480, geometry: drag(kinds, 1480, by: 300)).visibleWidths == [200, 380, 900])
        // From the wider page back the other way, the lists grow back to whole and no further.
        let back = place(kinds, 1480, geometry: drag(kinds, 1480, by: 1000, from: drag(kinds, 1480, by: -200)))
        #expect(back.visibleWidths == [200, 380, 900])
        // All the way: every pane under it at the floor.
        let widest = place(kinds, 1480, geometry: drag(kinds, 1480, by: -2000))
        #expect(widest.visibleWidths == [floor, floor, 1480 - 2 * floor])
    }

    @Test func theTopPaneNeverGoesUnderItsLeastWidth() {
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        // At 1280 the page has its least, 760: dragging its edge toward the trailing side does nothing.
        let start = place(kinds, 1280)
        #expect(abs(start.visibleWidths[3] - 760) < 0.001)
        let pushed = place(kinds, 1280, geometry: drag(kinds, 1280, by: 400))
        #expect(same(pushed.visibleWidths, start.visibleWidths))
        for stack in Self.stacks where !(stack.last?.hasOwnWidth ?? true) {
            for translation in stride(from: CGFloat(-1500), through: 1500, by: 50) {
                for width in [CGFloat(900), 1280, 1920] {
                    let placement = place(stack, width, geometry: drag(stack, width, by: translation))
                    let least = Layout.leastWidth(stack.last!)
                    let room = width - CGFloat(stack.count - 1) * floor
                    #expect(placement.visibleWidths.last! >= min(least, room) - 0.001, "\(stack) at \(width) by \(translation)")
                }
            }
        }
    }

    @Test func aPaneAtTheFloorDropsOutAndTheOthersShareTheRest() {
        // In proportion 200 : 380, a leading edge at 120 would leave the navigation list 41.
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let placement = place(kinds, 1480, geometry: drag(kinds, 1480, by: 120 - 580))
        #expect(same(placement.visibleWidths, [floor, 120 - floor, 1360]))
    }

    @Test func eachPaneStopsAtItsOwnWidthAndTheOthersShareTheRest() {
        // Shared directly: the second pane reaches its own width, and the first takes the rest.
        let shared = Layout.share(450, weights: [100, 300], least: [48, 48], most: [200, 300])
        #expect(same(shared, [150, 300]))
        #expect(same(Layout.share(10, weights: [100, 300], least: [48, 48], most: [200, 300]), [48, 48]))
        #expect(same(Layout.share(900, weights: [100, 300], least: [48, 48], most: [200, 300]), [200, 300]))
        // In the window: a list moved over the navigation list and a list of things, then back.
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList]
        let over = drag(kinds, 1600, by: -300)
        #expect(same(place(kinds, 1600, geometry: over).visibleWidths.dropLast().map { $0 }, [80, 120]))
        let back = place(kinds, 1600, geometry: drag(kinds, 1600, by: 1000, from: over))
        #expect(back.visibleWidths == [200, 300, 380], "back to whole and no further")
    }

    @Test func aListOnTopIsMovedAndLeavesDeadSpace() throws {
        let kinds: [Kind] = [.navigation, .pullRequestList]
        let resting = place(kinds, 1280)
        #expect(resting.topTrailingEdge == 580)
        #expect(1280 - resting.topTrailingEdge == 700, "dead space beside the list")
        let moved = drag(kinds, 1280, by: -100)
        let placement = place(kinds, 1280, geometry: moved)
        #expect(placement.leadingEdges == [0, 100])
        #expect(placement.drawnWidths[1] == 380, "the list keeps its width")
        #expect(1280 - placement.topTrailingEdge == 800, "and the dead space grows")
        // What the drag remembers: the navigation list's visible width, and where the list is.
        #expect(moved.peeks[.navigation] == 100)
        #expect(moved.places[.pullRequestList] == 100)
        // All the way: the navigation list at the floor.
        #expect(place(kinds, 1280, geometry: drag(kinds, 1280, by: -1000)).leadingEdges == [0, floor])
        // A double click puts both back.
        var reset = moved
        reset.resetDriving(kinds)
        #expect(reset == WindowGeometry())
    }

    @Test func aListOnTopCannotBeDraggedOutOfTheWindow() {
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList]
        // At 900 the room for the list is 520, which the two under it prefer (500) fits.
        let start = place(kinds, 900)
        #expect(start.leadingEdges.last == 500)
        // Toward the trailing side, the lists under it show whole already: it stays.
        #expect(place(kinds, 900, geometry: drag(kinds, 900, by: 400)).leadingEdges.last == 500)
        // A place remembered from a wider window is kept only as far as the window allows.
        let placed = drag(kinds, 1600, by: 0)
        #expect(placed.places[.pullRequestList] == 500)
        var wide = WindowGeometry(places: [.pullRequestList: 480])
        #expect(place(kinds, 1600, geometry: wide).leadingEdges.last == 480)
        #expect(place(kinds, 700, geometry: wide).topTrailingEdge == 700, "its trailing edge stays in the window")
        // Wider than the room, it sits at the leading limit, every pane under it at the floor.
        wide.setWidth(1000, for: .pullRequestList)
        #expect(place(kinds, 900, geometry: wide).leadingEdges.last == 2 * floor)
    }

    @Test func aThreadIsMovedOverTheDiffAndRestsAtTheTrailingEdgeUntilThen() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page, .diff, .thread]
        let resting = place(kinds, 2400)
        #expect(resting.topTrailingEdge == 2400, "the diff shows the room beside it")
        #expect(same(Array(resting.visibleWidths.prefix(3)), [200, 380, 300]), "the others sit at their preferred widths")
        let moved = drag(kinds, 2400, by: -300)
        let placement = place(kinds, 2400, geometry: moved)
        #expect(abs(placement.leadingEdges[4] - (resting.leadingEdges[4] - 300)) < 0.001)
        #expect(placement.drawnWidths[4] == 420)
        #expect(moved.places[.thread] != nil)
        // Back to the trailing edge, it rests there again and remembers no place.
        #expect(drag(kinds, 2400, by: 1000, from: moved).places[.thread] == nil)
    }

    @Test func aDragDoesNotReflowThePanesUnderItWhileItLasts() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page, .diff]
        let settled = WindowGeometry()
        let live = drag(kinds, 1600, by: -200, from: settled)
        let during = live.place(kinds, windowWidth: 1600, mode: .inline, settled: settled)
        let before = settled.place(kinds, windowWidth: 1600, mode: .inline)
        #expect(during.drawnWidths[2] == before.drawnWidths[2], "the page under the diff keeps its width during the drag")
        #expect(during.leadingEdges[3] < before.leadingEdges[3])
    }

    @Test func aDragRemembersEachCoveredKindAndAppliesItTheNextTimeThatKindIsCovered() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let dragged = drag(kinds, 1480, by: -200)
        #expect(dragged.peeks[.navigation] != nil && dragged.peeks[.pullRequestList] != nil)
        #expect(dragged.places.isEmpty, "a page that fills has no place")
        // The list of pull requests under an overview shows what the drag left it.
        let overview = place([.navigation, .pullRequestList, .overview], 1480, geometry: dragged)
        #expect(abs(overview.visibleWidths[1] - dragged.peeks[.pullRequestList]!) < 0.001)
        // Keys: one per kind, under the window's prefix.
        #expect(WindowGeometry.peekKey(.navigation, prefix: "PaneStackWindow.") == "PaneStackWindow.peek.navigation")
        #expect(WindowGeometry.placeKey(.pullRequestList, prefix: "PaneStackWindow.") == "PaneStackWindow.place.pullRequestList")
        #expect(WindowGeometry.widthKey(.pullRequestList, prefix: "PaneStackWindow.") == "PaneStackWindow.width.pullRequestList")
    }

    @Test func proportionsHoldWhenTheWindowNarrowsAfterADrag() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let geometry = WindowGeometry(peeks: [.navigation: 100, .pullRequestList: 300])
        for width in stride(from: CGFloat(1300), through: 1100, by: -10) {
            let placement = place(kinds, width, geometry: geometry)
            let room = width - 760
            #expect(same(Array(placement.visibleWidths.prefix(2)), [min(400, room) / 4, min(400, room) * 3 / 4]), "\(width)")
        }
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

    /// A few geometries a person could leave: none, a wide list, peeks dragged, a list placed.
    static let geometries: [WindowGeometry] = [
        WindowGeometry(),
        WindowGeometry(widths: [.pullRequestList: 700], peeks: [.navigation: 150]),
        WindowGeometry(peeks: [.page: 520, .pullRequestList: 120]),
        WindowGeometry(places: [.pullRequestList: 90, .collectionList: 400, .thread: 1000]),
    ]

    @Test func everyCoveredPaneShowsAtLeastTheFloorAndNothingLeavesTheWindow() {
        for geometry in Self.geometries {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 10) {
                        let placement = place(kinds, width, mode: mode, geometry: geometry)
                        let covered = placement.visibleWidths.dropLast()
                        #expect(covered.allSatisfy { $0 >= floor - 0.001 }, "\(kinds) at \(width): \(placement.visibleWidths)")
                        #expect(placement.visibleWidths.reduce(0, +) <= width + 0.001, "\(kinds) at \(width)")
                        if !(kinds.last?.hasOwnWidth ?? false) {
                            #expect(abs(placement.visibleWidths.reduce(0, +) - width) < 0.001, "the top reaches the edge")
                        }
                        for index in covered.indices {
                            #expect(placement.drawnWidths[index] >= placement.visibleWidths[index] - 0.001, "no gap under a pane")
                            let own = geometry.ownWidth(kinds[index]) ?? .infinity
                            #expect(placement.visibleWidths[index] <= own + 0.001, "a covered pane never shows more than it is")
                        }
                    }
                }
            }
        }
    }

    /// No edge moves more than the window's edge did.
    @Test func theResultChangesContinuouslyAsTheWindowWidens() {
        for geometry in Self.geometries {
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

    /// No edge moves more than the pointer did (2 points a step), and the covered panes keep the
    /// proportions they had when the drag began wherever none is held at the floor or at its
    /// own width.
    @Test func theResultChangesContinuouslyAsTheDrivingEdgeIsDragged() {
        for geometry in Self.geometries {
            for kinds in Self.stacks where kinds.count > 1 {
                for mode in DiffMode.allCases {
                    for width in [CGFloat(900), 1280, 1920] {
                        let start = place(kinds, width, mode: mode, geometry: geometry)
                        var before = start
                        // From where the pointer went down, out one way, then back and out the other.
                        let sweep = Array(stride(from: CGFloat(0), through: -1500, by: -2))
                            + Array(stride(from: CGFloat(-1500), through: 1500, by: 2))
                        for translation in sweep {
                            var live = geometry
                            live.drive(kinds, windowWidth: width, mode: mode, start: start, by: translation)
                            let after = live.place(kinds, windowWidth: width, mode: mode, settled: geometry)
                            for (old, new) in zip(before.leadingEdges, after.leadingEdges) {
                                #expect(abs(new - old) <= 2.001, "\(kinds) at \(width) by \(translation): \(old) to \(new)")
                            }
                            let covered = kinds.count - 1
                            let free = (0..<covered).filter { index in
                                let shown = after.visibleWidths[index]
                                return shown > floor + 0.001 && shown < start.drawnWidths[index] - 0.001
                            }
                            if free.count >= 2 {
                                let a = free[0], b = free[1]
                                #expect(abs(after.visibleWidths[a] / after.visibleWidths[b]
                                            - start.visibleWidths[a] / start.visibleWidths[b]) < 0.001,
                                        "\(kinds) at \(width) by \(translation): proportions")
                            }
                            before = after
                        }
                    }
                }
            }
        }
    }

    /// The third principle as the rule states it: every pane is laid out at the width it had on
    /// top, however much of it a pane over it hides. A pane with a width of its own is that
    /// wide; any other pane is as wide as when it was the top of the panes under it. Nothing a
    /// pane draws (the page's header, its tab strip, a list's search field, the diff's header)
    /// is given its visible width, so covering it only hides it.
    @Test func coveringNeverChangesTheWidthAPaneIsLaidOutTo() {
        for geometry in Self.geometries {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 25) {
                        let whole = place(kinds, width, mode: mode, geometry: geometry)
                        for index in kinds.indices.dropLast() where !kinds[index].hasOwnWidth {
                            let onTop = place(Array(kinds[...index]), width, mode: mode, geometry: geometry)
                            #expect(whole.drawnWidths[index] == onTop.drawnWidths[index],
                                    "\(kinds) at \(width): pane \(index) is \(whole.drawnWidths[index]) covered, \(onTop.drawnWidths[index]) on top")
                            #expect(whole.drawnWidths[index] >= whole.visibleWidths[index] - 0.001)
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
        #expect(abs(covered.visibleWidths[3] - 340 * 300 / 1180) < 0.001)
    }

    @Test func thePlainRule() {
        typealias Pane = Layout.Pane
        let list = Pane(ownWidth: 300, preferredVisible: nil, need: 300)
        let page = Pane(ownWidth: nil, preferredVisible: 300, need: 600)
        // A peek asked narrower than the floor keeps its width.
        let thin = Pane(ownWidth: 300, preferredVisible: 20, need: 300)
        #expect(Layout.place([thin, page], windowWidth: 700).visibleWidths == [20, 680])
        #expect(same(Layout.place([list, list, page], windowWidth: 700).visibleWidths, [50, 50, 600]),
                "the two share the 100 points in proportion")
        #expect(Layout.place([], windowWidth: 700).leadingEdges.isEmpty)
    }
}
