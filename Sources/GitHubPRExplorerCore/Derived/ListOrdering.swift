import Foundation

/// How a view orders the list's rows beyond the usual order: starred things on top, and the
/// order title rows were dragged into. Both belong to the chosen filter's view
/// (`SavedFilterView`); the stars are global, from `stars.json`.
///
/// With Starred on Top off and no order, the list is ordered exactly as it is without this.
public struct ListOrdering: Sendable, Hashable {
    /// Starred repositories come first inside each organization, or, when the list is not
    /// grouped by repository, pull requests from starred repositories come first inside each
    /// group and first in a flat list. An organization never rises for holding a starred
    /// repository: only the starred thing itself moves.
    public var starredOnTop: Bool
    public var stars: Stars
    /// For each kind of group, the keys in the order the person gave them (see
    /// `ListGroup.orderKey`). One list per kind, not per parent, so a repository order applies
    /// wherever repository rows appear. Matched ignoring case.
    public var groupOrder: [ListGrouping.Property: [String]]

    public init(starredOnTop: Bool = false, stars: Stars = .none, groupOrder: [ListGrouping.Property: [String]] = [:]) {
        self.starredOnTop = starredOnTop
        self.stars = stars
        self.groupOrder = groupOrder
    }

    /// The view's Starred on Top and order, with the stars. A kind of group the list does not
    /// know is left out.
    public init(view: SavedFilterView, stars: Stars) {
        var order: [ListGrouping.Property: [String]] = [:]
        for (kind, keys) in view.groupOrder {
            if let property = ListGrouping.Property(rawValue: kind) { order[property] = keys }
        }
        self.init(starredOnTop: view.starredOnTop, stars: stars, groupOrder: order)
    }

    /// The usual order, untouched.
    public static let standard = ListOrdering()

    /// Whether title rows of this kind are split into two bands, starred and the rest. Only
    /// repositories can be starred today.
    public func bandsGroups(by property: ListGrouping.Property) -> Bool {
        starredOnTop && property == .repository
    }

    /// Whether pull requests are split into bands inside their groups: only when no level of
    /// the grouping is the repository, since then the repositories' own rows move instead.
    public func bandsPullRequests(in grouping: ListGrouping) -> Bool {
        starredOnTop && !grouping.levels.contains(.repository)
    }

    public func isStarred(_ pr: PullRequest) -> Bool { stars.isStarred(pr.repository) }

    /// Keys in the order's order first, then the rest as they came. Stable.
    func arranged<Item>(_ items: [Item], by property: ListGrouping.Property, key: (Item) -> String) -> [Item] {
        guard let order = groupOrder[property], !order.isEmpty else { return items }
        var rank: [String: Int] = [:]
        for (position, value) in order.enumerated() where rank[value.lowercased()] == nil {
            rank[value.lowercased()] = position
        }
        let ranked = items.enumerated().map { (rank: rank[key($0.element).lowercased()] ?? Int.max, index: $0.offset, item: $0.element) }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.item)
    }

    /// The starred items first, each band keeping its order.
    static func starredFirst<Item>(_ items: [Item], isStarred: (Item) -> Bool) -> [Item] {
        items.filter(isStarred) + items.filter { !isStarred($0) }
    }

    // MARK: Moving

    /// Where a dragged key lands: just before or just after another key.
    public enum Placement: Sendable, Hashable {
        case before(String)
        case after(String)
    }

    /// The order of one kind after moving `key` to `placement`. `siblingsInOrder` are the keys
    /// of the dragged row and its siblings in the order the view gives them without bands,
    /// so siblings the order does not mention yet are written into it as they stand, after the
    /// ones it does. Only this kind's list changes.
    public static func moving(_ key: String, to placement: Placement, in order: [String],
                              siblingsInOrder: [String]) -> [String] {
        var result = order
        var present = Set(order.map { $0.lowercased() })
        for sibling in siblingsInOrder where !present.contains(sibling.lowercased()) {
            result.append(sibling)
            present.insert(sibling.lowercased())
        }
        result.removeAll { $0.lowercased() == key.lowercased() }
        switch placement {
        case .before(let other):
            let index = result.firstIndex { $0.lowercased() == other.lowercased() } ?? result.count
            result.insert(key, at: index)
        case .after(let other):
            let index = result.firstIndex { $0.lowercased() == other.lowercased() }.map { $0 + 1 } ?? result.count
            result.insert(key, at: index)
        }
        return result
    }
}

extension ListGrouping.Property {
    /// "Organizations", "Repositories", for messages.
    public var pluralName: String {
        switch self {
        case .organization: "Organizations"
        case .repository: "Repositories"
        case .author: "Authors"
        case .status: "Statuses"
        case .reviewState: "Review States"
        }
    }
}
