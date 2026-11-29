import CoreGraphics
import Foundation

// The window as one stack of panes (Figma row 21), judged against
// `planning/window-principles.md`. The `paneStackWindow` experiment decides only how the stack
// is laid out (`WindowStackRule`).
//
// The base is a navigation list: favorites on top, then the built-in collections. Selecting a
// row slides its list in as a pane, selecting a row of that list slides the next one in, and a
// pull request's page slides in over its list. The page's own panes, a file's diff and a
// review thread, go on top of it. Every pane above the base is a selection made visible: it is
// there because a row is selected in the pane below it, and releasing that selection closes it.
//
// This file holds the parts that need no window: what each pane is (`WindowPane`), the chain
// of selections (`WindowNavigation`), the favorites' order (`Favorites`), and which motion a
// change of the stack takes (`WindowStackMotion`). How wide each pane is and how much of it
// shows is `WindowStackLayout`, in its own file.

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
    /// The overview of the whole list under it, opened by that list's first row, "Overview".
    /// See `WindowNavigation.listsOfferOverviewRow`.
    case listOverview
    /// A title row's overview, opened by selecting the title row. The id is the row's
    /// `ListGroup.id`, such as `repository:acme/api`.
    case groupOverview(id: String)
    /// Settings: the list of its sections, in the order the Settings window has them. Opened by
    /// the navigation list's Settings row.
    case settings
    /// One section of Settings, the pane over that list. The id is the section's name, such as
    /// `general` or `layouts`; the app knows which names there are.
    case settingsSection(id: String)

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
        case "overview":
            guard value == "list" else { return nil }
            self = .listOverview
        case "group": self = .groupOverview(id: value)
        case "settings":
            guard value == "sections" else { return nil }
            self = .settings
        case "settingsSection": self = .settingsSection(id: value)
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
        case .listOverview: "overview:list"
        case .groupOverview(let id): "group:\(id)"
        case .settings: "settings:sections"
        case .settingsSection(let id): "settingsSection:\(id)"
        }
    }

    /// True for a list of pull requests, whose rows open pages.
    public var isPullRequestList: Bool {
        switch self {
        case .savedFilter, .repository, .author: true
        case .collection, .pullRequest, .listOverview, .groupOverview, .settings, .settingsSection: false
        }
    }

    /// True for a saved filter's list.
    public var isSavedFilter: Bool {
        if case .savedFilter = self { true } else { false }
    }

    /// True for a list of rows, which has a width of its own that the person sets.
    public var isList: Bool { kind.isList }

    /// What kind of pane it is, for its widths. The page's kind changes with the tab it shows,
    /// which the window knows, so a page is `.page` here.
    public var kind: WindowStackLayout.Kind {
        switch self {
        case .collection: .collectionList
        case .savedFilter, .repository, .author: .pullRequestList
        case .pullRequest: .page
        case .listOverview, .groupOverview: .overview
        case .settings: .settingsList
        case .settingsSection: .settingsSection
        }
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
    /// Settings, as a list of its sections. Selecting it opens that list as a pane, as any
    /// other row does; Command-comma selects it too.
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

    /// The pane selecting the row opens.
    public var pane: WindowPane {
        switch self {
        case .favorite(let star):
            switch star.kind {
            case .savedFilter: .savedFilter(id: star.target)
            case .repository: .repository(fullName: star.target)
            }
        case .allPullRequests: .savedFilter(id: SavedFilter.everythingID)
        case .collection(let collection): .collection(collection)
        case .settings: .settings
        }
    }

    /// The row of `rows` whose pane is open over the navigation list. Two rows can open the
    /// same pane, such as a starred Everything and All Pull Requests; the first drawn is the
    /// one marked.
    public static func selected(in rows: [NavigationRow], navigation: WindowNavigation) -> NavigationRow? {
        guard let entry = navigation.selection(at: 0) else { return nil }
        return rows.first { $0.pane.entry == entry }
    }
}

/// The window's stack: the chain of selections, each made visible as a pane.
///
/// `entries[0]` is what the navigation list has selected, and the pane it opens; `entries[1]`
/// is what that pane has selected, and so on. So a pane cannot exist without the selection
/// behind it, and a selection cannot exist without its pane: they are the same entry. Clearing
/// a selection (`release`) closes its pane and every pane above it.
///
/// The page's own panes, a file's diff and a thread, are the same kind of chain over the page,
/// kept in `AppModel.panePath` because they belong to the open pull request.
///
/// It is window state, remembered across launches in `UserDefaults`.
public struct WindowNavigation: Sendable, Hashable, Codable {
    /// The selections, oldest first: each one the pane it opens.
    public private(set) var entries: [String]

    /// Whether a list of pull requests starts with an "Overview" row that opens the whole
    /// list's overview as a pane. The owner said "maybe" to it (2026-11-28), so it is one
    /// switch: false takes the row out of every list, and nothing else needs to change.
    public static let listsOfferOverviewRow = true

    public init(entries: [String] = []) {
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey { case entries }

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

    /// What the pane at a depth has selected: the entry of the pane over it, or nil.
    public func selection(at depth: Int) -> String? {
        path.entry(at: depth + 1)
    }

    /// Selects a row of the pane at a depth: its pane opens over it, replacing the pane a
    /// sibling had opened there, and every pane above that closes.
    public mutating func select(_ pane: WindowPane, at depth: Int) {
        entries = Array(entries.prefix(max(0, depth))) + [pane.entry]
    }

    /// Clears the selection of the pane at a depth: the pane over it and every pane above
    /// close. A depth at or above the top changes nothing.
    public mutating func release(at depth: Int) {
        if depth < entries.count { entries = Array(entries.prefix(max(0, depth))) }
    }

    /// A click on a row of the pane at a depth: it selects the row, or releases it when it is
    /// the row already selected.
    public mutating func toggle(_ pane: WindowPane, at depth: Int) {
        if selection(at: depth) == pane.entry {
            release(at: depth)
        } else {
            select(pane, at: depth)
        }
    }

    /// Escape: releases the topmost selection. Returns false at the base, so the key that
    /// asked can mean what it meant before.
    @discardableResult
    public mutating func releaseTop() -> Bool {
        guard !entries.isEmpty else { return false }
        entries.removeLast()
        return true
    }

    /// The depth of the open pull request page, if one is open.
    public var pageDepth: Int? {
        guard depth > 0 else { return nil }
        return (1...depth).first { if case .pullRequest = pane(at: $0) { true } else { false } }
    }

    /// The pull request whose page is open, if any.
    public var openPullRequestID: String? {
        guard let depth = pageDepth, case .pullRequest(let id) = pane(at: depth) else { return nil }
        return id
    }

    /// The longest start of the chain whose panes all still exist, for a launch after a saved
    /// filter was deleted or a title row left the tree. `exists` is given each pane and its
    /// depth.
    public func validated(_ exists: (_ pane: WindowPane, _ depth: Int) -> Bool) -> WindowNavigation {
        var kept: [String] = []
        for (offset, entry) in entries.enumerated() {
            guard let pane = WindowPane(entry: entry), exists(pane, offset + 1) else { break }
            kept.append(entry)
        }
        return WindowNavigation(entries: kept)
    }

    // MARK: Remembering

    /// The value kept in `UserDefaults`: JSON with sorted keys. A value written by the first
    /// build, which also kept a cursor per pane, reads as its entries.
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

/// Which motion a change of the stack takes, by the second principle: going deeper or
/// shallower slides a pane in or out, and moving sideways to a sibling swaps it in place.
///
/// A stack here is every pane over the navigation list, oldest first, as path entries: the
/// window's selections, then the page's own panes (a diff, a thread) when a page is open.
public enum WindowStackMotion: Sendable, Hashable {
    /// Nothing opened, closed or swapped.
    case unchanged
    /// One or more panes opened over the old top.
    case deeper
    /// One or more panes closed, and nothing replaced them.
    case shallower
    /// The pane at this level (1 is the pane over the navigation list) was replaced by a
    /// sibling. Panes above it may have closed or opened with it.
    case sibling(level: Int)

    public static func between(_ old: [String], _ new: [String]) -> WindowStackMotion {
        guard old != new else { return .unchanged }
        let shared = zip(old, new).prefix { $0 == $1 }.count
        if shared == old.count { return .deeper }
        if shared == new.count { return .shallower }
        return .sibling(level: shared + 1)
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
