import Foundation

// The main window: what its list rows and details pane show, worked out without SwiftUI. Kinds
// of file come from the pull request window's rule (`PullRequestFileKind`), called and not
// copied, so both count a file the same way. It began as the `listAndDetailsWindow`
// experiment; see `planning/experiments/listAndDetailsWindow.md`.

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

/// A length of time as the states' hover readout and the details pane write it: "under 1 min", "12 min", "5 h", "3 d", "2 w".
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

/// Everything one row of the list shows, always three lines: the title, who and where, and the
/// lines changed by kind of file, with the four states at the right where the status badge was.
public struct ListAndDetailsRow: Sendable, Hashable, Identifiable {
    public var id: PullRequest.ID
    /// Line one: the title, which the row cuts at one line.
    public var title: String
    /// Status, merge, review and checks.
    public var states: PullRequestStates
    /// "5 h", how long it has had its status, for the states' hover readout.
    public var timeText: String
    public var timeInStatus: ListAndDetailsTimeInStatus
    /// The target branch, for the hover readout's word on merge: "Behind main".
    public var baseBranch: String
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

    public init(pullRequest pr: PullRequest, states: PullRequestStates, now: Date, repositoryName: String? = nil,
                authorName: String? = nil, omitting omitted: Omitted = .nothing) {
        let time = ListAndDetailsTimeInStatus.of(pr, status: states.status, now: now)
        id = pr.id
        title = pr.title
        self.states = states
        timeInStatus = time
        timeText = ListAndDetailsDuration.text(time.seconds(now: now))
        baseBranch = pr.baseBranch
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

/// The Status card's lines: the four states, each with a name and its value, as the row shows
/// them, with what the row leaves to its hover readout.
public struct ListAndDetailsStatusCard: Sendable, Hashable {
    public var states: PullRequestStates
    /// "In merge queue, position 2 for 5 h", "Open for 3 d".
    public var status: String
    /// "Conflicts with main", "Behind main", or "Not open" for a merged or closed one.
    public var merge: String
    /// "Review required, requested from you".
    public var review: String
    /// "2 running, 1 failed, 107 passed".
    public var checks: String
    /// "3 skipped, 1 cancelled", or nil.
    public var otherChecks: String?

    public init(pullRequest pr: PullRequest, states: PullRequestStates, now: Date) {
        self.states = states
        let time = ListAndDetailsDuration.text(ListAndDetailsTimeInStatus.of(pr, status: states.status, now: now).seconds(now: now))
        status = "\(states.statusText) for \(time)"
        merge = states.merge.map { ListAndDetailsStatusCard.mergeWords($0, base: pr.baseBranch) } ?? PullRequestStates.noMergeName
        review = states.reviewText
        checks = states.checks.text
        otherChecks = states.checks.otherText
    }

    /// The merge state with the branch it is about: "Conflicts with main", "Behind main",
    /// "Clean", "Unknown".
    public static func mergeWords(_ merge: PullRequestStates.Merge, base: String) -> String {
        switch merge {
        case .conflicts: "Conflicts with \(base)"
        case .behind: "Behind \(base)"
        case .clean, .unknown: merge.name
        }
    }
}

/// The list's header line under its name: "14 pull requests".
public enum ListAndDetailsHeader {
    public static func count(_ count: Int) -> String {
        "\(count) pull \(count == 1 ? "request" : "requests")"
    }
}
