import Foundation

// Sorting and grouping a list of pull requests by an arrangement, as pure functions: the main
// window calls `arranged(_:context:)` with the chosen list's arrangement, and the view editor
// can call it with one not yet saved, to show a change as it is made (decided.md, "The view
// editor is to be built as drawn on Figma row E.8").

/// What sorting and grouping need: the filter's context, for who "me" is and each pull
/// request's status, and the shorthands, so a group is named and put in name order as its
/// heading shows it.
public struct ListArrangementContext {
    public var filter: FilterContext
    public var shorthands: Shorthands

    public init(filter: FilterContext, shorthands: Shorthands = .none) {
        self.filter = filter
        self.shorthands = shorthands
    }

    public var viewer: Viewer { filter.viewer }
}

/// One group of a grouped list: its heading and its pull requests, in the list's sort.
public struct PullRequestGroup: Sendable, Hashable, Identifiable {
    /// Stable across syncs and across lists: `repository:acme/api`, `author:ada-park`,
    /// `status:ready`. What a person opened or closed is remembered by it.
    public var id: String
    /// The heading's name: the repository or person as labels draw them, or the status's name.
    /// The signed-in person's group is "You", as their rows say "you".
    public var title: String
    public var pullRequests: [PullRequest]

    public init(id: String, title: String, pullRequests: [PullRequest]) {
        self.id = id
        self.title = title
        self.pullRequests = pullRequests
    }

    /// "acme/api, 7 pull requests", for the heading's accessibility label.
    public var accessibilityLabel: String { "\(title), \(ListAndDetailsHeader.count(pullRequests.count))" }
}

/// A list's pull requests as the window shows them: in order, and in groups when grouped.
public struct ArrangedPullRequests: Sendable, Hashable {
    /// Every pull request in the order it shows, group after group when grouped.
    public var pullRequests: [PullRequest]
    /// The groups, in their order. Nil when the list is not grouped.
    public var groups: [PullRequestGroup]?

    /// How many pull requests, which is what the header counts, never the groups.
    public var count: Int { pullRequests.count }

    /// The group a pull request is in, or nil when not grouped or not in the list.
    public func group(containing id: PullRequest.ID) -> PullRequestGroup? {
        groups?.first { $0.pullRequests.contains { $0.id == id } }
    }
}

extension ListArrangement {
    /// The pull requests sorted by the sort levels, then grouped. A list with no sort levels and
    /// no grouping comes out in today's order, most recently updated first.
    public func arranged(_ pullRequests: [PullRequest], context: ListArrangementContext) -> ArrangedPullRequests {
        let sorted = sorted(pullRequests, context: context.filter)
        guard grouping.isGrouped else { return ArrangedPullRequests(pullRequests: sorted, groups: nil) }
        let groups = grouped(sorted, context: context)
        return ArrangedPullRequests(pullRequests: groups.flatMap(\.pullRequests), groups: groups)
    }

    /// Sorted by each level in turn, then by the fixed fallback: the most recently updated first,
    /// then by repository and number, which no two pull requests share. So the order is total,
    /// and a list never shuffles between syncs.
    public func sorted(_ pullRequests: [PullRequest], context: FilterContext) -> [PullRequest] {
        // Statuses are worked out once each, not on every comparison.
        let statusRank: [PullRequest.ID: Int] = sortLevels.contains { $0.by == .status }
            ? Dictionary(pullRequests.map { ($0.id, Self.rank(context.status($0).badge)) }, uniquingKeysWith: { first, _ in first })
            : [:]
        return pullRequests.sorted { lhs, rhs in
            for level in sortLevels {
                let order = Self.compare(lhs, rhs, by: level.by, statusRank: statusRank)
                guard order != .orderedSame else { continue }
                return level.direction == .descending ? order == .orderedDescending : order == .orderedAscending
            }
            return Self.fallback(lhs, rhs)
        }
    }

    /// The order every list has after its levels, and the whole order of a list with none: the
    /// most recently updated first, then by repository and number. It is the index's own order
    /// (`InMemoryPullRequestIndex`).
    public static func fallback(_ lhs: PullRequest, _ rhs: PullRequest) -> Bool {
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
        return lhs.reference < rhs.reference
    }

    /// Where a status stands in the precedence, 0 the most urgent.
    static func rank(_ badge: StatusSentence.Badge) -> Int {
        StatusSentence.Badge.allCases.firstIndex(of: badge) ?? StatusSentence.Badge.allCases.count
    }

    /// How two pull requests compare by one key, with "descending" meaning the left one is
    /// newer, larger or more urgent.
    static func compare(_ lhs: PullRequest, _ rhs: PullRequest, by key: ListSortKey, statusRank: [PullRequest.ID: Int]) -> ComparisonResult {
        func order<T: Comparable>(_ left: T, _ right: T) -> ComparisonResult {
            left == right ? .orderedSame : (left > right ? .orderedDescending : .orderedAscending)
        }
        switch key {
        case .updated: return order(lhs.updatedAt, rhs.updatedAt)
        case .created: return order(lhs.createdAt, rhs.createdAt)
        case .size: return order(lhs.additions + lhs.deletions, rhs.additions + rhs.deletions)
        case .status:
            // A lower rank is more urgent, so it counts as the larger.
            return order(statusRank[rhs.id] ?? 0, statusRank[lhs.id] ?? 0)
        }
    }

    /// The sorted pull requests in groups, each keeping the sort, the groups in their order.
    func grouped(_ sorted: [PullRequest], context: ListArrangementContext) -> [PullRequestGroup] {
        struct Key: Hashable {
            var id: String
            var title: String
            /// For name order: the signed-in person first, then the title.
            var isViewer: Bool
            /// For status order.
            var rank: Int
        }
        func key(_ pr: PullRequest) -> Key {
            switch grouping.by {
            case .none, .repository:
                return Key(id: "repository:\(pr.repository.fullName.lowercased())",
                           title: context.shorthands.name(for: pr.repository).text, isViewer: false, rank: 0)
            case .author:
                let isViewer = context.viewer.isViewer(pr.author)
                return Key(id: "author:\(pr.author.login.lowercased())",
                           title: isViewer ? "You" : context.shorthands.name(for: pr.author).text, isViewer: isViewer, rank: 0)
            case .status:
                let badge = context.filter.status(pr).badge
                return Key(id: "status:\(badge.rawValue)", title: badge.name, isViewer: false, rank: Self.rank(badge))
            }
        }
        var order: [Key] = []
        var members: [Key: [PullRequest]] = [:]
        for pr in sorted {
            let found = key(pr)
            if members[found] == nil { order.append(found) }
            members[found, default: []].append(pr)
        }
        func byName(_ lhs: Key, _ rhs: Key) -> Bool {
            if lhs.isViewer != rhs.isViewer { return lhs.isViewer }
            let compared = lhs.title.localizedStandardCompare(rhs.title)
            if compared != .orderedSame { return compared == .orderedAscending }
            return lhs.id < rhs.id
        }
        let keys: [Key] = switch grouping.order {
        case .name: order.sorted(by: byName)
        case .count: order.sorted { lhs, rhs in
            let left = members[lhs]?.count ?? 0, right = members[rhs]?.count ?? 0
            return left != right ? left > right : byName(lhs, rhs)
        }
        case .status: order.sorted { $0.rank != $1.rank ? $0.rank < $1.rank : byName($0, $1) }
        }
        return keys.map { PullRequestGroup(id: $0.id, title: $0.title, pullRequests: members[$0] ?? []) }
    }

    /// What a row's second line leaves out because the group's heading says it.
    public var rowOmits: ListAndDetailsRow.Omitted {
        switch grouping.by {
        case .repository: .repository
        case .author: .author
        case .none, .status: .nothing
        }
    }
}

// MARK: - Which groups are open

/// Which groups of the main window's list are open, while the app runs. Each group starts as its
/// list says (`ListGrouping.startsOpen`), and a person's click on a heading is remembered by the
/// list and the group, so it holds when the list is chosen again or a sync moves pull requests
/// between groups. It is not saved.
public struct ListGroupDisclosure: Sendable, Hashable {
    /// What a person chose, by list id and group id. A group not here is as its list starts.
    private var chosen: [String: Bool] = [:]

    public init() {}

    private static func key(_ listID: String, _ groupID: String) -> String { "\(listID)\u{1F}\(groupID)" }

    public func isOpen(_ groupID: String, in listID: String, grouping: ListGrouping) -> Bool {
        chosen[Self.key(listID, groupID)] ?? grouping.startsOpen
    }

    /// Opens or closes one group, as a click on its heading does.
    public mutating func set(_ open: Bool, _ groupID: String, in listID: String) {
        chosen[Self.key(listID, groupID)] = open
    }

    public mutating func toggle(_ groupID: String, in listID: String, grouping: ListGrouping) {
        set(!isOpen(groupID, in: listID, grouping: grouping), groupID, in: listID)
    }

    /// Opens the group that holds the selected pull request when the list shows it closed only
    /// because the list starts its groups closed. A group the person closed themselves stays
    /// closed: the selection and its details stay as they are, and the row shows again when the
    /// group is opened. Returns whether it opened one.
    @discardableResult
    public mutating func revealSelection(_ selected: PullRequest.ID?, in arranged: ArrangedPullRequests,
                                         listID: String, grouping: ListGrouping) -> Bool {
        guard let selected, let group = arranged.group(containing: selected),
              chosen[Self.key(listID, group.id)] == nil, !grouping.startsOpen else { return false }
        set(true, group.id, in: listID)
        return true
    }
}
