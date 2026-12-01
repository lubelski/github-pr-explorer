import Foundation

/// The Changes toolbar's filter by kind of file (Figma row G.2): each kind the pull request has is
/// a toggle, and the diff shows the files of the kinds that are on, in every folder. Every kind is
/// on when a window opens.
///
/// It is window state, not a setting, by "Window state is not configuration" in
/// `planning/decided.md`: it is where the reader left one window on one pull request, and it
/// changes nothing about what the app does. A kind hidden in one pull request and carried to the
/// next would hide files there that nobody asked to hide. So it lasts while the window is open,
/// each window has its own, and it is not a file, nor reachable from the command line or MCP.
///
/// What it hides says so (lean 6 of the inspector round): `hiddenSummary` is the line the lens
/// shows above the files, with a button that shows every kind again.
public struct PullRequestKindFilter: Sendable, Hashable {
    /// The ids of the kinds that are off.
    public private(set) var hidden: Set<String>

    public init(hiding hidden: Set<String> = []) {
        self.hidden = hidden
    }

    /// Every kind on: how a window opens.
    public static let everything = PullRequestKindFilter()

    public var hidesAny: Bool { !hidden.isEmpty }

    public func shows(_ kind: FileKind) -> Bool { !hidden.contains(kind.id) }

    /// The kind's toggle clicked: on if it was off, off if it was on.
    public func toggling(_ kind: FileKind) -> Self {
        var next = self
        if next.hidden.remove(kind.id) == nil { next.hidden.insert(kind.id) }
        return next
    }

    /// The kind on, the others as they were.
    public func showing(_ kind: FileKind) -> Self {
        var next = self
        next.hidden.remove(kind.id)
        return next
    }

    /// Only this kind on, of the kinds the pull request has.
    public func showingOnly(_ kind: FileKind, of totals: [PullRequestKindTotal]) -> Self {
        PullRequestKindFilter(hiding: Set(totals.map(\.kind.id)).subtracting([kind.id]))
    }

    /// What the filter hides of a pull request, or nil when it hides none of its files.
    public struct Hidden: Sendable, Hashable {
        /// The kinds off that the pull request has, in the order they are shown.
        public var kinds: [FileKind]
        /// Whether every kind the pull request has is off.
        public var isEverything: Bool
        public var files: Int
        public var additions: Int
        public var deletions: Int

        /// "Tests and Docs hidden: 3 files".
        public var text: String {
            let what = isEverything ? "Every kind of file" : PullRequestKindFilter.list(kinds.map(\.name))
            return "\(what) hidden: \(files == 1 ? "1 file" : "\(files) files")"
        }
    }

    /// What it hides of the pull request whose totals by kind these are.
    public func hiddenSummary(_ totals: [PullRequestKindTotal]) -> Hidden? {
        let off = totals.filter { !shows($0.kind) }
        guard !off.isEmpty else { return nil }
        return Hidden(kinds: off.map(\.kind), isEverything: off.count == totals.count,
                      files: off.reduce(0) { $0 + $1.files },
                      additions: off.reduce(0) { $0 + $1.additions },
                      deletions: off.reduce(0) { $0 + $1.deletions })
    }

    /// Names as a sentence lists them: "Tests", "Tests and Docs", "Tests, Docs and Other".
    public static func list(_ names: [String]) -> String {
        guard let last = names.last else { return "" }
        guard names.count > 1 else { return last }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}

extension PullRequestFileFolder {
    /// The folder's files of the kinds the filter shows, by name.
    public func files(shownBy filter: PullRequestKindFilter) -> [ChangedFile] {
        guard filter.hidesAny else { return files }
        return files.filter { file in kind(of: file).map(filter.shows) ?? true }
    }

    /// How many of the folder's files the filter hides.
    public func hiddenCount(by filter: PullRequestKindFilter) -> Int {
        files.count - files(shownBy: filter).count
    }
}
