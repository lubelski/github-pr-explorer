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
    /// Pull Requests' own sort and grouping, `pullRequestsList` in the file, or a saved
    /// filter's.
    @discardableResult func changeListArrangement(id: String, to arrangement: ListArrangement) -> Bool
}

/// The list the window shows, what is tried on it in the view editor and not saved, and the
/// changes the window makes to saved filters.
extension AppModel {
    /// The saved filter chosen, as it is saved, or Everything when its id is gone.
    var selectedFilter: SavedFilter { lists.chosen }

    /// The filter the list shows: the one tried on it, or else its saved filter's own.
    var currentFilter: PullRequestFilter { lists.shown }

    /// True when anything is tried on the list that it does not have, so the list's header
    /// says "Filtered" or "Edited" and offers to clear, revert or save it.
    var hasUnsavedChange: Bool { lists.hasChange }

    /// The list's pull requests as it shows them: the filter shown, then the sort and grouping
    /// shown (`ListArrangement.arranged`).
    func arrangedPullRequests() -> ArrangedPullRequests {
        let context = filterContext
        let matching = currentFilter.pullRequests(in: openPullRequests, context: context)
        return lists.arrangement.arranged(matching, context: ListArrangementContext(filter: context, shorthands: shorthands))
    }

    /// The open pull requests in the index, which a filter's count is out of.
    var openPullRequests: [PullRequest] {
        index.allPullRequests.filter { $0.state == .open }
    }

    /// What a filter keeps of the open pull requests, with a count by status, for the view
    /// editor's Filter section.
    func evaluate(_ filter: PullRequestFilter) -> FilterEvaluation {
        filter.evaluate(openPullRequests, context: filterContext)
    }

    /// How the filter editor names values: people by their names, and shorthands where set.
    var filterValueNames: FilterValueNames {
        FilterValueNames(pullRequests: index.allPullRequests, shorthands: shorthands)
    }

    /// The values a condition offers for a field, with counts.
    func valueChoices(for field: FilterField) -> FilterValueChoices {
        FilterValueChoices(field: field, pullRequests: index.allPullRequests, context: filterContext, names: filterValueNames)
    }

    // MARK: Choosing

    /// Chooses the saved filter the list shows. What was tried on the one before is dropped.
    func chooseFilter(_ id: String) {
        lists.choose(id)
    }

    /// Called when the list's saved filter changes, after what was tried on the old one is
    /// dropped. The view editor closes with the popovers: it was about the list before.
    func didChooseFilter(from old: String) {
        dropTypedText()
        showsViewEditor = false
        showsSaveListPopover = false
        showsEditorNewListPopover = false
    }

    /// Edit List… on a list's row: chooses the list, then opens the view editor on it.
    func editList(_ id: String) {
        chooseFilter(id)
        showsViewEditor = true
    }

    /// Takes in the saved filters after a change from anywhere: the window, Settings, a hand
    /// edit, `ctl` or MCP. A chosen filter that is gone gives way to Everything.
    func applySavedFilters(_ filters: [SavedFilter]) {
        guard filters != savedFilters else { return }
        lists.takeIn(filters)
    }

    // MARK: Trying

    /// A filter changed in the view editor. One the list already has is no change, so the
    /// header stays plain.
    func applyFilter(_ filter: PullRequestFilter) {
        lists.apply(filter)
    }

    /// A sort or grouping chosen in the view editor. On a saved list it is tried. On Pull
    /// Requests it is written at once, and a write that is refused puts it back.
    func setArrangement(_ arrangement: ListArrangement) {
        let before = lists
        guard let written = lists.setArrangement(arrangement) else { return }
        guard let savedFilterStore, savedFilterStore.changeListArrangement(id: SavedFilter.everythingID, to: written) else {
            lists = before
            return
        }
    }

    /// The name typed in the view editor.
    func applyListName(_ name: String) {
        lists.applyName(name)
    }

    /// The description typed in the view editor.
    func applyListDescription(_ text: String) {
        lists.applyDescription(text)
    }

    /// Clear on Pull Requests and Revert on a saved list: the list shows as it is saved.
    func discardChange() {
        lists.discardChange()
    }

    /// Clear and Revert, in the header or the view editor: what is still waiting to be tried
    /// from typing goes too.
    func revertTypedTextAndChange() {
        dropTypedText()
        discardChange()
    }

    // MARK: Typing

    /// How long typing pauses before the name or description typed is tried on the list.
    static let typingPause: Duration = .milliseconds(250)

    /// True while a name or description typed has not been tried on the list yet.
    var hasTypedTextWaiting: Bool { typedName != nil || typedDescription != nil }

    /// A key typed in the view editor's name field: tried on the list once typing pauses.
    func typeListName(_ text: String) {
        if typedName == nil, text == lists.nameAsTyped { return }
        typedName = text
        waitForTypingToPause()
    }

    /// A key typed in the view editor's description field: tried once typing pauses.
    func typeListDescription(_ text: String) {
        if typedDescription == nil, text == lists.descriptionAsTyped { return }
        typedDescription = text
        waitForTypingToPause()
    }

    /// Tries what was typed on the list now: on Return, before Save and Save as New List…,
    /// and when the view editor closes.
    func commitTypedText() {
        typedTextTask?.cancel()
        typedTextTask = nil
        let name = typedName, description = typedDescription
        typedName = nil
        typedDescription = nil
        if let name, name != lists.nameAsTyped { lists.applyName(name) }
        if let description, description != lists.descriptionAsTyped { lists.applyDescription(description) }
    }

    /// Forgets what was typed and not yet tried: on Revert, Clear and choosing another list.
    func dropTypedText() {
        typedTextTask?.cancel()
        typedTextTask = nil
        typedName = nil
        typedDescription = nil
    }

    private func waitForTypingToPause() {
        typedTextTask?.cancel()
        typedTextTask = Task { [weak self] in
            try? await Task.sleep(for: Self.typingPause)
            guard !Task.isCancelled else { return }
            self?.commitTypedText()
        }
    }

    /// The buttons before the view editor's button in the list's header.
    var headerButtons: [ListHeaderButton] {
        lists.headerButtons(canChangeLists: canChangeSavedFilters)
    }

    /// The view editor's footer, which agrees with the header.
    var editorButtons: (leading: [ListHeaderButton], trailing: [ListHeaderButton]) {
        lists.editorButtons(canChangeLists: canChangeSavedFilters)
    }

    /// The name Save List… and Save as New List… fill in for a new list.
    var suggestedNewListName: String {
        lists.suggestedNewListName
    }

    // MARK: Changing saved filters

    /// Whether the window can change saved filters at all.
    var canChangeSavedFilters: Bool { savedFilterStore != nil }

    /// Save List… and Save as New List…: what the list shows becomes a new saved filter, last
    /// among them, and is chosen, so the window opens its list in place of the one it was made
    /// on, which is left as it is saved. The view editor stays open if it was, now on the new
    /// list. A write that is refused changes nothing.
    @discardableResult
    func saveAsNewList(named name: String) -> Bool {
        guard let savedFilterStore else { return false }
        let before = lists
        var after = lists
        guard let saved = after.saveAsNewList(named: name) else { return false }
        let editorWasOpen = showsViewEditor
        lists = after
        guard savedFilterStore.addSavedFilter(saved, at: nil) else {
            lists = before
            return false
        }
        showsViewEditor = editorWasOpen
        return true
    }

    /// Save on an edited list: its name, description, filter, sort and grouping as tried become
    /// its own. A write that is refused changes nothing.
    @discardableResult
    func saveChangeToSelectedList() -> Bool {
        guard let savedFilterStore else { return false }
        let before = lists
        var after = lists
        guard let saved = after.saveChangeToChosenList() else { return false }
        lists = after
        let changed = savedFilterStore.changeSavedFilter(id: saved.id) { list in
            list.name = saved.name
            list.description = saved.description
            list.filter = saved.filter
            list.arrangement = saved.arrangement
        }
        guard changed else {
            lists = before
            return false
        }
        return true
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
        let name = ListFilterState.copyName(original.name, taken: Set(savedFilters.map(\.name)))
        var copy = original
        copy.id = SavedFilter.id(forName: name, taken: savedFilters.map(\.id))
        copy.name = name
        // `position` counts Everything, so it is the 1-based place just after the original.
        if savedFilterStore.addSavedFilter(copy, at: position + 1) { chooseFilter(copy.id) }
    }

    /// Deletes a saved filter. It stays in History and can be restored from there.
    func deleteFilter(_ id: String) {
        guard let savedFilterStore else { return }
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
