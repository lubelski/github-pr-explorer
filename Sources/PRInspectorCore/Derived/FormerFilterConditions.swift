import Foundation

/// How a filter written before 2026-11-30 reads now, when one status badge became four separate
/// states (`PullRequestStates`).
///
/// Nothing rewrites a person's lists file for this. A filter is translated each time it is read,
/// as a retired field always was (`FilterField.retiredNames`), so the app, the command line tool
/// and MCP all see the new conditions, and the file keeps the old ones until the next change a
/// person makes to that file writes it again.
///
/// - The field `reviewState` reads as `review`, with `noDecision` as `noRule`.
/// - The field `draft` reads as `status`: `true` as "status is draft", `false` as "status is not
///   draft".
/// - A former status value reads as the condition or conditions closest to it
///   (`statusValues`). Each value named one reason, chosen by an order of precedence that is
///   gone, so the new conditions say the reason itself and not "and nothing that outranked it":
///   a former `checkFailed` now also keeps a pull request that has conflicts too.
/// - The status values `checking` and `threads` stand for nothing any more and are left out
///   (`retiredStatusValues`), and a condition they leave with no values goes.
///
/// "is" with several former values is any of their conditions; "is not" is none of them. When
/// the closest conditions are on different fields, a set can become several sets, which is how
/// the filter language says "or" across fields.
public enum FormerFilterConditions {
    /// Each former status value, as alternatives, each a list of conditions that must all hold.
    /// The new status values `draft`, `merged` and `closed` kept their names and are not here.
    public static let statusValues: [String: [[FilterCondition]]] = [
        "merging": [[FilterCondition(field: .status, values: [PullRequestStates.Status.inMergeQueue.rawValue])]],
        "mergeConflicts": [[FilterCondition(field: .merge, values: [PullRequestStates.Merge.conflicts.rawValue])]],
        // A required check failed. The checks are counts now, with no required and optional.
        "checkFailed": [[FilterCondition(field: .checks, values: [PullRequestStates.Checks.Value.failed.rawValue])]],
        // A check that is not required failed.
        "failing": [[FilterCondition(field: .checks, values: [PullRequestStates.Checks.Value.failed.rawValue])]],
        "changesRequested": [[FilterCondition(field: .review, values: [PullRequestStates.Review.changesRequested.rawValue])]],
        "running": [[FilterCondition(field: .checks, values: [PullRequestStates.Checks.Value.running.rawValue])]],
        // A reviewer was asked and has not answered. GitHub's rule then wants a review.
        "waitingOnReview": [[FilterCondition(field: .review, values: [PullRequestStates.Review.reviewRequired.rawValue])]],
        // A review is needed and nobody has been asked.
        "needsReviewer": [[FilterCondition(field: .review, values: [PullRequestStates.Review.reviewRequired.rawValue])]],
        "behind": [[FilterCondition(field: .merge, values: [PullRequestStates.Merge.behind.rawValue])]],
        // Nothing stood in the way: open and not a draft, merges cleanly, the review rule is met
        // or there is none, and no check failed or is running.
        "ready": [[
            FilterCondition(field: .status, values: [PullRequestStates.Status.open.rawValue]),
            FilterCondition(field: .merge, values: [PullRequestStates.Merge.clean.rawValue]),
            FilterCondition(field: .review, values: [PullRequestStates.Review.approved.rawValue, PullRequestStates.Review.noRule.rawValue]),
            FilterCondition(field: .checks, .isNot, values: [PullRequestStates.Checks.Value.failed.rawValue, PullRequestStates.Checks.Value.running.rawValue]),
        ]],
        // From before each status named its reason (2026-11-29): merge conflicts or a failed
        // required check, and a review asked for or needed.
        "blocked": [[FilterCondition(field: .merge, values: [PullRequestStates.Merge.conflicts.rawValue])],
                    [FilterCondition(field: .checks, values: [PullRequestStates.Checks.Value.failed.rawValue])]],
        "waiting": [[FilterCondition(field: .review, values: [PullRequestStates.Review.reviewRequired.rawValue])]],
    ]

    /// Status values that stand for nothing now. `checking`, GitHub not having worked out yet
    /// whether a pull request can merge, stopped being a status on 2026-11-29; it is merge
    /// `unknown` now, but a condition on it had already stopped narrowing. `threads`, review
    /// threads still open, is not a state of its own: the owner, of the row: "thread resolution
    /// is just noise these days". So "is threads" stops narrowing its set, and "is not threads"
    /// loses nothing much.
    public static let retiredStatusValues: Set<String> = ["checking", "threads"]

    /// The former values of `reviewState` that changed their name in `review`.
    static let reviewStateValues = ["noDecision": PullRequestStates.Review.noRule.rawValue]

    /// What a condition on a current field reads as: itself, unless it is a status condition
    /// with former or retired values.
    static func reading(_ condition: FilterCondition) -> PullRequestFilterReading {
        guard condition.field == .status else { return .condition(condition) }
        let current = Set(FilterValues.fixed(for: .status) ?? [])
        // A value that is neither current, former nor retired is kept, so the filter's problem
        // names it.
        let kept = condition.values.filter { current.contains($0) || (statusValues[$0] == nil && !retiredStatusValues.contains($0)) }
        let former = condition.values.filter { statusValues[$0] != nil && !current.contains($0) }
        let retired = condition.values.filter(retiredStatusValues.contains)
        if former.isEmpty && retired.isEmpty { return .condition(condition) }
        if kept.isEmpty && former.isEmpty { return .dropped }
        var each: [[[FilterCondition]]] = []
        if !kept.isEmpty { each.append([[FilterCondition(field: .status, values: kept)]]) }
        each += former.compactMap { statusValues[$0] }
        return .became(combined(each, condition.operator))
    }

    /// What a condition on `reviewState` or `draft` reads as.
    static func reading(formerField: String, as field: FilterField, _ op: FilterOperator, values: [String]) -> PullRequestFilterReading {
        switch formerField {
        case "draft":
            // Each value is a status condition; a value that is neither true nor false is kept
            // as a status value, so the filter's problem names it.
            let each = values.map { value -> [[FilterCondition]] in
                switch value {
                case "true": [[FilterCondition(field: .status, values: [PullRequestStates.Status.draft.rawValue])]]
                case "false": [[FilterCondition(field: .status, .isNot, values: [PullRequestStates.Status.draft.rawValue])]]
                default: [[FilterCondition(field: .status, values: [value])]]
                }
            }
            return .became(combined(each, op))
        default:
            return .condition(FilterCondition(field: field, op, values: values.map { reviewStateValues[$0] ?? $0 }))
        }
    }

    /// Several values' alternatives combined: "is" is any of them, "is not" is none.
    static func combined(_ each: [[[FilterCondition]]], _ op: FilterOperator) -> [[FilterCondition]] {
        switch op {
        case .is:
            return tidiedAlternatives(each.flatMap { $0 })
        case .isNot:
            // Not (A or B) is not A and not B; not (A and B) is not A or not B.
            let negated = each.map { alternatives in
                alternatives.reduce([[FilterCondition]]([[]])) { result, conjunction in
                    both(result, conjunction.map { [$0.negated] })
                }
            }
            return tidiedAlternatives(negated.reduce([[]]) { both($0, $1) })
        }
    }

    /// Two lists of alternatives that must both hold: every pairing of one from each.
    static func both(_ lhs: [[FilterCondition]], _ rhs: [[FilterCondition]]) -> [[FilterCondition]] {
        lhs.flatMap { left in rhs.map { right in left + right } }
    }

    /// Conditions that must all hold, with repeats left out and the "is not" conditions on one
    /// field made one condition, since being none of A and none of B is being none of either.
    static func tidied(_ conjunction: [FilterCondition]) -> [FilterCondition] {
        var result: [FilterCondition] = []
        for condition in conjunction {
            if condition.operator == .isNot,
               let position = result.firstIndex(where: { $0.field == condition.field && $0.operator == .isNot }) {
                for value in condition.values where !result[position].values.contains(value) {
                    result[position].values.append(value)
                }
            } else if !result.contains(condition) {
                result.append(condition)
            }
        }
        return result
    }

    /// Alternatives with repeats left out, and the alternatives that are one "is" condition on
    /// the same field made one condition, since its values are alternatives already.
    static func tidiedAlternatives(_ alternatives: [[FilterCondition]]) -> [[FilterCondition]] {
        var result: [[FilterCondition]] = []
        for conjunction in alternatives.map(tidied) {
            if conjunction.count == 1, conjunction[0].operator == .is,
               let position = result.firstIndex(where: { $0.count == 1 && $0[0].field == conjunction[0].field && $0[0].operator == .is }) {
                for value in conjunction[0].values where !result[position][0].values.contains(value) {
                    result[position][0].values.append(value)
                }
            } else if !result.contains(conjunction) {
                result.append(conjunction)
            }
        }
        return result
    }

    /// Conditions that must all hold, with the field names and values as a filter writes them:
    /// "status open, merge clean, checks not failed or running".
    static func words(_ conjunction: [FilterCondition]) -> String {
        conjunction.map { condition in
            "\(condition.field.rawValue) " + (condition.operator == .isNot ? "not " : "") + condition.values.joined(separator: " or ")
        }.joined(separator: ", ")
    }

    /// Every condition a former status value reads as, in words, for the configuration guide
    /// and MCP: "mergeConflicts as merge conflicts".
    public static var statusValueWords: String {
        let order = ["merging", "mergeConflicts", "checkFailed", "failing", "changesRequested", "running", "waitingOnReview",
                     "needsReviewer", "behind", "ready", "blocked", "waiting"]
        let mapped = order.compactMap { value in
            statusValues[value].map { "\(value) as " + $0.map(words).joined(separator: ", or ") }
        }
        return mapped.joined(separator: "; ") + "; " + retiredStatusValues.sorted().joined(separator: " and ") + " are left out"
    }
}

/// What one condition of a filter reads as. See `FormerFilterConditions`.
enum PullRequestFilterReading {
    /// On a retired field, or every value it had is retired.
    case dropped
    case condition(FilterCondition)
    /// A former condition, as alternatives of conditions that must all hold.
    case became([[FilterCondition]])
}
