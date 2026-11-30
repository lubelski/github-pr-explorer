import Foundation
import GitHubPRExplorerCore

/// Where the main window writes stars, and a repository to watch. `ConfigurationModel` is the
/// one the app uses, so every change lands in the configuration folder through
/// `ConfigurationStore`, is kept in History as made by the main window, and comes back to the
/// window through `AppModel.apply`.
@MainActor
protocol StarStore: AnyObject {
    /// Each returns whether the change was made. A refused change is logged and beeps.
    @discardableResult func setStarred(_ kind: StarKind, _ target: String, _ starred: Bool, fromSettings: Bool) -> Bool
    /// Adds a repository to `watchedRepositories`, so every open pull request in it is synced.
    @discardableResult func watchRepository(_ fullName: String) -> Bool
    /// Moves a star to a position in `stars.json`, 1 first, as a drag of the favorites does.
    @discardableResult func moveStar(_ star: Star, to position: Int) -> Bool
}

/// Stars in the window: a star is a fact about a thing, so the list, the menus and Settings
/// all read the same `stars`.
extension AppModel {
    /// Whether the window can change stars at all.
    var canChangeStars: Bool { starStore != nil }

    func isStarred(_ repository: Repository) -> Bool { stars.isStarred(repository) }

    /// A starred repository that `watchedRepositories` leaves out, while pull requests come
    /// from GitHub. Starring never changes what is synced, so only the pull requests that
    /// involve the person come from it. With the mock data nothing is flagged.
    func isStarredButNotWatched(_ repository: Repository) -> Bool {
        guard pullRequestsComeFromGitHub, isStarred(repository) else { return false }
        return !watchedRepositories.contains { $0.lowercased() == repository.fullName.lowercased() }
    }

    /// A click on a repository's star, or Star and Unstar in a menu.
    @discardableResult
    func setStarred(_ repository: Repository, _ starred: Bool) -> Bool {
        starStore?.setStarred(.repository, repository.fullName, starred, fromSettings: false) ?? false
    }

    func toggleStar(_ repository: Repository) {
        setStarred(repository, !isStarred(repository))
    }

    /// Watch Repository in the "Starred, not watched" popover.
    @discardableResult
    func watch(_ repository: Repository) -> Bool {
        starStore?.watchRepository(repository.fullName) ?? false
    }
}
