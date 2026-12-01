import Foundation

// What the pull request window's header and lenses show, worked out without SwiftUI, from what
// the index already holds. Where the index holds little for a lens, the lens shows what there is.

// MARK: - The header's facts

/// A fact in the pull request window's header, with its name drawn over it so a symbol is never
/// read alone (Figma row F.14). The names are the list's columns' (`PullRequestTableColumn`), the
/// bundles split, and the values are the row's (`PullRequestTableRow`).
public enum PullRequestWindowFact: String, Sendable, Hashable, CaseIterable, Identifiable {
    case opened
    case reviewers
    case status
    case merge
    case review
    case checks

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .opened: "Opened"
        case .reviewers: "Reviewers"
        case .status: "Status"
        case .merge: "Merge"
        case .review: "Review"
        case .checks: "Checks"
        }
    }

    /// The list's column the fact is in, whose title names it.
    public var column: PullRequestTableColumn {
        switch self {
        case .opened: .opened
        case .reviewers: .reviewers
        case .status, .merge: .statusAndMerge
        case .review: .reviewAndComments
        case .checks: .checksAndLastPush
        }
    }

    /// The facts a row has: all six, less Merge once it is merged or closed, as the row leaves
    /// merge out then.
    public static func facts(of row: PullRequestTableRow) -> [PullRequestWindowFact] {
        allCases.filter { $0 != .merge || row.states.merge != nil }
    }
}

// MARK: - Checks

/// The Checks lens: every check on the latest commit, running first, then failed, then passed,
/// "the order of how likely they are to change soon", then those cancelled and skipped. Within
/// each, the order the index holds them in, which is GitHub's.
public enum PullRequestWindowChecks {
    /// The order the states are listed in.
    public static let order: [CheckState] = [.running, .queued, .failed, .passed, .cancelled, .skipped]

    public static func ordered(_ checks: [Check]) -> [Check] {
        order.flatMap { state in checks.filter { $0.state == state } }
    }

    /// How a check's state reads and is colored: the filter language's words where it has them.
    public static func tone(of state: CheckState) -> PullRequestStateTone {
        switch state {
        case .running, .queued: .attention
        case .failed: .negative
        case .passed: .positive
        case .cancelled, .skipped: .neutral
        }
    }

    public static func name(of state: CheckState) -> String {
        switch state {
        case .queued: "Queued"
        case .running: "Running"
        case .passed: "Passed"
        case .failed: "Failed"
        case .skipped: "Skipped"
        case .cancelled: "Cancelled"
        }
    }

    /// How long it ran, "1m 5s", or how long it has been running, "running for 3m", or nil where
    /// the index has no times.
    public static func timeText(_ check: Check, now: Date) -> String? {
        if let duration = check.duration { return durationText(duration) }
        if !check.state.isFinished, let started = check.startedAt {
            return "running for " + durationText(now.timeIntervalSince(started))
        }
        return nil
    }

    /// "45s", "4m 5s", "1h 4m".
    public static func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded())
        if total < 60 { return "\(total)s" }
        let minutes = total / 60
        if minutes < 60 { return total % 60 == 0 ? "\(minutes)m" : "\(minutes)m \(total % 60)s" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

// MARK: - Conversation

/// One entry of the Conversation lens, in the order it happened.
public enum PullRequestConversationItem: Sendable, Hashable, Identifiable {
    /// A comment on the conversation, outside any thread.
    case comment(IssueComment)
    /// A submitted review, with or without a body.
    case review(Review)
    /// A conversation on one line of the diff, placed where its first comment was made.
    case thread(ReviewThread)
    /// Anything else that happened, such as a push or a label added, as one line.
    case event(TimelineEvent)

    public var id: String {
        switch self {
        case .comment(let comment): "comment:" + comment.id
        case .review(let review): "review:" + review.id
        case .thread(let thread): "thread:" + thread.id
        case .event(let event): "event:" + event.id
        }
    }

    public var date: Date {
        switch self {
        case .comment(let comment): comment.createdAt
        case .review(let review): review.submittedAt
        case .thread(let thread): thread.comments.first?.createdAt ?? .distantPast
        case .event(let event): event.occurredAt
        }
    }

    /// What a review did, in GitHub's words: "approved", "requested changes", "reviewed".
    public static func verb(of state: ReviewState) -> String {
        switch state {
        case .approved: "approved"
        case .changesRequested: "requested changes"
        case .commented: "reviewed"
        }
    }

    public static func tone(of state: ReviewState) -> PullRequestStateTone {
        switch state {
        case .approved: .positive
        case .changesRequested: .negative
        case .commented: .progress
        }
    }
}

extension PullRequest {
    /// Everything on the conversation, oldest first: comments, reviews, threads on lines, and the
    /// timeline's other events. A timeline's "commented" and "reviewed" events are left out, since
    /// the comment or review itself is there. Two things at the same moment keep that order.
    public var conversation: [PullRequestConversationItem] {
        let items: [PullRequestConversationItem] = comments.map { .comment($0) }
            + reviews.map { .review($0) }
            + reviewThreads.filter { !$0.comments.isEmpty }.map { .thread($0) }
            + timeline.filter { $0.kind != .commented && $0.kind != .reviewed }.map { .event($0) }
        return items.enumerated().sorted { lhs, rhs in
            lhs.element.date == rhs.element.date ? lhs.offset < rhs.offset : lhs.element.date < rhs.element.date
        }.map(\.element)
    }
}

// MARK: - Commits

extension Commit {
    /// The message after its subject, without the blank lines around it, or empty when the
    /// message is the subject alone.
    public var messageBody: String {
        let lines = message.split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
