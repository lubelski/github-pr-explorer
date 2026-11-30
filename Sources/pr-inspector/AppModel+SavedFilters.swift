import Foundation
import PRInspectorCore

/// Where the main window writes saved filters. `ConfigurationModel` is the one the app uses, so
/// every change lands in `saved-filters.json` through `ConfigurationStore`, is kept in History,
/// and comes back to the window through `AppModel.apply`, as a change made on disk does.
@MainActor
protocol SavedFilterStore: AnyObject {
    /// Each returns whether the change was made. A refused change is logged and beeps.
    @discardableResult func addSavedFilter(_ saved: SavedFilter, at position: Int?) -> Bool
    @discardableResult func changeSavedFilter(id: String, _ change: @escaping (inout SavedFilter) -> Void) -> Bool
    @discardableResult func moveSavedFilter(id: String, to position: Int) -> Bool
    @discardableResult func removeSavedFilter(id: String) -> Bool
}

/// The saved filter a list shows, a filter applied on it and not saved, and the changes the
/// window makes to saved filters.
extension AppModel {
    /// The saved filter chosen, or Everything when its id is gone.
    var selectedFilter: SavedFilter { lists.chosen }

    /// The filter the list shows: the one applied on it, or else its saved filter's own.
    var currentFilter: PullRequestFilter { lists.shown }

    /// True when a filter is applied on the list that its saved filter does not have, so the
    /// list's header says "Filtered" or "Edited" and offers to clear or save it.
    var hasUnsavedFilter: Bool { lists.hasChange }

    /// The list's pull requests as it shows them: the filter shown, then the chosen list's sort
    /// and grouping (`ListArrangement.arranged`).
    func arrangedPullRequests() -> ArrangedPullRequests {
        let context = filterContext
        let matching = currentFilter.pullRequests(in: openPullRequests, context: context)
        return lists.arrangement.arranged(matching, context: ListArrangementContext(filter: context, shorthands: shorthands))
    }

    /// The open pull requests in the index, which a filter's count is out of.
    var openPullRequests: [PullRequest] {
        index.allPullRequests.filter { $0.state == .open }
    }

    /// What a filter keeps of the open pull requests, with a count by status, for the
    /// popovers' footers.
    func evaluate(_ filter: PullRequestFilter) -> FilterEvaluation {
        filter.evaluate(openPullRequests, context: filterContext)
    }

    /// How the popovers name values: people by their names, and shorthands where set.
    var filterValueNames: FilterValueNames {
        FilterValueNames(pullRequests: index.allPullRequests, shorthands: shorthands)
    }

    /// The values a condition offers for a field, with counts.
    func valueChoices(for field: FilterField) -> FilterValueChoices {
        FilterValueChoices(field: field, pullRequests: index.allPullRequests, context: filterContext, names: filterValueNames)
    }

    // MARK: Choosing

    /// Chooses the saved filter the list shows. A filter applied on the one before is dropped.
    func chooseFilter(_ id: String) {
        lists.choose(id)
    }

    /// Called when the list's saved filter changes, after the filter applied on the old one is
    /// dropped.
    func didChooseFilter(from old: String) {
        showsFilterPopover = false
        showsSaveListPopover = false
    }

    /// Takes in the saved filters after a change from anywhere: the window, Settings, a hand
    /// edit, `ctl` or MCP. A chosen filter that is gone gives way to Everything.
    func applySavedFilters(_ filters: [SavedFilter]) {
        guard filters != savedFilters else { return }
        lists.takeIn(filters)
        if let editingFilterID, !filters.contains(where: { $0.id == editingFilterID }) {
            self.editingFilterID = nil
        }
    }

    // MARK: Applying

    /// Apply in the Filter popover. A filter the list already has is no change, so the header
    /// stays plain.
    func applyFilter(_ filter: PullRequestFilter) {
        lists.apply(filter)
    }

    /// Clear on Pull Requests and Revert on a saved list: the list shows as it is saved.
    func discardFilterChange() {
        lists.discardChange()
    }

    /// The buttons before Filter… in the list's header.
    var headerButtons: [ListHeaderButton] {
        lists.headerButtons(canChangeLists: canChangeSavedFilters)
    }

    /// The name Save List… and the Filter popover's save form fill in for a new list.
    func suggestedListName(for filter: PullRequestFilter) -> String {
        lists.suggestedName(for: filter)
    }

    // MARK: Changing saved filters

    /// Whether the window can change saved filters at all.
    var canChangeSavedFilters: Bool { savedFilterStore != nil }

    /// Saves a filter as a new saved filter, last among them, and chooses it, so the window
    /// opens its list in place of the one it was made on, and the filter applied on that one is
    /// gone. A write that is refused changes nothing.
    @discardableResult
    func saveNewFilter(_ filter: PullRequestFilter, name: String) -> Bool {
        guard let savedFilterStore else { return false }
        let before = lists
        var after = lists
        guard let saved = after.saveAsNewList(filter, named: name) else { return false }
        lists = after
        guard savedFilterStore.addSavedFilter(saved, at: nil) else {
            lists = before
            return false
        }
        return true
    }

    /// Save on an edited list: the filter applied on it becomes its own. A write that is
    /// refused changes nothing.
    @discardableResult
    func saveFilterChangeToSelectedList() -> Bool {
        guard let savedFilterStore else { return false }
        let before = lists
        var after = lists
        guard let saved = after.saveChangeToChosenList() else { return false }
        lists = after
        guard savedFilterStore.changeSavedFilter(id: saved.id, { $0.filter = saved.filter }) else {
            lists = before
            return false
        }
        return true
    }

    /// Save in a saved filter's popover. `showsAsTab` in the file is left as it is: nothing
    /// reads it now.
    @discardableResult
    func saveEdits(to id: String, name: String, filter: PullRequestFilter) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let savedFilterStore else { return false }
        let done = savedFilterStore.changeSavedFilter(id: id) { saved in
            saved.name = trimmed
            saved.filter = filter
        }
        return done
    }

    @discardableResult
    func renameFilter(_ id: String, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let savedFilterStore else { return false }
        return savedFilterStore.changeSavedFilter(id: id) { $0.name = trimmed }
    }

    /// A copy just after the original, named "… copy", and chosen.
    func duplicateFilter(_ id: String) {
        guard let savedFilterStore, let original = savedFilters.first(where: { $0.id == id }), !original.isEverything,
              let position = savedFilters.firstIndex(where: { $0.id == id }) else { return }
        let name = Self.copyName(original.name, taken: Set(savedFilters.map(\.name)))
        var copy = original
        copy.id = SavedFilter.id(forName: name, taken: savedFilters.map(\.id))
        copy.name = name
        // `position` counts Everything, so it is the 1-based place just after the original.
        if savedFilterStore.addSavedFilter(copy, at: position + 1) { chooseFilter(copy.id) }
    }

    static func copyName(_ name: String, taken: Set<String>) -> String {
        var candidate = "\(name) copy"
        var number = 2
        while taken.contains(candidate) {
            candidate = "\(name) copy \(number)"
            number += 1
        }
        return candidate
    }

    /// Deletes a saved filter. It stays in History and can be restored from there.
    func deleteFilter(_ id: String) {
        guard let savedFilterStore else { return }
        if editingFilterID == id { editingFilterID = nil }
        savedFilterStore.removeSavedFilter(id: id)
    }
}

extension AppModel {
    /// A drag of lists in the navigation list: `offsets` and `destination` count the lists
    /// below Pull Requests. The list moves in `saved-filters.json`, one write and one version.
    func moveLists(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let ids = NavigationListRow.rows(savedFilters: savedFilters).dropFirst().map(\.id)
        guard let savedFilterStore,
              let move = NavigationListRow.filePosition(moving: offsets, to: destination, in: ids) else { return }
        savedFilterStore.moveSavedFilter(id: move.id, to: move.position)
    }
}
