import GitHubPRExplorerCore
import SwiftUI

/// Render states for the `paneStackWindow` experiment, after `planning/window-principles.md`:
/// nothing selected, a list open with nothing selected and dead space beside it, the Overview
/// row and a title row with their panes, panes hooked side by side with room to spare and
/// unhooked over one another for lack of it (Figma row C.1), sheets as wide as their views with
/// dead space on the trailing side (row C.2), a list moved and a page resized and moved by
/// their leading edges, a sheet in the middle moved without moving the sheets over it and then
/// far enough to tug them, a pane opened and closed again, the file list with a diff, a thread, Settings and its sections as panes,
/// the line between panes close up, and the smallest window. Each uses a temporary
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
        // The `paneStackWindow` switch is gone, so lifting cannot be turned on here any more,
        // and the renderer no longer draws these states.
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
        return AnyView(MainWindowView(model: app, navigator: navigator, updater: .unavailable(), settings: settings)
            .environment(\.hidesBotEventsInActivity, app.hidesBotEventsInActivity)
            .environment(\.historyNow, MockWorld.now))
    }

    /// What a drag on the leading edge of pane `pane` of `kinds` by `translation` leaves, as one
    /// drag from `geometry`. By default the top pane.
    static func dragged(_ kinds: [WindowStackLayout.Kind], _ width: CGFloat, pane: Int? = nil, by translation: CGFloat,
                        from geometry: WindowGeometry = WindowGeometry()) -> WindowGeometry {
        var next = geometry
        next.drag(kinds, windowWidth: width, mode: .inline, pane: pane ?? kinds.count - 1,
                  start: geometry.place(kinds, windowWidth: width, mode: .inline), by: translation)
        return next
    }

    /// A part of the window at four times its size, to show the line between two panes: the
    /// window as it is drawn at `size`, from `origin`, 240 by 120 points of it.
    static func closeUp(_ window: AnyView, size: CGSize, origin: CGPoint) -> AnyView {
        AnyView(window
            .frame(width: size.width, height: size.height)
            .scaleEffect(4, anchor: .topLeading)
            .offset(x: -origin.x * 4, y: -origin.y * 4)
            .frame(width: 960, height: 480, alignment: .topLeading)
            .clipped())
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
        let pageKinds: [WindowStackLayout.Kind] = [.navigation, .pullRequestList, .page]
        /// The figure's window for row C.1, wide enough for the page's least beside a whole list.
        let roomy = CGSize(width: 1480, height: 900)
        let wide = CGSize(width: 1920, height: 1000)
        let hookStates: [SettingsPreviews.State] = [
            // C.1, room to spare: the list and the page hooked flush at the top, square, with no
            // shadow and nothing dimmed. One line between each two.
            SettingsPreviews.State(name: "stack-hooked-room-to-spare", size: roomy) { window(configure: pullRequestOpen) },
            // C.1, the page dragged over part of the list, which stays hooked beside the whole
            // navigation list: the page drops one step, rounds its leading corner, casts its
            // shadow, and the list under it dims. The navigation list is not dimmed.
            SettingsPreviews.State(name: "stack-page-unhooked-over-hooked-list", size: roomy) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    navigator.setGeometry(WindowGeometry(placements: [WindowGeometry.path(pageKinds): 440]))
                }
            },
            // C.1 and C.2, deep and narrow: every covering pane unhooked, each one step below the
            // pane it covers, and no line runs on past a sheet's trailing edge.
            SettingsPreviews.State(name: "stack-deep-unhooked", size: figmaSize) { window(configure: drillDiff) },
            // C.2, the page at its greatest tugged toward the leading side: it moves, leaving dead
            // space on its trailing side, and its trailing corner is round.
            SettingsPreviews.State(name: "stack-page-greatest-moved-leading", size: roomy) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    navigator.setGeometry(dragged(pageKinds, roomy.width, by: -300))
                }
            },
            // C.2, a wide window: everything hooked, the page at its greatest, dead space beyond.
            SettingsPreviews.State(name: "stack-wide-all-hooked", size: wide) { window(configure: pullRequestOpen) },
            // A thread moved toward the leading side: the diff under it shows on its trailing side.
            SettingsPreviews.State(name: "stack-thread-moved-leading", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.layoutID = "decision-first"
                    if let path = example.paneStack(showingThread: middlewareThread) { app.panePath = path }
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                    navigator.setGeometry(dragged([.navigation, .pullRequestList, .page, .diff, .thread], 1560, by: -300))
                }
            },
            // The line between the navigation list and a list hooked beside it, at four times its
            // size: one line, the navigation list's own.
            SettingsPreviews.State(name: "stack-line-hooked-close-up", size: CGSize(width: 960, height: 480)) {
                closeUp(window { _, navigator in navigator.select(.collection(.repositories), at: 0) },
                        size: figmaSize, origin: CGPoint(x: 140, y: 0))
            },
            // And with the list unhooked over it: the navigation list keeps its line, which shows
            // above the lifted list, and the list has its shadow and no line of its own there.
            SettingsPreviews.State(name: "stack-line-unhooked-close-up", size: CGSize(width: 960, height: 480)) {
                closeUp(window { _, navigator in
                    navigator.select(.collection(.repositories), at: 0)
                    navigator.setGeometry(dragged([.navigation, .collectionList], figmaSize.width, by: -60))
                }, size: figmaSize, origin: CGPoint(x: 80, y: 0))
            },
        ]
        /// The owner's configuration: Saved Filters over the navigation list, All Pull Requests
        /// opened from it, and a page. In a wide window everything is hooked; then All Pull
        /// Requests is dragged 130 points toward the leading side, so it lies over part of Saved
        /// Filters, and the page, tugged along, stays hooked to it.
        let fanKinds: [WindowStackLayout.Kind] = [.navigation, .collectionList, .pullRequestList, .page]
        func fan(_ app: AppModel, _ navigator: PaneStackNavigator) {
            navigator.select(.collection(.savedFilters), at: 0)
            navigator.select(everything, at: 1)
            app.listGrouping = ListGrouping(.repository)
            navigator.select(.pullRequest(id: example.id), at: 2)
        }
        let fanned = dragged(fanKinds, wide.width, pane: 2, by: -130)
        /// Repositories and acme/api side by side, with room for both.
        func sideBySide(_ app: AppModel, _ navigator: PaneStackNavigator) {
            navigator.select(.collection(.repositories), at: 0)
            navigator.select(.repository(fullName: "acme/api"), at: 1)
        }
        let leastDisruptionStates: [SettingsPreviews.State] = [
            SettingsPreviews.State(name: "stack-middle-before", size: wide) {
                window { app, navigator in
                    fan(app, navigator)
                    navigator.setGeometry(fanned)
                }
            },
            // Saved Filters' grip dragged 100 points toward the leading side: it covers more of
            // the navigation list and unhooks, and All Pull Requests and the page do not move
            // sideways. They step down with it, since the steps count only overlaps.
            SettingsPreviews.State(name: "stack-middle-moved", size: wide) {
                window { app, navigator in
                    fan(app, navigator)
                    navigator.setGeometry(dragged(fanKinds, wide.width, pane: 1, by: -100, from: fanned))
                }
            },
            // Dragged further, to the floor: its trailing edge reaches All Pull Requests' leading
            // edge, which is tugged along, and the page with it.
            SettingsPreviews.State(name: "stack-middle-tugs", size: wide) {
                window { app, navigator in
                    fan(app, navigator)
                    navigator.setGeometry(dragged(fanKinds, wide.width, pane: 1, by: -400, from: fanned))
                }
            },
            // Closing gives back what opening took. Two lists hooked side by side,
            SettingsPreviews.State(name: "stack-close-before", size: figmaSize) { window(configure: sideBySide) },
            // a page opened over them, which pushes them over one another to make room,
            SettingsPreviews.State(name: "stack-close-open", size: figmaSize) {
                window { app, navigator in
                    sideBySide(app, navigator)
                    navigator.select(.pullRequest(id: example.id), at: 2)
                }
            },
            // and the page closed again: the lists are hooked where they were.
            SettingsPreviews.State(name: "stack-close-after", size: figmaSize) {
                window { app, navigator in
                    sideBySide(app, navigator)
                    navigator.select(.pullRequest(id: example.id), at: 2)
                    navigator.release(at: 2)
                }
            },
            // Title bars stepped one over another, at four times their size, so the share of
            // each title that shows above the pane over it can be judged.
            SettingsPreviews.State(name: "stack-title-steps-close-up", size: CGSize(width: 960, height: 480)) {
                closeUp(window(configure: drillDiff), size: figmaSize, origin: CGPoint(x: 0, y: 0))
            },
        ]
        return fileListStates + settingsStates + hookStates + leastDisruptionStates + [
            // Nothing selected: the navigation list at its own width, and dead space.
            SettingsPreviews.State(name: "stack-nothing-chosen", size: figmaSize) { window() },
            // No favorites yet: one quiet line says how to add one.
            SettingsPreviews.State(name: "stack-no-favorites", size: figmaSize) { window(favorites: false) },
            // A favorite saved filter open with nothing selected: its list, 380 points, and dead
            // space beside it.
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
            // The pull request list dragged to its greatest, 520 points, by its trailing edge.
            SettingsPreviews.State(name: "stack-list-dragged-wide", size: figmaSize) {
                window { app, navigator in
                    allOpen(app, navigator)
                    navigator.setGeometry(WindowGeometry(widths: [.pullRequestList: 620]))
                }
            },
            // The page preferring 520 points beside the diff, as a drag on the diff's leading
            // edge can leave it.
            SettingsPreviews.State(name: "stack-peek-dragged-wide", size: CGSize(width: 1560, height: 940)) {
                window { app, navigator in
                    pullRequestOpen(app, navigator)
                    app.layoutID = "decision-first"
                    app.openFile("auth/middleware.ts")
                    app.buildDocumentNow(for: example, path: "auth/middleware.ts")
                    navigator.setGeometry(WindowGeometry(
                        placements: [WindowGeometry.path([.navigation, .pullRequestList, .page, .diff]): 1100]))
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
            // A list on top with dead space beside it: the window's background, nothing drawn.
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
            // A page on top with its leading edge dragged toward the leading side: the page
            // wider up to its greatest and then moved, covering the list under it to the floor
            // and then tugging the lists under it along, nearest first.
            SettingsPreviews.State(name: "stack-page-dragged-wider", size: CGSize(width: 1480, height: 900)) {
                window { app, navigator in
                    drill(app, navigator)
                    navigator.setGeometry(dragged([.navigation, .collectionList, .pullRequestList, .page], 1480, by: -360))
                }
            },
            // Then back toward the trailing side part of the way: the lists it tugged go back.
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
