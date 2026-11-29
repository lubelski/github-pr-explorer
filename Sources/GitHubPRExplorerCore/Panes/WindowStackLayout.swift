import CoreGraphics
import Foundation

/// Where each pane of the window's stack sits and how much of it shows while sheets may lie on
/// one another, with the `paneStackWindow` experiment on (`LiftedSheets`). It follows `planning/window-principles.md`: a pane is a sheet
/// of paper with a size of its own, and a sheet laid over it only hides part of it.
///
/// - Every view has a width range of its own (`range`), and is drawn at a width inside it. The
///   layout does the responding: sheets slide, cover one another down to the floor, and leave
///   dead space. A sheet is as wide as its view, so nothing is drawn from its trailing edge to
///   the window's.
/// - A list is as wide as the person set it, within its range. A thread is 420. The page, an
///   overview, the diff and a Settings section take what room there is, up to their greatest.
///   A covered pane is drawn as wide as it was on top, so covering it changes nothing on it.
/// - Every sheet is moved by its own leading edge (`drag`), and the sheets over it and under it
///   stay where they are until a limit makes them give way, nearest first. One rule sizes a
///   sheet at its leading edge (`Pane.width(room:)`): a tug toward the leading side widens it up
///   to its greatest and then moves it; a tug toward the trailing side moves it until its
///   trailing edge meets the window's, then narrows it.
/// - Where the layout puts a sheet, the room it makes for a pane over it or a narrow window,
///   is never remembered. Only a drag places a sheet (`WindowGeometry`), so the placement is a
///   function of the window's width, the stack and what the person placed.
/// - A pane is hooked when the pane under it shows whole, and unhooked when it covers any of it
///   (`Placement.hooked`). That decides its height, its corners and whether it casts a shadow.
///
/// Every number is named here, since the owner expects to tune them.
public enum WindowStackLayout {
    // MARK: The numbers

    /// The least of a covered pane that shows. The owner: "48 is a current min but we'll
    /// probably massage that behavior over time."
    public static let peekFloor: CGFloat = 48
    /// The title bar across the top of every sliding pane, which the app draws from these.
    public static let titleBarHeight: CGFloat = 28
    public static let titleFontSize: CGFloat = 11.5
    /// The height of one line of the title: the system font's ascender less its descender at
    /// 11.5 points, 13.54 (measured with `NSFont.systemFont(ofSize:)`, 2026-11-28). The title is
    /// centered in the bar, so its line starts `titleTopInset` below the bar's top.
    public static let titleLineHeight: CGFloat = 13.54
    public static let titleTopInset: CGFloat = (titleBarHeight - titleLineHeight) / 2
    /// How much of the height of the title of a pane an unhooked pane lies on still shows above
    /// it. The owner: "whatever reveals about 80% of the height of the title text."
    public static let titleShownFraction: CGFloat = 0.8
    /// How far an unhooked pane sits below the pane it covers: the title's top inset and 80% of
    /// its line, 18.06 points, rounded to the half point so the bars land on the pixel grid,
    /// which makes it 18. The same over the navigation list, which has no title bar, so the
    /// steps of a stack stay even.
    public static let drop: CGFloat = ((titleTopInset + titleShownFraction * titleLineHeight) * 2).rounded() / 2
    /// A drag on a sheet's leading edge that leaves it this close short of flush with the sheet
    /// under it snaps it flush, and the sheet hooks.
    public static let hookSnap: CGFloat = 8

    /// The navigation list: one width.
    public static let navigationWidth: CGFloat = 200
    /// A list of things (saved filters, repositories, people) and a list of pull requests.
    public static let listLeastWidth: CGFloat = 260
    public static let listWidth: CGFloat = 380
    public static let listGreatestWidth: CGFloat = 520
    /// An overview, a title row's or a whole list's, as a pane.
    public static let overviewLeastWidth: CGFloat = 600
    public static let overviewGreatestWidth: CGFloat = 1040
    /// The page. At 600 the header's action buttons, about 390 points, left the title three
    /// lines and the status line five (2026-11-28).
    public static let pageLeastWidth: CGFloat = 760
    public static let pageGreatestWidth: CGFloat = 1040
    /// How much of the page shows under the diff by default.
    public static let pagePeek: CGFloat = DiffPaneLayout.pageStripWidth
    public static let overviewPeek: CGFloat = 300
    /// The diff: 720 points of code beside its tree as a rail at the least, and room for the
    /// full 220-point tree when the panes under it can give it (`diffRoomyWidth`). No greatest.
    public static let diffLeastWidth: CGFloat = DiffPaneLayout.minimumDiffWidth + DiffPaneLayout.railWidth
    public static let diffRoomyWidth: CGFloat = DiffPaneLayout.minimumDiffWidth + DiffPaneLayout.treeWidth
    /// A thread is this wide, and only moves.
    public static let threadWidth: CGFloat = DiffPaneLayout.threadPaneWidth
    /// The file list at a page's leading edge, in a tab where it is the diff's navigation.
    public static let fileListWidth: CGFloat = 260
    /// The diff beside that file list, with no tree of its own.
    public static let fileListDiffLeastWidth: CGFloat = DiffPaneLayout.minimumDiffWidth
    /// Settings' list of sections: room for the longest name, "Saved Filters", with its icon.
    public static let settingsListLeastWidth: CGFloat = 180
    public static let settingsListWidth: CGFloat = 220
    public static let settingsListGreatestWidth: CGFloat = 320
    /// A Settings section as a pane. The least is the room the Settings window, before the one
    /// window, gave a section at its narrowest, 760 less its 200-point sidebar and its line.
    public static let settingsSectionLeastWidth: CGFloat = 560
    public static let settingsSectionGreatestWidth: CGFloat = 720
    /// How much of a section shows if a pane ever covers one. None does today.
    public static let settingsSectionPeek: CGFloat = 300

    // MARK: Kinds of pane

    /// What a pane of the stack is, for its widths. A list's width is remembered per kind.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case navigation
        case collectionList
        case pullRequestList
        /// A title row's overview, or a whole list's.
        case overview
        case page
        /// A page showing a tab whose file list is the diff's navigation.
        case fileListPage
        case diff
        /// The diff over that page, beside its file list, with no file tree of its own.
        case fileListDiff
        case thread
        /// Settings' list of its sections.
        case settingsList
        /// One Settings section.
        case settingsSection

        /// A list of rows, whose width the person sets at its trailing edge.
        public var isList: Bool {
            switch self {
            case .navigation, .collectionList, .pullRequestList, .settingsList: true
            default: false
            }
        }

        /// A pane with a width of its own that the layout does not choose: every list, at the
        /// width the person set, and a thread. Its leading edge can narrow it to its least.
        /// Every other kind is as wide as the room allows, within its range.
        public var hasOwnWidth: Bool { isList || self == .thread }
    }

    /// The least and greatest width a view of a kind is ever drawn at. `greatest` is infinite
    /// for a view with no greatest, the diff.
    public struct WidthRange: Sendable, Equatable {
        public var least: CGFloat
        public var greatest: CGFloat

        public init(_ least: CGFloat, _ greatest: CGFloat) {
            self.least = least
            self.greatest = greatest
        }

        /// One width: the least and the greatest are the same.
        public var isFixed: Bool { least == greatest }

        public func clamp(_ width: CGFloat) -> CGFloat { min(greatest, max(least, width)) }
    }

    /// Every kind's width range, in one place.
    public static func range(_ kind: Kind) -> WidthRange {
        switch kind {
        case .navigation: WidthRange(navigationWidth, navigationWidth)
        case .collectionList, .pullRequestList: WidthRange(listLeastWidth, listGreatestWidth)
        case .overview: WidthRange(overviewLeastWidth, overviewGreatestWidth)
        case .page, .fileListPage: WidthRange(pageLeastWidth, pageGreatestWidth)
        case .diff: WidthRange(diffLeastWidth, .infinity)
        case .fileListDiff: WidthRange(fileListDiffLeastWidth, .infinity)
        case .thread: WidthRange(threadWidth, threadWidth)
        case .settingsList: WidthRange(settingsListLeastWidth, settingsListGreatestWidth)
        case .settingsSection: WidthRange(settingsSectionLeastWidth, settingsSectionGreatestWidth)
        }
    }

    /// A list's width until the person drags it. Nil for a kind that is not a list.
    public static func defaultWidth(_ kind: Kind) -> CGFloat? {
        switch kind {
        case .navigation: navigationWidth
        case .collectionList, .pullRequestList: listWidth
        case .settingsList: settingsListWidth
        default: nil
        }
    }

    /// The least width of a kind.
    public static func leastWidth(_ kind: Kind) -> CGFloat { range(kind).least }

    /// What the layout makes room for when a kind is on top, before the panes under it stop
    /// giving way: its least, or for the diff room for its full tree. A list needs its own width.
    public static func roomyWidth(_ kind: Kind) -> CGFloat {
        kind == .diff ? diffRoomyWidth : range(kind).least
    }

    /// How much of a covered pane the layout shows, when there is room. Nil is the whole of
    /// it, which is a list's default.
    public static func defaultPeek(_ kind: Kind, mode: DiffMode) -> CGFloat? {
        switch kind {
        case .navigation, .collectionList, .pullRequestList, .settingsList: nil
        case .overview: overviewPeek
        case .settingsSection: settingsSectionPeek
        // Side by side wants the room, so the page shows only its floor beside it.
        case .page: mode == .sideBySide ? peekFloor : pagePeek
        // The file list stays whole beside the diff, in either mode: it is the navigation.
        case .fileListPage: fileListWidth
        // The diff keeps beside a thread what makes up its roomy width with the thread.
        case .diff: diffRoomyWidth - threadWidth
        case .fileListDiff: fileListDiffLeastWidth - threadWidth
        case .thread: threadWidth
        }
    }

    /// The diff's file tree is a rail of marks when the diff is drawn narrower than its code
    /// and a full tree need, or in side by side mode. Decided from the diff's own width, which
    /// a thread over it does not change.
    public static func treeIsRail(diffWidth: CGFloat, mode: DiffMode) -> Bool {
        mode == .sideBySide || diffWidth - DiffPaneLayout.treeWidth < DiffPaneLayout.minimumDiffWidth
    }

    // MARK: The rule

    /// One pane, as the rule is given it.
    public struct Pane: Sendable, Equatable {
        /// The least it is ever drawn at.
        public var least: CGFloat
        /// The most it is drawn at: its greatest, or a list's own width. Infinite for none.
        public var greatest: CGFloat
        /// What the layout makes room for on top before the panes under it stop giving way,
        /// between `least` and `greatest`. A list's own width; a diff's room for its full tree.
        public var need: CGFloat
        /// How much of it shows while it is covered, when there is room: its preferred visible
        /// width. Nil is all of it.
        public var preferredVisible: CGFloat?
        /// Where the person put its leading edge by hand, in points from the window's leading
        /// edge. Nil when it sits where the layout puts it.
        public var place: CGFloat?
        /// How recently it was placed: where two placed panes cannot both have their places, the
        /// higher rank, the one placed later, keeps its place, and the other gives way.
        public var placeRank: Int
        /// Whether a drag on its leading edge can narrow it down to its least, as a list's or a
        /// thread's can. Otherwise only down to its need: a diff keeps room for its tree.
        public var narrowsToLeast: Bool
        /// A pane that, until the person places it, sits with its trailing edge at the
        /// window's: a thread, which leaves the room beside it to the diff it lies on.
        public var restsAtTrailingEdge: Bool

        public init(least: CGFloat, greatest: CGFloat, need: CGFloat? = nil, preferredVisible: CGFloat? = nil,
                    place: CGFloat? = nil, placeRank: Int = 0, narrowsToLeast: Bool = false,
                    restsAtTrailingEdge: Bool = false) {
            self.least = least
            self.greatest = max(least, greatest)
            self.need = min(self.greatest, max(least, need ?? least))
            self.preferredVisible = preferredVisible
            self.place = place
            self.placeRank = placeRank
            self.narrowsToLeast = narrowsToLeast
            self.restsAtTrailingEdge = restsAtTrailingEdge
        }

        /// How wide it is drawn with `room` from its leading edge to the window's trailing edge:
        /// as wide as the room, within its least and its greatest. This is the one rule of a
        /// sheet's leading edge: a tug toward the leading side widens it up to its greatest and
        /// then moves it; a tug toward the trailing side moves it until its trailing edge is at
        /// the window's, then narrows it.
        public func width(room: CGFloat) -> CGFloat { min(greatest, max(least, room)) }

        /// The least its own leading edge may narrow it to.
        var dragLeast: CGFloat { narrowsToLeast ? least : need }
    }

    /// Where the rule puts each pane, from the base (0) to the top.
    public struct Placement: Sendable, Equatable {
        /// Each pane's leading edge.
        public var leadingEdges: [CGFloat]
        /// How much of each pane shows to its trailing side before the next pane begins: for a
        /// covered pane, up to the pane over it; for the top, up to its own trailing edge or the
        /// window's.
        public var visibleWidths: [CGFloat]
        /// How wide each pane is drawn: its view's width, inside its range.
        public var drawnWidths: [CGFloat]
        /// The window's width the panes were placed in.
        public var windowWidth: CGFloat

        public init(leadingEdges: [CGFloat], visibleWidths: [CGFloat], drawnWidths: [CGFloat], windowWidth: CGFloat) {
            self.leadingEdges = leadingEdges
            self.visibleWidths = visibleWidths
            self.drawnWidths = drawnWidths
            self.windowWidth = windowWidth
        }

        static let tolerance: CGFloat = 0.001

        /// Each pane's trailing edge, which can be past the window's.
        public var trailingEdges: [CGFloat] { zip(leadingEdges, drawnWidths).map { $0 + $1 } }

        /// The top pane's trailing edge.
        public var topTrailingEdge: CGFloat { trailingEdges.last ?? 0 }

        /// Whether each pane is hooked: the pane under it shows whole, so it sits flush beside
        /// it. The navigation list is the table and always counts as hooked. A pane that covers
        /// any of the pane under it is unhooked.
        public var hooked: [Bool] {
            leadingEdges.indices.map { index in
                index == 0 || visibleWidths[index - 1] >= drawnWidths[index - 1] - Self.tolerance
            }
        }

        /// Where each pane's top edge sits. The steps count only overlaps: an unhooked pane sits
        /// `drop` below the pane it covers, and a hooked pane at the height of the pane it is
        /// hooked to.
        public var topEdges: [CGFloat] {
            let hooked = hooked
            return hooked.indices.reduce(into: [CGFloat]()) { tops, index in
                tops.append(index == 0 ? 0 : tops[index - 1] + (hooked[index] ? 0 : WindowStackLayout.drop))
            }
        }

        /// Whether any pane over it covers part of a pane. Only a covered pane is dimmed.
        public var isCovered: [Bool] {
            let trailing = trailingEdges
            return leadingEdges.indices.map { index in
                leadingEdges.indices.contains { other in
                    other > index && leadingEdges[other] < trailing[index] - Self.tolerance
                        && trailing[other] > leadingEdges[index] + Self.tolerance
                }
            }
        }

        /// Whether each pane's top leading corner is round: when it is unhooked.
        public var roundedLeadingCorners: [Bool] { hooked.enumerated().map { $0.offset > 0 && !$0.element } }

        /// Whether each pane's top trailing corner is round: when it is unhooked and its own
        /// trailing edge shows inside the window, with dead space or a lower sheet beyond it.
        /// At or past the window's edge, or under another pane, it is square.
        public var roundedTrailingCorners: [Bool] {
            let hooked = hooked, trailing = trailingEdges
            return leadingEdges.indices.map { index in
                guard index > 0, !hooked[index], trailing[index] < windowWidth - Self.tolerance else { return false }
                let edge = trailing[index]
                return !leadingEdges.indices.contains { other in
                    other > index && leadingEdges[other] <= edge + Self.tolerance && trailing[other] > edge + Self.tolerance
                }
            }
        }

        /// Dead space: from the furthest trailing edge of any sheet to the window's, where the
        /// window's plain background shows. Nil when the sheets reach the window's edge.
        public var deadSpace: ClosedRange<CGFloat>? {
            guard let start = trailingEdges.max(), start < windowWidth - Self.tolerance else { return nil }
            return start...windowWidth
        }
    }

    /// The one function that places the stack, given the window's width and each pane in order,
    /// the base first and the top last. It is a function of the window's width, the stack, and
    /// what the person placed by hand, and of nothing else, so closing a pane gives back exactly
    /// what opening it took, and widening the window gives back what narrowing it took.
    ///
    /// 1. Each covered pane is drawn as wide as it is on top of the panes under it, so covering
    ///    it never reflows it.
    /// 2. Where the layout puts each pane (`defaults`): each covered pane prefers its preferred
    ///    visible width, no more than it is drawn, and shows no less than `floor` unless it
    ///    prefers less. The top's leading edge goes where the panes under it prefer (a thread:
    ///    at the window's trailing edge), as far as the window allows the top its need. With less
    ///    room than they prefer, the panes under it shrink together in proportion (`share`).
    ///    This is the room the layout makes, and it is never remembered.
    /// 3. A pane the person placed by hand (`Pane.place`) sits where they put it instead. The
    ///    others stay where the layout puts them. Where that would break a limit, the panes
    ///    nearest the placed one give way first, only as far as they must (`arrange`). Where two
    ///    placed panes cannot both have their places, the one placed later keeps its place.
    /// 4. The top is as wide as the room allows, between its least and its greatest
    ///    (`Pane.width(room:)`). What is left on its trailing side is dead space.
    ///
    /// `focus` is the pane being dragged, which the others give way to first.
    public static func place(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor,
                             focus: Int? = nil) -> Placement {
        let width = max(0, windowWidth)
        guard !panes.isEmpty else {
            return Placement(leadingEdges: [], visibleWidths: [], drawnWidths: [], windowWidth: width)
        }
        let top = panes.count - 1
        var drawn: [CGFloat] = []
        for index in 0..<top {
            let below = Array(panes[...index])
            drawn.append(arrange(below, drawn: drawn, width: width, floor: floor,
                                 focus: focus.flatMap { $0 <= index ? $0 : nil }).topWidth)
        }
        let result = arrange(panes, drawn: drawn, width: width, floor: floor, focus: focus)
        let leading = result.leading
        let visible = (0..<top).map { leading[$0 + 1] - leading[$0] }
            + [max(0, min(result.topWidth, width - leading[top]))]
        return Placement(leadingEdges: leading, visibleWidths: visible, drawnWidths: drawn + [result.topWidth],
                         windowWidth: width)
    }

    /// How much of a covered pane it prefers to show: its preferred visible width, no more than
    /// it is drawn or the window.
    private static func wanted(_ pane: Pane, whole: CGFloat, width: CGFloat) -> CGFloat {
        max(0, min(pane.preferredVisible ?? whole, whole, width))
    }

    /// One stack's leading edges and its top's width, given how wide each covered pane is drawn.
    ///
    /// The limits, which hold for every pane over the navigation list:
    /// - **No gap.** A sheet's leading edge is never past the trailing edge of the sheet under it.
    /// - **The floor.** A covered sheet shows at least `floor` (less only if it prefers less).
    /// - **The window.** A sheet stays inside the window: a covered one with its trailing edge
    ///   at most at the window's, the top with room for the least its leading edge may narrow
    ///   it to. This one gives way to the other two, so where a view's least width does not fit
    ///   the sheet runs past the window's edge and is clipped.
    ///
    /// Each pane has a home: where the person placed it, or where the layout puts it. The
    /// placed panes are fixed first, `focus` before the others and then the most recently placed
    /// first (`Pane.placeRank`), each
    /// as near its home as the panes already fixed and the limits allow. Then every other pane,
    /// from the base up, as near its home as the panes beside it allow. So a pane gives way only
    /// as far as a limit makes it, and the panes nearest the one that moved give way first.
    private static func arrange(_ panes: [Pane], drawn: [CGFloat], width: CGFloat, floor: CGFloat,
                                focus: Int?) -> (leading: [CGFloat], topWidth: CGFloat) {
        let top = panes.count - 1
        let base = resolve(covered: Array(panes[..<top]), drawn: drawn, top: panes[top], width: width, floor: floor)
        guard top > 0 else { return ([0], base.topWidth) }
        let defaults = base.visible.reduce(into: [CGFloat(0)]) { edges, strip in edges.append(edges.last! + strip) }
        let floors = (0..<top).map { min(floor, wanted(panes[$0], whole: drawn[$0], width: width)) }
        func floorSum(_ from: Int, _ to: Int) -> CGFloat { (from..<to).reduce(0) { $0 + floors[$1] } }
        func widthSum(_ from: Int, _ to: Int) -> CGFloat { (from..<to).reduce(0) { $0 + drawn[$1] } }
        // How far toward the trailing side each pane may go before a sheet leaves the window: a
        // soft bound, never short of where the layout puts it, nor of every pane at the floor.
        var cap = [CGFloat](repeating: 0, count: top + 1)
        cap[top] = max(defaults[top], width - panes[top].dragLeast)
        for index in stride(from: top - 1, through: 1, by: -1) {
            cap[index] = min(max(defaults[index], width - drawn[index]), cap[index + 1] - floors[index])
        }
        let reach = (0...top).map { index in max(floorSum(0, index), min(widthSum(0, index), cap[index])) }
        var home = defaults
        for index in 1...top { if let place = panes[index].place { home[index] = place } }

        var edges = [CGFloat?](repeating: nil, count: top + 1)
        edges[0] = 0
        func fixedAbove(_ index: Int) -> Int? {
            index < top ? ((index + 1)...top).first { edges[$0] != nil } : nil
        }
        func settle(_ index: Int, below: Int) {
            var low = edges[below]! + floorSum(below, index), high = edges[below]! + widthSum(below, index)
            if let above = fixedAbove(index) {
                low = max(low, edges[above]! - widthSum(index, above))
                high = min(high, edges[above]! - floorSum(index, above))
            }
            high = max(low, min(high, reach[index]))
            edges[index] = min(high, max(low, home[index]))
        }
        let placed = (1...top).filter { panes[$0].place != nil }
        let order = placed.filter { $0 == focus }
            + placed.filter { $0 != focus }.sorted { (panes[$0].placeRank, -$0) > (panes[$1].placeRank, -$1) }
        for index in order {
            settle(index, below: (0..<index).last { edges[$0] != nil }!)
        }
        for index in 1...top where edges[index] == nil {
            settle(index, below: index - 1)
        }
        let leading = edges.map { $0! }
        return (leading, panes[top].width(room: width - leading[top]))
    }

    /// Where the layout puts a stack with nothing placed by hand: the covered panes' visible
    /// widths, the top's leading edge and its width.
    private static func resolve(covered: [Pane], drawn: [CGFloat], top: Pane, width: CGFloat,
                                floor: CGFloat) -> (visible: [CGFloat], leading: CGFloat, topWidth: CGFloat) {
        guard !covered.isEmpty else { return ([], 0, top.width(room: width)) }
        var preferred: [CGFloat] = [], least: [CGFloat] = [], most: [CGFloat] = []
        for (pane, whole) in zip(covered, drawn) {
            let shown = wanted(pane, whole: whole, width: width)
            preferred.append(shown)
            least.append(min(floor, shown))
            most.append(whole)
        }
        let preferredSum = preferred.reduce(0, +)
        let target: CGFloat, upper: CGFloat
        if top.restsAtTrailingEdge {
            target = width - top.need
            upper = target
        } else {
            target = preferredSum
            upper = width - top.need
        }
        let leading = max(least.reduce(0, +), min(target, upper, most.reduce(0, +)))
        let visible = top.restsAtTrailingEdge
            ? shareUnderFirst(leading, weights: preferred, least: least, most: most)
            : spread(leading, preferred: preferred, least: least, most: most)
        return (visible, leading, top.width(room: width - leading))
    }

    /// Shares a leading edge among the covered panes. Less than they prefer: in proportion.
    /// More: the pane just under the top shows more first, as a diff beside a thread does,
    /// then all of them in proportion, each up to its whole width.
    private static func spread(_ leading: CGFloat, preferred: [CGFloat], least: [CGFloat], most: [CGFloat]) -> [CGFloat] {
        let preferredSum = preferred.reduce(0, +)
        if abs(leading - preferredSum) < 0.0001 { return preferred }
        if leading < preferredSum { return share(leading, weights: preferred, least: least, most: most) }
        var visible = preferred
        let last = visible.count - 1
        visible[last] = min(most[last], visible[last] + leading - preferredSum)
        let shown = visible.reduce(0, +)
        return abs(leading - shown) < 0.0001 ? visible : share(leading, weights: visible, least: least, most: most)
    }

    /// Shares `total` among panes in proportion to `weights`, each between its `least` and its
    /// `most`. A pane that would go past a bound keeps the bound, and the others share what is
    /// left in the same proportions, so the result changes smoothly as `total` does and sums to
    /// it whenever the bounds allow.
    public static func share(_ total: CGFloat, weights: [CGFloat], least: [CGFloat], most: [CGFloat]) -> [CGFloat] {
        guard !weights.isEmpty else { return [] }
        if total <= least.reduce(0, +) { return least }
        if total >= most.reduce(0, +) { return most }
        var result = [CGFloat?](repeating: nil, count: weights.count)
        while true {
            let free = result.indices.filter { result[$0] == nil }
            guard !free.isEmpty else { break }
            let rest = total - result.compactMap { $0 }.reduce(0, +)
            let weight = free.reduce(CGFloat(0)) { $0 + max(weights[$1], 0.0001) }
            let scale = rest / weight
            var low: [Int] = [], high: [Int] = []
            var raised: CGFloat = 0, lowered: CGFloat = 0
            for index in free {
                let share = scale * max(weights[index], 0.0001)
                if share < least[index] {
                    low.append(index)
                    raised += least[index] - share
                } else if share > most[index] {
                    high.append(index)
                    lowered += share - most[index]
                }
            }
            if low.isEmpty && high.isEmpty {
                for index in free { result[index] = scale * max(weights[index], 0.0001) }
                break
            }
            if raised >= lowered { for index in low { result[index] = least[index] } }
            if lowered >= raised { for index in high { result[index] = most[index] } }
        }
        return result.map { $0 ?? 0 }
    }

    /// Shares `total` as `share` does, except that the pane just under the top takes the change
    /// first, between its least and its most, and only then the others in proportion. For a
    /// thread: it lies on the diff, so where the layout puts it covers or shows the diff, which
    /// stays where it is and runs on to the window's edge.
    public static func shareUnderFirst(_ total: CGFloat, weights: [CGFloat], least: [CGFloat], most: [CGFloat]) -> [CGFloat] {
        guard let last = weights.indices.last else { return [] }
        let others = weights[..<last].reduce(0, +)
        let under = min(most[last], max(least[last], total - others))
        if abs(under - (total - others)) < 0.0001 { return Array(weights[..<last]) + [under] }
        return share(total - under, weights: Array(weights[..<last]), least: Array(least[..<last]),
                     most: Array(most[..<last])) + [under]
    }

    /// A drag on one sheet's leading edge or grip: pane `index`, `translation` points from where
    /// its leading edge was when the drag began. `start` is the placement then, of the same
    /// panes, and the result is the placement now. The seventh principle, "least disruption":
    ///
    /// - Moving one sheet moves that sheet. Its leading edge goes where the pointer took it,
    ///   and its width follows by `Pane.width(room:)`: toward the leading side it widens, its
    ///   trailing edge staying, up to its greatest, and then moves; toward the trailing side it
    ///   moves until its trailing edge is at the window's, then narrows. The sheets over it and
    ///   under it stay where they are, so only their heights change, as they hook or unhook.
    /// - Until something catches. Where that would leave a gap, show less of a covered sheet
    ///   than the floor, or push a sheet out of the window, the other sheets are tugged along,
    ///   only as far as they must be, the nearest first (`arrange`). When nothing more can
    ///   give, the edge stops.
    /// - Within `hookSnap` short of flush with the sheet under it, the edge snaps flush and the
    ///   sheet hooks.
    ///
    /// The drag on the top pane is the case where `index` is the last.
    public static func drag(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor, start: Placement,
                            pane index: Int, by translation: CGFloat) -> Placement {
        guard index > 0, index < panes.count, start.leadingEdges.count == panes.count else {
            return place(panes, windowWidth: windowWidth, floor: floor)
        }
        var edge = start.leadingEdges[index] + translation
        let flush = start.trailingEdges[index - 1]
        if edge < flush, edge >= flush - hookSnap { edge = flush }
        var moved = panes
        moved[index].place = edge
        moved[index].placeRank = (panes.map(\.placeRank).max() ?? 0) + 1
        // Where the stack lets the edge go, and then the sheet placed there, so its width follows
        // where it is, not where the pointer is.
        moved[index].place = place(moved, windowWidth: windowWidth, floor: floor, focus: index).leadingEdges[index]
        return place(moved, windowWidth: windowWidth, floor: floor, focus: index)
    }
}

/// What the person set by hand at the stack's edges: each list's width, and where each sheet
/// they dragged was put. Window state, remembered in `UserDefaults` under the experiment's own
/// keys, and never configuration.
///
/// A placement is a sheet's leading edge, in points from the window's leading edge, for that
/// sheet over exactly the sheets under it: the key is the path of kinds from the navigation
/// list up to it, such as `navigation/collectionList/pullRequestList`. So it survives a relaunch
/// and any change of what lies over it, and a list placed over Saved Filters is not placed over
/// the navigation list. Only a drag writes one. The room the layout makes, for a pane opened
/// over it or a narrower window, is never written.
public struct WindowGeometry: Sendable, Equatable {
    public typealias Kind = WindowStackLayout.Kind

    /// Widths the person dragged a list to, by kind. A kind left out has its default.
    public private(set) var widths: [Kind: CGFloat]
    /// Where the person put each sheet they dragged, by its path (`path`).
    public private(set) var placements: [String: CGFloat]
    /// The order the sheets were placed in, by path: the higher, the later. Where two placed
    /// sheets cannot both have their places, the later keeps its place. A path left out is 0.
    public private(set) var ranks: [String: Int]

    public init(widths: [Kind: CGFloat] = [:], placements: [String: CGFloat] = [:], ranks: [String: Int] = [:]) {
        self.widths = widths.filter { $0.key.isList && $0.value.isFinite }
        self.placements = placements.filter { $0.value.isFinite && Self.kinds(ofPath: $0.key) != nil }
        for (kind, width) in self.widths { self.widths[kind] = WindowStackLayout.range(kind).clamp(width) }
        for (path, place) in self.placements { self.placements[path] = max(0, place) }
        self.ranks = [:]
        self.ranks = ranks.filter { self.placements[$0.key] != nil }
    }

    /// The key a sheet's placement is kept under: the kinds from the navigation list up to it.
    public static func path<Kinds: Collection>(_ kinds: Kinds) -> String where Kinds.Element == Kind {
        kinds.map(\.rawValue).joined(separator: "/")
    }

    /// The kinds a key names, or nil for a key that names none, or only the navigation list.
    public static func kinds(ofPath path: String) -> [Kind]? {
        let kinds = path.split(separator: "/").map { Kind(rawValue: String($0)) }
        guard kinds.count > 1, kinds.allSatisfy({ $0 != nil }) else { return nil }
        return kinds.map { $0! }
    }

    /// Where the person put the last of `kinds`, over the others, or nil.
    public func placement<Kinds: Collection>(_ kinds: Kinds) -> CGFloat? where Kinds.Element == Kind {
        placements[Self.path(kinds)]
    }

    /// A list's width, inside its range, or nil for a kind that is not a list. A width stored
    /// outside the range is clamped when read.
    public func width(_ kind: Kind) -> CGFloat? {
        guard let standard = WindowStackLayout.defaultWidth(kind) else { return nil }
        return WindowStackLayout.range(kind).clamp(widths[kind] ?? standard)
    }

    /// A pane's own width: a list's, or a thread's. Nil for a kind the layout sizes.
    public func ownWidth(_ kind: Kind) -> CGFloat? {
        width(kind) ?? (kind == .thread ? WindowStackLayout.threadWidth : nil)
    }

    /// A drag on a top list's trailing edge, clamped to its range.
    public mutating func setWidth(_ width: CGFloat, for kind: Kind) {
        guard kind.isList, width.isFinite else { return }
        widths[kind] = WindowStackLayout.range(kind).clamp(width)
    }

    /// A double click on that edge.
    public mutating func resetWidth(_ kind: Kind) { widths[kind] = nil }

    /// The pane the layout rule is given for a kind, in a diff mode, placed at `place`.
    public func pane(_ kind: Kind, mode: DiffMode, place: CGFloat? = nil) -> WindowStackLayout.Pane {
        let range = WindowStackLayout.range(kind)
        let own = ownWidth(kind)
        return WindowStackLayout.Pane(least: range.least, greatest: own ?? range.greatest,
                                      need: own ?? WindowStackLayout.roomyWidth(kind),
                                      preferredVisible: WindowStackLayout.defaultPeek(kind, mode: mode),
                                      place: place, narrowsToLeast: kind.hasOwnWidth,
                                      restsAtTrailingEdge: kind == .thread)
    }

    /// The panes the layout rule is given for a stack of kinds, each with its placement.
    public func panes(_ kinds: [Kind], mode: DiffMode) -> [WindowStackLayout.Pane] {
        kinds.indices.map { index in
            var pane = pane(kinds[index], mode: mode, place: index > 0 ? placement(kinds[...index]) : nil)
            pane.placeRank = ranks[Self.path(kinds[...index])] ?? 0
            return pane
        }
    }

    /// Places a stack of kinds in a window.
    public func place(_ kinds: [Kind], windowWidth: CGFloat, mode: DiffMode) -> WindowStackLayout.Placement {
        WindowStackLayout.place(panes(kinds, mode: mode), windowWidth: windowWidth)
    }

    /// A drag on the leading edge or grip of pane `index` of a stack of kinds, `translation`
    /// from where it was at `start`, the placement of this geometry when the drag began. What
    /// it writes is the dragged sheet's leading edge, as its placement, ranked above every other,
    /// so that placing the stack from it draws what the drag left. When that is where the layout
    /// would put it anyway, as for a thread back at the window's edge, nothing: it is home.
    ///
    /// Nothing is written for a sheet the drag tugged along. It is where it is because the
    /// dragged sheet holds it there, so it goes back to its own place, or to where the layout
    /// puts it, as soon as the dragged sheet lets it go: later in the same drag, when a later
    /// drag moves the dragged sheet away, or when the dragged sheet's pane closes.
    public mutating func drag(_ kinds: [Kind], windowWidth: CGFloat, mode: DiffMode, pane index: Int,
                              start: WindowStackLayout.Placement, by translation: CGFloat) {
        guard index > 0, index < kinds.count else { return }
        let panes = panes(kinds, mode: mode)
        let result = WindowStackLayout.drag(panes, windowWidth: windowWidth, start: start, pane: index, by: translation)
        guard result.leadingEdges.count == kinds.count else { return }
        let key = Self.path(kinds[...index])
        placements[key] = nil
        ranks[key] = nil
        let home = place(kinds, windowWidth: windowWidth, mode: mode)
        let isHome = zip(home.leadingEdges + home.drawnWidths, result.leadingEdges + result.drawnWidths)
            .allSatisfy { abs($0 - $1) < 0.001 }
        if !isHome {
            placements[key] = result.leadingEdges[index]
            ranks[key] = (ranks.values.max() ?? 0) + 1
        }
    }

    /// A double click on a sheet's leading edge or grip: that sheet goes back to where the
    /// layout puts it. No other sheet's placement changes.
    public mutating func resetPlacement(_ kinds: [Kind], pane index: Int) {
        guard index > 0, index < kinds.count else { return }
        placements[Self.path(kinds[...index])] = nil
        ranks[Self.path(kinds[...index])] = nil
    }

    // MARK: Remembering

    /// The `UserDefaults` key for a list's width, under a prefix such as `PaneStackWindow.`.
    public static func widthKey(_ kind: Kind, prefix: String) -> String { "\(prefix)width.\(kind.rawValue)" }
    /// The `UserDefaults` key for every placement, one dictionary from path to leading edge.
    public static func placementsKey(prefix: String) -> String { "\(prefix)placements" }
    /// The `UserDefaults` key for the order they were placed in, one dictionary from path to rank.
    public static func ranksKey(prefix: String) -> String { "\(prefix)placementRanks" }
    /// Keys the build before placements wrote, one per kind: a covered kind's preferred visible
    /// width, and where a list or thread was put on top. They are no longer read: each drag on
    /// the top pane wrote every covered pane's visible width, the room made for the top among
    /// them, as if the person had chosen it. They are removed when the geometry is next written.
    public static func legacyKeys(_ kind: Kind, prefix: String) -> [String] {
        ["\(prefix)peek.\(kind.rawValue)", "\(prefix)place.\(kind.rawValue)"]
    }
}
