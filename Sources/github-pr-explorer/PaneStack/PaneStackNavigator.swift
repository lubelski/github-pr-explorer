import Foundation
import GitHubPRExplorerCore
import Observation
import SwiftUI

/// Where the window's stack of panes is, behind the `paneStackWindow` experiment, and the
/// choices that move it. See `WindowNavigation` in the core library for the model and
/// `PaneStackWindowView` for the window.
///
/// The stack's own state is `navigation`. What a saved filter's list shows is the `AppModel`'s
/// list state (the chosen saved filter, the grouping, the closed rows, the selection), which
/// the model keeps under keys of its own while the experiment is on. The open pull request is
/// the model's selection, so the page's own panes, a diff and a thread, work as they do today.
@MainActor
@Observable
final class PaneStackNavigator {
    let model: AppModel
    private(set) var navigation: WindowNavigation
    /// Fades in place of sliding, from the window's Reduce Motion setting.
    var reduceMotion = false
    /// The height of the open page's fixed header, so a diff beside the file list starts below
    /// it. Measured by the page.
    var pageHeaderHeight: CGFloat = 0

    @ObservationIgnored private let windowState: UserDefaults?
    /// Window state, not configuration, apart from the keys the window uses with the
    /// experiment off.
    static let windowStateKey = AppModel.WindowState.paneStackPrefix + "navigation"

    init(model: AppModel, windowState: UserDefaults? = nil) {
        self.model = model
        self.windowState = windowState
        navigation = windowState?.string(forKey: Self.windowStateKey).flatMap(WindowNavigation.init(storedValue:)) ?? WindowNavigation()
    }

    // MARK: What the stack holds

    /// The page's depth in the whole stack, and so the depth its diff and thread sit above.
    var pageDepth: Int? { navigation.pageDepth }

    /// The whole stack's depth: the navigation panes, then the page's own panes over the page.
    var depth: Int { navigation.depth + (pageDepth != nil ? model.panePath.depth : 0) }

    /// The saved filter a pane shows, or nil when it is gone.
    func savedFilter(_ id: String) -> SavedFilter? { model.savedFilters.first { $0.id == id } }

    // MARK: Choosing

    /// A row of the navigation list. Settings opens the Settings window and opens no pane.
    func choose(_ row: NavigationRow, openSettings: () -> Void) {
        guard let pane = row.pane else {
            openSettings()
            return
        }
        open(pane, from: 0)
        change { $0.setCursor(row.id, at: 0) }
    }

    /// Opens a pane from the pane at a depth, closing what was above it.
    func open(_ pane: WindowPane, from depth: Int) {
        switch pane {
        case .savedFilter(let id):
            // A saved filter's list is the model's list. Reopening the one it shows keeps its
            // selection; another starts with nothing selected, beside its overview.
            if model.selectedFilterID != id || navigation.pane(at: depth + 1) != pane {
                if model.selectedFilterID != id { model.chooseFilter(id) }
                model.listSelection = nil
            }
        case .pullRequest(let id):
            if model.selection != id { model.selection = id }
        default:
            break
        }
        change { $0.open(pane, from: depth) }
    }

    /// The selection of the list in a saved filter's pane changed, by a click, the arrow keys,
    /// a card in its overview or a row closing over it: a pull request opens its page over the
    /// list, and a title row or nothing closes the page, so the overview shows beside the list.
    func listSelectionChanged(to selection: ListSelection?, listAt depth: Int) {
        guard navigation.depth >= depth else { return }
        if case .pullRequest(let id)? = selection {
            if navigation.pane(at: depth + 1) != .pullRequest(id: id) {
                change { $0.open(.pullRequest(id: id), from: depth) }
            }
        } else if navigation.depth > depth {
            goBack(to: depth)
        }
    }

    /// Marks a row of a pane without opening it, as the up and down keys do in a list of
    /// things.
    func setCursor(_ row: String?, at depth: Int) {
        change(animated: false) { $0.setCursor(row, at: depth) }
    }

    // MARK: Going back

    /// Escape: closes the frontmost pane, the page's own panes first. False at the
    /// navigation list, so Escape means what it meant before.
    @discardableResult
    func goBack() -> Bool {
        if pageDepth != nil, !model.panePath.isAtBase {
            animate { _ = self.model.panePath.goBack() }
            return true
        }
        guard !navigation.isAtBase else { return false }
        goBack(to: navigation.depth - 1)
        return true
    }

    /// A click on a pane's peek, or its back button: every pane above it closes.
    func goBack(to depth: Int) {
        if let pageDepth, depth >= pageDepth {
            animate { self.model.panePath.goBack(to: depth - pageDepth) }
            return
        }
        animate {
            // The page's own panes belong to the page.
            self.model.panePath = PaneStackPath()
            self.navigation.goBack(to: depth)
        }
        remember()
    }

    // MARK: Keeping it valid

    /// Drops the panes of a saved filter that is gone, and whatever was above them. A pull
    /// request missing from the index keeps its pane, which says so, because in GitHub mode
    /// the window opens on the mock world before the saved index arrives.
    func validate() {
        let ids = Set(model.savedFilters.map(\.id))
        let checked = navigation.validated { pane in
            if case .savedFilter(let id) = pane { return ids.contains(id) }
            return true
        }
        if checked != navigation {
            navigation = checked
            if pageDepth == nil { model.panePath = PaneStackPath() }
            remember()
        }
        // A saved filter's pane shows the model's list, so the two agree after a launch.
        for depth in stride(from: 1, through: navigation.depth, by: 1) {
            if case .savedFilter(let id)? = navigation.pane(at: depth), model.selectedFilterID != id {
                model.chooseFilter(id)
            }
        }
        // The page shows the model's selection, so the two agree after a launch.
        if let id = navigation.openPullRequestID, model.selection != id, model.index.pullRequest(id: id) != nil {
            model.selection = id
        }
    }

    // MARK: Helpers

    private func change(animated: Bool = true, _ body: @escaping (inout WindowNavigation) -> Void) {
        let before = navigation
        if animated {
            animate { body(&self.navigation) }
        } else {
            body(&navigation)
        }
        // The page's panes close with the page.
        if before.openPullRequestID != navigation.openPullRequestID, !model.panePath.isAtBase {
            model.panePath = PaneStackPath()
        }
        remember()
    }

    private func animate(_ body: @escaping () -> Void) {
        withAnimation(PaneMotion.animation(reduceMotion: reduceMotion), body)
    }

    private func remember() {
        windowState?.set(navigation.storedValue, forKey: Self.windowStateKey)
    }
}
