import Foundation
import GitHubPRExplorerCore
import Observation
import SwiftUI

/// Where the window's stack of panes is, behind the `paneStackWindow` experiment, and the
/// selections that move it. See `WindowNavigation` in the core library for the model,
/// `PaneStackWindowView` for the window, and `planning/window-principles.md` for why.
///
/// The stack is one chain of selections. The window's part is `navigation`; over an open page,
/// the page's own part (a diff, a thread) is `AppModel.panePath`, as with the experiment off.
/// What a saved filter's list shows is the `AppModel`'s list (the chosen saved filter, the
/// grouping, the closed rows), and its selection, `AppModel.listSelection`, is kept equal to
/// the chain: it is set from `navigation`, and a change to it from the list's own logic (the
/// arrow keys in the search field, a title row closing over the selection, a card in an
/// overview) is read back into `navigation` by `listSelectionChanged`.
///
/// Nothing here animates. The window picks the motion from the stack before and after a change
/// (`WindowStackMotion`), so every change takes the right one however it was made.
@MainActor
@Observable
final class PaneStackNavigator {
    let model: AppModel
    private(set) var navigation: WindowNavigation
    /// What the person set by dragging the stack's edges.
    private(set) var geometry: WindowGeometry
    /// The height of the open page's fixed header, so a diff beside the file list starts below
    /// it. Measured by the page.
    var pageHeaderHeight: CGFloat = 0
    /// Where the arrow keys are in each list, by depth, while it differs from the list's
    /// selection. Not remembered: it is where the keyboard is, not a selection.
    private(set) var keyCursors: [Int: String] = [:]

    @ObservationIgnored private let windowState: UserDefaults?
    /// Window state, not configuration, apart from the keys the window uses with the
    /// experiment off.
    static let windowStateKey = AppModel.WindowState.paneStackPrefix + "navigation"
    /// The lists' widths are kept one key per kind, such as `PaneStackWindow.width.pullRequestList`,
    /// and the placements in one, `PaneStackWindow.placements`, with the order they were made in,
    /// `PaneStackWindow.placementRanks`.
    static let geometryPrefix = AppModel.WindowState.paneStackPrefix

    init(model: AppModel, windowState: UserDefaults? = nil) {
        self.model = model
        self.windowState = windowState
        navigation = windowState?.string(forKey: Self.windowStateKey).flatMap(WindowNavigation.init(storedValue:)) ?? WindowNavigation()
        var widths: [WindowGeometry.Kind: CGFloat] = [:]
        for kind in WindowGeometry.Kind.allCases {
            widths[kind] = (windowState?.object(forKey: WindowGeometry.widthKey(kind, prefix: Self.geometryPrefix)) as? Double)
                .map { CGFloat($0) }
        }
        // The keys the build before placements wrote per kind (`WindowGeometry.legacyKeys`) are
        // not read: they held the room the layout made as if it had been chosen.
        let stored = windowState?.dictionary(forKey: WindowGeometry.placementsKey(prefix: Self.geometryPrefix)) ?? [:]
        let placements = stored.compactMapValues { ($0 as? Double).map { CGFloat($0) } }
        let ranks = (windowState?.dictionary(forKey: WindowGeometry.ranksKey(prefix: Self.geometryPrefix)) ?? [:])
            .compactMapValues { $0 as? Int }
        geometry = WindowGeometry(widths: widths, placements: placements, ranks: ranks)
        if let page = navigation.pageDepth { lastPageChain = Array(navigation.entries.prefix(page)) }
    }

    // MARK: What the stack holds

    /// The page's depth in the whole stack, and so the depth its diff and thread sit above.
    var pageDepth: Int? { navigation.pageDepth }

    /// Every pane over the navigation list, oldest first: the window's selections, then the
    /// page's own panes when a page is open. What the motion is chosen from.
    var stack: [String] {
        pageDepth != nil ? navigation.entries + model.panePath.entries : navigation.entries
    }

    /// The whole stack's depth.
    var depth: Int { stack.count }

    /// The saved filter a pane shows, or nil when it is gone.
    func savedFilter(_ id: String) -> SavedFilter? { model.savedFilters.first { $0.id == id } }

    /// What the pane at a depth of the whole stack has selected, as a path entry.
    func selection(at depth: Int) -> String? {
        let all = stack
        return depth >= 0 && depth < all.count ? all[depth] : nil
    }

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
    /// Settings on a section (Manage Layouts…, Manage Saved Filters…): selects Settings in the
    /// navigation list, and the section when one is given. With no section, a section already
    /// open stays open, so Command-comma never closes what is shown; with Settings not yet
    /// selected, its list opens with nothing chosen. Never a release.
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

    /// Settings, Layouts' Edit on a Pull Request…: leaves the Settings panes for a pull request's
    /// page, in Edit Layout on the layout `id`. The page is the one last open, over the lists it
    /// was opened from; or, when none was open since launch, the first pull request of the saved
    /// filter the list shows. Settings is one click away again: its row, Command-comma, or Manage
    /// Layouts… under the cog, which opens Layouts.
    func editLayoutOnPage(_ id: String) {
        var entries = lastPageChain ?? []
        if entries.isEmpty {
            let open = model.listedPullRequests.first?.id
                ?? model.index.allPullRequests.first { $0.state == .open }?.id
            if let open {
                entries = [WindowPane.savedFilter(id: model.selectedFilterID).entry, WindowPane.pullRequest(id: open).entry]
            }
        }
        if !entries.isEmpty {
            prepareChain(entries)
            commit(WindowNavigation(entries: entries))
            validate()
        }
        model.beginEditingLayout(id: id)
    }

    /// The window's selections up to the last page that was open, for Edit on a Pull Request….
    /// Not remembered across launches.
    private(set) var lastPageChain: [String]?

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

    /// Clears the selection of the pane at a depth of the whole stack: its pane and every pane
    /// above close. A click on the selected row, on empty space in a list, or Escape.
    func release(at depth: Int) {
        if let pageDepth, depth >= pageDepth {
            model.panePath.goBack(to: depth - pageDepth)
            return
        }
        var next = navigation
        next.release(at: depth)
        commit(next)
    }

    /// Escape: releases the topmost selection, the page's own panes first. False at the
    /// navigation list with nothing selected, so Escape means what it meant before.
    @discardableResult
    func releaseTop() -> Bool {
        guard depth > 0 else { return false }
        release(at: depth - 1)
        return true
    }

    /// A pull request's selection changed in the list of a saved filter's pane, by the list's
    /// own logic: the arrow keys in the search field, a title row closing over the selected
    /// row, a change of grouping, or a card in an overview. The chain follows it.
    func listSelectionChanged(to selection: ListSelection?, listAt depth: Int) {
        guard case .savedFilter? = navigation.pane(at: depth), selection != listSelection(at: depth) else { return }
        switch selection {
        case .pullRequest(let id)?: select(.pullRequest(id: id), at: depth)
        case .group(let id)?: select(.groupOverview(id: id), at: depth)
        case nil:
            // The Overview row is not a row of the tree, so the tree selecting nothing leaves it.
            if navigation.pane(at: depth + 1) != .listOverview { release(at: depth) }
        }
    }

    /// What a saved filter's list at a depth has selected, as the list's own selection.
    func listSelection(at depth: Int) -> ListSelection? {
        switch navigation.pane(at: depth + 1) {
        case .pullRequest(let id)?: .pullRequest(id)
        case .groupOverview(let id)?: .group(id)
        default: nil
        }
    }

    // MARK: The page's own panes

    /// A click on a file in the file list, or in the Files block: opens its diff, swaps the
    /// diff to it, or releases the diff when it is the open file.
    func toggleFile(_ path: String) {
        if model.panePath.openFilePath == path {
            model.panePath = PaneStackPath()
        } else {
            model.openFile(path)
        }
    }

    /// The arrow keys in the file list: the diff follows, as a swap.
    func openFile(_ path: String) {
        model.openFile(path)
    }

    /// A click on a thread in the diff: opens it, swaps to it, or releases it when it is open.
    func toggleThread(_ id: String) {
        if model.panePath.openThreadID == id {
            model.panePath.goBack(to: 1)
        } else {
            model.openThread(id)
        }
    }

    /// A click on a thread in the Threads block: its file's diff with the thread on top, or
    /// back to the page when it is the open thread.
    func toggleThread(_ id: String, from pullRequest: PullRequest) {
        if model.panePath.openThreadID == id {
            model.panePath = PaneStackPath()
        } else {
            model.showThread(id, in: pullRequest)
        }
    }

    // MARK: The edges

    /// A drag on a top list's trailing edge. Remembered when the drag ends.
    func setWidth(_ width: CGFloat, for kind: WindowGeometry.Kind) {
        geometry.setWidth(width, for: kind)
    }

    func resetWidth(_ kind: WindowGeometry.Kind) {
        geometry.resetWidth(kind)
        rememberGeometry()
    }

    /// A drag on a sheet's leading edge or grip, while it lasts: the stack's kinds, the pane
    /// dragged, where every pane was when it began, and the geometry then, which every step of
    /// the drag starts from.
    private(set) var drag: (kinds: [WindowGeometry.Kind], pane: Int, start: WindowStackLayout.Placement,
                            geometry: WindowGeometry)?

    /// Pane `pane`'s leading edge was dragged `translation` points from where it was when the
    /// drag began. The first call of a drag starts it from `placement`, the stack as drawn.
    /// What it writes is a placement by hand, and the stack is drawn from it, so what shows
    /// is what the drag leaves.
    func dragEdge(_ kinds: [WindowGeometry.Kind], pane: Int, placement: WindowStackLayout.Placement,
                  windowWidth: CGFloat, by translation: CGFloat) {
        if drag == nil || drag?.kinds != kinds || drag?.pane != pane { drag = (kinds, pane, placement, geometry) }
        guard let drag else { return }
        var next = drag.geometry
        next.drag(kinds, windowWidth: windowWidth, mode: model.diffMode, pane: pane, start: drag.start, by: translation)
        geometry = next
    }

    /// The drag ended: what it placed is remembered.
    func endDrag() {
        drag = nil
        rememberGeometry()
    }

    /// A double click on a sheet's leading edge or grip: that sheet, and only it, goes back to
    /// where the layout puts it.
    func resetPlacement(_ kinds: [WindowGeometry.Kind], pane: Int) {
        drag = nil
        geometry.resetPlacement(kinds, pane: pane)
        rememberGeometry()
    }

    /// Writes every list's width, one key each, and the placements, in one key, and removes
    /// any key left at its default, and the keys the build before placements wrote.
    func rememberGeometry() {
        guard let windowState else { return }
        for kind in WindowGeometry.Kind.allCases {
            let key = WindowGeometry.widthKey(kind, prefix: Self.geometryPrefix)
            if let width = geometry.widths[kind] { windowState.set(Double(width), forKey: key) } else { windowState.removeObject(forKey: key) }
            for legacy in WindowGeometry.legacyKeys(kind, prefix: Self.geometryPrefix) { windowState.removeObject(forKey: legacy) }
        }
        let key = WindowGeometry.placementsKey(prefix: Self.geometryPrefix)
        let ranksKey = WindowGeometry.ranksKey(prefix: Self.geometryPrefix)
        if geometry.placements.isEmpty {
            windowState.removeObject(forKey: key)
            windowState.removeObject(forKey: ranksKey)
        } else {
            windowState.set(geometry.placements.mapValues { Double($0) }, forKey: key)
            windowState.set(geometry.ranks, forKey: ranksKey)
        }
    }

    /// Sets what a drag sets, all at once, for renders that show a drag's result.
    func setGeometry(_ geometry: WindowGeometry) {
        self.geometry = geometry
        rememberGeometry()
    }

    // MARK: Keeping it valid

    /// Drops the panes that are gone, and whatever was above them: a saved filter deleted
    /// since, or a title row no longer in its list's tree. A pull request missing from the
    /// index keeps its pane, which says so, because in GitHub mode the window opens on the
    /// mock world before the saved index arrives.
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
            case .groupOverview(let id):
                guard case .savedFilter? = current.pane(at: depth - 1) else { return false }
                return model.listTree.group(id: id) != nil
            case .listOverview:
                return WindowNavigation.listsOfferOverviewRow && current.pane(at: depth - 1)?.isPullRequestList == true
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
        let before = navigation
        navigation = next
        // The page's panes belong to the page.
        if before.openPullRequestID != next.openPullRequestID || next.pageDepth == nil, !model.panePath.isAtBase {
            model.panePath = PaneStackPath()
        }
        keyCursors = keyCursors.filter { $0.key <= next.depth }
        if let page = next.pageDepth { lastPageChain = Array(next.entries.prefix(page)) }
        syncModel()
        windowState?.set(navigation.storedValue, forKey: Self.windowStateKey)
    }

    /// Keeps the model's list selection equal to the chain: the saved filter's list shows the
    /// row the chain has selected, and the page the model draws is the open one.
    private func syncModel() {
        let listDepth = (1...max(1, navigation.depth)).first {
            if case .savedFilter = navigation.pane(at: $0) { true } else { false }
        }
        let wanted: ListSelection? = if let listDepth {
            listSelection(at: listDepth)
        } else {
            navigation.openPullRequestID.map(ListSelection.pullRequest)
        }
        if model.listSelection != wanted { model.listSelection = wanted }
    }
}
