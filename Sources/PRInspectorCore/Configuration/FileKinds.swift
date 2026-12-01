import Foundation

// The kinds of file and the size breakdowns, from `file-kinds.json` in the configuration folder
// (Figma rows F.13 and F.15). Until 2026-11-30 the kinds were a rule fixed in code, App, Tests,
// Docs and Other. The shipped kinds below sort every path as that rule did, and a team that
// counts tests or generated files another way changes the file.

/// One kind of file, such as Tests: a name, an icon, and the paths that are this kind.
public struct FileKind: Codable, Sendable, Hashable, Identifiable {
    /// Lowercase letters, digits and hyphens, such as `tests`. A breakdown names kinds by it.
    public var id: String
    /// What the app calls it, such as "Tests".
    public var name: String
    /// An SF Symbol's name, such as `checkmark`, drawn beside the kind's line in the Size column.
    public var icon: String
    /// One line for people saying which files are this kind. The paths decide; this explains.
    public var description: String?
    /// Path patterns (`PathPattern`). A file is this kind when any matches and no kind above it
    /// matched first. The last kind may have none: every file no kind matches is the last kind.
    public var paths: [String]

    public init(id: String, name: String, icon: String, description: String? = nil, paths: [String]) {
        self.id = id
        self.name = name
        self.icon = icon
        self.description = description
        self.paths = paths
    }
}

/// A size breakdown: a name and the kinds of file the Size column gives a line each, in the order
/// it draws them, with the sum under a rule. One with no kinds shows the total alone.
///
/// A breakdown sorts files among its own kinds only: each file counts in the first of them, in
/// the order of the kinds of file, whose paths match it, or in the breakdown's last kind when none
/// does. So a kind another breakdown adds never takes files from this one, and the lines always
/// add up to the sum.
public struct SizeBreakdown: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// Kinds' ids, in the order the lines are drawn.
    public var kinds: [String]

    public init(id: String, name: String, kinds: [String]) {
        self.id = id
        self.name = name
        self.kinds = kinds
    }

    /// True when it shows the total alone.
    public var isTotalOnly: Bool { kinds.isEmpty }

    /// "Total only", shown wherever a breakdown that is named cannot be found.
    public static let totalOnly = SizeBreakdown(id: FileKindsFile.totalOnlyID, name: "Total only", kinds: [])
}

/// `file-kinds.json` in the configuration folder: the kinds of file, in the order they are tried,
/// the order the pull request window shows them in, and the size breakdowns. A missing file means
/// `defaults`. Which breakdown the Size column
/// shows is a setting, `sizeBreakdown` and `sizeBreakdownByRepository` in `settings.json`. The
/// schema is `schemas/file-kinds.schema.json`, and a test keeps the two in step.
public struct FileKindsFile: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1
    public static let fileName = "file-kinds.json"
    /// The id of the breakdown that shows the total alone, the default.
    public static let totalOnlyID = "total"
    /// The id of the breakdown that ships ready to switch on.
    public static let codeTestsDocsID = "code-tests-docs"

    public var formatVersion: Int
    /// In the order they are tried: each file is the first kind whose paths match it.
    public var kinds: [FileKind]
    /// Kinds' ids in the order the pull request window shows them: its tabs, the tab a folder
    /// opens on, and the line of totals under its title. Kinds it leaves out come after it, in the
    /// order of `kinds`. Nil, as in a file without it, is `shippedDisplayOrder`. It changes no
    /// file's kind: tests are tried before code, and code is shown first.
    public var displayOrder: [String]?
    public var breakdowns: [SizeBreakdown]

    public init(formatVersion: Int = currentFormatVersion, kinds: [FileKind], displayOrder: [String]? = nil, breakdowns: [SizeBreakdown]) {
        self.formatVersion = formatVersion
        self.kinds = kinds
        self.displayOrder = displayOrder
        self.breakdowns = breakdowns
    }

    /// The order a file without `displayOrder` shows its kinds in: the order the pull request
    /// window had before the kinds were a file, App (now Code), Tests, Docs, Other. An id the file
    /// has no kind for is skipped.
    public static let shippedDisplayOrder = ["code", "tests", "docs", "other"]

    /// The kinds in the order they are shown: `displayOrder`, or the shipped order, then the
    /// kinds left out, in the order they are tried.
    public var displayKinds: [FileKind] {
        let order = displayOrder ?? Self.shippedDisplayOrder
        let listed = order.compactMap { id in kinds.first { $0.id == id } }
        let ids = Set(listed.map(\.id))
        return listed + kinds.filter { !ids.contains($0.id) }
    }

    static let shape = JSONKeyCheck.Shape.object([
        "formatVersion": .value,
        "displayOrder": .array(.value),
        "kinds": .array(.object(["id": .value, "name": .value, "icon": .value, "description": .value, "paths": .array(.value)])),
        "breakdowns": .array(.object(["id": .value, "name": .value, "kinds": .array(.value)])),
    ])

    // MARK: The shipped kinds and breakdowns

    /// Extensions of code: programming languages, styles, markup and queries. A name ending in
    /// Test or starting test_ is a test only with one of these.
    static let codeExtensions = [
        "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "cxx", "cs", "java", "kt", "kts", "scala", "go", "rs",
        "py", "rb", "php", "pl", "lua", "dart", "ex", "exs", "erl", "hs", "clj", "elm", "zig",
        "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts", "vue", "svelte",
        "css", "scss", "sass", "less", "html", "htm", "sql", "graphql", "gql", "sh", "bash", "zsh", "tf",
    ]
    /// Extensions of prose.
    static let docExtensions = ["md", "markdown", "mdx", "rst", "txt", "adoc", "asciidoc", "org"]
    /// Folders that hold tests.
    static let testFolders = ["test", "tests", "__tests__", "spec", "specs", "e2e", "testing", "__mocks__", "__snapshots__", "fixtures"]

    public static var defaults: FileKindsFile {
        let code = "{" + codeExtensions.joined(separator: ",") + "}"
        return FileKindsFile(
            kinds: [
                FileKind(id: "tests", name: "Tests", icon: "checkmark",
                         description: "In a test folder, or named as a test, such as checkout.test.ts or SessionTests.swift",
                         paths: [
                            "**/{" + testFolders.joined(separator: ",") + "}/**",
                            "*{.test,.spec,_test,_spec}.\(code)",
                            "test_*.\(code)",
                            "*{Test,Tests,Spec}.\(code)",
                         ]),
                FileKind(id: "docs", name: "Docs", icon: "paragraphsign",
                         description: "Prose: Markdown and the formats like it",
                         paths: ["*.{" + docExtensions.joined(separator: ",") + "}"]),
                FileKind(id: "code", name: "Code", icon: "curlybraces",
                         description: "A programming language, styles, markup or queries",
                         paths: ["*.\(code)"]),
                FileKind(id: "other", name: "Other", icon: "ellipsis",
                         description: "Everything else: configuration, data, generated files and images",
                         paths: []),
            ],
            displayOrder: shippedDisplayOrder,
            breakdowns: [
                .totalOnly,
                SizeBreakdown(id: codeTestsDocsID, name: "Code, tests, docs", kinds: ["code", "tests", "docs", "other"]),
            ])
    }

    /// The kinds, ready to sort paths with.
    public var rule: FileKinds { FileKinds(self) }

    // MARK: Reading and writing

    /// Sorted keys and pretty printed, the same bytes on every run.
    public func encoded() throws -> Data {
        var data = try PRInspectorJSON.encoder().encode(self)
        data.append(0x0A)
        return data
    }

    /// Reads a file. Problems name where in the file and what is wrong.
    public static func decode(_ data: Data, fileName: String = fileName) throws(ConfigurationFileError) -> FileKindsFile {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: shape)
        let file: FileKindsFile
        do {
            file = try PRInspectorJSON.decoder().decode(FileKindsFile.self, from: data)
        } catch let error as DecodingError {
            throw ConfigurationFileError.describe(error, fileName: fileName)
        } catch {
            throw ConfigurationFileError(fileName: fileName, problem: error.localizedDescription)
        }
        guard file.formatVersion == currentFormatVersion else {
            throw ConfigurationFileError(fileName: fileName, path: "formatVersion",
                                         problem: "format version \(file.formatVersion) is not one this app reads. It reads version \(currentFormatVersion).")
        }
        if let problem = file.problem() {
            throw ConfigurationFileError(fileName: fileName, path: problem.path, problem: problem.message)
        }
        return file
    }

    /// What is wrong with the kinds and breakdowns, with where, or nil when they are fine.
    public func problem() -> (path: String, message: String)? {
        if kinds.isEmpty {
            return ("kinds", "there are no kinds of file. Keep at least one: every file no kind matches is the last kind")
        }
        var kindIDs: [String: Int] = [:]
        for (position, kind) in kinds.enumerated() {
            let place = "kinds[\(position)]"
            if !SavedFilter.isValidID(kind.id) {
                return ("\(place).id", "\"\(kind.id)\" cannot be a kind's id. Use lowercase letters, digits and hyphens, such as \"generated\"")
            }
            if let earlier = kindIDs[kind.id] {
                return ("\(place).id", "the id \"\(kind.id)\" is also the id of kinds[\(earlier)]. Each kind needs its own")
            }
            kindIDs[kind.id] = position
            if kind.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ("\(place).name", "the kind \(kind.id) has no name")
            }
            if kind.icon.trimmingCharacters(in: .whitespaces).isEmpty {
                return ("\(place).icon", "the kind \(kind.id) has no icon. Name an SF Symbol, such as \"doc\"")
            }
            for (index, text) in kind.paths.enumerated() {
                do throws(PathPatternError) {
                    _ = try PathPattern(text)
                } catch {
                    return ("\(place).paths[\(index)]", "the pattern \"\(text)\" \(error.problem)")
                }
            }
        }
        var shown = Set<String>()
        for (index, id) in (displayOrder ?? []).enumerated() {
            if kindIDs[id] == nil {
                return ("displayOrder[\(index)]", "there is no kind \"\(id)\". Kinds: \(kinds.map(\.id).joined(separator: ", "))")
            }
            if !shown.insert(id).inserted {
                return ("displayOrder[\(index)]", "\(id) is in the display order twice")
            }
        }
        var breakdownIDs: [String: Int] = [:]
        for (position, breakdown) in breakdowns.enumerated() {
            let place = "breakdowns[\(position)]"
            if !SavedFilter.isValidID(breakdown.id) {
                return ("\(place).id", "\"\(breakdown.id)\" cannot be a breakdown's id. Use lowercase letters, digits and hyphens, such as \"web-api-generated\"")
            }
            if let earlier = breakdownIDs[breakdown.id] {
                return ("\(place).id", "the id \"\(breakdown.id)\" is also the id of breakdowns[\(earlier)]. Each breakdown needs its own")
            }
            breakdownIDs[breakdown.id] = position
            if breakdown.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ("\(place).name", "the breakdown \(breakdown.id) has no name")
            }
            var seen = Set<String>()
            for (index, id) in breakdown.kinds.enumerated() {
                if kindIDs[id] == nil {
                    return ("\(place).kinds[\(index)]", "there is no kind \"\(id)\". Kinds: \(kinds.map(\.id).joined(separator: ", "))")
                }
                if !seen.insert(id).inserted {
                    return ("\(place).kinds[\(index)]", "\(id) is in the breakdown \(breakdown.id) twice")
                }
            }
        }
        return nil
    }
}

/// The kinds of file, ready to say what kind a path is, and the size breakdowns. Everything that
/// sorts files by kind reads it: the Size column and the pull request window's tabs.
///
/// Each file is the first kind, from the top, with a path pattern that matches it. A file that
/// matches none is the last kind. What it works out for a path is kept, so a long list is sorted
/// once. Two are equal when their files are.
public struct FileKinds: Sendable, Hashable {
    public let file: FileKindsFile
    private let patterns: [[PathPattern]]
    private let known: KnownKinds

    public init(_ file: FileKindsFile) {
        self.file = file
        patterns = file.kinds.map { kind in kind.paths.compactMap { try? PathPattern($0) } }
        displayKinds = file.displayKinds
        known = KnownKinds()
    }

    /// The shipped kinds and breakdowns.
    public static let standard = FileKinds(.defaults)

    /// In the order they are tried.
    public var kinds: [FileKind] { file.kinds }
    /// In the order the pull request window shows them (`FileKindsFile.displayKinds`).
    public let displayKinds: [FileKind]
    public var breakdowns: [SizeBreakdown] { file.breakdowns }

    public func kind(id: String) -> FileKind? { file.kinds.first { $0.id == id } }
    public func breakdown(id: String) -> SizeBreakdown? { file.breakdowns.first { $0.id == id } }

    /// The kind of the file at `path`.
    public func kind(of path: String) -> FileKind {
        file.kinds[position(of: path)]
    }

    /// The kind the file at `path` counts as in `breakdown`: the first of the breakdown's kinds,
    /// in the order of the kinds, whose paths match it, or the breakdown's last kind. Nil for a
    /// breakdown with no kinds.
    public func kind(of path: String, in breakdown: SizeBreakdown) -> FileKind? {
        guard let last = breakdown.kinds.last else { return nil }
        let own = Set(breakdown.kinds)
        let first = position(of: path)
        // The first kind of all that matches is the first of the breakdown's, when it is one.
        if own.contains(file.kinds[first].id) { return file.kinds[first] }
        let subjects = Subjects(path: path, name: String(path.split(separator: "/").last ?? Substring(path)))
        for position in file.kinds.indices.dropFirst(first + 1) where own.contains(file.kinds[position].id) {
            if patterns[position].contains(where: { $0.matches(prepared: subjects.subject(for: $0)) }) { return file.kinds[position] }
        }
        return kind(id: last)
    }

    /// Where in `kinds` the kind of the file at `path` is.
    public func position(of path: String) -> Int {
        if let position = known.position(of: path) { return position }
        let name = String(path.split(separator: "/").last ?? Substring(path))
        let subjects = Subjects(path: path, name: name)
        let position = patterns.firstIndex { $0.contains { $0.matches(prepared: subjects.subject(for: $0)) } }
            ?? file.kinds.count - 1
        known.remember(position, for: path)
        return position
    }

    /// How a file's kind is decided, in a sentence or two, for a tooltip or Settings.
    public var explanation: String {
        guard let last = file.kinds.last else { return "" }
        return "Each file is the first kind, from the top, with a path that matches it. A file no kind matches is \(last.name)."
    }

    /// How a breakdown sorts files, in two sentences.
    public static let breakdownExplanation = "A breakdown sorts each file among its own kinds: the first of them, from the top of the kinds of file, with a path that matches it, or else the breakdown's last kind. So its lines always add up to the sum, and a kind another breakdown adds takes no files from it."

    public static func == (lhs: FileKinds, rhs: FileKinds) -> Bool { lhs.file == rhs.file }
    public func hash(into hasher: inout Hasher) { hasher.combine(file) }

    /// A path in the four forms a pattern may want: the whole path or the name, as written or
    /// lowercased, each worked out once.
    private final class Subjects {
        let path: String
        let name: String
        lazy var pathAsWritten = Array(path.unicodeScalars)
        lazy var pathLowercased = Array(path.lowercased().unicodeScalars)
        lazy var nameAsWritten = Array(name.unicodeScalars)
        lazy var nameLowercased = Array(name.lowercased().unicodeScalars)

        init(path: String, name: String) {
            self.path = path
            self.name = name
        }

        func subject(for pattern: PathPattern) -> [Unicode.Scalar] {
            switch (pattern.matchesName, pattern.ignoresCase) {
            case (true, true): nameLowercased
            case (true, false): nameAsWritten
            case (false, true): pathLowercased
            case (false, false): pathAsWritten
            }
        }
    }
}

/// The kinds already worked out, by path. Shared between copies of one `FileKinds`, and safe to
/// use from any thread.
private final class KnownKinds: @unchecked Sendable {
    private let lock = NSLock()
    private var positions: [String: Int] = [:]

    func position(of path: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return positions[path]
    }

    func remember(_ position: Int, for path: String) {
        lock.lock()
        defer { lock.unlock() }
        positions[path] = position
    }
}

// MARK: - Which breakdown shows where

/// What the Size column shows for each repository: the kinds of file and the breakdowns, from
/// `file-kinds.json`, and which breakdown is chosen for every repository and for each repository
/// with its own, from `settings.json`.
public struct SizeBreakdownChoice: Sendable, Hashable {
    public var kinds: FileKinds
    /// The breakdown's id for every repository.
    public var everywhere: String
    /// Breakdowns' ids by `owner/name`, for repositories with their own.
    public var byRepository: [String: String]

    public init(kinds: FileKinds = .standard, everywhere: String = FileKindsFile.totalOnlyID, byRepository: [String: String] = [:]) {
        self.kinds = kinds
        self.everywhere = everywhere
        self.byRepository = byRepository
    }

    public init(kinds: FileKinds, settings: ConfigurationSettings) {
        self.init(kinds: kinds, everywhere: settings.sizeBreakdown, byRepository: settings.sizeBreakdownByRepository)
    }

    /// The total alone for every repository, with the shipped kinds.
    public static let standard = SizeBreakdownChoice()

    /// The breakdown for a repository: its own, or else the one for every repository. One that
    /// cannot be found shows the total alone.
    public func breakdown(for repository: Repository) -> SizeBreakdown {
        let id = byRepository.first { $0.key.lowercased() == repository.fullName.lowercased() }?.value ?? everywhere
        return kinds.breakdown(id: id) ?? .totalOnly
    }
}

// MARK: - Sizes by kind

/// The lines of the Size column for a breakdown: a line per kind of file, in the breakdown's
/// order, each with its files and lines added and removed. A kind with no files has no line.
public struct PullRequestSizeLine: Sendable, Hashable, Identifiable {
    /// The kind's id.
    public var id: String
    public var name: String
    public var icon: String
    public var files: Int
    public var additions: Int
    public var deletions: Int

    public init(kind: FileKind, files: Int, additions: Int, deletions: Int) {
        id = kind.id
        name = kind.name
        icon = kind.icon
        self.files = files
        self.additions = additions
        self.deletions = deletions
    }

    public var filesText: String { String(files) }
    public var addedText: String { "+\(additions)" }
    public var removedText: String { "\u{2212}\(deletions)" }

    /// "Tests: 95 files, 116 lines added and 655 removed".
    public var words: String {
        "\(name): \(files) \(files == 1 ? "file" : "files"), \(additions) \(additions == 1 ? "line" : "lines") added and \(deletions) removed"
    }

    /// The lines `breakdown` gives `files`: each file counts in the line of the kind it is in the
    /// breakdown (`FileKinds.kind(of:in:)`). Empty for a breakdown with no kinds.
    public static func lines(_ files: [ChangedFile], breakdown: SizeBreakdown, kinds: FileKinds) -> [PullRequestSizeLine] {
        guard let last = breakdown.kinds.last else { return [] }
        let byLine = Dictionary(grouping: files) { file in kinds.kind(of: file.path, in: breakdown)?.id ?? last }
        return breakdown.kinds.compactMap { id in
            guard let files = byLine[id], !files.isEmpty, let kind = kinds.kind(id: id) else { return nil }
            return PullRequestSizeLine(kind: kind, files: files.count,
                                       additions: files.reduce(0) { $0 + $1.additions },
                                       deletions: files.reduce(0) { $0 + $1.deletions })
        }
    }
}
