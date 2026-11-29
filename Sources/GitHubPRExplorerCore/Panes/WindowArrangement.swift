import CoreGraphics
import Foundation

// How the window's stack of panes is laid out, judged against `planning/window-principles.md`,
// "One window, with or without lifting".
//
// There is one window: the navigation list, the lists, the page, the title bars, Settings as
// panes, the chain of selections. The `paneStackWindow` experiment decides one thing, whether
// sheets may lie on one another. That difference is this seam: one rule (`WindowStackRule`) with
// two implementations, `FlushColumns` with the experiment off and `LiftedSheets` with it on.
// The window asks the rule where every pane goes and draws what it is told, so it does not ask
// which mode it is in.

/// What the rule is given: the stack as kinds of pane, from the navigation list (0) to the top,
/// the page's own panes (a diff, a thread) included, and what the person set.
public struct WindowStackInput: Sendable, Equatable {
    public var kinds: [WindowStackLayout.Kind]
    public var windowWidth: CGFloat
    public var mode: DiffMode
    public var geometry: WindowGeometry
    /// Whether the navigation list shows. Only the flush columns can hide it.
    public var showsNavigationList: Bool

    public init(kinds: [WindowStackLayout.Kind], windowWidth: CGFloat, mode: DiffMode = .inline,
                geometry: WindowGeometry = WindowGeometry(), showsNavigationList: Bool = true) {
        self.kinds = kinds
        self.windowWidth = windowWidth
        self.mode = mode
        self.geometry = geometry
        self.showsNavigationList = showsNavigationList
    }
}

/// Where the rule puts every pane of the stack, and what the window draws around them.
public struct WindowArrangement: Sendable, Equatable {
    /// One pane of the stack as it is drawn.
    public struct Sheet: Sendable, Equatable {
        /// Its leading edge, from the window's leading edge.
        public var leading: CGFloat
        /// How wide its view is drawn, inside the view's range.
        public var width: CGFloat
        /// Its top edge, from the top of the window's content.
        public var top: CGFloat
        /// Whether it is drawn at all. A list the flush columns do not show, because a deeper
        /// list takes its column, is not; nor is the navigation list while it is hidden, nor a
        /// pane drawn in the modal.
        public var isShown: Bool
        /// Hooked: flush beside the pane under it, square, no shadow. Unhooked is lifted.
        public var isHooked: Bool
        /// Whether a pane over it lies on part of it, so it is in that pane's shadow.
        public var isCovered: Bool
        public var roundsLeading: Bool
        public var roundsTrailing: Bool

        public init(leading: CGFloat, width: CGFloat, top: CGFloat = 0, isShown: Bool = true, isHooked: Bool = true,
                    isCovered: Bool = false, roundsLeading: Bool = false, roundsTrailing: Bool = false) {
            self.leading = leading
            self.width = width
            self.top = top
            self.isShown = isShown
            self.isHooked = isHooked
            self.isCovered = isCovered
            self.roundsLeading = roundsLeading
            self.roundsTrailing = roundsTrailing
        }

        public var trailing: CGFloat { leading + width }
    }

    /// An edge the person drags.
    public enum Edge: Sendable, Equatable {
        /// A list's trailing edge, which sets that kind's width. `x` is where the edge is, and
        /// `width` the list's width as drawn there, which a drag starts from.
        case listWidth(depth: Int, kind: WindowStackLayout.Kind, x: CGFloat, width: CGFloat)
        /// A sheet's leading edge, which moves that sheet (`WindowStackLayout.drag`).
        case sheetLeading(depth: Int, x: CGFloat)
    }

    /// One sheet per kind the rule was given, in the same order.
    public var sheets: [Sheet]
    /// The panes drawn in a modal over the window rather than in the stack, oldest first: the
    /// diff and a thread on it, with the flush columns. Empty when lifting.
    public var modal: [Int]
    /// For each shown sheet whose title bar names more than itself, the depths whose titles make
    /// up its path, oldest first. A list column that shows Repositories then a repository has
    /// `[1, 2]`, and reads "Repositories › acme/api".
    public var titlePaths: [Int: [Int]]
    /// The edges the person can drag, in the order the window draws them.
    public var edges: [Edge]
    /// The lifted placement, for a drag on a sheet's leading edge to start from. Nil with the
    /// flush columns, which have no such drag.
    public var placement: WindowStackLayout.Placement?

    public init(sheets: [Sheet], modal: [Int] = [], titlePaths: [Int: [Int]] = [:], edges: [Edge] = [],
                placement: WindowStackLayout.Placement? = nil) {
        self.sheets = sheets
        self.modal = modal
        self.titlePaths = titlePaths
        self.edges = edges
        self.placement = placement
    }

    /// The depths drawn in the stack, oldest first.
    public var shownDepths: [Int] { sheets.indices.filter { sheets[$0].isShown } }

    /// The path a sheet's title bar shows: the depths of `titlePaths`, or the sheet alone.
    public func titlePath(of depth: Int) -> [Int] { titlePaths[depth] ?? [depth] }
}

/// How the window's stack is laid out. See the top of this file.
public protocol WindowStackRule: Sendable {
    /// Where every pane goes.
    func arrange(_ input: WindowStackInput) -> WindowArrangement
    /// The narrowest the window may be made with this stack. `input.windowWidth` is not read.
    func minimumWindowWidth(_ input: WindowStackInput) -> CGFloat
    /// Whether title bars show the grab handle: only where sheets can be moved over one another.
    var showsGrips: Bool { get }
    /// Whether the navigation list can be hidden, with the button in the window's title bar.
    var canHideNavigationList: Bool { get }
    /// Whether the page's own panes, the diff and a thread, are drawn in a modal over the window
    /// (`WindowArrangement.modal`) rather than as sheets of the stack.
    var drawsPagePanesInModal: Bool { get }
}

/// The two rules, by what the experiment switch says.
public enum WindowLayoutStyle: Sendable, Hashable {
    /// The experiment off: flush columns, as in Mail.
    case flushColumns
    /// The experiment on: sheets that lie on one another.
    case liftedSheets

    public init(liftsSheets: Bool) { self = liftsSheets ? .liftedSheets : .flushColumns }

    public var liftsSheets: Bool { self == .liftedSheets }

    public var rule: any WindowStackRule {
        switch self {
        case .flushColumns: FlushColumns()
        case .liftedSheets: LiftedSheets()
        }
    }
}

extension WindowStackLayout.Kind {
    /// The page's own panes, which the flush columns draw in a modal.
    public var isPagePane: Bool {
        switch self {
        case .diff, .fileListDiff, .thread: true
        default: false
        }
    }
}

// MARK: - Flush columns

/// With the experiment off, nothing is lifted: the navigation list, a list and a page are three
/// columns that never overlap, as in Mail.
///
/// - **A column shows the deepest sheet of its kind.** The list column shows the deepest list in
///   the chain, and its title bar is the path of the lists before it. The page column shows what
///   the chain ends in when it is not a list: a page, an overview, a Settings section. When the
///   chain ends in a list, or nothing is chosen, the space beside it is dead space.
/// - **A fourth level is a modal.** The diff, and a thread on it, are drawn in a modal over the
///   window (`modal`), not in a column.
/// - Every pane is hooked: flush at the top, square, no shadow, nothing dimmed.
/// - **Width.** This is the one place a view responds to the room it gets. The navigation list
///   is 200, or 0 while hidden. The list is as wide as the person set it. The page takes the
///   rest, from its greatest down to `pageLeastWidth`, and no further. With room to spare past
///   the page's greatest, the rest is dead space on the trailing side. In a window too narrow
///   for even that, as for a moment while a wider list takes the column, the list gives way down
///   to its least without forgetting its width, and past that the page is clipped by the
///   window's edge.
/// - The window cannot be made narrower than the navigation list, the list column at the width
///   set for its list and the page at its least (`minimumWindowWidth`). With no list chosen, the
///   list column counts as a list of pull requests, which is what most rows open.
public struct FlushColumns: WindowStackRule {
    /// The least the page column gives way to. The owner: "The page gives first, down to 600
    /// points" (2026-11-28). A view whose own least is less, a Settings section, keeps its own.
    public static let pageLeastWidth: CGFloat = 600

    public init() {}

    public var showsGrips: Bool { false }
    public var canHideNavigationList: Bool { true }
    public var drawsPagePanesInModal: Bool { true }

    /// The least a kind is drawn at in the page column.
    public static func leastWidth(_ kind: WindowStackLayout.Kind) -> CGFloat {
        min(WindowStackLayout.range(kind).least, pageLeastWidth)
    }

    /// Which depth each column shows: the deepest list, and the page after it.
    public struct Columns: Sendable, Equatable {
        /// Every list in the chain, oldest first. The last is the one the list column shows.
        public var lists: [Int]
        /// What the page column shows, or nil for dead space.
        public var page: Int?
        /// The page's own panes, drawn in the modal.
        public var modal: [Int]

        public var list: Int? { lists.last }
    }

    public static func columns(_ kinds: [WindowStackLayout.Kind]) -> Columns {
        let panes = kinds.indices.dropFirst()
        let modal = panes.filter { kinds[$0].isPagePane }
        let content = panes.filter { !kinds[$0].isPagePane }
        let lists = content.filter { kinds[$0].isList }
        let page = content.last.flatMap { kinds[$0].isList ? nil : $0 }
        return Columns(lists: Array(lists), page: page, modal: Array(modal))
    }

    private func navigationWidth(_ input: WindowStackInput) -> CGFloat {
        input.showsNavigationList ? WindowStackLayout.navigationWidth : 0
    }

    /// The width set for the list the column shows, or for a list of pull requests when none is
    /// chosen.
    private func listWidth(_ input: WindowStackInput, columns: Columns) -> CGFloat {
        let kind = columns.list.map { input.kinds[$0] } ?? .pullRequestList
        return input.geometry.width(kind) ?? WindowStackLayout.listWidth
    }

    public func minimumWindowWidth(_ input: WindowStackInput) -> CGFloat {
        let columns = Self.columns(input.kinds)
        let page = columns.page.map { Self.leastWidth(input.kinds[$0]) } ?? Self.pageLeastWidth
        return navigationWidth(input) + listWidth(input, columns: columns) + page
    }

    public func arrange(_ input: WindowStackInput) -> WindowArrangement {
        let kinds = input.kinds
        guard !kinds.isEmpty else { return WindowArrangement(sheets: []) }
        let width = max(0, input.windowWidth)
        let columns = Self.columns(kinds)
        let navigation = navigationWidth(input)
        // A pane the columns do not show is kept where it would be shown, at its own width, so
        // nothing on it changes while it is out of sight.
        var sheets = kinds.indices.map { depth in
            WindowArrangement.Sheet(leading: navigation,
                                    width: input.geometry.width(kinds[depth]) ?? WindowStackLayout.range(kinds[depth]).least,
                                    isShown: false)
        }
        sheets[0] = WindowArrangement.Sheet(leading: 0, width: WindowStackLayout.navigationWidth,
                                            isShown: input.showsNavigationList)
        var edges: [WindowArrangement.Edge] = []
        var titlePaths: [Int: [Int]] = [:]
        var pageLeading = navigation
        if let list = columns.list {
            let kind = kinds[list]
            let range = WindowStackLayout.range(kind)
            let set = listWidth(input, columns: columns)
            // Room for the page at its least first; the list gives way only past that.
            let shown = columns.page.map { range.clamp(min(set, width - navigation - Self.leastWidth(kinds[$0]))) } ?? set
            sheets[list] = WindowArrangement.Sheet(leading: navigation, width: shown)
            if columns.lists.count > 1 { titlePaths[list] = columns.lists }
            if !range.isFixed {
                edges.append(.listWidth(depth: list, kind: kind, x: navigation + shown, width: shown))
            }
            pageLeading = navigation + shown
        }
        if let page = columns.page {
            let range = WindowStackLayout.range(kinds[page])
            let room = width - pageLeading
            sheets[page] = WindowArrangement.Sheet(leading: pageLeading,
                                                   width: min(range.greatest, max(Self.leastWidth(kinds[page]), room)))
        }
        return WindowArrangement(sheets: sheets, modal: columns.modal, titlePaths: titlePaths, edges: edges)
    }
}

// MARK: - Lifted sheets

/// With the experiment on, sheets may lie on one another, and principles 3, 4, 6 and 7 govern
/// how: `WindowGeometry.place` and `WindowStackLayout`, exactly as they were before this seam.
/// The page's own panes are sheets of the stack, so nothing is drawn in a modal.
public struct LiftedSheets: WindowStackRule {
    /// The narrowest window, as it was before the seam.
    public static let minimumWidth: CGFloat = 900

    public init() {}

    public var showsGrips: Bool { true }
    public var canHideNavigationList: Bool { false }
    public var drawsPagePanesInModal: Bool { false }

    public func minimumWindowWidth(_ input: WindowStackInput) -> CGFloat { Self.minimumWidth }

    public func arrange(_ input: WindowStackInput) -> WindowArrangement {
        let kinds = input.kinds
        guard !kinds.isEmpty else { return WindowArrangement(sheets: []) }
        let placement = input.geometry.place(kinds, windowWidth: input.windowWidth, mode: input.mode)
        let tops = placement.topEdges, hooked = placement.hooked, covered = placement.isCovered
        let leading = placement.roundedLeadingCorners, trailing = placement.roundedTrailingCorners
        let sheets = kinds.indices.map { depth in
            WindowArrangement.Sheet(leading: placement.leadingEdges[depth], width: placement.drawnWidths[depth],
                                    top: tops[depth], isHooked: hooked[depth], isCovered: covered[depth],
                                    roundsLeading: leading[depth], roundsTrailing: trailing[depth])
        }
        // The top list's trailing edge sets its width, while that edge shows inside the window;
        // every sliding sheet's leading edge moves it.
        var edges: [WindowArrangement.Edge] = []
        let top = kinds.count - 1
        if kinds[top].isList, !WindowStackLayout.range(kinds[top]).isFixed, placement.topTrailingEdge < placement.windowWidth {
            edges.append(.listWidth(depth: top, kind: kinds[top], x: placement.topTrailingEdge, width: placement.drawnWidths[top]))
        }
        for depth in kinds.indices.dropFirst() {
            edges.append(.sheetLeading(depth: depth, x: placement.leadingEdges[depth]))
        }
        return WindowArrangement(sheets: sheets, edges: edges, placement: placement)
    }
}

// MARK: - The modal

/// Where the modal for a diff sits with the flush columns: a panel centered in the window, with
/// a margin on every side, the diff and its file list in it, and a thread beside the diff when
/// one is open.
public enum WindowModalLayout {
    /// The room left between the panel and the window's edges.
    public static let margin: CGFloat = 24

    /// The panel's frame in a window of `size`.
    public static func frame(in size: CGSize) -> CGRect {
        let width = max(0, size.width - margin * 2), height = max(0, size.height - margin * 2)
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    /// How wide the diff is drawn in a panel `panelWidth` wide: the panel less a thread beside
    /// it, when one is open.
    public static func diffWidth(panelWidth: CGFloat, showsThread: Bool) -> CGFloat {
        max(0, panelWidth - (showsThread ? WindowStackLayout.threadWidth : 0))
    }
}

// MARK: - Remembering

extension WindowNavigation {
    /// The chain that shows a saved filter's list, and `selection` in it: from its favorite in
    /// the navigation list when it is starred, from All Pull Requests for Everything, and through
    /// Saved Filters otherwise. For the window that had a row of tabs, whose chosen tab and
    /// selection are carried into the one window this way, once.
    public static func opening(savedFilter id: String, selection: ListSelection?, stars: Stars) -> WindowNavigation {
        let filter = WindowPane.savedFilter(id: id).entry
        var entries = id == SavedFilter.everythingID || stars.isStarred(savedFilter: id)
            ? [filter] : [WindowPane.collection(.savedFilters).entry, filter]
        switch selection {
        case .pullRequest(let pr)?: entries.append(WindowPane.pullRequest(id: pr).entry)
        case .group(let group)?: entries.append(WindowPane.groupOverview(id: group).entry)
        case nil: break
        }
        return WindowNavigation(entries: entries)
    }
}

/// What the one window remembers, as plain values: window state, never configuration. The app
/// keeps it in `UserDefaults` under `Window.` keys.
public struct RememberedWindowState: Sendable, Equatable {
    public var navigation: WindowNavigation
    /// `ListGrouping.storedValue`, or nil for the standard grouping.
    public var listGrouping: String?
    /// The tree's closed title rows, by id.
    public var closedGroups: [String]
    public var geometry: WindowGeometry
    public var showsNavigationList: Bool

    public init(navigation: WindowNavigation = WindowNavigation(), listGrouping: String? = nil, closedGroups: [String] = [],
                geometry: WindowGeometry = WindowGeometry(), showsNavigationList: Bool = true) {
        self.navigation = navigation
        self.listGrouping = listGrouping
        self.closedGroups = closedGroups
        self.geometry = geometry
        self.showsNavigationList = showsNavigationList
    }
}

/// The state the two windows before this one remembered, read once and carried into the one
/// window. See `RememberedWindowState.carried`.
public struct EarlierWindowState: Sendable, Equatable {
    /// The window with a row of tabs, under `MainWindow.`.
    public struct TabbedWindow: Sendable, Equatable {
        /// `selectedFilter`: the chosen tab's saved filter.
        public var selectedFilter: String?
        /// `listView`: one of the three fixed views from before saved filters.
        public var listView: String?
        /// `selection`, as `ListSelection.storedValue`.
        public var selection: String?
        public var listWidth: Double?
        public var listGrouping: String?
        /// `collapsedSections`.
        public var closedGroups: [String]?

        public init(selectedFilter: String? = nil, listView: String? = nil, selection: String? = nil, listWidth: Double? = nil,
                    listGrouping: String? = nil, closedGroups: [String]? = nil) {
            self.selectedFilter = selectedFilter
            self.listView = listView
            self.selection = selection
            self.listWidth = listWidth
            self.listGrouping = listGrouping
            self.closedGroups = closedGroups
        }

        public var isEmpty: Bool {
            selectedFilter == nil && listView == nil && selection == nil && listWidth == nil && listGrouping == nil
                && closedGroups == nil
        }
    }

    /// The experiment's window, under `PaneStackWindow.`.
    public struct StackWindow: Sendable, Equatable {
        /// `navigation`, as `WindowNavigation.storedValue`.
        public var navigation: String?
        public var listGrouping: String?
        public var closedGroups: [String]?
        public var geometry: WindowGeometry

        public init(navigation: String? = nil, listGrouping: String? = nil, closedGroups: [String]? = nil,
                    geometry: WindowGeometry = WindowGeometry()) {
            self.navigation = navigation
            self.listGrouping = listGrouping
            self.closedGroups = closedGroups
            self.geometry = geometry
        }

        public var isEmpty: Bool { navigation == nil && listGrouping == nil && closedGroups == nil && geometry == WindowGeometry() }
    }

    public var tabbed: TabbedWindow
    public var stack: StackWindow

    public init(tabbed: TabbedWindow = TabbedWindow(), stack: StackWindow = StackWindow()) {
        self.tabbed = tabbed
        self.stack = stack
    }
}

extension RememberedWindowState {
    /// What the one window opens on the first time, from what the windows before it remembered.
    ///
    /// The window the person was using comes first: with the experiment on, the experiment's
    /// window, whose chain, grouping, closed rows, widths and placements are taken as they are;
    /// with it off, the window with tabs. From that one the chosen tab becomes that saved filter
    /// selected in the navigation list (its favorite when starred, All Pull Requests for
    /// Everything, otherwise through Saved Filters), with the selected pull request or title row
    /// selected in it; the grouping and closed rows stay with the list; and the list's width is
    /// the width of a list of pull requests. A tab chosen before saved filters, one of the three
    /// fixed views, reads as the saved filter that took its place. When the window in use
    /// remembered nothing, the other one's state is taken. When neither did, the window opens on
    /// All Pull Requests.
    public static func carried(from earlier: EarlierWindowState, liftsSheets: Bool, stars: Stars) -> RememberedWindowState {
        let fromStack = liftsSheets ? !earlier.stack.isEmpty : earlier.tabbed.isEmpty && !earlier.stack.isEmpty
        if fromStack {
            let navigation = earlier.stack.navigation.flatMap(WindowNavigation.init(storedValue:)) ?? WindowNavigation()
            return RememberedWindowState(navigation: navigation, listGrouping: earlier.stack.listGrouping,
                                         closedGroups: earlier.stack.closedGroups ?? [], geometry: earlier.stack.geometry)
        }
        guard !earlier.tabbed.isEmpty else {
            return RememberedWindowState(navigation: .opening(savedFilter: SavedFilter.everythingID, selection: nil, stars: stars))
        }
        let tabbed = earlier.tabbed
        let filter = tabbed.selectedFilter ?? {
            switch tabbed.listView {
            case "needsMyReview": SavedFilter.needsMyReview.id
            case "mine": SavedFilter.mine.id
            default: SavedFilter.everythingID
            }
        }()
        let selection = tabbed.selection.flatMap(ListSelection.init(storedValue:))
        var widths: [WindowStackLayout.Kind: CGFloat] = [:]
        if let width = tabbed.listWidth, width > 0 { widths[.pullRequestList] = CGFloat(width) }
        return RememberedWindowState(navigation: .opening(savedFilter: filter, selection: selection, stars: stars),
                                     listGrouping: tabbed.listGrouping, closedGroups: tabbed.closedGroups ?? [],
                                     geometry: WindowGeometry(widths: widths))
    }
}
