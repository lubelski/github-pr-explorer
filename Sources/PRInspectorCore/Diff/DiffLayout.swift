import Foundation

/// What the rail at a changed line's left says (Figma rows F.14 and F.18): a line where words
/// changed, a line removed, or a line added.
public enum DiffRail: Sendable, Hashable {
    case changed
    case removed
    case added
}

/// One line of a diff as the Changes lens draws it, after its helpers have had their say.
public struct DiffLine: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case hunkHeader
        case unchanged
        /// Changed only in spaces and tabs, and shown as unchanged because whitespace is hidden.
        case whitespaceOnly
        /// A line where a few words changed, shown once with the words marked.
        case changed
        /// A removed line: part of a block removed whole, or the old half of a change too large
        /// to read on one line.
        case removed
        /// An added line, as a removed one is.
        case added
    }

    /// The line's position, so ids are stable and cheap.
    public var id: Int
    public var kind: Kind
    public var oldLineNumber: Int?
    public var newLineNumber: Int?
    /// The line as it reads: the new text, or the old for a removed line. For a hunk header, the
    /// header as written.
    public var text: String
    /// For a changed line, its words: in inline mode the old and new merged, and in side by side
    /// the side's own.
    public var words: [WordDiff.Run]?
    /// The patch said `\ No newline at end of file` after this line.
    public var hasNoNewlineAtEnd: Bool
    public var threads: DiffThreadMarker?
    /// For a hunk header in side by side, its ranges.
    public var hunk: HunkSummary?
    /// Whether the line before, in its column, has no rail, and the one after. The rail runs
    /// unbroken down a run of changed lines, and only its ends are rounded.
    public var startsRail = false
    public var endsRail = false

    public init(id: Int, kind: Kind, oldLineNumber: Int? = nil, newLineNumber: Int? = nil, text: String,
                words: [WordDiff.Run]? = nil, hasNoNewlineAtEnd: Bool = false, threads: DiffThreadMarker? = nil,
                hunk: HunkSummary? = nil) {
        self.id = id
        self.kind = kind
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.text = text
        self.words = words
        self.hasNoNewlineAtEnd = hasNoNewlineAtEnd
        self.threads = threads
        self.hunk = hunk
    }

    public var rail: DiffRail? {
        switch kind {
        case .changed: .changed
        case .removed: .removed
        case .added: .added
        case .hunkHeader, .unchanged, .whitespaceOnly: nil
        }
    }

    /// `−` for removed, `+` for added, `~` for changed, a space otherwise. Drawn only when the
    /// system is set to differentiate without color, since the rail's color is otherwise the sign.
    public var marker: String {
        switch kind {
        case .removed: "−"
        case .added: "+"
        case .changed: "~"
        case .hunkHeader, .unchanged, .whitespaceOnly: " "
        }
    }

    /// Words for a screen reader.
    public var spokenKind: String? {
        switch kind {
        case .removed: "Removed"
        case .added: "Added"
        case .changed: "Changed"
        case .whitespaceOnly: "Changed only in whitespace"
        case .hunkHeader, .unchanged: nil
        }
    }
}

/// One row of a diff side by side: a hunk header across both sides, or the old line on the
/// left and the new on the right. A side with no line is blank filler.
public struct DiffSideRow: Sendable, Hashable, Identifiable {
    public var id: Int
    public var hunk: HunkSummary?
    public var left: DiffLine?
    public var right: DiffLine?

    public init(id: Int, hunk: HunkSummary? = nil, left: DiffLine? = nil, right: DiffLine? = nil) {
        self.id = id
        self.hunk = hunk
        self.left = left
        self.right = right
    }
}

/// A file's diff as the Changes lens draws it, worked out from its patch with two of the basic
/// helpers: whitespace hidden or not, and changed words marked inside one line or not. The
/// other two, gray unchanged lines and line numbers, change only how a line is drawn.
///
/// With whitespace hidden, each run of changed lines between unchanged ones is compared again
/// with spaces and tabs set aside: an old line and a new line that are then the same show as
/// one unchanged line, in the new line's words. This is made from the patch the index already
/// holds, so it needs nothing more from GitHub. It can only find what the patch shows, so a
/// line that moved by indent into another hunk stays changed.
public struct DiffLayout: Sendable, Hashable {
    public struct Options: Sendable, Hashable {
        public var hidesWhitespace: Bool
        public var marksChangedWords: Bool

        public init(hidesWhitespace: Bool = false, marksChangedWords: Bool = true) {
            self.hidesWhitespace = hidesWhitespace
            self.marksChangedWords = marksChangedWords
        }

        public static let all: [Options] = [false, true].flatMap { hides in
            [false, true].map { Options(hidesWhitespace: hides, marksChangedWords: $0) }
        }
    }

    public var options: Options
    /// The lines in one column.
    public var lines: [DiffLine]
    /// The lines side by side.
    public var sideBySideRows: [DiffSideRow]
    /// How many lines the patch adds or removes.
    public var changedLinesInPatch: Int
    /// How many of them are still changes here: those not shown as changed only in whitespace.
    /// A changed line counts as two, its old line and its new, as in the patch.
    public var changedLinesShown: Int

    /// How many old and new lines differ only in whitespace and show as unchanged.
    public var linesFoldedAsWhitespace: Int { changedLinesInPatch - changedLinesShown }

    /// How many rows a mode has.
    public func rowCount(_ mode: DiffMode) -> Int {
        mode == .inline ? lines.count : sideBySideRows.count
    }

    /// The layout of a document's rows, each hunk's rows after its header. `hunks` are the
    /// documents' hunk summaries, in order.
    public init(rows: [DiffRow], hunks: [HunkSummary], options: Options) {
        self.options = options
        var builder = Builder(options: options)
        var hunkIndex = 0
        var index = 0
        while index < rows.count {
            let row = rows[index]
            if row.kind == .hunkHeader {
                builder.header(row, summary: hunkIndex < hunks.count ? hunks[hunkIndex] : nil)
                hunkIndex += 1
                index += 1
            } else if row.kind == .context {
                builder.items.append(.unchanged(row))
                index += 1
            } else {
                var end = index
                while end < rows.count, rows[end].kind == .removed || rows[end].kind == .added { end += 1 }
                builder.region(Array(rows[index..<end]))
                index = end
            }
        }
        lines = builder.inlineLines()
        sideBySideRows = builder.sideBySide()
        changedLinesInPatch = rows.count { $0.kind == .removed || $0.kind == .added }
        changedLinesShown = changedLinesInPatch - 2 * builder.whitespacePairs
    }
}

// MARK: - Building

extension DiffLayout {
    /// What a stretch of a hunk turned out to be, before it becomes lines in either mode.
    enum Item {
        case header(DiffRow, HunkSummary?)
        case unchanged(DiffRow)
        case whitespaceOnly(old: DiffRow, new: DiffRow)
        case changed(old: DiffRow, new: DiffRow, words: WordDiff)
        case removed(DiffRow)
        case added(DiffRow)
    }

    struct Builder {
        let options: Options
        var items: [Item] = []
        var whitespacePairs = 0

        /// Above this many old lines times new lines, a run is not compared again with
        /// whitespace set aside, so a very large rewrite cannot stall the window.
        static let mostCellsForWhitespace = 4_000_000
        /// Above this many, lines are paired in order instead of by how alike they are.
        static let mostCellsForPairing = 1_600

        mutating func header(_ row: DiffRow, summary: HunkSummary?) {
            items.append(.header(row, summary))
        }

        /// A run of removed and added lines between unchanged ones.
        mutating func region(_ rows: [DiffRow]) {
            let removed = rows.filter { $0.kind == .removed }
            let added = rows.filter { $0.kind == .added }
            guard options.hidesWhitespace, !removed.isEmpty, !added.isEmpty,
                  removed.count * added.count <= Self.mostCellsForWhitespace else {
                changes(removed, added)
                return
            }
            let matches = LongestCommonSubsequence.matches(removed.map { Self.withoutWhitespace($0.text) },
                                                           added.map { Self.withoutWhitespace($0.text) })
            var oldIndex = 0
            var newIndex = 0
            for (oldMatch, newMatch) in matches {
                changes(Array(removed[oldIndex..<oldMatch]), Array(added[newIndex..<newMatch]))
                items.append(.whitespaceOnly(old: removed[oldMatch], new: added[newMatch]))
                whitespacePairs += 1
                oldIndex = oldMatch + 1
                newIndex = newMatch + 1
            }
            changes(Array(removed[oldIndex...]), Array(added[newIndex...]))
        }

        /// Removed and added lines with nothing in common but what the words show.
        mutating func changes(_ removed: [DiffRow], _ added: [DiffRow]) {
            guard !removed.isEmpty || !added.isEmpty else { return }
            guard options.marksChangedWords, !removed.isEmpty, !added.isEmpty, !Self.hasIndentedTwins(removed, added) else {
                // Old above new, in the patch's own order.
                for row in (removed + added).sorted(by: { $0.id < $1.id }) {
                    items.append(row.kind == .removed ? .removed(row) : .added(row))
                }
                return
            }
            var oldNext = 0
            var newNext = 0
            for (oldIndex, newIndex, words) in Self.pairs(removed, added) {
                while oldNext < oldIndex { items.append(.removed(removed[oldNext])); oldNext += 1 }
                while newNext < newIndex { items.append(.added(added[newNext])); newNext += 1 }
                items.append(.changed(old: removed[oldIndex], new: added[newIndex], words: words))
                oldNext = oldIndex + 1
                newNext = newIndex + 1
            }
            while oldNext < removed.count { items.append(.removed(removed[oldNext])); oldNext += 1 }
            while newNext < added.count { items.append(.added(added[newNext])); newNext += 1 }
        }

        /// Which removed lines pair with which added ones as one changed line: in order, each
        /// pair reading well on one line (`WordDiff.readsAsOneLine`), as many pairs as can be,
        /// and among those the most alike.
        static func pairs(_ removed: [DiffRow], _ added: [DiffRow]) -> [(Int, Int, WordDiff)] {
            let rows = removed.count
            let columns = added.count
            func words(_ i: Int, _ j: Int) -> WordDiff? {
                guard let diff = WordDiff.compare(removed[i].text, added[j].text), diff.readsAsOneLine else { return nil }
                return diff
            }
            guard rows * columns <= mostCellsForPairing else {
                // Too many to weigh: each line against the one at its place.
                return (0..<min(rows, columns)).compactMap { k in words(k, k).map { (k, k, $0) } }
            }
            let width = columns + 1
            var cells = [WordDiff?](repeating: nil, count: rows * columns)
            // A pair is worth 1,000, less up to 500 for how much of it changed, so more pairs
            // always win and then the more alike.
            var best = [Int](repeating: 0, count: (rows + 1) * width)
            for i in stride(from: rows - 1, through: 0, by: -1) {
                for j in stride(from: columns - 1, through: 0, by: -1) {
                    var value = max(best[(i + 1) * width + j], best[i * width + j + 1])
                    if let diff = words(i, j) {
                        cells[i * columns + j] = diff
                        value = max(value, worth(diff) + best[(i + 1) * width + j + 1])
                    }
                    best[i * width + j] = value
                }
            }
            var result: [(Int, Int, WordDiff)] = []
            var i = 0
            var j = 0
            while i < rows, j < columns {
                if let diff = cells[i * columns + j], best[i * width + j] == worth(diff) + best[(i + 1) * width + j + 1] {
                    result.append((i, j, diff))
                    i += 1
                    j += 1
                } else if best[(i + 1) * width + j] >= best[i * width + j + 1] {
                    i += 1
                } else {
                    j += 1
                }
            }
            return result
        }

        /// Whether some removed line has a twin among the added ones, the same once spaces are
        /// set aside: the run was moved by indentation. While whitespace shows, such a run stays
        /// a block removed whole and a block added whole, as F.18 draws it, since pairing a line
        /// or two inside it would cut both blocks in pieces. Hiding whitespace folds the twins,
        /// and the lines left between them are paired.
        static func hasIndentedTwins(_ removed: [DiffRow], _ added: [DiffRow]) -> Bool {
            let removedKeys = Set(removed.map { withoutWhitespace($0.text) })
            return added.contains { removedKeys.contains(withoutWhitespace($0.text)) }
        }

        static func worth(_ diff: WordDiff) -> Int {
            1_000 - Int((diff.changedShare * 1_000).rounded())
        }

        static func withoutWhitespace(_ text: String) -> String {
            String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
        }

        static func merged(_ first: DiffThreadMarker?, _ second: DiffThreadMarker?) -> DiffThreadMarker? {
            guard let first else { return second }
            guard let second else { return first }
            return DiffThreadMarker(threadIDs: first.threadIDs + second.threadIDs, firstCommenter: first.firstCommenter,
                                    startedBy: first.startedBy)
        }

        // MARK: Into lines

        func inlineLines() -> [DiffLine] {
            var lines: [DiffLine] = []
            lines.reserveCapacity(items.count)
            for item in items {
                let id = lines.count
                switch item {
                case .header(let row, let summary):
                    lines.append(DiffLine(id: id, kind: .hunkHeader, text: row.text, hunk: summary))
                case .unchanged(let row):
                    lines.append(Self.line(row, kind: .unchanged, id: id))
                case .whitespaceOnly(let old, let new):
                    var line = Self.line(new, kind: .whitespaceOnly, id: id)
                    line.oldLineNumber = old.oldLineNumber
                    line.threads = Self.merged(new.threads, old.threads)
                    lines.append(line)
                case .changed(let old, let new, let words):
                    var line = Self.line(new, kind: .changed, id: id)
                    line.oldLineNumber = old.oldLineNumber
                    line.words = words.runs
                    line.threads = Self.merged(new.threads, old.threads)
                    lines.append(line)
                case .removed(let row):
                    lines.append(Self.line(row, kind: .removed, id: id))
                case .added(let row):
                    lines.append(Self.line(row, kind: .added, id: id))
                }
            }
            Self.markRails(&lines)
            return lines
        }

        func sideBySide() -> [DiffSideRow] {
            var rows: [DiffSideRow] = []
            var pendingRemoved: [DiffLine] = []
            var pendingAdded: [DiffLine] = []
            func flush() {
                for index in 0..<max(pendingRemoved.count, pendingAdded.count) {
                    rows.append(DiffSideRow(id: rows.count, left: index < pendingRemoved.count ? pendingRemoved[index] : nil,
                                            right: index < pendingAdded.count ? pendingAdded[index] : nil))
                }
                pendingRemoved.removeAll(keepingCapacity: true)
                pendingAdded.removeAll(keepingCapacity: true)
            }
            for item in items {
                switch item {
                case .removed(let row):
                    // An added line before this removed one ends the change before it.
                    if !pendingAdded.isEmpty { flush() }
                    pendingRemoved.append(Self.line(row, kind: .removed, id: row.id))
                    continue
                case .added(let row):
                    pendingAdded.append(Self.line(row, kind: .added, id: row.id))
                    continue
                default:
                    flush()
                }
                switch item {
                case .header(_, let summary):
                    rows.append(DiffSideRow(id: rows.count, hunk: summary))
                case .unchanged(let row):
                    let line = Self.line(row, kind: .unchanged, id: row.id)
                    rows.append(DiffSideRow(id: rows.count, left: line, right: line))
                case .whitespaceOnly(let old, let new):
                    var left = Self.line(old, kind: .whitespaceOnly, id: old.id)
                    left.newLineNumber = new.newLineNumber
                    var right = Self.line(new, kind: .whitespaceOnly, id: new.id)
                    right.oldLineNumber = old.oldLineNumber
                    rows.append(DiffSideRow(id: rows.count, left: left, right: right))
                case .changed(let old, let new, let words):
                    var left = Self.line(old, kind: .changed, id: old.id)
                    left.words = words.oldRuns
                    var right = Self.line(new, kind: .changed, id: new.id)
                    right.words = words.newRuns
                    rows.append(DiffSideRow(id: rows.count, left: left, right: right))
                case .removed, .added:
                    break
                }
            }
            flush()
            // Each side is a column of its own, with its own runs of rail.
            var left = rows.map(\.left)
            var right = rows.map(\.right)
            Self.markRails(&left)
            Self.markRails(&right)
            for index in rows.indices {
                rows[index].left = left[index]
                rows[index].right = right[index]
            }
            return rows
        }

        static func line(_ row: DiffRow, kind: DiffLine.Kind, id: Int) -> DiffLine {
            DiffLine(id: id, kind: kind, oldLineNumber: row.oldLineNumber, newLineNumber: row.newLineNumber, text: row.text,
                     hasNoNewlineAtEnd: row.hasNoNewlineAtEnd, threads: row.threads)
        }

        static func markRails(_ lines: inout [DiffLine]) {
            for index in lines.indices where lines[index].rail != nil {
                lines[index].startsRail = index == 0 || lines[index - 1].rail == nil
                lines[index].endsRail = index == lines.count - 1 || lines[index + 1].rail == nil
            }
        }

        static func markRails(_ lines: inout [DiffLine?]) {
            let rails = lines.map { $0?.rail }
            for index in rails.indices where rails[index] != nil {
                let starts = index == 0 || rails[index - 1] == nil
                let ends = index == rails.count - 1 || rails[index + 1] == nil
                lines[index]?.startsRail = starts
                lines[index]?.endsRail = ends
            }
        }
    }
}
