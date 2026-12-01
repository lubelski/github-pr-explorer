import Foundation
import Testing
@testable import PRInspectorCore

/// The one filter language: sets joined by OR, conditions joined by AND, alternatives inside a
/// condition, is and is not. Checked against the mock world.
@Suite struct FilterLanguageTests {
    let world = MockWorld.standard
    var open: [PullRequest] { world.pullRequests.filter { $0.state == .open } }
    var context: FilterContext { FilterContext(viewer: world.viewer) }

    func states(_ pr: PullRequest) -> PullRequestStates { pr.states(for: world.viewer) }

    func kept(_ filter: PullRequestFilter) -> [PullRequest] { filter.pullRequests(in: open, context: context) }

    func condition(_ field: FilterField, _ op: FilterOperator = .is, _ values: String...) -> FilterCondition {
        FilterCondition(field: field, op, values: values)
    }

    func read(_ sets: String) throws -> PullRequestFilter {
        try PullRequestFilter.decode(Data(#"{"sets": [\#(sets)]}"#.utf8))
    }

    // MARK: The four states

    /// Each state is filtered by itself, so "conflicts, and approved" is two conditions.
    @Test func eachStateIsAFieldOfItsOwn() {
        let conflictsAndApproved = kept(PullRequestFilter([condition(.merge, .is, "conflicts"), condition(.review, .is, "approved")]))
        #expect(conflictsAndApproved.map(\.id) == open.filter { states($0).merge == .conflicts && states($0).review == .approved }.map(\.id))
        for status in PullRequestStates.Status.allCases {
            #expect(kept(PullRequestFilter([condition(.status, .is, status.rawValue)])).map(\.id)
                    == open.filter { states($0).status == status }.map(\.id))
        }
        let drafts = kept(PullRequestFilter([condition(.status, .is, "draft")]))
        #expect(!drafts.isEmpty && drafts.allSatisfy(\.isDraft))
        // A draft with conflicts is both, and is found by either.
        #expect(!kept(PullRequestFilter([condition(.status, .is, "draft"), condition(.merge, .is, "conflicts")])).isEmpty)
        let failed = kept(PullRequestFilter([condition(.checks, .is, "failed")]))
        #expect(!failed.isEmpty && failed.allSatisfy { states($0).checks.failed > 0 })
        let noneFailed = kept(PullRequestFilter([condition(.checks, .isNot, "failed")]))
        #expect(failed.count + noneFailed.count == open.count)
        let none = kept(PullRequestFilter([condition(.checks, .is, "none")]))
        #expect(none.allSatisfy { states($0).checks.counts.isEmpty })
    }

    @Test func aMergedOrClosedPullRequestHasNoMergeValue() {
        var merged = PullRequestStatesTests.clean()
        merged.state = .merged
        let context = FilterContext(viewer: PullRequestStatesTests.viewer)
        #expect(FilterField.merge.values(of: merged, context: context).isEmpty)
        #expect(!PullRequestFilter([condition(.merge, .is, "clean")]).matches(merged, context: context))
        #expect(PullRequestFilter([condition(.merge, .isNot, "conflicts")]).matches(merged, context: context))
    }

    // MARK: The default lists

    @Test func theDefaultSavedFiltersAreTodaysViews() {
        let all = world.pullRequests
        let viewer = world.viewer
        // The fixed views' predicates, as they were written before saved filters took their place.
        let open = all.filter { $0.state == .open }
        #expect(SavedFilter.needsMyReview.evaluate(all, context: context).matches.map(\.id)
                == open.filter { $0.isReviewRequested(from: viewer) }.map(\.id))
        #expect(SavedFilter.mine.evaluate(all, context: context).matches.map(\.id)
                == open.filter { viewer.isViewer($0.author) }.map(\.id))
        #expect(SavedFilter.everything.evaluate(all, context: context).matches.map(\.id) == open.map(\.id))
        #expect(SavedFilter.needsMyReview.evaluate(all, context: context).count == 53)
        #expect(SavedFilter.mine.evaluate(all, context: context).count == 12)
        #expect(SavedFilter.everything.evaluate(all, context: context).count == 218)
        #expect(ListsFile.defaults.lists.map(\.id) == ["needs-my-review", "mine"])
    }

    // MARK: Matching

    @Test func setsAreOrAndConditionsAreAnd() {
        let blockedInAPI = [condition(.merge, .is, "conflicts", "behind"), condition(.repository, .is, "acme/api")]
        let drafts = [condition(.status, .is, "draft")]
        let both = kept(PullRequestFilter(sets: [FilterConditionSet(blockedInAPI), FilterConditionSet(drafts)]))
        let first = kept(PullRequestFilter(blockedInAPI))
        let second = kept(PullRequestFilter(drafts))
        #expect(!first.isEmpty && !second.isEmpty)
        #expect(first.allSatisfy { [.conflicts, .behind].contains(states($0).merge) && $0.repository == MockCast.api })
        #expect(Set(both.map(\.id)) == Set(first.map(\.id)).union(second.map(\.id)))
    }

    @Test func valuesOnOneConditionAreAlternatives() {
        let api = kept(PullRequestFilter([condition(.repository, .is, "acme/api")])).count
        let web = kept(PullRequestFilter([condition(.repository, .is, "acme/web")])).count
        #expect(kept(PullRequestFilter([condition(.repository, .is, "acme/api", "acme/web")])).count == api + web)
    }

    @Test func isNotKeepsWhatHasNoneOfTheValues() {
        let notAPIOrWeb = kept(PullRequestFilter([condition(.repository, .isNot, "acme/api", "acme/web")]))
        #expect(!notAPIOrWeb.isEmpty)
        #expect(notAPIOrWeb.allSatisfy { $0.repository != MockCast.api && $0.repository != MockCast.web })
        let `is` = kept(PullRequestFilter([condition(.repository, .is, "acme/api", "acme/web")])).count
        #expect(notAPIOrWeb.count + `is` == open.count)
    }

    @Test func namesIgnoreCaseAndOrganizationIsTheOwner() {
        #expect(kept(PullRequestFilter([condition(.repository, .is, "ACME/Api")])).count
                == open.count { $0.repository == MockCast.api })
        // The mock world has two organizations, acme and globex (MAC-111).
        let acme = open.count { $0.repository.owner == "acme" }
        let globex = open.count { $0.repository.owner == "globex" }
        #expect(acme > 0 && globex > 0 && acme + globex == open.count)
        #expect(kept(PullRequestFilter([condition(.organization, .is, "acme")])).count == acme)
        #expect(kept(PullRequestFilter([condition(.organization, .is, "ACME", "Globex")])).count == open.count)
        #expect(kept(PullRequestFilter([condition(.organization, .isNot, "Acme")])).allSatisfy { $0.repository.owner == "globex" })
        #expect(kept(PullRequestFilter([condition(.organization, .isNot, "Acme")])).count == globex)
        #expect(kept(PullRequestFilter([condition(.author, .is, "ADA-PARK")])).allSatisfy { $0.author.login == "ada-park" })
    }

    @Test func meAndWaitingOnMeFollowTheViewer() {
        let mine = kept(PullRequestFilter([condition(.author, .is, FilterValues.me)]))
        #expect(mine.count == 12)
        #expect(mine.allSatisfy { world.viewer.isViewer($0.author) })
        let byLogin = kept(PullRequestFilter([condition(.author, .is, world.viewer.person.login)]))
        #expect(byLogin.map(\.id) == mine.map(\.id))
        let waiting = kept(PullRequestFilter([condition(.review, .is, FilterValues.waitingOnMe)]))
        #expect(waiting.allSatisfy { $0.isReviewRequested(from: world.viewer) })
        // Waiting on me sits beside the review decision: a pull request has both.
        let waitingAndRequired = kept(PullRequestFilter([condition(.review, .is, FilterValues.waitingOnMe),
                                                         condition(.review, .is, "reviewRequired")]))
        #expect(!waitingAndRequired.isEmpty)
    }

    @Test func noSetsOrAnEmptySetMatchEverything() {
        #expect(kept(.everything).count == open.count)
        #expect(kept(PullRequestFilter(sets: [FilterConditionSet()])).count == open.count)
        #expect(PullRequestFilter.everything.matchesEverything)
    }

    // MARK: Evaluation

    @Test func evaluationCountsByStatus() {
        let filter = PullRequestFilter([condition(.repository, .is, "acme/api")])
        let evaluation = filter.evaluate(open, context: context)
        #expect(evaluation.total == 218)
        #expect(evaluation.count == open.count { $0.repository == MockCast.api })
        #expect(evaluation.byStatus.map(\.count).reduce(0, +) == evaluation.count)
        #expect(evaluation.byStatus.map(\.status) == PullRequestStates.Status.allCases.filter { status in evaluation.byStatus.contains { $0.status == status } })
        #expect(evaluation.byStatus.allSatisfy { $0.count > 0 })
        #expect(evaluation.countText == "\(evaluation.count) of 218 match")
        #expect(evaluation.text.hasPrefix("\(evaluation.count) of 218 match, "))
        #expect(evaluation.breakdownText.contains(" · "))
    }

    @Test func countWords() {
        let evaluation = FilterEvaluation(matches: [], total: 218, byStatus: [
            .init(status: .draft, count: 3), .init(status: .open, count: 10), .init(status: .inMergeQueue, count: 2),
        ])
        #expect(evaluation.breakdownText == "3 draft · 10 open · 2 in merge queue")
        #expect(FilterEvaluation(matches: [], total: 5, byStatus: []).text == "0 of 5 match")
    }

    // MARK: Summary

    @Test func summaryInPlainWords() {
        let filter = PullRequestFilter(sets: [
            FilterConditionSet([condition(.merge, .is, "conflicts", "behind"),
                                condition(.repository, .is, "acme/api", "acme/web"),
                                condition(.author, .isNot, "dependabot")]),
            FilterConditionSet([condition(.review, .is, FilterValues.waitingOnMe), condition(.status, .isNot, "draft")]),
        ])
        #expect(filter.summary == "Merge conflicts or behind, in acme/api or acme/web, not by dependabot. Or review requested from me and status not draft.")
        #expect(PullRequestFilter.everything.summary == "Every open pull request.")
        #expect(SavedFilter.mine.summary == "By me.")
        #expect(SavedFilter.needsMyReview.summary == "Review requested from me.")
        #expect(PullRequestFilter([condition(.status, .is, "draft")]).summary == "Status draft.")
        #expect(PullRequestFilter([condition(.organization, .is, "acme"), condition(.review, .isNot, "approved", "noRule")]).summary
                == "In acme and not approved or no rule.")
        #expect(PullRequestFilter([condition(.checks, .is, "running", "failed", "none")]).summary
                == "Checks running, failed or no checks.")
        #expect(PullRequestFilter([condition(.status, .is, "inMergeQueue"), condition(.merge, .is, "unknown")]).summary
                == "Status in merge queue and merge unknown.")
    }

    // MARK: Reading

    @Test func decodesWithOperatorDefaultingToIs() throws {
        let text = #"{"sets": [{"conditions": [{"field": "merge", "values": ["clean"]}, {"field": "author", "operator": "isNot", "values": ["ci-bot"]}]}]}"#
        let filter = try PullRequestFilter.decode(Data(text.utf8))
        #expect(filter == PullRequestFilter([condition(.merge, .is, "clean"), condition(.author, .isNot, "ci-bot")]))
        let again = try PullRequestFilter.decode(try filter.encoded())
        #expect(again == filter)
    }

    // MARK: Filters written before the four states

    /// Each former status value reads as the conditions closest to it, and nothing else ever
    /// sees the old value.
    @Test(arguments: [
        ("merging", #"{"field": "status", "values": ["inMergeQueue"]}"#),
        ("mergeConflicts", #"{"field": "merge", "values": ["conflicts"]}"#),
        ("checkFailed", #"{"field": "checks", "values": ["failed"]}"#),
        ("failing", #"{"field": "checks", "values": ["failed"]}"#),
        ("changesRequested", #"{"field": "review", "values": ["changesRequested"]}"#),
        ("running", #"{"field": "checks", "values": ["running"]}"#),
        ("waitingOnReview", #"{"field": "review", "values": ["reviewRequired"]}"#),
        ("needsReviewer", #"{"field": "review", "values": ["reviewRequired"]}"#),
        ("behind", #"{"field": "merge", "values": ["behind"]}"#),
        ("waiting", #"{"field": "review", "values": ["reviewRequired"]}"#),
        ("draft", #"{"field": "status", "values": ["draft"]}"#),
        ("merged", #"{"field": "status", "values": ["merged"]}"#),
        ("closed", #"{"field": "status", "values": ["closed"]}"#),
        ("ready", #"{"field": "status", "values": ["open"]}, {"field": "merge", "values": ["clean"]}, {"field": "review", "values": ["approved", "noRule"]}, {"field": "checks", "operator": "isNot", "values": ["failed", "running"]}"#),
    ])
    func eachFormerStatusValueReadsAsItsClosestConditions(former: String, became: String) throws {
        let old = try read(#"{"conditions": [{"field": "status", "values": ["\#(former)"]}]}"#)
        let new = try read(#"{"conditions": [\#(became)]}"#)
        #expect(old == new)
    }

    /// Several former values on one condition are alternatives. Where their conditions are on
    /// different fields, the set becomes one set for each, joined by "or".
    @Test func severalFormerValuesBecomeOneSetForEachField() throws {
        let blocked = try read(#"{"conditions": [{"field": "status", "values": ["mergeConflicts", "checkFailed"]}, {"field": "repository", "values": ["acme/api"]}]}"#)
        #expect(blocked == PullRequestFilter(sets: [
            FilterConditionSet([condition(.merge, .is, "conflicts"), condition(.repository, .is, "acme/api")]),
            FilterConditionSet([condition(.checks, .is, "failed"), condition(.repository, .is, "acme/api")]),
        ]))
        #expect(kept(blocked).map(\.id) == open.filter {
            $0.repository == MockCast.api && (states($0).merge == .conflicts || states($0).checks.failed > 0)
        }.map(\.id))
        #expect(!kept(blocked).isEmpty)
        // The former "blocked" means the same.
        #expect(try read(#"{"conditions": [{"field": "status", "values": ["blocked"]}, {"field": "repository", "values": ["acme/api"]}]}"#) == blocked)
        // Values on one field stay one condition, and a current value stays as it is.
        #expect(try read(#"{"conditions": [{"field": "status", "values": ["waitingOnReview", "needsReviewer", "draft", "merging"]}]}"#)
                == PullRequestFilter(sets: [FilterConditionSet([condition(.status, .is, "draft", "inMergeQueue")]),
                                            FilterConditionSet([condition(.review, .is, "reviewRequired")])]))
        // Not a second way to write a condition: the former values are not offered or written.
        #expect(!(FilterValues.fixed(for: .status) ?? []).contains("mergeConflicts"))
        #expect(!String(decoding: try blocked.encoded(), as: UTF8.self).contains("mergeConflicts"))
    }

    /// "Is not" a former value is none of its conditions.
    @Test func isNotAFormerValueIsNoneOfItsConditions() throws {
        let notBlocked = try read(#"{"conditions": [{"field": "status", "operator": "isNot", "values": ["mergeConflicts", "checkFailed", "draft"]}]}"#)
        #expect(notBlocked == PullRequestFilter([condition(.status, .isNot, "draft"), condition(.merge, .isNot, "conflicts"),
                                                 condition(.checks, .isNot, "failed")]))
        // Not ready is any one of its conditions failing.
        let notReady = try read(#"{"conditions": [{"field": "status", "operator": "isNot", "values": ["ready"]}]}"#)
        #expect(notReady.sets.count == 4)
        let ready = try read(#"{"conditions": [{"field": "status", "values": ["ready"]}]}"#)
        #expect(!kept(ready).isEmpty)
        #expect(kept(ready).count + kept(notReady).count == open.count)
    }

    /// The fields reviewState and draft read as review and status.
    @Test func reviewStateAndDraftReadAsReviewAndStatus() throws {
        #expect(try read(#"{"conditions": [{"field": "reviewState", "operator": "isNot", "values": ["approved", "noDecision", "waitingOnMe"]}]}"#)
                == PullRequestFilter([condition(.review, .isNot, "approved", "noRule", "waitingOnMe")]))
        #expect(try read(#"{"conditions": [{"field": "draft", "values": ["false"]}]}"#) == PullRequestFilter([condition(.status, .isNot, "draft")]))
        #expect(try read(#"{"conditions": [{"field": "draft", "values": ["true"]}]}"#) == PullRequestFilter([condition(.status, .is, "draft")]))
        #expect(try read(#"{"conditions": [{"field": "draft", "operator": "isNot", "values": ["true"]}]}"#)
                == PullRequestFilter([condition(.status, .isNot, "draft")]))
        // Not a draft and not a former status value on the same field are one condition.
        #expect(try read(#"{"conditions": [{"field": "draft", "values": ["false"]}, {"field": "status", "operator": "isNot", "values": ["merging"]}]}"#)
                == PullRequestFilter([condition(.status, .isNot, "draft", "inMergeQueue")]))
        // What the default list "Needs my review" was written as before.
        #expect(try read(#"{"conditions": [{"field": "reviewState", "values": ["waitingOnMe"]}]}"#) == SavedFilter.needsMyReview.filter)
        // A draft value that is neither true nor false is still a problem.
        #expect(throws: (any Error).self) { try read(#"{"conditions": [{"field": "draft", "values": ["no"]}]}"#) }
    }

    /// "checking" and "threads" stand for nothing now. A filter that names one still reads: the
    /// value is left out, and a condition it leaves with no values goes, as a retired field's does.
    @Test(arguments: ["checking", "threads"])
    func retiredStatusValuesAreLeftOutWhenRead(retired: String) throws {
        let value = #"{"field": "status", "values": ["\#(retired)"]}"#
        let notDraft = #"{"field": "status", "operator": "isNot", "values": ["draft"]}"#
        // Beside another value, it is left out.
        #expect(try read(#"{"conditions": [{"field": "status", "values": ["\#(retired)", "merged"]}]}"#)
                == PullRequestFilter([condition(.status, .is, "merged")]))
        // Beside another condition, it no longer narrows.
        #expect(try read(#"{"conditions": [\#(value), \#(notDraft)]}"#) == PullRequestFilter([condition(.status, .isNot, "draft")]))
        // "Is not" it loses nothing.
        #expect(try read(#"{"conditions": [{"field": "status", "operator": "isNot", "values": ["\#(retired)"]}, \#(notDraft)]}"#)
                == PullRequestFilter([condition(.status, .isNot, "draft")]))
        // A set of its own goes, so it does not turn the filter into every pull request.
        #expect(try read(#"{"conditions": [\#(notDraft)]}, {"conditions": [\#(value)]}"#) == PullRequestFilter([condition(.status, .isNot, "draft")]))
        // Alone, it keeps every open pull request.
        #expect(try read(#"{"conditions": [\#(value)]}"#) == .everything)
        #expect(!(FilterValues.fixed(for: .status) ?? []).contains(retired))
        // An empty list of values is still a problem: only a retired value is let go.
        #expect(throws: (any Error).self) { try read(#"{"conditions": [{"field": "status", "values": []}]}"#) }
    }

    /// "Waiting on me" reads as GitHub puts it, a review requested from me. The stored value
    /// keeps its name, so saved lists keep working.
    @Test func reviewRequestedFromMeIsTheWordingAndWaitingOnMeTheValue() throws {
        #expect(FilterValues.waitingOnMe == "waitingOnMe")
        #expect(FilterValues.waitingOnMeTitle == "Review requested from me")
        let filter = try read(#"{"conditions": [{"field": "review", "values": ["waitingOnMe"]}]}"#)
        #expect(filter.summary == "Review requested from me.")
        #expect(String(decoding: try filter.encoded(), as: UTF8.self).contains("waitingOnMe"))
    }

    @Test(arguments: [
        (#"{"sets": [{"conditions": [{"field": "label", "values": ["x"]}]}]}"#, "sets[0].conditions[0].field"),
        (#"{"sets": [{"conditions": [{"field": "status", "values": ["purple"]}]}]}"#, "sets[0].conditions[0].values[0]"),
        (#"{"sets": [{"conditions": [{"field": "status", "values": []}]}]}"#, "sets[0].conditions[0].values"),
        (#"{"sets": [{"conditions": [{"field": "status", "operator": "isn't", "values": ["blocked"]}]}]}"#, "sets[0].conditions[0].operator"),
        (#"{"sets": [{"conditions": [{"field": "status", "value": ["blocked"]}]}]}"#, "sets[0].conditions[0].value"),
        (#"{"sets": [], "colour": "red"}"#, "colour"),
        (#"{"sets": [{"conditions": [{"field": "repository", "values": ["acme"]}]}]}"#, "sets[0].conditions[0].values[0]"),
        (#"{"sets": [{"conditions": [{"field": "merge", "values": ["blocked"]}]}]}"#, "sets[0].conditions[0].values[0]"),
        (#"{"sets": [{"conditions": [{"field": "checks", "values": ["green"]}]}]}"#, "sets[0].conditions[0].values[0]"),
        (#"{"sets": [{"conditions": [{"field": "author", "values": ["two words"]}]}]}"#, "sets[0].conditions[0].values[0]"),
    ])
    func badFiltersNameWhere(text: String, path: String) {
        #expect {
            try PullRequestFilter.decode(Data(text.utf8))
        } throws: { error in
            (error as? ConfigurationFileError)?.path == path
        }
    }
}
