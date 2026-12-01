import Foundation
import Testing
@testable import PRInspectorCore

/// The filter being edited in the window's popovers, the values they offer, and the ids a
/// saved filter gets from its name.
@Suite struct FilterDraftTests {
    let world = MockWorld.standard
    var open: [PullRequest] { world.pullRequests.filter { $0.state == .open } }
    var context: FilterContext { FilterContext(viewer: world.viewer) }

    var twoSets: PullRequestFilter {
        PullRequestFilter(sets: [
            FilterConditionSet([FilterCondition(field: .merge, values: ["conflicts", "behind"]),
                                FilterCondition(field: .author, .isNot, values: ["dependabot"])]),
            FilterConditionSet([FilterCondition(field: .review, values: [FilterValues.waitingOnMe])]),
        ])
    }

    @Test func aDraftGivesBackTheFilterItWasMadeFrom() {
        #expect(FilterDraft(twoSets).filter == twoSets)
        #expect(FilterDraft().filter == .everything)
        #expect(FilterDraft().isEmpty)
        #expect(FilterDraft(SavedFilter.mine.filter).filter == SavedFilter.mine.filter)
    }

    @Test func unfinishedConditionsAndSetsAreLeftOut() {
        var draft = FilterDraft(twoSets)
        let first = draft.sets[0].id
        // A new line with no value does not narrow the first set.
        draft.addCondition(toSet: first)
        #expect(draft.filter == twoSets)
        // A new set with nothing finished does not widen the filter to everything.
        let id = draft.addSet()
        #expect(draft.filter == twoSets)
        draft.addValue("draft", to: id)
        #expect(draft.filter.sets.count == 3)
        #expect(draft.filter.sets[2].conditions == [FilterCondition(field: .status, values: ["draft"])])
    }

    @Test func addingAConditionPicksAFieldTheSetDoesNotUseYet() {
        var draft = FilterDraft(twoSets)
        let id = draft.addCondition(toSet: draft.sets[0].id)
        #expect(draft.condition(id)?.field == .status)
        var empty = FilterDraft()
        let started = empty.addCondition(toSet: nil)
        #expect(empty.sets.count == 1)
        #expect(empty.condition(started)?.field == .status)
    }

    @Test func valuesAreAlternativesWithoutRepeats() {
        var draft = FilterDraft()
        let id = draft.addSet(field: .repository)
        draft.addValue("acme/api", to: id)
        draft.addValue("ACME/API", to: id)
        draft.addValue(" acme/web ", to: id)
        #expect(draft.condition(id)?.values == ["acme/api", "acme/web"])
        draft.toggleValue("acme/api", in: id)
        #expect(draft.condition(id)?.values == ["acme/web"])
        draft.setOperator(.isNot, of: id)
        #expect(draft.filter.sets[0].conditions[0].operator == .isNot)
    }

    @Test func aFieldChangeDropsValues() {
        var draft = FilterDraft()
        let id = draft.addSet(field: .status)
        draft.addValue("draft", to: id)
        draft.addValue("open", to: id)
        #expect(draft.condition(id)?.values == ["draft", "open"])
        draft.setField(.merge, of: id)
        #expect(draft.condition(id)?.values == [])
        #expect(draft.isEmpty)
    }

    @Test func removingTheLastConditionRemovesItsSet() {
        var draft = FilterDraft(twoSets)
        let only = draft.sets[1].conditions[0].id
        draft.removeCondition(only)
        #expect(draft.sets.count == 1)
        draft.removeSet(draft.sets[0].id)
        #expect(draft.isEmpty)
        var cleared = FilterDraft(twoSets)
        cleared.removeAll()
        #expect(cleared.filter == .everything)
    }

    // MARK: Values offered

    @Test func eachStatesValuesAreOfferedInTheirOrderWithCounts() {
        let choices = FilterValueChoices(field: .status, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(choices.choices.map(\.value) == PullRequestStates.Status.allCases.map(\.rawValue))
        // Only open pull requests are counted, and each has one status.
        #expect(choices.choices.map(\.count).reduce(0, +) == open.count)
        let merge = FilterValueChoices(field: .merge, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(merge.choices.map(\.value) == PullRequestStates.Merge.allCases.map(\.rawValue))
        let conflicts = merge.choices.first { $0.value == "conflicts" }!
        #expect(conflicts.count == PullRequestFilter([FilterCondition(field: .merge, values: ["conflicts"])]).pullRequests(in: open, context: context).count)
        #expect(conflicts.title == "Conflicts")
        let checks = FilterValueChoices(field: .checks, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(checks.choices.map(\.title) == ["Running", "Failed", "Passed", "No checks"])
        let review = FilterValueChoices(field: .review, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(review.choices.last?.title == "Review requested from me")
    }

    @Test func authorsOfferMeFirstThenTheMostUsed() {
        let names = FilterValueNames(pullRequests: world.pullRequests)
        let choices = FilterValueChoices(field: .author, pullRequests: world.pullRequests, context: context, names: names)
        #expect(choices.choices.first?.value == FilterValues.me)
        #expect(choices.choices.first?.title == "Me")
        #expect(choices.choices.first?.count == 12)
        // The viewer's own login is not offered twice.
        #expect(!choices.choices.contains { $0.value == world.viewer.person.login })
        let rest = choices.choices.dropFirst().map(\.count)
        #expect(rest == rest.sorted(by: >))
        // Typing finds a person by name or by login.
        let sam = choices.matching("sam")
        #expect(sam.first?.value == MockCast.samRivera.login)
        #expect(sam.first?.title == MockCast.samRivera.displayName)
    }

    @Test func aTypedNameIsAcceptedOnlyWhereTheLanguageAcceptsIt() {
        let repositories = FilterValueChoices(field: .repository, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(repositories.accepts(typed: "acme/new-service"))
        #expect(!repositories.accepts(typed: "not a repository"))
        let statuses = FilterValueChoices(field: .status, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(!statuses.accepts(typed: "open"))
    }

    @Test func valuesAreNamedInWords() {
        let names = FilterValueNames(pullRequests: world.pullRequests)
        #expect(names.title("changesRequested", field: .review) == "Changes requested")
        #expect(names.title(FilterValues.waitingOnMe, field: .review) == "Review requested from me")
        #expect(names.title("inMergeQueue", field: .status) == "In merge queue")
        #expect(names.title("none", field: .checks) == "No checks")
        #expect(names.title(MockCast.adaPark.login, field: .author) == MockCast.adaPark.displayName)
        #expect(names.title("someone-unknown", field: .author) == "someone-unknown")
    }

    // MARK: Ids and grouping

    @Test func anIdIsMadeFromTheName() {
        #expect(SavedFilter.id(forName: "Blocked in api", taken: []) == "blocked-in-api")
        #expect(SavedFilter.id(forName: "  Ça va? Déjà vu!  ", taken: []) == "ca-va-deja-vu")
        #expect(SavedFilter.id(forName: "Mine", taken: ["mine"]) == "mine-2")
        #expect(SavedFilter.id(forName: "Mine", taken: ["mine", "mine-2"]) == "mine-3")
        #expect(SavedFilter.id(forName: "Pull Requests", taken: []) == "pull-requests-2")
        #expect(SavedFilter.id(forName: "Everything", taken: []) == "everything", "the id Pull Requests had until 2026-11-29 is free")
        #expect(SavedFilter.id(forName: "!!!", taken: []) == "filter")
        #expect(SavedFilter.isValidID(SavedFilter.id(forName: String(repeating: "word ", count: 30), taken: [])))
    }
}
