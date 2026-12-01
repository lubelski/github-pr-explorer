import AppKit
import PRInspectorCore
import Observation
import SwiftUI

// Settings is an ordinary window of its own (Figma rows F.10 and F.15), opened by Settings… in
// the app menu with Command-comma, and by Settings… under the cog at the right of the main
// window's title bar. It stays open beside the main window, so a switch can be flipped and its
// effect seen in the list. Opening it again brings it forward. The owner: "settings should be a
// window not a weirdo OSX modal". Until 2026-11-30 it was a sheet over the main window.
//
// It follows the shared recipe for the Mac apps' Settings windows: a sidebar of sections at a
// fixed width, beside the chosen section, in a window of the size the apps with many sections
// and lists use. Two things go past the recipe, each built of the system's own controls:
// Debugging opens to sections of its own, nested in the sidebar, and a repository in the
// Repositories table opens a page of its own, with a way back.

/// What Settings' sections need besides the navigation: the configuration and what each section
/// is given with it.
struct SettingsWindowContext {
    let configuration: ConfigurationModel
    let context: SettingsContext
}

/// Which section Settings shows, and whether a repository's page is open over Repositories.
/// The section is remembered across launches, as window state under `Window.settingsSection`,
/// as it was while Settings was a sheet. Which repository's page is open is not.
@MainActor
@Observable
final class SettingsNavigation {
    /// The section showing. Never a group such as Debugging: choosing one shows its first section.
    private(set) var section: SettingsSection
    /// The repository whose page shows in place of the Repositories table, by name. Nil shows
    /// the table.
    var repository: String?
    /// Whether Debugging's sections show under it in the sidebar. They do at first, and whenever
    /// one of them is chosen.
    var showsDebugging = true

    @ObservationIgnored private let windowState: UserDefaults?
    /// The section Settings last showed, under `Window.settingsSection`.
    static let sectionKey = AppModel.WindowState.prefix + "settingsSection"

    init(windowState: UserDefaults? = nil, section: SettingsSection? = nil) {
        self.windowState = windowState
        // A section remembered as "debugging", from before it had sections, shows Sync.
        let remembered = windowState?.string(forKey: Self.sectionKey).flatMap(SettingsSection.init(rawValue:))
        self.section = (section ?? remembered ?? .general).shown
    }

    /// Shows a section, or a group's first section. Another section closes a repository's page.
    func show(_ wanted: SettingsSection) {
        let shown = wanted.shown
        if shown.parent != nil { showsDebugging = true }
        guard shown != section else { return }
        section = shown
        repository = nil
        if shown == .general {
            windowState?.removeObject(forKey: Self.sectionKey)
        } else {
            windowState?.set(shown.rawValue, forKey: Self.sectionKey)
        }
    }

    /// Opens a repository's page, over Repositories.
    func openRepository(_ name: String) {
        show(.repositories)
        repository = name
    }

    /// Back to the Repositories table.
    func closeRepository() { repository = nil }
}

/// The Settings window's scene: one window, opened by its id, never at launch and never
/// restored, with no item of its own in the Window menu. Settings… opens it.
struct SettingsWindow: Scene {
    static let id = "settings"
    /// Its title, in the title bar, the Window menu and Mission Control, as F.10 draws it.
    static let title = "\(AppName.display) Settings"

    let navigation: SettingsNavigation
    let settings: SettingsWindowContext

    var body: some Scene {
        Window(Self.title, id: Self.id) {
            SettingsWindowView(navigation: navigation, settings: settings)
                .frame(minWidth: SettingsWindowView.minimumSize.width, minHeight: SettingsWindowView.minimumSize.height)
        }
        .defaultSize(SettingsWindowView.size)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()
    }
}

/// Settings: the sections in a sidebar of fixed width, the chosen one beside it. A plain row
/// rather than a split view, so the sidebar cannot be dragged, collapsed or toggled, as the
/// recipe has it. The sidebar is the system's list, so clicks and the arrow keys behave as in
/// any Mac sidebar, and Debugging's sections sit under it in a disclosure group.
struct SettingsWindowView: View {
    @Bindable var navigation: SettingsNavigation
    let settings: SettingsWindowContext

    /// The size the Mac apps give a Settings window with many sections and lists, which it opens
    /// at, and the least it can be made.
    nonisolated static let size = CGSize(width: 900, height: 620)
    nonisolated static let minimumSize = CGSize(width: 760, height: 480)
    nonisolated static let sidebarWidth: CGFloat = 200

    @Environment(\.isRenderingPreview) private var rendering

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: Self.sidebarWidth)
            Divider()
            SettingsSectionPane(section: navigation.section, settings: settings, navigation: navigation)
                .id(navigation.section)
        }
        .standardTitleBar(title: SettingsWindow.title)
    }

    private var sidebar: some View {
        List(selection: Binding<SettingsSection?>(
            // A render draws the selection itself: an offscreen list draws it as a solid block.
            get: { rendering ? nil : navigation.section },
            set: { if let section = $0 { navigation.show(section) } }
        )) {
            ForEach(SettingsSection.sidebar) { section in
                if section.children.isEmpty {
                    row(section)
                } else {
                    DisclosureGroup(isExpanded: $navigation.showsDebugging) {
                        ForEach(section.children) { row($0) }
                    } label: {
                        row(section)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ section: SettingsSection) -> some View {
        // The sidebar draws the selected row's title heavier, which widens it. A weight on the
        // title's own Text keeps one weight across hover and selection.
        Label {
            Text(section.title).fontWeight(.regular)
        } icon: {
            Image(systemName: section.symbolName)
        }
        .tag(section)
        .settingsPreviewSelection(navigation.section == section, rendering: rendering)
    }
}

extension View {
    /// Draws a sidebar row as selected in a render, where the list draws no selection.
    func settingsPreviewSelection(_ selected: Bool, rendering: Bool) -> some View {
        listRowBackground(
            rendering && selected
                ? RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .unemphasizedSelectedContentBackgroundColor)).padding(.horizontal, 10)
                : nil)
    }
}

/// One Settings section, on the window's background. Each section scrolls or gives way in its
/// own view when it is taller than the window: the forms scroll, and the sections built on a
/// list or a table give it what is left. Coming forward reads the folder again, in case an edit
/// was missed.
struct SettingsSectionPane: View {
    let section: SettingsSection
    let settings: SettingsWindowContext
    let navigation: SettingsNavigation
    @Environment(\.isRenderingPreview) private var rendering

    var body: some View {
        SettingsSectionView(section: section, configuration: settings.configuration, context: settings.context, navigation: navigation)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .onAppear { if !rendering { settings.configuration.reloadFromDisk() } }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                if !rendering { settings.configuration.reloadFromDisk() }
            }
    }
}

/// Opens the Settings window, on a section when one is given, or brings it forward.
@MainActor
struct SettingsOpener {
    let navigation: SettingsNavigation
    let openWindow: OpenWindowAction

    func open(_ section: SettingsSection? = nil) {
        if let section { navigation.show(section) }
        openWindow(id: SettingsWindow.id)
        NSApplication.shared.activate()
    }
}

/// Settings… in the app menu, with Command-comma: opens the Settings window, or brings it
/// forward on the section it shows.
struct SettingsMenuItem: View {
    let navigation: SettingsNavigation
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Settings\u{2026}") {
            SettingsOpener(navigation: navigation, openWindow: openWindow).open()
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}
