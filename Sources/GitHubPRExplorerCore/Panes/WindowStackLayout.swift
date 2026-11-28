import CoreGraphics
import Foundation

/// Where each pane of the window's stack sits and how much of it shows, behind the
/// `paneStackWindow` experiment. It follows `planning/window-principles.md`: a pane is a sheet
/// of paper with a size of its own, and a sheet laid over it only hides part of it.
///
/// - A list (the navigation list, a list of things, a list of pull requests) is as wide as the
///   person set it, and no wider or narrower for being covered. There is a least width per
///   kind and no greatest, not even the window's.
/// - The page, an overview, the diff and a thread reach to the window's trailing edge. Each is
///   drawn as wide as it was when it was on top, so covering it changes nothing on it.
/// - A covered pane shows as much of itself as the person last chose for its kind (its peek),
///   or its default. When the stack does not fit the window, covered panes give up only as
///   much as is needed, oldest first, each down to the floor before the next gives anything.
///   The top pane gets what is left.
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

        /// A list has a width of its own. Every other kind reaches to the window's edge.
        public var isList: Bool {
            switch self {
            case .navigation, .collectionList, .pullRequestList, .settingsList: true
            default: false
            }
        }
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

    /// The most a kind takes on top, with what is over it going to the pane under it. Only a
    /// thread has one.
    public static func mostOnTop(_ kind: Kind) -> CGFloat? {
        kind == .thread ? threadWidth : nil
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
        /// The pane's own width, or nil when it reaches to the window's trailing edge.
        public var ownWidth: CGFloat?
        /// How much of it shows while it is covered, before the stack has to fit. Nil is all of
        /// its own width.
        public var preferredPeek: CGFloat?
        /// The least it needs while it is on top. A list needs its own width.
        public var need: CGFloat
        /// The most it takes on top; the rest goes to the pane under it. Nil for no limit.
        public var most: CGFloat?

        public init(ownWidth: CGFloat?, preferredPeek: CGFloat?, need: CGFloat, most: CGFloat? = nil) {
            self.ownWidth = ownWidth
            self.preferredPeek = preferredPeek
            self.need = need
            self.most = most
        }
    }

    /// Where the rule puts each pane, from the base (0) to the top.
    public struct Placement: Sendable, Equatable {
        /// Each pane's leading edge.
        public var leadingEdges: [CGFloat]
        /// How much of each pane shows: for a covered pane, up to the pane over it; for the
        /// top, up to its own trailing edge or the window's.
        public var visibleWidths: [CGFloat]
        /// How wide each pane is drawn. A list is its own width. Any other pane is as wide as
        /// it is when it is on top, from its leading edge to the window's trailing edge.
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
    /// 1. Each covered pane starts from its preferred peek, no more than its own width.
    /// 2. When those and the top pane's need do not fit, covered panes give up only as much as
    ///    is needed, oldest first, each down to `floor` before the next gives anything. A peek
    ///    asked narrower than the floor keeps its width.
    /// 3. The top pane gets what is left, even when that is under its need, so nothing goes
    ///    off the window's edge but a list wider than the window. A top pane with a most gives
    ///    what is over it to the panes under it, newest first.
    /// 4. A pane that reaches to the window's edge is drawn as wide as step 1 to 3 make it when
    ///    it is on top of the panes under it, so covering it never reflows it.
    public static func place(_ panes: [Pane], windowWidth: CGFloat, floor: CGFloat = peekFloor) -> Placement {
        guard !panes.isEmpty else { return Placement(leadingEdges: [], visibleWidths: [], drawnWidths: []) }
        let width = max(0, windowWidth)
        let (visible, leading) = fit(panes, width: width, floor: floor)
        var drawn: [CGFloat] = []
        for index in panes.indices {
            if let own = panes[index].ownWidth {
                drawn.append(own)
            } else if index == panes.count - 1 {
                drawn.append(max(0, width - leading[index]))
            } else {
                let asTop = fit(Array(panes[...index]), width: width, floor: floor).leading[index]
                drawn.append(max(width - asTop, visible[index]))
            }
        }
        var shown = visible
        if let top = panes.indices.last {
            shown.append(max(0, min(drawn[top], width - leading[top])))
        }
        return Placement(leadingEdges: leading, visibleWidths: shown, drawnWidths: drawn)
    }

    /// Steps 1 to 3: each covered pane's visible width, and every pane's leading edge.
    private static func fit(_ panes: [Pane], width: CGFloat, floor: CGFloat) -> (visible: [CGFloat], leading: [CGFloat]) {
        let top = panes[panes.count - 1]
        let covered = panes.dropLast()
        var visible = covered.map { pane -> CGFloat in
            let full = pane.ownWidth ?? width
            return max(0, min(pane.preferredPeek ?? full, full, width))
        }
        var excess = visible.reduce(0, +) + top.need - width
        for index in visible.indices where excess > 0 {
            let give = min(excess, max(0, visible[index] - floor))
            visible[index] -= give
            excess -= give
        }
        if let most = top.most {
            var spare = width - visible.reduce(0, +) - most
            for index in visible.indices.reversed() where spare > 0 {
                let room = (covered[covered.startIndex + index].ownWidth ?? .infinity) - visible[index]
                let add = min(spare, max(0, room))
                visible[index] += add
                spare -= add
            }
        }
        let leading = visible.reduce(into: [CGFloat(0)]) { edges, strip in edges.append(edges.last! + strip) }
        return (visible, leading)
    }
}

/// What the person set by dragging the stack's edges: each list's width, and how much of each
/// kind of pane shows while it is covered. Window state, remembered per kind in `UserDefaults`
/// under the experiment's own keys, and never configuration.
public struct WindowGeometry: Sendable, Equatable {
    public typealias Kind = WindowStackLayout.Kind

    /// Widths the person dragged a list to, by kind. A kind left out has its default.
    public private(set) var widths: [Kind: CGFloat]
    /// Peeks the person dragged, by kind. A kind left out has its default.
    public private(set) var peeks: [Kind: CGFloat]

    public init(widths: [Kind: CGFloat] = [:], peeks: [Kind: CGFloat] = [:]) {
        self.widths = widths.filter { $0.key.isList }.mapValues { $0 }
        self.peeks = peeks
        for (kind, width) in self.widths { self.widths[kind] = Self.clampedWidth(width, kind) }
        for (kind, peek) in self.peeks { self.peeks[kind] = max(WindowStackLayout.peekFloor, peek) }
    }

    /// A list's own width, or nil for a kind that reaches to the window's edge.
    public func width(_ kind: Kind) -> CGFloat? {
        guard let standard = WindowStackLayout.defaultWidth(kind) else { return nil }
        return widths[kind] ?? standard
    }

    /// A drag on a top list's trailing edge. Never under the kind's least width, and no most.
    public mutating func setWidth(_ width: CGFloat, for kind: Kind) {
        guard kind.isList else { return }
        widths[kind] = Self.clampedWidth(width, kind)
    }

    /// A double click on that edge.
    public mutating func resetWidth(_ kind: Kind) { widths[kind] = nil }

    /// How much of a covered pane of this kind shows, before the stack has to fit.
    public func peek(_ kind: Kind, mode: DiffMode) -> CGFloat? {
        peeks[kind] ?? WindowStackLayout.defaultPeek(kind, mode: mode)
    }

    /// A drag on the edge where a pane lies on one of this kind: from the floor up to the
    /// covered pane's full width.
    public mutating func setPeek(_ peek: CGFloat, for kind: Kind, fullWidth: CGFloat) {
        peeks[kind] = max(WindowStackLayout.peekFloor, min(peek, max(WindowStackLayout.peekFloor, fullWidth)))
    }

    /// A double click on that edge.
    public mutating func resetPeek(_ kind: Kind) { peeks[kind] = nil }

    /// The pane the layout rule is given for a kind, in a diff mode.
    public func pane(_ kind: Kind, mode: DiffMode) -> WindowStackLayout.Pane {
        let own = width(kind)
        return WindowStackLayout.Pane(ownWidth: own, preferredPeek: peek(kind, mode: mode),
                                      need: own ?? WindowStackLayout.leastWidth(kind),
                                      most: WindowStackLayout.mostOnTop(kind))
    }

    /// Places a stack of kinds in a window.
    public func place(_ kinds: [Kind], windowWidth: CGFloat, mode: DiffMode) -> WindowStackLayout.Placement {
        WindowStackLayout.place(kinds.map { pane($0, mode: mode) }, windowWidth: windowWidth)
    }

    private static func clampedWidth(_ width: CGFloat, _ kind: Kind) -> CGFloat {
        max(WindowStackLayout.leastWidth(kind), width)
    }

    // MARK: Remembering

    /// The `UserDefaults` key for a list's width, under a prefix such as `PaneStackWindow.`.
    public static func widthKey(_ kind: Kind, prefix: String) -> String { "\(prefix)width.\(kind.rawValue)" }
    /// The `UserDefaults` key for a kind's peek.
    public static func peekKey(_ kind: Kind, prefix: String) -> String { "\(prefix)peek.\(kind.rawValue)" }
}
