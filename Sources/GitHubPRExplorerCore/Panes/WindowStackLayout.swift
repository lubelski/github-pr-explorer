import CoreGraphics
import Foundation

/// Where each pane of the window's stack sits and how much of it shows, behind the
/// `paneStackWindow` experiment. It follows `planning/window-principles.md`: a pane is a sheet
/// of paper with a size of its own, and a sheet laid over it only hides part of it.
///
/// - Every view has a width range of its own (`range`), and is drawn at a width inside it. The
///   layout does the responding: sheets slide, cover one another down to the floor, and leave
///   dead space. A sheet is as wide as its view, so nothing is drawn from its trailing edge to
///   the window's.
/// - A list is as wide as the person set it, within its range. A thread is 420. The page, an
///   overview, the diff and a Settings section take what room there is, up to their greatest.
///   A covered pane is drawn as wide as it was on top, so covering it changes nothing on it.
/// - One edge drives: the top pane's leading edge. One rule covers every pane: the top pane is
///   as wide as the room to its leading edge's trailing side allows, between its least and its
///   greatest (`Pane.width(room:)`). So a tug toward the leading side widens it up to its
///   greatest and then moves it, leaving dead space on its trailing side; a tug toward the
///   trailing side moves it back until its trailing edge meets the window's, then narrows it.
///   The panes under it share the room to its leading side in the proportions they had when
///   the drag began (`drive`).
/// - A pane is hooked when the pane under it shows whole, and unhooked when it covers any of it
///   (`Placement.hooked`). That decides its height, its corners and whether it casts a shadow.
///
/// Every number is named here, since the owner expects to tune them.
public enum WindowStackLayout {
    // MARK: The numbers

    /// The least of a covered pane that shows. The owner: "48 is a current min but we'll
    /// probably massage that behavior over time."
    public static let peekFloor: CGFloat = 48
    /// How far an unhooked pane sits below the pane it covers.
    public static let drop: CGFloat = PaneStackLayout.drop
    /// A drag on the driving edge that leaves it this close to flush with the pane under it
    /// snaps it flush, and the top pane hooks.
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
    /// A Settings section as a pane. The least is the room the Settings window gives a section
    /// at its narrowest, 760 less its 200-point sidebar and the line beside it.
    public static let settingsSectionLeastWidth: CGFloat = 560
    public static let settingsSectionGreatestWidth: CGFloat = 720
    /// How much of a section shows if a pane ever covers one. None does today.
    public static let settingsSectionPeek: CGFloat = 300

    // MARK: Kinds of pane

    /// What a pane of the stack is, for its widths. Width and peek are remembered per kind.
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
        /// width the person set, and a thread. Where it was put on top is remembered. Every
        /// other kind is as wide as the room allows, within its range.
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

    /// How much of a covered pane shows until the person drags the edge over it. Nil is the
    /// whole of it, which is a list's default.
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
        /// Where the person put its leading edge while it was on top, in points from the window's
        /// leading edge, for a kind whose place is remembered. Nil until they drag it there.
        public var place: CGFloat?
        /// Whether a drag on its driving edge remembers where it put it (`place`). Such a pane
        /// can be narrowed by that edge down to its least, and stays so.
        public var remembersPlace: Bool
        /// A pane that, until the person places it, sits with its trailing edge at the
        /// window's: a thread, which leaves the room beside it to the diff it lies on.
        public var restsAtTrailingEdge: Bool

        public init(least: CGFloat, greatest: CGFloat, need: CGFloat? = nil, preferredVisible: CGFloat? = nil,
                    place: CGFloat? = nil, remembersPlace: Bool = false, restsAtTrailingEdge: Bool = false) {
            self.least = least
            self.greatest = max(least, greatest)
            self.need = min(self.greatest, max(least, need ?? least))
            self.preferredVisible = preferredVisible
            self.place = place
            self.remembersPlace = remembersPlace
            self.restsAtTrailingEdge = restsAtTrailingEdge
        }

        /// How wide it is drawn on top, with `room` from its leading edge to the window's
        /// trailing edge: as wide as the room, within its least and its greatest. This is the
        /// one rule of the driving edge.
        public func width(room: CGFloat) -> CGFloat { min(greatest, max(least, room)) }

        /// The least the top pane may be narrowed to by the driving edge.
        var dragLeast: CGFloat { remembersPlace ? least : need }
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
    /// the base first and the top last.
    ///
    /// 1. Each covered pane is drawn as wide as it was on top of the panes under it, so covering
    ///    it never reflows it. `settled`, the same panes as they were before a drag began, is
    ///    what that width is worked out from, so a drag on the driving edge does not reflow the
    ///    panes under the top while it lasts.
    /// 2. Each covered pane prefers its preferred visible width, no more than it is drawn. It
    ///    shows no less than `floor`, unless it prefers less.
    /// 3. The top pane's leading edge goes where the panes under it prefer, or where the person
    ///    put it (a thread: at the window's trailing edge), as far as the window allows the top
    ///    its need (its least, once put somewhere). It never goes past where every pane under
    ///    it shows whole, nor short of where every one is at the floor.
    /// 4. The panes under it share the room to its leading edge. With less room than they
    ///    prefer, they shrink together in proportion (`share`). With more, the pane just under
    ///    it shows more first, then the others, each up to its whole width. Under a thread, the
    ///    diff gives way first either way (`shareUnderFirst`).
    /// 5. The top is as wide as the room allows, between its least and its greatest
    ///    (`Pane.width(room:)`). What is left on its trailing side is dead space.
    public static func place(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor,
                             settled: [Pane]? = nil) -> Placement {
        let width = max(0, windowWidth)
        guard !panes.isEmpty else {
            return Placement(leadingEdges: [], visibleWidths: [], drawnWidths: [], windowWidth: width)
        }
        let source = settled?.count == panes.count ? settled! : panes
        let top = panes.count - 1
        var drawn: [CGFloat] = []
        for index in 0..<top {
            drawn.append(resolve(covered: Array(source[..<index]), drawn: drawn, top: source[index],
                                 width: width, floor: floor).topWidth)
        }
        let result = resolve(covered: Array(panes[..<top]), drawn: drawn, top: panes[top], width: width, floor: floor)
        let leading = result.visible.reduce(into: [CGFloat(0)]) { edges, strip in edges.append(edges.last! + strip) }
        let shown = result.visible + [max(0, min(result.topWidth, width - result.leading))]
        return Placement(leadingEdges: leading, visibleWidths: shown, drawnWidths: drawn + [result.topWidth],
                         windowWidth: width)
    }

    /// Steps 2 to 5 for one stack: the covered panes' visible widths, the top's leading edge
    /// and its width.
    private static func resolve(covered: [Pane], drawn: [CGFloat], top: Pane, width: CGFloat,
                                floor: CGFloat) -> (visible: [CGFloat], leading: CGFloat, topWidth: CGFloat) {
        guard !covered.isEmpty else { return ([], 0, top.width(room: width)) }
        var preferred: [CGFloat] = [], least: [CGFloat] = [], most: [CGFloat] = []
        for (pane, whole) in zip(covered, drawn) {
            let wanted = max(0, min(pane.preferredVisible ?? whole, whole, width))
            preferred.append(wanted)
            least.append(min(floor, wanted))
            most.append(whole)
        }
        let preferredSum = preferred.reduce(0, +)
        let target: CGFloat, upper: CGFloat
        if let place = top.place {
            target = place
            upper = width - top.least
        } else if top.restsAtTrailingEdge {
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
    /// thread: it lies on the diff, so moving it covers or shows the diff, which stays where it
    /// is and runs on to the window's edge.
    public static func shareUnderFirst(_ total: CGFloat, weights: [CGFloat], least: [CGFloat], most: [CGFloat]) -> [CGFloat] {
        guard let last = weights.indices.last else { return [] }
        let others = weights[..<last].reduce(0, +)
        let under = min(most[last], max(least[last], total - others))
        if abs(under - (total - others)) < 0.0001 { return Array(weights[..<last]) + [under] }
        return share(total - under, weights: Array(weights[..<last]), least: Array(least[..<last]),
                     most: Array(most[..<last])) + [under]
    }

    /// A drag on the driving edge, the top pane's leading edge, `translation` points from
    /// where it was when the drag began. `start` is the placement then, of the same panes.
    ///
    /// The panes under the top share the room to its new leading edge in the proportions they
    /// showed at the start, each between the floor and its whole width (`share`). The edge stops
    /// where every pane under it is at the floor in one direction, and in the other where every
    /// one shows whole or the top is at its least (a diff: at room for its full tree). Within
    /// `hookSnap` of where the pane just under the top shows whole, it goes there, and the top
    /// hooks. The top's width follows from the edge by `Pane.width(room:)`. Each covered
    /// pane's new visible width and the top's new leading edge are returned.
    public static func drive(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor, start: Placement,
                             by translation: CGFloat) -> (visible: [CGFloat], leading: CGFloat) {
        let count = panes.count - 1
        guard count > 0, start.visibleWidths.count == panes.count, let top = panes.last,
              let begin = start.leadingEdges.last else { return ([], 0) }
        let weights = Array(start.visibleWidths.prefix(count))
        let least = weights.map { min(floor, $0) }
        let most = (0..<count).map { max(weights[$0], start.drawnWidths[$0]) }
        let lowest = least.reduce(0, +)
        let upper = max(lowest, min(most.reduce(0, +), max(0, windowWidth) - top.dragLeast))
        var leading = max(lowest, min(begin + translation, upper))
        if let hook = hookingEdge(weights: weights, least: least, most: most, underFirst: top.restsAtTrailingEdge,
                                  between: leading, and: min(upper, leading + hookSnap)) {
            leading = hook
        }
        let visible = top.restsAtTrailingEdge
            ? shareUnderFirst(leading, weights: weights, least: least, most: most)
            : share(leading, weights: weights, least: least, most: most)
        return (visible, visible.reduce(0, +))
    }

    /// The least leading edge between `low` and `high` at which the pane just under the top
    /// shows whole, as the room is shared: where the top hooks. Nil when it does not show whole
    /// even at `high`, or already does at `low`.
    static func hookingEdge(weights: [CGFloat], least: [CGFloat], most: [CGFloat], underFirst: Bool,
                            between low: CGFloat, and high: CGFloat) -> CGFloat? {
        guard let last = most.indices.last, high > low else { return nil }
        func whole(_ total: CGFloat) -> Bool {
            let shared = underFirst ? shareUnderFirst(total, weights: weights, least: least, most: most)
                : share(total, weights: weights, least: least, most: most)
            return shared[last] >= most[last] - 0.0001
        }
        guard whole(high), !whole(low) else { return nil }
        var low = low, high = high
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if whole(middle) { high = middle } else { low = middle }
        }
        return high
    }
}

/// What the person set by dragging the stack's edges: each list's width, each kind's preferred
/// visible width while covered, and where a pane with a width of its own was put while it was
/// on top. Window state, remembered per kind in `UserDefaults` under the experiment's own keys,
/// and never configuration.
public struct WindowGeometry: Sendable, Equatable {
    public typealias Kind = WindowStackLayout.Kind

    /// Widths the person dragged a list to, by kind. A kind left out has its default.
    public private(set) var widths: [Kind: CGFloat]
    /// Each kind's preferred visible width while covered, as the last drag on the driving edge
    /// left it. A kind left out has its default.
    public private(set) var peeks: [Kind: CGFloat]
    /// Where the person put the leading edge of a pane with a width of its own while it was on
    /// top, in points from the window's leading edge, by kind. A kind left out sits where the
    /// panes under it prefer, or a thread at the window's trailing edge.
    public private(set) var places: [Kind: CGFloat]

    public init(widths: [Kind: CGFloat] = [:], peeks: [Kind: CGFloat] = [:], places: [Kind: CGFloat] = [:]) {
        self.widths = widths.filter { $0.key.isList && $0.value.isFinite }
        self.peeks = peeks.filter { $0.value.isFinite }
        self.places = places.filter { $0.key.hasOwnWidth && $0.value.isFinite }
        for (kind, width) in self.widths { self.widths[kind] = WindowStackLayout.range(kind).clamp(width) }
        for (kind, peek) in self.peeks { self.peeks[kind] = max(WindowStackLayout.peekFloor, peek) }
        for (kind, place) in self.places { self.places[kind] = max(0, place) }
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

    /// How much of a covered pane of this kind shows when there is room: its preferred visible
    /// width. Nil is all of it.
    public func peek(_ kind: Kind, mode: DiffMode) -> CGFloat? {
        peeks[kind] ?? WindowStackLayout.defaultPeek(kind, mode: mode)
    }

    /// Where a pane of this kind was put while on top, or nil.
    public func place(_ kind: Kind) -> CGFloat? { places[kind] }

    /// The pane the layout rule is given for a kind, in a diff mode.
    public func pane(_ kind: Kind, mode: DiffMode) -> WindowStackLayout.Pane {
        let range = WindowStackLayout.range(kind)
        let own = ownWidth(kind)
        return WindowStackLayout.Pane(least: range.least, greatest: own ?? range.greatest,
                                      need: own ?? WindowStackLayout.roomyWidth(kind),
                                      preferredVisible: peek(kind, mode: mode),
                                      place: kind.hasOwnWidth ? places[kind] : nil,
                                      remembersPlace: kind.hasOwnWidth, restsAtTrailingEdge: kind == .thread)
    }

    /// Places a stack of kinds in a window. `settled` is the geometry from before a drag on the
    /// driving edge began, which the panes under the top are drawn from while it lasts.
    public func place(_ kinds: [Kind], windowWidth: CGFloat, mode: DiffMode,
                      settled: WindowGeometry? = nil) -> WindowStackLayout.Placement {
        WindowStackLayout.place(kinds.map { pane($0, mode: mode) }, windowWidth: windowWidth,
                                settled: settled.map { geometry in kinds.map { geometry.pane($0, mode: mode) } })
    }

    /// A drag on the driving edge of a stack of kinds, `translation` from where the edge was at
    /// `start`. Each covered kind's new visible width becomes its preferred visible width (none,
    /// when a list shows whole), and a top pane with a width of its own is placed where it now
    /// is (nowhere, for a thread back at the window's trailing edge).
    public mutating func drive(_ kinds: [Kind], windowWidth: CGFloat, mode: DiffMode,
                               start: WindowStackLayout.Placement, by translation: CGFloat) {
        guard kinds.count > 1, let top = kinds.last else { return }
        let (visible, leading) = WindowStackLayout.drive(kinds.map { pane($0, mode: mode) }, windowWidth: windowWidth,
                                                         start: start, by: translation)
        for (index, (kind, shown)) in zip(kinds.dropLast(), visible).enumerated() {
            if kind.isList, shown >= start.drawnWidths[index] - 0.001 { peeks[kind] = nil } else { peeks[kind] = shown }
        }
        if let own = ownWidth(top), top.hasOwnWidth {
            let atTrailingEdge = leading >= windowWidth - own - 0.001
            places[top] = top == .thread && atTrailingEdge ? nil : leading
        }
    }

    /// A double click on the driving edge: the covered kinds' preferred visible widths and the
    /// top's place go back to their defaults.
    public mutating func resetDriving(_ kinds: [Kind]) {
        guard let top = kinds.last else { return }
        for kind in kinds.dropLast() { peeks[kind] = nil }
        places[top] = nil
    }

    // MARK: Remembering

    /// The `UserDefaults` key for a list's width, under a prefix such as `PaneStackWindow.`.
    public static func widthKey(_ kind: Kind, prefix: String) -> String { "\(prefix)width.\(kind.rawValue)" }
    /// The `UserDefaults` key for a kind's preferred visible width while covered.
    public static func peekKey(_ kind: Kind, prefix: String) -> String { "\(prefix)peek.\(kind.rawValue)" }
    /// The `UserDefaults` key for where a pane with a width of its own was put while on top.
    public static func placeKey(_ kind: Kind, prefix: String) -> String { "\(prefix)place.\(kind.rawValue)" }
}
