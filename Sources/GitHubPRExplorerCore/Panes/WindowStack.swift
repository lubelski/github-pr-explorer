import Foundation

// The main window as a chain of selections, with no window: what each pane is (`WindowPane`),
// the chain (`WindowNavigation`), and the favorites' order (`Favorites`).
//
// The base is a navigation list: the built-in collections, then the favorites below them. Selecting a
// row shows its list, selecting a row of that list shows the next thing, and so on. Releasing a
// selection closes what it showed and everything after it.

/// One pane of the window, above the navigation list. Its id is a path entry, such as
/// `filter:needs-my-review`.
public enum WindowPane: Sendable, Hashable {
    /// A list of things: saved filters, repositories or people.
    case collection(WindowCollection)
    /// The pull requests a saved filter holds. Everything's id is `everything`, which is All
    /// Pull Requests.
    case savedFilter(id: String)
    /// One repository's open pull requests.
    case repository(fullName: String)
    /// One author's open pull requests.
    case author(login: String)
    /// A pull request, selected in a list: its details.
    case pullRequest(id: String)

    /// Reads a path entry, such as `filter:needs-my-review`. Nil for anything else, among them
    /// the overviews the window before this one had (`overview:list`, `group:…`) and Settings'
    /// panes from when Settings was part of the window (`settings:sections`,
    /// `settingsSection:…`), so a chain remembered with one ends just before it.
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

    /// True for a saved filter's list.
    public var isSavedFilter: Bool {
        if case .savedFilter = self { true } else { false }
    }
}

/// The built-in lists of things, at the top of the navigation list.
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

    public var id: String {
        switch self {
        case .favorite(let star): "favorite:\(star.id)"
        case .allPullRequests: "allPullRequests"
        case .collection(let collection): "collection:\(collection.rawValue)"
        }
    }

    /// Every row of the navigation list, in the order it shows them and the arrow keys move
    /// through them: the fixed rows first, then the favorites. With nothing starred there are
    /// only the fixed rows, and no Favorites heading.
    public static func rows(favorites: [Star]) -> [NavigationRow] {
        collections + favorites.map(NavigationRow.favorite)
    }

    /// The fixed rows, in the order the list shows them. There is no Home row and no footer.
    /// Settings is not among them: it opens over the window, from the title bar's menu and
    /// Command-comma.
    public static let collections: [NavigationRow] = [
        .allPullRequests, .collection(.savedFilters), .collection(.repositories), .collection(.people),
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

/// The window's chain of selections, each made visible as a pane.
///
/// `entries[0]` is what the navigation list has selected, and the pane it opens; `entries[1]`
/// is what that pane has selected, and so on. So a pane cannot exist without the selection
/// behind it, and a selection cannot exist without its pane: they are the same entry. Clearing
/// a selection (`release`) closes its pane and every pane above it.
///
/// It is window state, remembered across launches in `UserDefaults`.
public struct WindowNavigation: Sendable, Hashable, Codable {
    /// The selections, oldest first: each one the pane it opens.
    public private(set) var entries: [String]

    public init(entries: [String] = []) {
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey { case entries }

    /// How many panes are open over the navigation list.
    public var depth: Int { entries.count }

    /// The entry at a depth: nil for the base (0) and for a depth not open.
    private func entry(at depth: Int) -> String? {
        guard depth >= 1, depth <= entries.count else { return nil }
        return entries[depth - 1]
    }

    /// The pane at a depth: nil for the base (0) and for a depth not open.
    public func pane(at depth: Int) -> WindowPane? {
        entry(at: depth).flatMap(WindowPane.init(entry:))
    }

    /// What the pane at a depth has selected: the entry of the pane over it, or nil.
    public func selection(at depth: Int) -> String? {
        entry(at: depth + 1)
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

    /// The pull request selected, if any: the first in the chain.
    public var openPullRequestID: String? {
        for depth in stride(from: 1, through: depth, by: 1) {
            if case .pullRequest(let id)? = pane(at: depth) { return id }
        }
        return nil
    }

    /// The longest start of the chain whose panes all still exist, for a launch after a saved
    /// filter was deleted. `exists` is given each pane and its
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

    /// What the window opens on from what it remembered. A chain the window no longer has
    /// any of, such as Settings, which was once panes of the window and now opens over it,
    /// opens on All Pull Requests, as a first launch does, instead of on an empty window. Nil
    /// when nothing was remembered, or it cannot be read.
    public static func remembered(_ storedValue: String?) -> WindowNavigation? {
        guard let stored = storedValue.flatMap(WindowNavigation.init(storedValue:)) else { return nil }
        if let first = stored.entries.first, WindowPane(entry: first) == nil {
            return WindowNavigation(entries: [WindowPane.savedFilter(id: SavedFilter.everythingID).entry])
        }
        return stored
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

/// The favorites below the fixed rows of the navigation list: what is starred, in the order of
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
