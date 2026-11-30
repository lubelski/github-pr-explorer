import Foundation

/// Starring, unstarring and moving stars. Each change writes `stars.json` whole, atomically,
/// and records it as one version, so moving a favorite is one write and one version.
///
/// Starring never changes what is synced: `watchedRepositories` in `settings.json` does that,
/// and stays apart.
extension ConfigurationStore {
    /// Stars a thing, last or at `position` (1 is first). Starring a thing already starred
    /// changes nothing and says so. A saved filter must exist, Everything included, so a typo
    /// is caught. A repository need not be in the index yet. Returns what happened, in a
    /// sentence.
    @discardableResult
    public func addStar(_ kind: StarKind, _ target: String, at position: Int? = nil,
                        author: ChangeAuthor) throws(ConfigurationError) -> String {
        let identity = try Self.checkedIdentity(kind, target)
        try prepare(author: author)
        if kind == .savedFilter, snapshot.filter(id: identity) == nil {
            let ids = snapshot.filters.map(\.id).joined(separator: ", ")
            throw ConfigurationError("No saved filter has the id \"\(identity)\". Saved filters: \(ids).")
        }
        if let existing = snapshot.stars.entries.first(where: { $0.id == Star.key(kind, identity) }) {
            return "\(Self.describe(existing)) is already starred"
        }
        let star = Star(kind: kind, target: identity)
        let summary = "Starred \(Self.describe(star))"
        try changeStars(author: author, summary: summary) { (stars) throws(ConfigurationError) in
            let index = try Self.index(for: position ?? stars.count + 1, count: stars.count + 1)
            stars.insert(star, at: index)
        }
        return summary
    }

    /// Takes a star away. The thing itself is left as it is.
    @discardableResult
    public func removeStar(_ kind: StarKind, _ target: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        let identity = kind.normalizedIdentity(target)
        var summary = ""
        try changeStars(author: author, summary: nil) { (stars) throws(ConfigurationError) in
            let index = try Self.existing(kind, identity, in: stars)
            summary = "Unstarred \(Self.describe(stars[index]))"
            stars.remove(at: index)
        } summarize: { summary }
        return summary
    }

    /// Stars or unstars, for a click on a star. Returns what happened, in a sentence.
    @discardableResult
    public func setStarred(_ kind: StarKind, _ target: String, _ starred: Bool, author: ChangeAuthor) throws(ConfigurationError) -> String {
        if starred { return try addStar(kind, target, author: author) }
        let identity = kind.normalizedIdentity(target)
        if !(exists ? reload() : snapshot).stars.contains(kind, identity) { return "\(identity) is not starred" }
        return try removeStar(kind, identity, author: author)
    }

    /// Moves a star to `position`: 1 is first.
    @discardableResult
    public func moveStar(_ kind: StarKind, _ target: String, to position: Int, author: ChangeAuthor) throws(ConfigurationError) -> String {
        let identity = kind.normalizedIdentity(target)
        var summary = ""
        try changeStars(author: author, summary: nil) { (stars) throws(ConfigurationError) in
            let from = try Self.existing(kind, identity, in: stars)
            let to = try Self.index(for: position, count: stars.count)
            let star = stars.remove(at: from)
            stars.insert(star, at: to)
            summary = "Moved the star on \(Self.describe(star)) to position \(position)"
        } summarize: { summary }
        return summary
    }

    /// Replaces the whole list in one version, such as after a drag of the favorites.
    public func replaceStars(_ stars: [Star], author: ChangeAuthor, summary: String) throws(ConfigurationError) {
        try changeStars(author: author, summary: summary) { (list) throws(ConfigurationError) in list = stars }
    }

    /// When a saved filter's id changes, its star follows it, in the same version as the
    /// change. Writes `stars.json` only: the caller records the version. Does nothing when the
    /// filter has no star or `stars.json` has a problem.
    func moveSavedFilterStar(from old: String, to new: String) throws(ConfigurationError) {
        guard old != new, snapshot.stars.isStarred(savedFilter: old),
              !snapshot.problems.contains(where: { $0.file == StarsFile.fileName && $0.refusesFile }) else { return }
        var stars = snapshot.stars.entries
        guard let index = stars.firstIndex(where: { $0.id == Star.key(.savedFilter, old) }) else { return }
        stars[index].target = new
        try writeStars(stars)
    }

    // MARK: Helpers

    /// Reads the folder, refuses when `stars.json` has a problem, changes the list, checks the
    /// result as a file, writes it, and records the change.
    private func changeStars(author: ChangeAuthor, summary: String?,
                             _ change: (inout [Star]) throws(ConfigurationError) -> Void,
                             summarize: (() -> String)? = nil) throws(ConfigurationError) {
        try prepare(author: author)
        if let problem = snapshot.problems.first(where: { $0.file == StarsFile.fileName && $0.refusesFile }) {
            throw ConfigurationError("\(StarsFile.fileName) has a problem, so it was not changed: \(problem). Fix the file, or restore an earlier version from History.")
        }
        var stars = snapshot.stars.entries
        try change(&stars)
        try writeStars(stars)
        reload(committingAs: author, summary: summary ?? summarize?() ?? "Changed the stars")
    }

    private func writeStars(_ stars: [Star]) throws(ConfigurationError) {
        let data: Data
        do { data = try StarsFile(stars: stars).encoded() } catch { throw ConfigurationError("Could not encode the stars: \(error)") }
        do throws(LayoutFileError) {
            _ = try StarsFile.decode(data)
        } catch {
            throw ConfigurationError(error.description)
        }
        try write(data, to: StarsFile.fileName)
    }

    private static func checkedIdentity(_ kind: StarKind, _ target: String) throws(ConfigurationError) -> String {
        let identity = kind.normalizedIdentity(target)
        guard kind.isValidIdentity(identity) else {
            throw ConfigurationError("\"\(target)\" is not \(kind.identityDescription).")
        }
        return identity
    }

    private static func existing(_ kind: StarKind, _ identity: String, in stars: [Star]) throws(ConfigurationError) -> Int {
        guard let index = stars.firstIndex(where: { $0.id == Star.key(kind, identity) }) else {
            throw ConfigurationError("\(identity) is not starred.")
        }
        return index
    }

    /// A 1-based position as a 0-based index.
    private static func index(for position: Int, count: Int) throws(ConfigurationError) -> Int {
        guard (1...max(count, 1)).contains(position) else {
            throw ConfigurationError("The position is from 1, first, to \(max(count, 1)), not \(position).")
        }
        return position - 1
    }

    /// "acme/api", or "the saved filter needs-my-review".
    static func describe(_ star: Star) -> String {
        switch star.kind {
        case .repository: star.target
        case .savedFilter: "the saved filter \(star.target)"
        }
    }
}
