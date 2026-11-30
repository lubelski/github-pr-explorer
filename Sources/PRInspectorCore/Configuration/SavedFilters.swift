import Foundation

/// A filter the person keeps, with a name: a list in the main window's navigation list. Its
/// conditions are the filter language's (`PullRequestFilter`).
///
/// Saved filters apply to open pull requests, as the list's views always have: a filter's
/// count is out of the open pull requests in the index.
public struct SavedFilter: Codable, Sendable, Hashable, Identifiable {
    /// Lowercase letters, digits and hyphens, such as `needs-my-review`. It stays the same when
    /// the name changes, so the command line, MCP and window state can point at a filter.
    public var id: String
    public var name: String
    public var filter: PullRequestFilter
    /// Kept from when the window had a row of tabs, where true showed the filter as a tab.
    /// Nothing reads or sets it now. It is read and written back as the file has it, so the
    /// file's meaning stays as its schema describes.
    public var showsAsTab: Bool
    /// One line about the list, shown quietly in its header. Nil when it has none. Everything,
    /// the Pull Requests row, has none.
    public var description: String?
    /// How its pull requests are sorted and grouped. `sortLevels` and `grouping` in the file.
    /// Everything's is `SavedFilterFile.pullRequestsList`.
    public var arrangement: ListArrangement

    public init(id: String, name: String, filter: PullRequestFilter, showsAsTab: Bool = true,
                description: String? = nil, arrangement: ListArrangement = .standard) {
        self.id = id
        self.name = name
        self.filter = filter
        self.showsAsTab = showsAsTab
        self.description = description
        self.arrangement = arrangement
    }

    enum CodingKeys: String, CodingKey { case id, name, filter, showsAsTab, description, sortLevels, grouping }

    /// The keys a saved filter could hold when the list had a grouping and an order of its
    /// own: `groupBy`, `starredOnTop` and `groupOrder`. A file that still has them loads, and
    /// they are read and ignored, so the next write leaves them out.
    public static let retiredKeys: Set<String> = ["groupBy", "starredOnTop", "groupOrder"]

    /// `showsAsTab` may be left out, and is then true, as the schema's default says. So may
    /// `description`, `sortLevels` and `grouping`, which a file written before them never has.
    /// A sort or grouping value this app does not have is left out, not refused
    /// (`ListArrangement.read`), and `SavedFilterFile.arrangementNotes` reports it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        filter = try container.decode(PullRequestFilter.self, forKey: .filter)
        showsAsTab = try container.decodeIfPresent(Bool.self, forKey: .showsAsTab) ?? true
        description = try container.decodeIfPresent(String.self, forKey: .description)
        arrangement = try ListArrangement.read(container, sortLevels: .sortLevels, grouping: .grouping).arrangement
    }

    /// The keys a file written before descriptions, sorting and grouping had, in the same form;
    /// the new ones only when set.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(filter, forKey: .filter)
        try container.encode(showsAsTab, forKey: .showsAsTab)
        if let description = Self.cleanDescription(description) { try container.encode(description, forKey: .description) }
        try arrangement.encode(into: &container, sortLevels: .sortLevels, grouping: .grouping)
    }

    /// A description as it is kept: one line, trimmed, or nil when nothing is left.
    public static func cleanDescription(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return line.isEmpty ? nil : line
    }

    /// The description, the sort and the grouping, in plain words: "Sorted by Status, most
    /// urgent first. Not grouped."
    public var arrangementWords: String { arrangement.words }

    /// Everything with Pull Requests' own sort and grouping.
    public static func everything(arranged arrangement: ListArrangement) -> SavedFilter {
        var everything = SavedFilter.everything
        everything.arrangement = arrangement
        return everything
    }

    /// The filter's own id, which no saved filter may take.
    public static let everythingID = "everything"

    /// "Everything": always first, every open pull request, and not among the file's saved
    /// filters. It cannot be renamed, moved, changed or removed.
    public static let everything = SavedFilter(id: everythingID, name: "Everything", filter: .everything)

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

    /// Lowercase letters, digits and hyphens, starting with a letter or digit, and at most 100
    /// characters.
    public static func isValidID(_ id: String) -> Bool {
        guard let first = id.unicodeScalars.first, !id.isEmpty, id.count <= 100 else { return false }
        func allowed(_ c: Unicode.Scalar) -> Bool { ("a"..."z").contains(c) || ("0"..."9").contains(c) }
        return allowed(first) && id.unicodeScalars.allSatisfy { allowed($0) || $0 == "-" }
    }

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
        if let problem = filter.problem() {
            return ("filter.\(problem.path)", problem.message)
        }
        if let problem = arrangement.problem() {
            return problem
        }
        return nil
    }
}

/// `saved-filters.json`: the saved filters in their order. Everything is not among them, because
/// it is always first and its conditions never change.
public struct SavedFilterFile: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1
    public static let fileName = "saved-filters.json"

    public var formatVersion: Int
    public var savedFilters: [SavedFilter]
    /// Pull Requests' own sort and grouping, `pullRequestsList` in the file. Pull Requests is
    /// built in and not among the saved filters, so its arrangement is kept beside them, in the
    /// same file, and travels with the folder. Left out when standard.
    public var pullRequestsList: ListArrangement

    public init(formatVersion: Int = currentFormatVersion, savedFilters: [SavedFilter],
                pullRequestsList: ListArrangement = .standard) {
        self.formatVersion = formatVersion
        self.savedFilters = savedFilters
        self.pullRequestsList = pullRequestsList
    }

    enum CodingKeys: String, CodingKey { case formatVersion, savedFilters, pullRequestsList }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        savedFilters = try container.decode([SavedFilter].self, forKey: .savedFilters)
        pullRequestsList = try container.decodeIfPresent(ListArrangement.self, forKey: .pullRequestsList) ?? .standard
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(savedFilters, forKey: .savedFilters)
        if !pullRequestsList.isStandard { try container.encode(pullRequestsList, forKey: .pullRequestsList) }
    }

    /// `everything`, which held Everything's grouping, Starred on Top and order when the list
    /// had them, is read and ignored, as a saved filter's `SavedFilter.retiredKeys` are.
    public static let retiredKeys: Set<String> = ["everything"]

    /// Everything, with Pull Requests' arrangement, then the saved filters.
    public var filters: [SavedFilter] { [.everything(arranged: pullRequestsList)] + savedFilters }

    /// What a new configuration starts with, and what a folder with no file uses: the two
    /// views the list had before saved filters, so nothing is lost. Both can be changed and
    /// removed like any other.
    public static let defaults = SavedFilterFile(savedFilters: [.needsMyReview, .mine])

    /// The retired keys are allowed with anything in them, and ignored.
    static let shape = JSONKeyCheck.Shape.object([
        "formatVersion": .value,
        "savedFilters": .array(.object([
            "id": .value, "name": .value, "filter": PullRequestFilter.shape, "showsAsTab": .value,
            "description": .value,
        ].merging(ListArrangement.shapes) { $1 }
         .merging(SavedFilter.retiredKeys.map { ($0, JSONKeyCheck.Shape.value) }) { $1 })),
        "pullRequestsList": .object(ListArrangement.shapes),
    ].merging(retiredKeys.map { ($0, JSONKeyCheck.Shape.value) }) { $1 })

    /// Sorted keys and pretty printed, the same bytes on every run.
    public func encoded() throws -> Data {
        var data = try PRInspectorJSON.encoder().encode(self)
        data.append(0x0A)
        return data
    }

    /// Reads the file. Problems name where in the file and what is wrong.
    public static func decode(_ data: Data, fileName: String = fileName) throws(ConfigurationFileError) -> SavedFilterFile {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: shape)
        let file: SavedFilterFile
        do {
            file = try PRInspectorJSON.decoder().decode(SavedFilterFile.self, from: data)
        } catch let error as DecodingError {
            throw ConfigurationFileError.describe(error, fileName: fileName)
        } catch {
            throw ConfigurationFileError(fileName: fileName, problem: error.localizedDescription)
        }
        guard file.formatVersion == currentFormatVersion else {
            throw ConfigurationFileError(fileName: fileName, path: "formatVersion",
                                  problem: "format version \(file.formatVersion) is not one this app reads. It reads version \(currentFormatVersion).")
        }
        if let problem = file.problem() {
            throw ConfigurationFileError(fileName: fileName, path: problem.path, problem: problem.message)
        }
        return file
    }

    /// The sort and grouping values in a file that reading left out or replaced, with where in
    /// the file. Each is a problem with one list, not with the file: the file is used, the list
    /// shows without what could not be read, and `config validate` and Settings name it. Call
    /// it on a file that `decode` read.
    public static func arrangementNotes(_ data: Data) -> [ListArrangement.Note] {
        struct Holder: Decodable {
            var notes: [ListArrangement.Note]
            enum CodingKeys: String, CodingKey { case sortLevels, grouping }
            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                notes = try ListArrangement.read(container, sortLevels: .sortLevels, grouping: .grouping).notes
            }
        }
        struct File: Decodable {
            var savedFilters: [Holder]
            var pullRequestsList: Holder?
        }
        guard let file = try? PRInspectorJSON.decoder().decode(File.self, from: data) else { return [] }
        var notes: [ListArrangement.Note] = []
        for (position, holder) in file.savedFilters.enumerated() {
            notes += holder.notes.map { .init(path: "savedFilters[\(position)].\($0.path)", message: $0.message) }
        }
        notes += (file.pullRequestsList?.notes ?? []).map { .init(path: "pullRequestsList.\($0.path)", message: $0.message) }
        return notes
    }

    /// What is wrong with the list, or nil when it is fine.
    func problem() -> (path: String, message: String)? {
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
