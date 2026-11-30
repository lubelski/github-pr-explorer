import Foundation

/// Where a pull request stands, as a symbol and one plain sentence, with every reason behind it.
///
/// State is always a symbol and words, never color alone.
///
/// Precedence, first match wins:
///
/// 1. **Merged** `✓`, then **Closed** `⊘`.
/// 2. **Draft** `○`. Nothing else matters until it is ready for review.
/// 3. **In the merge queue** `●`, with its position. It is out of the author's hands.
/// 4. **Merge conflicts** `✕`, then **a required check failed** `✕`. Either stops a merge
///    outright. The sentence lists every blocker, adding a failed required check, changes
///    requested and unresolved threads when they also apply: "Merge conflicts, e2e-chrome
///    failed, 3 threads unresolved". A conflict comes before a failed check.
/// 5. **Changes requested** `✕`.
/// 6. **CI running** `●`, timed from the earliest running check: "CI running 12 min".
/// 7. **Checks queued** `●`, when checks wait and none runs.
/// 8. **A check that is not required failed** `◐`: "lint failed, not required". The check's
///    name is kept as written, so this sentence can start in lower case.
/// 9. **Threads unresolved** `◐`: "2 threads unresolved".
/// 10. **Waiting on reviewers** `◐`, counting pending requests, a team as one: "Waiting on 1 reviewer".
///     **Needs a review** `◐` when GitHub wants a review and none is requested.
/// 11. **Behind the base branch** `◐`: "Behind main".
/// 12. **Ready to merge** `✓`.
///
/// While GitHub has not worked out whether the pull request can merge, it has the status it
/// would have if that were not in question, and `mergeabilityNote` says GitHub has not said
/// yet. That is not a status of its own: "Checking" went on 2026-11-29, when the owner asked
/// what it was. The sync asks GitHub again soon after (`GitHubSync`).
///
/// For any open pull request that is not a draft, when a review is requested from the viewer
/// or one of the viewer's teams, the sentence ends with "Review requested from you."
///
/// `reasons` lists every condition found, winning or not, in the order above.
///
/// The badge names the state, which is the first reason found ("Merge conflicts"), and
/// `detail` holds only what the badge does not say ("1 thread unresolved").
public struct StatusSentence: Codable, Sendable, Hashable {
    public enum State: String, Codable, Sendable, Hashable, CaseIterable {
        case merged
        case closed
        case draft
        case inMergeQueue
        /// The branch conflicts with its base. It outranks a failed required check.
        case mergeConflicts
        /// A required check failed, and there are no merge conflicts.
        case requiredChecksFailed
        case changesRequested
        case checksRunning
        case checksQueued
        case optionalChecksFailed
        case threadsUnresolved
        case waitingOnReviewers
        case needsReview
        case behindBase
        case readyToMerge
    }

    public enum Symbol: String, Codable, Sendable, Hashable, CaseIterable {
        case cross = "✕"
        case filledCircle = "●"
        case halfCircle = "◐"
        case emptyCircle = "○"
        case check = "✓"
        case slashedCircle = "⊘"
    }

    public var state: State
    public var symbol: Symbol
    /// The words, without the symbol. Such as "e2e-chrome failed, 3 threads unresolved.
    /// Review requested from you."
    public var sentence: String
    public var reasons: [String]
    public var isReviewRequestedFromViewer: Bool
    /// What the badge does not say, for a line under the title where the badge already names
    /// the state: "e2e-chrome, 3 threads unresolved" beside "Check failed". It never repeats the
    /// badge and leaves out "Review requested from you". See `init(pullRequest:viewer:now:)`.
    public var detail: String
    /// When `detail` starts with another status's name, that status, so the line can draw its
    /// name in its tone: a draft with merge conflicts reads "Merge conflicts" in red beside
    /// "Draft". Nil otherwise.
    public var detailLeadBadge: Badge?
    /// Says that GitHub has not yet worked out whether an open pull request can merge, for
    /// the details pane and the badge's hover readout. Nil otherwise. The status itself does
    /// not depend on it.
    public var mergeabilityNote: String?

    /// What `mergeabilityNote` says.
    public static let mergeabilityUnknownNote = "GitHub has not said yet whether it can merge."

    /// The symbol and the sentence, as a list row shows them.
    public var text: String { "\(symbol.rawValue) \(sentence)" }

    /// The status's name, such as "Merge conflicts".
    public var badge: Badge { Badge(state) }

    /// `detail` defaults to the sentence.
    public init(state: State, symbol: Symbol, sentence: String, reasons: [String], isReviewRequestedFromViewer: Bool,
                detail: String? = nil, detailLeadBadge: Badge? = nil, mergeabilityNote: String? = nil) {
        self.state = state
        self.symbol = symbol
        self.sentence = sentence
        self.reasons = reasons
        self.isReviewRequestedFromViewer = isReviewRequestedFromViewer
        self.detail = detail ?? sentence
        self.detailLeadBadge = detailLeadBadge
        self.mergeabilityNote = mergeabilityNote
    }

    /// Works out the status. `now` times running checks, so the result never reads the clock.
    ///
    /// The detail is what the badge does not say: something particular about the badge's own
    /// reason, such as the failed check's name, the reviewers asked or how long CI has run,
    /// then the reasons that come after it among a failed required check, changes requested
    /// and unresolved threads. A draft lists everything else found ("Not ready for review"
    /// when nothing was), and ready to merge says how it got there ("Approved, 3 checks passed").
    public init(pullRequest pr: PullRequest, viewer: Viewer, now: Date) {
        switch pr.state {
        case .merged:
            self.init(state: .merged, symbol: .check, sentence: "Merged", reasons: [], isReviewRequestedFromViewer: false)
            return
        case .closed:
            self.init(state: .closed, symbol: .slashedCircle, sentence: "Closed without merging", reasons: [], isReviewRequestedFromViewer: false)
            return
        case .open:
            break
        }

        let facts = Facts(pr: pr, viewer: viewer, now: now)
        let state: State
        let symbol: Symbol
        let headline: String
        /// Something particular about the badge's own reason, which the badge does not say.
        var particular: String?
        var detail: String?
        var detailLeadBadge: Badge?

        if pr.isDraft {
            (state, symbol, headline) = (.draft, .emptyCircle, "Draft")
            let others = facts.reasons.filter { $0 != "draft" && $0 != Facts.requestedFromViewerReason }
            detail = others.isEmpty ? "Not ready for review" : Self.firstWordCapitalized(others).joined(separator: ", ")
            if facts.hasConflicts { detailLeadBadge = .mergeConflicts }
        } else if let position = pr.mergeState.mergeQueuePosition {
            (state, symbol, headline) = (.inMergeQueue, .filledCircle, "In the merge queue, position \(position)")
            particular = "Position \(position)"
        } else if facts.hasConflicts || !facts.failedRequired.isEmpty {
            var blockers: [String] = []
            if facts.hasConflicts { blockers.append(Facts.conflictsReason) }
            if !facts.failedRequired.isEmpty { blockers.append(facts.failedRequiredReason) }
            if facts.hasChangesRequested { blockers.append(Facts.changesRequestedReason) }
            if facts.unresolvedCount > 0 { blockers.append(facts.unresolvedReason) }
            headline = Self.firstWordCapitalized(blockers).joined(separator: ", ")
            symbol = .cross
            if facts.hasConflicts {
                state = .mergeConflicts
                particular = facts.failedRequired.isEmpty ? nil : facts.failedRequiredReason
            } else {
                state = .requiredChecksFailed
                particular = Facts.names(facts.failedRequired, kind: "required checks")
            }
        } else if facts.hasChangesRequested {
            (state, symbol, headline) = (.changesRequested, .cross, "Changes requested")
            if facts.unresolvedCount == 0 { particular = facts.changesRequestedBy }
        } else if let minutes = facts.runningMinutes {
            (state, symbol, headline) = (.checksRunning, .filledCircle, "CI " + Facts.runningPhrase(minutes))
            particular = minutes < 1 ? "Started under 1 min ago" : "Started \(minutes) min ago"
        } else if facts.queuedCount > 0 {
            (state, symbol, headline) = (.checksQueued, .filledCircle, "Checks queued")
            particular = "\(facts.queuedCount) \(facts.queuedCount == 1 ? "check" : "checks") queued, none started"
        } else if !facts.failedOptional.isEmpty {
            (state, symbol, headline) = (.optionalChecksFailed, .halfCircle, facts.failedOptionalReason)
            particular = Facts.names(facts.failedOptional, kind: "checks")
        } else if facts.unresolvedCount > 0 {
            (state, symbol, headline) = (.threadsUnresolved, .halfCircle, facts.unresolvedReason.capitalizedFirst)
            particular = "\(facts.unresolvedCount) \(facts.unresolvedCount == 1 ? "thread" : "threads")"
        } else if facts.pendingReviewerCount > 0 {
            (state, symbol, headline) = (.waitingOnReviewers, .halfCircle, facts.waitingReason.capitalizedFirst)
            particular = facts.askedOf
        } else if pr.reviewDecision == .reviewRequired {
            (state, symbol, headline) = (.needsReview, .halfCircle, "Needs a review")
            particular = "Nobody has been asked"
        } else if pr.mergeState.isBehindBase {
            (state, symbol, headline) = (.behindBase, .halfCircle, "Behind \(pr.baseBranch)")
            particular = "\(pr.baseBranch) has moved on"
        } else {
            (state, symbol, headline) = (.readyToMerge, .check, "Ready to merge")
            let review = pr.reviewDecision == .approved ? "Approved" : "No review required"
            let passed = pr.checks.count { $0.state == .passed }
            let checks = passed == 0 ? "no checks" : "\(passed) \(passed == 1 ? "check" : "checks") passed"
            particular = review + ", " + checks
        }

        if detail == nil {
            // The reasons after the badge's own, among the ones a blocked pull request lists.
            var rest: [String] = []
            if state == .mergeConflicts || state == .requiredChecksFailed {
                if facts.hasChangesRequested { rest.append(Facts.changesRequestedReason) }
            }
            if [.mergeConflicts, .requiredChecksFailed, .changesRequested, .checksRunning, .checksQueued,
                .optionalChecksFailed].contains(state), facts.unresolvedCount > 0 {
                rest.append(facts.unresolvedReason)
            }
            var parts = (particular.map { [$0] } ?? []) + rest
            // Merge conflicts and nothing else: say what they are with.
            if parts.isEmpty && state == .mergeConflicts { parts = ["With \(pr.baseBranch)"] }
            detail = parts.isEmpty ? nil : Self.firstWordCapitalized(parts).joined(separator: ", ")
        }

        let asksViewer = !pr.isDraft && facts.isRequestedFromViewer
        let sentence = asksViewer ? headline + ". " + Facts.requestedFromViewerSentence : headline
        self.init(state: state, symbol: symbol, sentence: sentence, reasons: facts.reasons,
                  isReviewRequestedFromViewer: asksViewer, detail: detail ?? "", detailLeadBadge: detailLeadBadge,
                  mergeabilityNote: pr.mergeState.mergeability == .unknown ? Self.mergeabilityUnknownNote : nil)
    }

    /// Capitalizes the first phrase when it is one of the fixed ones, such as "merge conflicts".
    /// A check's name is kept as written, so "e2e-chrome failed" stays in lower case.
    private static func firstWordCapitalized(_ phrases: [String]) -> [String] {
        guard let first = phrases.first, Facts.fixedPhrases.contains(where: first.hasPrefix) else { return phrases }
        return [first.capitalizedFirst] + phrases.dropFirst()
    }

    /// The conditions the precedence reads, worked out once.
    private struct Facts {
        static let conflictsReason = "merge conflicts"
        static let changesRequestedReason = "changes requested"
        static let requestedFromViewerSentence = "Review requested from you."
        static let requestedFromViewerReason = "review requested from you"
        /// Listed among the reasons, though it never decides the status.
        static let mergeabilityUnknownReason = "not yet known whether it can merge"
        /// Phrases this type writes itself, which may start a detail with a capital letter.
        /// Anything else at the start is a check's name.
        static let fixedPhrases = [conflictsReason, changesRequestedReason, "in the merge queue", "waiting on",
                                   "needs a review", "behind ", "draft"]

        let pr: PullRequest
        let now: Date
        let hasConflicts: Bool
        let failedRequired: [Check]
        let failedOptional: [Check]
        let running: [Check]
        let runningMinutes: Int?
        let queuedCount: Int
        let hasChangesRequested: Bool
        let unresolvedCount: Int
        let pendingReviewerCount: Int
        let isRequestedFromViewer: Bool
        let viewer: Viewer

        init(pr: PullRequest, viewer: Viewer, now: Date) {
            self.pr = pr
            self.viewer = viewer
            self.now = now
            hasConflicts = pr.mergeState.mergeability == .conflicting
            failedRequired = pr.checks.filter { $0.state == .failed && $0.isRequired }
            failedOptional = pr.checks.filter { $0.state == .failed && !$0.isRequired }
            running = pr.checks.filter { $0.state == .running }
            let earliestStart = running.compactMap(\.startedAt).min()
            if running.isEmpty {
                runningMinutes = nil
            } else if let earliestStart {
                runningMinutes = max(0, Int(now.timeIntervalSince(earliestStart) / 60))
            } else {
                runningMinutes = 0
            }
            queuedCount = pr.checks.count { $0.state == .queued }
            hasChangesRequested = pr.reviewDecision == .changesRequested
            unresolvedCount = pr.reviewThreads.count { !$0.isResolved }
            pendingReviewerCount = pr.reviewRequests.count
            isRequestedFromViewer = pr.isReviewRequested(from: viewer)
        }

        var failedRequiredReason: String { Self.failedPhrase(failedRequired, kind: "required checks") }
        var failedOptionalReason: String { Self.failedPhrase(failedOptional, kind: "checks") + ", not required" }
        var unresolvedReason: String { "\(unresolvedCount) \(unresolvedCount == 1 ? "thread" : "threads") unresolved" }
        var waitingReason: String { "waiting on \(pendingReviewerCount) \(pendingReviewerCount == 1 ? "reviewer" : "reviewers")" }

        /// Who was asked for a review, a team as one: "Asked of Ada Park", "Asked of Ada Park
        /// and @acme/web-platform", "Asked of Ada Park and 3 others". The viewer reads "you".
        var askedOf: String {
            let names = pr.reviewRequests.map { request -> String in
                if case .person(let person) = request.reviewer, viewer.isViewer(person) { return "you" }
                return request.reviewer.displayName
            }
            return "Asked of " + Self.someNames(names)
        }

        /// Who asked for changes, from the latest review each person left: "By Max Chen".
        /// Nil when the reviews do not say, as before detail is fetched.
        var changesRequestedBy: String? {
            var latest: [String: Review] = [:]
            for review in pr.reviews {
                if let seen = latest[review.reviewer.login], seen.submittedAt > review.submittedAt { continue }
                latest[review.reviewer.login] = review
            }
            var seen = Set<String>()
            let names = pr.reviews.map(\.reviewer.login).filter { seen.insert($0).inserted }
                .compactMap { latest[$0] }
                .filter { $0.state == .changesRequested }
                .map { viewer.isViewer($0.reviewer) ? "you" : $0.reviewer.displayName }
            return names.isEmpty ? nil : "By " + Self.someNames(names)
        }

        /// One or two names in full, or the first and how many others.
        static func someNames(_ names: [String]) -> String {
            switch names.count {
            case 0: ""
            case 1: names[0]
            case 2: "\(names[0]) and \(names[1])"
            default: "\(names[0]) and \(names.count - 1) others"
            }
        }

        /// The failed checks' names, without "failed", which the badge says: "e2e-chrome",
        /// "e2e-chrome and lint", "3 required checks".
        static func names(_ checks: [Check], kind: String) -> String {
            switch checks.count {
            case 1: checks[0].name
            case 2: "\(checks[0].name) and \(checks[1].name)"
            default: "\(checks.count) \(kind)"
            }
        }

        var reasons: [String] {
            var reasons: [String] = []
            if pr.isDraft { reasons.append("draft") }
            if let position = pr.mergeState.mergeQueuePosition { reasons.append("in the merge queue, position \(position)") }
            if hasConflicts { reasons.append(Self.conflictsReason) }
            reasons.append(contentsOf: failedRequired.map { "\($0.name) failed" })
            if hasChangesRequested { reasons.append(Self.changesRequestedReason) }
            reasons.append(contentsOf: running.map { check in
                guard let startedAt = check.startedAt else { return "\(check.name) running" }
                return "\(check.name) " + Self.runningPhrase(max(0, Int(now.timeIntervalSince(startedAt) / 60)))
            })
            if queuedCount > 0 { reasons.append("\(queuedCount) \(queuedCount == 1 ? "check" : "checks") queued") }
            reasons.append(contentsOf: failedOptional.map { "\($0.name) failed, not required" })
            if unresolvedCount > 0 { reasons.append(unresolvedReason) }
            reasons.append(contentsOf: pr.reviewRequests.map { "waiting on \($0.reviewer.handle)" })
            if pendingReviewerCount == 0 && pr.reviewDecision == .reviewRequired { reasons.append("needs a review") }
            if pr.mergeState.isBehindBase { reasons.append("behind \(pr.baseBranch)") }
            if pr.mergeState.mergeability == .unknown { reasons.append(Self.mergeabilityUnknownReason) }
            if isRequestedFromViewer { reasons.append(Self.requestedFromViewerReason) }
            return reasons
        }

        static func failedPhrase(_ checks: [Check], kind: String) -> String {
            switch checks.count {
            case 1: "\(checks[0].name) failed"
            case 2: "\(checks[0].name) and \(checks[1].name) failed"
            default: "\(checks.count) \(kind) failed"
            }
        }

        static func runningPhrase(_ minutes: Int) -> String {
            minutes < 1 ? "running under 1 min" : "running \(minutes) min"
        }
    }
}

extension StatusSentence {
    /// The status's one name, used everywhere a status is named: the badge on a list row, in a
    /// pull request's details and in its window, and the Filter popover's status values. It names the reason itself ("Merge conflicts", "Check failed"),
    /// not a kind of state. CI running and checks queued are both "Checks running". The cases
    /// are in the status sentence's precedence order, and their raw values are the filter
    /// language's status values.
    public enum Badge: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
        case draft
        case merging
        case mergeConflicts
        case checkFailed
        case changesRequested
        case running
        case failing
        case threads
        case waitingOnReview
        case needsReviewer
        case behind
        case ready
        case merged
        case closed

        /// How a badge is colored. The words carry the meaning, the color only helps.
        public enum Tone: String, Codable, Sendable, Hashable, CaseIterable {
            /// Can be merged: green.
            case positive
            /// Stopped until someone acts: red.
            case negative
            /// Something is under way: blue.
            case progress
            /// Not stopped, but something needs a look: orange.
            case attention
            /// Not in play: gray.
            case neutral
            /// Merged: purple, as GitHub shows it.
            case done
        }

        public var id: String { rawValue }

        public init(_ state: State) {
            self = switch state {
            case .merged: .merged
            case .closed: .closed
            case .draft: .draft
            case .inMergeQueue: .merging
            case .mergeConflicts: .mergeConflicts
            case .requiredChecksFailed: .checkFailed
            case .changesRequested: .changesRequested
            case .checksRunning, .checksQueued: .running
            case .optionalChecksFailed: .failing
            case .threadsUnresolved: .threads
            case .waitingOnReviewers: .waitingOnReview
            case .needsReview: .needsReviewer
            case .behindBase: .behind
            case .readyToMerge: .ready
            }
        }

        /// The status's name, the same wherever it shows.
        public var name: String {
            switch self {
            case .draft: "Draft"
            case .merging: "In merge queue"
            case .mergeConflicts: "Merge conflicts"
            case .checkFailed: "Check failed"
            case .changesRequested: "Changes requested"
            case .running: "Checks running"
            case .failing: "Optional check failed"
            case .threads: "Threads unresolved"
            case .waitingOnReview: "Waiting on review"
            case .needsReviewer: "Needs a reviewer"
            case .behind: "Behind base"
            case .ready: "Ready to merge"
            case .merged: "Merged"
            case .closed: "Closed"
            }
        }

        /// When a pull request has this status, for a tooltip.
        public var meaning: String {
            switch self {
            case .draft: "A draft, not ready for review"
            case .merging: "Queued to merge"
            case .mergeConflicts: "The branch conflicts with its base"
            case .checkFailed: "A required check failed"
            case .changesRequested: "A reviewer asked for changes"
            case .running: "CI is running or queued"
            case .failing: "A check that is not required failed"
            case .threads: "Review threads are open"
            case .waitingOnReview: "A reviewer was asked and has not answered"
            case .needsReviewer: "A review is needed and nobody has been asked"
            case .behind: "The base branch has moved on"
            case .ready: "Nothing stands in the way"
            case .merged: "Merged"
            case .closed: "Closed without merging"
            }
        }

        public var tone: Tone {
            switch self {
            case .ready: .positive
            case .mergeConflicts, .checkFailed, .changesRequested: .negative
            case .running, .merging: .progress
            case .failing, .threads, .waitingOnReview, .needsReviewer, .behind: .attention
            case .draft, .closed: .neutral
            case .merged: .done
            }
        }

        /// The statuses in order of urgency, most urgent first, for sorting and grouping a list
        /// by status (`ListSortKey.status`, `ListGroupOrder.status`). It is not the precedence,
        /// which is the cases' order and decides which one status a pull request shows: first
        /// what is blocked and needs its author, then what waits on someone else, then what is
        /// fine or parked. Every case has a place, and a test fails when one does not.
        public static let urgencyOrder: [Badge] = [
            .mergeConflicts, .checkFailed, .changesRequested, .threads, .failing, .behind,
            .needsReviewer, .waitingOnReview, .running, .ready, .merging, .draft, .merged, .closed,
        ]

        /// Where the status stands in `urgencyOrder`, 0 the most urgent.
        public var urgencyRank: Int {
            Self.urgencyOrder.firstIndex(of: self) ?? Self.urgencyOrder.count
        }

        /// The states that show this badge.
        public var states: [State] { State.allCases.filter { Badge($0) == self } }

        /// Status values the filter language took before each status named its reason. Each
        /// still reads, and means any of the statuses it was split into. Reading a filter
        /// replaces it with them, so nothing else ever sees an old value.
        public static let formerFilterValues: [String: [Badge]] = [
            "blocked": [.mergeConflicts, .checkFailed],
            "waiting": [.waitingOnReview, .needsReviewer],
        ]

        /// Status values the filter language no longer has, with nothing they became. `checking`
        /// stood for GitHub not having worked out yet whether a pull request can merge, which
        /// stopped being a status on 2026-11-29. Reading a filter leaves the value out, and a
        /// condition left with no values goes, as a condition on a retired field does
        /// (`PullRequestFilter.init(from:)`). Nothing is "checking" any more, so "is not checking"
        /// loses nothing, and "is checking" stops narrowing its set.
        public static let retiredFilterValues: Set<String> = ["checking"]
    }
}

extension StringProtocol {
    var capitalizedFirst: String {
        guard let first else { return "" }
        return first.uppercased() + dropFirst()
    }
}

extension PullRequest {
    public func statusSentence(for viewer: Viewer, now: Date) -> StatusSentence {
        StatusSentence(pullRequest: self, viewer: viewer, now: now)
    }
}
