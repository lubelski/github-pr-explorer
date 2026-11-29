import Foundation
import GitHubPRExplorerCore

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
    var selectedFilter: SavedFilter {
        savedFilters.first { $0.id == selectedFilterID } ?? .everything
    }

    /// The filter the list shows: the one applied on it, or else its saved filter's own.
    var currentFilter: PullRequestFilter {
        appliedFilter ?? selectedFilter.filter
    }

    /// True when a filter is applied on the list that its saved filter does not have, so the
    /// list's title bar shows a dot and the line under its search offers Save and Clear.
    var hasUnsavedFilter: Bool {
        appliedFilter.map { $0 != selectedFilter.filter } ?? false
    }

    /// The open pull requests in the index, which a filter's count is out of.
    var openPullRequests: [PullRequest] {
        index.allPullRequests.filter { $0.state == .open }
    }

    /// What a filter keeps of the open pull requests, with a count by status, for the
    /// popovers' footers. The search is left out: the count is the filter's own.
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

    /// Chooses the saved filter the list shows.
    func chooseFilter(_ id: String) {
        selectedFilterID = id
    }

    /// Called when the list's saved filter changes: a filter applied on the old one is dropped,
    /// and a saved filter with a grouping groups the list by it.
    func didChooseFilter(from old: String) {
        appliedFilter = nil
        showsFilterPopover = false
        if let grouping = selectedFilter.grouping { listGrouping = grouping }
    }

    /// Takes in the saved filters after a change from anywhere: the window, Settings, a hand
    /// edit, `ctl` or MCP. A chosen filter that is gone gives way to Everything.
    func applySavedFilters(_ filters: [SavedFilter]) {
        guard filters != savedFilters else { return }
        let before = savedFilters.first { $0.id == selectedFilterID }
        savedFilters = filters
        if !filters.contains(where: { $0.id == selectedFilterID }) {
            selectedFilterID = SavedFilter.everythingID
        } else if let before, let now = filters.first(where: { $0.id == before.id }),
                  before.groupBy != now.groupBy, let grouping = now.grouping {
            // The chosen filter's grouping was changed, such as in its popover: the list follows.
            listGrouping = grouping
        }
        if let editingFilterID, !filters.contains(where: { $0.id == editingFilterID }) {
            self.editingFilterID = nil
        }
    }

    // MARK: Applying

    /// Apply in the Filter popover. A filter the tab already has is no change, so the dot
    /// does not show.
    func applyFilter(_ filter: PullRequestFilter) {
        appliedFilter = filter == selectedFilter.filter ? nil : filter
    }

    /// Clear on the line under the search: back to the saved filter's own.
    func clearAppliedFilter() {
        appliedFilter = nil
    }

    // MARK: Changing saved filters

    /// Whether the window can change saved filters at all.
    var canChangeSavedFilters: Bool { savedFilterStore != nil }

    /// Saves a filter as a new saved filter, last among them, and chooses it, so the window
    /// opens its list in place of the one it was made on. With `keepsGrouping`, the list's
    /// grouping goes with it.
    @discardableResult
    func saveNewFilter(_ filter: PullRequestFilter, name: String, keepsGrouping: Bool) -> Bool {
        guard let savedFilterStore else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let id = SavedFilter.id(forName: trimmed, taken: savedFilters.map(\.id))
        let saved = SavedFilter(id: id, name: trimmed, filter: filter,
                                groupBy: keepsGrouping ? listGrouping.savedFilterGroupBy : [])
        guard savedFilterStore.addSavedFilter(saved, at: nil) else { return false }
        selectedFilterID = id
        return true
    }

    /// Update on a saved filter's list: the filter applied on it becomes its own.
    @discardableResult
    func updateSelectedFilter(with filter: PullRequestFilter, keepsGrouping: Bool) -> Bool {
        let saved = selectedFilter
        guard !saved.isEverything, let savedFilterStore else { return false }
        let groupBy = keepsGrouping ? listGrouping.savedFilterGroupBy : saved.groupBy
        guard savedFilterStore.changeSavedFilter(id: saved.id, { $0.filter = filter; $0.groupBy = groupBy }) else { return false }
        appliedFilter = nil
        return true
    }

    /// Save in a saved filter's popover. `showsAsTab` in the file is left as it is: the window
    /// has no tabs, and nothing in it reads that key now.
    @discardableResult
    func saveEdits(to id: String, name: String, filter: PullRequestFilter, groupBy: [String]) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let savedFilterStore else { return false }
        let done = savedFilterStore.changeSavedFilter(id: id) { saved in
            saved.name = trimmed
            saved.filter = filter
            saved.groupBy = groupBy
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
        if savedFilterStore.addSavedFilter(copy, at: position + 1) { selectedFilterID = copy.id }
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
