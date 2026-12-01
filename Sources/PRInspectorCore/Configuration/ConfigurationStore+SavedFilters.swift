import Foundation

/// Adding, changing, moving and removing lists (`SavedFilter` in the code). Each change writes `lists.json`
/// whole, atomically, and records it as one version. Pull Requests is built in and none of these
/// touch it.
extension ConfigurationStore {
    /// Adds a saved filter, last or at `position`: 1 is first after Pull Requests.
    @discardableResult
    public func addSavedFilter(_ saved: SavedFilter, at position: Int? = nil, author: ChangeAuthor) throws(ConfigurationError) -> SavedFilter {
        try changeSavedFilters(author: author, summary: "Added the list \(saved.name)") { (filters) throws(ConfigurationError) in
            if saved.id == SavedFilter.pullRequestsID {
                throw ConfigurationError("Pull Requests is built in and always first, with the id \(SavedFilter.pullRequestsID). Pick another id.")
            }
            if filters.contains(where: { $0.id == saved.id }) {
                throw ConfigurationError("A list with the id \"\(saved.id)\" already exists. Pick another id, or change that one.")
            }
            try Self.check(saved)
            let index = try Self.index(for: position ?? filters.count + 1, count: filters.count + 1)
            filters.insert(saved, at: index)
        }
        return saved
    }

    /// Changes one saved filter. The change may give it a new id, as long as no other filter has
    /// it. Pull Requests is built in, and a change to it is refused.
    @discardableResult
    public func changeSavedFilter(id: String, author: ChangeAuthor,
                                  _ change: (inout SavedFilter) -> Void) throws(ConfigurationError) -> SavedFilter {
        if id == SavedFilter.pullRequestsID {
            throw ConfigurationError("Pull Requests is built in: its name, conditions and place cannot change, only its sort, grouping and columns.")
        }
        var changed: SavedFilter?
        try changeSavedFilters(author: author, summary: nil) { (filters) throws(ConfigurationError) in
            let index = try Self.existing(id, in: filters)
            var saved = filters[index]
            change(&saved)
            if saved.id != id, filters.contains(where: { $0.id == saved.id }) {
                throw ConfigurationError("A list with the id \"\(saved.id)\" already exists. Pick another id.")
            }
            try Self.check(saved)
            filters[index] = saved
            changed = saved
        } summarize: { before, after in
            guard let old = before.first(where: { $0.id == id }), let new = changed else { return "Changed the list \(id)" }
            return Self.describeChange(from: old, to: new)
        }
        return changed!
    }

    /// Moves a saved filter to `position`: 1 is first after Pull Requests.
    public func moveSavedFilter(id: String, to position: Int, author: ChangeAuthor) throws(ConfigurationError) {
        var name = id
        try changeSavedFilters(author: author, summary: nil) { (filters) throws(ConfigurationError) in
            let from = try Self.existing(id, in: filters)
            let to = try Self.index(for: position, count: filters.count)
            let saved = filters.remove(at: from)
            filters.insert(saved, at: to)
            name = saved.name
        } summarize: { _, _ in
            "Moved the list \(name) to position \(position)"
        }
    }

    /// Removes a saved filter. It stays in History and can be restored.
    public func removeSavedFilter(id: String, author: ChangeAuthor) throws(ConfigurationError) {
        var name = id
        try changeSavedFilters(author: author, summary: nil) { (filters) throws(ConfigurationError) in
            let index = try Self.existing(id, in: filters)
            name = filters[index].name
            filters.remove(at: index)
        } summarize: { _, _ in
            "Removed the list \(name)"
        }
    }

    /// Changes the sort, grouping and columns of Pull Requests, which is built in and keeps them in
    /// `pullRequestsList`, or of a saved filter, by id. Returns the list as it now is.
    @discardableResult
    public func changeListArrangement(id: String, author: ChangeAuthor,
                                      _ change: (inout ListArrangement) throws(ConfigurationError) -> Void) throws(ConfigurationError) -> SavedFilter {
        guard id == SavedFilter.pullRequestsID else {
            // The change is worked out before anything is written, so one it refuses writes
            // nothing. An id that is not there is refused by `changeSavedFilter`, with the ids.
            try prepare(author: author)
            guard var arrangement = snapshot.savedFilters.first(where: { $0.id == id })?.arrangement else {
                return try changeSavedFilter(id: id, author: author) { _ in }
            }
            try change(&arrangement)
            return try changeSavedFilter(id: id, author: author) { [arrangement] saved in saved.arrangement = arrangement }
        }
        var before = ListArrangement.standard, after = ListArrangement.standard
        try changeListsFile(author: author) { (file) throws(ConfigurationError) in
            before = file.pullRequestsList
            try change(&file.pullRequestsList)
            if let problem = file.pullRequestsList.problem() {
                throw ConfigurationError("\(problem.path): \(problem.message).")
            }
            after = file.pullRequestsList
        } summarize: {
            "Pull Requests: " + Self.describeArrangementChange(from: before, to: after).joined(separator: ", ")
        }
        return .everything(arranged: after)
    }

    /// Replaces the whole list in one version, such as after a drag in Settings.
    public func replaceSavedFilters(_ savedFilters: [SavedFilter], author: ChangeAuthor, summary: String) throws(ConfigurationError) {
        try changeSavedFilters(author: author, summary: summary) { (filters) throws(ConfigurationError) in
            filters = savedFilters
        }
    }

    // MARK: Helpers

    /// Reads the folder, refuses when `lists.json` has a problem, changes the list,
    /// checks the result as a file, writes it, and records the change.
    private func changeSavedFilters(author: ChangeAuthor, summary: String?,
                                    _ change: (inout [SavedFilter]) throws(ConfigurationError) -> Void,
                                    summarize: (([SavedFilter], [SavedFilter]) -> String)? = nil) throws(ConfigurationError) {
        var before: [SavedFilter] = []
        var after: [SavedFilter] = []
        try changeListsFile(author: author) { (file) throws(ConfigurationError) in
            before = file.lists
            try change(&file.lists)
            after = file.lists
        } summarize: {
            summary ?? summarize?(before, after) ?? "Changed the lists"
        }
    }

    /// The whole file as it stands, changed, checked, written and recorded as one version.
    private func changeListsFile(author: ChangeAuthor,
                                 _ change: (inout ListsFile) throws(ConfigurationError) -> Void,
                                 summarize: () -> String) throws(ConfigurationError) {
        try prepare(author: author)
        // A saved-filters.json that could not be moved because it has a problem is the lists in
        // use, so a change waits for it to be fixed, as one to a refused lists.json does.
        if let problem = snapshot.problems.first(where: { [ListsFile.fileName, ListsFile.earlierFileName].contains($0.file) && $0.refusesFile }) {
            throw ConfigurationError("\(problem.file) has a problem, so the lists were not changed: \(problem). Fix the file, or restore an earlier version from History.")
        }
        var file = ListsFile(lists: snapshot.savedFilters, pullRequestsList: snapshot.pullRequestsArrangement)
        try change(&file)
        let data: Data
        do { data = try file.encoded() } catch { throw ConfigurationError("Could not encode the lists: \(error)") }
        do throws(ConfigurationFileError) {
            _ = try ListsFile.decode(data)
        } catch {
            throw ConfigurationError(error.description)
        }
        try write(data, to: ListsFile.fileName)
        reload(committingAs: author, summary: summarize())
    }

    private static func check(_ saved: SavedFilter) throws(ConfigurationError) {
        if let problem = saved.problem() {
            throw ConfigurationError("\(problem.path): \(problem.message).".replacingOccurrences(of: "..", with: "."))
        }
    }

    private static func existing(_ id: String, in filters: [SavedFilter]) throws(ConfigurationError) -> Int {
        if id == SavedFilter.pullRequestsID {
            throw ConfigurationError("Pull Requests is built in: it is always first and cannot be renamed, moved or removed, and only its sort, grouping and columns can change.")
        }
        guard let index = filters.firstIndex(where: { $0.id == id }) else {
            let ids = filters.map(\.id)
            throw ConfigurationError("No list has the id \"\(id)\". Lists: \(ids.isEmpty ? "none" : ids.joined(separator: ", ")).")
        }
        return index
    }

    /// A 1-based position after Everything, as a 0-based index into the saved filters.
    private static func index(for position: Int, count: Int) throws(ConfigurationError) -> Int {
        guard (1...max(count, 1)).contains(position) else {
            throw ConfigurationError("The position is from 1, first after Pull Requests, to \(max(count, 1)), not \(position).")
        }
        return position - 1
    }

    static func describeChange(from old: SavedFilter, to new: SavedFilter) -> String {
        var parts: [String] = []
        if old.name != new.name { parts.append("renamed it \(new.name)") }
        if old.id != new.id { parts.append("gave it the id \(new.id)") }
        if old.filter != new.filter { parts.append("changed its conditions") }
        let oldDescription = SavedFilter.cleanDescription(old.description), newDescription = SavedFilter.cleanDescription(new.description)
        if oldDescription != newDescription {
            parts.append(newDescription == nil ? "removed its description" : oldDescription == nil ? "gave it a description" : "changed its description")
        }
        if old.arrangement != new.arrangement {
            parts += describeArrangementChange(from: old.arrangement, to: new.arrangement)
        }
        let what = parts.isEmpty ? "changed nothing" : parts.joined(separator: ", ")
        return "List \(old.name): \(what)"
    }

    /// "sorted it by Status, most urgent first", "grouped it by Repository, in name order,
    /// starting open", "turned off the Size column", or "changed nothing".
    static func describeArrangementChange(from old: ListArrangement, to new: ListArrangement) -> [String] {
        var parts: [String] = []
        if old.sortLevels != new.sortLevels {
            parts.append(new.sortLevels.isEmpty ? "sorted it \(ListArrangement.fallbackWords) again"
                         : "sorted it by " + new.sortLevels.map(\.words).joined(separator: ", then "))
        }
        if old.grouping != new.grouping {
            parts.append(new.grouping.isGrouped ? "grouped it by \(new.grouping.by.title), \(new.grouping.order.words), starting \(new.grouping.startsOpen ? "open" : "closed")"
                         : "stopped grouping it")
        }
        let turnedOff = new.hiddenColumns.subtracting(old.hiddenColumns), turnedOn = old.hiddenColumns.subtracting(new.hiddenColumns)
        if !turnedOff.isEmpty {
            parts.append("turned off the \(PullRequestTableColumn.words(turnedOff)) column\(turnedOff.count == 1 ? "" : "s")")
        }
        if !turnedOn.isEmpty {
            parts.append("turned on the \(PullRequestTableColumn.words(turnedOn)) column\(turnedOn.count == 1 ? "" : "s")")
        }
        return parts.isEmpty ? ["changed nothing"] : parts
    }
}
