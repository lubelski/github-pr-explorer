import CoreGraphics
import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// `WindowStackLayout` and `WindowGeometry`, against `planning/window-principles.md`: every view
/// has a width range, every sheet is moved by its own leading edge without disturbing the
/// others until a limit catches, the layout is a function of the window, the stack and what was
/// placed by hand, and a pane is hooked beside the pane under it or unhooked over it.
@Suite struct WindowStackLayoutTests {
    typealias Layout = WindowStackLayout
    typealias Kind = WindowStackLayout.Kind
    let floor = WindowStackLayout.peekFloor
    let drop = WindowStackLayout.drop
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

    /// Drags the leading edge of pane `pane` of `kinds` (the top by default) from where it is by
    /// `translation`, as one drag.
    func drag(_ kinds: [Kind], _ width: CGFloat, pane: Int? = nil, by translation: CGFloat, mode: DiffMode = .inline,
              from geometry: WindowGeometry = WindowGeometry()) -> WindowGeometry {
        var dragged = geometry
        dragged.drag(kinds, windowWidth: width, mode: mode, pane: pane ?? kinds.count - 1,
                     start: place(kinds, width, mode: mode, geometry: geometry), by: translation)
        return dragged
    }

    /// A geometry with one sheet placed: the last of `kinds` at `edge`.
    func placed(_ kinds: [Kind], at edge: CGFloat, in geometry: WindowGeometry = WindowGeometry()) -> WindowGeometry {
        WindowGeometry(widths: geometry.widths, placements: geometry.placements.merging([WindowGeometry.path(kinds): edge]) { $1 })
    }

    // MARK: Width ranges

    @Test func everyViewHasAWidthRange() {
        func range(_ kind: Kind) -> (CGFloat, CGFloat) { (Layout.range(kind).least, Layout.range(kind).greatest) }
        #expect(floor == 48)
        #expect(range(.navigation) == (200, 200) && Layout.range(.navigation).isFixed)
        #expect(range(.pullRequestList) == (260, 520) && range(.collectionList) == (260, 520))
        #expect(standard.width(.pullRequestList) == 380 && standard.width(.collectionList) == 380)
        #expect(range(.overview) == (600, 1040))
        #expect(range(.page) == (760, 1040) && range(.fileListPage) == (760, 1040))
        #expect(range(.settingsList) == (180, 320) && standard.width(.settingsList) == 220)
        #expect(range(.settingsSection) == (560, 720))
        #expect(range(.thread) == (420, 420) && Layout.range(.thread).isFixed)
        #expect(range(.diff) == (760, .infinity), "720 points of code beside the tree's rail, and no greatest")
        #expect(Layout.roomyWidth(.diff) == 940, "room for the full tree when the panes under it can give it")
        #expect(range(.fileListDiff) == (720, .infinity))
        #expect(standard.width(.page) == nil && standard.ownWidth(.thread) == 420 && standard.ownWidth(.diff) == nil)
        #expect(Kind.thread.hasOwnWidth && Kind.pullRequestList.hasOwnWidth && !Kind.page.hasOwnWidth)
        #expect(Layout.hookSnap == 8)
    }

    @Test func aListsWidthIsClampedToItsRange() {
        var geometry = WindowGeometry()
        geometry.setWidth(3000, for: .pullRequestList)
        #expect(geometry.width(.pullRequestList) == 520)
        geometry.setWidth(10, for: .pullRequestList)
        #expect(geometry.width(.pullRequestList) == 260)
        geometry.setWidth(300, for: .navigation)
        #expect(geometry.width(.navigation) == 200, "the navigation list has one width")
        geometry.resetWidth(.pullRequestList)
        #expect(geometry.width(.pullRequestList) == 380)
        geometry.setWidth(500, for: .page)
        #expect(geometry.width(.page) == nil, "only a list has a width the person sets")
        // A width remembered from before the ranges is clamped when read.
        let stored = WindowGeometry(widths: [.pullRequestList: 900, .collectionList: 100, .settingsList: 400])
        #expect(stored.width(.pullRequestList) == 520 && stored.width(.collectionList) == 260 && stored.width(.settingsList) == 320)
    }

    /// No pane's frame is ever outside its view's range: a sheet is as wide as its view.
    @Test func noPaneIsDrawnOutsideItsRange() {
        for geometry in Self.geometries {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 10) {
                        let placement = place(kinds, width, mode: mode, geometry: geometry)
                        for (index, kind) in kinds.enumerated() {
                            let range = Layout.range(kind), drawn = placement.drawnWidths[index]
                            #expect(drawn >= range.least - 0.001 && drawn <= range.greatest + 0.001,
                                    "\(kinds) at \(width): \(kind) drawn \(drawn)")
                            if let own = geometry.ownWidth(kind), index < kinds.count - 1 {
                                #expect(drawn <= own + 0.001, "a covered list is no wider than it was set")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Room to spare: hooked, with dead space on the trailing side

    @Test func theNavigationListAloneIsItsOwnWidth() {
        let placement = place([.navigation], 900)
        #expect(placement.drawnWidths == [200])
        #expect(placement.deadSpace == 200...900)
        #expect(placement.hooked == [true])
    }

    @Test func aListSitsHookedBesideTheNavigationList() {
        for width in stride(from: CGFloat(900), through: 2400, by: 50) {
            let placement = place([.navigation, .pullRequestList], width)
            #expect(placement.visibleWidths == [200, 380])
            #expect(placement.drawnWidths == [200, 380])
            #expect(placement.hooked == [true, true])
            #expect(placement.topEdges == [0, 0], "flush at the top")
            #expect(placement.roundedLeadingCorners == [false, false] && placement.roundedTrailingCorners == [false, false])
            #expect(placement.isCovered == [false, false], "nothing is dimmed")
            #expect(placement.deadSpace == 580...width)
        }
    }

    @Test func withRoomToSpareThePageIsHookedAtItsGreatestWidth() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let wide = place(kinds, 1920)
        #expect(wide.visibleWidths == [200, 380, 1040])
        #expect(wide.leadingEdges == [0, 200, 580], "hooked at the leading side, not centered")
        #expect(wide.hooked == [true, true, true] && wide.topEdges == [0, 0, 0])
        #expect(wide.deadSpace == 1620...1920, "the spare room is dead space on the trailing side")
        #expect(wide.roundedTrailingCorners == [false, false, false], "a hooked sheet has square corners")
        #expect(wide.isCovered == [false, false, false])
        // Narrower, the page takes the room up to the window's edge.
        let middle = place(kinds, 1480)
        #expect(middle.visibleWidths == [200, 380, 900] && middle.deadSpace == nil && middle.hooked == [true, true, true])
    }

    @Test func forLackOfRoomThePanesUnhook() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        // 200 + 380 + 760 is 60 over at 1280: both lists give way, in proportion, and every
        // pane over another is unhooked.
        let figma = place(kinds, 1280)
        #expect(same(figma.visibleWidths, part(520, of: [200, 380], total: 580) + [760]))
        #expect(figma.hooked == [true, false, false])
        #expect(figma.topEdges == [0, drop, 2 * drop])
        #expect(figma.roundedLeadingCorners == [false, true, true])
        #expect(figma.isCovered == [true, true, false])
        #expect(figma.drawnWidths[1] == 380, "the list keeps its own width under the page")
        // The page's trailing edge is the window's: its trailing corner is square.
        #expect(figma.roundedTrailingCorners == [false, false, false])
    }

    @Test func aHookedPageBesideAnUnhookedListSitsAtThatListsHeight() {
        // The navigation list whole, the list partly under the page.
        let geometry = placed([.navigation, .pullRequestList, .page], at: 450)
        let placement = place([.navigation, .pullRequestList, .page], 1920, geometry: geometry)
        #expect(placement.hooked == [true, true, false])
        #expect(placement.topEdges == [0, 0, drop], "steps count only overlaps")
        #expect(placement.isCovered == [false, true, false], "the navigation list shows whole and is not dimmed")
        // A list unhooked over the navigation list, with a page hooked beside it.
        let list = place([.navigation, .collectionList, .pullRequestList], 1600,
                         geometry: placed([.navigation, .collectionList], at: 100))
        #expect(list.hooked == [true, false, true])
        #expect(list.topEdges == [0, drop, drop], "a hooked pane is at the height of the pane it is hooked to")
    }

    @Test func coveredPanesShrinkTogetherInProportionEachNoFurtherThanTheFloor() {
        // 200 + 380 + 380 + 760 = 1720.
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        #expect(place(kinds, 1720).visibleWidths == [200, 380, 380, 760])
        let some = place(kinds, 1640)
        #expect(same(some.visibleWidths, part(880, of: [200, 380, 380], total: 960) + [760]))
        #expect(abs(ratio(some, 0, 2) - 200 / 380) < 0.0001, "the proportions hold")
        #expect(some.topEdges == [0, drop, 2 * drop, 3 * drop])
        // The smallest window: every list at the floor, and the page at its least, 4 points
        // past the window's edge rather than narrower than its view.
        let smallest = place(kinds, 900)
        #expect(same(smallest.visibleWidths, [floor, floor, floor, 756]))
        #expect(smallest.drawnWidths[3] == 760)
    }

    @Test func thePageIsDrawnAsWideAsItWasOnTop() {
        let page = place([.navigation, .pullRequestList, .page], 1480)
        let diff = place([.navigation, .pullRequestList, .page, .diff], 1480)
        // The diff wants 940: the panes under it give way together, but the page keeps its width.
        #expect(same(Array(diff.visibleWidths.prefix(3)), part(540, of: [200, 380, 300], total: 880)))
        #expect(diff.drawnWidths[2] == page.drawnWidths[2])
        #expect(diff.drawnWidths[3] == 940)
        // Wide, the page is at its greatest under the diff, and the diff runs to the window's edge.
        let wide = place([.navigation, .pullRequestList, .page, .diff], 2400)
        #expect(wide.drawnWidths[2] == 1040 && wide.topTrailingEdge == 2400 && wide.deadSpace == nil)
        #expect(wide.hooked == [true, true, true, false], "the diff lies on the page")
    }

    @Test func aThreadDoesNotChangeTheDiffUnderIt() {
        for mode in DiffMode.allCases {
            for width in stride(from: CGFloat(900), through: 2600, by: 20) {
                let diff = place([.navigation, .pullRequestList, .page, .diff], width, mode: mode)
                let thread = place([.navigation, .pullRequestList, .page, .diff, .thread], width, mode: mode)
                #expect(thread.drawnWidths[3] == diff.drawnWidths[3], "\(width): the diff is not reflowed by its thread")
                #expect(thread.drawnWidths[4] == Layout.threadWidth, "a thread is its own width")
                #expect(abs(thread.topTrailingEdge - width) < 0.001 || thread.visibleWidths.dropLast().allSatisfy { $0 == floor })
                #expect(thread.hooked.last == false)
            }
        }
    }

    @Test func theDiffBesideTheFileList() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .fileListPage, .fileListDiff]
        for mode in DiffMode.allCases {
            let wide = place(kinds, 1920, mode: mode)
            #expect(wide.visibleWidths == [200, 380, 260, 1080])
            #expect(wide.hooked == [true, true, true, false], "the diff lies on the page beside its file list")
            let figma = place(kinds, 1280, mode: mode)
            #expect(same(figma.visibleWidths, part(560, of: [200, 380, 260], total: 840) + [720]))
            let small = place(kinds, 900, mode: mode)
            #expect(same(small.visibleWidths, [48, 132 * 380 / 640, 132 * 260 / 640, 720]))
        }
    }

    @Test func settingsAndASection() {
        let list = place([.navigation, .settingsList], 1280)
        #expect(list.visibleWidths == [200, 220] && list.deadSpace == 420...1280)
        let kinds: [Kind] = [.navigation, .settingsList, .settingsSection]
        let section = place(kinds, 1280)
        #expect(section.visibleWidths == [200, 220, 720], "a section at its greatest, hooked")
        #expect(section.hooked == [true, true, true] && section.deadSpace == 1140...1280)
        // 200 + 220 + 560 = 980: at the smallest window the two lists give way 80 points together.
        #expect(same(place(kinds, 900).visibleWidths, part(340, of: [200, 220], total: 420) + [560]))
        #expect(place(kinds, 900).drawnWidths[1] == 220, "the list keeps its own width")
    }

    // MARK: The step of an unhooked pane

    /// The owner: "whatever reveals about 80% of the height of the title text." The step is the
    /// title's top inset in its bar and 80% of its line, rounded to the half point.
    @Test func anUnhookedPaneShowsEightyPercentOfTheTitleUnderIt() {
        #expect(Layout.titleBarHeight == 28 && Layout.titleFontSize == 11.5 && Layout.titleShownFraction == 0.8)
        let exact = Layout.titleTopInset + 0.8 * Layout.titleLineHeight
        #expect(abs(exact - 18.06) < 0.01)
        #expect(drop == 18 && abs(drop - exact) <= 0.25)
        // What shows of the title above the pane over it, as a share of its line.
        let shown = (drop - Layout.titleTopInset) / Layout.titleLineHeight
        #expect(shown > 0.78 && shown < 0.82)
        // The bar of the experiment-off diff stack keeps its own 10.
        #expect(PaneStackLayout.drop == 10)
    }

    // MARK: Every sheet's own edge: the top pane

    @Test func aTugTowardTheLeadingSideResizesThenMoves() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        // At 1480 the page is 900, hooked, its trailing edge at the window's.
        let start = place(kinds, 1480)
        #expect(start.drawnWidths[2] == 900 && start.topTrailingEdge == 1480)
        // 100 to the leading side: wider by 100, still to the window's edge. The list under it
        // does not move: the page covers 100 more of it.
        let wider = place(kinds, 1480, geometry: drag(kinds, 1480, by: -100))
        #expect(wider.drawnWidths[2] == 1000 && wider.topTrailingEdge == 1480)
        #expect(wider.leadingEdges == [0, 200, 480] && wider.visibleWidths.prefix(2) == [200, 280])
        // 200: 140 of it widens the page to its greatest, and the rest moves it, leaving 60 of
        // dead space on its trailing side.
        let moved = place(kinds, 1480, geometry: drag(kinds, 1480, by: -200))
        #expect(moved.drawnWidths[2] == 1040 && moved.leadingEdges[2] == 380)
        #expect(moved.deadSpace == 1420...1480)
        #expect(moved.roundedTrailingCorners[2], "its trailing edge shows inside the window: round")
        #expect(moved.roundedLeadingCorners[2] && moved.hooked[2] == false)
        // All the way: the list is covered to the floor, then tugged over the navigation list.
        let widest = place(kinds, 1480, geometry: drag(kinds, 1480, by: -2000))
        #expect(widest.visibleWidths.prefix(2) == [floor, floor] && widest.drawnWidths[2] == 1040)
    }

    @Test func aTugTowardTheTrailingSideMovesBackThenNarrows() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let moved = drag(kinds, 1480, by: -200)
        // 40 back: it moves, keeping its width, until its trailing edge nears the window's.
        let back = place(kinds, 1480, geometry: drag(kinds, 1480, by: 40, from: moved))
        #expect(back.drawnWidths[2] == 1040 && back.topTrailingEdge == 1460)
        // 100 back: 60 moves it to the window's edge, then 40 narrows it.
        let narrower = place(kinds, 1480, geometry: drag(kinds, 1480, by: 100, from: moved))
        #expect(narrower.drawnWidths[2] == 1000 && narrower.topTrailingEdge == 1480)
        // All the way back: the lists show whole and the page hooks again, home, so nothing is
        // remembered.
        let home = drag(kinds, 1480, by: 1000, from: moved)
        let hooked = place(kinds, 1480, geometry: home)
        #expect(hooked.visibleWidths == [200, 380, 900] && hooked.hooked == [true, true, true])
        #expect(home == WindowGeometry())
        // At 1280 the page is at its least: a tug toward the trailing side does nothing.
        let least = place(kinds, 1280)
        #expect(same(place(kinds, 1280, geometry: drag(kinds, 1280, by: 400)).visibleWidths, least.visibleWidths))
    }

    @Test func aListIsMovedAndThenNarrowedToItsLeast() {
        let kinds: [Kind] = [.navigation, .pullRequestList]
        let moved = drag(kinds, 1280, by: -100)
        let placement = place(kinds, 1280, geometry: moved)
        #expect(placement.leadingEdges == [0, 100] && placement.drawnWidths[1] == 380, "it moves and keeps its width")
        #expect(placement.deadSpace == 480...1280)
        #expect(moved.placements == ["navigation/pullRequestList": 100])
        #expect(place(kinds, 1280, geometry: drag(kinds, 1280, by: -1000)).leadingEdges == [0, floor])
        var reset = moved
        reset.resetPlacement(kinds, pane: 1)
        #expect(reset == WindowGeometry())
        // At 900, three deep, the list's trailing edge is the window's: a tug toward the
        // trailing side narrows it, and it stays narrowed.
        let deep: [Kind] = [.navigation, .collectionList, .pullRequestList]
        let start = place(deep, 900)
        #expect(start.leadingEdges.last == 520 && start.topTrailingEdge == 900)
        let narrowed = drag(deep, 900, by: 40)
        let after = place(deep, 900, geometry: narrowed)
        #expect(after.leadingEdges.last == 560 && after.drawnWidths.last == 340 && after.topTrailingEdge == 900)
        #expect(narrowed.placement(deep) == 560)
        // Never under its least, and never past where the lists under it show whole: Repositories
        // is tugged back beside the navigation list on the way.
        let most = place(deep, 900, geometry: drag(deep, 900, by: 400))
        #expect(most.leadingEdges.last == 580 && most.drawnWidths.last == 320)
        #expect(most.hooked == [true, true, true])
    }

    @Test func aDiffOnlyResizesAndAThreadOnlyMoves() {
        let diff: [Kind] = [.navigation, .pullRequestList, .page, .diff]
        for translation in stride(from: CGFloat(-1500), through: 1500, by: 50) {
            let placement = place(diff, 1920, geometry: drag(diff, 1920, by: translation))
            #expect(abs(placement.topTrailingEdge - 1920) < 0.001, "the diff always reaches the window's edge")
            #expect(placement.drawnWidths[3] >= 940 - 0.001, "the edge does not narrow it below room for its tree")
        }
        let thread: [Kind] = [.navigation, .pullRequestList, .page, .diff, .thread]
        let resting = place(thread, 2400)
        #expect(resting.topTrailingEdge == 2400)
        #expect(same(Array(resting.visibleWidths.prefix(4)), [200, 380, 300, 1100]), "the diff shows the room beside it")
        let moved = drag(thread, 2400, by: -300)
        let placement = place(thread, 2400, geometry: moved)
        #expect(abs(placement.leadingEdges[4] - 1680) < 0.001 && placement.drawnWidths[4] == 420)
        // What shows on its trailing side is the diff, which runs on to the window's edge.
        #expect(placement.deadSpace == nil && placement.trailingEdges[3] == 2400)
        #expect(placement.roundedTrailingCorners[4], "its trailing edge shows, with a lower sheet beyond it")
        #expect(placement.isCovered[3] && placement.leadingEdges[3] == resting.leadingEdges[3], "the diff does not move")
        #expect(moved.placement(thread) != nil)
        #expect(drag(thread, 2400, by: 1000, from: moved).placement(thread) == nil, "back at the trailing edge, it rests")
    }

    @Test func dragsWithinEightPointsOfFlushSnapAndHook() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let unhooked = drag(kinds, 1920, by: -100)
        #expect(place(kinds, 1920, geometry: unhooked).hooked == [true, true, false], "the list under it stays whole")
        // Back 95 of the 100: within 8 of flush, it snaps there and hooks.
        let snapped = place(kinds, 1920, geometry: drag(kinds, 1920, by: 95, from: unhooked))
        #expect(snapped.leadingEdges[2] == 580 && snapped.hooked == [true, true, true])
        // Back 90: 10 short of flush, it stays where it was put, unhooked.
        let short = place(kinds, 1920, geometry: drag(kinds, 1920, by: 90, from: unhooked))
        #expect(abs(short.leadingEdges[2] - 570) < 0.001 && short.hooked == [true, true, false])
        // The same for a sheet in the middle: the list over the navigation list, under a page.
        let middle: [Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        let lifted = drag(middle, 1920, pane: 1, by: -50)
        #expect(place(middle, 1920, geometry: lifted).hooked == [true, false, true, true])
        let back = place(middle, 1920, geometry: drag(middle, 1920, pane: 1, by: 45, from: lifted))
        #expect(back.leadingEdges[1] == 200 && back.hooked == [true, true, true, true])
    }

    @Test func eachPaneStopsAtItsOwnWidthAndTheNearestGivesWayFirst() {
        let shared = Layout.share(450, weights: [100, 300], least: [48, 48], most: [200, 300])
        #expect(same(shared, [150, 300]))
        #expect(same(Layout.share(10, weights: [100, 300], least: [48, 48], most: [200, 300]), [48, 48]))
        #expect(same(Layout.share(900, weights: [100, 300], least: [48, 48], most: [200, 300]), [200, 300]))
        // A leading edge at 120: the list just under the page is covered to the floor first, and
        // only then tugged over the navigation list.
        let kinds: [Kind] = [.navigation, .pullRequestList, .page]
        let placement = place(kinds, 1480, geometry: drag(kinds, 1480, by: 120 - 580))
        #expect(same(Array(placement.visibleWidths.prefix(2)), [120 - floor, floor]))
    }

    @Test func aDragDoesNotReflowThePanesUnderIt() {
        let kinds: [Kind] = [.navigation, .pullRequestList, .page, .diff]
        let before = place(kinds, 1600)
        let during = place(kinds, 1600, geometry: drag(kinds, 1600, by: -100))
        #expect(during.drawnWidths.prefix(3) == before.drawnWidths.prefix(3), "the panes under the diff keep their widths")
        #expect(during.leadingEdges.prefix(3) == before.leadingEdges.prefix(3), "and their places")
        #expect(during.leadingEdges[3] < before.leadingEdges[3])
    }

    @Test func placementsAreKeptByPathAndReadBackClamped() {
        #expect(WindowGeometry.path([Kind.navigation, .collectionList, .pullRequestList]) == "navigation/collectionList/pullRequestList")
        #expect(WindowGeometry.kinds(ofPath: "navigation/pullRequestList") == [.navigation, .pullRequestList])
        #expect(WindowGeometry.kinds(ofPath: "navigation") == nil && WindowGeometry.kinds(ofPath: "navigation/nonsense") == nil)
        #expect(WindowGeometry.placementsKey(prefix: "PaneStackWindow.") == "PaneStackWindow.placements")
        #expect(WindowGeometry.widthKey(.pullRequestList, prefix: "PaneStackWindow.") == "PaneStackWindow.width.pullRequestList")
        #expect(WindowGeometry.legacyKeys(.navigation, prefix: "PaneStackWindow.")
                == ["PaneStackWindow.peek.navigation", "PaneStackWindow.place.navigation"])
        // A key that names no stack, or a value that is not a place, is dropped when read.
        let stored = WindowGeometry(placements: ["navigation/pullRequestList": 120, "bogus": 3, "navigation/page": .nan,
                                                 "navigation/collectionList": -40])
        #expect(stored.placements == ["navigation/pullRequestList": 120, "navigation/collectionList": 0])
        // A placement only applies over exactly the sheets it was made over.
        let list = place([.navigation, .pullRequestList], 1280, geometry: stored)
        let overSavedFilters = place([.navigation, .collectionList, .pullRequestList], 1280, geometry: stored)
        #expect(list.leadingEdges[1] == 120)
        #expect(overSavedFilters.leadingEdges[2] != 120)
        // A place no stack can have is clamped by the limits when placed, not when read.
        let far = place([.navigation, .pullRequestList], 1280, geometry: placed([.navigation, .pullRequestList], at: 900))
        #expect(far.leadingEdges[1] == 200, "no gap past the navigation list")
    }

    // MARK: Every reachable stack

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

    /// A few geometries a person could leave: none, a wide list with a sheet moved, sheets in
    /// the middle placed, and places no window can honor whole.
    static let geometries: [WindowGeometry] = [
        WindowGeometry(),
        WindowGeometry(widths: [.pullRequestList: 520], placements: ["navigation/pullRequestList": 150,
                                                                    "navigation/pullRequestList/page": 500]),
        WindowGeometry(placements: ["navigation/pullRequestList/page/diff": 1100, "navigation/pullRequestList/page": 320,
                                    "navigation/collectionList/pullRequestList": 450]),
        WindowGeometry(placements: ["navigation/pullRequestList": 90, "navigation/collectionList": 60,
                                    "navigation/pullRequestList/page/diff/thread": 1000,
                                    "navigation/collectionList/pullRequestList/page": 2000]),
    ]

    /// Hooked or unhooked, the steps, the corners, the dimming and the dead space, for every
    /// reachable stack from the smallest window up.
    @Test func hookedUnhookedCornersAndDeadSpaceAgreeEverywhere() {
        for geometry in Self.geometries {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 10) {
                        let p = place(kinds, width, mode: mode, geometry: geometry)
                        let hooked = p.hooked, tops = p.topEdges, trailing = p.trailingEdges
                        #expect(hooked[0] && tops[0] == 0, "the navigation list is the table")
                        for index in kinds.indices.dropFirst() {
                            let whole = p.visibleWidths[index - 1] >= p.drawnWidths[index - 1] - 0.001
                            #expect(hooked[index] == whole, "\(kinds) at \(width): hooked means the pane under shows whole")
                            #expect(tops[index] - tops[index - 1] == (hooked[index] ? 0 : drop), "steps count only overlaps")
                            #expect(p.roundedLeadingCorners[index] == !hooked[index])
                            if hooked[index] { #expect(!p.roundedTrailingCorners[index], "a hooked sheet is square") }
                            if p.roundedTrailingCorners[index] { #expect(trailing[index] < width) }
                            if !hooked[index] { #expect(p.isCovered[index - 1], "the pane under an unhooked pane is dimmed") }
                        }
                        #expect(!p.isCovered.last!, "the top is never dimmed")
                        // Dead space only beside a pane at its greatest, and only past every sheet.
                        if let dead = p.deadSpace {
                            #expect(abs(dead.lowerBound - trailing.max()!) < 0.001)
                            #expect(abs(p.drawnWidths.last! - geometry.pane(kinds.last!, mode: mode).greatest) < 0.001
                                    || trailing.last! < trailing.max()!, "\(kinds) at \(width)")
                        }
                        let covered = p.visibleWidths.dropLast()
                        #expect(covered.allSatisfy { $0 >= floor - 0.001 }, "\(kinds) at \(width): \(p.visibleWidths)")
                        #expect(p.visibleWidths.reduce(0, +) <= width + 0.001)
                        for index in covered.indices {
                            #expect(p.drawnWidths[index] >= p.visibleWidths[index] - 0.001, "no gap between sheets")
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

    // MARK: Least disruption

    /// Whether pane `index` is pressed against a limit on its side toward `toward`: at the floor
    /// or flush with that neighbor, or, with no neighbor that way, at the window's edge.
    func pressed(_ p: Layout.Placement, _ index: Int, toward other: Int, least: CGFloat) -> Bool {
        let edges = p.leadingEdges, widths = p.drawnWidths, width = p.windowWidth
        let tolerance: CGFloat = 0.01
        func contact(_ lower: Int) -> Bool {
            let gap = edges[lower + 1] - edges[lower]
            return abs(gap - min(floor, widths[lower])) < tolerance || abs(gap - widths[lower]) < tolerance
        }
        if other > index { return index + 1 < edges.count && contact(index) }
        if index > 0, contact(index - 1) { return true }
        let trailing = index == edges.count - 1 ? edges[index] + least : edges[index] + widths[index]
        return trailing >= width - tolerance
    }

    /// Every sheet in every reachable stack, dragged both ways from where it rests: the sheets
    /// over it and under it keep their leading edges unless a limit made them move, and then
    /// only because the neighbor nearer the dragged sheet pressed on them, or to go home when a
    /// limit that held them at the start lets go; every limit holds at
    /// every step; no edge moves more than the pointer did, apart from the snap; and what the
    /// drag writes draws exactly what the drag function returned.
    @Test(arguments: geometries.indices, stacks.indices.filter { stacks[$0].count > 1 })
    func draggingAnySheetLeavesTheOthersUntilALimitCatches(geometryIndex: Int, stackIndex: Int) {
        let step: CGFloat = 6
        let jump = step + Layout.hookSnap + 0.01
        var failures: [String] = []
        func fail(_ text: String) { if failures.count < 20 { failures.append(text) } }
        do {
            let geometry = Self.geometries[geometryIndex], kinds = Self.stacks[stackIndex]
            do {
                for width in [CGFloat(900), 1280, 1920] {
                    let panes = geometry.panes(kinds, mode: .inline)
                    let start = geometry.place(kinds, windowWidth: width, mode: .inline)
                    for index in 1..<kinds.count {
                        let sweep = Array(stride(from: CGFloat(0), through: -1500, by: -step))
                            + Array(stride(from: CGFloat(-1500), through: 1500, by: step))
                        var before = start
                        for translation in sweep {
                            var live = geometry
                            live.drag(kinds, windowWidth: width, mode: .inline, pane: index, start: start, by: translation)
                            let after = live.place(kinds, windowWidth: width, mode: .inline)
                            let pure = Layout.drag(panes, windowWidth: width, start: start, pane: index, by: translation)
                            let label = "\(kinds) at \(width), pane \(index) by \(translation)"
                            if !same(after.leadingEdges, pure.leadingEdges) || !same(after.drawnWidths, pure.drawnWidths) {
                                fail("\(label): written \(after.leadingEdges), dragged \(pure.leadingEdges)")
                            }
                            for (old, new) in zip(before.leadingEdges + [before.topTrailingEdge],
                                                  after.leadingEdges + [after.topTrailingEdge]) where abs(new - old) > jump {
                                fail("\(label): an edge jumped \(old) to \(new)")
                            }
                            for other in kinds.indices.dropFirst() where other != index
                                && abs(after.leadingEdges[other] - start.leadingEdges[other]) > 0.001 {
                                let nearer = other > index ? other - 1 : other + 1
                                let pushed = other > index
                                    ? pressed(after, nearer, toward: other, least: panes[other].least)
                                    : pressed(after, other, toward: nearer, least: panes[other].least)
                                let atWindow = pressed(after, other, toward: other - 1, least: panes[other].least)
                                // Or it was held by a limit when the drag began, and is let go.
                                let held = other > index
                                    ? pressed(start, nearer, toward: other, least: panes[other].least)
                                    : pressed(start, other, toward: nearer, least: panes[other].least)
                                if !pushed && !atWindow && !held { fail("\(label): pane \(other) moved with no limit reached") }
                            }
                            for covered in kinds.indices.dropLast() {
                                if after.visibleWidths[covered] < floor - 0.001 { fail("\(label): \(covered) under the floor") }
                                if after.visibleWidths[covered] > after.drawnWidths[covered] + 0.001 { fail("\(label): a gap") }
                            }
                            for (pane, kind) in kinds.enumerated() {
                                let range = Layout.range(kind), drawn = after.drawnWidths[pane]
                                if drawn < range.least - 0.001 || drawn > range.greatest + 0.001 { fail("\(label): \(kind) \(drawn)") }
                            }
                            before = after
                        }
                        // Dragged all the way toward the leading side, the sheet stops with every
                        // sheet under it at the floor.
                        let leftmost = Layout.drag(panes, windowWidth: width, start: start, pane: index, by: -5000)
                        let floors = (0..<index).reduce(CGFloat(0)) { $0 + min(floor, start.drawnWidths[$1]) }
                        if abs(leftmost.leadingEdges[index] - floors) > 0.01 {
                            fail("\(kinds) at \(width), pane \(index): stops at \(leftmost.leadingEdges[index]), not \(floors)")
                        }
                    }
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
    }

    /// The owner's configuration: Saved Filters over the navigation list, All Pull Requests lying
    /// over part of it, and a page hooked to that. Saved Filters' handle moves Saved Filters only.
    @Test func wigglingTheMiddleSheetLeavesTheOnesOverIt() {
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        let fanned = drag(kinds, 1920, pane: 2, by: -130)
        let start = place(kinds, 1920, geometry: fanned)
        #expect(start.leadingEdges == [0, 200, 450, 830], "the page was tugged along and stays hooked")
        #expect(start.hooked == [true, true, false, true])
        #expect(fanned.placements == ["navigation/collectionList/pullRequestList": 450], "a tugged sheet is not placed")
        // Until its trailing edge reaches All Pull Requests' leading edge, 130 points, where All
        // Pull Requests is flush with it and hooks.
        for translation in stride(from: CGFloat(-129), through: 0, by: 1) {
            let moved = place(kinds, 1920, geometry: drag(kinds, 1920, pane: 1, by: translation, from: fanned))
            // Within 8 points of flush it snaps back flush.
            #expect(moved.leadingEdges[1] == (translation >= -Layout.hookSnap ? 200 : 200 + translation))
            #expect(moved.leadingEdges[2] == 450 && moved.leadingEdges[3] == 830, "\(translation): the sheets over it stay")
            #expect(moved.drawnWidths[3] == start.drawnWidths[3])
            if translation < -Layout.hookSnap {
                #expect(moved.topEdges == [0, drop, 2 * drop, 2 * drop], "only their heights change")
            }
        }
        // Further, its trailing edge reaches All Pull Requests' leading edge and tugs it along,
        // and that the page; the drag stops with Saved Filters at the floor.
        let tugged = drag(kinds, 1920, pane: 1, by: -400, from: fanned)
        let far = place(kinds, 1920, geometry: tugged)
        #expect(far.leadingEdges[1] == floor && far.leadingEdges[2] == floor + 380 && far.leadingEdges[3] == floor + 760)
        #expect(tugged.placement(kinds[...2]) == 450 && tugged.placement(kinds) == nil, "nothing tugged is written")
        // Let go, by a reset of Saved Filters, All Pull Requests goes back to its own place.
        var released = tugged
        released.resetPlacement(kinds, pane: 1)
        #expect(place(kinds, 1920, geometry: released).leadingEdges == [0, 200, 450, 830])
        // Back toward the trailing side in the same drag, they go back.
        let back = place(kinds, 1920, geometry: drag(kinds, 1920, pane: 1, by: -60, from: fanned))
        #expect(back.leadingEdges == [0, 140, 450, 830])
    }

    /// Opening a pane makes room by covering, and closing it gives back exactly what it took,
    /// for every reachable stack, from the smallest window up, with sheets placed or not, and
    /// even after a drag on the opened pane, which places only it.
    @Test func closingAPaneGivesBackWhatOpeningItTook() {
        for geometry in Self.geometries {
            for kinds in Self.stacks where kinds.count > 2 {
                let base = Array(kinds.dropLast())
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 20) {
                        let before = place(base, width, mode: mode, geometry: geometry)
                        let open = place(kinds, width, mode: mode, geometry: geometry)
                        // The pane opened, then dragged both ways.
                        var dragged = geometry
                        dragged.drag(kinds, windowWidth: width, mode: mode, pane: kinds.count - 1, start: open, by: -300)
                        let afterDrag = place(base, width, mode: mode, geometry: dragged)
                        let after = place(base, width, mode: mode, geometry: geometry)
                        #expect(after == before, "\(kinds) at \(width)")
                        #expect(same(afterDrag.leadingEdges, before.leadingEdges) && same(afterDrag.drawnWidths, before.drawnWidths),
                                "\(kinds) at \(width): a drag on the opened pane does not displace the others once it closes")
                    }
                }
            }
        }
        // The owner's case: A and B side by side, C pushes B over A, and B swings back home.
        let ab: [Kind] = [.navigation, .collectionList, .pullRequestList]
        let hooked = place(ab, 1280)
        #expect(hooked.hooked == [true, true, true])
        let withC = place(ab + [.page], 1280)
        #expect(withC.hooked == [true, false, false, false], "opening C made room by covering")
        #expect(place(ab, 1280) == hooked)
    }

    /// Narrowing the window makes room by covering, and widening gives it back, even when a
    /// sheet was dragged while it was narrow: that places only the sheet dragged.
    @Test func wideningGivesBackWhatNarrowingTook() {
        for geometry in Self.geometries {
            for kinds in Self.stacks where kinds.count > 1 {
                let wide = place(kinds, 2400, geometry: geometry)
                var narrowed = place(kinds, 2400, geometry: geometry)
                for width in stride(from: CGFloat(2400), through: 900, by: -25) { narrowed = place(kinds, width, geometry: geometry) }
                #expect(narrowed.windowWidth == 900)
                #expect(place(kinds, 2400, geometry: geometry) == wide)
                // A drag on the top pane in the narrow window, then wide again: every sheet under
                // it that the drag did not tug is where it was in the wide window.
                var dragged = geometry
                dragged.drag(kinds, windowWidth: 900, mode: .inline, pane: kinds.count - 1, start: narrowed, by: 30)
                let duringDrag = place(kinds, 900, geometry: dragged)
                let after = place(kinds, 2400, geometry: dragged)
                for index in kinds.indices.dropLast()
                    where abs(duringDrag.leadingEdges[index] - narrowed.leadingEdges[index]) < 0.001 {
                    #expect(abs(after.leadingEdges[index] - wide.leadingEdges[index]) < 0.001, "\(kinds): pane \(index)")
                }
            }
        }
    }

    /// A sheet placed by hand stays placed while a pane is opened over it and after it closes.
    @Test func aHandPlacementSurvivesAPaneOpenedAndClosedOverIt() {
        let lists: [Kind] = [.navigation, .collectionList, .pullRequestList]
        let geometry = drag(lists, 1920, pane: 2, by: -100)
        #expect(place(lists, 1920, geometry: geometry).leadingEdges[2] == 480)
        for over in [Kind.page, .overview] {
            #expect(place(lists + [over], 1920, geometry: geometry).leadingEdges[2] == 480, "it stays under \(over)")
        }
        #expect(place(lists, 1920, geometry: geometry).leadingEdges[2] == 480)
        // In a window too narrow for it, the room the page needs pushes it, and it comes back.
        #expect(place(lists + [.page], 1100, geometry: geometry).leadingEdges[2] < 480)
        #expect(place(lists + [.page], 1920, geometry: geometry).leadingEdges[2] == 480)
        // Placed while the page was open, it stays once the page closes.
        let page = lists + [.page]
        let underPage = drag(page, 1280, pane: 2, by: -40)
        let placed = place(page, 1280, geometry: underPage).leadingEdges[2]
        #expect(place(lists, 1280, geometry: underPage).leadingEdges[2] == placed)
    }

    /// A double click resets one sheet and leaves every other placement alone.
    @Test func resettingOneSheetLeavesTheOthers() {
        let kinds: [Kind] = [.navigation, .collectionList, .pullRequestList, .page, .diff]
        var geometry = drag(kinds, 1920, pane: 1, by: -60)
        geometry = drag(kinds, 1920, pane: 3, by: -100, from: geometry)
        geometry = drag(kinds, 1920, pane: 4, by: -80, from: geometry)
        #expect(geometry.placements.count == 3)
        var reset = geometry
        reset.resetPlacement(kinds, pane: 3)
        #expect(reset.placements.count == 2 && reset.placement(kinds[...3]) == nil)
        #expect(reset.placement(kinds[...1]) == geometry.placement(kinds[...1]))
        #expect(reset.placement(kinds) == geometry.placement(kinds))
        let before = place(kinds, 1920, geometry: geometry), after = place(kinds, 1920, geometry: reset)
        #expect(after.leadingEdges[1] == before.leadingEdges[1] && after.leadingEdges[4] == before.leadingEdges[4])
    }

    /// The third principle: every pane is laid out at the width it had on top, however much of
    /// it a pane over it hides.
    @Test func coveringNeverChangesTheWidthAPaneIsLaidOutTo() {
        for geometry in Self.geometries {
            for kinds in Self.stacks {
                for mode in DiffMode.allCases {
                    for width in stride(from: CGFloat(900), through: 2600, by: 25) {
                        let whole = place(kinds, width, mode: mode, geometry: geometry)
                        for index in kinds.indices.dropLast() {
                            let onTop = place(Array(kinds[...index]), width, mode: mode, geometry: geometry)
                            #expect(whole.drawnWidths[index] == onTop.drawnWidths[index],
                                    "\(kinds) at \(width): pane \(index) is \(whole.drawnWidths[index]) covered, \(onTop.drawnWidths[index]) on top")
                        }
                    }
                }
            }
        }
        let page = place([.navigation, .collectionList, .pullRequestList, .page], 1280)
        let covered = place([.navigation, .collectionList, .pullRequestList, .page, .diff], 1280)
        #expect(page.drawnWidths[3] == 760 && covered.drawnWidths[3] == 760)
    }

    @Test func thePlainRule() {
        typealias Pane = Layout.Pane
        let list = Pane(least: 260, greatest: 300, need: 300)
        let page = Pane(least: 600, greatest: 1000, preferredVisible: 300)
        #expect(page.width(room: 400) == 600 && page.width(room: 800) == 800 && page.width(room: 1400) == 1000)
        // A peek asked narrower than the floor keeps its width.
        let thin = Pane(least: 260, greatest: 300, need: 300, preferredVisible: 20)
        #expect(Layout.place([thin, page], windowWidth: 700).visibleWidths == [20, 680])
        #expect(same(Layout.place([list, list, page], windowWidth: 700).visibleWidths, [50, 50, 600]),
                "the two share the 100 points in proportion")
        #expect(Layout.place([], windowWidth: 700).leadingEdges.isEmpty)
    }
}
