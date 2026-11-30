import Foundation

// The main window: what its list rows and details pane show, worked out without SwiftUI. Kinds
// of file come from the pull request window's rule (`PullRequestFileKind`), called and not
// copied, so both count a file the same way. It began as the `listAndDetailsWindow`
// experiment; see `planning/experiments/listAndDetailsWindow.md`.

// MARK: - Time in status

/// How long a pull request has had its current status, and what that time is counted from.
///
/// The index keeps no history of statuses, so the start is worked out from the facts that
/// make the status: the failed check's finish, the oldest pending review request, the latest
/// approval, and so on. Where no fact dates the status, such as merge conflicts, it counts from
/// the last push, and `isEstimate` says so.
public struct ListAndDetailsTimeInStatus: Sendable, Hashable {
    /// When the status began, as far as the facts say. Never after `now`.
    public var since: Date
    /// What `since` is: "since e2e-chrome failed".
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
    public static func of(_ pullRequest: PullRequest, status: StatusSentence, now: Date) -> ListAndDetailsTimeInStatus {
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
        let opened = ListAndDetailsTimeInStatus(since: clamp(pr.createdAt), basis: "since it was opened")

        switch status.badge {
        case .merged:
            return pr.mergedAt.map { .init(since: clamp($0), basis: "since it was merged") } ?? lastPush()
        case .closed:
            return pr.closedAt.map { .init(since: clamp($0), basis: "since it was closed") } ?? lastPush()
        case .draft:
            if let converted = lastEvent([.convertedToDraft]) {
                return .init(since: clamp(converted), basis: "since it became a draft")
            }
            return .init(since: clamp(pr.createdAt), basis: "since it was opened as a draft")
        case .merging:
            return lastEvent([.addedToMergeQueue]).map { .init(since: clamp($0), basis: "since it joined the merge queue") } ?? lastPush()
        case .checkFailed, .failing:
            let required = status.badge == .checkFailed
            let failed = pr.checks.filter { $0.state == .failed && $0.isRequired == required }
            if let first = failed.compactMap({ check in check.finishedAt.map { (check, $0) } }).min(by: { $0.1 < $1.1 }) {
                return .init(since: clamp(first.1), basis: "since \(first.0.name) failed")
            }
            return lastPush()
        case .running:
            let waiting = pr.checks.filter { !$0.state.isFinished }
            if let started = waiting.compactMap(\.startedAt).min() {
                return .init(since: clamp(started), basis: "since the first check started")
            }
            return lastPush()
        case .changesRequested:
            if let review = pr.reviews.filter({ $0.state == .changesRequested }).max(by: { $0.submittedAt < $1.submittedAt }) {
                return .init(since: clamp(review.submittedAt), basis: "since \(review.reviewer.displayName) asked for changes")
            }
            return lastPush()
        case .threads:
            let started = pr.reviewThreads.filter { !$0.isResolved }.compactMap { $0.comments.first?.createdAt }.min()
            return started.map { .init(since: clamp($0), basis: "since the oldest open thread started") } ?? lastPush()
        case .waitingOnReview:
            if let asked = pr.reviewRequests.map(\.requestedAt).min() {
                return .init(since: clamp(asked), basis: "since the first review was asked for")
            }
            return lastPush()
        case .needsReviewer:
            return lastEvent([.readyForReview]).map { .init(since: clamp($0), basis: "since it was marked ready for review") } ?? opened
        case .ready:
            // Ready from the last of what made it ready: an approval, a check finishing, or
            // being marked ready for review.
            var latest: (Date, String)?
            func consider(_ date: Date?, _ basis: String) {
                guard let date else { return }
                if latest == nil || date > latest!.0 { latest = (date, basis) }
            }
            let approval = pr.reviews.filter { $0.state == .approved }.max { $0.submittedAt < $1.submittedAt }
            consider(approval?.submittedAt, "since \(approval?.reviewer.displayName ?? "a reviewer") approved")
            consider(pr.checks.compactMap(\.finishedAt).max(), "since the last check finished")
            consider(lastEvent([.readyForReview]), "since it was marked ready for review")
            if let latest { return .init(since: clamp(latest.0), basis: latest.1) }
            return opened
        case .mergeConflicts, .behind:
            return lastPush()
        }
    }
}

/// A length of time as the badge's hover readout and the details pane write it: "under 1 min", "12 min", "5 h", "3 d", "2 w".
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

// MARK: - The badge

/// The status badge on a row: the status only, such as "Ready" or "Conflicts". The time in
/// the status is in the badge's hover readout and the details pane, not on the badge: the owner
/// found it did not work there (2026-11-29). Most names are the status's full name
/// (`StatusSentence.Badge.name`). Three are shorter, where the short one reads as well alone.
public enum ListAndDetailsBadge {
    public static func shortName(_ badge: StatusSentence.Badge) -> String {
        switch badge {
        case .mergeConflicts: "Conflicts"
        case .needsReviewer: "No reviewer"
        case .ready: "Ready"
        default: badge.name
        }
    }
}

// MARK: - The pill of lines changed by kind

/// One segment of a row's pill: a kind of file and its lines added and removed.
public struct ListAndDetailsPillSegment: Sendable, Hashable, Identifiable {
    public var kind: PullRequestFileKind
    public var additions: Int
    public var deletions: Int

    public var id: PullRequestFileKind { kind }

    public init(kind: PullRequestFileKind, additions: Int, deletions: Int) {
        self.kind = kind
        self.additions = additions
        self.deletions = deletions
    }

    /// How a segment is written, from the fullest form to the shortest. The list tries each in
    /// turn and takes the first that fits its column, so the pill is shortened by this rule and
    /// never clipped.
    public enum Form: CaseIterable, Sendable {
        /// "App +1420/−1388".
        case full
        /// Numbers of a thousand or more in thousands: "App +1.4k/−1.4k".
        case shortNumbers
        /// The label's first letter and short numbers: "A +1.4k/−1.4k".
        case initial
    }

    public func label(_ form: Form) -> String {
        form == .initial ? String(kind.title.prefix(1)) : kind.title
    }

    public func added(_ form: Form) -> String { "+" + Self.number(additions, form) }
    public func removed(_ form: Form) -> String { "\u{2212}" + Self.number(deletions, form) }

    /// The whole segment as the row writes it, for tests and VoiceOver: "App +128/−80".
    public func text(_ form: Form) -> String { "\(label(form)) \(added(form))/\(removed(form))" }

    static func number(_ value: Int, _ form: Form) -> String {
        guard form != .full, value >= 1000 else { return "\(value)" }
        let thousands = Double(value) / 1000
        if thousands >= 10 { return "\(Int(thousands.rounded()))k" }
        let tenths = (thousands * 10).rounded() / 10
        return tenths == tenths.rounded() ? "\(Int(tenths))k" : String(format: "%.1fk", tenths)
    }

    /// One segment per kind with lines changed, in the order of `PullRequestFileKind.allCases`.
    /// A kind whose files changed no lines, such as only binary files, is left out.
    public static func segments(_ files: [ChangedFile]) -> [ListAndDetailsPillSegment] {
        PullRequestKindTotal.totals(files)
            .filter { $0.additions + $0.deletions > 0 }
            .map { ListAndDetailsPillSegment(kind: $0.kind, additions: $0.additions, deletions: $0.deletions) }
    }
}

// MARK: - A row of the list

/// Everything one row of the list shows, always three lines: the title with its badge, who and
/// where, and the lines changed by kind of file.
public struct ListAndDetailsRow: Sendable, Hashable, Identifiable {
    public var id: PullRequest.ID
    /// Line one: the title, which the row cuts at one line.
    public var title: String
    public var badge: StatusSentence.Badge
    /// "Ready".
    public var badgeText: String
    /// "5 h", for the badge's hover readout.
    public var timeText: String
    public var timeInStatus: ListAndDetailsTimeInStatus
    /// That GitHub has not said yet whether it can merge, for the badge's hover readout.
    public var mergeabilityNote: String?
    /// Line two: "acme/api #4790 · Lee Chen".
    public var whoAndWhere: String
    /// Line three. Empty when no lines changed, and the row says so in its place.
    public var segments: [ListAndDetailsPillSegment]

    /// What line three says when no file changed any line.
    public static let noLinesChanged = "No lines changed"

    /// What line two leaves out because a group's heading already says it.
    public enum Omitted: Sendable, Hashable {
        case nothing
        /// Grouped by repository: "#4790 · Lee Chen".
        case repository
        /// Grouped by author: "acme/api #4790".
        case author
    }

    public init(pullRequest pr: PullRequest, status: StatusSentence, now: Date, repositoryName: String? = nil,
                authorName: String? = nil, omitting omitted: Omitted = .nothing) {
        let time = ListAndDetailsTimeInStatus.of(pr, status: status, now: now)
        id = pr.id
        title = pr.title
        badge = status.badge
        timeInStatus = time
        badgeText = ListAndDetailsBadge.shortName(status.badge)
        mergeabilityNote = status.mergeabilityNote
        timeText = ListAndDetailsDuration.text(time.seconds(now: now))
        let repository = repositoryName ?? pr.repository.fullName
        let author = ListAndDetailsRow.author(pr, name: authorName)
        whoAndWhere = switch omitted {
        case .nothing: "\(repository) #\(pr.number) \u{00B7} \(author)"
        case .repository: "#\(pr.number) \u{00B7} \(author)"
        case .author: "\(repository) #\(pr.number)"
        }
        segments = ListAndDetailsPillSegment.segments(pr.files)
    }

    /// The author's name, or the shorthand given for it. The index does not say whom an agent
    /// works for, so an agent is named as itself.
    static func author(_ pr: PullRequest, name: String?) -> String {
        name ?? pr.author.displayName
    }
}

// MARK: - Where it changes

/// One folder of "Where it changes": its path, its lines, and how many files.
public struct ListAndDetailsFolder: Sendable, Hashable, Identifiable {
    public var path: String
    public var additions: Int
    public var deletions: Int
    public var files: Int

    public var id: String { path }

    public init(path: String, additions: Int, deletions: Int, files: Int) {
        self.path = path
        self.additions = additions
        self.deletions = deletions
        self.files = files
    }

    /// The folders, as the rail lists them: the most lines changed first, then by path. Files at
    /// the top of the repository are one folder, "Top level".
    public static func folders(_ files: [ChangedFile]) -> [ListAndDetailsFolder] {
        PullRequestFileFolder.group(files)
            .map { ListAndDetailsFolder(path: $0.title, additions: $0.additions, deletions: $0.deletions, files: $0.files.count) }
            .sorted { lhs, rhs in
                let left = lhs.additions + lhs.deletions, right = rhs.additions + rhs.deletions
                if left != right { return left > right }
                return lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending
            }
    }

    /// The first `limit` folders, and how many more there are.
    public static func shown(_ files: [ChangedFile], limit: Int = 4) -> (folders: [ListAndDetailsFolder], more: Int) {
        let all = folders(files)
        return (Array(all.prefix(limit)), max(0, all.count - limit))
    }

    /// "5 more folders", "1 more folder", or nil.
    public static func moreText(_ more: Int) -> String? {
        more <= 0 ? nil : "\(more) more \(more == 1 ? "folder" : "folders")"
    }
}

// MARK: - The description

/// What the details pane shows of a description: its text without the images, which sit on the
/// rail as small copies, and the images themselves.
public struct ListAndDetailsDescription: Sendable, Hashable {
    public struct Image: Sendable, Hashable, Identifiable {
        public var alt: String
        public var url: String
        public var id: String { url + "\u{0}" + alt }

        /// The copy's caption: the alt text, or "Image" with none.
        public var caption: String { alt.isEmpty ? "Image" : alt }
    }

    /// The description's blocks, images left out.
    public var blocks: [MarkdownBlock]
    public var images: [Image]

    public init(body: String) {
        let parsed = MarkdownBlock.parse(body)
        var blocks: [MarkdownBlock] = []
        var images: [Image] = []
        for block in parsed {
            if case .image(let alt, let url) = block {
                images.append(Image(alt: alt, url: url))
            } else {
                blocks.append(block)
            }
        }
        self.blocks = blocks
        self.images = images
    }

    /// True when there is no text to show. A description of only images has none.
    public var hasText: Bool { !blocks.isEmpty }

    /// What the pane says in place of an empty description.
    public static let emptyText = "No description provided."
}

// MARK: - The rail's cards

/// The Code Change card: lines and files by kind, then all of them.
public struct ListAndDetailsCodeChange: Sendable, Hashable {
    public var kinds: [PullRequestKindTotal]
    public var additions: Int
    public var deletions: Int
    public var files: Int

    public init(_ files: [ChangedFile]) {
        kinds = PullRequestKindTotal.totals(files)
        additions = files.reduce(0) { $0 + $1.additions }
        deletions = files.reduce(0) { $0 + $1.deletions }
        self.files = files.count
    }
}

/// The Status card's lines: the status with its time, the checks, and the review.
public struct ListAndDetailsStatusCard: Sendable, Hashable {
    /// The status's full name, such as "Ready to merge".
    public var name: String
    /// "5 h".
    public var time: String
    /// "19 passed", "2 failed, 17 passed", "3 running", "None".
    public var checks: String
    /// The checks' tone: failed, running, or all well.
    public var checksTone: Tone
    /// "Approved by Ada Park", "Changes requested", "Waiting on 2", "Nobody yet".
    public var review: String
    public var reviewTone: Tone
    /// That GitHub has not said yet whether it can merge, or nil.
    public var mergeabilityNote: String?

    public enum Tone: String, Sendable, Hashable {
        case positive, negative, progress, neutral
    }

    public init(pullRequest pr: PullRequest, status: StatusSentence, now: Date) {
        name = status.badge.name
        mergeabilityNote = status.mergeabilityNote
        time = ListAndDetailsDuration.text(ListAndDetailsTimeInStatus.of(pr, status: status, now: now).seconds(now: now))

        let failed = pr.checks.count { $0.state == .failed }
        let running = pr.checks.count { !$0.state.isFinished }
        let passed = pr.checks.count { $0.state == .passed }
        var parts: [String] = []
        if failed > 0 { parts.append("\(failed) failed") }
        if running > 0 { parts.append("\(running) running") }
        if passed > 0 { parts.append("\(passed) passed") }
        checks = parts.isEmpty ? "None" : parts.joined(separator: ", ")
        checksTone = failed > 0 ? .negative : running > 0 ? .progress : passed > 0 ? .positive : .neutral

        // The latest review of each reviewer counts, as GitHub counts them.
        var latest: [String: Review] = [:]
        for review in pr.reviews.sorted(by: { $0.submittedAt < $1.submittedAt }) where review.state != .commented {
            latest[review.reviewer.login] = review
        }
        let approvals = latest.values.filter { $0.state == .approved }.sorted { $0.submittedAt < $1.submittedAt }
        if latest.values.contains(where: { $0.state == .changesRequested }) {
            (review, reviewTone) = ("Changes requested", .negative)
        } else if let first = approvals.first {
            let more = approvals.count - 1
            (review, reviewTone) = ("Approved by \(first.reviewer.displayName)" + (more > 0 ? " +\(more)" : ""), .positive)
        } else if !pr.reviewRequests.isEmpty {
            (review, reviewTone) = ("Waiting on \(pr.reviewRequests.count)", .progress)
        } else {
            (review, reviewTone) = ("Nobody yet", .neutral)
        }
    }
}

/// The list's header line under its name: "14 pull requests".
public enum ListAndDetailsHeader {
    public static func count(_ count: Int) -> String {
        "\(count) pull \(count == 1 ? "request" : "requests")"
    }
}
