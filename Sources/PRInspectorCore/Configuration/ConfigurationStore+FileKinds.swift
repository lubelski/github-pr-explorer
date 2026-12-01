import Foundation

/// The kinds of file and the size breakdowns: which breakdown the Size column shows, a setting
/// in `settings.json`, and the kinds and breakdowns themselves, in `file-kinds.json`. Settings,
/// `ctl size-breakdowns`, `ctl file-kinds` and their MCP tools all change them through here.
extension ConfigurationStore {
    // MARK: Which breakdown shows

    /// Chooses the size breakdown for every repository, or, with `repository`, for that one.
    /// Returns what changed, in a sentence.
    @discardableResult
    public func chooseSizeBreakdown(_ id: String, for repository: String? = nil, author: ChangeAuthor) throws(ConfigurationError) -> String {
        guard let repository else { return try set(key: "sizeBreakdown", value: id, author: author) }
        try prepare(author: author)
        let name = repository.trimmingCharacters(in: .whitespaces)
        guard Repository(fullName: name) != nil, Repository.isPlainName(name) else {
            throw ConfigurationError("\"\(repository)\" is not a repository written as owner/name, such as acme/api.")
        }
        let breakdown = try breakdown(id)
        let existing = snapshot.settings.sizeBreakdownByRepository.keys.first { $0.lowercased() == name.lowercased() }
        let summary = "\(existing ?? name) shows \(breakdown.name) in the Size column"
        try updateSettings(author: author, summary: summary) { settings in
            // The repository keeps the spelling it was first written with.
            settings.sizeBreakdownByRepository[existing ?? name] = breakdown.id
        }
        return summary
    }

    /// Takes away a repository's own size breakdown, so it shows the one for every repository.
    @discardableResult
    public func clearSizeBreakdown(for repository: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let name = repository.trimmingCharacters(in: .whitespaces)
        let everywhere = snapshot.sizeBreakdownEverywhere.name
        guard let existing = snapshot.settings.sizeBreakdownByRepository.keys.first(where: { $0.lowercased() == name.lowercased() }) else {
            throw ConfigurationError("\(name) has no size breakdown of its own. It shows \(everywhere), as every repository does.")
        }
        let summary = "\(existing) shows \(everywhere) in the Size column, as every repository does"
        try updateSettings(author: author, summary: summary) { settings in
            settings.sizeBreakdownByRepository[existing] = nil
        }
        return summary
    }

    /// A breakdown the kinds file has, by id, or an error that lists those it has.
    private func breakdown(_ id: String) throws(ConfigurationError) -> SizeBreakdown {
        let kinds = snapshot.fileKinds
        if let breakdown = kinds.breakdown(id: id) { return breakdown }
        if id == FileKindsFile.totalOnlyID { return .totalOnly }
        throw ConfigurationError("There is no size breakdown \"\(id)\". Breakdowns: \(kinds.breakdowns.map(\.id).joined(separator: ", ")).")
    }

    // MARK: The breakdowns

    /// Adds a size breakdown, or replaces the one with its id. A new one goes last, or at
    /// `position` (1 is first). A replaced one stays where it was unless `position` is given.
    @discardableResult
    public func defineSizeBreakdown(_ breakdown: SizeBreakdown, position: Int? = nil, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try updateFileKinds(author: author) { (file) throws(ConfigurationError) in
            let existing = file.breakdowns.firstIndex { $0.id == breakdown.id }
            if let existing { file.breakdowns.remove(at: existing) }
            let at = try Self.index(position, count: file.breakdowns.count, what: "breakdown") ?? existing ?? file.breakdowns.count
            file.breakdowns.insert(breakdown, at: at)
            return existing == nil ? "Added the size breakdown \(breakdown.name)" : "Changed the size breakdown \(breakdown.name)"
        }
    }

    /// Removes a size breakdown. One in use, for every repository or for one, is refused.
    @discardableResult
    public func removeSizeBreakdown(id: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let settings = snapshot.settings
        if settings.sizeBreakdown == id {
            throw ConfigurationError("The size breakdown \(id) is in use for every repository. Choose another first, with `size-breakdowns use`.")
        }
        let users = settings.sizeBreakdownByRepository.filter { $0.value == id }.keys.sorted()
        if !users.isEmpty {
            throw ConfigurationError("The size breakdown \(id) is in use for \(users.joined(separator: ", ")). Choose another for \(users.count == 1 ? "it" : "them") first.")
        }
        return try updateFileKinds(author: author) { (file) throws(ConfigurationError) in
            guard let found = file.breakdowns.first(where: { $0.id == id }) else {
                throw ConfigurationError("There is no size breakdown \"\(id)\". Breakdowns: \(file.breakdowns.map(\.id).joined(separator: ", ")).")
            }
            file.breakdowns.removeAll { $0.id == id }
            return "Removed the size breakdown \(found.name)"
        }
    }

    // MARK: The kinds

    /// Adds a kind of file, or replaces the one with its id. A new one goes first, so its paths
    /// are tried before the others', or at `position` (1 is first). A replaced one stays where it
    /// was unless `position` is given. Kinds are tried from the top, so where a kind is decides
    /// which files are it.
    @discardableResult
    public func defineFileKind(_ kind: FileKind, position: Int? = nil, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try updateFileKinds(author: author) { (file) throws(ConfigurationError) in
            let existing = file.kinds.firstIndex { $0.id == kind.id }
            if let existing { file.kinds.remove(at: existing) }
            let at = try Self.index(position, count: file.kinds.count, what: "kind") ?? existing ?? 0
            file.kinds.insert(kind, at: at)
            return existing == nil ? "Added the kind of file \(kind.name)" : "Changed the kind of file \(kind.name)"
        }
    }

    /// Removes a kind of file. One a breakdown lists is refused.
    @discardableResult
    public func removeFileKind(id: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try updateFileKinds(author: author) { (file) throws(ConfigurationError) in
            guard let found = file.kinds.first(where: { $0.id == id }) else {
                throw ConfigurationError("There is no kind of file \"\(id)\". Kinds: \(file.kinds.map(\.id).joined(separator: ", ")).")
            }
            let users = file.breakdowns.filter { $0.kinds.contains(id) }.map(\.id)
            if !users.isEmpty {
                throw ConfigurationError("The size \(users.count == 1 ? "breakdown" : "breakdowns") \(users.joined(separator: ", ")) \(users.count == 1 ? "lists" : "list") the kind \(id). Take it out of \(users.count == 1 ? "that breakdown" : "them") first.")
            }
            guard file.kinds.count > 1 else {
                throw ConfigurationError("\(found.name) is the only kind of file. Keep at least one: every file no kind matches is the last kind.")
            }
            file.kinds.removeAll { $0.id == id }
            // The display order only shows kinds, so it lets this one go.
            file.displayOrder?.removeAll { $0 == id }
            return "Removed the kind of file \(found.name)"
        }
    }

    /// Sets the order the pull request window shows the kinds in, by their ids. Kinds left out
    /// come after, in the order they are tried. Nil goes back to the shipped order. It changes no
    /// file's kind.
    @discardableResult
    public func setFileKindDisplayOrder(_ ids: [String]?, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try updateFileKinds(author: author) { (file) throws(ConfigurationError) in
            file.displayOrder = ids
            let names = file.displayKinds.map(\.name).joined(separator: ", ")
            return ids == nil ? "The pull request window shows the kinds of file in the shipped order, \(names)"
                : "The pull request window shows the kinds of file as \(names)"
        }
    }

    // MARK: Writing file-kinds.json

    /// Where `position` (1 is first) puts an item among `count` others, or nil when none is given.
    private static func index(_ position: Int?, count: Int, what: String) throws(ConfigurationError) -> Int? {
        guard let position else { return nil }
        guard (1...(count + 1)).contains(position) else {
            throw ConfigurationError("The position of a \(what) is from 1 to \(count + 1), not \(position).")
        }
        return position - 1
    }

    /// Changes `file-kinds.json`, from the shipped kinds and breakdowns when it is missing, checks
    /// the result as a file is checked, writes it, and records the change.
    ///
    /// It refuses when `file-kinds.json` on disk has a problem, so a hand edit that is being fixed
    /// is never overwritten.
    private func updateFileKinds(author: ChangeAuthor, _ change: (inout FileKindsFile) throws(ConfigurationError) -> String) throws(ConfigurationError) -> String {
        try prepare(author: author)
        if let problem = snapshot.problems.first(where: { $0.file == FileKindsFile.fileName && $0.refusesFile }) {
            throw ConfigurationError("\(FileKindsFile.fileName) has a problem, so it was not changed: \(problem). Fix the file, or restore an earlier version from History.")
        }
        var file = (try? Data(contentsOf: fileKindsURL)).flatMap { try? FileKindsFile.decode($0) } ?? .defaults
        let summary = try change(&file)
        let data: Data
        do { data = try file.encoded() } catch { throw ConfigurationError("Could not encode the kinds of file: \(error)") }
        do throws(ConfigurationFileError) {
            _ = try FileKindsFile.decode(data)
        } catch {
            throw ConfigurationError(error.problem.prefix(1).uppercased() + error.problem.dropFirst() + (error.path.isEmpty ? "." : " (at \(error.path))."))
        }
        try write(data, to: FileKindsFile.fileName)
        reload(committingAs: author, summary: summary)
        return summary
    }
}
