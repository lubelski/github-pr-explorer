import Foundation
import Testing
@testable import PRInspectorCore

/// The list's filter: when the header says Filtered or Edited, which buttons it offers, its
/// count, the name offered for a new list, and Clear, Save List…, Revert and Save. The view
/// editor's other trials, sort, grouping, name and description, are in
/// `ListFilterStateViewEditorTests`.
@Suite struct ListFilterStateTests {
    let blocked = PullRequestFilter([FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed"]),
                                     FilterCondition(field: .repository, values: ["acme/api"])])
    let byLee = PullRequestFilter([FilterCondition(field: .author, values: ["lee-chen"])])

    func state(chosen: String = SavedFilter.pullRequestsID, applied: PullRequestFilter? = nil) -> ListFilterState {
        ListFilterState(lists: [.everything, .needsMyReview, .mine], chosenID: chosen, applied: applied)
    }

    func kinds(_ state: ListFilterState, canChange: Bool = true) -> [ListHeaderButton.Kind] {
        state.headerButtons(canChangeLists: canChange).map(\.kind)
    }

    // MARK: Filtered and Edited

    @Test func plainWithNothingApplied() {
        for id in [SavedFilter.pullRequestsID, SavedFilter.mine.id] {
            let plain = state(chosen: id)
            #expect(plain.mark == nil)
            #expect(!plain.hasChange)
            #expect(kinds(plain).isEmpty)
        }
    }

    @Test func pullRequestsWithAFilterIsFiltered() {
        let filtered = state(applied: blocked)
        #expect(filtered.mark == .filtered)
        #expect(filtered.mark?.title == "Filtered")
        #expect(kinds(filtered) == [.clear, .saveList])
        #expect(filtered.headerButtons(canChangeLists: true).map(\.title) == ["Clear", "Save List\u{2026}"])
        #expect(filtered.shown == blocked)
    }

    @Test func aSavedListWithAChangeIsEdited() {
        let edited = state(chosen: SavedFilter.mine.id, applied: blocked)
        #expect(edited.mark == .edited)
        #expect(edited.mark?.title == "Edited")
        #expect(kinds(edited) == [.revert, .save])
        #expect(edited.headerButtons(canChangeLists: true).map(\.title) == ["Revert", "Save"])
    }

    @Test func applyingTheListsOwnFilterIsNoChange() {
        var mine = state(chosen: SavedFilter.mine.id)
        mine.apply(SavedFilter.mine.filter)
        #expect(mine.applied == nil)
        #expect(mine.mark == nil)

        var everything = state()
        everything.apply(.everything)
        #expect(everything.mark == nil)
        // A set with no conditions keeps every pull request too.
        everything.apply(PullRequestFilter(sets: [FilterConditionSet([])]))
        #expect(everything.mark == nil)
    }

    @Test func aFilterChangedBackIsNoChange() {
        var mine = state(chosen: SavedFilter.mine.id)
        let changed = PullRequestFilter([FilterCondition(field: .author, values: [FilterValues.me, "lee-chen"])])
        mine.apply(changed)
        #expect(mine.mark == .edited)
        // Changed back, with the values and conditions in another order: the same filter.
        let saved = SavedFilter.mine.filter
        let back = PullRequestFilter([FilterCondition(field: .author, values: saved.sets[0].conditions[0].values)])
        mine.apply(back)
        #expect(mine.mark == nil)

        var list = ListFilterState(lists: [.everything, SavedFilter(id: "blocked", name: "Blocked", filter: blocked)],
                                   chosenID: "blocked")
        let reordered = PullRequestFilter([FilterCondition(field: .repository, values: ["acme/api"]),
                                           FilterCondition(field: .status, values: ["checkFailed", "mergeConflicts"])])
        list.apply(reordered)
        #expect(list.applied == nil)
        #expect(list.mark == nil)
    }

    @Test func equivalenceStillTellsFiltersApart() {
        #expect(!blocked.isEquivalent(to: byLee))
        #expect(!blocked.isEquivalent(to: .everything))
        let isNot = PullRequestFilter([FilterCondition(field: .author, .isNot, values: ["lee-chen"])])
        #expect(!byLee.isEquivalent(to: isNot))
        // Two sets are "or", so a set more is a different filter.
        #expect(!byLee.isEquivalent(to: PullRequestFilter(sets: byLee.sets + blocked.sets)))
        #expect(PullRequestFilter(sets: byLee.sets + blocked.sets).isEquivalent(to: PullRequestFilter(sets: blocked.sets + byLee.sets)))
    }

    @Test func aListChangedOnDiskToTheAppliedFilterIsNoLongerEdited() {
        var mine = state(chosen: SavedFilter.mine.id, applied: byLee)
        var changed = SavedFilter.mine
        changed.filter = byLee
        mine.takeIn([.everything, .needsMyReview, changed])
        #expect(mine.mark == nil)
        #expect(mine.shown == byLee)
    }

    // MARK: Where lists cannot be changed

    @Test func savingButtonsAreDisabledWhereListsCannotBeChanged() {
        let filtered = state(applied: blocked).headerButtons(canChangeLists: false)
        #expect(filtered.map(\.kind) == [.clear, .saveList])
        #expect(filtered.map(\.isEnabled) == [true, false])
        #expect(filtered[1].help == ListHeaderButton.cannotChangeListsHelp)
        #expect(filtered[1].help == "Lists cannot be changed here")

        let edited = state(chosen: SavedFilter.mine.id, applied: blocked).headerButtons(canChangeLists: false)
        #expect(edited.map(\.isEnabled) == [true, false])
    }

    @Test func everyButtonHasAShortTooltip() {
        let buttons = state(applied: blocked).headerButtons(canChangeLists: true)
            + state(chosen: SavedFilter.mine.id, applied: blocked).headerButtons(canChangeLists: true)
        #expect(buttons.count == 4)
        for button in buttons {
            #expect(!button.help.isEmpty)
            #expect(button.help != ListHeaderButton.cannotChangeListsHelp)
            #expect(!button.help.lowercased().contains("saved filter"))
            #expect(!button.help.lowercased().contains("tab"))
        }
    }

    // MARK: The count

    @Test func countLines() {
        #expect(state().countText(matching: 35, open: 35) == "35 pull requests")
        #expect(state(applied: blocked).countText(matching: 9, open: 35) == "9 of 35 pull requests")
        #expect(state(applied: blocked).countText(matching: 0, open: 1) == "0 of 1 pull request")
        // An edited list counts as any list does.
        #expect(state(chosen: SavedFilter.mine.id, applied: blocked).countText(matching: 4, open: 35) == "4 pull requests")
        #expect(state(chosen: SavedFilter.mine.id).countText(matching: 1, open: 35) == "1 pull request")
        #expect(ListAndDetailsHeader.count(9, of: 35) == "9 of 35 pull requests")
    }

    // MARK: The name offered

    @Test func suggestedNameIsTheFiltersWords() {
        let name = state().suggestedName(for: byLee)
        #expect(!name.isEmpty)
        #expect(!name.hasSuffix("."))
        #expect(name == byLee.summary.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))
    }

    @Test func suggestedNameIsCutAt40Characters() {
        let long = PullRequestFilter([FilterCondition(field: .repository, values: ["acme/api", "acme/web", "acme/infra", "acme/docs"]),
                                      FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed", "changesRequested"])])
        let name = state().suggestedName(for: long)
        #expect(name.count == 40)
        #expect(name.hasSuffix("\u{2026}"))
    }

    @Test func suggestedNameIsEmptyForAFilterOfEverything() {
        #expect(state().suggestedName(for: .everything) == "")
        #expect(!ListFilterState.canSave(name: ""))
        #expect(!ListFilterState.canSave(name: "   "))
        #expect(ListFilterState.canSave(name: "Lee"))
    }

    @Test func suggestedNameTakenGetsANumber() {
        let base = state().suggestedName(for: byLee)
        let lists: [SavedFilter] = [.everything, SavedFilter(id: "a", name: base, filter: byLee),
                                    SavedFilter(id: "b", name: "\(base) 2".uppercased(), filter: byLee)]
        let taken = ListFilterState(lists: lists)
        #expect(taken.suggestedName(for: byLee) == "\(base) 3")
        // "Pull Requests", the first row's title, is taken too.
        let one = ListFilterState(lists: [.everything, SavedFilter(id: "a", name: base, filter: byLee)])
        #expect(one.suggestedName(for: byLee) == "\(base) 2")
    }

    // MARK: Clear and Save List… on Pull Requests

    @Test func clearShowsEverythingAgain() {
        var filtered = state(applied: blocked)
        filtered.discardChange()
        #expect(filtered.applied == nil)
        #expect(filtered.mark == nil)
        #expect(filtered.shown == .everything)
        #expect(filtered.chosenID == SavedFilter.pullRequestsID)
    }

    @Test func saveListAddsChoosesAndLeavesPullRequestsPlain() throws {
        var filtered = state(applied: blocked)
        let made = filtered.saveAsNewList(named: "  Blocked in api  ")
        let saved = try #require(made)
        #expect(saved.name == "Blocked in api")
        #expect(saved.id == "blocked-in-api")
        #expect(saved.filter == blocked)
        // Last in the navigation list, and chosen.
        #expect(filtered.lists.last == saved)
        #expect(NavigationListRow.rows(savedFilters: filtered.lists).last == .list(id: saved.id))
        #expect(filtered.chosenID == saved.id)
        #expect(filtered.chosen.name == "Blocked in api")
        #expect(NavigationListRow.title(of: filtered.chosen) == "Blocked in api")
        #expect(filtered.mark == nil)
        #expect(kinds(filtered).isEmpty)
        // Back on Pull Requests, no filter is applied.
        filtered.choose(SavedFilter.pullRequestsID)
        #expect(filtered.applied == nil)
        #expect(filtered.mark == nil)
        #expect(filtered.shown == .everything)
    }

    @Test func saveListWithABlankNameChangesNothing() {
        var filtered = state(applied: blocked)
        let before = filtered
        let made = filtered.saveAsNewList(named: " ")
        #expect(made == nil)
        #expect(filtered == before)
    }

    @Test func saveListWithATakenNameKeepsBothWithDistinctIDs() throws {
        var filtered = state(applied: blocked)
        let made = filtered.saveAsNewList(named: "Mine")
        let saved = try #require(made)
        #expect(saved.id == "mine-2")
        #expect(filtered.lists.filter { $0.name == "Mine" }.count == 2)
    }

    // MARK: Revert and Save on a saved list

    @Test func revertShowsTheListAsSaved() {
        var edited = state(chosen: SavedFilter.mine.id, applied: blocked)
        edited.discardChange()
        #expect(edited.mark == nil)
        #expect(edited.shown == SavedFilter.mine.filter)
        #expect(edited.chosenID == SavedFilter.mine.id)
        #expect(edited.lists.first { $0.id == SavedFilter.mine.id }?.filter == SavedFilter.mine.filter)
    }

    @Test func saveWritesTheChangeIntoTheList() throws {
        var edited = state(chosen: SavedFilter.mine.id, applied: blocked)
        let made = edited.saveChangeToChosenList()
        let saved = try #require(made)
        #expect(saved.id == SavedFilter.mine.id)
        #expect(saved.name == SavedFilter.mine.name)
        #expect(saved.filter == blocked)
        #expect(edited.chosen.filter == blocked)
        #expect(edited.lists.count == 3)
        #expect(edited.mark == nil)
        #expect(edited.shown == blocked)
    }

    @Test func saveDoesNothingOnPullRequestsOrWithNoChange() {
        var filtered = state(applied: blocked)
        let none = filtered.saveChangeToChosenList()
        #expect(none == nil)
        #expect(filtered.mark == .filtered)
        var plain = state(chosen: SavedFilter.mine.id)
        let alsoNone = plain.saveChangeToChosenList()
        #expect(alsoNone == nil)
    }

    // MARK: Choosing

    @Test func choosingAnotherListDropsTheChange() {
        var edited = state(chosen: SavedFilter.mine.id, applied: blocked)
        edited.choose(SavedFilter.needsMyReview.id)
        #expect(edited.applied == nil)
        #expect(edited.mark == nil)
        // Choosing the list already chosen keeps it.
        var same = state(chosen: SavedFilter.mine.id, applied: blocked)
        same.choose(SavedFilter.mine.id)
        #expect(same.mark == .edited)
    }

    @Test func aChosenListThatIsGoneGivesWayToPullRequests() {
        var edited = state(chosen: SavedFilter.mine.id, applied: blocked)
        edited.takeIn([.everything, .needsMyReview])
        #expect(edited.chosenID == SavedFilter.pullRequestsID)
        #expect(edited.applied == nil)
        var unknown = state()
        unknown.choose("no-such-list")
        #expect(unknown.chosenID == SavedFilter.pullRequestsID)
    }
}
