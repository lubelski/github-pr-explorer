import GitHubPRExplorerCore
import SwiftUI

/// Render states for the `paneStackWindow` experiment, the five moments of Figma row 21 and a
/// few more: nothing chosen, nothing chosen with no favorites, a list open with its overview, a
/// pull request open, the drill through Repositories where the navigation list peeks, a diff
/// and a thread in this mode, and the smallest window. Each uses a temporary configuration
/// folder of its own, with the experiment turned on in its `settings.json`.
///
/// Hover, dragging and motion cannot be drawn offscreen.
@MainActor
enum PaneStackPreviews {
    /// The size Figma row 21 draws the window at.
    static let figmaSize = CGSize(width: 1280, height: 800)
    static let smallest = CGSize(width: 900, height: 560)

    /// A configuration with the experiment on, the saved filters of the other renders, and,
    /// unless `favorites` is false, four favorites as Figma row 21 has them.
    static func store(favorites: Bool) -> ConfigurationStore {
        let store = SavedFilterPreviews.filterStore()
        _ = try? store.set(key: "experiments.\(Experiment.paneStackWindow.key)", value: "true", author: .app)
        if favorites {
            for star in [Star.savedFilter(SavedFilter.needsMyReview.id), .repository("acme/api"),
                         .savedFilter(SavedFilter.mine.id), .repository("globex/billing")] {
                _ = try? store.addStar(star.kind, star.target, author: .mainWindow)
            }
        }
        return store
    }

    /// The window over that configuration, with the stack set up by `configure`.
    static func window(favorites: Bool = true, configure: (AppModel, PaneStackNavigator) -> Void = { _, _ in }) -> AnyView {
        let configuration = SettingsPreviews.model(store(favorites: favorites))
        let world = MockWorld.standard
        let app = AppModel(index: world.index, now: world.now, library: .builtIn(), selection: MockWorld.workedExample, build: .preview)
        app.savedFilterStore = configuration
        app.starStore = configuration
        configuration.onApply = { [weak app] snapshot, previous in app?.apply(snapshot, previous: previous) }
        app.apply(configuration.snapshot, previous: nil)
        let navigator = PaneStackNavigator(model: app)
        configure(app, navigator)
        return AnyView(PaneStackWindowView(model: app, navigator: navigator, updater: .unavailable())
            .environment(\.hidesBotEventsInActivity, app.hidesBotEventsInActivity))
    }

    static func states() -> [SettingsPreviews.State] {
        let world = MockWorld.standard
        let example = world.index.pullRequest(MockWorld.workedExample)!
        let middlewareThread = example.reviewThreads.first { $0.path == "auth/middleware.ts" }!.id
        /// A favorite saved filter, then a pull request in it.
        func pullRequestOpen(_ app: AppModel, _ navigator: PaneStackNavigator) {
            navigator.choose(.allPullRequests, openSettings: {})
            app.listGrouping = ListGrouping(.repository)
            app.listSelection = .pullRequest(example.id)
            navigator.listSelectionChanged(to: app.listSelection, listAt: 1)
        }
        /// Repositories, acme/api, then #4826.
        func drill(_ app: AppModel, _ navigator: PaneStackNavigator) {
            navigator.choose(.collection(.repositories), openSettings: {})
            navigator.open(.repository(fullName: "acme/api"), from: 1)
            navigator.open(.pullRequest(id: example.id), from: 2)
        }
        let large = world.index.allPullRequests.first { $0.state == .open && $0.files.count >= 100 }!
        /// A pull request open from All Pull Requests, in the Tabbed layout's Files tab.
        func filesTab(_ pr: PullRequest) -> (AppModel, PaneStackNavigator) -> Void {
            { app, navigator in
                navigator.choose(.allPullRequests, openSettings: {})
                app.listGrouping = ListGrouping(.repository)
                app.listSelection = .pullRequest(pr.id)
                navigator.listSelectionChanged(to: app.listSelection, listAt: 1)
                app.layoutID = "tabbed"
                app.selectedTab = 1
            }
        }
        /// The same with a file's diff open beside the file list.
        func fileChosen(_ pr: PullRequest, _ path: String, mode: DiffMode = .inline) -> (AppModel, PaneStackNavigator) -> Void {
            { app, navigator in
                filesTab(pr)(app, navigator)
                app.diffMode = mode
                app.openFile(path)
                app.buildDocumentNow(for: pr, path: path)
            }
        }
        let largePath = large.files[large.files.count * 2 / 3].path
        let fileListStates: [SettingsPreviews.State] = [
            // The Files tab of Tabbed, the default with the experiment on: the file list at the
            // tab's leading edge, its full height, with Commits beside it.
            SettingsPreviews.State(name: "stack-files-tab", size: figmaSize) { window(configure: filesTab(example)) },
            // A file chosen: the diff slides in from the file list's edge, below the header,
            // with no tree of its own.
            SettingsPreviews.State(name: "stack-files-tab-diff", size: figmaSize) {
                window(configure: fileChosen(example, "auth/middleware.ts"))
            },
            SettingsPreviews.State(name: "stack-files-tab-diff-side-by-side", size: figmaSize) {
                window(configure: fileChosen(example, "auth/middleware.ts", mode: .sideBySide))
            },
            // A thread over the diff beside the file list.
            SettingsPreviews.State(name: "stack-files-tab-thread", size: figmaSize) {
                window { app, navigator in
                    fileChosen(example, "auth/middleware.ts")(app, navigator)
                    app.openThread(middlewareThread)
                }
            },
            // The smallest window: the older panes peek, and the file list gives way last.
            SettingsPreviews.State(name: "stack-files-tab-smallest", size: smallest) {
                window(configure: fileChosen(example, "auth/middleware.ts"))
            },
            // The 120-file pull request: the file list scrolls to the file chosen.
            SettingsPreviews.State(name: "stack-files-tab-large", size: figmaSize) {
                window(configure: fileChosen(large, largePath))
            },
            // Decision first, where Files shares a column: the diff keeps its own file tree.
            SettingsPreviews.State(name: "stack-decision-first-diff", size: figmaSize) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.layoutID = "decision-first"
                    app.openFile("auth/middleware.ts")
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                }
            },
        ]
        return fileListStates + [
            // Nothing chosen: the navigation list and the dashboard of everything.
            SettingsPreviews.State(name: "stack-nothing-chosen", size: figmaSize) { window() },
            // No favorites yet: one quiet line says how to add one.
            SettingsPreviews.State(name: "stack-no-favorites", size: figmaSize) { window(favorites: false) },
            // A favorite saved filter open: the list is its own width and its overview is
            // beside it.
            SettingsPreviews.State(name: "stack-list-overview", size: figmaSize) {
                window { _, navigator in navigator.choose(.favorite(.savedFilter(SavedFilter.needsMyReview.id)), openSettings: {}) }
            },
            // All Pull Requests grouped by repository, with a title row's overview beside it.
            SettingsPreviews.State(name: "stack-list-title-row", size: figmaSize) {
                window { app, navigator in
                    navigator.choose(.allPullRequests, openSettings: {})
                    app.listGrouping = ListGrouping(.repository)
                    app.listSelection = .group("repository:acme/web")
                }
            },
            // A pull request open over its list, which stays live beside it.
            SettingsPreviews.State(name: "stack-pull-request-open", size: figmaSize) { window(configure: pullRequestOpen) },
            // Repositories, acme/api, then #4826: the navigation list peeks 48 points.
            SettingsPreviews.State(name: "stack-drill-repository", size: figmaSize) { window(configure: drill) },
            // The Repositories collection open, grouped by organization, with stars.
            SettingsPreviews.State(name: "stack-repositories", size: figmaSize) {
                window { _, navigator in navigator.choose(.collection(.repositories), openSettings: {}) }
            },
            // People, then one author's pull requests with their overview.
            SettingsPreviews.State(name: "stack-person", size: figmaSize) {
                window { _, navigator in
                    navigator.choose(.collection(.people), openSettings: {})
                    navigator.open(.author(login: MockCast.adaPark.login), from: 1)
                }
            },
            // The diff over the page in this mode.
            SettingsPreviews.State(name: "stack-diff", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.openFile("auth/middleware.ts")
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                }
            },
            // And a thread over the diff.
            SettingsPreviews.State(name: "stack-diff-thread", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    if let path = example.paneStack(showingThread: middlewareThread) { app.panePath = path }
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                }
            },
            // The smallest window the app allows, with the drill open: every covered pane
            // still peeks out.
            SettingsPreviews.State(name: "stack-window-smallest", size: smallest) { window(configure: drill) },
            SettingsPreviews.State(name: "stack-window-smallest-diff", size: smallest) {
                window { app, navigator in
                    drill(app, navigator)
                    app.openFile("auth/middleware.ts")
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                }
            },
        ]
    }
}
