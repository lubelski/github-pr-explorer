import Foundation

/// The words that changed between an old line and the new line that replaces it, so the two can
/// show as one line with the removed words struck and the added ones marked (Figma row F.14).
///
/// A line is cut into words, runs of spaces, and single marks such as `(` or `,`, and the two
/// lists are compared. Where the result could be drawn two ways, as when an added `)` sits beside
/// a kept one, the change is moved to the left, so it reads as one run.
public struct WordDiff: Sendable, Hashable {
    /// A run of the merged line: text kept from both, taken from the old line, or added in the new.
    public struct Run: Sendable, Hashable {
        public enum Kind: Sendable, Hashable {
            case same
            case removed
            case added
        }

        public var text: String
        public var kind: Kind

        public init(_ text: String, _ kind: Kind) {
            self.text = text
            self.kind = kind
        }

        /// Only spaces and tabs. A change of only these is drawn as the new text, unmarked.
        public var isWhitespace: Bool { text.allSatisfy(\.isWhitespace) }
    }

    /// The old and new line merged, in reading order: within one change, the removed words come
    /// before the added ones.
    public var runs: [Run]

    public init(runs: [Run]) {
        self.runs = runs
    }

    /// The old line's runs, kept and removed, for the left side of side by side.
    public var oldRuns: [Run] { runs.filter { $0.kind != .added } }
    /// The new line's runs, kept and added, for the right side.
    public var newRuns: [Run] { runs.filter { $0.kind != .removed } }

    /// How many separate places changed: a run of removed and added words with nothing kept
    /// between them counts once. A place where only spaces changed does not count, since it is
    /// not marked.
    public var changeCount: Int {
        var count = 0
        var inChange = false
        var counted = false
        for run in runs {
            if run.kind == .same {
                inChange = false
            } else {
                if !inChange { inChange = true; counted = false }
                if !counted, !run.isWhitespace { count += 1; counted = true }
            }
        }
        return count
    }

    /// The share of the two lines' characters, not counting spaces, that changed: 0 when only
    /// spaces differ, 1 when nothing but spaces is kept.
    public var changedShare: Double {
        var changed = 0
        var total = 0
        for run in runs {
            let characters = run.text.count { !$0.isWhitespace }
            switch run.kind {
            case .same: total += characters * 2
            case .removed, .added:
                changed += characters
                total += characters
            }
        }
        return total == 0 ? 0 : Double(changed) / Double(total)
    }

    /// Whether the lines differ in more than spaces and tabs.
    public var changesMoreThanWhitespace: Bool {
        runs.contains { $0.kind != .same && $0.text.contains { !$0.isWhitespace } }
    }

    /// At most this many separate changes read well on one line. A line with more falls back to
    /// the old line above the new one. Settled by trying (2026-11-30), not by the owner.
    public static let mostChangesOnOneLine = 3
    /// At most this share of the characters may change for the two lines to read as one. Above
    /// it, so little is kept that the marks are noise, and the old line shows above the new.
    /// Settled by trying (2026-11-30), not by the owner.
    public static let mostChangedShareOnOneLine = 0.5

    /// Whether the change reads well as one line: it changes words, not only spaces, in at most
    /// `mostChangesOnOneLine` places, and keeps at least half of what the lines say. Two lines
    /// that differ only in spaces are not one changed line: with whitespace shown, nothing would
    /// be marked, so they stay a removed line and an added one.
    public var readsAsOneLine: Bool {
        changesMoreThanWhitespace && changeCount <= Self.mostChangesOnOneLine
            && changedShare <= Self.mostChangedShareOnOneLine
    }

    /// The words that changed from `old` to `new`. Nil when the lines are too long to compare
    /// word by word cheaply, which a reader would not want on one line anyway.
    public static func compare(_ old: String, _ new: String) -> WordDiff? {
        let oldTokens = tokens(old)
        let newTokens = tokens(new)
        guard oldTokens.count * newTokens.count <= 160_000 else { return nil }
        let pairs = LongestCommonSubsequence.matches(oldTokens, newTokens)

        var ops: [(String, Run.Kind)] = []
        var oldIndex = 0
        var newIndex = 0
        for (matchOld, matchNew) in pairs + [(oldTokens.count, newTokens.count)] {
            while oldIndex < matchOld { ops.append((oldTokens[oldIndex], .removed)); oldIndex += 1 }
            while newIndex < matchNew { ops.append((newTokens[newIndex], .added)); newIndex += 1 }
            if matchOld < oldTokens.count {
                ops.append((oldTokens[matchOld], .same))
                oldIndex += 1
                newIndex += 1
            }
        }
        return WordDiff(runs: merge(slideLeft(ops)))
    }

    /// Words, runs of spaces, and single marks. Joined, the tokens are the line.
    static func tokens(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var currentIsWord = false
        var currentIsSpace = false
        func flush() {
            if !current.isEmpty { tokens.append(current) }
            current = ""
            currentIsWord = false
            currentIsSpace = false
        }
        for character in line {
            let isWord = character.isLetter || character.isNumber || character == "_"
            let isSpace = character.isWhitespace
            if isWord {
                if !currentIsWord { flush(); currentIsWord = true }
                current.append(character)
            } else if isSpace {
                if !currentIsSpace { flush(); currentIsSpace = true }
                current.append(character)
            } else {
                flush()
                tokens.append(String(character))
            }
        }
        flush()
        return tokens
    }

    /// Moves a run that is only added, or only removed, to the left past kept tokens that end it
    /// the same way, when that brings it up against another change, so `new Set(getDeps(arch))`
    /// reads as one added `getDeps(arch)` rather than an added `getDeps(arch` and, after a kept
    /// `)`, an added `)`. A run that would meet no other change stays where it is, at the word
    /// boundary the comparison found.
    static func slideLeft(_ ops: [(String, Run.Kind)]) -> [(String, Run.Kind)] {
        var ops = ops
        var index = 0
        while index < ops.count {
            guard ops[index].1 != .same else { index += 1; continue }
            // A run of one kind, with kept tokens just before it.
            let kind = ops[index].1
            var end = index
            while end + 1 < ops.count, ops[end + 1].1 == kind { end += 1 }
            let followedByOther = end + 1 < ops.count && ops[end + 1].1 != .same
            let precededByOther = index > 0 && ops[index - 1].1 != .same
            if !followedByOther && !precededByOther {
                var moved = ops
                var start = index
                var last = end
                while start > 0, moved[start - 1].1 == .same, moved[start - 1].0 == moved[last].0 {
                    // The kept token before the run becomes part of it, and the run's last token
                    // becomes the kept one after it.
                    let kept = moved[start - 1].0
                    moved.remove(at: last)
                    moved.insert((kept, .same), at: last)
                    moved[start - 1].1 = kind
                    start -= 1
                    last -= 1
                }
                if start < index, start > 0, moved[start - 1].1 != .same {
                    ops = moved
                    end = last
                }
            }
            index = end + 1
        }
        return ops
    }

    /// Joins neighbouring tokens of a kind, with each change's removed words before its added
    /// ones.
    static func merge(_ ops: [(String, Run.Kind)]) -> [Run] {
        var runs: [Run] = []
        var removed = ""
        var added = ""
        func flushChange() {
            if !removed.isEmpty { runs.append(Run(removed, .removed)) }
            if !added.isEmpty { runs.append(Run(added, .added)) }
            removed = ""
            added = ""
        }
        for (text, kind) in ops {
            switch kind {
            case .removed: removed += text
            case .added: added += text
            case .same:
                flushChange()
                if let last = runs.last, last.kind == .same {
                    runs[runs.count - 1].text += text
                } else {
                    runs.append(Run(text, .same))
                }
            }
        }
        flushChange()
        return runs
    }
}

/// The longest common subsequence of two lists, as the pairs of positions that match. Used for
/// a line's words and for a change's lines with whitespace set aside.
enum LongestCommonSubsequence {
    /// The positions that match, in order. At each choice it keeps the earlier old item out
    /// first, so removals come before additions.
    static func matches<Element: Equatable>(_ old: [Element], _ new: [Element]) -> [(Int, Int)] {
        // Common ends first: they are free, and most changes are small.
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }

        var result: [(Int, Int)] = (0..<prefix).map { ($0, $0) }
        let oldMiddle = Array(old[prefix..<(old.count - suffix)])
        let newMiddle = Array(new[prefix..<(new.count - suffix)])
        let rows = oldMiddle.count
        let columns = newMiddle.count
        if rows > 0, columns > 0 {
            // lengths[i][j] is the length of the common subsequence of oldMiddle[i...] and
            // newMiddle[j...], kept in one flat array.
            let width = columns + 1
            var lengths = [Int32](repeating: 0, count: (rows + 1) * width)
            for i in stride(from: rows - 1, through: 0, by: -1) {
                for j in stride(from: columns - 1, through: 0, by: -1) {
                    lengths[i * width + j] = oldMiddle[i] == newMiddle[j]
                        ? lengths[(i + 1) * width + j + 1] + 1
                        : max(lengths[(i + 1) * width + j], lengths[i * width + j + 1])
                }
            }
            var i = 0
            var j = 0
            while i < rows, j < columns {
                if oldMiddle[i] == newMiddle[j], lengths[i * width + j] == lengths[(i + 1) * width + j + 1] + 1 {
                    result.append((prefix + i, prefix + j))
                    i += 1
                    j += 1
                } else if lengths[(i + 1) * width + j] >= lengths[i * width + j + 1] {
                    i += 1
                } else {
                    j += 1
                }
            }
        }
        for offset in 0..<suffix {
            result.append((old.count - suffix + offset, new.count - suffix + offset))
        }
        return result
    }
}
