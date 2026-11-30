import Foundation

// The pull request window: what it works out without SwiftUI. The diff is grouped by folder,
// and inside each folder by the kind of file, which the window shows as tabs. It began as the
// `pullRequestWindow` experiment; see `planning/experiments/pullRequestWindow.md`.

/// What kind of file a changed file is, for the tabs inside a folder of the pull request
/// window's diff. Worked out from the path alone.
public enum PullRequestFileKind: String, Sendable, Hashable, CaseIterable, Identifiable {
    /// Code that ships: source files in a programming language, styles, markup, queries.
    case application
    /// Tests: a file in a test folder, or named as a test.
    case tests
    /// Prose: Markdown and the formats like it.
    case docs
    /// Everything else: configuration, data, generated files, images.
    case other

    public var id: String { rawValue }

    /// The tab's label.
    public var title: String {
        switch self {
        case .application: "App"
        case .tests: "Tests"
        case .docs: "Docs"
        case .other: "Other"
        }
    }

    /// Extensions of prose files.
    static let docExtensions: Set<String> = ["md", "markdown", "mdx", "rst", "txt", "adoc", "asciidoc", "org"]

    /// Extensions of code: programming languages, styles, markup and queries.
    static let codeExtensions: Set<String> = [
        "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "cxx", "cs", "java", "kt", "kts", "scala", "go", "rs",
        "py", "rb", "php", "pl", "lua", "dart", "ex", "exs", "erl", "hs", "clj", "elm", "zig",
        "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts", "vue", "svelte",
        "css", "scss", "sass", "less", "html", "htm", "sql", "graphql", "gql", "sh", "bash", "zsh", "tf",
    ]

    /// Folder names that hold tests.
    static let testFolders: Set<String> = ["test", "tests", "__tests__", "spec", "specs", "e2e", "testing", "__mocks__", "__snapshots__", "fixtures"]

    /// The kind of the file at `path`. A test folder or a test's name wins over the extension, so
    /// a fixture in `tests/` is a test and `README.md` at the top is docs.
    public init(path: String) {
        let components = path.split(separator: "/").map(String.init)
        let name = components.last ?? path
        let lowerName = name.lowercased()
        let folders = components.dropLast().map { $0.lowercased() }
        let ext = lowerName.contains(".") ? String(lowerName.split(separator: ".").last ?? "") : ""

        let isTest = folders.contains(where: Self.testFolders.contains) || Self.isTestName(name, lowerName: lowerName, ext: ext)
        self = Self.precedence.first { kind in
            switch kind {
            case .tests: isTest
            case .docs: Self.docExtensions.contains(ext)
            case .application: Self.codeExtensions.contains(ext)
            case .other: true
            }
        } ?? .other
    }

    /// The order the kinds are tried in. A file is the first kind that fits, so `init(path:)`
    /// and `explanation` both read it.
    static let precedence: [PullRequestFileKind] = [.tests, .docs, .application, .other]

    /// Examples of each kind's extensions, for `explanation`. A test checks each is in its set.
    static let docExample = "md"
    static let codeExamples = ["swift", "ts"]

    /// When a file is this kind, as `explanation` words it.
    var rule: String {
        switch self {
        case .tests: "it is in a test folder or named as a test"
        case .docs: "it is prose (.\(Self.docExample) and the like)"
        case .application: "it is code (" + Self.codeExamples.map { "." + $0 }.joined(separator: ", ") + " and the like)"
        case .other: "anything else"
        }
    }

    /// How a file's kind is decided, in one sentence, written from the rules above so it cannot
    /// drift from them. Shown on hovering the counts of lines changed by kind.
    public static var explanation: String {
        let parts = precedence.map { kind in
            kind == .other ? "\(kind.title) for \(kind.rule)" : "\(kind.title) if \(kind.rule)"
        }
        let list = parts.dropLast().joined(separator: ", ") + ", and " + parts.last!
        return "Each file counts under the first kind that fits: \(list)."
    }

    /// `checkout.test.ts`, `session_test.go`, `test_session.py`, `SessionTests.swift`.
    static func isTestName(_ name: String, lowerName: String, ext: String) -> Bool {
        guard !ext.isEmpty, codeExtensions.contains(ext) else { return false }
        let stem = String(lowerName.dropLast(ext.count + 1))
        if stem.hasSuffix(".test") || stem.hasSuffix(".spec") || stem.hasSuffix("_test") || stem.hasSuffix("_spec")
            || stem.hasPrefix("test_") { return true }
        // Case matters here, so "Contest.swift" is not a test.
        let originalStem = String(name.dropLast(ext.count + 1))
        return originalStem.hasSuffix("Tests") || originalStem.hasSuffix("Test") || originalStem.hasSuffix("Spec")
    }
}

/// One folder of the pull request window's diff: the files directly in it, by kind.
public struct PullRequestFileFolder: Sendable, Hashable, Identifiable {
    /// The folder's path with a trailing slash, such as `app/checkout/address/`, or empty for
    /// files at the top of the repository.
    public var path: String
    /// The files directly in the folder, by name.
    public var files: [ChangedFile]

    public var id: String { path }

    public init(path: String, files: [ChangedFile]) {
        self.path = path
        self.files = files
    }

    /// The folder as the window labels it.
    public var title: String { path.isEmpty ? "Top level" : path }

    public var additions: Int { files.reduce(0) { $0 + $1.additions } }
    public var deletions: Int { files.reduce(0) { $0 + $1.deletions } }

    /// The kinds that have files here, in the order of `PullRequestFileKind.allCases`.
    public var kinds: [PullRequestFileKind] {
        let present = Set(files.map { PullRequestFileKind(path: $0.path) })
        return PullRequestFileKind.allCases.filter(present.contains)
    }

    /// The files of one kind, by name.
    public func files(of kind: PullRequestFileKind) -> [ChangedFile] {
        files.filter { PullRequestFileKind(path: $0.path) == kind }
    }

    /// How many files of a kind.
    public func count(of kind: PullRequestFileKind) -> Int { files(of: kind).count }

    /// The tab a folder opens on: the first kind it has.
    public var firstKind: PullRequestFileKind { kinds.first ?? .application }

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
    public static func group(_ files: [ChangedFile]) -> [PullRequestFileFolder] {
        let byFolder = Dictionary(grouping: files) { folder(of: $0.path) }
        return byFolder.keys.sorted { lhs, rhs in
            lhs.localizedStandardCompare(rhs) == .orderedAscending
        }.map { path in
            let sorted = (byFolder[path] ?? []).sorted {
                name(of: $0.path).localizedStandardCompare(name(of: $1.path)) == .orderedAscending
            }
            return PullRequestFileFolder(path: path, files: sorted)
        }
    }
}

/// The added and removed line counts of one kind of file across a pull request, for the line of
/// totals under the window's title.
public struct PullRequestKindTotal: Sendable, Hashable, Identifiable {
    public var kind: PullRequestFileKind
    public var files: Int
    public var additions: Int
    public var deletions: Int

    public var id: PullRequestFileKind { kind }

    /// One total per kind that has files, in the order of `PullRequestFileKind.allCases`.
    public static func totals(_ files: [ChangedFile]) -> [PullRequestKindTotal] {
        let byKind = Dictionary(grouping: files) { PullRequestFileKind(path: $0.path) }
        return PullRequestFileKind.allCases.compactMap { kind in
            guard let files = byKind[kind], !files.isEmpty else { return nil }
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
