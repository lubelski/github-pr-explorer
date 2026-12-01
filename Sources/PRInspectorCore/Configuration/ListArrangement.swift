import Foundation

// How a list's pull requests are put in order and grouped, and which of the table's columns
// it shows: its sort levels, its grouping and the columns it turns off. A saved list keeps one
// (`SavedFilter.arrangement`) and so does Pull Requests (`ListsFile.pullRequestsList`). The
// view editor, Figma row E.8, sets them, the table's header sets the first sort level and the
// columns, and so do the configuration file, `pr-inspector-ctl lists change` and MCP.
//
// The names in the file are `sortLevels`, `grouping` and `hiddenColumns`, with `by`,
// `direction`, `order` and `startsOpen` inside the first two. They are new on purpose: `groupBy`, `groupOrder` and `starredOnTop`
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
    /// The status, in its values' order: draft, open, in merge queue, merged, closed.
    case status
    /// Whether it can merge, in its values' order: clean, conflicts, behind, unknown, then
    /// merged and closed pull requests, which have none.
    case merge
    /// The review, in its values' order: approved, changes requested, review required, no rule.
    case review
    /// The checks, by which counts are not zero: any running first, then any failed, then any
    /// passed, then none (`PullRequestStates.Checks.Mix`).
    case checks

    public var id: String { rawValue }

    /// The name the view editor and plain words use.
    public var title: String {
        switch self {
        case .updated: "Updated"
        case .created: "Created"
        case .size: "Size of Change"
        case .status: "Status"
        case .merge: "Merge"
        case .review: "Review"
        case .checks: "Checks"
        }
    }

    /// For a key that sorts by one of the four states, its groups' names in their order, first
    /// to last. Nil for the others.
    public var stateNames: [String]? {
        switch self {
        case .updated, .created, .size: nil
        case .status: PullRequestStates.Status.allCases.map(\.name)
        case .merge: PullRequestStates.Merge.allCases.map(\.name) + [PullRequestStates.noMergeName]
        case .review: PullRequestStates.Review.allCases.map(\.name)
        case .checks: PullRequestStates.Checks.Mix.allCases.map(\.name)
        }
    }

    /// For a key that sorts by one of the four states, what comes first and what comes last
    /// when it runs descending, for its plain words: "Draft" and "Closed", "Running" and "No
    /// checks". Nil for the others.
    public var stateEnds: (first: String, last: String)? {
        if self == .checks { return (PullRequestStates.Checks.Value.running.name, PullRequestStates.Checks.Value.none.name) }
        guard let names = stateNames, let first = names.first, let last = names.last else { return nil }
        return (first, last)
    }

    /// What the key sorts by, in words, for help text and the configuration guide.
    public var meaning: String {
        switch self {
        case .updated: "when it last changed"
        case .created: "when it was opened"
        case .size: "lines added plus lines removed"
        case .checks:
            "the checks, by which counts are not zero: any running first, then any failed, then any passed, then no checks"
        case .status, .merge, .review:
            "the \(rawValue) in the order of its values, \((stateNames ?? []).map { $0.lowercased() }.joined(separator: ", "))"
        }
    }

    /// Every key puts the newest, the largest or the first of its values on top unless told
    /// otherwise.
    public static let defaultDirection = ListSortDirection.descending

    /// "newest first", "smallest first", "draft first".
    public func words(_ direction: ListSortDirection) -> String {
        if let ends = stateEnds {
            return "\((direction == .descending ? ends.first : ends.last).lowercased()) first"
        }
        return switch (self, direction) {
        case (.updated, .descending), (.created, .descending): "newest first"
        case (.updated, .ascending), (.created, .ascending): "oldest first"
        case (.size, .descending): "largest first"
        case (.size, .ascending): "smallest first"
        default: ""
        }
    }
}

/// Which way a sort level runs. `descending` is every key's natural order: the newest, the
/// largest, the first of a state's values on top. `ascending` is the reverse.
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

    /// "Status, draft first".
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
    case merge
    case review
    case checks

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: "None"
        case .repository: "Repository"
        case .author: "Author"
        case .status: "Status"
        case .merge: "Merge"
        case .review: "Review"
        case .checks: "Checks"
        }
    }

    /// Whether it groups by one of the four states.
    public var isState: Bool {
        switch self {
        case .none, .repository, .author: false
        case .status, .merge, .review, .checks: true
        }
    }

    /// The orders its groups can take. The values' own order is only for the four states.
    public var orders: [ListGroupOrder] {
        switch self {
        case .none: []
        case .repository, .author: [.name, .count]
        case .status, .merge, .review, .checks: [.natural, .name, .count]
        }
    }

    /// The order its groups take unless told otherwise: name order, and for a state its
    /// values' own order.
    public var defaultOrder: ListGroupOrder {
        isState ? .natural : .name
    }
}

/// How a list's groups are put in order.
public enum ListGroupOrder: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    /// By the group's name, as its heading shows it. By author, the signed-in person comes first.
    case name
    /// The groups with the most pull requests first. Ties go in name order.
    case count
    /// The state's values in their own order, such as draft, open, in merge queue, merged,
    /// closed for the status. Only for grouping by one of the four states. Until 2026-11-30 it
    /// was `status`, the order of urgency of the one status badge, which still reads as this
    /// (`formerNames`).
    case natural

    public var id: String { rawValue }

    /// Orders that read as another: `status` as `natural`.
    public static let formerNames: [String: ListGroupOrder] = ["status": .natural]

    /// Reads an order by its name or a former name.
    public init?(named text: String) {
        guard let order = ListGroupOrder(rawValue: text) ?? Self.formerNames[text] else { return nil }
        self = order
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let order = ListGroupOrder(named: text) else {
            let known = Self.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not one of \(known)")
        }
        self = order
    }

    public var title: String {
        switch self {
        case .name: "Name"
        case .count: "Number of Pull Requests"
        case .natural: "Order of Values"
        }
    }

    /// "in name order", for plain words.
    public var words: String {
        switch self {
        case .name: "in name order"
        case .count: "the most pull requests first"
        case .natural: "in the order of their values"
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

/// A list's sort levels, grouping and the columns it turns off. With no sort levels, no
/// grouping and no column off, the list is as it has always been: the most recently updated
/// first, ungrouped, with every column.
public struct ListArrangement: Codable, Sendable, Hashable {
    public var sortLevels: [ListSortLevel]
    public var grouping: ListGrouping
    /// The table's columns the list turns off, `hiddenColumns` in the file. Empty shows every
    /// column, as a list saved before columns could be turned off does. It never holds the Pull
    /// Request column, which always shows (`PullRequestTableColumn.canBeTurnedOff`). A column
    /// added to the app later shows on every list until it is turned off.
    public var hiddenColumns: Set<PullRequestTableColumn> {
        didSet { hiddenColumns = hiddenColumns.filter(\.canBeTurnedOff) }
    }

    public init(sortLevels: [ListSortLevel] = [], grouping: ListGrouping = .none,
                hiddenColumns: Set<PullRequestTableColumn> = []) {
        self.sortLevels = sortLevels
        self.grouping = grouping
        self.hiddenColumns = hiddenColumns.filter(\.canBeTurnedOff)
    }

    /// No sort levels, no grouping and every column.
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

    /// "Columns turned off: Size and Status · Merge", or nil when every column shows.
    public var columnWords: String? {
        hiddenColumns.isEmpty ? nil : "Columns turned off: " + PullRequestTableColumn.words(hiddenColumns)
    }

    /// The sort and the grouping, as two sentences, and a third for the columns turned off
    /// when there are any.
    public var words: String {
        "\(sortWords). \(grouping.words)." + (columnWords.map { " \($0)." } ?? "")
    }

    // MARK: The file

    enum CodingKeys: String, CodingKey { case sortLevels, grouping, hiddenColumns }

    /// Pull Requests' own arrangement, `pullRequestsList` in the file, is read the same lenient
    /// way as a saved list's (`read`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self = try Self.read(container, sortLevels: .sortLevels, grouping: .grouping, hiddenColumns: .hiddenColumns).arrangement
    }

    /// Leaves out what is the default: no `sortLevels` when there are none, no `grouping` when
    /// not grouped, no `hiddenColumns` when every column shows.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try encode(into: &container, sortLevels: .sortLevels, grouping: .grouping, hiddenColumns: .hiddenColumns)
    }

    func encode<Key: CodingKey>(into container: inout KeyedEncodingContainer<Key>, sortLevels sortKey: Key, grouping groupingKey: Key,
                                hiddenColumns columnsKey: Key) throws {
        if !sortLevels.isEmpty { try container.encode(sortLevels, forKey: sortKey) }
        if grouping.isGrouped { try container.encode(grouping, forKey: groupingKey) }
        if !hiddenColumns.isEmpty { try container.encode(hiddenColumnNames, forKey: columnsKey) }
    }

    /// The columns turned off, by name, in the table's order, so the same choice is the same
    /// bytes.
    public var hiddenColumnNames: [String] {
        PullRequestTableColumn.allCases.filter(hiddenColumns.contains).map(\.rawValue)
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
    /// rest of the file is used. See `ListsFile.arrangementNotes`.
    public struct Note: Sendable, Hashable {
        public var path: String
        public var message: String
    }

    /// Reads `sortLevels`, `grouping` and `hiddenColumns` from an object, leniently. A value
    /// this app does not have does not refuse the file: a sort level whose key or direction is
    /// unknown is left out, an unknown grouping leaves the list ungrouped, an unknown order, or
    /// one that does not fit the grouping, is replaced by the grouping's default, and a column
    /// that is unknown, or that cannot be turned off, is left out, so it shows. Each is a
    /// `Note`. A value of the wrong type, such as a number for a key, is an error as anywhere
    /// else in the file.
    static func read<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, sortLevels sortKey: Key,
                                     grouping groupingKey: Key, hiddenColumns columnsKey: Key) throws -> (arrangement: ListArrangement, notes: [Note]) {
        let levels = try container.decodeIfPresent([WrittenLevel].self, forKey: sortKey)
        let grouping = try container.decodeIfPresent(WrittenGrouping.self, forKey: groupingKey)
        let columns = try container.decodeIfPresent([String].self, forKey: columnsKey)
        return read(levels: levels ?? [], grouping: grouping, hiddenColumns: columns ?? [])
    }

    static func read(levels written: [WrittenLevel], grouping writtenGrouping: WrittenGrouping?,
                     hiddenColumns writtenColumns: [String] = []) -> (arrangement: ListArrangement, notes: [Note]) {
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
                    if let read = ListGroupOrder(named: text), key.orders.contains(read) {
                        order = read
                    } else {
                        let reason = ListGroupOrder(named: text) == nil ? "is not an order for groups" : "is not an order for groups by \(key.rawValue)"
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

        var hidden: Set<PullRequestTableColumn> = []
        for (position, name) in writtenColumns.enumerated() {
            guard let column = PullRequestTableColumn(rawValue: name) else {
                notes.append(Note(path: "hiddenColumns[\(position)]",
                                  message: "\"\(name)\" is not a column. Columns that can be turned off: \(PullRequestTableColumn.turnedOffNames). It is left out until the file is fixed."))
                continue
            }
            guard column.canBeTurnedOff else {
                notes.append(Note(path: "hiddenColumns[\(position)]",
                                  message: "the \(column.title) column cannot be turned off, so it shows. Columns that can: \(PullRequestTableColumn.turnedOffNames)."))
                continue
            }
            hidden.insert(column)
        }
        return (ListArrangement(sortLevels: levels, grouping: grouping, hiddenColumns: hidden), notes)
    }

    /// What is wrong, or nil.
    func problem() -> (path: String, message: String)? {
        grouping.problem()
    }

    /// The key check's shapes for `sortLevels`, `grouping` and `hiddenColumns`.
    static let shapes: [String: JSONKeyCheck.Shape] = [
        "sortLevels": .array(.object(["by": .value, "direction": .value])),
        "grouping": .object(["by": .value, "order": .value, "startsOpen": .value]),
        "hiddenColumns": .array(.value),
    ]
}

// MARK: - Changing from the command line and MCP

extension ListArrangement {
    /// A change to an arrangement, as `lists change` and MCP's `list_change` take it. Each part
    /// left nil stays as it is.
    public struct Change: Sendable, Hashable {
        /// The new sort levels. Empty clears them.
        public var sortLevels: [ListSortLevel]?
        public var groupBy: ListGroupKey?
        public var groupOrder: ListGroupOrder?
        public var groupsStartOpen: Bool?
        /// The columns to turn off, all of them: those left out show. Empty shows every column.
        public var hiddenColumns: Set<PullRequestTableColumn>?

        public init(sortLevels: [ListSortLevel]? = nil, groupBy: ListGroupKey? = nil,
                    groupOrder: ListGroupOrder? = nil, groupsStartOpen: Bool? = nil,
                    hiddenColumns: Set<PullRequestTableColumn>? = nil) {
            self.sortLevels = sortLevels
            self.groupBy = groupBy
            self.groupOrder = groupOrder
            self.groupsStartOpen = groupsStartOpen
            self.hiddenColumns = hiddenColumns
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
            if let hiddenColumns {
                if let always = hiddenColumns.first(where: { !$0.canBeTurnedOff }) {
                    throw ConfigurationError("The \(always.title) column always shows, so it cannot be turned off. Columns that can: \(PullRequestTableColumn.turnedOffNames).")
                }
                result.hiddenColumns = hiddenColumns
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
        guard let order = ListGroupOrder(named: text) else {
            throw ConfigurationError("\"\(text)\" is not an order for groups. Orders: \(ListGroupOrder.allCases.map(\.rawValue).joined(separator: ", ")) (natural only for groups by status, merge, review or checks).")
        }
        return order
    }

    /// Reads the columns to turn off as the command line writes them: names separated by
    /// commas, such as `size,statusAndMerge`. `none` turns every column on.
    public static func hiddenColumns(fromArgument text: String) throws(ConfigurationError) -> Set<PullRequestTableColumn> {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased() == "none" || trimmed.isEmpty { return [] }
        return try hiddenColumns(named: trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    }

    /// The columns to turn off, by name, as MCP gives them. The Pull Request column cannot be.
    public static func hiddenColumns(named names: [String]) throws(ConfigurationError) -> Set<PullRequestTableColumn> {
        var columns: Set<PullRequestTableColumn> = []
        for name in names {
            guard let column = PullRequestTableColumn(rawValue: name) else {
                throw ConfigurationError("\"\(name)\" is not a column. Columns that can be turned off: \(PullRequestTableColumn.turnedOffNames). none turns every column on.")
            }
            guard column.canBeTurnedOff else {
                throw ConfigurationError("The \(column.title) column always shows, so it cannot be turned off. Columns that can: \(PullRequestTableColumn.turnedOffNames).")
            }
            columns.insert(column)
        }
        return columns
    }

    /// "size (Size), opened (Opened), …", for help text and the configuration guide.
    public static var columnExplanation: String {
        PullRequestTableColumn.canBeTurnedOff.map { "\($0.rawValue) (\($0.title))" }.joined(separator: ", ")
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

    /// "repository: name, count; author: name, count; status: natural, name, count; …".
    public static var groupOrderExplanation: String {
        ListGroupKey.allCases.filter { $0 != .none }.map { key in
            "\(key.rawValue): \(key.orders.map(\.rawValue).joined(separator: ", ")) (default \(key.defaultOrder.rawValue))"
        }.joined(separator: "; ")
    }
}

// MARK: - What the view editor offers

extension ListSortKey {
    /// The direction's title in the view editor's pop-up button, fitted to the key: "Newest on
    /// Top", "Smallest on Top", "Draft on Top".
    public func directionTitle(_ direction: ListSortDirection) -> String {
        if let ends = stateEnds {
            return "\((direction == .descending ? ends.first : ends.last).capitalized) on Top"
        }
        return switch (self, direction) {
        case (.updated, .descending), (.created, .descending): "Newest on Top"
        case (.updated, .ascending), (.created, .ascending): "Oldest on Top"
        case (.size, .descending): "Largest on Top"
        case (.size, .ascending): "Smallest on Top"
        default: ""
        }
    }
}

extension ListGroupOrder {
    /// The order's title in the view editor's pop-up button.
    public var editorTitle: String {
        switch self {
        case .name: "By Name"
        case .count: "Most Pull Requests First"
        case .natural: "In Order of Values"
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
