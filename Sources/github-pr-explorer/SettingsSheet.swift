import AppKit
import GitHubPRExplorerCore
import Observation
import SwiftUI

// Settings opens as a sheet over the main window, from Settings… under the title bar's cog,
// Settings… in the app menu with Command-comma, and the places that open it on a section, such
// as Manage Saved Filters…. The owner: "Settings should become a modal again and get to it
// through top right menu." Before this it was a row of the navigation list, with its sections
// in the window's middle column.
//
// The sheet lists the sections at its side and shows the chosen one beside them, as the Mac
// apps' Settings windows do, and keeps one size whichever section shows. Done and Escape close it.

/// What Settings' sections need besides the window's model: the configuration and what each
/// section is given with it.
struct SettingsPaneContext {
    let configuration: ConfigurationModel
    let context: SettingsContext
}

/// Whether Settings is open over the main window, and which section it shows. The section is
/// remembered across launches, as window state under `Window.settingsSection`. Whether it is
/// open is not: the app never launches with Settings open.
@MainActor
@Observable
final class SettingsPresenter {
    var isPresented = false
    var section: SettingsSection {
        didSet {
            guard section != oldValue else { return }
            if section == .general {
                windowState?.removeObject(forKey: Self.sectionKey)
            } else {
                windowState?.set(section.rawValue, forKey: Self.sectionKey)
            }
        }
    }

    @ObservationIgnored private let windowState: UserDefaults?
    /// The section Settings last showed, under `Window.settingsSection`.
    static let sectionKey = AppModel.WindowState.prefix + "settingsSection"

    init(windowState: UserDefaults? = nil, section: SettingsSection? = nil) {
        self.windowState = windowState
        self.section = section ?? windowState?.string(forKey: Self.sectionKey).flatMap(SettingsSection.init(rawValue:)) ?? .general
    }

    /// Opens Settings on `section`, or on the section it last showed when nil. Opening it
    /// while it is open only changes the section, so Command-comma never closes it.
    func open(_ section: SettingsSection? = nil) {
        if let section { self.section = section }
        isPresented = true
    }

    func close() { isPresented = false }
}

/// Settings as a sheet: the sections listed at its side, the chosen section beside them, and
/// Done at the foot. The list is drawn with the navigation list's rows rather than a sidebar
/// `List`, which an offscreen render draws with its selection as a solid block. The sheet keeps one size whichever section shows, so it never jumps.
struct SettingsSheet: View {
    @Bindable var presenter: SettingsPresenter
    let settings: SettingsPaneContext
    /// The sheet's size. Renders of a tall section pass a taller one.
    var size = SettingsSheet.size

    /// The size the Mac apps give a Settings window with many sections and lists.
    static let size = CGSize(width: 900, height: 620)
    static let sidebarWidth: CGFloat = 200

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sectionList
                    .frame(width: Self.sidebarWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Style.surface)
                Divider()
                SettingsSectionPane(section: presenter.section, settings: settings)
                    .id(presenter.section)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { presenter.close() }
                    // Escape closes the sheet. Return is left to the sections' own fields.
                    .keyboardShortcut(.cancelAction)
                    .help("Close Settings (Escape)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: size.width, height: size.height)
    }

    /// The sections, drawn as the navigation list's rows are. A click chooses one, and up and
    /// down move through them, the section swapping as they go.
    private var sectionList: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(SettingsSection.allCases) { section in
                    StackRow(icon: section.symbolName, title: Text(section.title), isSelected: presenter.section == section,
                             action: { presenter.section = section }) { _ in EmptyView() }
                }
            }
            .padding(.vertical, 8)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($sectionListFocused)
        .onAppear { sectionListFocused = true }
        .onKeyPress(.downArrow) { step(1) }
        .onKeyPress(.upArrow) { step(-1) }
    }

    @FocusState private var sectionListFocused: Bool

    private func step(_ offset: Int) -> KeyPress.Result {
        let all = SettingsSection.allCases
        guard let index = all.firstIndex(of: presenter.section) else { return .ignored }
        presenter.section = all[min(max(0, index + offset), all.count - 1)]
        return .handled
    }
}

/// One Settings section, on the window's background as it is there. Each section scrolls or
/// gives way in its own view when it is taller than the sheet: the forms scroll, and the
/// sections built on a list give the list what is left. Coming forward reads the folder again,
/// in case an edit was missed.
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

/// Settings… in the app menu, with Command-comma: brings the main window forward and opens
/// Settings over it.
struct SettingsMenuItem: View {
    let presenter: SettingsPresenter
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Settings\u{2026}") {
            openWindow(id: "main")
            NSApplication.shared.activate()
            presenter.open()
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}
