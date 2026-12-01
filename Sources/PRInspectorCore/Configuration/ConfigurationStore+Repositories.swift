import Foundation

/// Settings, Repositories: which repositories it lists, and which of them are watched in full.
/// Settings, `ctl repositories` and its MCP tools all change them through here, so the three
/// agree. See `RepositoryEntry`.
extension ConfigurationStore {
    /// Watches a repository in full, or keeps it in Settings, Repositories with watching off.
    /// Adds it when it is not there. Returns what changed, in a sentence, and changes nothing
    /// when it is already so.
    @discardableResult
    public func setRepositoryWatched(_ repository: String, _ watched: Bool, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let name = try Self.plainRepositoryName(repository)
        let settings = snapshot.settings
        let existing = settings.repositoryEntry(named: name)
        let spelled = existing?.name ?? name
        // Already so, and in one list only: nothing to write.
        let inBoth = settings.watchedRepositories.contains { $0.lowercased() == name.lowercased() }
            && settings.unwatchedRepositories.contains { $0.lowercased() == name.lowercased() }
        if let existing, existing.isWatched == watched, !inBoth {
            return watched ? "\(spelled) is already watched in full" : "\(spelled) is already kept with watching off"
        }
        let summary: String = switch (existing == nil, watched) {
        case (true, true): "Added \(spelled) to Settings, Repositories, watched in full"
        case (true, false): "Added \(spelled) to Settings, Repositories, with watching off"
        case (false, true): "Watch \(spelled) in full"
        case (false, false): "Stopped watching \(spelled) in full. It stays in Settings, Repositories"
        }
        try updateSettings(author: author, summary: summary) { settings in
            let key = spelled.lowercased()
            if watched {
                settings.unwatchedRepositories.removeAll { $0.lowercased() == key }
                if !settings.watchedRepositories.contains(where: { $0.lowercased() == key }) { settings.watchedRepositories.append(spelled) }
            } else {
                settings.watchedRepositories.removeAll { $0.lowercased() == key }
                if !settings.unwatchedRepositories.contains(where: { $0.lowercased() == key }) { settings.unwatchedRepositories.append(spelled) }
            }
        }
        return summary
    }

    /// Takes a repository out of Settings, Repositories: it is no longer watched, and no longer
    /// listed. Its shorthand and its own size breakdown are left as they are. Returns what
    /// changed, in a sentence.
    @discardableResult
    public func removeRepository(_ repository: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let name = repository.trimmingCharacters(in: .whitespaces)
        guard let existing = snapshot.settings.repositoryEntry(named: name) else {
            throw ConfigurationError("\(name) is not in Settings, Repositories. `repositories list` lists them.")
        }
        let summary = existing.isWatched
            ? "Removed \(existing.name) from Settings, Repositories. It is no longer watched in full"
            : "Removed \(existing.name) from Settings, Repositories"
        try updateSettings(author: author, summary: summary) { settings in
            settings.watchedRepositories.removeAll { $0.lowercased() == existing.id }
            settings.unwatchedRepositories.removeAll { $0.lowercased() == existing.id }
        }
        return summary
    }

    /// `owner/name`, trimmed and checked.
    static func plainRepositoryName(_ text: String) throws(ConfigurationError) -> String {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard Repository(fullName: name) != nil, Repository.isPlainName(name) else {
            throw ConfigurationError("\"\(text)\" is not a repository written as owner/name, such as acme/api.")
        }
        return name
    }
}
