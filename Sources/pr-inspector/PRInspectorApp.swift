import AppKit
import OSLog
import PRInspectorCore
import SwiftUI

/// The app's main window, a navigation list and a list of pull requests as a table, a window of
/// its own for each pull request opened from it, and Settings, a window of its own too. Started
/// from `main.swift`, which handles `--render-previews` first, so a render never opens the real
/// configuration folder.
///
/// It reads the built-in mock world through the index, with no network and no sign-in, until
/// `pullRequestSource` is `github`. Then `SyncModel` runs the sync and hands the window each
/// new index. What can be configured comes from the configuration folder, through
/// `ConfigurationModel`.
struct PRInspectorApp: App {
    @State private var model: AppModel
    @State private var configuration: ConfigurationModel
    @State private var updater: AppUpdater
    @State private var sync: SyncModel
    /// What the window has selected, and whether the navigation list shows.
    @State private var windowSelection: MainWindowSelectionModel
    /// Which section the Settings window shows.
    @State private var settingsNavigation: SettingsNavigation

    init() {
        // First, before anything reads or makes the configuration folder or the index: move the
        // folder in Application Support from its name before the rename. See `SupportFolder`.
        if let report = SupportFolder.prepareForLaunch().report {
            Logger(subsystem: "dev.lubelski.github-pr-explorer", category: "support-folder").notice("\(report, privacy: .public)")
        }
        let model = AppModel(
            index: MockWorld.standard.index,
            now: MockWorld.now)
        let configuration = ConfigurationModel(store: ConfigurationStore(folder: ConfigurationStore.defaultFolder))
        let updater = AppUpdater()
        let sync = SyncModel(app: model)
        let windowSelection = MainWindowSelectionModel(model: model, windowState: .standard)
        let settingsNavigation = SettingsNavigation(windowState: .standard)
        // Opening a pull request asks the sync to fetch it sooner. It is never a fetch.
        model.onSelect = { [weak sync] id in sync?.requestSooner(id) }
        model.onSyncNow = { [weak sync] in sync?.syncNow() }
        // Every change, from Settings, a hand edit or ctl, reaches the open window at once.
        configuration.onApply = { [weak model] snapshot, previous in
            model?.apply(snapshot, previous: previous)
            // Where pull requests come from, how often to sync, and what to watch.
            sync.apply(snapshot.settings)
            AppAppearance.apply(snapshot.settings.appearance)
            // settings.json is where this setting lives. Sparkle keeps its own copy, which is
            // set from the file on launch and on every change.
            updater.updatesAutomatically = snapshot.settings.updatesAutomatically
        }
        // The window writes saved filters through the same model as Settings.
        model.savedFilterStore = configuration
        // The Changes lens writes the diff's settings through it too.
        model.diffSettingsStore = configuration
        configuration.start()
        _model = State(initialValue: model)
        _configuration = State(initialValue: configuration)
        _updater = State(initialValue: updater)
        _sync = State(initialValue: sync)
        _windowSelection = State(initialValue: windowSelection)
        _settingsNavigation = State(initialValue: settingsNavigation)
    }

    /// The main window: the navigation list and the list.
    private var mainWindow: some View {
        ListAndDetailsWindowView(model: model, windowSelection: windowSelection, settingsNavigation: settingsNavigation, updater: updater)
    }

    /// What Settings needs besides the configuration.
    private var settingsContext: SettingsContext {
        SettingsContext(build: .current, world: .standard, updater: updater, sync: sync,
                        index: { [model] in model.index },
                        commandLineTool: .inApp(at: Bundle.main.bundleURL))
    }

    var body: some Scene {
        Window(AppName.display, id: "main") {
            mainWindow
                // No narrower than the columns shown need.
                .frame(minWidth: ListAndDetailsWindowView.minimumWidth(showsNavigationList: windowSelection.showsNavigationList),
                       minHeight: ListAndDetailsWindowView.minimumHeight)
                // NSApp does not exist yet when the app is made, so the appearance is applied
                // again once the window is up.
                .onAppear { AppAppearance.apply(configuration.snapshot.settings.appearance) }
                // How the main window opens a pull request's own window.
                .pullRequestWindowOpening()
                // What File, Open in Window and Open on GitHub open while this window is in front.
                .focusedSceneValue(\.mainWindowList, MainWindowListFocus(selected: model.selection, keyState: windowSelection.listKeyState,
                                                                         commands: windowSelection.tableCommands))
        }
        .defaultSize(ListAndDetailsWindowView.defaultSize)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                if updater.isAvailable {
                    Button(AppUpdater.checkTitle) { updater.checkForUpdates() }
                        .disabled(!updater.canCheck)
                }
            }
            // Settings… and Command-comma open the Settings window, or bring it forward.
            CommandGroup(replacing: .appSettings) {
                SettingsMenuItem(navigation: settingsNavigation)
            }
            CommandGroup(after: .sidebar) {
                Button(NavigationListButton.title(showing: windowSelection.showsNavigationList)) {
                    windowSelection.toggleNavigationList()
                }
                .keyboardShortcut("s", modifiers: [.control, .command])
            }
            // File, Open in Window and Open on GitHub.
            PullRequestWindowCommands(model: model)
        }
        // A window of its own for each pull request opened.
        PullRequestWindows(model: model)
        // Settings, a window of its own, opened by Settings… and never at launch.
        SettingsWindow(navigation: settingsNavigation,
                       settings: SettingsWindowContext(configuration: configuration, context: settingsContext))
    }
}

/// Applies the appearance setting to every window of the app.
@MainActor
enum AppAppearance {
    static func apply(_ appearance: Appearance) {
        guard let app = NSApp else { return }
        let wanted: NSAppearance? = switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        if app.appearance?.name != wanted?.name { app.appearance = wanted }
    }
}
