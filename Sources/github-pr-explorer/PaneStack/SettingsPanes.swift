import AppKit
import GitHubPRExplorerCore
import SwiftUI

// Settings as panes of the window's stack, behind the `paneStackWindow` experiment. The
// owner: "settings should just be in another pane, not its own modal/window." Settings is a row
// of the navigation list, its sections are a list, and each section is a pane
// (`planning/window-principles.md`, the first principle).
//
// A section's pane draws `SettingsSectionView`, the view the Settings window draws beside its
// sidebar, so nothing is built twice. With the experiment off, the Settings window is as it was.

/// What Settings' panes need besides the window's model: the configuration and what the Settings
/// window is given with it.
struct SettingsPaneContext {
    let configuration: ConfigurationModel
    let context: SettingsContext
}

/// Settings' list of sections, in the order the Settings window has them: General first,
/// Experiments above Debugging, Debugging last. A click selects a section and slides in its
/// pane, a click on the selected one or on empty space releases it, and up and down select, as
/// the Settings window's sidebar does, so the section swaps.
struct SettingsListPane: View {
    let navigator: PaneStackNavigator
    let depth: Int
    var focusedDepth: FocusState<Int?>.Binding

    static func pane(_ section: SettingsSection) -> WindowPane { .settingsSection(id: section.rawValue) }

    var body: some View {
        let selected = navigator.navigation.selection(at: depth)
        let rows = SettingsSection.allCases.map { Self.pane($0).entry }
        VStack(spacing: 0) {
            Text("Settings")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)
            Divider()
            StackScrollList(release: { navigator.release(at: depth) }) {
                ForEach(SettingsSection.allCases) { section in
                    let pane = Self.pane(section)
                    StackRow(icon: section.symbolName, title: Text(section.title), isSelected: selected == pane.entry,
                             action: { navigator.toggle(pane, at: depth) }) { _ in EmptyView() }
                }
            }
        }
        .background(Style.surface)
        .focusable()
        .focusEffectDisabled()
        .focused(focusedDepth, equals: depth)
        .modifier(StackListKeys(
            rows: rows, cursor: navigator.cursor(at: depth),
            move: { entry in
                navigator.setCursor(nil, at: depth)
                if let pane = WindowPane(entry: entry) { navigator.select(pane, at: depth) }
            },
            toggle: { if let pane = WindowPane(entry: $0) { navigator.toggle(pane, at: depth) } },
            select: { if let pane = WindowPane(entry: $0) { navigator.select(pane, at: depth) } },
            back: { navigator.release(at: depth - 1) }))
    }
}

/// One Settings section as a pane: the view the Settings window shows, on the window's
/// background as it is there. Each section scrolls or gives way in its own view when it is
/// taller than the window: the forms scroll, and the sections built on a list give the list
/// what is left. Coming forward reads the folder again, as the Settings window does.
struct SettingsSectionPane: View {
    let section: SettingsSection
    let settings: SettingsPaneContext
    @Environment(\.isRenderingPreview) private var rendering

    var body: some View {
        SettingsSectionView(section: section, configuration: settings.configuration, context: settings.context)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .onAppear { if !rendering { settings.configuration.reloadFromDisk() } }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                if !rendering { settings.configuration.reloadFromDisk() }
            }
    }
}

/// Settings… in the app menu, with Command-comma, while the experiment is on: selects Settings
/// in the main window and brings that window forward, in place of opening the Settings window.
struct PaneStackSettingsMenuItem: View {
    let navigator: PaneStackNavigator
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Settings\u{2026}") {
            navigator.openSettings()
            PaneStackSettingsMenuItem.bringMainWindowForward(openWindow)
        }
        .keyboardShortcut(",", modifiers: .command)
    }

    /// The main window comes forward, as the Settings window did when it opened.
    static func bringMainWindowForward(_ openWindow: OpenWindowAction) {
        openWindow(id: "main")
        NSApplication.shared.activate()
    }
}
