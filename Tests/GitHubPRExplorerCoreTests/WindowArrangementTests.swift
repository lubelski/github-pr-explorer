import CoreGraphics
import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The seam between the window's two layouts (`WindowStackRule`), and the flush columns as a
/// pure function: which sheet each column shows for every reachable chain, the path in the list
/// column's title bar, the widths across window widths, the least window, that nothing ever
/// overlaps, and what the windows before the one window remembered, carried over once.
@Suite struct FlushColumnsTests {
    typealias Kind = WindowStackLayout.Kind
    let rule = FlushColumns()

    func arrange(_ kinds: [Kind], _ width: CGFloat, geometry: WindowGeometry = WindowGeometry(),
                 navigation: Bool = true) -> WindowArrangement {
        rule.arrange(WindowStackInput(kinds: kinds, windowWidth: width, geometry: geometry, showsNavigationList: navigation))
    }

    /// Every chain the window can reach, as the kinds the window gives the rule: from the
    /// navigation list, through each collection and list, to a page, an overview or a Settings
    /// section, and over a page its diff and a thread, with and without the Files tab.
    static let chains: [[Kind]] = {
        var chains: [[Kind]] = [[.navigation]]
        let lists: [[Kind]] = [[.pullRequestList], [.collectionList], [.collectionList, .pullRequestList], [.settingsList]]
        for list in lists {
            let base = [Kind.navigation] + list
            chains.append(base)
            if list == [.settingsList] {
                chains.append(base + [.settingsSection])
                continue
            }
            guard list.last == .pullRequestList else { continue }
            chains.append(base + [.overview])
            for (page, diff) in [(Kind.page, Kind.diff), (.fileListPage, .fileListDiff)] {
                chains.append(base + [page])
                chains.append(base + [page, diff])
                chains.append(base + [page, diff, .thread])
            }
        }
        return chains
    }()

    @Test func aColumnShowsTheDeepestSheetOfItsKind() {
        for kinds in Self.chains {
            let columns = FlushColumns.columns(kinds)
            let lists = kinds.indices.dropFirst().filter { kinds[$0].isList }
            #expect(columns.list == lists.last, "\(kinds)")
            #expect(columns.lists == Array(lists), "\(kinds)")
            let content = kinds.indices.dropFirst().filter { !kinds[$0].isPagePane }
            let expectedPage = content.last.flatMap { kinds[$0].isList ? nil : $0 }
            #expect(columns.page == expectedPage, "\(kinds)")
            #expect(columns.modal == kinds.indices.filter { kinds[$0].isPagePane }, "\(kinds)")

            let arrangement = arrange(kinds, 1480)
            let shown = Set(arrangement.shownDepths)
            var expected: Set<Int> = [0]
            if let list = columns.list { expected.insert(list) }
            if let page = columns.page { expected.insert(page) }
            #expect(shown == expected, "\(kinds)")
            #expect(arrangement.modal == columns.modal, "\(kinds)")
        }
    }

    @Test func aDiffAndAThreadAreAModalNotAColumn() {
        let arrangement = arrange([.navigation, .pullRequestList, .page, .diff, .thread], 1480)
        #expect(arrangement.modal == [3, 4])
        #expect(arrangement.shownDepths == [0, 1, 2])
        #expect(rule.drawsPagePanesInModal && !LiftedSheets().drawsPagePanesInModal)
        #expect(LiftedSheets().arrange(WindowStackInput(kinds: [.navigation, .pullRequestList, .page, .diff, .thread],
                                                        windowWidth: 1480)).modal.isEmpty)
    }

    @Test func theListColumnNamesThePathOfItsLists() {
        // Repositories, then a repository: "Repositories › acme/api".
        let repository = arrange([.navigation, .collectionList, .pullRequestList, .page], 1480)
        #expect(repository.titlePath(of: 2) == [1, 2])
        #expect(repository.titlePath(of: 3) == [3])
        // Released back to Repositories, it is the only list and names itself.
        #expect(arrange([.navigation, .collectionList], 1480).titlePath(of: 1) == [1])
        #expect(arrange([.navigation, .pullRequestList, .page], 1480).titlePaths.isEmpty)
        #expect(arrange([.navigation, .settingsList, .settingsSection], 1480).titlePaths.isEmpty)
    }

    @Test func everyPaneIsHookedAndNothingOverlaps() {
        for kinds in Self.chains {
            for width in stride(from: CGFloat(700), through: 2600, by: 113) {
                for navigation in [true, false] {
                    let arrangement = arrange(kinds, width, navigation: navigation)
                    let shown = arrangement.shownDepths.map { arrangement.sheets[$0] }
                    for sheet in arrangement.sheets {
                        #expect(sheet.isHooked && !sheet.isCovered && !sheet.roundsLeading && !sheet.roundsTrailing && sheet.top == 0)
                    }
                    for (first, second) in zip(shown, shown.dropFirst()) {
                        #expect(second.leading >= first.trailing - 0.001, "\(kinds) at \(width)")
                        // Columns sit flush: no gap between them either.
                        #expect(abs(second.leading - first.trailing) < 0.001, "\(kinds) at \(width)")
                    }
                    #expect((shown.first?.leading ?? 0) == 0)
                }
            }
        }
    }

    @Test func theListKeepsItsWidthAndThePageGivesFirstDownTo600() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let geometry = WindowGeometry(widths: [.pullRequestList: 420])
        // Room to spare past the page's greatest: dead space beyond it.
        let wide = arrange(kinds, 2400, geometry: geometry)
        #expect(wide.sheets[1].width == 420 && wide.sheets[1].leading == 200)
        #expect(wide.sheets[2].leading == 620 && wide.sheets[2].width == WindowStackLayout.pageGreatestWidth)
        // The page takes the rest, between its greatest and 600.
        for width in stride(from: CGFloat(1220), through: 1660, by: 20) {
            let arrangement = arrange(kinds, width, geometry: geometry)
            #expect(arrangement.sheets[1].width == 420)
            #expect(abs(arrangement.sheets[2].width - (width - 620)) < 0.001)
        }
        // Below the least window, the list gives way to its least, and then the page is clipped.
        let tight = arrange(kinds, 1100, geometry: geometry)
        #expect(tight.sheets[2].width == 600 && tight.sheets[1].width == 300)
        let tighter = arrange(kinds, 900, geometry: geometry)
        #expect(tighter.sheets[1].width == WindowStackLayout.listLeastWidth)
        #expect(tighter.sheets[2].width == 600 && tighter.sheets[2].trailing > 900)
        // Without a page beside it the list keeps its width however narrow the window.
        #expect(arrange([.navigation, .pullRequestList], 700, geometry: geometry).sheets[1].width == 420)
    }

    @Test func aSettingsSectionKeepsItsOwnRange() {
        let kinds: [Kind] = [.navigation, .settingsList, .settingsSection]
        #expect(arrange(kinds, 2000).sheets[2].width == WindowStackLayout.settingsSectionGreatestWidth)
        #expect(arrange(kinds, 900).sheets[2].width == WindowStackLayout.settingsSectionLeastWidth)
        #expect(FlushColumns.leastWidth(.settingsSection) == 560 && FlushColumns.leastWidth(.page) == 600)
    }

    @Test func theNavigationListHidesAndTheColumnsMoveUp() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let hidden = arrange(kinds, 1480, navigation: false)
        #expect(!hidden.sheets[0].isShown)
        #expect(hidden.sheets[1].leading == 0 && hidden.sheets[2].leading == WindowStackLayout.listWidth)
        #expect(rule.canHideNavigationList && !LiftedSheets().canHideNavigationList)
    }

    @Test func theLeastWindowIsWhatTheColumnsShownNeed() {
        func least(_ kinds: [Kind], _ geometry: WindowGeometry = WindowGeometry(), navigation: Bool = true) -> CGFloat {
            rule.minimumWindowWidth(WindowStackInput(kinds: kinds, windowWidth: 0, geometry: geometry, showsNavigationList: navigation))
        }
        let page: [Kind] = [.navigation, .pullRequestList, .page]
        #expect(least(page) == CGFloat(1180))
        #expect(least(page, navigation: false) == CGFloat(980))
        #expect(least(page, WindowGeometry(widths: [.pullRequestList: 260])) == CGFloat(1060))
        #expect(least(page, WindowGeometry(widths: [.pullRequestList: 260]), navigation: false) == 860)
        // A list alone counts the page column at its least, so choosing a row never has to
        // widen the window; nothing chosen counts a list of pull requests.
        #expect(least([.navigation, .pullRequestList]) == least(page))
        #expect(least([.navigation]) == least(page))
        #expect(least([.navigation, .settingsList, .settingsSection]) == CGFloat(980))
        // The page's own panes are a modal and add nothing.
        #expect(least(page + [.diff, .thread]) == least(page))
        // At its least the columns fit exactly.
        for kinds in Self.chains {
            for navigation in [true, false] {
                let width = least(kinds, navigation: navigation)
                let arrangement = arrange(kinds, width, navigation: navigation)
                let trailing = arrangement.shownDepths.map { arrangement.sheets[$0].trailing }.max() ?? 0
                #expect(trailing <= width + 0.001, "\(kinds)")
            }
        }
        #expect(LiftedSheets().minimumWindowWidth(WindowStackInput(kinds: page, windowWidth: 0)) == 900)
    }

    @Test func onlyTheListColumnsEdgeIsDragged() {
        let arrangement = arrange([.navigation, .pullRequestList, .page], 1480)
        #expect(arrangement.edges == [.listWidth(depth: 1, kind: .pullRequestList, x: 580, width: 380)])
        #expect(arrange([.navigation], 1480).edges.isEmpty)
        #expect(!rule.showsGrips && LiftedSheets().showsGrips)
    }

    @Test func liftingIsThePlacementItAlwaysWas() {
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page, .diff]
        let geometry = WindowGeometry(widths: [.pullRequestList: 300])
        for width in [CGFloat(900), 1280, 1560, 2400] {
            let placement = geometry.place(kinds, windowWidth: width, mode: .inline)
            let arrangement = LiftedSheets().arrange(WindowStackInput(kinds: kinds, windowWidth: width, geometry: geometry))
            #expect(arrangement.placement == placement)
            #expect(arrangement.sheets.map(\.leading) == placement.leadingEdges)
            #expect(arrangement.sheets.map(\.width) == placement.drawnWidths)
            #expect(arrangement.sheets.map(\.top) == placement.topEdges)
            #expect(arrangement.sheets.map(\.isHooked) == placement.hooked)
            #expect(arrangement.sheets.map(\.isCovered) == placement.isCovered)
            #expect(arrangement.sheets.allSatisfy { $0.isShown })
        }
    }

    @Test func theStyleFollowsTheSwitch() {
        #expect(WindowLayoutStyle(liftsSheets: false) == .flushColumns)
        #expect(WindowLayoutStyle(liftsSheets: true).rule is LiftedSheets)
        #expect(WindowLayoutStyle.flushColumns.rule is FlushColumns)
    }

    @Test func theModalIsCenteredWithAMargin() {
        let frame = WindowModalLayout.frame(in: CGSize(width: 1480, height: 900))
        #expect(frame == CGRect(x: 24, y: 24, width: 1432, height: 852))
        #expect(WindowModalLayout.diffWidth(panelWidth: 1432, showsThread: true) == 1012)
        #expect(WindowModalLayout.diffWidth(panelWidth: 1432, showsThread: false) == 1432)
    }
}

@Suite struct CarriedWindowStateTests {
    typealias Tabbed = EarlierWindowState.TabbedWindow
    typealias Stack = EarlierWindowState.StackWindow

    let stars = Stars([.savedFilter(SavedFilter.mine.id)])

    @Test func aStarredTabOpensFromItsFavoriteWithItsSelection() {
        let carried = RememberedWindowState.carried(
            from: EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.mine.id, selection: "pull-request:PR_1",
                                                    listWidth: 420, listGrouping: "organization>repository",
                                                    closedGroups: ["organization:globex"])),
            liftsSheets: false, stars: stars)
        #expect(carried.navigation.entries == ["filter:mine", "pullRequest:PR_1"])
        #expect(carried.listGrouping == "organization>repository")
        #expect(carried.closedGroups == ["organization:globex"])
        #expect(carried.geometry.width(.pullRequestList) == 420)
        #expect(carried.showsNavigationList)
    }

    @Test func anotherTabOpensThroughSavedFiltersAndEverythingFromItsRow() {
        let other = RememberedWindowState.carried(
            from: EarlierWindowState(tabbed: Tabbed(selectedFilter: SavedFilter.needsMyReview.id, selection: "group:repository:acme/api")),
            liftsSheets: false, stars: stars)
        #expect(other.navigation.entries == ["collection:savedFilters", "filter:needs-my-review", "group:repository:acme/api"])
        let everything = RememberedWindowState.carried(from: EarlierWindowState(tabbed: Tabbed(listWidth: 300)),
                                                       liftsSheets: false, stars: stars)
        #expect(everything.navigation.entries == ["filter:everything"])
        // A fixed view from before saved filters reads as the saved filter that took its place.
        let fixed = RememberedWindowState.carried(from: EarlierWindowState(tabbed: Tabbed(listView: "mine")),
                                                  liftsSheets: false, stars: stars)
        #expect(fixed.navigation.entries == ["filter:mine"])
    }

    @Test func aWidthFromTheTabbedWindowIsClampedToTheListsRange() {
        let carried = RememberedWindowState.carried(from: EarlierWindowState(tabbed: Tabbed(listWidth: 200)),
                                                    liftsSheets: false, stars: stars)
        #expect(carried.geometry.width(.pullRequestList) == WindowStackLayout.listLeastWidth)
    }

    @Test func theWindowInUseComesFirst() {
        let stackNavigation = WindowNavigation(entries: ["collection:repositories", "repository:acme/api"])
        let geometry = WindowGeometry(widths: [.collectionList: 300], placements: ["navigation/collectionList": 120])
        let earlier = EarlierWindowState(
            tabbed: Tabbed(selectedFilter: SavedFilter.mine.id, listGrouping: "repository"),
            stack: Stack(navigation: stackNavigation.storedValue, listGrouping: "author", closedGroups: ["author:ada-park"],
                         geometry: geometry))
        let lifted = RememberedWindowState.carried(from: earlier, liftsSheets: true, stars: stars)
        #expect(lifted.navigation == stackNavigation)
        #expect(lifted.listGrouping == "author" && lifted.closedGroups == ["author:ada-park"])
        #expect(lifted.geometry == geometry)
        let flush = RememberedWindowState.carried(from: earlier, liftsSheets: false, stars: stars)
        #expect(flush.navigation.entries == ["filter:mine"])
        #expect(flush.listGrouping == "repository")
        // With only the experiment's state, it is taken whichever mode is on.
        let onlyStack = RememberedWindowState.carried(from: EarlierWindowState(stack: earlier.stack), liftsSheets: false,
                                                      stars: stars)
        #expect(onlyStack.navigation == stackNavigation)
        // With only the tabbed window's, that is taken with lifting on too.
        let onlyTabbed = RememberedWindowState.carried(from: EarlierWindowState(tabbed: earlier.tabbed), liftsSheets: true,
                                                       stars: stars)
        #expect(onlyTabbed.navigation.entries == ["filter:mine"])
    }

    @Test func nothingRememberedOpensAllPullRequests() {
        let carried = RememberedWindowState.carried(from: EarlierWindowState(), liftsSheets: false, stars: Stars())
        #expect(carried == RememberedWindowState(navigation: WindowNavigation(entries: ["filter:everything"])))
    }
}
