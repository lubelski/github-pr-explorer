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
    /// How its pull requests are sorted and grouped, and the table's columns it turns off.
    /// `sortLevels`, `grouping` and `hiddenColumns` in the file. Everything's is
    /// `ListsFile.pullRequestsList`.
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

    enum CodingKeys: String, CodingKey { case id, name, filter, showsAsTab, description, sortLevels, grouping, hiddenColumns }

    /// The keys a saved filter could hold when the list had a grouping and an order of its
    /// own: `groupBy`, `starredOnTop` and `groupOrder`. A file that still has them loads, and
    /// they are read and ignored, so the next write leaves them out.
    public static let retiredKeys: Set<String> = ["groupBy", "starredOnTop", "groupOrder"]

    /// `showsAsTab` may be left out, and is then true, as the schema's default says. So may
    /// `description`, `sortLevels`, `grouping` and `hiddenColumns`, which a file written before
    /// them never has: such a list shows every column. A sort, grouping or column this app does
    /// not have is left out, not refused (`ListArrangement.read`), and
    /// `ListsFile.arrangementNotes` reports it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        filter = try container.decode(PullRequestFilter.self, forKey: .filter)
        showsAsTab = try container.decodeIfPresent(Bool.self, forKey: .showsAsTab) ?? true
        description = try container.decodeIfPresent(String.self, forKey: .description)
        arrangement = try ListArrangement.read(container, sortLevels: .sortLevels, grouping: .grouping,
                                               hiddenColumns: .hiddenColumns).arrangement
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
        try arrangement.encode(into: &container, sortLevels: .sortLevels, grouping: .grouping, hiddenColumns: .hiddenColumns)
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

    /// The id of Pull Requests, the built-in first row, which no list may take. The command
    /// line and MCP name Pull Requests by it, and the main window remembers it.
    public static let pullRequestsID = "pull-requests"

    /// The id Pull Requests had until 2026-11-29. Only `MainWindowSelection.remembered` reads it,
    /// to carry a window state an earlier release wrote. It is not reserved: a list may take it.
    public static let earlierPullRequestsID = "everything"

    /// Pull Requests: always first, every open pull request, and not among the file's lists. It
    /// cannot be renamed, moved, changed or removed; only its sort, grouping and columns can
    /// change.
    public static let everything = SavedFilter(id: pullRequestsID, name: "Pull Requests", filter: .everything)

    /// "Needs my review", the same pull requests as the list's fixed view of that name.
    public static let needsMyReview = SavedFilter(
        id: "needs-my-review", name: "Needs my review",
        filter: PullRequestFilter([FilterCondition(field: .review, values: [FilterValues.waitingOnMe])]))

    /// "Mine", the same pull requests as the list's fixed view of that name.
    public static let mine = SavedFilter(
        id: "mine", name: "Mine",
        filter: PullRequestFilter([FilterCondition(field: .author, values: [FilterValues.me])]))

    /// True for Pull Requests, which is built in.
    public var isPullRequests: Bool { id == Self.pullRequestsID }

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

    /// What is wrong with the list, with where in it, or nil when it is fine.
    public func problem() -> (path: String, message: String)? {
        if !Self.isValidID(id) {
            return ("id", "\"\(id)\" cannot be a list's id. Use lowercase letters, digits and hyphens, such as \"blocked-in-api\".")
        }
        if id == Self.pullRequestsID {
            return ("id", "\"\(Self.pullRequestsID)\" is the id of Pull Requests, which is built in. Pick another id.")
        }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ("name", "a list needs a name")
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

/// `lists.json`: the lists of the navigation list, in their order, under `lists`. Pull Requests
/// is not among them, because it is always first and its conditions never change.
///
/// Until 2026-11-29 the file was `saved-filters.json`, with the lists under `savedFilters`
/// (`earlierFileName`, `earlierListsKey`). `ConfigurationStore.moveEarlierListsFile` moves such a
/// file once; until it has, the store reads it with `decodeEarlier`.
public struct ListsFile: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1
    public static let fileName = "lists.json"
    /// The file's name until 2026-11-29.
    public static let earlierFileName = "saved-filters.json"
    /// The lists' key in the file until 2026-11-29.
    public static let earlierListsKey = "savedFilters"
    /// The schema's file name, and the one it had until 2026-11-29, as a `$schema` link may name them.
    public static let schemaFileName = "lists.schema.json"
    public static let earlierSchemaFileName = "saved-filters.schema.json"

    public var formatVersion: Int
    public var lists: [SavedFilter]
    /// Pull Requests' own sort, grouping and columns, `pullRequestsList` in the file. Pull
    /// Requests is built in and not among the lists, so its arrangement is kept beside them, in
    /// the same file, and travels with the folder. Left out when standard.
    public var pullRequestsList: ListArrangement

    public init(formatVersion: Int = currentFormatVersion, lists: [SavedFilter],
                pullRequestsList: ListArrangement = .standard) {
        self.formatVersion = formatVersion
        self.lists = lists
        self.pullRequestsList = pullRequestsList
    }

    enum CodingKeys: String, CodingKey { case formatVersion, lists, pullRequestsList }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        lists = try container.decode([SavedFilter].self, forKey: .lists)
        pullRequestsList = try container.decodeIfPresent(ListArrangement.self, forKey: .pullRequestsList) ?? .standard
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(formatVersion, forKey: .formatVersion)
        try container.encode(lists, forKey: .lists)
        if !pullRequestsList.isStandard { try container.encode(pullRequestsList, forKey: .pullRequestsList) }
    }

    /// `everything`, which held the first row's grouping, Starred on Top and order when the list
    /// had them, is read and ignored, as a list's `SavedFilter.retiredKeys` are.
    public static let retiredKeys: Set<String> = ["everything"]

    /// Pull Requests, with its arrangement, then the lists.
    public var filters: [SavedFilter] { [.everything(arranged: pullRequestsList)] + lists }

    /// What a new configuration starts with, and what a folder with no file uses: the two
    /// views the list had before saved lists, so nothing is lost. Both can be changed and
    /// removed like any other.
    public static let defaults = ListsFile(lists: [.needsMyReview, .mine])

    /// The retired keys are allowed with anything in them, and ignored.
    static let shape = JSONKeyCheck.Shape.object([
        "formatVersion": .value,
        "lists": .array(.object([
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
    public static func decode(_ data: Data, fileName: String = fileName) throws(ConfigurationFileError) -> ListsFile {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: shape)
        let file: ListsFile
        do {
            file = try PRInspectorJSON.decoder().decode(ListsFile.self, from: data)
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

    // MARK: The earlier file

    /// `saved-filters.json` as it was until 2026-11-29, rewritten in today's form.
    public struct EarlierConversion: Sendable, Hashable {
        /// The file as `lists.json` holds it.
        public var data: Data
        /// A list whose id was `pull-requests`, which is now the id of Pull Requests, by its old
        /// id, with the id it was given. Empty almost always.
        public var renamedIDs: [String: String]
    }

    /// The same JSON object with `savedFilters` renamed `lists`, and a `$schema` link that names
    /// the earlier schema pointed at today's. Every other key is kept as it is, including the
    /// retired ones nothing reads. A list with the id `pull-requests`, which a list could take
    /// until that became the id of Pull Requests, is given another (`renamedIDs`). Nil when the
    /// text is not a JSON object with `savedFilters` and no `lists`, so there is nothing to rename.
    public static func convertingEarlier(_ data: Data) -> EarlierConversion? {
        guard var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var lists = object[earlierListsKey], object["lists"] == nil else { return nil }
        var renamed: [String: String] = [:]
        if var items = lists as? [Any] {
            let ids = items.compactMap { ($0 as? [String: Any])?["id"] as? String }
            for (position, item) in items.enumerated() {
                guard var list = item as? [String: Any], list["id"] as? String == SavedFilter.pullRequestsID else { continue }
                let given = SavedFilter.id(forName: SavedFilter.pullRequestsID, taken: ids + Array(renamed.values))
                list["id"] = given
                items[position] = list
                renamed[SavedFilter.pullRequestsID] = given
            }
            lists = items
        }
        object.removeValue(forKey: earlierListsKey)
        object["lists"] = lists
        if let link = object[JSONKeyCheck.schemaKey] as? String, link.hasSuffix(earlierSchemaFileName) {
            object[JSONKeyCheck.schemaKey] = String(link.dropLast(earlierSchemaFileName.count)) + schemaFileName
        }
        return serialized(object).map { EarlierConversion(data: $0, renamedIDs: renamed) }
    }

    /// A JSON object as the move writes it: sorted keys, pretty printed, slashes unescaped, and a
    /// newline at the end, as `encoded()` writes.
    static func serialized(_ object: [String: Any]) -> Data? {
        guard var data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        data.append(0x0A)
        return data
    }

    /// Reads `saved-filters.json` as it was until 2026-11-29. Problems name that file, and where
    /// in it as it is written, under `savedFilters`.
    public static func decodeEarlier(_ data: Data) throws(ConfigurationFileError) -> ListsFile {
        guard let converted = convertingEarlier(data)?.data else {
            // Not JSON, or no savedFilters: let the reader say what is wrong, in the earlier
            // file's own terms.
            if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], object[earlierListsKey] == nil {
                if object["lists"] != nil {
                    throw ConfigurationFileError(fileName: earlierFileName, path: "lists",
                                                 problem: "this file is in the form of \(fileName), so it belongs there. In \(earlierFileName) the lists are under \(earlierListsKey)")
                }
                throw ConfigurationFileError(fileName: earlierFileName, path: earlierListsKey, problem: "the key \(earlierListsKey) is missing")
            }
            return try decode(data, fileName: earlierFileName)
        }
        do throws(ConfigurationFileError) {
            return try decode(converted, fileName: earlierFileName)
        } catch {
            throw ConfigurationFileError(fileName: earlierFileName, path: earlierPath(error.path), problem: error.problem)
        }
    }

    /// A path in today's form, `lists[0].id`, as the earlier file writes it, `savedFilters[0].id`.
    static func earlierPath(_ path: String) -> String {
        path == "lists" || path.hasPrefix("lists[") || path.hasPrefix("lists.")
            ? earlierListsKey + path.dropFirst("lists".count) : path
    }

    /// The sort, grouping and column values in a file that reading left out or replaced, with
    /// where in the file. Each is a problem with one list, not with the file: the file is used, the list
    /// shows without what could not be read, and `config validate` and Settings name it. Call
    /// it on a file that `decode` read.
    public static func arrangementNotes(_ data: Data) -> [ListArrangement.Note] {
        struct Holder: Decodable {
            var notes: [ListArrangement.Note]
            enum CodingKeys: String, CodingKey { case sortLevels, grouping, hiddenColumns }
            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                notes = try ListArrangement.read(container, sortLevels: .sortLevels, grouping: .grouping,
                                                 hiddenColumns: .hiddenColumns).notes
            }
        }
        struct File: Decodable {
            var lists: [Holder]
            var pullRequestsList: Holder?
        }
        guard let file = try? PRInspectorJSON.decoder().decode(File.self, from: data) else { return [] }
        var notes: [ListArrangement.Note] = []
        for (position, holder) in file.lists.enumerated() {
            notes += holder.notes.map { .init(path: "lists[\(position)].\($0.path)", message: $0.message) }
        }
        notes += (file.pullRequestsList?.notes ?? []).map { .init(path: "pullRequestsList.\($0.path)", message: $0.message) }
        return notes
    }

    /// The same for the earlier file, with its paths under `savedFilters`.
    public static func earlierArrangementNotes(_ data: Data) -> [ListArrangement.Note] {
        guard let converted = convertingEarlier(data)?.data else { return [] }
        return arrangementNotes(converted).map { .init(path: earlierPath($0.path), message: $0.message) }
    }

    /// What is wrong with the lists, or nil when they are fine.
    func problem() -> (path: String, message: String)? {
        var seen: Set<String> = []
        for (position, saved) in lists.enumerated() {
            if let problem = saved.problem() {
                return ("lists[\(position)].\(problem.path)", problem.message)
            }
            if !seen.insert(saved.id).inserted {
                return ("lists[\(position)].id", "two lists have the id \"\(saved.id)\"")
            }
        }
        return nil
    }
}
