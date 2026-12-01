import Foundation
import PRInspectorCore

/// `file-kinds` and `size-breakdowns`: read and change the kinds of file and the size
/// breakdowns in `file-kinds.json`, and which breakdown the Size column shows, `sizeBreakdown`
/// and `sizeBreakdownByRepository` in `settings.json`. The same files Settings, Size Breakdowns
/// reads and writes. Every change is recorded in the folder's history as made by "ctl"; MCP's
/// tools (`MCPServer+FileKinds.swift`) make the same changes through the same functions.
extension ControlCommand {
    static let fileKindsHelp = """
        \(name) file-kinds <command> [--config <folder>]

        The kinds of file, such as Tests or Docs, in \(FileKindsFile.fileName). Each has an id,
        a name, an icon (an SF Symbol's name) and path patterns. Each file is the first kind,
        from the top, with a pattern that matches it, and a file no kind matches is the last kind.
        The pull request window's tabs are these kinds, shown in the file's displayOrder, and
        size breakdowns are made of them. A missing file means the shipped kinds: Tests, Docs,
        Code and Other, tried in that order and shown as Code, Tests, Docs, Other.

        Patterns read as .gitignore's do: * is any run of characters in one name, ? one
        character, ** any number of folders, {a,b} either. A pattern with no / matches a file's
        name in any folder; one with a / matches the whole path from the top. Letters match
        whatever their case unless the pattern has a capital letter.

        Commands:
          file-kinds list [--json]              Every kind in the order they are tried. --json
                                                prints the whole file, kinds and breakdowns, as
                                                \(FileKindsFile.fileName) holds it.
          file-kinds set <id> [--name <name>] [--icon <symbol>] [--path <pattern>]...
                          [--description <text>] [--position N]
                                                Add a kind, or change one. A new kind needs a
                                                name, an icon and a path, and goes first, so its
                                                paths are tried before the others'; --position N
                                                puts it elsewhere (1 is first). Each --path
                                                replaces the kind's patterns with those given.
          file-kinds remove <id>                Remove a kind no breakdown lists.
          file-kinds display-order <id,id,...> | --shipped
                                                The order the pull request window shows the kinds
                                                in: its tabs, the tab a folder opens on, and the
                                                totals in its Changes lens. Kinds left out come after,
                                                in the order they are tried. --shipped goes back to
                                                \(FileKindsFile.shippedDisplayOrder.joined(separator: ",")). Which kind a file is does not change.
          file-kinds match <path>... [--breakdown <id>]
                                                Which kind each path is, or with --breakdown, which
                                                of that breakdown's lines it counts in. Changes
                                                nothing.

        Examples:
          \(name) file-kinds set generated --name Generated --icon gearshape.2 --path '**/__generated__/**' --path '*.generated.*'
          \(name) file-kinds match app/checkout/Form.test.tsx docs/setup.md
          \(name) file-kinds remove generated
        """

    static let sizeBreakdownsHelp = """
        \(name) size-breakdowns <command> [--config <folder>]

        The list's Size column shows each pull request's files and lines added and removed as
        one total. A size breakdown adds a line for each of its kinds of file, then the sum
        under a rule. Each file counts in the first of the breakdown's kinds, from the top of the
        kinds of file, with a pattern that matches it, or else in the breakdown's last kind. The
        breakdowns are in \(FileKindsFile.fileName); which one shows is sizeBreakdown, for every
        repository, and sizeBreakdownByRepository, for those with their own, in settings.json.
        Two ship: \(FileKindsFile.totalOnlyID) (Total only, the default) and \(FileKindsFile.codeTestsDocsID) (Code, tests, docs).

        Commands:
          size-breakdowns list [--json]         Every breakdown with its kinds, and which is in use
                                                for every repository and for each with its own.
          size-breakdowns use <id> [--repository <owner/name>]
                                                Show this breakdown for every repository, or for one.
          size-breakdowns clear <owner/name>    The repository shows the breakdown for every
                                                repository again.
          size-breakdowns set <id> [--name <name>] [--kinds <id,id,...>] [--position N]
                                                Add a breakdown, or change one. A new one needs a
                                                name and its kinds, in the order the lines are drawn.
          size-breakdowns remove <id>           Remove a breakdown that is not in use.

        Examples:
          \(name) size-breakdowns use \(FileKindsFile.codeTestsDocsID)
          \(name) size-breakdowns use \(FileKindsFile.totalOnlyID) --repository acme/docs
          \(name) size-breakdowns set web-api-generated --name "Web, API, generated" --kinds web,api,generated,other
        """

    // MARK: file-kinds

    static func fileKinds(_ arguments: [String], folder: URL) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(fileKindsHelp + "\n", exitCode: 2) : .success(fileKindsHelp + "\n")
        }
        let rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return .success(fileKindsHelp + "\n") }
        let store = ConfigurationStore(folder: folder)
        switch command {
        case "list":
            if let unknown = rest.first(where: { $0 != "--json" }) {
                return .failure("Unknown option: \(unknown).\n\n\(fileKindsHelp)\n", exitCode: 2)
            }
            let snapshot = currentSnapshot(store)
            if rest.contains("--json") { return encodeJSON(snapshot.fileKinds.file) }
            return .success(fileKindLines(snapshot.fileKinds) + "display order\t\(snapshot.fileKinds.displayKinds.map(\.id).joined(separator: ","))\n"
                            + problemLines(snapshot.problems.filter { $0.file == FileKindsFile.fileName }))
        case "display-order":
            guard rest.count == 1 else {
                return .failure("file-kinds display-order needs the kinds' ids separated by commas, such as `file-kinds display-order code,tests,docs,other`, or --shipped.\n", exitCode: 2)
            }
            let ids: [String]? = rest[0] == "--shipped" ? nil
                : rest[0].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if let ids, ids.isEmpty || rest[0].hasPrefix("-") {
                return .failure("file-kinds display-order needs the kinds' ids separated by commas, or --shipped.\n", exitCode: 2)
            }
            return changed(store) { () throws(ConfigurationError) in try store.setFileKindDisplayOrder(ids, author: .commandLine) }
        case "set":
            guard let id = rest.first, !id.hasPrefix("-") else {
                return .failure("file-kinds set needs a kind's id, such as `file-kinds set generated --name Generated --icon gearshape.2 --path '*.generated.*'`.\n", exitCode: 2)
            }
            var change = FileKindChange(id: id)
            var iterator = rest.dropFirst().makeIterator()
            while let option = iterator.next() {
                guard let value = iterator.next() else { return .failure("\(option) needs a value.\n", exitCode: 2) }
                switch option {
                case "--name": change.name = value
                case "--icon": change.icon = value
                case "--description": change.description = value
                case "--path": change.paths = (change.paths ?? []) + [value]
                case "--position":
                    guard let number = Int(value) else { return .failure("--position needs a number, 1 for first.\n", exitCode: 2) }
                    change.position = number
                default: return .failure("Unknown option: \(option).\n\n\(fileKindsHelp)\n", exitCode: 2)
                }
            }
            return changed(store) { () throws(ConfigurationError) in try change.apply(store, author: .commandLine) }
        case "remove":
            guard rest.count == 1, !rest[0].hasPrefix("-") else {
                return .failure("file-kinds remove needs one kind's id, such as `file-kinds remove generated`.\n", exitCode: 2)
            }
            return changed(store) { () throws(ConfigurationError) in try store.removeFileKind(id: rest[0], author: .commandLine) }
        case "match":
            var paths: [String] = []
            var breakdownID: String?
            var iterator = rest.makeIterator()
            while let argument = iterator.next() {
                if argument == "--breakdown" {
                    guard let value = iterator.next() else { return .failure("--breakdown needs a breakdown's id.\n", exitCode: 2) }
                    breakdownID = value
                } else if argument.hasPrefix("--") {
                    return .failure("Unknown option: \(argument).\n\n\(fileKindsHelp)\n", exitCode: 2)
                } else {
                    paths.append(argument)
                }
            }
            guard !paths.isEmpty else { return .failure("file-kinds match needs one or more paths, such as `file-kinds match docs/setup.md`.\n", exitCode: 2) }
            switch matches(paths, breakdown: breakdownID, snapshot: currentSnapshot(store)) {
            case .success(let found): return .success(found.map { "\($0.path)\t\($0.kind)\t\($0.name)\n" }.joined())
            case .failure(let error): return .failure(error.message + "\n")
            }
        default:
            return .failure("Unknown command: file-kinds \(command).\n\n\(fileKindsHelp)\n", exitCode: 2)
        }
    }

    /// One line per kind, in the order they are tried: id, name, icon and patterns.
    static func fileKindLines(_ kinds: FileKinds) -> String {
        kinds.kinds.map { kind in
            let paths = kind.paths.isEmpty ? "(no paths: the files no other kind matches)" : kind.paths.joined(separator: " ")
            return "\(kind.id)\t\(kind.name)\t\(kind.icon)\t\(paths)\n"
        }.joined()
    }

    /// A kind to add or change. What is left nil keeps what the kind has.
    struct FileKindChange {
        var id: String
        var name: String?
        var icon: String?
        var description: String?
        var paths: [String]?
        var position: Int?

        func apply(_ store: ConfigurationStore, author: ChangeAuthor) throws(ConfigurationError) -> String {
            try store.prepare(author: author)
            if let existing = store.snapshot.fileKinds.kind(id: id) {
                var kind = existing
                if let name { kind.name = name }
                if let icon { kind.icon = icon }
                if let description { kind.description = description.isEmpty ? nil : description }
                if let paths { kind.paths = paths }
                return try store.defineFileKind(kind, position: position, author: author)
            }
            guard let name, let icon, let paths, !paths.isEmpty else {
                throw ConfigurationError("There is no kind \(id) yet. A new kind needs a name, an icon and at least one path, such as --name Generated --icon gearshape.2 --path '*.generated.*'.")
            }
            let kind = FileKind(id: id, name: name, icon: icon, description: description.flatMap { $0.isEmpty ? nil : $0 }, paths: paths)
            return try store.defineFileKind(kind, position: position, author: author)
        }
    }

    struct PathMatch: Codable, Equatable {
        var path: String
        /// The kind's id.
        var kind: String
        var name: String
    }

    /// Which kind each path is, or in a breakdown, which of its lines it counts in.
    static func matches(_ paths: [String], breakdown id: String?, snapshot: ConfigurationSnapshot) -> Result<[PathMatch], ControlCommandResultError> {
        let kinds = snapshot.fileKinds
        guard let id else {
            return .success(paths.map { path in
                let kind = kinds.kind(of: path)
                return PathMatch(path: path, kind: kind.id, name: kind.name)
            })
        }
        guard let breakdown = kinds.breakdown(id: id) else {
            return .failure(.init("There is no size breakdown \"\(id)\". Breakdowns: \(kinds.breakdowns.map(\.id).joined(separator: ", "))."))
        }
        guard !breakdown.isTotalOnly else {
            return .failure(.init("\(breakdown.name) has no kinds: it shows the total alone."))
        }
        return .success(paths.compactMap { path in
            kinds.kind(of: path, in: breakdown).map { PathMatch(path: path, kind: $0.id, name: $0.name) }
        })
    }

    // MARK: size-breakdowns

    static func sizeBreakdowns(_ arguments: [String], folder: URL) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(sizeBreakdownsHelp + "\n", exitCode: 2) : .success(sizeBreakdownsHelp + "\n")
        }
        let rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return .success(sizeBreakdownsHelp + "\n") }
        let store = ConfigurationStore(folder: folder)
        switch command {
        case "list":
            if let unknown = rest.first(where: { $0 != "--json" }) {
                return .failure("Unknown option: \(unknown).\n\n\(sizeBreakdownsHelp)\n", exitCode: 2)
            }
            let snapshot = currentSnapshot(store)
            let report = SizeBreakdownsReport(snapshot)
            if rest.contains("--json") { return encodeJSON(report) }
            let problems = snapshot.problems.filter {
                $0.file == FileKindsFile.fileName || ($0.file == ConfigurationSettings.fileName && $0.path.hasPrefix("sizeBreakdown"))
            }
            return .success(report.text + problemLines(problems))
        case "use":
            guard let id = rest.first, !id.hasPrefix("-") else {
                return .failure("size-breakdowns use needs a breakdown's id, such as `size-breakdowns use \(FileKindsFile.codeTestsDocsID)`.\n", exitCode: 2)
            }
            var repository: String?
            let options = Array(rest.dropFirst())
            if !options.isEmpty {
                guard options.count == 2, options[0] == "--repository" else {
                    return .failure("size-breakdowns use takes a breakdown's id and, for one repository, --repository <owner/name>.\n", exitCode: 2)
                }
                repository = options[1]
            }
            return changed(store) { () throws(ConfigurationError) in try store.chooseSizeBreakdown(id, for: repository, author: .commandLine) }
        case "clear":
            let names = rest.filter { $0 != "--repository" }
            guard names.count == 1, !names[0].hasPrefix("-") else {
                return .failure("size-breakdowns clear needs one repository, such as `size-breakdowns clear acme/api`.\n", exitCode: 2)
            }
            return changed(store) { () throws(ConfigurationError) in try store.clearSizeBreakdown(for: names[0], author: .commandLine) }
        case "set":
            guard let id = rest.first, !id.hasPrefix("-") else {
                return .failure("size-breakdowns set needs a breakdown's id, such as `size-breakdowns set tests-only --name \"Tests only\" --kinds tests,other`.\n", exitCode: 2)
            }
            var change = SizeBreakdownChange(id: id)
            var iterator = rest.dropFirst().makeIterator()
            while let option = iterator.next() {
                guard let value = iterator.next() else { return .failure("\(option) needs a value.\n", exitCode: 2) }
                switch option {
                case "--name": change.name = value
                case "--kinds": change.kinds = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                case "--position":
                    guard let number = Int(value) else { return .failure("--position needs a number, 1 for first.\n", exitCode: 2) }
                    change.position = number
                default: return .failure("Unknown option: \(option).\n\n\(sizeBreakdownsHelp)\n", exitCode: 2)
                }
            }
            return changed(store) { () throws(ConfigurationError) in try change.apply(store, author: .commandLine) }
        case "remove":
            guard rest.count == 1, !rest[0].hasPrefix("-") else {
                return .failure("size-breakdowns remove needs one breakdown's id.\n", exitCode: 2)
            }
            return changed(store) { () throws(ConfigurationError) in try store.removeSizeBreakdown(id: rest[0], author: .commandLine) }
        default:
            return .failure("Unknown command: size-breakdowns \(command).\n\n\(sizeBreakdownsHelp)\n", exitCode: 2)
        }
    }

    /// A breakdown to add or change. What is left nil keeps what the breakdown has.
    struct SizeBreakdownChange {
        var id: String
        var name: String?
        var kinds: [String]?
        var position: Int?

        func apply(_ store: ConfigurationStore, author: ChangeAuthor) throws(ConfigurationError) -> String {
            try store.prepare(author: author)
            if var breakdown = store.snapshot.fileKinds.breakdown(id: id) {
                if let name { breakdown.name = name }
                if let kinds { breakdown.kinds = kinds }
                return try store.defineSizeBreakdown(breakdown, position: position, author: author)
            }
            guard let name, let kinds else {
                throw ConfigurationError("There is no size breakdown \(id) yet. A new one needs a name and its kinds, such as --name \"Tests only\" --kinds tests,other.")
            }
            return try store.defineSizeBreakdown(SizeBreakdown(id: id, name: name, kinds: kinds), position: position, author: author)
        }
    }

    /// The breakdowns and which is in use where, as `size-breakdowns list` and MCP's
    /// `size_breakdowns_list` give them.
    struct SizeBreakdownsReport: Codable, Equatable {
        struct Breakdown: Codable, Equatable {
            var id: String
            var name: String
            /// Its kinds' ids, in the order the lines are drawn. Empty shows the total alone.
            var kinds: [String]
        }
        /// The breakdown's id for every repository, `sizeBreakdown`.
        var everyRepository: String
        /// Repositories with their own, `sizeBreakdownByRepository`.
        var repositories: [String: String]
        var breakdowns: [Breakdown]

        init(_ snapshot: ConfigurationSnapshot) {
            everyRepository = snapshot.settings.sizeBreakdown
            repositories = snapshot.settings.sizeBreakdownByRepository
            breakdowns = snapshot.fileKinds.breakdowns.map { Breakdown(id: $0.id, name: $0.name, kinds: $0.kinds) }
        }

        var text: String {
            var lines = breakdowns.map { breakdown in
                "breakdown\t\(breakdown.id)\t\(breakdown.name)\t\(breakdown.kinds.isEmpty ? "(the total alone)" : breakdown.kinds.joined(separator: ","))"
            }
            lines.append("in use\tevery repository\t\(everyRepository)")
            for name in repositories.keys.sorted(by: { $0.lowercased() < $1.lowercased() }) {
                lines.append("in use\t\(name)\t\(repositories[name] ?? "")")
            }
            return lines.map { $0 + "\n" }.joined()
        }
    }

    /// Runs a change and says what it did, with any history problem, or why it was refused.
    private static func changed(_ store: ConfigurationStore, _ change: () throws(ConfigurationError) -> String) -> ControlCommandResult {
        do throws(ConfigurationError) {
            let summary = try change()
            let problems = store.snapshot.problems.filter { !$0.refusesFile && $0.file == ConfigurationSettings.fileName && $0.path.hasPrefix("sizeBreakdown") }
            return .success(summary + ".\n" + historyWarning(store) + problemLines(problems))
        } catch {
            return .failure(error.message + "\n")
        }
    }
}
