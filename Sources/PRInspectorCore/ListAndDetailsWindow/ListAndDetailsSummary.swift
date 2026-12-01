import Foundation

// The main window: how long a pull request has had its status, for the states' hover readout,
// and the count under the list's name. What a row of the list shows is `PullRequestTableRow`.
// It began as the `listAndDetailsWindow` experiment; see
// `planning/experiments/listAndDetailsWindow.md`.

// MARK: - Time in status

/// How long a pull request has had its status, the first of its four states, and what that time
/// is counted from.
///
/// The index keeps no history, so the start is worked out from the timeline: when it was
/// opened, became a draft, was marked ready for review, joined the merge queue, merged or
/// closed. Where nothing dates the status, it counts from the last push, and `isEstimate` says
/// so.
public struct ListAndDetailsTimeInStatus: Sendable, Hashable {
    /// When the status began, as far as the facts say. Never after `now`.
    public var since: Date
    /// What `since` is: "since it was marked ready for review".
    public var basis: String
    /// True when no fact dates the status itself and `since` is the last push or update.
    public var isEstimate: Bool

    public init(since: Date, basis: String, isEstimate: Bool = false) {
        self.since = since
        self.basis = basis
        self.isEstimate = isEstimate
    }

    /// Seconds from `since` to `now`, never negative.
    public func seconds(now: Date) -> TimeInterval { max(0, now.timeIntervalSince(since)) }

    /// Works out when `status` began for `pullRequest`.
    public static func of(_ pullRequest: PullRequest, status: PullRequestStates.Status, now: Date) -> ListAndDetailsTimeInStatus {
        let pr = pullRequest
        func clamp(_ date: Date) -> Date { min(date, now) }
        func lastEvent(_ kinds: Set<TimelineEventKind>) -> Date? {
            pr.timeline.filter { kinds.contains($0.kind) }.map(\.occurredAt).max()
        }
        /// The last push, for a status no fact dates.
        func lastPush() -> ListAndDetailsTimeInStatus {
            if let push = lastEvent([.pushedCommits, .forcePushed, .baseChanged]) ?? pr.commits.map(\.authoredAt).max() {
                return ListAndDetailsTimeInStatus(since: clamp(push), basis: "since the last push", isEstimate: true)
            }
            return ListAndDetailsTimeInStatus(since: clamp(pr.updatedAt), basis: "since it was last updated", isEstimate: true)
        }

        switch status {
        case .merged:
            return pr.mergedAt.map { .init(since: clamp($0), basis: "since it was merged") } ?? lastPush()
        case .closed:
            return pr.closedAt.map { .init(since: clamp($0), basis: "since it was closed") } ?? lastPush()
        case .draft:
            if let converted = lastEvent([.convertedToDraft]) {
                return .init(since: clamp(converted), basis: "since it became a draft")
            }
            return .init(since: clamp(pr.createdAt), basis: "since it was opened as a draft")
        case .inMergeQueue:
            return lastEvent([.addedToMergeQueue]).map { .init(since: clamp($0), basis: "since it joined the merge queue") } ?? lastPush()
        case .open:
            if let ready = lastEvent([.readyForReview]) {
                return .init(since: clamp(ready), basis: "since it was marked ready for review")
            }
            return .init(since: clamp(pr.createdAt), basis: "since it was opened")
        }
    }
}

/// A length of time as the states' hover readout writes it: "<1 min", "12 min", "5 h", "3 d", "2 w".
public enum ListAndDetailsDuration {
    public static func text(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) h" }
        let days = hours / 24
        if days < 14 { return "\(days) d" }
        return "\(days / 7) w"
    }
}

/// The list's header line under its name: "14 pull requests".
public enum ListAndDetailsHeader {
    public static func count(_ count: Int) -> String {
        "\(count) pull \(count == 1 ? "request" : "requests")"
    }
}
