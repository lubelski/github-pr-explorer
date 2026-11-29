import GitHubPRExplorerCore
import SwiftUI

/// Render states for stars: Repositories with starred repositories, the "starred, not watched"
/// mark with its popover, and Settings, Saved Filters with stars. Every state uses a temporary
/// configuration folder of its own.
@MainActor
enum StarPreviews {
    /// A configuration with acme/api, globex/billing and two saved filters starred.
    static func starStore() -> ConfigurationStore {
        let store = SavedFilterPreviews.filterStore()
        for (kind, target) in [(StarKind.repository, "acme/api"), (.repository, "globex/billing"),
                               (.savedFilter, SavedFilter.everythingID), (.savedFilter, SavedFilterPreviews.blockedInAPI.id)] {
            _ = try? store.addStar(kind, target, author: .mainWindow)
        }
        return store
    }

    /// The main window over that configuration, writing stars and saved filters to it.
    static func app(configure: (AppModel) -> Void) -> AppModel {
        let store = starStore()
        let configuration = SettingsPreviews.model(store)
        let world = MockWorld.standard
        let app = AppModel(index: world.index, now: world.now, library: .builtIn(), selection: MockWorld.workedExample, build: .preview)
        app.savedFilterStore = configuration
        app.starStore = configuration
        configuration.onApply = { [weak app] snapshot, previous in app?.apply(snapshot, previous: previous) }
        app.apply(configuration.snapshot, previous: nil)
        app.chooseFilter(SavedFilter.everythingID)
        configure(app)
        return app
    }

    static func states() -> [SettingsPreviews.State] {
        let size = CGSize(width: 1560, height: 940)
        return [
            // Repositories: acme/api and globex/billing starred, with a filled star before their
            // counts.
            SettingsPreviews.State(name: "stars-repositories", size: size) {
                SavedFilterPreviews.window(app { _ in }, navigation: repositoriesOpen)
            },
            // Pull requests from GitHub and nothing watched: the starred repositories show the
            // eye with a slash, and acme/api's popover is open.
            SettingsPreviews.State(name: "stars-starred-not-watched", size: size) {
                let model = app {
                    $0.pullRequestsComeFromGitHub = true
                    $0.watchedRepositories = ["globex/billing"]
                }
                return SavedFilterPreviews.window(model, popover: StarredNotWatchedPopover(
                    repository: Repository(owner: "acme", name: "api"), watch: {}, dismiss: {}),
                    at: notWatchedPopoverOrigin, navigation: repositoriesOpen)
            },
            // Settings, Saved Filters: a star on each row, filled on Everything and Blocked in api.
            SettingsPreviews.State(name: "settings-saved-filters-stars", size: SettingsPreviews.size) {
                SettingsPreviews.window(SettingsPreviews.model(starStore()), .savedFilters)
            },
        ]
    }

    /// Repositories open in the navigation list, with nothing chosen in it.
    static let repositoriesOpen = WindowNavigation(entries: [WindowPane.collection(.repositories).entry])
    /// Where the popover is drawn, near acme/api's row in Repositories.
    static let notWatchedPopoverOrigin = CGPoint(x: 400, y: 130)
}
