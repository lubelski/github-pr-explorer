import Foundation

/// A row the list can select: a pull request, or a title row of the tree.
public enum ListSelection: Hashable, Sendable, Codable, CustomStringConvertible {
    case pullRequest(PullRequest.ID)
    /// A title row, by `ListGroup.id`.
    case group(String)

    public var pullRequestID: PullRequest.ID? {
        if case .pullRequest(let id) = self { id } else { nil }
    }

    public var groupID: String? {
        if case .group(let id) = self { id } else { nil }
    }

    /// How the selection is remembered: `pull-request:<id>` or `group:<id>`.
    public var storedValue: String {
        switch self {
        case .pullRequest(let id): "pull-request:\(id)"
        case .group(let id): "group:\(id)"
        }
    }

    public init?(storedValue: String) {
        if storedValue.hasPrefix("pull-request:") {
            self = .pullRequest(String(storedValue.dropFirst("pull-request:".count)))
        } else if storedValue.hasPrefix("group:") {
            self = .group(String(storedValue.dropFirst("group:".count)))
        } else {
            return nil
        }
    }

    public var description: String { storedValue }
}

/// A title row of the tree: an organization, a repository, an author, a status or a review
/// state, with what it holds.
public struct ListGroup: Sendable, Identifiable {
    /// Unique in the tree, and the same from one grouping to the next for the same group at
    /// the same place, such as `repository:acme/api` at the top, or
    /// `organization:acme|repository:acme/api` under its organization. A one-level grouping
    /// gives the ids the sectioned list gave, so rows remembered as closed stay closed.
    public var id: String
    public var property: ListGrouping.Property
    /// The name on the row, with the full name it stands for. An organization's, a
    /// repository's or an author's row takes its shorthand when one is set, and the hover shows
    /// the full name. Without a shorthand, a repository under its organization is named
    /// without it: "api".
    public var name: DisplayName
    /// What the row draws.
    public var title: String { name.text }
    /// 0 for the outermost level.
    public var depth: Int
    public var parentID: String?
    /// The title rows inside, at the next level. Empty at the last level.
    public var children: [ListGroup]
    /// Every pull request inside, at any depth, in the order the list draws them.
    public var pullRequests: [PullRequest]

    /// What a dragged order names this group by: an organization's name, a repository's
    /// `owner/name`, an author's login, a status's or a review state's value.
    public var orderKey: String
    /// True for a starred repository. Only repositories can be starred.
    public var isStarred: Bool = false
    /// True when this row is the first of the rest after the starred rows among its
    /// siblings, so the list draws a faint line above it. Only with Starred on Top.
    public var startsAfterStarred: Bool = false

    /// How many pull requests are inside, at any depth.
    public var count: Int { pullRequests.count }
}

/// One row as the list draws it: a title row or a pull request, with how deep it sits.
public struct ListRow: Sendable, Identifiable {
    public enum Content: Sendable {
        case group(ListGroup, isOpen: Bool)
        case pullRequest(PullRequest)
    }

    public var content: Content
    /// How many title rows hold this row. The guide lines of each of them run past it.
    public var depth: Int
    /// What the title rows above it already say, so a pull request row need not repeat it:
    /// inside a repository a row reads "#4715 · you".
    public var namedByAncestors: Set<ListGrouping.Property>
    /// True when the row is the first after the starred rows among its siblings, so a faint
    /// line is drawn above it. Only with Starred on Top.
    public var startsAfterStarred: Bool = false

    public var id: ListSelection {
        switch content {
        case .group(let group, _): .group(group.id)
        case .pullRequest(let pr): .pullRequest(pr.id)
        }
    }
}

/// The pull request list as a tree of title rows, built from a grouping. With no grouping it
/// has no title rows and the list is flat.
///
/// Which title rows are closed is a set of group ids kept by the caller. An id with no title
/// row in this tree does nothing, so one set serves every grouping.
public struct ListTree: Sendable {
    public let grouping: ListGrouping
    /// Starred on Top and the dragged order the tree was built with.
    public let ordering: ListOrdering
    /// The outermost title rows. Empty with no grouping.
    public let groups: [ListGroup]
    /// Every pull request, in the order the list draws them with every row open.
    public let ordered: [PullRequest]

    private let groupsByID: [String: ListGroup]
    /// For each pull request, the ids of the title rows that hold it, outermost first.
    private let pathByPullRequest: [PullRequest.ID: [String]]
    /// For each parent (`""` for the top), its title rows' order keys in the order the view
    /// gives them before starred rows are put first. A drag writes from this.
    private let unbandedKeys: [String: [String]]
    /// The first pull request after the starred ones, in each leaf group and in a flat list.
    private let firstAfterStarred: Set<PullRequest.ID>

    /// `status` is each pull request's status sentence, which the caller usually has already.
    /// Groups follow the filter menu's order for the same values, and rows keep their order
    /// inside a group. A group with no pull requests is never made. An organization's, a
    /// repository's or an author's title row is named by its shorthand when `shorthands` sets
    /// one, and is still ordered by the full name.
    ///
    /// `ordering` puts starred things on top and follows a dragged order. Its standard value
    /// changes nothing.
    public init(grouping: ListGrouping, pullRequests: [PullRequest], viewer: Viewer,
                status: (PullRequest) -> StatusSentence, shorthands: Shorthands = .none,
                ordering: ListOrdering = .standard) {
        self.grouping = grouping
        self.ordering = ordering
        var unbanded: [String: [String]] = [:]
        var afterStarred: Set<PullRequest.ID> = []
        let groups = Self.build(pullRequests, levels: grouping.levels[...], depth: 0, parent: nil,
                                named: [], viewer: viewer, status: status, shorthands: shorthands,
                                ordering: ordering, bandsPullRequests: ordering.bandsPullRequests(in: grouping),
                                unbanded: &unbanded, afterStarred: &afterStarred)
        self.groups = groups
        self.unbandedKeys = unbanded
        var byID: [String: ListGroup] = [:]
        var paths: [PullRequest.ID: [String]] = [:]
        var ordered: [PullRequest] = []
        func walk(_ group: ListGroup, path: [String]) {
            byID[group.id] = group
            let path = path + [group.id]
            if group.children.isEmpty {
                for pr in group.pullRequests { paths[pr.id] = path }
                ordered += group.pullRequests
            } else {
                for child in group.children { walk(child, path: path) }
            }
        }
        for group in groups { walk(group, path: []) }
        self.groupsByID = byID
        self.pathByPullRequest = paths
        if grouping.isNone {
            if ordering.bandsPullRequests(in: grouping) {
                let banded = ListOrdering.starredFirst(pullRequests, isStarred: ordering.isStarred)
                if let first = Self.firstAfterStarred(banded, isStarred: ordering.isStarred) { afterStarred.insert(first.id) }
                self.ordered = banded
            } else {
                self.ordered = pullRequests
            }
        } else {
            self.ordered = ordered
        }
        self.firstAfterStarred = afterStarred
    }

    /// The first unstarred item after at least one starred one, or nil.
    private static func firstAfterStarred<Item>(_ items: [Item], isStarred: (Item) -> Bool) -> Item? {
        guard let first = items.first, isStarred(first) else { return nil }
        return items.first { !isStarred($0) }
    }

    /// Every title row, outermost first and in screen order.
    public var allGroups: [ListGroup] {
        func flatten(_ groups: [ListGroup]) -> [ListGroup] { groups.flatMap { [$0] + flatten($0.children) } }
        return flatten(groups)
    }

    public func group(id: String) -> ListGroup? { groupsByID[id] }

    /// Whether the row is in this tree.
    public func contains(_ selection: ListSelection) -> Bool {
        switch selection {
        case .group(let id): groupsByID[id] != nil
        case .pullRequest(let id): grouping.isNone ? ordered.contains { $0.id == id } : pathByPullRequest[id] != nil
        }
    }

    /// The ids of the title rows that hold the row, outermost first.
    public func ancestorIDs(of selection: ListSelection) -> [String] {
        switch selection {
        case .pullRequest(let id):
            return pathByPullRequest[id] ?? []
        case .group(let id):
            var ids: [String] = []
            var parent = groupsByID[id]?.parentID
            while let current = parent {
                ids.insert(current, at: 0)
                parent = groupsByID[current]?.parentID
            }
            return ids
        }
    }

    /// The title row that directly holds the row, if any.
    public func parent(of selection: ListSelection) -> ListSelection? {
        ancestorIDs(of: selection).last.map(ListSelection.group)
    }

    // MARK: Rows

    /// The rows on screen when the title rows in `closed` are closed, in order.
    public func rows(closed: Set<String>) -> [ListRow] {
        guard !grouping.isNone else {
            return ordered.map {
                ListRow(content: .pullRequest($0), depth: 0, namedByAncestors: [],
                        startsAfterStarred: firstAfterStarred.contains($0.id))
            }
        }
        var rows: [ListRow] = []
        func add(_ group: ListGroup, named: Set<ListGrouping.Property>) {
            let isOpen = !closed.contains(group.id)
            rows.append(ListRow(content: .group(group, isOpen: isOpen), depth: group.depth, namedByAncestors: named,
                                startsAfterStarred: group.startsAfterStarred))
            guard isOpen else { return }
            let named = named.union([group.property])
            if group.children.isEmpty {
                for pr in group.pullRequests {
                    rows.append(ListRow(content: .pullRequest(pr), depth: group.depth + 1, namedByAncestors: named,
                                        startsAfterStarred: firstAfterStarred.contains(pr.id)))
                }
            } else {
                for child in group.children { add(child, named: named) }
            }
        }
        for group in groups { add(group, named: []) }
        return rows
    }

    /// The pull requests on screen, in order, when the title rows in `closed` are closed.
    public func visiblePullRequests(closed: Set<String>) -> [PullRequest] {
        rows(closed: closed).compactMap { row in
            if case .pullRequest(let pr) = row.content { pr } else { nil }
        }
    }

    /// Whether the row shows, that is whether every title row holding it is open.
    public func isVisible(_ selection: ListSelection, closed: Set<String>) -> Bool {
        contains(selection) && ancestorIDs(of: selection).allSatisfy { !closed.contains($0) }
    }

    /// The row itself when it shows, otherwise the outermost closed title row holding it,
    /// which is the row on screen that hides it. Nil when the row is not in the tree.
    public func nearestVisible(_ selection: ListSelection, closed: Set<String>) -> ListSelection? {
        guard contains(selection) else { return nil }
        if let hiding = ancestorIDs(of: selection).first(where: closed.contains) { return .group(hiding) }
        return selection
    }

    // MARK: Opening and closing

    /// Closes the title row when it is open and opens it when it is closed.
    public static func toggle(_ id: String, in closed: inout Set<String>) {
        if closed.contains(id) { closed.remove(id) } else { closed.insert(id) }
    }

    /// Option-click on a triangle, as in Finder: every title row at the clicked one's level
    /// closes when the clicked one was open, otherwise they all open. Ids of rows not in this
    /// tree are left as they are.
    public func toggleLevel(from id: String, in closed: inout Set<String>) {
        guard let depth = groupsByID[id]?.depth else { return }
        let level = Set(allGroups.filter { $0.depth == depth }.map(\.id))
        if closed.contains(id) { closed.subtract(level) } else { closed.formUnion(level) }
    }

    /// Collapse All and Expand All: closes or opens every title row in the tree.
    public func setAll(closed close: Bool, in closed: inout Set<String>) {
        let ids = Set(groupsByID.keys)
        if close { closed.formUnion(ids) } else { closed.subtract(ids) }
    }

    /// Whether Collapse All would change anything: some title row is open.
    public func canCloseAll(closed: Set<String>) -> Bool {
        groupsByID.keys.contains { !closed.contains($0) }
    }

    /// Whether Expand All would change anything: some title row is closed.
    public func canOpenAll(closed: Set<String>) -> Bool {
        groupsByID.keys.contains { closed.contains($0) }
    }

    // MARK: Dragging title rows

    /// The title rows a row can be dragged among: those with the same parent, in screen order.
    public func siblings(of id: String) -> [ListGroup] {
        guard let group = groupsByID[id] else { return [] }
        return group.parentID.flatMap { groupsByID[$0]?.children } ?? groups
    }

    /// Where a title row dropped at `destination` lands, or nil when that is no move or is not
    /// allowed. `destination` counts among its siblings in screen order, before the move, from
    /// 0 (before the first) to their count (after the last), as SwiftUI's `onMove` does. With
    /// Starred on Top, a row stays in its band: starred rows among starred ones, the rest
    /// among the rest.
    public func placement(moving id: String, to destination: Int) -> ListOrdering.Placement? {
        let siblings = siblings(of: id)
        guard let from = siblings.firstIndex(where: { $0.id == id }), (0...siblings.count).contains(destination),
              destination != from, destination != from + 1 else { return nil }
        let moving = siblings[from]
        var rest = siblings
        rest.remove(at: from)
        let insert = destination > from ? destination - 1 : destination
        let bands = ordering.bandsGroups(by: moving.property)
        func sameBand(_ other: ListGroup) -> Bool { !bands || other.isStarred == moving.isStarred }
        if insert < rest.count, sameBand(rest[insert]) { return .before(rest[insert].orderKey) }
        // At the end of a band the next row is in the other band, or there is none.
        if insert > 0, sameBand(rest[insert - 1]) { return .after(rest[insert - 1].orderKey) }
        return nil
    }

    /// Whether a title row can be dropped at `destination`. See `placement(moving:to:)`.
    public func canMove(_ id: String, to destination: Int) -> Bool {
        placement(moving: id, to: destination) != nil
    }

    /// The order of the dragged row's kind after dropping it at `destination`, to be written
    /// to the filter's view, or nil when that is no move or not allowed. Only this kind's
    /// list changes, and it may name groups under other parents too.
    public func groupOrder(afterMoving id: String, to destination: Int) -> (property: ListGrouping.Property, order: [String])? {
        guard let group = groupsByID[id], let placement = placement(moving: id, to: destination) else { return nil }
        let order = ListOrdering.moving(group.orderKey, to: placement, in: ordering.groupOrder[group.property] ?? [],
                                        siblingsInOrder: unbandedKeys[group.parentID ?? ""] ?? [])
        return (group.property, order)
    }

    /// Where the landing line is drawn for a drop at `destination`: along the top of a
    /// sibling's title row, or, after the last sibling, along the bottom of the last row on
    /// screen that the last sibling holds. Nil when the drop is not allowed.
    public func landingLine(moving id: String, to destination: Int, closed: Set<String>) -> (row: ListSelection, below: Bool)? {
        guard canMove(id, to: destination) else { return nil }
        let siblings = siblings(of: id)
        if destination < siblings.count { return (.group(siblings[destination].id), false) }
        guard let last = siblings.last else { return nil }
        let rows = rows(closed: closed)
        guard var index = rows.firstIndex(where: { $0.id == .group(last.id) }) else { return nil }
        while index + 1 < rows.count, rows[index + 1].depth > last.depth { index += 1 }
        return (rows[index].id, true)
    }

    // MARK: Building

    private static func build(_ pullRequests: [PullRequest], levels: ArraySlice<ListGrouping.Property>, depth: Int,
                              parent: String?, named: Set<ListGrouping.Property>, viewer: Viewer,
                              status: (PullRequest) -> StatusSentence, shorthands: Shorthands,
                              ordering: ListOrdering, bandsPullRequests: Bool,
                              unbanded: inout [String: [String]], afterStarred: inout Set<PullRequest.ID>) -> [ListGroup] {
        guard let property = levels.first, !pullRequests.isEmpty else { return [] }
        let usual = buckets(pullRequests, by: property, named: named, viewer: viewer, status: status, shorthands: shorthands)
        var arranged = ordering.arranged(usual, by: property, key: \.orderKey)
        unbanded[parent ?? ""] = arranged.map(\.orderKey)
        let bands = ordering.bandsGroups(by: property)
        func starred(_ bucket: Bucket) -> Bool {
            property == .repository && bucket.rows.first.map(ordering.isStarred) == true
        }
        if bands { arranged = ListOrdering.starredFirst(arranged, isStarred: starred) }
        let firstAfter = bands ? firstAfterStarred(arranged, isStarred: starred)?.key : nil
        return arranged.map { bucket in
            let id = parent.map { "\($0)|\(bucket.key)" } ?? bucket.key
            let children = build(bucket.rows, levels: levels.dropFirst(), depth: depth + 1, parent: id,
                                 named: named.union([property]), viewer: viewer, status: status,
                                 shorthands: shorthands, ordering: ordering, bandsPullRequests: bandsPullRequests,
                                 unbanded: &unbanded, afterStarred: &afterStarred)
            var rows = bucket.rows
            if children.isEmpty, bandsPullRequests {
                rows = ListOrdering.starredFirst(rows, isStarred: ordering.isStarred)
                if let first = firstAfterStarred(rows, isStarred: ordering.isStarred) { afterStarred.insert(first.id) }
            }
            return ListGroup(id: id, property: property, name: bucket.name, depth: depth, parentID: parent,
                             children: children,
                             pullRequests: children.isEmpty ? rows : children.flatMap(\.pullRequests),
                             orderKey: bucket.orderKey, isStarred: starred(bucket),
                             startsAfterStarred: bucket.key == firstAfter)
        }
    }

    private struct Bucket {
        var key: String
        var name: DisplayName
        var rows: [PullRequest]
        /// See `ListGroup.orderKey`.
        var orderKey: String
    }

    /// The pull requests split by one property, in the filter menu's order for its values.
    private static func buckets(_ pullRequests: [PullRequest], by property: ListGrouping.Property,
                                named: Set<ListGrouping.Property>, viewer: Viewer,
                                status: (PullRequest) -> StatusSentence, shorthands: Shorthands) -> [Bucket] {
        switch property {
        case .organization:
            return grouped(pullRequests, key: \.repository.owner,
                           order: { $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }) {
                Bucket(key: "organization:\($0)", name: shorthands.name(forOrganization: $0), rows: $1, orderKey: $0)
            }
        case .repository:
            let short = named.contains(.organization)
            return grouped(pullRequests, key: \.repository, order: { $0.sorted() }) {
                // A shorthand stands alone, without the owner, as it does everywhere else. Under
                // its organization's row a repository without one goes by its own name.
                var name = shorthands.name(for: $0)
                if short && shorthands.shorthand(.repository, for: $0.fullName) == nil { name = DisplayName($0.name) }
                return Bucket(key: "repository:\($0.fullName)", name: name, rows: $1, orderKey: $0.fullName)
            }
        case .author:
            var people: [String: Person] = [:]
            for pr in pullRequests where people[pr.author.login] == nil { people[pr.author.login] = pr.author }
            return grouped(pullRequests, key: \.author.login,
                           order: { logins in logins.compactMap { people[$0] }.sorted(by: viewer.listsBefore).map(\.login) }) { login, rows in
                let person = people[login] ?? Person(login: login, displayName: login)
                var name = shorthands.name(for: person)
                if viewer.isViewer(person) {
                    name.text += " (you)"
                    if !name.isShortened { name.fullName = name.text }
                }
                return Bucket(key: "author:\(login)", name: name, rows: rows, orderKey: login)
            }
        case .status:
            return grouped(pullRequests, key: { status($0).badge },
                           order: { badges in StatusSentence.Badge.allCases.filter(badges.contains) }) {
                Bucket(key: "status:\($0.rawValue)", name: DisplayName($0.name), rows: $1, orderKey: $0.rawValue)
            }
        case .reviewState:
            return grouped(pullRequests, key: { ListFilter.ReviewState($0.reviewDecision) },
                           order: { states in ListFilter.ReviewState.allCases.filter(states.contains) }) {
                Bucket(key: "review:\($0.rawValue)", name: DisplayName($0.name), rows: $1, orderKey: $0.rawValue)
            }
        }
    }

    private static func grouped<Key: Hashable>(_ pullRequests: [PullRequest], key: (PullRequest) -> Key,
                                               order: (Set<Key>) -> [Key],
                                               bucket: (Key, [PullRequest]) -> Bucket) -> [Bucket] {
        var rows: [Key: [PullRequest]] = [:]
        for pr in pullRequests { rows[key(pr), default: []].append(pr) }
        return order(Set(rows.keys)).compactMap { key in rows[key].map { bucket(key, $0) } }
    }
}
