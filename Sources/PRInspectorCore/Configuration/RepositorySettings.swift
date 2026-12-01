import Foundation

// Settings, Repositories (Figma rows F.10 and F.15): the repositories a person has added there,
// each with a switch that watches it in full. A watched repository is in `watchedRepositories`,
// one kept with its switch off in `unwatchedRepositories`, both in `settings.json`. Settings,
// `ctl repositories` and its MCP tools all change them through `ConfigurationStore`.
//
// A repository's shorthand (`shorthands.json`) and its own size breakdown
// (`sizeBreakdownByRepository`) are shown on its page too, and stay where they are kept: taking a
// repository out of the table leaves them as they are.

/// One repository in Settings, Repositories, as `settings.json` holds it.
public struct RepositoryEntry: Codable, Sendable, Hashable, Identifiable {
    /// `owner/name`, spelled as the file has it.
    public var name: String
    /// Whether every open pull request in it is fetched, not only the ones that involve the
    /// signed-in person.
    public var isWatched: Bool

    public init(name: String, isWatched: Bool) {
        self.name = name
        self.isWatched = isWatched
    }

    /// Repositories are matched without regard to case, as GitHub matches them.
    public var id: String { name.lowercased() }

    enum CodingKeys: String, CodingKey {
        case name
        case isWatched = "watched"
    }
}

extension ConfigurationSettings {
    /// Every repository in Settings, Repositories: the watched ones and those kept with watching
    /// off, by name, ignoring case. One in both lists is watched, and is listed once.
    public var repositoryEntries: [RepositoryEntry] {
        var entries: [String: RepositoryEntry] = [:]
        for name in unwatchedRepositories { entries[name.lowercased()] = RepositoryEntry(name: name, isWatched: false) }
        for name in watchedRepositories { entries[name.lowercased()] = RepositoryEntry(name: name, isWatched: true) }
        return entries.values.sorted { $0.id == $1.id ? $0.name < $1.name : $0.id < $1.id }
    }

    /// The repository by name, ignoring case, when Settings, Repositories has it.
    public func repositoryEntry(named name: String) -> RepositoryEntry? {
        let wanted = name.lowercased()
        return repositoryEntries.first { $0.id == wanted }
    }

    /// The breakdown a repository has of its own, by its id, matched without regard to case.
    public func ownSizeBreakdown(for repository: String) -> String? {
        let wanted = repository.lowercased()
        return sizeBreakdownByRepository.first { $0.key.lowercased() == wanted }?.value
    }
}

/// One row of Settings, Repositories: the repository and what the index knows of it. The open
/// count and the last sync come from the index, never the network.
public struct RepositoryRow: Sendable, Hashable, Identifiable {
    public var name: String
    public var isWatched: Bool
    /// Its open pull requests in the index, drafts too. For a repository that is not watched,
    /// these are only the ones that involve the signed-in person.
    public var openCount: Int
    /// When anything in it was last read: the newest of its pull requests' details, or, for a
    /// watched repository while the source is GitHub, the last list pass, which reads it in full.
    /// Nil when nothing has been.
    public var lastSync: Date?
    /// Its own shorthand in `shorthands.json`, if it has one.
    public var shorthand: String?
    /// Its own size breakdown's id, if it has one.
    public var sizeBreakdown: String?

    public init(name: String, isWatched: Bool, openCount: Int = 0, lastSync: Date? = nil,
                shorthand: String? = nil, sizeBreakdown: String? = nil) {
        self.name = name
        self.isWatched = isWatched
        self.openCount = openCount
        self.lastSync = lastSync
        self.shorthand = shorthand
        self.sizeBreakdown = sizeBreakdown
    }

    public var id: String { name.lowercased() }

    /// What the table sorts by.
    public var nameKey: String { name.lowercased() }
    public var lastSyncKey: Date { lastSync ?? .distantPast }
    public var shorthandKey: String { shorthand?.lowercased() ?? "" }
    public var watchedKey: Int { isWatched ? 1 : 0 }

    /// The repository, parsed. Every row has one, since the settings refuse any other name.
    public var repository: Repository? { Repository(fullName: name) }
}

public enum RepositoryTable {
    /// The rows of Settings, Repositories, by name.
    ///
    /// - Parameter listedAt: When the sync last listed the pull requests in full, while the
    ///   source is GitHub. A watched repository is read in full by every list pass, so its last
    ///   sync is at least then. Nil with the mock data.
    public static func rows(settings: ConfigurationSettings, shorthands: Shorthands, pullRequests: [PullRequest],
                            listedAt: Date? = nil) -> [RepositoryRow] {
        var open: [String: Int] = [:]
        var newest: [String: Date] = [:]
        for pr in pullRequests {
            let key = pr.repository.fullName.lowercased()
            if pr.state == .open { open[key, default: 0] += 1 }
            let read = pr.provenance.metadata
            if read.isFetched, read.fetchedAt > newest[key] ?? .distantPast { newest[key] = read.fetchedAt }
        }
        return settings.repositoryEntries.map { entry in
            var lastSync = newest[entry.id]
            if entry.isWatched, let listedAt, listedAt > lastSync ?? .distantPast { lastSync = listedAt }
            return RepositoryRow(name: entry.name, isWatched: entry.isWatched, openCount: open[entry.id] ?? 0,
                                 lastSync: lastSync, shorthand: shorthands.shorthand(.repository, for: entry.name),
                                 sizeBreakdown: settings.ownSizeBreakdown(for: entry.name))
        }
    }

    /// "4 watched of 5", or what is there when none or all are.
    public static func countLine(_ rows: [RepositoryRow]) -> String {
        let watched = rows.count { $0.isWatched }
        switch (rows.count, watched) {
        case (0, _): return "None yet"
        case (1, 1): return "1 repository, watched"
        case (1, _): return "1 repository, not watched"
        case let (all, count) where count == all: return "\(all) repositories, all watched"
        case let (all, 0): return "\(all) repositories, none watched"
        case let (all, count): return "\(count) watched of \(all)"
        }
    }
}
