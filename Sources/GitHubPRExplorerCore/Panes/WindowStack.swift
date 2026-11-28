import CoreGraphics
import Foundation

// The window as one stack of panes, behind the `paneStackWindow` experiment (Figma row 21).
//
// The base is a navigation list: favorites on top, then the built-in collections. Choosing a
// row slides its list in as a pane, choosing a row of that list slides the next one in, and a
// pull request's page slides in over its list. The page's own panes, a file's diff and a
// review thread, go on top of it. Every drill-in is one more pane over the one before it.
//
// This file holds the parts that need no window: what each pane is (`WindowPane`), where the
// stack is and what each pane had selected (`WindowNavigation`), the favorites' order
// (`Favorites`), and how wide each pane's visible strip is (`WindowStackLayout`).

/// One pane of the window's stack, above the navigation list. Its id is a `PaneStackPath`
/// entry, so the path model is the one the page's own panes use.
public enum WindowPane: Sendable, Hashable {
    /// A list of things: saved filters, repositories or people.
    case collection(WindowCollection)
    /// The pull requests a saved filter holds, drawn as the list draws them today: the search,
    /// the tree with its grouping, and the filter and group by buttons. Everything's id is
    /// `everything`, which is All Pull Requests.
    case savedFilter(id: String)
    /// One repository's open pull requests, as a flat list.
    case repository(fullName: String)
    /// One author's open pull requests, as a flat list.
    case author(login: String)
    /// A pull request's page.
    case pullRequest(id: String)

    /// Reads a path entry, such as `filter:needs-my-review`. Nil for anything else.
    public init?(entry: String) {
        guard let colon = entry.firstIndex(of: ":") else { return nil }
        let kind = entry[..<colon], value = String(entry[entry.index(after: colon)...])
        guard !value.isEmpty else { return nil }
        switch kind {
        case "collection":
            guard let collection = WindowCollection(rawValue: value) else { return nil }
            self = .collection(collection)
        case "filter": self = .savedFilter(id: value)
        case "repository": self = .repository(fullName: value)
        case "author": self = .author(login: value)
        case "pullRequest": self = .pullRequest(id: value)
        default: return nil
        }
    }

    /// The path entry for this pane.
    public var entry: String {
        switch self {
        case .collection(let collection): "collection:\(collection.rawValue)"
        case .savedFilter(let id): "filter:\(id)"
        case .repository(let fullName): "repository:\(fullName)"
        case .author(let login): "author:\(login)"
        case .pullRequest(let id): "pullRequest:\(id)"
        }
    }

    /// True for a list of pull requests, whose rows open pages.
    public var isPullRequestList: Bool {
        switch self {
        case .savedFilter, .repository, .author: true
        case .collection, .pullRequest: false
        }
    }

    /// How the stack's layout treats it: a list, a fixed column with its empty state beside
    /// it, or a page, which fills what it is given.
    public var layoutKind: WindowStackLayout.Pane {
        if case .pullRequest = self { return .page }
        return .list
    }
}

/// The built-in lists of things, below the favorites in the navigation list.
public enum WindowCollection: String, Sendable, Hashable, CaseIterable {
    case savedFilters
    case repositories
    case people

    public var title: String {
        switch self {
        case .savedFilters: "Saved Filters"
        case .repositories: "Repositories"
        case .people: "People"
        }
    }
}

/// A row of the navigation list, the stack's base.
public enum NavigationRow: Sendable, Hashable, Identifiable {
    /// A starred saved filter or repository, in the order of `stars.json`.
    case favorite(Star)
    /// Every open pull request: the built-in Everything filter.
    case allPullRequests
    case collection(WindowCollection)
    /// Opens the Settings window, as Command-comma does. It opens no pane.
    case settings

    public var id: String {
        switch self {
        case .favorite(let star): "favorite:\(star.id)"
        case .allPullRequests: "allPullRequests"
        case .collection(let collection): "collection:\(collection.rawValue)"
        case .settings: "settings"
        }
    }

    /// The collections, in the order the list shows them. There is no Home row and no footer.
    public static let collections: [NavigationRow] = [
        .allPullRequests, .collection(.savedFilters), .collection(.repositories), .collection(.people), .settings,
    ]

    /// The pane choosing the row opens, or nil for Settings.
    public var pane: WindowPane? {
        switch self {
        case .favorite(let star):
            switch star.kind {
            case .savedFilter: .savedFilter(id: star.target)
            case .repository: .repository(fullName: star.target)
            }
        case .allPullRequests: .savedFilter(id: SavedFilter.everythingID)
        case .collection(let collection): .collection(collection)
        case .settings: nil
        }
    }
}

/// Where the window's stack is: the panes open over the navigation list, and what each pane
/// had selected, so going back to a pane finds it as it was left.
///
/// It is window state, remembered across launches in `UserDefaults` apart from the keys the
/// window uses with the experiment off.
public struct WindowNavigation: Sendable, Hashable, Codable {
    /// The panes over the navigation list, oldest first.
    public private(set) var entries: [String]
    /// What each pane had selected, by the pane's key: `navigation` for the base, else the
    /// pane's path entry. A row id, which for a pane with one open above it is that pane's
    /// entry.
    public private(set) var cursors: [String: String]

    public static let baseKey = "navigation"

    public init(entries: [String] = [], cursors: [String: String] = [:]) {
        self.entries = entries
        self.cursors = cursors
    }

    public var path: PaneStackPath { PaneStackPath(entries) }

    /// How many panes are open over the navigation list.
    public var depth: Int { entries.count }

    public var isAtBase: Bool { entries.isEmpty }

    /// The pane at a depth: nil for the base (0) and for a depth not open.
    public func pane(at depth: Int) -> WindowPane? {
        path.entry(at: depth).flatMap(WindowPane.init(entry:))
    }

    /// The frontmost pane, or nil when only the navigation list shows.
    public var top: WindowPane? { pane(at: depth) }

    /// The key a pane's selection is kept under.
    public func key(at depth: Int) -> String {
        depth == 0 ? Self.baseKey : (path.entry(at: depth) ?? Self.baseKey)
    }

    /// The row the pane at a depth has selected, if any.
    public func cursor(at depth: Int) -> String? { cursors[key(at: depth)] }

    /// Marks a row of the pane at a depth, without opening anything, as the arrow keys do.
    public mutating func setCursor(_ row: String?, at depth: Int) {
        cursors[key(at: depth)] = row
    }

    /// Opens a pane from the pane at a depth: the panes above that depth close, the new pane
    /// goes on top, and the pane it was chosen from keeps it as its selection.
    public mutating func open(_ pane: WindowPane, from depth: Int) {
        var path = self.path
        path.open(pane.entry, from: depth)
        cursors[key(at: depth)] = pane.entry
        entries = path.entries
        prune()
    }

    /// The depth of the open pull request page, if one is open.
    public var pageDepth: Int? {
        (1...max(1, depth)).first { if case .pullRequest = pane(at: $0) { true } else { false } }
    }

    /// The pull request whose page is open, if any.
    public var openPullRequestID: String? {
        guard let depth = pageDepth, case .pullRequest(let id) = pane(at: depth) else { return nil }
        return id
    }

    /// Closes the frontmost pane. Returns false at the base, so the key that asked can mean
    /// what it meant before.
    @discardableResult
    public mutating func goBack() -> Bool {
        guard !entries.isEmpty else { return false }
        entries.removeLast()
        return true
    }

    /// Closes every pane above a depth. The pane at that depth keeps its selection.
    public mutating func goBack(to depth: Int) {
        var path = self.path
        path.goBack(to: depth)
        entries = path.entries
    }

    /// The longest start of the path whose panes all still exist, for a launch after a saved
    /// filter was deleted or a pull request left the index.
    public func validated(_ exists: (WindowPane) -> Bool) -> WindowNavigation {
        var kept: [String] = []
        for entry in entries {
            guard let pane = WindowPane(entry: entry), exists(pane) else { break }
            kept.append(entry)
        }
        var copy = self
        copy.entries = kept
        return copy
    }

    /// Keeps the selections of the panes on the path and of the panes they opened, and drops
    /// the rest, so the remembered state does not grow without end.
    private mutating func prune() {
        let keys = Set([Self.baseKey] + entries)
        cursors = cursors.filter { keys.contains($0.key) }
    }

    // MARK: Remembering

    /// The value kept in `UserDefaults`: JSON with sorted keys.
    public var storedValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    public init?(storedValue: String) {
        guard let value = try? JSONDecoder().decode(WindowNavigation.self, from: Data(storedValue.utf8)) else { return nil }
        self = value
    }

    // MARK: Moving through a list

    /// The row `offset` places from `current`, for the arrow keys. It stops at either end. With
    /// no current row, down picks the first and up the last.
    public static func row(movingFrom current: String?, by offset: Int, in rows: [String]) -> String? {
        guard !rows.isEmpty else { return nil }
        guard let current, let position = rows.firstIndex(of: current) else {
            return offset >= 0 ? rows.first : rows.last
        }
        return rows[min(max(0, position + offset), rows.count - 1)]
    }
}

/// The favorites at the top of the navigation list: what is starred, in the order of
/// `stars.json`. A star on a saved filter that no longer exists is kept in the file but not
/// shown.
public enum Favorites {
    /// The stars to show, in the file's order.
    public static func visible(_ stars: Stars, savedFilterIDs: Set<String>) -> [Star] {
        stars.entries.filter { star in
            star.kind != .savedFilter || savedFilterIDs.contains(star.target)
        }
    }

    /// Where in `stars.json` a dragged favorite goes, 1 first, so that among the favorites
    /// shown it lands at `visibleIndex` (0 first). Stars that are not shown keep their places
    /// relative to the ones around them. Nil when the star is not among those shown, or the
    /// move changes nothing.
    public static func filePosition(moving star: Star, toVisibleIndex visibleIndex: Int,
                                    stars: Stars, savedFilterIDs: Set<String>) -> Int? {
        let shown = visible(stars, savedFilterIDs: savedFilterIDs)
        guard let from = shown.firstIndex(of: star) else { return nil }
        let target = min(max(0, visibleIndex), shown.count - 1)
        guard target != from else { return nil }
        var all = stars.entries
        all.removeAll { $0 == star }
        var others = shown
        others.remove(at: from)
        let insertAt: Int
        if target < others.count, let before = all.firstIndex(of: others[target]) {
            insertAt = target == 0 ? before : (all.firstIndex(of: others[target - 1]).map { $0 + 1 } ?? before)
        } else if let last = others.last, let after = all.firstIndex(of: last) {
            insertAt = after + 1
        } else {
            insertAt = all.count
        }
        return insertAt + 1
    }
}

/// How wide each pane's visible strip is when panes cover each other, so every pane covered
/// always peeks out and nothing slides off the window's edge.
///
/// Every pane is drawn at the width it has when it is on top, from its leading edge to the
/// window's trailing edge, and a pane over it only hides part of it: nothing reflows, restyles
/// or collapses because it is covered. A covered pane's strip is the part not hidden.
///
/// The rule, for the whole stack (the navigation list, the lists, the page, the diff and a
/// thread):
///
/// 1. Each covered pane asks for a strip: the navigation list its 200 points, a list its 300,
///    the page 300 under the diff (a peek in side by side mode), and the diff under a thread
///    what it needs beside the thread for its 720 points of code beside a full file tree.
/// 2. The top pane asks for a minimum: a list its 300 points, the page 600, the diff 940 (720
///    beside a 220-point tree), and a thread 420, which is also its most.
/// 3. When the strips and the top's minimum do not fit the window, covered panes give way
///    oldest first, each folding to a 48-point peek and never less. Only when every older
///    strip is a peek does the strip just under the top shrink, down to a peek too. It is the
///    usual way back, so it keeps its width longest.
/// 4. The top pane takes what is left, even when that is under its minimum, so nothing goes
///    off the edge. A top pane with a most (a thread) gives what is over it to the strip under
///    it.
/// 5. The diff's file tree is a rail when the diff is drawn narrower than 720 points beside a
///    full tree, or in side by side mode, as today's rule says.
///
/// The diff's wish for 720 points never pushes a strip below the peek: where the two meet, the
/// 48-point peek wins. This replaces, in this mode, `DiffPaneLayout`'s 24-point sliver and
/// `PaneStackLayout`'s strips that go away.
///
/// When the page shows a tab whose Files block is drawn as the file list at its leading edge
/// (`LayoutTab.fileListSplit`), the page is `.fileListPage` and the diff over it `.fileListDiff`.
/// The file list is then the diff's navigation: the page asks for the file list's width as its
/// strip, in either diff mode, and the diff has no file tree of its own, so it asks for its 720
/// points of code alone. The same steps apply, so the file list narrows only after every older
/// strip is a peek, and never below the peek.
public enum WindowStackLayout {
    /// The least of a covered pane that shows. The owner: "min 'peek out' of previous views
    /// should be like 48px."
    public static let peek: CGFloat = 48
    public static let navigationWidth: CGFloat = 200
    /// A list is this wide and never wider. The rest of its pane is its empty state.
    public static let listWidth: CGFloat = 300
    public static let pageStripWidth: CGFloat = DiffPaneLayout.pageStripWidth
    public static let pageMinimumWidth: CGFloat = 600
    public static let diffMinimumWidth: CGFloat = DiffPaneLayout.minimumDiffWidth + DiffPaneLayout.treeWidth
    public static let threadWidth: CGFloat = DiffPaneLayout.threadPaneWidth
    /// The file list at a page's leading edge, in a tab where it is the diff's navigation.
    public static let fileListWidth: CGFloat = 260
    /// The diff beside that file list, with no tree of its own.
    public static let fileListDiffMinimumWidth: CGFloat = DiffPaneLayout.minimumDiffWidth
    /// How far each pane sits below the one under it.
    public static let drop: CGFloat = PaneStackLayout.drop

    /// What a pane of the stack is, for its widths.
    public enum Pane: Sendable, Hashable {
        /// The navigation list, the base. It fills the window beside its empty state.
        case navigation
        /// A list, 300 points, with its empty state beside it.
        case list
        case page
        case diff
        case thread
        /// A page showing a tab whose file list is the diff's navigation.
        case fileListPage
        /// The diff over that page, beside its file list, with no file tree of its own.
        case fileListDiff
    }

    public struct Widths: Sendable, Equatable {
        /// Each covered pane's visible strip, oldest (the navigation list's) first.
        public var strips: [CGFloat]
        /// The top pane's width.
        public var top: CGFloat
        /// For each covered pane, whether its strip is folded to a peek. A click on a peek goes
        /// back to its pane. A strip that is not a peek shows its pane's list, which stays live.
        public var peeking: [Bool]
        /// The diff's file tree is a rail. False when no diff is open.
        public var treeIsRail: Bool

        /// Where each pane's leading edge sits, from the base (0) to the top.
        public var leadingEdges: [CGFloat] { PaneStackLayout.leadingEdges(stripWidths: strips) }

        /// Where each pane's top edge sits. Every pane over another sits `drop` below it.
        public var topEdges: [CGFloat] {
            (0...strips.count).map { CGFloat($0) * WindowStackLayout.drop }
        }
    }

    /// The widths for a stack of panes, the navigation list first and the top pane last, in a
    /// window `available` points wide.
    public static func widths(_ panes: [Pane], available: CGFloat, diffMode: DiffMode = .inline) -> Widths {
        guard let top = panes.last else { return Widths(strips: [], top: available, peeking: [], treeIsRail: false) }
        let covered = Array(panes.dropLast())
        let preferred = covered.indices.map { index in
            preferredStrip(covered[index], under: panes[index + 1], mode: diffMode)
        }
        let strips = stripWidths(preferred: preferred, available: available,
                                 topMinimum: minimum(top), topMaximum: top == .thread ? threadWidth : nil)
        let edges = PaneStackLayout.leadingEdges(stripWidths: strips)
        var treeIsRail = false
        if let diff = panes.firstIndex(of: .diff) {
            let diffWidth = available - edges[diff]
            treeIsRail = diffMode == .sideBySide || diffWidth - DiffPaneLayout.treeWidth < DiffPaneLayout.minimumDiffWidth
        }
        let peeking = strips.indices.map { strips[$0] <= peek && preferred[$0] > peek }
        return Widths(strips: strips, top: max(0, available - strips.reduce(0, +)), peeking: peeking, treeIsRail: treeIsRail)
    }

    /// The strip a pane asks for while `above` covers it.
    public static func preferredStrip(_ pane: Pane, under above: Pane, mode: DiffMode) -> CGFloat {
        switch pane {
        case .navigation: navigationWidth
        case .list: listWidth
        case .page: mode == .sideBySide ? peek : pageStripWidth
        // The diff keeps beside a thread what makes up its minimum with the thread.
        case .diff: diffMinimumWidth - threadWidth
        case .thread: threadWidth
        // The file list stays whole beside the diff, in either mode: it is the navigation.
        case .fileListPage: fileListWidth
        case .fileListDiff: fileListDiffMinimumWidth - threadWidth
        }
    }

    /// The least a pane wants while it is on top.
    public static func minimum(_ pane: Pane) -> CGFloat {
        switch pane {
        case .navigation: navigationWidth
        case .list: listWidth
        case .page, .fileListPage: pageMinimumWidth
        case .diff: diffMinimumWidth
        case .thread: threadWidth
        case .fileListDiff: fileListDiffMinimumWidth
        }
    }

    /// Step 3 and 4 of the rule, for any strips: older strips fold to the peek oldest first,
    /// then the newest shrinks, never below the peek. A strip asked narrower than the peek
    /// keeps its width.
    public static func stripWidths(preferred: [CGFloat], available: CGFloat, topMinimum: CGFloat,
                                   topMaximum: CGFloat? = nil, peek: CGFloat = peek) -> [CGFloat] {
        var widths = preferred.map { max(0, $0) }
        let budget = max(0, available - topMinimum)
        func total() -> CGFloat { widths.reduce(0, +) }
        if total() > budget {
            for index in widths.indices.dropLast() where total() > budget {
                widths[index] = min(widths[index], peek)
            }
            if total() > budget, let last = widths.indices.last {
                let others = widths.dropLast().reduce(0, +)
                widths[last] = min(widths[last], max(min(widths[last], peek), budget - others))
            }
        }
        if let topMaximum, let last = widths.indices.last {
            let spare = available - total() - topMaximum
            if spare > 0 { widths[last] += spare }
        }
        return widths
    }
}
