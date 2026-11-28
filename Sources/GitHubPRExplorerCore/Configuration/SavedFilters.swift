import Foundation

/// A filter the person keeps, with a name, shown as a tab above the list or kept in the »
/// menu. Its conditions are the filter language's (`PullRequestFilter`).
///
/// Saved filters apply to open pull requests, as the list's views always have: a filter's
/// count is out of the open pull requests in the index.
public struct SavedFilter: Codable, Sendable, Hashable, Identifiable {
    /// Lowercase letters, digits and hyphens, such as `needs-my-review`. It stays the same when
    /// the name changes, so the command line, MCP and window state can point at a filter.
    public var id: String
    public var name: String
    public var filter: PullRequestFilter
    /// How the list is grouped while this filter is chosen: no grouping, or one or two levels,
    /// outer first, such as `["organization", "repository"]`. Each is a grouping's plain
    /// identifier. They are kept as text so this file does not depend on the list's grouping
    /// code: the window reads them, and treats one it does not know as no grouping.
    public var groupBy: [String]
    /// True when the filter is a tab above the list. False keeps it in the » menu and Settings.
    public var showsAsTab: Bool
    /// True when starred things come first in the list while this filter is chosen: starred
    /// repositories inside each organization, or pull requests from starred repositories inside
    /// each group when the list is not grouped by repository. A property of the view, like
    /// `groupBy`. False by default, and then left out of the file.
    public var starredOnTop: Bool
    /// The order the person dragged title rows into, one list per kind of group, such as
    /// `{"repository": ["acme/web", "acme/api"]}`. A repository is `owner/name`, an
    /// organization its name, an author a login, a status or a review state its value. A group
    /// the list does not mention goes after the ones it does, in the usual order. Kept as text
    /// for the same reason as `groupBy`. Empty by default, and then left out of the file.
    public var groupOrder: [String: [String]]

    public init(id: String, name: String, filter: PullRequestFilter, groupBy: [String] = [], showsAsTab: Bool = true,
                starredOnTop: Bool = false, groupOrder: [String: [String]] = [:]) {
        self.id = id
        self.name = name
        self.filter = filter
        self.groupBy = groupBy
        self.showsAsTab = showsAsTab
        self.starredOnTop = starredOnTop
        self.groupOrder = groupOrder
    }

    enum CodingKeys: String, CodingKey { case id, name, filter, groupBy, showsAsTab, starredOnTop, groupOrder }

    /// `groupBy`, `showsAsTab`, `starredOnTop` and `groupOrder` may be left out: no grouping,
    /// shown as a tab, starred things not on top, and no order of its own.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        filter = try container.decode(PullRequestFilter.self, forKey: .filter)
        groupBy = try container.decodeIfPresent([String].self, forKey: .groupBy) ?? []
        showsAsTab = try container.decodeIfPresent(Bool.self, forKey: .showsAsTab) ?? true
        starredOnTop = try container.decodeIfPresent(Bool.self, forKey: .starredOnTop) ?? false
        groupOrder = try container.decodeIfPresent([String: [String]].self, forKey: .groupOrder) ?? [:]
    }

    /// Writes `starredOnTop` and `groupOrder` only when they say something, so a filter that
    /// never used them is written with the same bytes as before they existed.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(filter, forKey: .filter)
        try container.encode(groupBy, forKey: .groupBy)
        try container.encode(showsAsTab, forKey: .showsAsTab)
        if starredOnTop { try container.encode(starredOnTop, forKey: .starredOnTop) }
        if !groupOrder.isEmpty { try container.encode(groupOrder, forKey: .groupOrder) }
    }

    /// How the list is arranged while this filter is chosen: its grouping, Starred on Top and
    /// the dragged order. Everything has these too, though nothing else about it can change.
    public var view: SavedFilterView {
        get { SavedFilterView(groupBy: groupBy, starredOnTop: starredOnTop, groupOrder: groupOrder) }
        set {
            groupBy = newValue.groupBy
            starredOnTop = newValue.starredOnTop
            groupOrder = newValue.groupOrder
        }
    }

    /// The most levels of grouping a saved filter holds.
    public static let maximumGroupingLevels = 2

    /// The filter's own id, which no saved filter may take.
    public static let everythingID = "everything"

    /// "Everything": always first, every open pull request, and not among the file's saved
    /// filters. It cannot be renamed, moved, changed or removed. Only its view (grouping,
    /// Starred on Top and order) can be set, kept under `everything` in the file.
    public static let everything = SavedFilter(id: everythingID, name: "Everything", filter: .everything)

    /// Everything with a view.
    public static func everything(view: SavedFilterView) -> SavedFilter {
        var filter = everything
        filter.view = view
        return filter
    }

    /// "Needs my review", the same pull requests as the list's fixed view of that name.
    public static let needsMyReview = SavedFilter(
        id: "needs-my-review", name: "Needs my review",
        filter: PullRequestFilter([FilterCondition(field: .reviewState, values: [FilterValues.waitingOnMe])]))

    /// "Mine", the same pull requests as the list's fixed view of that name.
    public static let mine = SavedFilter(
        id: "mine", name: "Mine",
        filter: PullRequestFilter([FilterCondition(field: .author, values: [FilterValues.me])]))

    /// True for Everything, which is fixed.
    public var isEverything: Bool { id == Self.everythingID }

    public var summary: String { filter.summary }

    /// Lowercase letters, digits and hyphens, starting with a letter or digit.
    public static func isValidID(_ id: String) -> Bool { PageLayout.isValidID(id) }

    /// The filter applied to the open pull requests among those given.
    public func evaluate(_ pullRequests: [PullRequest], context: FilterContext) -> FilterEvaluation {
        filter.evaluate(pullRequests.filter { $0.state == .open }, context: context)
    }

    /// What is wrong with the saved filter, with where in it, or nil when it is fine.
    public func problem() -> (path: String, message: String)? {
        if !Self.isValidID(id) {
            return ("id", "\"\(id)\" cannot be a saved filter's id. Use lowercase letters, digits and hyphens, such as \"blocked-in-api\".")
        }
        if id == Self.everythingID {
            return ("id", "\"\(Self.everythingID)\" is the id of Everything, which is built in. Pick another id.")
        }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ("name", "a saved filter needs a name")
        }
        if let problem = view.problem() { return problem }
        if let problem = filter.problem() {
            return ("filter.\(problem.path)", problem.message)
        }
        return nil
    }
}

/// How the list is arranged while a filter is chosen, apart from which pull requests it shows:
/// the grouping, Starred on Top, and the order title rows were dragged into. A saved filter
/// holds these beside its conditions. Everything holds only these, under `everything` in the
/// file, since nothing else about it can change.
public struct SavedFilterView: Codable, Sendable, Hashable {
    public var groupBy: [String]
    public var starredOnTop: Bool
    public var groupOrder: [String: [String]]

    public init(groupBy: [String] = [], starredOnTop: Bool = false, groupOrder: [String: [String]] = [:]) {
        self.groupBy = groupBy
        self.starredOnTop = starredOnTop
        self.groupOrder = groupOrder
    }

    /// No grouping, starred things not on top, no order of its own: what a filter has unless
    /// told otherwise.
    public static let standard = SavedFilterView()

    public var isStandard: Bool { self == .standard }

    enum CodingKeys: String, CodingKey { case groupBy, starredOnTop, groupOrder }

    /// Every key may be left out.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groupBy = try container.decodeIfPresent([String].self, forKey: .groupBy) ?? []
        starredOnTop = try container.decodeIfPresent(Bool.self, forKey: .starredOnTop) ?? false
        groupOrder = try container.decodeIfPresent([String: [String]].self, forKey: .groupOrder) ?? [:]
    }

    /// Only what says something is written.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !groupBy.isEmpty { try container.encode(groupBy, forKey: .groupBy) }
        if starredOnTop { try container.encode(starredOnTop, forKey: .starredOnTop) }
        if !groupOrder.isEmpty { try container.encode(groupOrder, forKey: .groupOrder) }
    }

    static let shape: [String: JSONKeyCheck.Shape] = [
        "groupBy": .array(.value), "starredOnTop": .value, "groupOrder": .dictionary(.array(.value)),
    ]

    /// What is wrong with it, with where, or nil when it is fine.
    public func problem() -> (path: String, message: String)? {
        if groupBy.count > SavedFilter.maximumGroupingLevels {
            return ("groupBy", "a saved filter groups by at most \(SavedFilter.maximumGroupingLevels) levels, not \(groupBy.count)")
        }
        for (position, level) in groupBy.enumerated() {
            if level.wholeMatch(of: /[a-z][A-Za-z]*/) == nil || level == "none" {
                return ("groupBy[\(position)]", "\"\(level)\" is not a grouping, such as repository or author. Leave groupBy out for no grouping.")
            }
        }
        if groupBy.count == 2, groupBy[0] == groupBy[1] {
            return ("groupBy[1]", "the two levels of grouping are both \(groupBy[0])")
        }
        for kind in groupOrder.keys.sorted() {
            if kind.wholeMatch(of: /[a-z][A-Za-z]*/) == nil || kind == "none" {
                return ("groupOrder.\(kind)", "\"\(kind)\" is not a kind of group, such as repository or organization")
            }
            var seen: Set<String> = []
            for (position, value) in (groupOrder[kind] ?? []).enumerated() {
                if value.trimmingCharacters(in: .whitespaces).isEmpty {
                    return ("groupOrder.\(kind)[\(position)]", "an entry of the order is empty")
                }
                if !seen.insert(value.lowercased()).inserted {
                    return ("groupOrder.\(kind)[\(position)]", "\(value) is already in the order. Keep one of them")
                }
            }
        }
        return nil
    }
}

/// `saved-filters.json`: the saved filters in their order, and Everything's view. Everything
/// is not among the saved filters, because it is always first and its conditions never change.
public struct SavedFilterFile: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1
    public static let fileName = "saved-filters.json"

    public var formatVersion: Int
    public var savedFilters: [SavedFilter]
    /// Everything's grouping, Starred on Top and order. Left out of the file while it is the
    /// standard view, so a file from before it existed reads and writes the same.
    public var everything: SavedFilterView

    public init(formatVersion: Int = currentFormatVersion, savedFilters: [SavedFilter], everything: SavedFilterView = .standard) {
        self.formatVersion = formatVersion
        self.savedFilters = savedFilters
        self.everything = everything
    }

    enum CodingKeys: String, CodingKey { case formatVersion, savedFilters, everything }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        savedFilters = try container.decode([SavedFilter].self, forKey: .savedFilters)
        everything = try container.decodeIfPresent(SavedFilterView.self, forKey: .everything) ?? .standard
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(savedFilters, forKey: .savedFilters)
        if !everything.isStandard { try container.encode(everything, forKey: .everything) }
    }

    /// Everything, with its view, then the saved filters.
    public var filters: [SavedFilter] { [.everything(view: everything)] + savedFilters }

    /// What a new configuration starts with, and what a folder with no file uses: the two
    /// views the list had before saved filters, so nothing is lost. Both can be changed and
    /// removed like any other.
    public static let defaults = SavedFilterFile(savedFilters: [.needsMyReview, .mine])

    static let shape = JSONKeyCheck.Shape.object([
        "formatVersion": .value,
        "savedFilters": .array(.object([
            "id": .value, "name": .value, "filter": PullRequestFilter.shape, "showsAsTab": .value,
        ].merging(SavedFilterView.shape) { $1 })),
        "everything": .object(SavedFilterView.shape),
    ])

    /// Sorted keys and pretty printed, the same bytes on every run.
    public func encoded() throws -> Data {
        var data = try GitHubPRExplorerJSON.encoder().encode(self)
        data.append(0x0A)
        return data
    }

    /// Reads the file. Problems name where in the file and what is wrong.
    public static func decode(_ data: Data, fileName: String = fileName) throws(LayoutFileError) -> SavedFilterFile {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: shape)
        let file: SavedFilterFile
        do {
            file = try GitHubPRExplorerJSON.decoder().decode(SavedFilterFile.self, from: data)
        } catch let error as DecodingError {
            throw LayoutFileError.describe(error, fileName: fileName)
        } catch {
            throw LayoutFileError(fileName: fileName, problem: error.localizedDescription)
        }
        guard file.formatVersion == currentFormatVersion else {
            throw LayoutFileError(fileName: fileName, path: "formatVersion",
                                  problem: "format version \(file.formatVersion) is not one this app reads. It reads version \(currentFormatVersion).")
        }
        if let problem = file.problem() {
            throw LayoutFileError(fileName: fileName, path: problem.path, problem: problem.message)
        }
        return file
    }

    /// What is wrong with the list, or nil when it is fine.
    func problem() -> (path: String, message: String)? {
        if let problem = everything.problem() {
            return ("everything.\(problem.path)", problem.message)
        }
        var seen: Set<String> = []
        for (position, saved) in savedFilters.enumerated() {
            if let problem = saved.problem() {
                return ("savedFilters[\(position)].\(problem.path)", problem.message)
            }
            if !seen.insert(saved.id).inserted {
                return ("savedFilters[\(position)].id", "two saved filters have the id \"\(saved.id)\"")
            }
        }
        return nil
    }
}
