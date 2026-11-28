import GitHubPRExplorerCore
import SwiftUI

/// Render states for stars: the tree with starred repositories, the outline star a row shows
/// under the pointer, the "starred, not watched" mark with its popover, and Settings, Saved
/// Filters with stars. Menus do not draw offscreen, so Star and Unstar in the right-click menus
/// are covered by `ListRowMenuTests`. Every state uses a temporary configuration folder of its
/// own.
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
        app.listGrouping = ListGrouping(.organization, then: .repository)
        // Every repository's row closed, so every repository and its star shows.
        let tree = app.listTree
        app.closedGroups = Set(tree.groups.flatMap { tree.groupIDs(within: $0.id) }.filter { $0.contains("|repository:") })
        configure(app)
        return app
    }

    static func states() -> [SettingsPreviews.State] {
        let size = CGSize(width: 1560, height: 940)
        return [
            // The tree by organization, then repository: acme/api and globex/billing starred,
            // with a filled star before their counts. A repository's own title row selected.
            SettingsPreviews.State(name: "stars-tree", size: size) {
                SavedFilterPreviews.window(app { $0.listSelection = .group("organization:acme|repository:acme/api") })
            },
            // The pointer over acme/web, which is not starred: an outline star.
            SettingsPreviews.State(name: "stars-tree-hover-outline", size: size) {
                AnyView(SavedFilterPreviews.window(app { $0.listSelection = .group("organization:acme|repository:acme/api") })
                    .environment(\.previewHoveredGroupID, "organization:acme|repository:acme/web"))
            },
            // Pull requests from GitHub and nothing watched: the starred repositories show the
            // eye with a slash, and acme/api's popover is open.
            SettingsPreviews.State(name: "stars-starred-not-watched", size: size) {
                let model = app {
                    $0.pullRequestsComeFromGitHub = true
                    $0.watchedRepositories = ["globex/billing"]
                    $0.listSelection = .group("organization:acme|repository:acme/api")
                }
                return SavedFilterPreviews.window(model, popover: StarredNotWatchedPopover(
                    repository: Repository(owner: "acme", name: "api"), watch: {}, dismiss: {}),
                    at: notWatchedPopoverOrigin)
            },
            // Settings, Saved Filters: a star on each row, filled on Everything and Blocked in api.
            SettingsPreviews.State(name: "settings-saved-filters-stars", size: SettingsPreviews.size) {
                SettingsPreviews.window(SettingsPreviews.model(starStore()), .savedFilters)
            },
        ]
    }

    /// Where the popover opens, under the mark on acme/api's title row.
    static let notWatchedPopoverOrigin = CGPoint(x: 96, y: 178)
}
