import Foundation
import PRInspectorCore
import Observation
import SwiftUI

/// What the main window has selected, and whether its navigation list shows. See
/// `MainWindowSelection` in the core library for the model, and `ListAndDetailsWindowView` for
/// the window.
///
/// One list of the navigation list is always selected, and at most one pull request in it. The
/// list shows the `AppModel`'s chosen saved filter, and the model's selected pull request,
/// `AppModel.selection`, is kept equal to this one's.
@MainActor
@Observable
final class MainWindowSelectionModel {
    let model: AppModel
    private(set) var selection: MainWindowSelection
    /// Whether the navigation list shows. Window state.
    private(set) var showsNavigationList: Bool
    /// Which groups of a grouped list are open: as the list starts them, and then as the
    /// person clicks their headings. Kept while the app runs, not saved.
    var groupDisclosure = ListGroupDisclosure()
    /// Whether the window is key and the list has the keyboard, for the File menu's Return.
    var listKeyState = PullRequestTableKeyState()
    /// What the File menu asks of the list: what is selected in it, in the list's order.
    @ObservationIgnored let tableCommands = PullRequestTableCommands()

    @ObservationIgnored private let windowState: UserDefaults?
    /// Window state, not configuration: what is selected, under `Window.navigation`.
    static let windowStateKey = AppModel.WindowState.prefix + "navigation"
    /// Whether the navigation list shows, under `Window.showsNavigationList`.
    static let showsNavigationListKey = AppModel.WindowState.prefix + "showsNavigationList"
    /// Where the system's split view keeps the navigation list's width, in the same defaults.
    static let columnWidthsName = AppModel.WindowState.prefix + "navigationListWidth"
    /// Window state that only the details pane used, dropped at launch. The split view kept
    /// three columns' widths under `Window.columns`, the details pane's among them, until the
    /// pane went on 2026-11-30. Read under the new name, two columns never see the three, and
    /// the old entry is removed so it does not linger.
    static let retiredKeys = ["NSSplitView Subview Frames " + AppModel.WindowState.prefix + "columns"]

    init(model: AppModel, windowState: UserDefaults? = nil) {
        self.model = model
        self.windowState = windowState
        let stored = windowState?.string(forKey: Self.windowStateKey)
        let opened = MainWindowSelection.remembered(stored) ?? .pullRequests
        selection = opened
        showsNavigationList = (windowState?.object(forKey: Self.showsNavigationListKey) as? Bool) ?? true
        // What an earlier release kept, such as a chain through Repositories, is kept as it now
        // opens.
        if let windowState, let rewritten = MainWindowSelection.rewritten(stored) {
            windowState.set(rewritten, forKey: Self.windowStateKey)
        }
        for key in Self.retiredKeys where windowState?.object(forKey: key) != nil {
            windowState?.removeObject(forKey: key)
        }
    }

    /// The name the column widths are remembered under, or nil where nothing is remembered, as
    /// in renders.
    var columnWidthsAutosaveName: String? { windowState == nil ? nil : Self.columnWidthsName }

    // MARK: The navigation list

    /// The button after the window buttons, and View, Hide Navigation List.
    func toggleNavigationList() {
        setNavigationListShown(!showsNavigationList)
    }

    /// Shows or hides the navigation list: from the button, or a drag that collapsed its column
    /// or brought it back.
    func setNavigationListShown(_ shown: Bool) {
        guard shown != showsNavigationList else { return }
        showsNavigationList = shown
        if shown {
            windowState?.removeObject(forKey: Self.showsNavigationListKey)
        } else {
            windowState?.set(false, forKey: Self.showsNavigationListKey)
        }
    }

    /// Sets what is selected at once, for renders.
    func show(_ next: MainWindowSelection, showsNavigationList: Bool = true) {
        commit(next)
        self.showsNavigationList = showsNavigationList
    }

    // MARK: Selecting

    /// Selects a list in the navigation list. Another list starts with no pull request
    /// selected; the list already selected keeps its.
    func selectList(_ id: String) {
        guard id != selection.listID else { return }
        commit(MainWindowSelection(listID: id))
    }

    /// Selects a pull request in the list.
    func selectPullRequest(_ id: PullRequest.ID) {
        guard id != selection.pullRequestID else { return }
        commit(MainWindowSelection(listID: selection.listID, pullRequestID: id))
    }

    /// The model chose another saved filter by itself: Save as List… made a new one, Duplicate
    /// copied one, or the one shown was deleted. Its list is selected in its place, and the pull
    /// request selected stays selected, as it does when a list that is gone gives way to Pull
    /// Requests (`validate`).
    func followChosenFilter(_ id: String) {
        guard id != selection.listID else { return }
        commit(MainWindowSelection(listID: id, pullRequestID: selection.pullRequestID))
    }

    // MARK: Groups

    /// Whether a group of the list shown is open.
    func isGroupOpen(_ group: PullRequestGroup) -> Bool {
        groupDisclosure.isOpen(group.id, in: selection.listID, grouping: model.lists.arrangement.grouping)
    }

    /// A click on a group's heading.
    func setGroup(_ group: PullRequestGroup, open: Bool) {
        groupDisclosure.set(open, group.id, in: selection.listID)
    }

    /// Opens the group that holds the selected pull request when it is closed only because the
    /// list starts its groups closed, so the selection shows (`ListGroupDisclosure.revealSelection`).
    func revealSelection(in arranged: ArrangedPullRequests) {
        var disclosure = groupDisclosure
        if disclosure.revealSelection(selection.pullRequestID, in: arranged, listID: selection.listID,
                                      grouping: model.lists.arrangement.grouping) {
            groupDisclosure = disclosure
        }
    }

    // MARK: Keeping it valid

    /// A list deleted since gives way to Pull Requests (`MainWindowSelection.validated`). A pull
    /// request missing from the index stays selected, and shows selected again once it is back,
    /// because in GitHub mode the window opens on the mock world before the saved index arrives.
    func validate() {
        let checked = selection.validated(listIDs: Set(model.savedFilters.map(\.id)))
        if checked != selection { commit(checked) } else { syncModel() }
    }

    // MARK: Helpers

    private func commit(_ next: MainWindowSelection) {
        selection = next
        syncModel()
        windowState?.set(selection.storedValue, forKey: Self.windowStateKey)
    }

    /// Keeps the model's saved filter and selected pull request equal to this selection.
    private func syncModel() {
        if model.savedFilters.contains(where: { $0.id == selection.listID }), model.selectedFilterID != selection.listID {
            model.chooseFilter(selection.listID)
        }
        if model.selection != selection.pullRequestID { model.selection = selection.pullRequestID }
    }
}
