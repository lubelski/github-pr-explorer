import GitHubPRExplorerCore
import SwiftUI

/// Render states for the `paneStackWindow` experiment, after `planning/window-principles.md`:
/// nothing selected, a list open with nothing selected and dead space beside it, the Overview
/// row and a title row with their panes, a pull request open over its dimmed list, three and
/// four panes deep with the lower panes giving way in proportion, a list moved and a page
/// resized by their driving edges, the file list with a diff, Settings and its sections as
/// panes, the title bar's grip close up, and the smallest window. Each uses a temporary
/// configuration folder of its own, with the experiment turned on in its `settings.json`.
///
/// Dragging, clicks, keys and motion cannot be drawn offscreen. A drag is drawn by setting what
/// it leaves (`PaneStackNavigator.setGeometry`), worked out by the same rule (`dragged`).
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
        let settings = SettingsPaneContext(
            configuration: configuration,
            context: SettingsContext(build: .preview, world: world, updater: .unavailable(), sync: SettingsPreviews.previewSync(),
                                     index: { [app] in app.index }, now: { [app] in app.now }))
        return AnyView(PaneStackWindowView(model: app, navigator: navigator, updater: .unavailable(), settings: settings)
            .environment(\.hidesBotEventsInActivity, app.hidesBotEventsInActivity)
            .environment(\.historyNow, MockWorld.now))
    }

    /// What a drag on the driving edge of `kinds` by `translation` leaves, as one drag from
    /// `geometry`.
    static func dragged(_ kinds: [WindowStackLayout.Kind], _ width: CGFloat, by translation: CGFloat,
                        from geometry: WindowGeometry = WindowGeometry()) -> WindowGeometry {
        var next = geometry
        next.drive(kinds, windowWidth: width, mode: .inline,
                   start: geometry.place(kinds, windowWidth: width, mode: .inline), by: translation)
        return next
    }

    /// A title bar's leading end at four times its size, on a pane's corner: the grip with five
    /// dots under a rounded corner, as every sliding pane has today, and with six under a square
    /// one, which a later state of a pane will have.
    static func gripCloseUp() -> AnyView {
        func corner(rounded: Bool) -> some View {
            let shape = UnevenRoundedRectangle(topLeadingRadius: rounded ? PaneCard.cornerRadius : 0, style: .continuous)
            return VStack(spacing: 0) {
                PaneTitleBar(title: "acme/api #4826", close: {}, hasRoundedCorner: rounded) { Style.surface } trailing: { EmptyView() }
                Style.surface
            }
            .frame(width: 120, height: 56)
            .clipShape(shape)
            .overlay { shape.stroke(Color(nsColor: .separatorColor), lineWidth: 0.5) }
            .frame(width: 120, height: 56, alignment: .topLeading)
            .scaleEffect(4, anchor: .topLeading)
            .frame(width: 480, height: 224, alignment: .topLeading)
        }
        return AnyView(HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 8) {
                corner(rounded: true)
                Text("Rounded corner: five dots").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                corner(rounded: false)
                Text("Square corner: six dots").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Style.pageBackground))
    }

    static func states() -> [SettingsPreviews.State] {
        let world = MockWorld.standard
        let example = world.index.pullRequest(MockWorld.workedExample)!
        let middlewareThread = example.reviewThreads.first { $0.path == "auth/middleware.ts" }!.id
        let everything = WindowPane.savedFilter(id: SavedFilter.everythingID)
        /// All Pull Requests, grouped by repository, with nothing selected.
        func allOpen(_ app: AppModel, _ navigator: PaneStackNavigator) {
            navigator.select(everything, at: 0)
            app.listGrouping = ListGrouping(.repository)
        }
        /// Then a pull request in it.
        func pullRequestOpen(_ app: AppModel, _ navigator: PaneStackNavigator) {
            allOpen(app, navigator)
            navigator.select(.pullRequest(id: example.id), at: 1)
        }
        /// Repositories, acme/api, then #4826: three panes over the navigation list.
        func drill(_ app: AppModel, _ navigator: PaneStackNavigator) {
            navigator.select(.collection(.repositories), at: 0)
            navigator.select(.repository(fullName: "acme/api"), at: 1)
            navigator.select(.pullRequest(id: example.id), at: 2)
        }
        /// And its diff: four.
        func drillDiff(_ app: AppModel, _ navigator: PaneStackNavigator) {
            drill(app, navigator)
            app.layoutID = "decision-first"
            app.openFile("auth/middleware.ts")
            app.buildDocumentNow(for: example, path: "auth/middleware.ts")
        }
        let large = world.index.allPullRequests.first { $0.state == .open && $0.files.count >= 100 }!
        /// A pull request open from All Pull Requests, in the Tabbed layout's Files tab.
        func filesTab(_ pr: PullRequest) -> (AppModel, PaneStackNavigator) -> Void {
            { app, navigator in
                allOpen(app, navigator)
                navigator.select(.pullRequest(id: pr.id), at: 1)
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
            // A file selected: the diff slides in from the file list's edge, below the header,
            // with no tree of its own. The page under it is dimmed and live.
            SettingsPreviews.State(name: "stack-files-tab-diff", size: figmaSize) {
                window(configure: fileChosen(example, "auth/middleware.ts"))
            },
            SettingsPreviews.State(name: "stack-files-tab-diff-side-by-side", size: figmaSize) {
                window(configure: fileChosen(example, "auth/middleware.ts", mode: .sideBySide))
            },
            // A thread over the diff beside the file list. Its title bar names the file and line.
            SettingsPreviews.State(name: "stack-files-tab-thread", size: figmaSize) {
                window { app, navigator in
                    fileChosen(example, "auth/middleware.ts")(app, navigator)
                    app.openThread(middlewareThread)
                }
            },
            // The smallest window: the older panes give way first, and the file list last.
            SettingsPreviews.State(name: "stack-files-tab-smallest", size: smallest) {
                window(configure: fileChosen(example, "auth/middleware.ts"))
            },
            // The 120-file pull request: the file list scrolls to the file selected.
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
        /// Settings selected in the navigation list, and a section when one is given.
        func settings(_ section: SettingsSection?) -> (AppModel, PaneStackNavigator) -> Void {
            { _, navigator in navigator.openSettings(section) }
        }
        let settingsStates: [SettingsPreviews.State] = [
            // Settings is a row like the others: its list of sections, with nothing chosen.
            SettingsPreviews.State(name: "stack-settings", size: figmaSize) { window(configure: settings(nil)) },
            // Each section is the view the Settings window shows, as a pane.
            SettingsPreviews.State(name: "stack-settings-general", size: figmaSize) { window(configure: settings(.general)) },
            SettingsPreviews.State(name: "stack-settings-layouts", size: figmaSize) { window(configure: settings(.layouts)) },
            SettingsPreviews.State(name: "stack-settings-saved-filters", size: figmaSize) {
                window(configure: settings(.savedFilters))
            },
            SettingsPreviews.State(name: "stack-settings-experiments", size: figmaSize) {
                window(configure: settings(.experiments))
            },
            // The smallest window: the navigation list gives way, and the section keeps its least.
            SettingsPreviews.State(name: "stack-settings-smallest", size: smallest) { window(configure: settings(.layouts)) },
        ]
        return fileListStates + settingsStates + [
            // The grip at four times its size, five dots and six.
            SettingsPreviews.State(name: "stack-title-bar-grip", size: CGSize(width: 1120, height: 340)) { gripCloseUp() },
            // Nothing selected: the navigation list at its own width, and one quiet line.
            SettingsPreviews.State(name: "stack-nothing-chosen", size: figmaSize) { window() },
            // No favorites yet: one quiet line says how to add one.
            SettingsPreviews.State(name: "stack-no-favorites", size: figmaSize) { window(favorites: false) },
            // A favorite saved filter open with nothing selected: its list, 380 points, and a
            // quiet line beside it.
            SettingsPreviews.State(name: "stack-list-nothing-selected", size: figmaSize) {
                window { _, navigator in navigator.select(.savedFilter(id: SavedFilter.needsMyReview.id), at: 0) }
            },
            // The Overview row selected: the whole list's overview is its pane.
            SettingsPreviews.State(name: "stack-list-overview-row", size: figmaSize) {
                window { app, navigator in
                    allOpen(app, navigator)
                    navigator.select(.listOverview, at: 1)
                }
            },
            // A title row selected: its overview is its pane.
            SettingsPreviews.State(name: "stack-list-title-row", size: figmaSize) {
                window { app, navigator in
                    allOpen(app, navigator)
                    navigator.select(.groupOverview(id: "repository:acme/web"), at: 1)
                }
            },
            // A pull request open over its list, which is dimmed a little and stays live.
            SettingsPreviews.State(name: "stack-pull-request-open", size: figmaSize) { window(configure: pullRequestOpen) },
            // Repositories, acme/api, then #4826: three panes deep, the navigation list peeks.
            SettingsPreviews.State(name: "stack-drill-repository", size: figmaSize) { window(configure: drill) },
            // Four deep: the diff over that page. The lower panes give way together, in proportion.
            SettingsPreviews.State(name: "stack-drill-repository-diff", size: figmaSize) { window(configure: drillDiff) },
            // The pull request list dragged to 620 points, as a drag on its trailing edge sets it.
            SettingsPreviews.State(name: "stack-list-dragged-wide", size: figmaSize) {
                window { app, navigator in
                    allOpen(app, navigator)
                    navigator.setGeometry(WindowGeometry(widths: [.pullRequestList: 620]))
                }
            },
            // The page preferring 520 points beside the diff, as a drag on the diff's driving
            // edge can leave it.
            SettingsPreviews.State(name: "stack-peek-dragged-wide", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.layoutID = "decision-first"
                    app.openFile("auth/middleware.ts")
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                    navigator.setGeometry(WindowGeometry(peeks: [.page: 520]))
                }
            },
            // The Repositories collection open, grouped by organization, with stars.
            SettingsPreviews.State(name: "stack-repositories", size: figmaSize) {
                window { _, navigator in navigator.select(.collection(.repositories), at: 0) }
            },
            // People, then one author's pull requests, after their Overview row.
            SettingsPreviews.State(name: "stack-person", size: figmaSize) {
                window { _, navigator in
                    navigator.select(.collection(.people), at: 0)
                    navigator.select(.author(login: MockCast.adaPark.login), at: 1)
                }
            },
            // The diff over the page, with its own file tree.
            SettingsPreviews.State(name: "stack-diff", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.layoutID = "decision-first"
                    app.openFile("auth/middleware.ts")
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                }
            },
            // And a thread over the diff. The diff keeps its tree as it was.
            SettingsPreviews.State(name: "stack-diff-thread", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.layoutID = "decision-first"
                    if let path = example.paneStack(showingThread: middlewareThread) { app.panePath = path }
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                }
            },
            // A list on top with dead space beside it: the window's background and one quiet line.
            SettingsPreviews.State(name: "stack-list-dead-space", size: figmaSize) {
                window { app, navigator in allOpen(app, navigator) }
            },
            // The list moved toward the leading side over the navigation list, as a drag on its
            // leading edge or its grip leaves it: the navigation list at the floor, the dead
            // space wide.
            SettingsPreviews.State(name: "stack-list-moved-leading", size: figmaSize) {
                window { app, navigator in
                    allOpen(app, navigator)
                    navigator.setGeometry(dragged([.navigation, .pullRequestList], figmaSize.width, by: -400))
                }
            },
            // A page on top with its driving edge dragged toward the leading side: the page
            // wider, the two lists under it narrower in the proportions they had.
            SettingsPreviews.State(name: "stack-page-dragged-wider", size: CGSize(width: 1480, height: 900)) {
                window { app, navigator in
                    drill(app, navigator)
                    navigator.setGeometry(dragged([.navigation, .collectionList, .pullRequestList, .page], 1480, by: -360))
                }
            },
            // Then back toward the trailing side part of the way: the lists grow back together.
            SettingsPreviews.State(name: "stack-page-dragged-narrower", size: CGSize(width: 1480, height: 900)) {
                window { app, navigator in
                    drill(app, navigator)
                    let kinds: [WindowStackLayout.Kind] = [.navigation, .collectionList, .pullRequestList, .page]
                    navigator.setGeometry(dragged(kinds, 1480, by: 200, from: dragged(kinds, 1480, by: -360)))
                }
            },
            // The smallest window the app allows, three deep: every covered pane still peeks.
            SettingsPreviews.State(name: "stack-window-smallest", size: smallest) { window(configure: drill) },
            SettingsPreviews.State(name: "stack-window-smallest-diff", size: smallest) { window(configure: drillDiff) },
        ]
    }
}
