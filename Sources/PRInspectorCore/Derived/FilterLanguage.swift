import Foundation

// The one filter language.
//
// A filter is one or more sets of conditions. A pull request matches when any set matches, and
// a set matches when every condition in it does. A condition tests one field with "is" or "is
// not" against one or more values, and several values on one condition are alternatives. Sets
// do not nest.
//
// In a file a filter is JSON:
//
//     {"sets": [{"conditions": [{"field": "merge", "operator": "is", "values": ["conflicts"]}]}]}
//
// The fields `status`, `merge`, `review` and `checks` are the four states of a pull request
// (`PullRequestStates`), each filtered by itself, such as "conflicts, and approved". Until
// 2026-11-30 `status` held one badge of 14 values, and the fields `reviewState` and `draft`
// said part of what `review` and `status` say now. A filter written then still reads: each old
// value becomes the conditions closest to it when the filter is read, and the file is left as
// it is until the next change a person makes to it (`FormerFilterConditions`).
//
// `schemas/lists.schema.json` describes it, and a test keeps the two in step.

/// A field a condition can test. Each reads one or more plain values from a pull request, and a
/// condition compares them with its own values.
///
/// More fields, such as label, path and checks, are a new case here, its values in
/// `values(of:context:)`, its check in `FilterCondition.problem`, and its words in
/// `FilterSummary`. Nothing else changes.
public enum FilterField: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    /// Where it is in its life: `open`, `inMergeQueue`, `draft`, `merged`, `closed`.
    case status
    /// Whether it can merge: `clean`, `conflicts`, `behind`, `unknown`. A merged or closed pull
    /// request has none of them.
    case merge
    /// What the review rule says: `approved`, `changesRequested`, `reviewRequired`, `noRule`,
    /// and also `waitingOnMe` when a review is asked of the viewer or one of the viewer's teams.
    case review
    /// Its checks: `running`, `failed` and `passed` for each it has at least one of, or `none`.
    case checks
    /// The repository's owner, such as `acme`.
    case organization
    /// The repository as `owner/name`, such as `acme/api`.
    case repository
    /// The author's login. The value `@me` stands for the viewer.
    case author

    public var id: String { rawValue }

    /// Fields a filter no longer has, with nothing they became. `repositoryStarred`, "Starred
    /// repository", went with stars on 2026-11-29. A condition on one is dropped when a filter is
    /// read, so a saved filter written before still loads (`PullRequestFilter.init(from:)`).
    public static let retiredNames: Set<String> = ["repositoryStarred"]

    /// Fields a filter no longer has, which read as the field they were folded into on
    /// 2026-11-30: `reviewState` as `review`, and `draft` as `status` (`FormerFilterConditions`).
    public static let formerNames: [String: FilterField] = ["reviewState": .review, "draft": .status]

    public init(from decoder: any Decoder) throws {
        self = try decodeNamedValue(decoder, as: FilterField.self)
    }

    /// The field's name in a condition's menu.
    public var name: String {
        switch self {
        case .status: "Status"
        case .merge: "Merge"
        case .review: "Review"
        case .checks: "Checks"
        case .organization: "Organization"
        case .repository: "Repository"
        case .author: "Author"
        }
    }

    /// For a field that takes names rather than fixed words: what a value is, and an example
    /// that `FilterCondition.problem()` accepts. Nil for a field with fixed values, which
    /// `FilterValues.fixed(for:)` lists. The configuration guide (`pr-inspector-ctl
    /// configuration-guide`) prints it, and a test checks each example against `problem()`.
    public var openValueForm: (form: String, example: String)? {
        switch self {
        case .organization: ("an organization's name", "acme")
        case .repository: ("a repository written as owner/name", "acme/api")
        case .author: ("a GitHub login, or \(FilterValues.me) for whoever is signed in. A bot's login ends in [bot]", "ada-park")
        case .status, .merge, .review, .checks: nil
        }
    }

    /// Whether values are compared ignoring case. GitHub's names of people, organizations and
    /// repositories ignore case. The other fields' values are fixed words.
    var ignoresCase: Bool {
        switch self {
        case .organization, .repository, .author: true
        case .status, .merge, .review, .checks: false
        }
    }

    /// The values the pull request has for this field. Most fields have one. The author also
    /// has `@me` when the viewer wrote it, the review also has `waitingOnMe`, the checks have one
    /// for each kind of check they count, and a merged or closed pull request has no merge value.
    public func values(of pr: PullRequest, context: FilterContext) -> [String] {
        switch self {
        case .status:
            return [context.states(pr).status.rawValue]
        case .merge:
            return context.states(pr).merge.map { [$0.rawValue] } ?? []
        case .review:
            let states = context.states(pr)
            return states.isReviewRequestedFromViewer ? [states.review.rawValue, FilterValues.waitingOnMe] : [states.review.rawValue]
        case .checks:
            return context.states(pr).checks.values.map(\.rawValue)
        case .organization:
            return [pr.repository.owner]
        case .repository:
            return [pr.repository.fullName]
        case .author:
            return context.viewer.isViewer(pr.author) ? [pr.author.login, FilterValues.me] : [pr.author.login]
        }
    }
}

/// Whether a condition's field must have one of its values, or none of them.
public enum FilterOperator: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case `is`
    case isNot

    public var id: String { rawValue }

    public init(from decoder: any Decoder) throws {
        self = try decodeNamedValue(decoder, as: FilterOperator.self)
    }

    /// The operator's words in a condition's menu.
    public var name: String {
        switch self {
        case .is: "is"
        case .isNot: "is not"
        }
    }
}

/// The special values and the fixed vocabularies of the fields that have one.
public enum FilterValues {
    /// For `author`: the viewer, whoever is signed in.
    public static let me = "@me"
    /// For `review`: a review is asked of the viewer or one of the viewer's teams. The stored
    /// value keeps its first name. A person reads `waitingOnMeTitle`.
    public static let waitingOnMe = "waitingOnMe"
    /// What a person reads for `waitingOnMe`, in GitHub's words: after "Review is" in the
    /// filter editor, and on its quick-start button. It was "Waiting on me" until 2026-11-29,
    /// when the owner asked what that meant.
    public static let waitingOnMeTitle = "Review requested from me"
    /// The same, for the middle of the filter's plain-words summary.
    public static let waitingOnMeWords = "review requested from me"

    /// The values a field allows, or nil when it takes names from the index (organization,
    /// repository, author).
    public static func fixed(for field: FilterField) -> [String]? {
        switch field {
        case .status: PullRequestStates.Status.allCases.map(\.rawValue)
        case .merge: PullRequestStates.Merge.allCases.map(\.rawValue)
        case .review: PullRequestStates.Review.allCases.map(\.rawValue) + [waitingOnMe]
        case .checks: PullRequestStates.Checks.Value.allCases.map(\.rawValue)
        case .organization, .repository, .author: nil
        }
    }

    /// A fixed value's name, such as "Conflicts", or nil for a value the field does not have.
    public static func name(of value: String, for field: FilterField) -> String? {
        switch field {
        case .status: PullRequestStates.Status(rawValue: value)?.name
        case .merge: PullRequestStates.Merge(rawValue: value)?.name
        case .review: value == waitingOnMe ? waitingOnMeTitle : PullRequestStates.Review(rawValue: value)?.name
        case .checks: PullRequestStates.Checks.Value(rawValue: value)?.name
        case .organization, .repository, .author: nil
        }
    }

    /// What one of a field's fixed values means, in words, or nil for a value the field does
    /// not have and for a field that takes names. For the configuration guide.
    public static func meaning(of value: String, for field: FilterField) -> String? {
        guard fixed(for: field)?.contains(value) == true, let name = name(of: value, for: field) else { return nil }
        let meaning: String? = switch field {
        case .status: PullRequestStates.Status(rawValue: value)?.meaning
        case .merge: PullRequestStates.Merge(rawValue: value)?.meaning
        case .review: value == waitingOnMe ? "A review is requested from the signed-in person or one of their teams"
            : PullRequestStates.Review(rawValue: value)?.meaning
        case .checks: PullRequestStates.Checks.Value(rawValue: value)?.meaning
        case .organization, .repository, .author: nil
        }
        guard let meaning, meaning != name else { return name }
        return "\(name). \(meaning)"
    }
}

extension FilterValues {
    /// Every field's values in one paragraph, built from the definitions so it cannot fall
    /// behind them, for MCP's tool descriptions: "status: open, inMergeQueue, … merge: …".
    public static var description: String {
        let fixedFields = FilterField.allCases.compactMap { field in
            fixed(for: field).map { "\(field.rawValue): \($0.joined(separator: ", "))" }
        }
        return fixedFields.joined(separator: ". ")
            + " (review waitingOnMe: a review requested from the signed-in person or their team, which the app shows as \(waitingOnMeTitle); checks has running, failed and passed for each it has at least one of, and none when it has none of them; a merged or closed pull request has no merge value). author: a login, or @me. repository: owner/name. organization: a name. "
            + formerDescription
    }

    /// What a filter written before 2026-11-30 reads as, in one paragraph.
    public static var formerDescription: String {
        "Filters written before the four states still read: the field reviewState as review (noDecision as noRule), the field draft as status (true as status is draft, false as status is not draft), and the former status values as the conditions closest to them: \(FormerFilterConditions.statusValueWords)."
    }
}

/// One condition: the field is, or is not, one of the values.
public struct FilterCondition: Codable, Sendable, Hashable {
    public var field: FilterField
    public var `operator`: FilterOperator
    /// Alternatives: "is" passes when the pull request has any of them, "is not" when it has
    /// none. At least one.
    public var values: [String]

    public init(field: FilterField, _ operator: FilterOperator = .is, values: [String]) {
        self.field = field
        self.operator = `operator`
        self.values = values
    }

    /// The field is one of the values.
    public init(field: FilterField, values: [String]) {
        self.init(field: field, .is, values: values)
    }

    enum CodingKeys: String, CodingKey { case field, `operator`, values }

    /// `operator` may be left out, and then it is "is". A condition written before 2026-11-30,
    /// such as one on `reviewState`, reads only as part of a filter, which turns it into the
    /// conditions it became (`PullRequestFilter.init(from:)`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        field = try container.decode(FilterField.self, forKey: .field)
        self.operator = try container.decodeIfPresent(FilterOperator.self, forKey: .operator) ?? .is
        values = try container.decode([String].self, forKey: .values)
    }

    /// The same condition the other way round: "is" for "is not", and the reverse.
    var negated: FilterCondition {
        FilterCondition(field: field, `operator` == .is ? .isNot : .is, values: values)
    }

    public func matches(_ pr: PullRequest, context: FilterContext) -> Bool {
        let has = field.values(of: pr, context: context)
        let found: Bool
        if field.ignoresCase {
            let wanted = Set(values.map { $0.lowercased() })
            found = has.contains { wanted.contains($0.lowercased()) }
        } else {
            found = has.contains { values.contains($0) }
        }
        return `operator` == .is ? found : !found
    }

    /// What is wrong with the condition, with where in it, or nil when it is fine.
    public func problem() -> (path: String, message: String)? {
        if values.isEmpty { return ("values", "a condition needs at least one value") }
        for (position, value) in values.enumerated() {
            let path = "values[\(position)]"
            if let fixed = FilterValues.fixed(for: field) {
                if !fixed.contains(value) {
                    return (path, "\"\(value)\" is not a value of \(field.rawValue). Values: \(fixed.joined(separator: ", ")).")
                }
                continue
            }
            switch field {
            case .organization:
                if value.wholeMatch(of: /[A-Za-z0-9_.-]+/) == nil {
                    return (path, "\"\(value)\" is not an organization name, such as acme")
                }
            case .repository:
                if Repository(fullName: value) == nil || !Repository.isPlainName(value) {
                    return (path, "\"\(value)\" is not a repository written as owner/name, such as acme/api")
                }
            case .author:
                if value != FilterValues.me, value.wholeMatch(of: /[A-Za-z0-9_.-]+(\[bot\])?/) == nil {
                    return (path, "\"\(value)\" is not a login, such as ada-park, or \(FilterValues.me) for you")
                }
            case .status, .merge, .review, .checks:
                break
            }
        }
        return nil
    }
}

/// Conditions that must all match. A set with no conditions matches every pull request.
public struct FilterConditionSet: Codable, Sendable, Hashable {
    public var conditions: [FilterCondition]

    public init(_ conditions: [FilterCondition] = []) {
        self.conditions = conditions
    }

    public func matches(_ pr: PullRequest, context: FilterContext) -> Bool {
        conditions.allSatisfy { $0.matches(pr, context: context) }
    }
}

/// What a filter needs besides the pull request: who "me" is, and each pull request's four
/// states, which the caller usually has already.
public struct FilterContext {
    public var viewer: Viewer
    public var states: (PullRequest) -> PullRequestStates

    public init(viewer: Viewer, states: @escaping (PullRequest) -> PullRequestStates) {
        self.viewer = viewer
        self.states = states
    }

    /// Works out each pull request's states from the viewer.
    public init(viewer: Viewer) {
        self.init(viewer: viewer) { $0.states(for: viewer) }
    }
}

/// A filter: sets of conditions joined by "or". A filter with no sets matches every pull request.
public struct PullRequestFilter: Codable, Sendable, Hashable {
    public var sets: [FilterConditionSet]

    public init(sets: [FilterConditionSet] = []) {
        self.sets = sets
    }

    /// A filter of one set.
    public init(_ conditions: [FilterCondition]) {
        self.init(sets: [FilterConditionSet(conditions)])
    }

    private enum CodingKeys: String, CodingKey { case sets }

    /// Reads a filter. A condition written before the fields changed reads as what it became
    /// (`FormerFilterConditions`): one on a former field or with a former status value becomes
    /// the conditions closest to it, which can make one set into several, since a status that
    /// named one of several reasons becomes a choice among conditions on different fields. A
    /// condition on a retired field (`FilterField.retiredNames`), or one whose values were all
    /// retired, is left out. A set left with no conditions by that is left out too, as long as
    /// another set remains, so the condition no longer narrows the filter but never turns one
    /// of its sets into "every pull request". A filter whose only sets were emptied that way
    /// keeps every pull request.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let read = try container.decode([ReadSet].self, forKey: .sets)
        var kept: [FilterConditionSet] = []
        var emptied = false
        for set in read {
            for conjunction in set.alternatives {
                if set.droppedRetired && conjunction.isEmpty { emptied = true } else { kept.append(FilterConditionSet(conjunction)) }
            }
        }
        sets = kept.isEmpty && emptied ? [] : kept
    }

    /// A set as read: what it says, as alternatives of conditions that must all hold, which is
    /// one alternative unless a former condition became a choice.
    private struct ReadSet: Decodable {
        var alternatives: [[FilterCondition]] = [[]]
        var droppedRetired = false

        private enum CodingKeys: String, CodingKey { case conditions }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            for read in try container.decode([ReadCondition].self, forKey: .conditions) {
                switch read.reading {
                case .dropped:
                    droppedRetired = true
                case .condition(let condition):
                    alternatives = alternatives.map { $0 + [condition] }
                case .became(let became):
                    alternatives = FormerFilterConditions.both(alternatives, became)
                }
            }
            alternatives = alternatives.map(FormerFilterConditions.tidied)
        }
    }

    /// A condition as read.
    private struct ReadCondition: Decodable {
        var reading: PullRequestFilterReading

        private enum CodingKeys: String, CodingKey { case field, `operator`, values }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let field = try? container.decode(String.self, forKey: .field)
            if let field, FilterField.retiredNames.contains(field) {
                reading = .dropped
                return
            }
            if let field, let became = FilterField.formerNames[field] {
                let op = try container.decodeIfPresent(FilterOperator.self, forKey: .operator) ?? .is
                let values = try container.decode([String].self, forKey: .values)
                reading = FormerFilterConditions.reading(formerField: field, as: became, op, values: values)
                return
            }
            let condition = try FilterCondition(from: decoder)
            reading = FormerFilterConditions.reading(condition)
        }
    }

    /// Matches every pull request.
    public static let everything = PullRequestFilter()

    /// True when it keeps every pull request: no sets, or a set with no conditions.
    public var matchesEverything: Bool {
        sets.isEmpty || sets.contains { $0.conditions.isEmpty }
    }

    public func matches(_ pr: PullRequest, context: FilterContext) -> Bool {
        sets.isEmpty || sets.contains { $0.matches(pr, context: context) }
    }

    /// The pull requests that match, in the order given.
    public func pullRequests(in pullRequests: [PullRequest], context: FilterContext) -> [PullRequest] {
        pullRequests.filter { matches($0, context: context) }
    }

    /// The matches among the pull requests given, with a count by status.
    public func evaluate(_ pullRequests: [PullRequest], context: FilterContext) -> FilterEvaluation {
        var counts: [PullRequestStates.Status: Int] = [:]
        var matches: [PullRequest] = []
        for pr in pullRequests where self.matches(pr, context: context) {
            matches.append(pr)
            counts[context.states(pr).status, default: 0] += 1
        }
        let byStatus = PullRequestStates.Status.allCases.compactMap { status in
            counts[status].map { FilterEvaluation.StatusCount(status: status, count: $0) }
        }
        return FilterEvaluation(matches: matches, total: pullRequests.count, byStatus: byStatus)
    }

    /// The filter in plain words, such as "Merge conflicts, in acme/api, not by ci-bot. Or
    /// review requested from me and status not draft."
    public var summary: String { FilterSummary.text(for: self) }

    /// What is wrong with the filter, with where in it, or nil when it is fine.
    public func problem() -> (path: String, message: String)? {
        for (setPosition, set) in sets.enumerated() {
            for (position, condition) in set.conditions.enumerated() {
                if let problem = condition.problem() {
                    return ("sets[\(setPosition)].conditions[\(position)].\(problem.path)", problem.message)
                }
            }
        }
        return nil
    }

    /// The keys a filter object may hold, as `JSONKeyCheck` checks them.
    static let shape = JSONKeyCheck.Shape.object([
        "sets": .array(.object([
            "conditions": .array(.object(["field": .value, "operator": .value, "values": .array(.value)])),
        ])),
    ])

    /// Reads a filter written as JSON, such as `ctl filters evaluate --filter` takes. Problems
    /// name where in it and what is wrong, as a configuration file's do.
    public static func decode(_ data: Data, fileName: String = "filter") throws(ConfigurationFileError) -> PullRequestFilter {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: shape, allowsSchemaKey: false)
        let filter: PullRequestFilter
        do {
            filter = try PRInspectorJSON.decoder().decode(PullRequestFilter.self, from: data)
        } catch let error as DecodingError {
            throw ConfigurationFileError.describe(error, fileName: fileName)
        } catch {
            throw ConfigurationFileError(fileName: fileName, problem: error.localizedDescription)
        }
        if let problem = filter.problem() {
            throw ConfigurationFileError(fileName: fileName, path: problem.path, problem: problem.message)
        }
        return filter
    }

    /// Sorted keys and pretty printed.
    public func encoded() throws -> Data {
        try PRInspectorJSON.encoder().encode(self)
    }
}

/// What a filter kept from a list of pull requests: the matches, how many there were to start
/// with, and how many matches have each status.
public struct FilterEvaluation: Sendable, Hashable {
    public struct StatusCount: Codable, Sendable, Hashable {
        public var status: PullRequestStates.Status
        public var count: Int

        /// Such as "3 open" or "2 in merge queue".
        public var text: String { "\(count) \(status.name.lowercased())" }
    }

    public var matches: [PullRequest]
    /// How many pull requests the filter was given.
    public var total: Int
    /// In the statuses' order, leaving out statuses no match has.
    public var byStatus: [StatusCount]

    public var count: Int { matches.count }

    /// "7 of 218 match"
    public var countText: String { "\(count) of \(total) match" }

    /// "5 open · 2 draft", empty when nothing matches.
    public var breakdownText: String { byStatus.map(\.text).joined(separator: " \u{00B7} ") }

    /// "7 of 218 match, 5 open · 2 draft"
    public var text: String { breakdownText.isEmpty ? countText : "\(countText), \(breakdownText)" }
}

/// Says a filter in plain words. Conditions in a set are joined with "and" when there are two
/// and with commas when there are more, and sets are sentences joined by "Or".
public enum FilterSummary {
    public static func text(for filter: PullRequestFilter) -> String {
        if filter.sets.isEmpty { return "Every open pull request." }
        let sentences = filter.sets.enumerated().map { position, set in
            let text = phrase(for: set)
            return position == 0 ? text.capitalizedFirst : "Or " + text
        }
        return sentences.map { $0 + "." }.joined(separator: " ")
    }

    static func phrase(for set: FilterConditionSet) -> String {
        let parts = set.conditions.map(phrase(for:))
        switch parts.count {
        case 0: return "any pull request"
        case 1: return parts[0]
        case 2: return "\(parts[0]) and \(parts[1])"
        default: return parts.joined(separator: ", ")
        }
    }

    /// "status draft or open", "merge not conflicts", "review requested from me", "checks
    /// failed", "in acme/api", "not by me".
    static func phrase(for condition: FilterCondition) -> String {
        let not = condition.operator == .isNot
        let values = condition.values
        func alternatives(_ words: [String]) -> String {
            switch words.count {
            case 0: return ""
            case 1: return words[0]
            default: return words.dropLast().joined(separator: ", ") + " or " + words.last!
            }
        }
        switch condition.field {
        case .status, .merge, .checks:
            let words = values.map { lowercasedName($0, condition.field) }
            return "\(condition.field.name.lowercased()) " + (not ? "not " : "") + alternatives(words)
        case .review:
            // The review's names say what they are, so they read without the field's name.
            let words = values.map { $0 == FilterValues.waitingOnMe ? FilterValues.waitingOnMeWords : lowercasedName($0, .review) }
            return (not ? "not " : "") + alternatives(words)
        case .organization, .repository:
            return (not ? "not in " : "in ") + alternatives(values)
        case .author:
            return (not ? "not by " : "by ") + alternatives(values.map { $0 == FilterValues.me ? "me" : $0 })
        }
    }

    /// A value's name, lowercase, for the middle of a sentence.
    static func lowercasedName(_ value: String, _ field: FilterField) -> String {
        guard let name = FilterValues.name(of: value, for: field) else { return value }
        return name.prefix(1).lowercased() + name.dropFirst()
    }
}
