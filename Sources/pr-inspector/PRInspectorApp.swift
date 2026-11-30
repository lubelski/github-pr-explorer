import AppKit
import OSLog
import PRInspectorCore
import SwiftUI

/// The app's main window, a navigation list, a list of pull requests and a details pane, with
/// Settings as a sheet over it, and a window of its own for each pull request opened from it. Started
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
    /// Whether Settings is open over the window, and on which section.
    @State private var settingsPresenter: SettingsPresenter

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
        let settingsPresenter = SettingsPresenter(windowState: .standard)
        // Opening a pull request asks the sync to fetch it sooner. It is never a fetch.
        model.onSelect = { [weak sync] id in sync?.requestSooner(id) }
        model.onSyncNow = { [weak sync] in sync?.syncNow() }
        // Every change, from Settings, a hand edit or ctl, reaches the open window at once.
        configuration.onApply = { [weak model, weak windowSelection] snapshot, previous in
            model?.apply(snapshot, previous: previous)
            // The first time, what the windows before this one remembered is carried over, once.
            if previous == nil { windowSelection?.carryEarlierState() }
            // Where pull requests come from, how often to sync, and what to watch.
            sync.apply(snapshot.settings)
            AppAppearance.apply(snapshot.settings.appearance)
            // settings.json is where this setting lives. Sparkle keeps its own copy, which is
            // set from the file on launch and on every change.
            updater.updatesAutomatically = snapshot.settings.updatesAutomatically
        }
        // The window writes saved filters through the same model as Settings.
        model.savedFilterStore = configuration
        configuration.start()
        _model = State(initialValue: model)
        _configuration = State(initialValue: configuration)
        _updater = State(initialValue: updater)
        _sync = State(initialValue: sync)
        _windowSelection = State(initialValue: windowSelection)
        _settingsPresenter = State(initialValue: settingsPresenter)
    }

    /// The main window: the navigation list, the list and the details pane.
    private var mainWindow: some View {
        ListAndDetailsWindowView(model: model, windowSelection: windowSelection, settingsPresenter: settingsPresenter, updater: updater,
                                 settings: SettingsSheetContext(configuration: configuration, context: settingsContext))
    }

    /// What Settings needs besides the configuration, in its sheet.
    private var settingsContext: SettingsContext {
        SettingsContext(build: .current, world: .standard, updater: updater, sync: sync,
                        index: { [model] in model.index })
    }

    var body: some Scene {
        Window(AppName.display, id: "main") {
            mainWindow
                // No narrower than the columns shown need.
                .frame(minWidth: ListAndDetailsWindowView.minimumWidth(showsNavigationList: windowSelection.showsNavigationList),
                       minHeight: 560)
                // NSApp does not exist yet when the app is made, so the appearance is applied
                // again once the window is up.
                .onAppear { AppAppearance.apply(configuration.snapshot.settings.appearance) }
                // How the main window opens a pull request's own window.
                .pullRequestWindowOpening()
                // What File, Open in New Window opens while this window is in front.
                .focusedSceneValue(\.mainWindowSelectedPullRequest, model.selection)
        }
        .defaultSize(width: 1480, height: 900)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                if updater.isAvailable {
                    Button(AppUpdater.checkTitle) { updater.checkForUpdates() }
                        .disabled(!updater.canCheck)
                }
            }
            // Settings… and Command-comma open Settings over the main window.
            CommandGroup(replacing: .appSettings) {
                SettingsMenuItem(presenter: settingsPresenter)
            }
            CommandGroup(after: .sidebar) {
                Button(NavigationListButton.title(showing: windowSelection.showsNavigationList)) {
                    windowSelection.toggleNavigationList()
                }
                .keyboardShortcut("s", modifiers: [.control, .command])
            }
            // File, Open in New Window.
            PullRequestWindowCommands()
        }
        // A window of its own for each pull request opened.
        PullRequestWindows(model: model)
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
