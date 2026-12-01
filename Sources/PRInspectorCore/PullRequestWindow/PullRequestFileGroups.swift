import Foundation

// The pull request window: what it works out without SwiftUI. The diff is grouped by folder,
// and inside each folder by the kind of file, which the window shows as tabs. It began as the
// `pullRequestWindow` experiment; see `planning/experiments/pullRequestWindow.md`.

/// One folder of the pull request window's diff: the files directly in it, by kind. The kinds
/// are the configured ones (`FileKinds`), in the order they are shown (`displayKinds`).
public struct PullRequestFileFolder: Sendable, Hashable, Identifiable {
    /// The folder's path with a trailing slash, such as `app/checkout/address/`, or empty for
    /// files at the top of the repository.
    public var path: String
    /// The files directly in the folder, by name.
    public var files: [ChangedFile]
    /// The kinds that have files here, in the order they are shown.
    public var kinds: [FileKind]
    /// Each file's kind, by the kind's id, by path.
    private var kindIDs: [String: String]

    public var id: String { path }

    public init(path: String, files: [ChangedFile], kinds rule: FileKinds = .standard) {
        self.path = path
        self.files = files
        var kindIDs: [String: String] = [:]
        for file in files {
            kindIDs[file.path] = rule.kind(of: file.path).id
        }
        self.kindIDs = kindIDs
        let present = Set(kindIDs.values)
        kinds = rule.displayKinds.filter { present.contains($0.id) }
    }

    /// The folder as the window labels it.
    public var title: String { path.isEmpty ? "Top level" : path }

    public var additions: Int { files.reduce(0) { $0 + $1.additions } }
    public var deletions: Int { files.reduce(0) { $0 + $1.deletions } }

    /// The kind of one of its files.
    public func kind(of file: ChangedFile) -> FileKind? {
        kindIDs[file.path].flatMap { id in kinds.first { $0.id == id } }
    }

    /// The files of one kind, by name.
    public func files(of kind: FileKind) -> [ChangedFile] {
        files.filter { kindIDs[$0.path] == kind.id }
    }

    /// How many files of a kind.
    public func count(of kind: FileKind) -> Int { files(of: kind).count }

    /// The tab a folder opens on: the first kind it has, in the order they are shown.
    public var firstKind: FileKind? { kinds.first }

    /// A file's name inside its folder.
    public static func name(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// The folder a path is in, with a trailing slash, or empty at the top.
    public static func folder(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[...slash])
    }
}

extension PullRequestFileFolder {
    /// The files grouped by the folder they are directly in, folders by path and files by name
    /// inside each. Top-level files come first.
    public static func group(_ files: [ChangedFile], kinds: FileKinds = .standard) -> [PullRequestFileFolder] {
        let byFolder = Dictionary(grouping: files) { folder(of: $0.path) }
        return byFolder.keys.sorted { lhs, rhs in
            lhs.localizedStandardCompare(rhs) == .orderedAscending
        }.map { path in
            let sorted = (byFolder[path] ?? []).sorted {
                name(of: $0.path).localizedStandardCompare(name(of: $1.path)) == .orderedAscending
            }
            return PullRequestFileFolder(path: path, files: sorted, kinds: kinds)
        }
    }
}

/// The added and removed line counts of one kind of file across a pull request, for the line of
/// totals at the end of the window's lens bar, with the Changes lens chosen.
public struct PullRequestKindTotal: Sendable, Hashable, Identifiable {
    public var kind: FileKind
    public var files: Int
    public var additions: Int
    public var deletions: Int

    public var id: String { kind.id }

    public init(kind: FileKind, files: Int, additions: Int, deletions: Int) {
        self.kind = kind
        self.files = files
        self.additions = additions
        self.deletions = deletions
    }

    /// One total per kind that has files, in the order the kinds are shown.
    public static func totals(_ files: [ChangedFile], kinds: FileKinds = .standard) -> [PullRequestKindTotal] {
        let byKind = Dictionary(grouping: files) { kinds.kind(of: $0.path).id }
        return kinds.displayKinds.compactMap { kind in
            guard let files = byKind[kind.id], !files.isEmpty else { return nil }
            return PullRequestKindTotal(kind: kind, files: files.count,
                                        additions: files.reduce(0) { $0 + $1.additions },
                                        deletions: files.reduce(0) { $0 + $1.deletions })
        }
    }
}

/// The pull request window's title: the pull request's title, then where it is, so several open
/// windows can be told apart in the title bar, the Window menu and Mission Control.
public enum PullRequestWindowTitle {
    /// "Move session refresh into the auth middleware · acme/api #4826".
    public static func text(for pullRequest: PullRequest) -> String {
        "\(pullRequest.title) · \(reference(for: pullRequest))"
    }

    /// "acme/api #4826".
    public static func reference(for pullRequest: PullRequest) -> String {
        "\(pullRequest.repository.fullName) #\(pullRequest.number)"
    }

    /// The title for a window whose pull request is not in the index.
    public static let missing = "Pull request not found"
}
