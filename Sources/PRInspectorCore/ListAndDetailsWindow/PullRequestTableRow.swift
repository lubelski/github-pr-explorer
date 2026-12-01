import CoreGraphics
import Foundation

// The main window's list as a table of tall rows (Figma rows F.7, F.11 and F.13): its columns,
// what a click on a column's header does to the list's sort, and what each row's cells show,
// worked out without SwiftUI.

// MARK: - The columns

/// A column of the list, in the order F.7 draws them. Status sits beside merge, review beside
/// the comment total, and the checks beside the last push: the bundles are proposed and not yet
/// answered by the owner.
public enum PullRequestTableColumn: String, CaseIterable, Sendable, Identifiable {
    case pullRequest
    case size
    case opened
    case reviewers
    case statusAndMerge
    case reviewAndComments
    case checksAndLastPush

    public var id: String { rawValue }

    /// The header's title.
    public var title: String {
        switch self {
        case .pullRequest: "Pull Request"
        case .size: "Size"
        case .opened: "Opened"
        case .reviewers: "Reviewers"
        case .statusAndMerge: "Status \u{00B7} Merge"
        case .reviewAndComments: "Review \u{00B7} Comments"
        case .checksAndLastPush: "Checks \u{00B7} Last Push"
        }
    }

    /// The sort key a click on the column's header sets, or nil where the list has no sort by
    /// what the column shows. A bundle sorts by its first value.
    public var sortKey: ListSortKey? {
        switch self {
        case .pullRequest, .reviewers: nil
        case .size: .size
        case .opened: .created
        case .statusAndMerge: .status
        case .reviewAndComments: .review
        case .checksAndLastPush: .checks
        }
    }

    /// The column that shows a sort key, for the header's sort indicator. Nil for a key no
    /// column shows, such as Updated.
    public static func showing(_ key: ListSortKey) -> PullRequestTableColumn? {
        allCases.first { $0.sortKey == key }
    }

    // MARK: Turning columns off

    /// Whether a person can turn the column off. The Pull Request column always shows: it holds
    /// what a row is, and it is the one that takes what the window gives or takes away.
    public var canBeTurnedOff: Bool { self != .pullRequest }

    /// The columns a list can turn off, in the table's order.
    public static var canBeTurnedOff: [PullRequestTableColumn] { allCases.filter(\.canBeTurnedOff) }

    /// The names of the columns a list can turn off, as the file, the command line and MCP
    /// write them, for help text.
    public static var turnedOffNames: String { canBeTurnedOff.map(\.rawValue).joined(separator: ", ") }

    /// The columns in the table's order, in plain words: "Size", "Size and Opened", "Size,
    /// Opened and Reviewers".
    public static func words(_ columns: Set<PullRequestTableColumn>) -> String {
        let titles = allCases.filter(columns.contains).map(\.title)
        guard let last = titles.last else { return "" }
        return titles.count == 1 ? last : titles.dropLast().joined(separator: ", ") + " and " + last
    }

    /// One item of the menu on the table's header, which lists every column with a check
    /// (Figma row F.6, cell B). The Pull Request column is in it, checked and turned off, so
    /// the menu shows what it cannot do.
    public struct MenuItem: Sendable, Hashable, Identifiable {
        public var column: PullRequestTableColumn
        public var isShown: Bool
        public var isEnabled: Bool

        public var id: PullRequestTableColumn { column }
        public var title: String { column.title }

        /// The tooltip of the one item that is turned off.
        public var help: String? { isEnabled ? nil : "The Pull Request column always shows" }
    }

    /// The header's menu for a list with `hidden` turned off: every column, in the table's order.
    public static func menuItems(hidden: Set<PullRequestTableColumn>) -> [MenuItem] {
        allCases.map { MenuItem(column: $0, isShown: !hidden.contains($0), isEnabled: $0.canBeTurnedOff) }
    }
}

extension ListArrangement {
    /// The arrangement with `column` turned on or off. The Pull Request column always shows, so
    /// turning it off changes nothing. The columns are part of the list's arrangement, so on a
    /// saved list a change to them is a trial until saved, as a sort from the header is.
    public func showing(_ column: PullRequestTableColumn, _ isShown: Bool) -> ListArrangement {
        guard column.canBeTurnedOff else { return self }
        var next = self
        if isShown { next.hiddenColumns.remove(column) } else { next.hiddenColumns.insert(column) }
        return next
    }

    /// Whether the list shows `column`.
    public func shows(_ column: PullRequestTableColumn) -> Bool {
        !hiddenColumns.contains(column)
    }

    /// The arrangement after a click on the header of the column that sorts by `key`, as a Mac
    /// table sorts: the key becomes the first sort level, in its usual direction, and the levels
    /// that were there follow it, without it. A click on the column already first turns its
    /// direction around. The grouping and the columns stay. It is the list's one sort, the view
    /// editor's, so on a saved list it is a trial until saved.
    public func sortedFromHeader(by key: ListSortKey) -> ListArrangement {
        var next = self
        if let first = sortLevels.first, first.by == key {
            next.sortLevels[0].direction = first.direction == .descending ? .ascending : .descending
        } else {
            next.sortLevels = [ListSortLevel(key)] + sortLevels.filter { $0.by != key }
        }
        return next
    }
}

// MARK: - Reviewers

/// Where one reviewer stands, in GitHub's own words.
public enum PullRequestReviewerState: String, Sendable, Hashable, CaseIterable {
    case changesRequested
    case approved
    case commented
    /// Asked, and has not reviewed since. GitHub drops a request once its reviewer reviews, and
    /// a person asked again shows as asked.
    case requested

    public var name: String {
        switch self {
        case .changesRequested: "Changes requested"
        case .approved: "Approved"
        case .commented: "Commented"
        case .requested: "Requested"
        }
    }

    public var tone: PullRequestStateTone {
        switch self {
        case .changesRequested: .negative
        case .approved: .positive
        case .commented: .progress
        case .requested: .neutral
        }
    }
}

/// What a face is drawn from, where the index has no picture: a person's initials on a color
/// chosen by their login, so the same person has the same face everywhere, or a team's mark.
public struct PullRequestFace: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case person
        /// A team: drawn square, as GitHub draws a team.
        case team
    }

    public var kind: Kind
    /// One or two capital letters.
    public var initials: String
    /// Which of the faces' colors, `0..<colorCount`.
    public var colorIndex: Int

    public static let colorCount = 8

    public init(person: Person) {
        kind = .person
        initials = Self.initials(name: person.displayName, login: person.login)
        colorIndex = Self.colorIndex(person.login)
    }

    public init(team: Team) {
        kind = .team
        initials = Self.initials(name: team.slug, login: team.slug)
        colorIndex = Self.colorIndex(team.handle)
    }

    /// "AP" for Ada Park, the first and last words of a name; else the first two parts of a
    /// login: "DU" for deps-update-bot, "T" for tomwhite.
    static func initials(name: String, login: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        if words.count > 1, let first = words.first?.first, let last = words.last?.first {
            return String([first, last]).uppercased()
        }
        let firsts = login.split { "-_.".contains($0) }.prefix(2).compactMap(\.first)
        return firsts.isEmpty ? "?" : String(firsts).uppercased()
    }

    /// The same for the same text on every Mac and every launch, which `Hasher` is not.
    static func colorIndex(_ text: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in text.lowercased().utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return Int(hash % UInt32(colorCount))
    }
}

/// One person or team on a pull request's reviewers: asked to review, or who has reviewed.
public struct PullRequestReviewer: Sendable, Hashable, Identifiable {
    public enum Who: Sendable, Hashable {
        case person(Person)
        case team(Team)
    }

    public var who: Who
    /// A person's login or its shorthand, or a team's handle.
    public var name: DisplayName
    public var state: PullRequestReviewerState
    public var face: PullRequestFace
    /// The person's profile or the team's page on GitHub.
    public var address: URL

    public var id: String {
        switch who {
        case .person(let person): "person:" + person.login.lowercased()
        case .team(let team): "team:" + team.handle.lowercased()
        }
    }

    public var isTeam: Bool { if case .team = who { true } else { false } }

    /// Everyone asked to review or who has reviewed, the pull request's author left out: those
    /// who asked for changes, then who approved, then who commented, each in the order of their
    /// first review, then the people asked and the teams asked, in GitHub's order. A person's
    /// state is their last approval or request for changes, so a comment after an approval
    /// leaves it approved, as GitHub's own list of reviewers shows it.
    public static func of(_ pr: PullRequest, shorthands: Shorthands = .none) -> [PullRequestReviewer] {
        var askedPeople: [Person] = []
        var askedTeams: [Team] = []
        for request in pr.reviewRequests {
            switch request.reviewer {
            case .person(let person):
                if !askedPeople.contains(where: { $0.login.lowercased() == person.login.lowercased() }) { askedPeople.append(person) }
            case .team(let team):
                if !askedTeams.contains(where: { $0.isSameTeam(as: team) }) { askedTeams.append(team) }
            }
        }
        let asked = Set(askedPeople.map { $0.login.lowercased() })
        let author = pr.author.login.lowercased()

        var order: [String] = []
        var reviewed: [String: (person: Person, state: PullRequestReviewerState)] = [:]
        for review in pr.reviews.sorted(by: { $0.submittedAt < $1.submittedAt }) {
            let key = review.reviewer.login.lowercased()
            guard key != author, !asked.contains(key) else { continue }
            let state: PullRequestReviewerState = switch review.state {
            case .approved: .approved
            case .changesRequested: .changesRequested
            case .commented: .commented
            }
            if let earlier = reviewed[key] {
                if state != .commented { reviewed[key] = (earlier.person, state) }
            } else {
                order.append(key)
                reviewed[key] = (review.reviewer, state)
            }
        }

        func person(_ person: Person, _ state: PullRequestReviewerState) -> PullRequestReviewer {
            PullRequestReviewer(who: .person(person), name: shorthands.name(forLogin: person.login), state: state,
                                face: PullRequestFace(person: person), address: GitHubAddress.person(person))
        }
        let haveReviewed = order.compactMap { reviewed[$0] }.map { person($0.person, $0.state) }
        let ranked = [PullRequestReviewerState.changesRequested, .approved, .commented].flatMap { state in
            haveReviewed.filter { $0.state == state }
        }
        return ranked
            + askedPeople.filter { $0.login.lowercased() != author }.map { person($0, .requested) }
            + askedTeams.map { PullRequestReviewer(who: .team($0), name: DisplayName($0.handle), state: .requested,
                                                   face: PullRequestFace(team: $0), address: GitHubAddress.team($0)) }
    }

    /// "14 people · 6 teams", "1 team", "2 people", or nil when there is no one.
    public static func countText(_ reviewers: [PullRequestReviewer]) -> String? {
        let teams = reviewers.count(where: \.isTeam)
        let people = reviewers.count - teams
        var parts: [String] = []
        if people > 0 { parts.append(people == 1 ? "1 person" : "\(people) people") }
        if teams > 0 { parts.append(teams == 1 ? "1 team" : "\(teams) teams") }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }
}

// MARK: - Size

/// The size of a change as one total: files, lines added and lines removed (Figma row F.13,
/// "Proposed A"). A breakdown by kind of file is opted into (`PullRequestSizeLine`); with one on,
/// this is the sum under its lines.
public struct PullRequestSizeTotal: Sendable, Hashable {
    /// Nil when the index does not know it yet.
    public var files: Int?
    public var additions: Int
    public var deletions: Int

    public init(files: Int?, additions: Int, deletions: Int) {
        self.files = files
        self.additions = additions
        self.deletions = deletions
    }

    public init(_ pr: PullRequest) {
        self.init(files: pr.fileCount, additions: pr.additions, deletions: pr.deletions)
    }

    public var filesText: String? { files.map(String.init) }
    public var addedText: String { "+\(additions)" }
    public var removedText: String { "\u{2212}\(deletions)" }

    /// "97 files changed, 127 lines added and 663 removed".
    public var words: String {
        let lines = "\(additions) \(additions == 1 ? "line" : "lines") added and \(deletions) removed"
        guard let files else { return lines.capitalizedFirst }
        return "\(files) \(files == 1 ? "file" : "files") changed, \(lines)"
    }
}

// MARK: - How long ago

/// How long ago something happened, as the list writes it: "just now", "5m ago", "3h ago",
/// "47d ago", "10mo ago", "2y ago".
public enum PullRequestAge {
    /// "5m", "3h", "47d", "10mo", "2y", or nil under a minute.
    public static func short(_ seconds: TimeInterval) -> String? {
        let minutes = Int(max(0, seconds) / 60)
        if minutes < 1 { return nil }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        if days < 60 { return "\(days)d" }
        let months = days / 30
        if months < 24 { return "\(months)mo" }
        return "\(days / 365)y"
    }

    /// "47d ago", or "just now".
    public static func ago(_ date: Date, now: Date) -> String {
        short(now.timeIntervalSince(date)).map { "\($0) ago" } ?? "just now"
    }
}

// MARK: - Facts read off a pull request

extension PullRequest {
    /// How many files it changes: GitHub's count where the sync has it, or else the files the
    /// index holds once they are fetched. Nil before either.
    public var fileCount: Int? {
        changedFileCount ?? (provenance.files.isFetched ? files.count : nil)
    }

    /// How many comments it has received: GitHub's count where the sync has it, or else what
    /// the index holds once the detail is fetched, counted as GitHub counts: conversation
    /// comments, comments on lines, and reviews with a body. Nil before either.
    public var commentTotal: Int? {
        if let commentCount { return commentCount }
        guard provenance.timeline.isFetched, provenance.threads.isFetched else { return nil }
        return comments.count + reviewThreads.reduce(0) { $0 + $1.comments.count } + reviews.count { !$0.body.isEmpty }
    }

    /// When its branch was last pushed, as far as the index says: the last push or force-push
    /// on the timeline, or else its newest commit. Nil before the detail is fetched. GitHub's
    /// "updated at", which moves with any activity, is not it.
    public var lastPushAt: Date? {
        timeline.filter { $0.kind == .pushedCommits || $0.kind == .forcePushed }.map(\.occurredAt).max()
            ?? commits.map(\.authoredAt).max()
    }
}

// MARK: - A row

/// Everything one row of the list shows, cell by cell (Figma rows F.7 and F.13).
public struct PullRequestTableRow: Sendable, Hashable, Identifiable {
    public var id: PullRequest.ID
    /// `acme/api#4826`, for Copy Number.
    public var reference: PullRequestReference
    /// Where on GitHub each thing the row names leads, for a Command-click on it and the row's
    /// menu (Figma row F.12).
    public var addresses: PullRequestAddresses

    // Pull Request: the repository and number, the title, the branch and its target, labels.
    /// The repository as the shorthands name it, or nil in a list grouped by repository, whose
    /// heading says it.
    public var repository: DisplayName?
    /// "#4826", drawn very light beside the repository.
    public var number: String
    public var title: String
    public var headBranch: String
    public var baseBranch: String
    public var labels: [String]

    // Size
    public var size: PullRequestSizeTotal
    /// With a size breakdown on, a line for each kind of file that has files, in the breakdown's
    /// order. Empty when the size shows as one total: with no breakdown on, or before the index
    /// holds every changed file (`sizeNote` says which).
    public var sizeLines: [PullRequestSizeLine]
    /// Why a breakdown that is on shows the total alone, for the cell's tooltip. Nil otherwise.
    public var sizeNote: String?

    // Opened: the author's face and login, and how long ago.
    public var author: Person
    /// The author's login, or its shorthand.
    public var authorName: DisplayName
    public var authorFace: PullRequestFace
    public var openedAt: Date
    /// "47d ago".
    public var opened: String

    // Reviewers
    public var reviewers: [PullRequestReviewer]
    /// "14 people · 6 teams", or nil.
    public var reviewerCount: String?

    // Status, merge, review and checks
    public var states: PullRequestStates
    /// For the states' hover readout: how long it has had its status.
    public var timeInStatus: ListAndDetailsTimeInStatus
    /// "5 h", for the hover readout.
    public var timeText: String

    // Comments and the last push
    /// "12 comments", "1 comment", "No comments", or nil when the index does not know.
    public var comments: String?
    public var lastPushAt: Date?
    /// "pushed 3h ago", or nil when the index does not know.
    public var lastPush: String?

    /// `branch → target`, every time, so an unusual target needs no special case.
    public var branches: String { "\(headBranch) \u{2192} \(baseBranch)" }

    /// What a row leaves out because a group's heading says it.
    public enum Omitted: Sendable, Hashable {
        case nothing
        /// Grouped by repository: the first line is only the number.
        case repository
    }

    /// `breakdown` is the size breakdown for the pull request's repository, with the kinds of
    /// file it reads. By default the size is one total.
    public init(pullRequest pr: PullRequest, states: PullRequestStates, now: Date, shorthands: Shorthands = .none,
                omitting omitted: Omitted = .nothing, breakdown: SizeBreakdown = .totalOnly, kinds: FileKinds = .standard) {
        id = pr.id
        reference = pr.reference
        addresses = PullRequestAddresses(pr)
        repository = omitted == .repository ? nil : shorthands.name(for: pr.repository)
        number = "#\(pr.number)"
        title = pr.title
        headBranch = pr.headBranch
        baseBranch = pr.baseBranch
        labels = pr.labels.map(\.name)
        size = PullRequestSizeTotal(pr)
        (sizeLines, sizeNote) = Self.sizeLines(pr, breakdown: breakdown, kinds: kinds)
        author = pr.author
        authorName = shorthands.name(forLogin: pr.author.login)
        authorFace = PullRequestFace(person: pr.author)
        openedAt = pr.createdAt
        opened = PullRequestAge.ago(pr.createdAt, now: now)
        reviewers = PullRequestReviewer.of(pr, shorthands: shorthands)
        reviewerCount = PullRequestReviewer.countText(reviewers)
        self.states = states
        let time = ListAndDetailsTimeInStatus.of(pr, status: states.status, now: now)
        timeInStatus = time
        timeText = ListAndDetailsDuration.text(time.seconds(now: now))
        comments = pr.commentTotal.map { $0 == 0 ? "No comments" : $0 == 1 ? "1 comment" : "\($0) comments" }
        lastPushAt = pr.lastPushAt
        lastPush = pr.lastPushAt.map { "pushed " + PullRequestAge.ago($0, now: now) }
    }

    /// The breakdown's lines, once the index holds every changed file and they add up to the
    /// pull request's own counts, so the sum under them is its total. Before then, none, and a
    /// note saying why.
    static func sizeLines(_ pr: PullRequest, breakdown: SizeBreakdown, kinds: FileKinds) -> ([PullRequestSizeLine], String?) {
        guard !breakdown.isTotalOnly else { return ([], nil) }
        guard pr.provenance.files.isFetched else {
            return ([], "\(breakdown.name) shows once the changed files are fetched.")
        }
        let files = pr.files
        if let count = pr.changedFileCount, count != files.count {
            return ([], "\(breakdown.name) shows once every changed file is fetched: the index holds \(files.count) of \(count).")
        }
        guard files.reduce(0, { $0 + $1.additions }) == pr.additions, files.reduce(0, { $0 + $1.deletions }) == pr.deletions else {
            return ([], "\(breakdown.name) shows once the changed files are fetched again: those the index holds are from an earlier push.")
        }
        return (PullRequestSizeLine.lines(files, breakdown: breakdown, kinds: kinds), nil)
    }
}

// MARK: - Heights

/// The heights a row's cells are drawn at, line by line, so the table can work out how tall a
/// row is without drawing it. Each cell draws its lines at exactly these heights.
public enum PullRequestTableMetrics {
    /// Above and below the tallest cell.
    public static let rowPadding: CGFloat = 10
    /// A group's heading.
    public static let headingHeight: CGFloat = 28

    /// A line of small text: the repository, the branch, how long ago, a count.
    public static let smallLine: CGFloat = 14
    /// A line of the title, at most two.
    public static let titleLine: CGFloat = 17
    public static let titleLineLimit = 2
    /// A line of a state: a symbol and words.
    public static let stateLine: CGFloat = 16
    /// The row of labels.
    public static let labelLine: CGFloat = 16
    /// A face, in Opened and Reviewers.
    public static let face: CGFloat = 20

    /// Between the lines of the Pull Request cell.
    public static let lineGap: CGFloat = 3
    /// Above the labels.
    public static let labelGap: CGFloat = 6
    /// Between a cell's main line and the small line under it.
    public static let underGap: CGFloat = 4

    public static func pullRequestCell(titleLines: Int, hasLabels: Bool) -> CGFloat {
        let lines = CGFloat(min(max(titleLines, 1), titleLineLimit))
        return smallLine + lineGap + lines * titleLine + lineGap + smallLine + (hasLabels ? labelGap + labelLine : 0)
    }

    /// The face, then a small line under it.
    public static let faceCell: CGFloat = face + underGap + smallLine

    /// Status over merge, or status alone once merged or closed.
    public static func statusCell(hasMerge: Bool) -> CGFloat {
        hasMerge ? stateLine * 2 + lineGap : stateLine
    }

    /// The review over the comment total.
    public static func reviewCell(hasComments: Bool) -> CGFloat {
        stateLine + (hasComments ? underGap + smallLine : 0)
    }

    /// The Size column: the total alone, or a line per kind of file, a rule, and the sum. One
    /// kind's line is the sum, so it stands alone too.
    public static func sizeCell(lines: Int) -> CGFloat {
        guard lines > 1 else { return stateLine }
        let count = CGFloat(lines)
        return count * stateLine + (count - 1) * lineGap + lineGap + sizeRule + lineGap + stateLine
    }

    /// The rule above a breakdown's sum.
    public static let sizeRule: CGFloat = 1

    /// One line per count of the checks, or "No checks", then the last push.
    public static func checksCell(countLines: Int, hasLastPush: Bool) -> CGFloat {
        let lines = CGFloat(max(countLines, 1))
        return lines * stateLine + (lines - 1) * lineGap + (hasLastPush ? underGap + smallLine : 0)
    }

    /// The whole row: the tallest cell shown and the padding around it. `titleLines` is how
    /// many lines the title takes at the column's width, which only the window can measure. A
    /// column the list turns off adds nothing, so a row is no taller than what it shows.
    public static func rowHeight(_ row: PullRequestTableRow, titleLines: Int,
                                 hiding hidden: Set<PullRequestTableColumn> = []) -> CGFloat {
        let cells = PullRequestTableColumn.allCases.filter { !hidden.contains($0) || !$0.canBeTurnedOff }.map { column in
            switch column {
            case .pullRequest: pullRequestCell(titleLines: titleLines, hasLabels: !row.labels.isEmpty)
            case .size: sizeCell(lines: row.sizeLines.count)
            case .opened: faceCell
            case .reviewers: row.reviewers.isEmpty ? smallLine : faceCell
            case .statusAndMerge: statusCell(hasMerge: row.states.merge != nil)
            case .reviewAndComments: reviewCell(hasComments: row.comments != nil)
            case .checksAndLastPush: checksCell(countLines: row.states.checks.counts.count, hasLastPush: row.lastPush != nil)
            }
        }
        return (cells.max() ?? 0) + rowPadding * 2
    }
}
