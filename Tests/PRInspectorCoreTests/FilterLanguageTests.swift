import Foundation
import Testing
@testable import PRInspectorCore

/// The one filter language: sets joined by OR, conditions joined by AND, alternatives inside a
/// condition, is and is not. Checked against the mock world.
@Suite struct FilterLanguageTests {
    let world = MockWorld.standard
    var open: [PullRequest] { world.pullRequests.filter { $0.state == .open } }
    var context: FilterContext { FilterContext(viewer: world.viewer, now: world.now) }

    func status(_ pr: PullRequest) -> StatusSentence { pr.statusSentence(for: world.viewer, now: world.now) }

    func kept(_ filter: PullRequestFilter) -> [PullRequest] { filter.pullRequests(in: open, context: context) }

    func condition(_ field: FilterField, _ op: FilterOperator = .is, _ values: String...) -> FilterCondition {
        FilterCondition(field: field, op, values: values)
    }

    // MARK: One language with the menu and the fixed views

    @Test func theMenusFilterKeepsWhatTheLanguageKeeps() {
        let filters: [ListFilter] = [
            .none,
            ListFilter(repositories: [MockCast.api]),
            ListFilter(repositories: [MockCast.api, MockCast.web], statuses: [.mergeConflicts, .checkFailed, .changesRequested]),
            ListFilter(authors: [MockCast.adaPark.login, MockCast.samRivera.login], drafts: .hidden),
            ListFilter(drafts: .only),
            ListFilter(statuses: [.running], reviewStates: [.reviewRequired, .noDecision]),
            ListFilter(repositories: [MockCast.web], authors: [MockCast.maxChen.login], statuses: [.waitingOnReview, .needsReviewer], drafts: .hidden, reviewStates: [.approved]),
        ]
        for filter in filters {
            let byMenu = filter.pullRequests(in: open, status: status).map(\.id)
            let byLanguage = kept(filter.filter).map(\.id)
            #expect(byMenu == byLanguage, "\(filter.clauses)")
        }
    }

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
        #expect(SavedFilterFile.defaults.savedFilters.map(\.id) == ["needs-my-review", "mine"])
    }

    // MARK: Matching

    @Test func setsAreOrAndConditionsAreAnd() {
        let blockedInAPI = [condition(.status, .is, "mergeConflicts", "checkFailed"), condition(.repository, .is, "acme/api")]
        let drafts = [condition(.draft, .is, "true")]
        let both = kept(PullRequestFilter(sets: [FilterConditionSet(blockedInAPI), FilterConditionSet(drafts)]))
        let first = kept(PullRequestFilter(blockedInAPI))
        let second = kept(PullRequestFilter(drafts))
        #expect(!first.isEmpty && !second.isEmpty)
        #expect(first.allSatisfy { [.mergeConflicts, .checkFailed].contains(status($0).badge) && $0.repository == MockCast.api })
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
        let waiting = kept(PullRequestFilter([condition(.reviewState, .is, FilterValues.waitingOnMe)]))
        #expect(waiting.allSatisfy { $0.isReviewRequested(from: world.viewer) })
        // Waiting on me sits beside the review decision: a pull request has both.
        let waitingAndRequired = kept(PullRequestFilter([condition(.reviewState, .is, FilterValues.waitingOnMe),
                                                         condition(.reviewState, .is, "reviewRequired")]))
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
        #expect(evaluation.byStatus.map(\.status) == StatusSentence.Badge.allCases.filter { badge in evaluation.byStatus.contains { $0.status == badge } })
        #expect(evaluation.byStatus.allSatisfy { $0.count > 0 })
        #expect(evaluation.countText == "\(evaluation.count) of 218 match")
        #expect(evaluation.text.hasPrefix("\(evaluation.count) of 218 match, "))
        #expect(evaluation.breakdownText.contains(" · "))
    }

    @Test func countWords() {
        let evaluation = FilterEvaluation(matches: [], total: 218, byStatus: [
            .init(status: .mergeConflicts, count: 3), .init(status: .changesRequested, count: 1), .init(status: .waitingOnReview, count: 2), .init(status: .ready, count: 2),
        ])
        #expect(evaluation.breakdownText == "3 merge conflicts · 1 changes requested · 2 waiting on review · 2 ready to merge")
        #expect(FilterEvaluation(matches: [], total: 5, byStatus: []).text == "0 of 5 match")
    }

    // MARK: Summary

    @Test func summaryInPlainWords() {
        let filter = PullRequestFilter(sets: [
            FilterConditionSet([condition(.status, .is, "mergeConflicts", "checkFailed", "changesRequested"),
                                condition(.repository, .is, "acme/api", "acme/web"),
                                condition(.author, .isNot, "dependabot")]),
            FilterConditionSet([condition(.reviewState, .is, FilterValues.waitingOnMe), condition(.draft, .is, "false")]),
        ])
        #expect(filter.summary == "Merge conflicts, check failed or changes requested, in acme/api or acme/web, not by dependabot. Or review requested from me and not a draft.")
        #expect(PullRequestFilter.everything.summary == "Every open pull request.")
        #expect(SavedFilter.mine.summary == "By me.")
        #expect(SavedFilter.needsMyReview.summary == "Review requested from me.")
        #expect(PullRequestFilter([condition(.draft, .isNot, "false")]).summary == "A draft.")
        #expect(PullRequestFilter([condition(.organization, .is, "acme"), condition(.reviewState, .isNot, "approved", "noDecision")]).summary
                == "In acme and not approved or no review decision.")
        #expect(PullRequestFilter([condition(.status, .is, "ready", "behind", "running")]).summary
                == "Ready to merge, behind base or checks running.")
    }

    // MARK: Reading

    @Test func decodesWithOperatorDefaultingToIs() throws {
        let text = #"{"sets": [{"conditions": [{"field": "status", "values": ["ready"]}, {"field": "author", "operator": "isNot", "values": ["ci-bot"]}]}]}"#
        let filter = try PullRequestFilter.decode(Data(text.utf8))
        #expect(filter == PullRequestFilter([condition(.status, .is, "ready"), condition(.author, .isNot, "ci-bot")]))
        let again = try PullRequestFilter.decode(try filter.encoded())
        #expect(again == filter)
    }

    /// "blocked" and "waiting" were status values before each status named its reason. A filter
    /// written with them keeps working and means either status each was split into.
    @Test func formerStatusValuesStillReadAndMeanEither() throws {
        let text = #"{"sets": [{"conditions": [{"field": "status", "values": ["blocked", "ready", "waiting", "checkFailed"]}]}]}"#
        let filter = try PullRequestFilter.decode(Data(text.utf8))
        #expect(filter == PullRequestFilter([condition(.status, .is, "mergeConflicts", "checkFailed", "ready", "waitingOnReview", "needsReviewer")]))
        #expect(filter.summary == "Merge conflicts, check failed, ready to merge, waiting on review or needs a reviewer.")

        let blocked = try PullRequestFilter.decode(Data(#"{"sets": [{"conditions": [{"field": "status", "values": ["blocked"]}]}]}"#.utf8))
        #expect(kept(blocked).map(\.id) == open.filter { [.mergeConflicts, .checkFailed].contains(status($0).badge) }.map(\.id))
        #expect(!kept(blocked).isEmpty)
        let notWaiting = try PullRequestFilter.decode(Data(#"{"sets": [{"conditions": [{"field": "status", "operator": "isNot", "values": ["waiting"]}]}]}"#.utf8))
        #expect(kept(notWaiting).map(\.id) == open.filter { ![.waitingOnReview, .needsReviewer].contains(status($0).badge) }.map(\.id))
        // Not a second way to write a condition: the former values are not offered or written.
        #expect(!(FilterValues.fixed(for: .status) ?? []).contains("blocked"))
        #expect(!(String(decoding: try blocked.encoded(), as: UTF8.self)).contains("blocked"))
    }

    /// "checking" stood for GitHub not having worked out yet whether a pull request can merge,
    /// and stopped being a status on 2026-11-29. A filter that names it still reads: the value
    /// is left out, and a condition it leaves with no values goes, as a retired field's does.
    @Test func theRetiredCheckingStatusIsLeftOutWhenRead() throws {
        func read(_ conditions: String) throws -> PullRequestFilter {
            try PullRequestFilter.decode(Data(#"{"sets": [\#(conditions)]}"#.utf8))
        }
        let checking = #"{"field": "status", "values": ["checking"]}"#
        let draft = #"{"field": "draft", "values": ["false"]}"#
        // Beside another value, it is left out.
        #expect(try read(#"{"conditions": [{"field": "status", "values": ["checking", "ready"]}]}"#)
                == PullRequestFilter([condition(.status, .is, "ready")]))
        // Beside another condition, it no longer narrows.
        #expect(try read(#"{"conditions": [\#(checking), \#(draft)]}"#) == PullRequestFilter([condition(.draft, .is, "false")]))
        // "Is not checking" loses nothing: nothing is checking any more.
        #expect(try read(#"{"conditions": [{"field": "status", "operator": "isNot", "values": ["checking"]}, \#(draft)]}"#)
                == PullRequestFilter([condition(.draft, .is, "false")]))
        // A set of its own goes, so it does not turn the filter into every pull request.
        #expect(try read(#"{"conditions": [\#(draft)]}, {"conditions": [\#(checking)]}"#) == PullRequestFilter([condition(.draft, .is, "false")]))
        // Alone, it keeps every open pull request.
        #expect(try read(#"{"conditions": [\#(checking)]}"#) == .everything)
        // It is not offered, and a filter that wrote it never writes it again.
        #expect(!(FilterValues.fixed(for: .status) ?? []).contains("checking"))
        // An empty list of values is still a problem: only a retired value is let go.
        #expect(throws: (any Error).self) { try read(#"{"conditions": [{"field": "status", "values": []}]}"#) }
    }

    /// "Waiting on me" reads as GitHub puts it, a review requested from me. The stored value
    /// keeps its name, so saved lists keep working.
    @Test func reviewRequestedFromMeIsTheWordingAndWaitingOnMeTheValue() throws {
        #expect(FilterValues.waitingOnMe == "waitingOnMe")
        #expect(FilterValues.waitingOnMeTitle == "Review requested from me")
        let filter = try PullRequestFilter.decode(Data(#"{"sets": [{"conditions": [{"field": "reviewState", "values": ["waitingOnMe"]}]}]}"#.utf8))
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
        (#"{"sets": [{"conditions": [{"field": "draft", "values": ["no"]}]}]}"#, "sets[0].conditions[0].values[0]"),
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
