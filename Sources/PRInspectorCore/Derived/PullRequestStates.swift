import Foundation

/// Where a pull request stands, as four separate facts: its status, whether it can merge, what
/// its review rule says, and its checks. Each answers one question and has one value at a time
/// (the checks are counts), and all four are shown together. None outranks another: a draft
/// with conflicts and failed checks is a draft, with conflicts, with failed checks (Figma rows
/// F.3 and F.7).
///
/// Until 2026-11-30 a pull request had one status badge, chosen from 14 values in a fixed order
/// where the first that applied was shown. The owner, after using the app on real pull
/// requests: "it's not 'the most relevant status' by some ad hoc measure of importance, it's an
/// inspector. it should have all the deets". The badge's values still read in a saved list, as
/// the conditions closest to each (`FormerStatusValue`).
///
/// Every value comes straight from GitHub's own facts, with no weighing by the app. GitHub's
/// "Blocked" merge state is left out on purpose: GitHub reports it when a required review or
/// check is missing, which the review and checks already say, so showing it under merge would
/// say one thing twice. That is proposed and not yet answered by the owner.
///
/// Each value is a symbol and words, never color alone (`symbol`, `name`).
public struct PullRequestStates: Sendable, Hashable {
    public var status: Status
    /// Nil once the pull request is merged or closed, when whether it can merge no longer means
    /// anything.
    public var merge: Merge?
    public var review: Review
    /// A review is requested from the viewer or one of the viewer's teams. The filter language's
    /// review value `waitingOnMe`.
    public var isReviewRequestedFromViewer: Bool
    public var checks: Checks
    /// 1 is next to merge. Nil when not in a merge queue.
    public var mergeQueuePosition: Int?

    public init(status: Status, merge: Merge?, review: Review, isReviewRequestedFromViewer: Bool = false,
                checks: Checks = Checks(), mergeQueuePosition: Int? = nil) {
        self.status = status
        self.merge = merge
        self.review = review
        self.isReviewRequestedFromViewer = isReviewRequestedFromViewer
        self.checks = checks
        self.mergeQueuePosition = mergeQueuePosition
    }

    /// Reads the four states off the pull request. Nothing here reads the clock.
    public init(pullRequest pr: PullRequest, viewer: Viewer) {
        let status: Status = switch pr.state {
        case .merged: .merged
        case .closed: .closed
        case .open: pr.isDraft ? .draft : pr.mergeState.isInMergeQueue ? .inMergeQueue : .open
        }
        let merge: Merge? = switch pr.state {
        case .merged, .closed: nil
        case .open: Merge(pr.mergeState)
        }
        self.init(status: status, merge: merge, review: Review(pr.reviewDecision),
                  isReviewRequestedFromViewer: pr.state == .open && pr.isReviewRequested(from: viewer),
                  checks: Checks(pr.checks), mergeQueuePosition: pr.state == .open ? pr.mergeState.mergeQueuePosition : nil)
    }

    // MARK: Status

    /// Where the pull request is in its life. One of these, always.
    public enum Status: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
        case open
        case inMergeQueue
        case draft
        case merged
        /// Closed without merging.
        case closed

        public var id: String { rawValue }

        public var name: String {
            switch self {
            case .draft: "Draft"
            case .open: "Open"
            case .inMergeQueue: "In merge queue"
            case .merged: "Merged"
            case .closed: "Closed"
            }
        }

        public var meaning: String {
            switch self {
            case .draft: "Open as a draft, not yet ready for review"
            case .open: "Open and ready for review"
            case .inMergeQueue: "Queued to merge"
            case .merged: "Merged"
            case .closed: "Closed without merging"
            }
        }

        public var tone: PullRequestStateTone {
            switch self {
            case .draft: .neutral
            case .open: .positive
            case .inMergeQueue: .progress
            case .merged: .done
            case .closed: .negative
            }
        }
    }

    // MARK: Merge

    /// Whether git can merge the branch into its target.
    public enum Merge: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
        case clean
        /// The branch conflicts with its base.
        case conflicts
        /// It can merge, and the base branch has commits the branch lacks.
        case behind
        /// GitHub has not worked out yet whether it can merge, as just after a push. The sync
        /// asks again soon after (`GitHubSync`).
        case unknown

        public var id: String { rawValue }

        /// Conflicts first, then not known yet, then behind.
        public init(_ state: MergeState) {
            self = switch state.mergeability {
            case .conflicting: .conflicts
            case .unknown: .unknown
            case .mergeable: state.isBehindBase ? .behind : .clean
            }
        }

        public var name: String {
            switch self {
            case .clean: "Clean"
            case .conflicts: "Conflicts"
            case .behind: "Behind"
            case .unknown: "Unknown"
            }
        }

        public var meaning: String {
            switch self {
            case .clean: "Merges into its target with no conflicts"
            case .conflicts: "The branch conflicts with its target"
            case .behind: "The target branch has moved on since the branch was made"
            case .unknown: "GitHub has not said yet whether it can merge"
            }
        }

        public var tone: PullRequestStateTone {
            switch self {
            case .clean: .positive
            case .conflicts: .negative
            case .behind: .attention
            case .unknown: .neutral
            }
        }

        /// The merge state with the branch it is about: "Conflicts with main", "Behind main",
        /// "Clean", "Unknown".
        public func words(base: String) -> String {
            switch self {
            case .conflicts: "Conflicts with \(base)"
            case .behind: "Behind \(base)"
            case .clean, .unknown: name
            }
        }
    }

    /// What `merge` is called where nothing can merge any more, as in a group's heading.
    public static let noMergeName = "Not open"

    // MARK: Review

    /// What the repository's review rule says, in GitHub's words.
    public enum Review: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
        case approved
        case changesRequested
        case reviewRequired
        /// GitHub gives no decision, as when the repository requires no review.
        case noRule

        public var id: String { rawValue }

        public init(_ decision: ReviewDecision?) {
            self = switch decision {
            case .approved: .approved
            case .changesRequested: .changesRequested
            case .reviewRequired: .reviewRequired
            case nil: .noRule
            }
        }

        public var name: String {
            switch self {
            case .approved: "Approved"
            case .changesRequested: "Changes requested"
            case .reviewRequired: "Review required"
            case .noRule: "No rule"
            }
        }

        public var meaning: String {
            switch self {
            case .approved: "The review rule is met"
            case .changesRequested: "A reviewer asked for changes"
            case .reviewRequired: "The review rule asks for a review it does not have yet"
            case .noRule: "The repository has no review rule for this branch"
            }
        }

        public var tone: PullRequestStateTone {
            switch self {
            case .approved: .positive
            case .changesRequested: .negative
            case .reviewRequired: .attention
            case .noRule: .neutral
            }
        }
    }

    /// What a review requested from the signed-in person reads, beside the review's name.
    public static let requestedFromYouName = "Requested from you"

    // MARK: Checks

    /// The checks on the head commit, counted, not one verdict. Running counts queued checks
    /// too. Skipped and cancelled are counted and shown only on hovering.
    public struct Checks: Sendable, Hashable {
        public var running: Int
        public var failed: Int
        public var passed: Int
        public var skipped: Int
        public var cancelled: Int

        public init(running: Int = 0, failed: Int = 0, passed: Int = 0, skipped: Int = 0, cancelled: Int = 0) {
            self.running = running
            self.failed = failed
            self.passed = passed
            self.skipped = skipped
            self.cancelled = cancelled
        }

        public init(_ checks: [Check]) {
            self.init(running: checks.count { !$0.state.isFinished },
                      failed: checks.count { $0.state == .failed },
                      passed: checks.count { $0.state == .passed },
                      skipped: checks.count { $0.state == .skipped },
                      cancelled: checks.count { $0.state == .cancelled })
        }

        /// The filter language's checks values. A pull request has every one it has a check
        /// in, and `none` when it has no running, failed or passed check.
        public enum Value: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
            case running
            case failed
            case passed
            case none

            public var id: String { rawValue }

            public var name: String {
                switch self {
                case .running: "Running"
                case .failed: "Failed"
                case .passed: "Passed"
                case .none: "No checks"
                }
            }

            public var meaning: String {
                switch self {
                case .running: "At least one check is running or queued"
                case .failed: "At least one check failed"
                case .passed: "At least one check passed"
                case .none: "No check has run, is running or is queued"
                }
            }

            public var tone: PullRequestStateTone {
                switch self {
                case .running: .attention
                case .failed: .negative
                case .passed: .positive
                case .none: .neutral
                }
            }
        }

        /// The values it has, in the order the counts read.
        public var values: [Value] {
            let found = [(Value.running, running), (.failed, failed), (.passed, passed)].filter { $0.1 > 0 }.map(\.0)
            return found.isEmpty ? [.none] : found
        }

        /// One count as it reads: "2 running".
        public struct Count: Sendable, Hashable, Identifiable {
            public var value: Value
            public var count: Int
            public var id: Value { value }
            public var text: String { "\(count) \(value.rawValue)" }
        }

        /// The counts that are not zero, running first, then failed, then passed: "the order of
        /// how likely they are to change soon", in the owner's words. Empty when there are none.
        public var counts: [Count] {
            [Count(value: .running, count: running), Count(value: .failed, count: failed), Count(value: .passed, count: passed)]
                .filter { $0.count > 0 }
        }

        /// "2 running, 1 failed, 107 passed", or "No checks".
        public var text: String {
            counts.isEmpty ? Value.none.name : counts.map(\.text).joined(separator: ", ")
        }

        /// "3 skipped, 1 cancelled", or nil when there are none.
        public var otherText: String? {
            let parts = [(skipped, "skipped"), (cancelled, "cancelled")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }

        /// Which counts are not zero, as one key for sorting and grouping, so every pull request
        /// is in one group and the group's name says everything its checks have: "Running,
        /// failed", "Passed", "No checks". The order follows the counts': any running first, then
        /// any failed, then any passed.
        public var mix: Mix { Mix(hasRunning: running > 0, hasFailed: failed > 0, hasPassed: passed > 0) }

        public struct Mix: Sendable, Hashable, CaseIterable {
            public var hasRunning: Bool
            public var hasFailed: Bool
            public var hasPassed: Bool

            /// Every mix, in order.
            public static let allCases: [Mix] = [true, false].flatMap { running in
                [true, false].flatMap { failed in
                    [true, false].map { passed in Mix(hasRunning: running, hasFailed: failed, hasPassed: passed) }
                }
            }

            /// Where it stands in `allCases`, 0 first.
            public var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

            var values: [Value] {
                let found = [(Value.running, hasRunning), (.failed, hasFailed), (.passed, hasPassed)].filter(\.1).map(\.0)
                return found.isEmpty ? [.none] : found
            }

            /// "running-failed", "none".
            public var key: String { values.map(\.rawValue).joined(separator: "-") }

            /// "Running, failed", "No checks".
            public var name: String {
                guard values != [.none] else { return Value.none.name }
                return values.map(\.rawValue).joined(separator: ", ").capitalizedFirst
            }
        }
    }

    // MARK: Plain words

    /// The four states in one line, for the command line and a row's accessibility label:
    /// "Open · Conflicts · Review required, requested from you · 2 running, 1 failed, 107 passed".
    public var text: String {
        var parts = [statusText]
        if let merge { parts.append(merge.name) }
        parts.append(reviewText)
        parts.append(checks.text)
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "In merge queue, position 2", or the status's name.
    public var statusText: String {
        if status == .inMergeQueue, let mergeQueuePosition { return "\(status.name), position \(mergeQueuePosition)" }
        return status.name
    }

    /// "Review required, requested from you", or the review's name.
    public var reviewText: String {
        isReviewRequestedFromViewer ? "\(review.name), \(Self.requestedFromYouName.lowercased())" : review.name
    }
}

/// How a state is colored. The words carry the meaning, and the color only helps.
public enum PullRequestStateTone: String, Codable, Sendable, Hashable, CaseIterable {
    /// Green.
    case positive
    /// Red.
    case negative
    /// Blue: under way, out of the author's hands.
    case progress
    /// Orange: not stopped, but something needs a look or may change soon.
    case attention
    /// Gray, drawn as an empty circle: nothing to say, or not known.
    case neutral
    /// Purple, as GitHub shows a merge.
    case done

    /// The symbol drawn before a state's words: a filled circle in the tone's color, or an empty
    /// one for a neutral state.
    public var symbol: String { self == .neutral ? "\u{25CB}" : "\u{25CF}" }
}

extension StringProtocol {
    var capitalizedFirst: String {
        guard let first else { return "" }
        return first.uppercased() + dropFirst()
    }
}

extension PullRequest {
    public func states(for viewer: Viewer) -> PullRequestStates {
        PullRequestStates(pullRequest: self, viewer: viewer)
    }
}
