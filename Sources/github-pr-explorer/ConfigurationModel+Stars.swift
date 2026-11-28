import GitHubPRExplorerCore

/// Stars, changed from the main window or from Settings, Saved Filters. Each change is one
/// write of `stars.json` and one version in History, through the store.
extension ConfigurationModel: StarStore {
    @discardableResult
    func setStarred(_ kind: StarKind, _ target: String, _ starred: Bool, fromSettings: Bool) -> Bool {
        change { try store.setStarred(kind, target, starred, author: fromSettings ? .settingsWindow : .mainWindow) }
    }

    /// Adds the repository to `watchedRepositories` in `settings.json`, recorded as made by the
    /// main window. One already watched changes nothing.
    @discardableResult
    func watchRepository(_ fullName: String) -> Bool {
        let watched = snapshot.settings.watchedRepositories
        guard !watched.contains(where: { $0.lowercased() == fullName.lowercased() }) else { return true }
        return change { try store.set(key: "watchedRepositories", value: (watched + [fullName]).joined(separator: ","), author: .mainWindow) }
    }

    /// Moves a star, recorded as made by the main window: one write and one version.
    @discardableResult
    func moveStar(_ star: Star, to position: Int) -> Bool {
        change { try store.moveStar(star.kind, star.target, to: position, author: .mainWindow) }
    }
}
