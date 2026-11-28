import CoreGraphics
import Foundation

/// Where each pane of the window's stack sits and how much of it shows, behind the
/// `paneStackWindow` experiment. It follows `planning/window-principles.md`: a pane is a sheet
/// of paper with a size of its own, and a sheet laid over it only hides part of it.
///
/// - A list (the navigation list, a list of things, a list of pull requests) is as wide as the
///   person set it, and no wider or narrower for being covered. There is a least width per
///   kind and no greatest, not even the window's. A thread has a width of its own too, 420.
/// - The page, an overview, the diff and a Settings section fill: they reach to the window's
///   trailing edge. Each is drawn as wide as it was when it was on top, so covering it changes
///   nothing on it.
/// - A covered pane shows its preferred visible width, as the person last left it for its kind,
///   or its default. When those do not fit, the covered panes shrink together, in proportion,
///   each no further than the floor. They never grow past their own widths.
/// - One edge drives: the top pane's leading edge. Dragging it resizes a pane that fills, and
///   moves a pane with a width of its own, which leaves dead space on its trailing side. The
///   panes under it share the room to its leading side in the proportions they had when the
///   drag began (`drive`).
///
/// Every number is named here, since the owner expects to tune them.
public enum WindowStackLayout {
    // MARK: The numbers

    /// The least of a covered pane that shows. The owner: "48 is a current min but we'll
    /// probably massage that behavior over time."
    public static let peekFloor: CGFloat = 48
    /// How far each pane sits below the one under it.
    public static let drop: CGFloat = PaneStackLayout.drop

    /// The navigation list's width until the person drags it, and the least it can be.
    public static let navigationWidth: CGFloat = 200
    public static let navigationLeastWidth: CGFloat = 160
    /// A list of things (saved filters, repositories, people).
    public static let collectionListWidth: CGFloat = 300
    public static let collectionListLeastWidth: CGFloat = 200
    /// A list of pull requests. Wider than the first build's 300, which the owner found tight.
    public static let pullRequestListWidth: CGFloat = 380
    public static let pullRequestListLeastWidth: CGFloat = 260

    /// The least the page needs on top, and how much of it shows under the diff by default.
    /// At 600 the header's action buttons, about 390 points, left the title three lines and the
    /// status line five, so the lists under the page give way sooner (2026-11-28).
    public static let pageLeastWidth: CGFloat = 760
    public static let pagePeek: CGFloat = DiffPaneLayout.pageStripWidth
    /// An overview, a title row's or a whole list's, as a pane.
    public static let overviewLeastWidth: CGFloat = 600
    public static let overviewPeek: CGFloat = 300
    /// The diff needs 720 points of code beside its 220-point tree.
    public static let diffLeastWidth: CGFloat = DiffPaneLayout.minimumDiffWidth + DiffPaneLayout.treeWidth
    /// A thread is this wide, and gives what it does not need to the diff under it.
    public static let threadWidth: CGFloat = DiffPaneLayout.threadPaneWidth
    /// The file list at a page's leading edge, in a tab where it is the diff's navigation.
    public static let fileListWidth: CGFloat = 260
    /// The diff beside that file list, with no tree of its own.
    public static let fileListDiffLeastWidth: CGFloat = DiffPaneLayout.minimumDiffWidth
    /// Settings' list of sections: room for the longest name, "Saved Filters", with its icon.
    public static let settingsListWidth: CGFloat = 220
    public static let settingsListLeastWidth: CGFloat = 180
    /// A Settings section as a pane. The least is the room the Settings window gives a section
    /// at its narrowest, 760 less its 200-point sidebar and the line beside it, so every section
    /// lays out as it does there.
    public static let settingsSectionLeastWidth: CGFloat = 560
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

        /// A pane with a width of its own: every list, and a thread. Dragging its leading edge
        /// moves it. Every other kind fills, from its leading edge to the window's trailing
        /// edge, and dragging its leading edge resizes it.
        public var hasOwnWidth: Bool { isList || self == .thread }
    }

    /// A list's width until the person drags it. Nil for a kind that reaches to the window's
    /// trailing edge.
    public static func defaultWidth(_ kind: Kind) -> CGFloat? {
        switch kind {
        case .navigation: navigationWidth
        case .collectionList: collectionListWidth
        case .pullRequestList: pullRequestListWidth
        case .settingsList: settingsListWidth
        default: nil
        }
    }

    /// The least width a list can be dragged to, or the least any other kind wants on top.
    public static func leastWidth(_ kind: Kind) -> CGFloat {
        switch kind {
        case .navigation: navigationLeastWidth
        case .collectionList: collectionListLeastWidth
        case .pullRequestList: pullRequestListLeastWidth
        case .overview: overviewLeastWidth
        case .page, .fileListPage: pageLeastWidth
        case .diff: diffLeastWidth
        case .fileListDiff: fileListDiffLeastWidth
        case .thread: threadWidth
        case .settingsList: settingsListLeastWidth
        case .settingsSection: settingsSectionLeastWidth
        }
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
        // The diff keeps beside a thread what makes up its least with the thread.
        case .diff: diffLeastWidth - threadWidth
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
        /// The pane's own width, a list's or a thread's, or nil when it fills to the window's
        /// trailing edge.
        public var ownWidth: CGFloat?
        /// How much of it shows while it is covered, when there is room: its preferred visible
        /// width. Nil is all of its own width.
        public var preferredVisible: CGFloat?
        /// The least it needs while it is on top. A pane with a width of its own needs that.
        public var need: CGFloat
        /// Where the person put its leading edge, in points from the window's leading edge,
        /// while it is on top with a width of its own. Nil until they drag it there.
        public var place: CGFloat?
        /// A pane with a width of its own that, until the person places it, sits with its
        /// trailing edge at the window's: a thread, which leaves the room beside it to the diff
        /// it lies on.
        public var restsAtTrailingEdge: Bool

        public init(ownWidth: CGFloat?, preferredVisible: CGFloat?, need: CGFloat, place: CGFloat? = nil,
                    restsAtTrailingEdge: Bool = false) {
            self.ownWidth = ownWidth
            self.preferredVisible = preferredVisible
            self.need = need
            self.place = place
            self.restsAtTrailingEdge = restsAtTrailingEdge
        }

        /// True for a pane that reaches to the window's trailing edge.
        public var fills: Bool { ownWidth == nil }
    }

    /// Where the rule puts each pane, from the base (0) to the top.
    public struct Placement: Sendable, Equatable {
        /// Each pane's leading edge.
        public var leadingEdges: [CGFloat]
        /// How much of each pane shows: for a covered pane, up to the pane over it; for the
        /// top, up to its own trailing edge or the window's.
        public var visibleWidths: [CGFloat]
        /// How wide each pane is drawn. A pane with a width of its own is that wide. Any other
        /// pane is as wide as it is when it is on top, from its leading edge to the window's
        /// trailing edge.
        public var drawnWidths: [CGFloat]

        /// Where each pane's top edge sits. Every pane over another sits `drop` below it.
        public var topEdges: [CGFloat] { leadingEdges.indices.map { CGFloat($0) * WindowStackLayout.drop } }

        /// The top pane's trailing edge, which is past the window's when a list is wider.
        public var topTrailingEdge: CGFloat {
            guard let leading = leadingEdges.last, let drawn = drawnWidths.last else { return 0 }
            return leading + drawn
        }
    }

    /// The one function that places the stack, given the window's width and each pane in order,
    /// the base first and the top last.
    ///
    /// 1. Each covered pane prefers its preferred visible width, no more than its own width. It
    ///    shows no less than `floor`, unless it prefers less.
    /// 2. The top pane's leading edge goes where the panes under it prefer, or for a pane with
    ///    a width of its own where the person put it (a thread: at the trailing edge), as far
    ///    as the window allows: a pane that fills keeps its need, and a pane with a width of
    ///    its own keeps its trailing edge in the window. It never goes past where every pane
    ///    under it shows whole, nor short of where every one is at the floor. A pane with a
    ///    width of its own wider than the room sits at that leading limit.
    /// 3. The panes under it share the room to its leading edge. With less room than they
    ///    prefer, they shrink together in proportion to what they prefer (`share`): a pane at
    ///    the floor drops out, and the rest share what is left. With more, which only a pane
    ///    with a width of its own can leave, a pane under it that fills shows the rest, since
    ///    it is drawn there anyway; or else they grow in proportion, each up to its own width.
    /// 4. Whatever is left beside a pane with a width of its own is dead space.
    /// 5. A pane that fills is drawn as wide as steps 1 to 3 make it when it is on top of the
    ///    panes under it, so covering it never reflows it. `settled`, the same panes as they
    ///    were before a drag began, is what that width is worked out from, so a drag on the
    ///    driving edge does not reflow the panes under it while it lasts.
    public static func place(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor,
                             settled: [Pane]? = nil) -> Placement {
        guard !panes.isEmpty else { return Placement(leadingEdges: [], visibleWidths: [], drawnWidths: []) }
        let width = max(0, windowWidth)
        let visible = fit(panes, width: width, floor: floor)
        let leading = visible.reduce(into: [CGFloat(0)]) { edges, strip in edges.append(edges.last! + strip) }
        let source = settled?.count == panes.count ? settled! : panes
        let top = panes.count - 1
        var drawn: [CGFloat] = []
        for index in panes.indices {
            if let own = panes[index].ownWidth {
                drawn.append(own)
            } else if index == top {
                drawn.append(max(0, width - leading[index]))
            } else {
                let asTop = fit(Array(source[...index]), width: width, floor: floor).reduce(0, +)
                drawn.append(max(width - asTop, visible[index]))
            }
        }
        let shown = visible + [max(0, min(drawn[top], width - leading[top]))]
        return Placement(leadingEdges: leading, visibleWidths: shown, drawnWidths: drawn)
    }

    /// The covered panes as room is shared among them: what each prefers, the least it shows
    /// and the most, its own width.
    private struct Covered {
        var preferred: [CGFloat] = []
        var least: [CGFloat] = []
        var most: [CGFloat] = []
        var fills: [Bool] = []

        init(_ panes: ArraySlice<Pane>, width: CGFloat, floor: CGFloat) {
            for pane in panes {
                let full = pane.ownWidth ?? width
                let wanted = max(0, min(pane.preferredVisible ?? full, full, width))
                preferred.append(wanted)
                least.append(min(floor, wanted))
                most.append(max(wanted, full))
                fills.append(pane.fills)
            }
        }
    }

    /// Steps 1 to 3: each covered pane's visible width. The top pane's leading edge is their sum.
    private static func fit(_ panes: [Pane], width: CGFloat, floor: CGFloat) -> [CGFloat] {
        let top = panes[panes.count - 1]
        let covered = Covered(panes.dropLast(), width: width, floor: floor)
        guard !covered.preferred.isEmpty else { return [] }
        let preferred = covered.preferred.reduce(0, +)
        let least = covered.least.reduce(0, +), most = covered.most.reduce(0, +)
        let room: CGFloat, target: CGFloat
        if let own = top.ownWidth {
            room = width - own
            target = top.place ?? (top.restsAtTrailingEdge ? room : preferred)
        } else {
            room = width - top.need
            target = preferred
        }
        let leading = max(least, min(target, room, most))
        if abs(leading - preferred) < 0.0001 { return covered.preferred }
        if leading < preferred {
            return share(leading, weights: covered.preferred, least: covered.least, most: covered.most)
        }
        var visible = covered.preferred
        let last = visible.count - 1
        if covered.fills[last] {
            visible[last] = min(covered.most[last], visible[last] + leading - preferred)
        }
        let shown = visible.reduce(0, +)
        return abs(leading - shown) < 0.0001 ? visible
            : share(leading, weights: visible, least: covered.least, most: covered.most)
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

    /// A drag on the driving edge, the top pane's leading edge, `translation` points from
    /// where it was when the drag began. `start` is the placement then, of the same panes.
    ///
    /// The panes under the top share the room to its new leading edge in the proportions they
    /// showed at the start, each between the floor and its own width (`share`). The edge stops
    /// where a pane that fills is at its need, or a pane with a width of its own has its
    /// trailing edge at the window's, in one direction, and where every pane under it is at
    /// the floor, or every one shows whole, in the other. Each covered pane's new visible width
    /// and the top's new leading edge are returned.
    public static func drive(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor, start: Placement,
                             by translation: CGFloat) -> (visible: [CGFloat], leading: CGFloat) {
        let count = panes.count - 1
        guard count > 0, start.visibleWidths.count == panes.count, let top = panes.last,
              let begin = start.leadingEdges.last else { return ([], 0) }
        let weights = Array(start.visibleWidths.prefix(count))
        let least = weights.map { min(floor, $0) }
        let most = (0..<count).map { max(weights[$0], start.drawnWidths[$0]) }
        let room = max(0, windowWidth) - (top.ownWidth ?? top.need)
        let leading = max(least.reduce(0, +), min(begin + translation, room, most.reduce(0, +)))
        let visible = share(leading, weights: weights, least: least, most: most)
        return (visible, visible.reduce(0, +))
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
        self.widths = widths.filter { $0.key.isList }
        self.peeks = peeks.filter { $0.value.isFinite }
        self.places = places.filter { $0.key.hasOwnWidth && $0.value.isFinite }
        for (kind, width) in self.widths { self.widths[kind] = Self.clampedWidth(width, kind) }
        for (kind, peek) in self.peeks { self.peeks[kind] = max(WindowStackLayout.peekFloor, peek) }
        for (kind, place) in self.places { self.places[kind] = max(0, place) }
    }

    /// A list's width, or nil for a kind that is not a list.
    public func width(_ kind: Kind) -> CGFloat? {
        guard let standard = WindowStackLayout.defaultWidth(kind) else { return nil }
        return widths[kind] ?? standard
    }

    /// A pane's own width: a list's, or a thread's. Nil for a kind that fills.
    public func ownWidth(_ kind: Kind) -> CGFloat? {
        width(kind) ?? (kind == .thread ? WindowStackLayout.threadWidth : nil)
    }

    /// A drag on a top list's trailing edge. Never under the kind's least width, and no most.
    public mutating func setWidth(_ width: CGFloat, for kind: Kind) {
        guard kind.isList else { return }
        widths[kind] = Self.clampedWidth(width, kind)
    }

    /// A double click on that edge.
    public mutating func resetWidth(_ kind: Kind) { widths[kind] = nil }

    /// How much of a covered pane of this kind shows when there is room: its preferred visible
    /// width. Nil is all of its own width.
    public func peek(_ kind: Kind, mode: DiffMode) -> CGFloat? {
        peeks[kind] ?? WindowStackLayout.defaultPeek(kind, mode: mode)
    }

    /// Where a pane of this kind was put while on top, or nil.
    public func place(_ kind: Kind) -> CGFloat? { places[kind] }

    /// The pane the layout rule is given for a kind, in a diff mode.
    public func pane(_ kind: Kind, mode: DiffMode) -> WindowStackLayout.Pane {
        let own = ownWidth(kind)
        return WindowStackLayout.Pane(ownWidth: own, preferredVisible: peek(kind, mode: mode),
                                      need: own ?? WindowStackLayout.leastWidth(kind),
                                      place: own == nil ? nil : places[kind],
                                      restsAtTrailingEdge: kind == .thread)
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
        for (kind, shown) in zip(kinds.dropLast(), visible) {
            if let own = width(kind), shown >= own - 0.001 { peeks[kind] = nil } else { peeks[kind] = shown }
        }
        if let own = ownWidth(top) {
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

    private static func clampedWidth(_ width: CGFloat, _ kind: Kind) -> CGFloat {
        max(WindowStackLayout.leastWidth(kind), width)
    }

    // MARK: Remembering

    /// The `UserDefaults` key for a list's width, under a prefix such as `PaneStackWindow.`.
    public static func widthKey(_ kind: Kind, prefix: String) -> String { "\(prefix)width.\(kind.rawValue)" }
    /// The `UserDefaults` key for a kind's preferred visible width while covered.
    public static func peekKey(_ kind: Kind, prefix: String) -> String { "\(prefix)peek.\(kind.rawValue)" }
    /// The `UserDefaults` key for where a pane with a width of its own was put while on top.
    public static func placeKey(_ kind: Kind, prefix: String) -> String { "\(prefix)place.\(kind.rawValue)" }
}
