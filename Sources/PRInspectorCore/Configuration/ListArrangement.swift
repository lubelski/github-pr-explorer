import Foundation

// How a list's pull requests are put in order and grouped: its sort levels and its grouping.
// A saved list keeps one (`SavedFilter.arrangement`) and so does Pull Requests
// (`SavedFilterFile.pullRequestsList`). The view editor, Figma row E.8, sets them, and so do the
// configuration file, `pr-inspector-ctl filters change` and MCP.
//
// The names in the file are `sortLevels` and `grouping`, with `by`, `direction`, `order` and
// `startsOpen` inside. They are new on purpose: `groupBy`, `groupOrder` and `starredOnTop`
// held other meanings once, and are still read and ignored (`SavedFilter.retiredKeys`), so an
// old value is never taken for a new setting.
//
// The sorting and grouping themselves are in `ListArrangement+Arranging.swift`.

/// What a list can be sorted by.
public enum ListSortKey: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    /// When the pull request last changed.
    case updated
    /// When it was opened.
    case created
    /// Lines added plus lines removed.
    case size
    /// The order of urgency (`StatusSentence.Badge.urgencyOrder`), most urgent first.
    case status

    public var id: String { rawValue }

    /// The name the view editor and plain words use.
    public var title: String {
        switch self {
        case .updated: "Updated"
        case .created: "Created"
        case .size: "Size of Change"
        case .status: "Status"
        }
    }

    /// What the key sorts by, in words, for help text and the configuration guide.
    public var meaning: String {
        switch self {
        case .updated: "when it last changed"
        case .created: "when it was opened"
        case .size: "lines added plus lines removed"
        case .status: "the order of urgency, \(StatusSentence.Badge.urgencyOrder.map(\.rawValue).joined(separator: ", "))"
        }
    }

    /// Every key puts the newest, the largest or the most urgent on top unless told otherwise.
    public static let defaultDirection = ListSortDirection.descending

    /// "newest first", "smallest first", "most urgent first".
    public func words(_ direction: ListSortDirection) -> String {
        switch (self, direction) {
        case (.updated, .descending), (.created, .descending): "newest first"
        case (.updated, .ascending), (.created, .ascending): "oldest first"
        case (.size, .descending): "largest first"
        case (.size, .ascending): "smallest first"
        case (.status, .descending): "most urgent first"
        case (.status, .ascending): "least urgent first"
        }
    }
}

/// Which way a sort level runs. `descending` is every key's natural order: the newest, the
/// largest, the most urgent on top. `ascending` is the reverse.
public enum ListSortDirection: String, Codable, Sendable, Hashable, CaseIterable {
    case descending
    case ascending
}

/// One sort level: a key and a direction. Later levels break the ties of earlier ones.
public struct ListSortLevel: Codable, Sendable, Hashable {
    public var by: ListSortKey
    public var direction: ListSortDirection

    public init(_ by: ListSortKey, _ direction: ListSortDirection = ListSortKey.defaultDirection) {
        self.by = by
        self.direction = direction
    }

    /// "Status, most urgent first".
    public var words: String { "\(by.title), \(by.words(direction))" }

    enum CodingKeys: String, CodingKey { case by, direction }

    /// Strict, for reports read back. The configuration file is read leniently instead
    /// (`ListArrangement.read`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        by = try container.decode(ListSortKey.self, forKey: .by)
        direction = try container.decodeIfPresent(ListSortDirection.self, forKey: .direction) ?? ListSortKey.defaultDirection
    }

    /// Always both keys, so a file says what it means.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(by, forKey: .by)
        try container.encode(direction, forKey: .direction)
    }
}

/// What a list can be grouped by.
public enum ListGroupKey: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case none
    case repository
    case author
    case status

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: "None"
        case .repository: "Repository"
        case .author: "Author"
        case .status: "Status"
        }
    }

    /// The orders its groups can take. Status order is only for grouping by status.
    public var orders: [ListGroupOrder] {
        switch self {
        case .none: []
        case .repository, .author: [.name, .count]
        case .status: [.status, .name, .count]
        }
    }

    /// The order its groups take unless told otherwise: name order, and the status order for
    /// statuses.
    public var defaultOrder: ListGroupOrder {
        self == .status ? .status : .name
    }
}

/// How a list's groups are put in order.
public enum ListGroupOrder: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    /// By the group's name, as its heading shows it. By author, the signed-in person comes first.
    case name
    /// The groups with the most pull requests first. Ties go in name order.
    case count
    /// The order of urgency (`StatusSentence.Badge.urgencyOrder`), most urgent first. Only for
    /// grouping by status.
    case status

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .name: "Name"
        case .count: "Number of Pull Requests"
        case .status: "Status Order"
        }
    }

    /// "in name order", for plain words.
    public var words: String {
        switch self {
        case .name: "in name order"
        case .count: "the most pull requests first"
        case .status: "in status order"
        }
    }
}

/// A list's grouping: what by, the groups' order, and whether they start open.
public struct ListGrouping: Codable, Sendable, Hashable {
    public var by: ListGroupKey
    /// One of `by.orders`. Ignored when not grouped.
    public var order: ListGroupOrder
    /// Whether a group starts open. A person can still close and open each one; the window
    /// remembers that while the app runs.
    public var startsOpen: Bool

    public init(by: ListGroupKey, order: ListGroupOrder? = nil, startsOpen: Bool = true) {
        self.by = by
        self.order = order ?? by.defaultOrder
        self.startsOpen = startsOpen
    }

    public static let none = ListGrouping(by: .none)

    public var isGrouped: Bool { by != .none }

    /// "Not grouped", or "Grouped by Repository, in name order, starting open".
    public var words: String {
        guard isGrouped else { return "Not grouped" }
        return "Grouped by \(by.title), \(order.words), starting \(startsOpen ? "open" : "closed")"
    }

    enum CodingKeys: String, CodingKey { case by, order, startsOpen }

    /// Strict, for reports read back. The configuration file is read leniently instead
    /// (`ListArrangement.read`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let by = try container.decode(ListGroupKey.self, forKey: .by)
        self.init(by: by, order: try container.decodeIfPresent(ListGroupOrder.self, forKey: .order),
                  startsOpen: try container.decodeIfPresent(Bool.self, forKey: .startsOpen) ?? true)
    }

    /// Not grouped is `{"by": "none"}`. Otherwise every key, so a file says what it means.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(by, forKey: .by)
        guard isGrouped else { return }
        try container.encode(order, forKey: .order)
        try container.encode(startsOpen, forKey: .startsOpen)
    }

    /// What is wrong, or nil. Reading a file never gets here with a problem: it puts the
    /// default order in place of one that does not fit (`ListArrangement.read`).
    func problem() -> (path: String, message: String)? {
        guard isGrouped, !by.orders.contains(order) else { return nil }
        return ("grouping.order", "\(order.title.lowercased()) is not an order for groups by \(by.title.lowercased()). Orders: \(by.orders.map(\.rawValue).joined(separator: ", "))")
    }
}

/// A list's sort levels and grouping. With no sort levels and no grouping, the list is in the
/// order it has always had: the most recently updated first, ungrouped.
public struct ListArrangement: Codable, Sendable, Hashable {
    public var sortLevels: [ListSortLevel]
    public var grouping: ListGrouping

    public init(sortLevels: [ListSortLevel] = [], grouping: ListGrouping = .none) {
        self.sortLevels = sortLevels
        self.grouping = grouping
    }

    /// No sort levels and no grouping.
    public static let standard = ListArrangement()

    public var isStandard: Bool { self == .standard }

    // MARK: Plain words

    /// What comes after the last level, so ties never shuffle: the most recently updated first,
    /// then by repository and number.
    public static let fallbackWords = "most recently updated first"

    /// "Sorted by Status, most urgent first, then Updated, oldest first", or, with no levels,
    /// "Sorted most recently updated first".
    public var sortWords: String {
        guard !sortLevels.isEmpty else { return "Sorted \(Self.fallbackWords)" }
        return "Sorted by " + sortLevels.map(\.words).joined(separator: ", then ")
    }

    /// The sort and the grouping, as two sentences.
    public var words: String { "\(sortWords). \(grouping.words)." }

    // MARK: The file

    enum CodingKeys: String, CodingKey { case sortLevels, grouping }

    /// Pull Requests' own arrangement, `pullRequestsList` in the file, is read the same lenient
    /// way as a saved list's (`read`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self = try Self.read(container, sortLevels: .sortLevels, grouping: .grouping).arrangement
    }

    /// Leaves out what is the default: no `sortLevels` when there are none, no `grouping` when
    /// not grouped.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try encode(into: &container, sortLevels: .sortLevels, grouping: .grouping)
    }

    func encode<Key: CodingKey>(into container: inout KeyedEncodingContainer<Key>, sortLevels sortKey: Key, grouping groupingKey: Key) throws {
        if !sortLevels.isEmpty { try container.encode(sortLevels, forKey: sortKey) }
        if grouping.isGrouped { try container.encode(grouping, forKey: groupingKey) }
    }

    /// A sort level as the file has it, before its values are checked.
    struct WrittenLevel: Decodable {
        var by: String
        var direction: String?
    }

    /// A grouping as the file has it, before its values are checked.
    struct WrittenGrouping: Decodable {
        var by: String
        var order: String?
        var startsOpen: Bool?
    }

    /// What reading found that it could not use, with where, relative to the object that holds
    /// `sortLevels` and `grouping`. Each is a problem with that list, not with the file: the
    /// rest of the file is used. See `SavedFilterFile.arrangementNotes`.
    public struct Note: Sendable, Hashable {
        public var path: String
        public var message: String
    }

    /// Reads `sortLevels` and `grouping` from an object, leniently. A value this app does not
    /// have does not refuse the file: a sort level whose key or direction is unknown is left
    /// out, an unknown grouping leaves the list ungrouped, and an unknown order, or one that
    /// does not fit the grouping, is replaced by the grouping's default. Each is a `Note`. A
    /// value of the wrong type, such as a number for a key, is an error as anywhere else in
    /// the file.
    static func read<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, sortLevels sortKey: Key,
                                     grouping groupingKey: Key) throws -> (arrangement: ListArrangement, notes: [Note]) {
        let levels = try container.decodeIfPresent([WrittenLevel].self, forKey: sortKey)
        let grouping = try container.decodeIfPresent(WrittenGrouping.self, forKey: groupingKey)
        return read(levels: levels ?? [], grouping: grouping)
    }

    static func read(levels written: [WrittenLevel], grouping writtenGrouping: WrittenGrouping?) -> (arrangement: ListArrangement, notes: [Note]) {
        var notes: [Note] = []
        var levels: [ListSortLevel] = []
        for (position, level) in written.enumerated() {
            guard let key = ListSortKey(rawValue: level.by) else {
                notes.append(Note(path: "sortLevels[\(position)].by",
                                  message: "\"\(level.by)\" is not a sort key. Keys: \(ListSortKey.allCases.map(\.rawValue).joined(separator: ", ")). This sort level is left out until the file is fixed."))
                continue
            }
            var direction = ListSortKey.defaultDirection
            if let text = level.direction {
                guard let read = ListSortDirection(rawValue: text) else {
                    notes.append(Note(path: "sortLevels[\(position)].direction",
                                      message: "\"\(text)\" is not a direction. Directions: \(ListSortDirection.allCases.map(\.rawValue).joined(separator: ", ")). This sort level is left out until the file is fixed."))
                    continue
                }
                direction = read
            }
            levels.append(ListSortLevel(key, direction))
        }

        var grouping = ListGrouping.none
        if let writtenGrouping {
            if let key = ListGroupKey(rawValue: writtenGrouping.by) {
                var order = key.defaultOrder
                if let text = writtenGrouping.order, key != .none {
                    if let read = ListGroupOrder(rawValue: text), key.orders.contains(read) {
                        order = read
                    } else {
                        let reason = ListGroupOrder(rawValue: text) == nil ? "is not an order for groups" : "is not an order for groups by \(key.rawValue)"
                        notes.append(Note(path: "grouping.order",
                                          message: "\"\(text)\" \(reason). Orders: \(key.orders.map(\.rawValue).joined(separator: ", ")). The groups are \(key.defaultOrder.words) until the file is fixed."))
                    }
                }
                grouping = ListGrouping(by: key, order: order, startsOpen: writtenGrouping.startsOpen ?? true)
            } else {
                notes.append(Note(path: "grouping.by",
                                  message: "\"\(writtenGrouping.by)\" is not something a list can be grouped by. Groupings: \(ListGroupKey.allCases.map(\.rawValue).joined(separator: ", ")). The list is not grouped until the file is fixed."))
            }
        }
        return (ListArrangement(sortLevels: levels, grouping: grouping), notes)
    }

    /// What is wrong, or nil.
    func problem() -> (path: String, message: String)? {
        grouping.problem()
    }

    /// The key check's shapes for `sortLevels` and `grouping`.
    static let shapes: [String: JSONKeyCheck.Shape] = [
        "sortLevels": .array(.object(["by": .value, "direction": .value])),
        "grouping": .object(["by": .value, "order": .value, "startsOpen": .value]),
    ]
}

// MARK: - Changing from the command line and MCP

extension ListArrangement {
    /// A change to an arrangement, as `filters change` and MCP's `saved_filter_change` take it.
    /// Each part left nil stays as it is.
    public struct Change: Sendable, Hashable {
        /// The new sort levels. Empty clears them.
        public var sortLevels: [ListSortLevel]?
        public var groupBy: ListGroupKey?
        public var groupOrder: ListGroupOrder?
        public var groupsStartOpen: Bool?

        public init(sortLevels: [ListSortLevel]? = nil, groupBy: ListGroupKey? = nil,
                    groupOrder: ListGroupOrder? = nil, groupsStartOpen: Bool? = nil) {
            self.sortLevels = sortLevels
            self.groupBy = groupBy
            self.groupOrder = groupOrder
            self.groupsStartOpen = groupsStartOpen
        }

        public var isEmpty: Bool { self == Change() }

        /// The change applied. A new grouping keeps the order it had when that order fits it,
        /// and otherwise takes its default. An order or a start that does not fit is refused.
        public func applied(to arrangement: ListArrangement) throws(ConfigurationError) -> ListArrangement {
            var result = arrangement
            if let sortLevels {
                if let repeated = Dictionary(grouping: sortLevels, by: \.by).first(where: { $0.value.count > 1 })?.key {
                    throw ConfigurationError("\(repeated.rawValue) is in the sort levels twice. Give each key once.")
                }
                result.sortLevels = sortLevels
            }
            if let groupBy {
                let order = result.grouping.isGrouped && groupBy.orders.contains(result.grouping.order) ? result.grouping.order : groupBy.defaultOrder
                result.grouping = ListGrouping(by: groupBy, order: order, startsOpen: result.grouping.startsOpen)
            }
            if let groupOrder {
                guard result.grouping.isGrouped else {
                    throw ConfigurationError("The list is not grouped, so its groups have no order. Group it too, by \(Self.groupKeyList).")
                }
                guard result.grouping.by.orders.contains(groupOrder) else {
                    throw ConfigurationError("Groups by \(result.grouping.by.rawValue) can be in these orders: \(result.grouping.by.orders.map(\.rawValue).joined(separator: ", ")). Not \(groupOrder.rawValue).")
                }
                result.grouping.order = groupOrder
            }
            if let groupsStartOpen {
                guard result.grouping.isGrouped else {
                    throw ConfigurationError("The list is not grouped, so it has no groups to start open or closed. Group it too, by \(Self.groupKeyList).")
                }
                result.grouping.startsOpen = groupsStartOpen
            }
            if !result.grouping.isGrouped { result.grouping = .none }
            return result
        }

        static var groupKeyList: String {
            ListGroupKey.allCases.filter { $0 != .none }.map(\.rawValue).joined(separator: ", ")
        }
    }

    /// Reads sort levels as the command line writes them: keys separated by commas, each with
    /// an optional direction after a colon, such as `status,updated:ascending`. `none` clears
    /// them.
    public static func sortLevels(fromArgument text: String) throws(ConfigurationError) -> [ListSortLevel] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased() == "none" || trimmed.isEmpty { return [] }
        var levels: [ListSortLevel] = []
        for part in trimmed.split(separator: ",") {
            let pieces = part.split(separator: ":", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pieces.count <= 2, let key = ListSortKey(rawValue: pieces[0]) else {
                throw ConfigurationError("\"\(part)\" is not a sort level. Write a key, \(sortKeyList), with :descending or :ascending after it if you like, such as status,updated:ascending. none clears the sort.")
            }
            var direction = ListSortKey.defaultDirection
            if pieces.count == 2 {
                guard let read = ListSortDirection(rawValue: pieces[1]) else {
                    throw ConfigurationError("\"\(pieces[1])\" is not a direction. Directions: \(directionList).")
                }
                direction = read
            }
            levels.append(ListSortLevel(key, direction))
        }
        return levels
    }

    /// One sort level from separate values, as MCP gives it.
    public static func sortLevel(by: String, direction: String?) throws(ConfigurationError) -> ListSortLevel {
        guard let key = ListSortKey(rawValue: by) else {
            throw ConfigurationError("\"\(by)\" is not a sort key. Keys: \(sortKeyList).")
        }
        guard let direction else { return ListSortLevel(key) }
        guard let read = ListSortDirection(rawValue: direction) else {
            throw ConfigurationError("\"\(direction)\" is not a direction. Directions: \(directionList).")
        }
        return ListSortLevel(key, read)
    }

    public static func groupKey(fromArgument text: String) throws(ConfigurationError) -> ListGroupKey {
        guard let key = ListGroupKey(rawValue: text) else {
            throw ConfigurationError("\"\(text)\" is not something a list can be grouped by. Groupings: \(ListGroupKey.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return key
    }

    public static func groupOrder(fromArgument text: String) throws(ConfigurationError) -> ListGroupOrder {
        guard let order = ListGroupOrder(rawValue: text) else {
            throw ConfigurationError("\"\(text)\" is not an order for groups. Orders: \(ListGroupOrder.allCases.map(\.rawValue).joined(separator: ", ")) (status only for groups by status).")
        }
        return order
    }

    /// `open` or `closed`.
    public static func groupsStartOpen(fromArgument text: String) throws(ConfigurationError) -> Bool {
        switch text.lowercased() {
        case "open": return true
        case "closed": return false
        default: throw ConfigurationError("Groups start open or closed, not \"\(text)\".")
        }
    }

    /// The keys and values, for help text and MCP's tool descriptions, built from the types so
    /// they cannot drift.
    public static var sortKeyList: String { ListSortKey.allCases.map(\.rawValue).joined(separator: ", ") }
    public static var directionList: String { ListSortDirection.allCases.map(\.rawValue).joined(separator: ", ") }

    /// "updated (Updated), created (Created), size (Size of Change: lines added plus removed), status (Status: …)".
    public static var sortKeyExplanation: String {
        ListSortKey.allCases.map { key in
            "\(key.rawValue) (\(key.meaning); descending is \(key.words(.descending)))"
        }.joined(separator: "; ")
    }

    /// "repository: name, count; author: name, count; status: status, name, count".
    public static var groupOrderExplanation: String {
        ListGroupKey.allCases.filter { $0 != .none }.map { key in
            "\(key.rawValue): \(key.orders.map(\.rawValue).joined(separator: ", ")) (default \(key.defaultOrder.rawValue))"
        }.joined(separator: "; ")
    }
}

// MARK: - What the view editor offers

extension ListSortKey {
    /// The direction's title in the view editor's pop-up button, fitted to the key: "Newest on
    /// Top", "Smallest on Top", "Most Urgent on Top".
    public func directionTitle(_ direction: ListSortDirection) -> String {
        switch (self, direction) {
        case (.updated, .descending), (.created, .descending): "Newest on Top"
        case (.updated, .ascending), (.created, .ascending): "Oldest on Top"
        case (.size, .descending): "Largest on Top"
        case (.size, .ascending): "Smallest on Top"
        case (.status, .descending): "Most Urgent on Top"
        case (.status, .ascending): "Least Urgent on Top"
        }
    }
}

extension ListGroupOrder {
    /// The order's title in the view editor's pop-up button.
    public var editorTitle: String {
        switch self {
        case .name: "By Name"
        case .count: "Most Pull Requests First"
        case .status: "Most Urgent First"
        }
    }
}

extension ListGrouping {
    /// What the view editor's "Group by" pop-up button does: groups by `key`, keeping the order
    /// when it fits the new grouping and otherwise taking its default, and keeping whether
    /// groups start open. None is not grouped. The same rule as `ListArrangement.Change`.
    public mutating func choose(_ key: ListGroupKey) {
        guard key != .none else {
            self = .none
            return
        }
        let order = isGrouped && key.orders.contains(order) ? order : key.defaultOrder
        self = ListGrouping(by: key, order: order, startsOpen: startsOpen)
    }
}

extension ListArrangement {
    /// The keys a sort level's pop-up button offers: its own, then those no other level uses,
    /// in the keys' order. A key is in the sort levels once at most.
    public func sortKeys(forLevel position: Int) -> [ListSortKey] {
        let others = Set(sortLevels.enumerated().filter { $0.offset != position }.map(\.element.by))
        let own = sortLevels.indices.contains(position) ? [sortLevels[position].by] : []
        return own + ListSortKey.allCases.filter { !others.contains($0) && !own.contains($0) }
    }

    /// The key "Add a Sort Level" adds: the first no level uses, or nil when every key is used.
    public var nextSortKey: ListSortKey? {
        let used = Set(sortLevels.map(\.by))
        return ListSortKey.allCases.first { !used.contains($0) }
    }

    /// What the view editor's Sort section says when there are no sort levels.
    public static let noSortLevelsWords = "No sort levels, so the most recently updated are on top."
}
