import Foundation
import Testing
@testable import PRInspectorCore

/// What the view editor tries on a list beside its filter: a sort and grouping, a name and a
/// description. Each is a trial on a saved list until Save, Revert drops them all, and on Pull
/// Requests the sort and grouping are kept at once and only the filter is a trial.
@Suite struct ListFilterStateViewEditorTests {
    let blocked = PullRequestFilter([FilterCondition(field: .merge, values: ["conflicts", "behind"]),
                                     FilterCondition(field: .repository, values: ["acme/api"])])
    let byStatus = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.updated)],
                                   grouping: ListGrouping(by: .repository, order: .count))

    func mine() -> ListFilterState {
        ListFilterState(lists: [.everything, .needsMyReview, .mine], chosenID: SavedFilter.mine.id)
    }

    func everything() -> ListFilterState {
        ListFilterState(lists: [.everything, .needsMyReview, .mine])
    }

    // MARK: Each trial makes the list Edited

    @Test func aSortOrGroupingTriedIsEditedAndShown() {
        var state = mine()
        #expect(state.setArrangement(byStatus) == nil)
        #expect(state.arrangement == byStatus)
        #expect(state.chosen.arrangement == .standard)
        #expect(state.hasChange)
        #expect(state.arrangementIsChanged)
        #expect(!state.filterIsChanged)
        #expect(state.mark == .edited)
        #expect(state.headerButtons(canChangeLists: true).map(\.kind) == [.revert, .save])
    }

    @Test func aNameTypedIsEditedAndShownTrimmed() {
        var state = mine()
        state.applyName("  Mine and Lee ")
        #expect(state.nameAsTyped == "  Mine and Lee ")
        #expect(state.name == "Mine and Lee")
        #expect(state.mark == .edited)
    }

    @Test func aDescriptionTypedIsEditedAndShownOnOneLine() {
        var state = mine()
        state.applyDescription("What I opened\nand still own")
        #expect(state.description == "What I opened and still own")
        #expect(state.headerLine(matching: 3, open: 35) == "3 pull requests \u{00B7} What I opened and still own")
        #expect(state.mark == .edited)
    }

    // MARK: Set back to the saved value is no change

    @Test func eachTrialSetBackIsNoChange() {
        var state = mine()
        _ = state.setArrangement(byStatus)
        _ = state.setArrangement(.standard)
        #expect(state.appliedArrangement == nil)
        #expect(!state.hasChange)

        state.applyName("Mine 2")
        state.applyName("Mine ")
        #expect(!state.nameIsChanged)
        #expect(!state.hasChange)
        #expect(state.nameAsTyped == "Mine ")

        state.applyDescription("Something")
        state.applyDescription("  ")
        #expect(!state.descriptionIsChanged)
        #expect(state.mark == nil)
    }

    @Test func aBlankNameIsAChangeThatCannotBeSaved() throws {
        var state = mine()
        state.applyName("   ")
        #expect(state.hasChange)
        #expect(!state.nameCanBeSaved)
        // The header keeps the saved name while the field is blank.
        #expect(state.name == "Mine")
        let save = try #require(state.headerButtons(canChangeLists: true).first { $0.kind == .save })
        #expect(!save.isEnabled)
        #expect(save.help == ListHeaderButton.needsANameHelp)
        #expect(state.saveChangeToChosenList() == nil)
        #expect(state.mark == .edited)
    }

    // MARK: Save, Revert, Save as New

    @Test func saveWritesEverythingTriedIntoTheList() throws {
        var state = mine()
        state.apply(blocked)
        _ = state.setArrangement(byStatus)
        state.applyName(" Mine, blocked ")
        state.applyDescription("Mine that cannot merge")
        let made = state.saveChangeToChosenList()
        let saved = try #require(made)
        #expect(saved.id == SavedFilter.mine.id)
        #expect(saved.name == "Mine, blocked")
        #expect(saved.description == "Mine that cannot merge")
        #expect(saved.filter == blocked)
        #expect(saved.arrangement == byStatus)
        #expect(state.chosen == saved)
        #expect(state.mark == nil)
        #expect(state.appliedName == nil && state.appliedDescription == nil && state.appliedArrangement == nil && state.applied == nil)
    }

    @Test func saveWithOnlyTheSortChangedKeepsTheRest() throws {
        var state = mine()
        _ = state.setArrangement(byStatus)
        let made = state.saveChangeToChosenList()
        let saved = try #require(made)
        #expect(saved.name == SavedFilter.mine.name)
        #expect(saved.filter == SavedFilter.mine.filter)
        #expect(saved.description == nil)
        #expect(saved.arrangement == byStatus)
    }

    @Test func revertDropsEveryTrial() {
        var state = mine()
        state.apply(blocked)
        _ = state.setArrangement(byStatus)
        state.applyName("Other")
        state.applyDescription("Other things")
        state.discardChange()
        #expect(!state.hasChange)
        #expect(state.shown == SavedFilter.mine.filter)
        #expect(state.arrangement == .standard)
        #expect(state.nameAsTyped == "Mine")
        #expect(state.descriptionAsTyped == "")
    }

    @Test func saveAsNewListTakesWhatIsShownAndLeavesTheOriginal() throws {
        var state = mine()
        state.apply(blocked)
        _ = state.setArrangement(byStatus)
        state.applyName("Renamed")
        state.applyDescription("Blocked ones")
        #expect(state.suggestedNewListName == "Renamed copy")
        let made = state.saveAsNewList(named: "Blocked of mine")
        let saved = try #require(made)
        #expect(saved.id == "blocked-of-mine")
        #expect(saved.filter == blocked)
        #expect(saved.arrangement == byStatus)
        #expect(saved.description == "Blocked ones")
        #expect(state.chosenID == saved.id)
        #expect(state.mark == nil)
        // The original is as it was saved.
        #expect(state.lists.first { $0.id == SavedFilter.mine.id } == SavedFilter.mine)
    }

    @Test func choosingAnotherListDropsEveryTrial() {
        var state = mine()
        _ = state.setArrangement(byStatus)
        state.applyName("Other")
        state.applyDescription("Other things")
        state.choose(SavedFilter.needsMyReview.id)
        #expect(!state.hasChange)
        state.choose(SavedFilter.mine.id)
        #expect(state.arrangement == .standard)
        #expect(state.nameAsTyped == "Mine")
    }

    @Test func aListChangedOnDiskToTheTriedArrangementIsNoLongerEdited() {
        var state = mine()
        _ = state.setArrangement(byStatus)
        var changed = SavedFilter.mine
        changed.arrangement = byStatus
        state.takeIn([.everything, .needsMyReview, changed])
        #expect(state.appliedArrangement == nil)
        #expect(state.mark == nil)
        #expect(state.arrangement == byStatus)
    }

    // MARK: The footer agrees with the header

    @Test func footerOnASavedList() {
        let plain = mine().editorButtons(canChangeLists: true)
        #expect(plain.leading.map(\.kind) == [.deleteList])
        #expect(plain.trailing.map(\.kind) == [.revert, .saveAsNewList, .save])
        #expect(plain.trailing.map(\.title) == ["Revert", "Save as New List\u{2026}", "Save"])
        #expect(plain.leading.map(\.title) == ["Delete List\u{2026}"])
        // Nothing to revert or save; a new list can still be made from it.
        #expect(plain.trailing.map(\.isEnabled) == [false, true, false])

        var edited = mine()
        edited.applyName("Other")
        let buttons = edited.editorButtons(canChangeLists: true)
        #expect(buttons.trailing.map(\.isEnabled) == [true, true, true])
        // Revert and Save are the header's, enabled alike.
        let header = edited.headerButtons(canChangeLists: true)
        for button in header {
            #expect(buttons.trailing.first { $0.kind == button.kind } == button)
        }
    }

    @Test func footerOnPullRequests() {
        let plain = everything().editorButtons(canChangeLists: true)
        #expect(plain.leading.isEmpty)
        #expect(plain.trailing.map(\.kind) == [.clear, .saveList])
        #expect(plain.trailing.map(\.isEnabled) == [false, false])

        var filtered = everything()
        filtered.apply(blocked)
        let buttons = filtered.editorButtons(canChangeLists: true)
        #expect(buttons.trailing.map(\.isEnabled) == [true, true])
        #expect(buttons.trailing == filtered.headerButtons(canChangeLists: true))
    }

    @Test func footerWhereListsCannotBeChanged() {
        var edited = mine()
        edited.applyName("Other")
        let buttons = edited.editorButtons(canChangeLists: false)
        #expect(buttons.leading.map(\.isEnabled) == [false])
        #expect(buttons.trailing.map(\.isEnabled) == [true, false, false])
        #expect(buttons.trailing[2].help == ListHeaderButton.cannotChangeListsHelp)
        #expect(edited.headerButtons(canChangeLists: false).map(\.isEnabled) == [true, false])
    }

    // MARK: Pull Requests

    @Test func pullRequestsKeepsItsSortAndGroupingAtOnce() {
        var state = everything()
        let written = state.setArrangement(byStatus)
        #expect(written == byStatus)
        #expect(state.chosen.arrangement == byStatus)
        #expect(state.arrangement == byStatus)
        #expect(state.appliedArrangement == nil)
        #expect(!state.hasChange)
        #expect(state.mark == nil)
        // The same again writes nothing.
        #expect(state.setArrangement(byStatus) == nil)
        // Clear leaves it.
        state.apply(blocked)
        state.discardChange()
        #expect(state.arrangement == byStatus)
    }

    @Test func pullRequestsCannotBeRenamedOrDescribed() {
        var state = everything()
        state.applyName("All")
        state.applyDescription("Everything open")
        #expect(state.appliedName == nil)
        #expect(state.appliedDescription == nil)
        #expect(state.description == nil)
        #expect(!state.hasChange)
    }

    @Test func saveListFromPullRequestsKeepsTheSortAndGrouping() throws {
        var state = everything()
        _ = state.setArrangement(byStatus)
        state.apply(blocked)
        #expect(state.suggestedNewListName == state.suggestedName(for: blocked))
        let made = state.saveAsNewList(named: "Blocked")
        let saved = try #require(made)
        #expect(saved.filter == blocked)
        #expect(saved.arrangement == byStatus)
        #expect(saved.description == nil)
        // Pull Requests keeps its own sort and grouping, and no filter.
        #expect(state.lists[0].arrangement == byStatus)
        #expect(state.lists[0].filter == .everything)
    }

    // MARK: What the editor offers, from the model's types

    @Test func directionTitlesFitTheirKey() {
        #expect(ListSortKey.updated.directionTitle(.descending) == "Newest on Top")
        #expect(ListSortKey.created.directionTitle(.ascending) == "Oldest on Top")
        #expect(ListSortKey.size.directionTitle(.descending) == "Largest on Top")
        #expect(ListSortKey.size.directionTitle(.ascending) == "Smallest on Top")
        #expect(ListSortKey.status.directionTitle(.descending) == "Draft on Top")
        #expect(ListSortKey.status.directionTitle(.ascending) == "Closed on Top")
        for key in ListSortKey.allCases {
            #expect(Set(ListSortDirection.allCases.map(key.directionTitle)).count == ListSortDirection.allCases.count)
        }
    }

    @Test func sortLevelsOfferOnlyUnusedKeys() {
        let arrangement = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.updated)])
        #expect(arrangement.sortKeys(forLevel: 0) == [.status, .created, .size, .merge, .review, .checks])
        #expect(arrangement.sortKeys(forLevel: 1) == [.updated, .created, .size, .merge, .review, .checks])
        #expect(arrangement.nextSortKey == .created)
        let full = ListArrangement(sortLevels: ListSortKey.allCases.map { ListSortLevel($0) })
        #expect(full.nextSortKey == nil)
        #expect(ListArrangement.standard.nextSortKey == .updated)
    }

    @Test func choosingAGroupingKeepsAnOrderThatFits() {
        var grouping = ListGrouping(by: .repository, order: .count, startsOpen: false)
        grouping.choose(.author)
        #expect(grouping == ListGrouping(by: .author, order: .count, startsOpen: false))
        grouping.choose(.status)
        #expect(grouping.order == .count)
        grouping.order = .natural
        grouping.choose(.repository)
        #expect(grouping.order == .name)
        grouping.choose(.none)
        #expect(grouping == .none)
    }
}
