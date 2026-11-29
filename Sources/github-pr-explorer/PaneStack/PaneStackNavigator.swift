import Foundation
import GitHubPRExplorerCore
import Observation
import SwiftUI

/// Where the main window is, and the selections that move it. See `WindowNavigation` in the
/// core library for the model, and `ListAndDetailsWindowView` for the window.
///
/// The window is one chain of selections: the navigation list's, then the list's, then the pull
/// request's. What a saved filter's list shows is the `AppModel`'s chosen saved filter, and the
/// model's selected pull request, `AppModel.selection`, is kept equal to the chain.
@MainActor
@Observable
final class PaneStackNavigator {
    let model: AppModel
    private(set) var navigation: WindowNavigation
    /// Whether the navigation list shows. Window state.
    private(set) var showsNavigationList: Bool
    /// Where the arrow keys are in each list, by depth, while it differs from the list's
    /// selection. Not remembered: it is where the keyboard is, not a selection.
    private(set) var keyCursors: [Int: String] = [:]

    @ObservationIgnored private let windowState: UserDefaults?
    /// Window state, not configuration: what is open, under `Window.navigation`.
    static let windowStateKey = AppModel.WindowState.prefix + "navigation"
    /// Whether the navigation list shows, under `Window.showsNavigationList`.
    static let showsNavigationListKey = AppModel.WindowState.prefix + "showsNavigationList"

    init(model: AppModel, windowState: UserDefaults? = nil) {
        self.model = model
        self.windowState = windowState
        navigation = windowState?.string(forKey: Self.windowStateKey).flatMap(WindowNavigation.init(storedValue:)) ?? WindowNavigation()
        showsNavigationList = (windowState?.object(forKey: Self.showsNavigationListKey) as? Bool) ?? true
    }

    // MARK: Carrying over what the windows before remembered

    /// On the first launch of this window, what the windows before it remembered becomes what
    /// is open, once (`RememberedWindowState.carried`): the window that had a row of tabs under
    /// `MainWindow.`, and the stack's under `PaneStackWindow.`. Their keys are read and left as
    /// they are, and nothing writes them again. Called when the configuration is first applied,
    /// since what is starred comes from it.
    func carryEarlierState() {
        guard let windowState, windowState.object(forKey: AppModel.WindowState.prefix + AppModel.WindowState.formatVersion) == nil
        else { return }
        typealias Keys = AppModel.WindowState
        let tabbed = Keys.tabbedPrefix, stackPrefix = Keys.stackPrefix
        let earlier = EarlierWindowState(
            tabbed: .init(selectedFilter: windowState.string(forKey: tabbed + Keys.selectedFilter),
                          listView: windowState.string(forKey: tabbed + Keys.listView),
                          selection: windowState.string(forKey: tabbed + Keys.selection)),
            stack: .init(navigation: windowState.string(forKey: stackPrefix + "navigation")))
        let carried = RememberedWindowState.carried(from: earlier, stars: model.stars)
        windowState.set(1, forKey: Keys.prefix + Keys.formatVersion)
        prepareChain(carried.navigation.entries)
        commit(carried.navigation)
        validate()
    }

    /// The button after the window buttons, and View, Hide Navigation List.
    func toggleNavigationList() {
        withAnimation(.snappy) { showsNavigationList.toggle() }
        if showsNavigationList {
            windowState?.removeObject(forKey: Self.showsNavigationListKey)
        } else {
            windowState?.set(false, forKey: Self.showsNavigationListKey)
        }
    }

    /// Sets what is open at once, for renders.
    func show(_ next: WindowNavigation, showsNavigationList: Bool = true) {
        prepareChain(next.entries)
        commit(next)
        self.showsNavigationList = showsNavigationList
    }

    // MARK: What is open

    /// The saved filter a pane shows, or nil when it is gone.
    func savedFilter(_ id: String) -> SavedFilter? { model.savedFilters.first { $0.id == id } }

    /// What the pane at a depth has selected, as a path entry.
    func selection(at depth: Int) -> String? { navigation.selection(at: depth) }

    /// Where the arrow keys are in the list at a depth: where they were left, or else the
    /// list's selection.
    func cursor(at depth: Int) -> String? { keyCursors[depth] ?? selection(at: depth) }

    func setCursor(_ row: String?, at depth: Int) { keyCursors[depth] = row }

    // MARK: Selecting

    /// A click on a row of the navigation list: it selects the row, or releases it when it is
    /// the selected one. Settings is a row like the others: its pane is its list of sections.
    func click(_ row: NavigationRow) {
        toggle(row.pane, at: 0)
    }

    // MARK: Settings

    /// Command-comma, Settings… in the app menu and under the cog, and the places that open
    /// Settings on a section (Manage Saved Filters…): selects Settings in the navigation list,
    /// and the section when one is given. With no section, a section already open stays open,
    /// so Command-comma never closes what is shown; with Settings not yet selected, its list
    /// opens with nothing chosen. Never a release.
    func openSettings(_ section: SettingsSection? = nil) {
        var next = navigation
        if next.selection(at: 0) != WindowPane.settings.entry {
            next.select(.settings, at: 0)
        }
        if let section {
            let pane = WindowPane.settingsSection(id: section.rawValue)
            if next.selection(at: 1) != pane.entry { next.select(pane, at: 1) }
        }
        if next != navigation { commit(next) }
    }

    /// The section a Settings section pane shows, or nil for a name the app does not have.
    static func settingsSection(_ pane: WindowPane?) -> SettingsSection? {
        guard case .settingsSection(let id)? = pane else { return nil }
        return SettingsSection(rawValue: id)
    }

    /// Selects a row of the pane at a depth, opening its pane over it in place of a sibling's.
    /// A row already selected stays selected, and what is above its pane closes.
    func select(_ pane: WindowPane, at depth: Int) {
        if navigation.selection(at: depth) == pane.entry {
            release(at: depth + 1)
            return
        }
        var next = navigation
        next.select(pane, at: depth)
        prepare(opening: pane)
        commit(next)
    }

    /// A click on a row of the pane at a depth: selects it, or releases it when it is the
    /// selected row.
    func toggle(_ pane: WindowPane, at depth: Int) {
        if navigation.selection(at: depth) == pane.entry {
            setCursor(pane.entry, at: depth)
            release(at: depth)
        } else {
            setCursor(nil, at: depth)
            select(pane, at: depth)
        }
    }

    /// Clears the selection of the pane at a depth: its pane and every pane above close. A
    /// click on the selected row, on empty space in a list, or the Left arrow.
    func release(at depth: Int) {
        var next = navigation
        next.release(at: depth)
        commit(next)
    }

    /// The list chose another saved filter by itself: Save as Filter… made a new one, Duplicate
    /// copied one, or the one it showed was deleted. The new filter's list takes the place of
    /// the one in the chain, opened the way its row would open it.
    func followChosenFilter(_ id: String) {
        guard let depth = (1...max(1, navigation.depth)).first(where: { navigation.pane(at: $0)?.isSavedFilter == true }),
              navigation.pane(at: depth) != .savedFilter(id: id) else { return }
        // In the list of saved filters it is a sibling; anywhere else, it opens as its row does.
        if case .collection(.savedFilters)? = navigation.pane(at: depth - 1) {
            select(.savedFilter(id: id), at: depth - 1)
        } else {
            commit(.opening(savedFilter: id, selection: nil, stars: model.stars))
        }
    }

    // MARK: Keeping it valid

    /// Drops the panes that are gone, and whatever was above them: a saved filter deleted
    /// since, or a pane this window no longer has. A pull request missing from the index keeps
    /// its pane, which says so, because in GitHub mode the window opens on the mock world before
    /// the saved index arrives.
    func validate() {
        let ids = Set(model.savedFilters.map(\.id))
        // A saved filter's pane shows the model's list, so the two agree after a launch.
        for depth in stride(from: 1, through: navigation.depth, by: 1) {
            guard case .savedFilter(let id)? = navigation.pane(at: depth) else { continue }
            if ids.contains(id), model.selectedFilterID != id { model.chooseFilter(id) }
            break
        }
        let current = navigation
        let checked = current.validated { pane, depth in
            switch pane {
            case .savedFilter(let id): return ids.contains(id)
            // Settings is selected in the navigation list only, and a section only over it.
            case .settings: return depth == 1
            case .settingsSection:
                return current.pane(at: depth - 1) == .settings && Self.settingsSection(pane) != nil
            default: return true
            }
        }
        if checked != navigation { commit(checked) } else { syncModel() }
    }

    // MARK: Helpers

    /// What the model needs before a chain of panes opens at once.
    private func prepareChain(_ entries: [String]) {
        for entry in entries { if let pane = WindowPane(entry: entry) { prepare(opening: pane) } }
    }

    /// What the model needs before a pane opens.
    private func prepare(opening pane: WindowPane) {
        if case .savedFilter(let id) = pane, model.selectedFilterID != id {
            model.chooseFilter(id)
        }
    }

    private func commit(_ next: WindowNavigation) {
        navigation = next
        keyCursors = keyCursors.filter { $0.key <= next.depth }
        syncModel()
        windowState?.set(navigation.storedValue, forKey: Self.windowStateKey)
    }

    /// Keeps the model's selected pull request equal to the chain's.
    private func syncModel() {
        let wanted = navigation.openPullRequestID
        if model.selection != wanted { model.selection = wanted }
    }
}
