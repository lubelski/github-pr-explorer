import AppKit
import GitHubPRExplorerCore
import SwiftUI

/// The app's main window and its Settings window. Started from `main.swift`, which handles
/// `--render-previews` first, so a render never opens the real configuration folder.
///
/// It reads the built-in mock world through the index, with no network and no sign-in, until
/// `pullRequestSource` is `github`. Then `SyncModel` runs the sync and hands the window each
/// new index. What can be configured comes from the configuration folder, through
/// `ConfigurationModel`.
struct GitHubPRExplorerApp: App {
    @State private var model: AppModel
    @State private var configuration: ConfigurationModel
    @State private var updater: AppUpdater
    @State private var sync: SyncModel
    /// The window's stack of panes, for the `paneStackWindow` experiment.
    @State private var navigator: PaneStackNavigator

    init() {
        let model = AppModel(
            index: MockWorld.standard.index,
            now: MockWorld.now,
            library: .builtIn(),
            selection: MockWorld.workedExample,
            windowState: .standard)
        let configuration = ConfigurationModel(store: ConfigurationStore(folder: ConfigurationStore.defaultFolder))
        let updater = AppUpdater()
        let sync = SyncModel(app: model)
        let navigator = PaneStackNavigator(model: model, windowState: .standard)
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
        // Stars, and Watch Repository from the "starred, not watched" mark, too.
        model.starStore = configuration
        // And a layout edited on the page.
        model.layoutWriter = configuration
        configuration.start()
        _model = State(initialValue: model)
        _configuration = State(initialValue: configuration)
        _updater = State(initialValue: updater)
        _sync = State(initialValue: sync)
        _navigator = State(initialValue: navigator)
    }

    /// The window as it has always been, or with the `paneStackWindow` experiment on, one
    /// stack of panes over a navigation list.
    @ViewBuilder private var mainWindow: some View {
        if model.usesPaneStack {
            PaneStackWindowView(model: model, navigator: navigator, updater: updater,
                                settings: SettingsPaneContext(configuration: configuration, context: settingsContext))
        } else {
            MainWindowView(model: model, updater: updater)
        }
    }

    /// What Settings needs besides the configuration, in its window and in its panes.
    private var settingsContext: SettingsContext {
        SettingsContext(build: .current, world: .standard, updater: updater, sync: sync,
                        index: { [model] in model.index }, now: { [model] in model.now })
    }

    var body: some Scene {
        Window(AppName.display, id: "main") {
            mainWindow
                .environment(\.hidesBotEventsInActivity, model.hidesBotEventsInActivity)
                // Set Shorthand on a row of the list writes the same file Settings does.
                .environment(\.shorthandWriter, ShorthandWriter { [configuration] kind, target, text in
                    if let text {
                        configuration.setShorthand(kind, for: target, to: text, author: .mainWindow)
                    } else {
                        configuration.removeShorthand(kind, for: target, author: .mainWindow)
                    }
                })
                .frame(minWidth: 900, minHeight: 560)
                // NSApp does not exist yet when the app is made, so the appearance is applied
                // again once the window is up.
                .onAppear { AppAppearance.apply(configuration.snapshot.settings.appearance) }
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
            // With the pane stack on, Settings… and Command-comma open Settings as panes of the
            // main window. Off, the Settings scene's own item opens the Settings window.
            if model.usesPaneStack {
                CommandGroup(replacing: .appSettings) {
                    PaneStackSettingsMenuItem(navigator: navigator)
                }
            }
            CommandGroup(after: .sidebar) {
                // The pane stack has no list to hide: the list is not toggled any more.
                if !model.usesPaneStack {
                    Button(model.showsList ? "Hide Pull Request List" : "Show Pull Request List") {
                        withAnimation(.snappy) { model.showsList.toggle() }
                    }
                    .keyboardShortcut("s", modifiers: [.control, .command])
                }
                Divider()
                LayoutEditMenuItems(model: model, withShortcut: true)
            }
        }

        // The Settings scene puts Settings… in the app menu, with Command-comma.
        Settings {
            SettingsRootView(configuration: configuration, context: settingsContext)
                // Settings, Layouts' Edit on a Pull Request… opens the main window in edit mode.
                .environment(\.editLayoutOnPage, { [model] id in model.beginEditingLayout(id: id) })
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: SettingsRootView.size.width, height: SettingsRootView.size.height)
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
