import Foundation
import PRInspectorCore

/// `config`: read and change the configuration folder, the same files the app's Settings
/// writes. Every change is recorded in the folder's history as made by "ctl".
extension ControlCommand {
    static let configHelp = """
        \(name) config <command> [--config <folder>]

        The configuration folder holds settings.json, shorthands.json, lists.json and
        file-kinds.json. The app watches it and applies a change as soon as it is saved. Every
        valid change is kept as a version. `\(name) shorthands` changes shorthands.json,
        `\(name) lists` changes lists.json, and `\(name) file-kinds` and
        `\(name) size-breakdowns` change file-kinds.json. `\(name) configuration-guide` lists
        every setting's values.

        Commands:
          config path                      Print where the folder is.
          config validate                  Check every file. Exits 1 when any has a problem.
          config show [--json]             The settings, the lists, the shorthands and any
                                           problems.
          config set <key> <value>         Change one setting. Keys: \(ConfigurationStore.settableKeys.joined(separator: ", ")).
          config history [--limit N] [--json]
                                           The versions, newest first: id, time (UTC), who, what.
          config diff <version>            What a version changed.
          config restore <version> [file]  Bring back the folder, or one file, as it was in a
                                           version. The restore is a new version: nothing is lost.
                                           A version from before 2026-11-29 holds the lists as
                                           saved-filters.json; restoring it brings them back as
                                           lists.json.

        Options:
          --config <folder>   Use this folder instead of the app's, which is
                              ~/Library/Application Support/pr-inspector/config.

        Examples:
          \(name) config set appearance dark
          \(name) config set pullRequestSource github
          \(name) config set watchedRepositories "acme/api, acme/web"
          \(name) config history --limit 5
          \(name) config restore 1a2b3c4 settings.json
        """

    /// Takes `--config <folder>` out of the arguments, wherever it is.
    static func configurationFolder(from arguments: inout [String]) -> Result<URL, ControlCommandResultError> {
        guard let index = arguments.firstIndex(of: "--config") else { return .success(ConfigurationStore.defaultFolder) }
        guard index + 1 < arguments.count else { return .failure(.init("--config needs a folder.\n")) }
        let path = (arguments[index + 1] as NSString).expandingTildeInPath
        arguments.removeSubrange(index...index + 1)
        return .success(URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL)
    }

    struct ControlCommandResultError: Error {
        var message: String
        init(_ message: String) { self.message = message }
    }

    // MARK: config

    /// `author` is who the history records for `set` and `restore`: "ctl" from the command
    /// line, "MCP" when MCP's tools call this.
    static func config(_ arguments: [String], folder: URL, author: ChangeAuthor = .commandLine) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(configHelp + "\n", exitCode: 2) : .success(configHelp + "\n")
        }
        let rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return .success(configHelp + "\n") }
        let store = ConfigurationStore(folder: folder)
        switch command {
        case "path":
            return .success(folder.path + "\n")
        case "validate":
            return validate(store)
        case "show":
            return showConfiguration(store, json: rest.contains("--json"))
        case "set":
            guard rest.count == 2 else {
                return .failure("config set needs a key and a value, such as `config set appearance dark`.\n", exitCode: 2)
            }
            do throws(ConfigurationError) {
                let summary = try store.set(key: rest[0], value: rest[1], author: author)
                return .success(summary + ".\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }
        case "history":
            return history(store, arguments: rest)
        case "diff":
            guard rest.count == 1 else { return .failure("config diff needs one version, such as `config diff 1a2b3c4`.\n", exitCode: 2) }
            guard store.exists else { return .failure(noFolder(store)) }
            do throws(ConfigurationError) {
                return .success(try store.diff(rest[0]))
            } catch {
                return .failure(error.message + "\n")
            }
        case "restore":
            guard (1...2).contains(rest.count) else {
                return .failure("config restore needs a version, and optionally one file, such as `config restore 1a2b3c4 settings.json`.\n", exitCode: 2)
            }
            guard store.exists else { return .failure(noFolder(store)) }
            do throws(ConfigurationError) {
                let version = try store.restore(rest[0], file: rest.count == 2 ? rest[1] : nil, author: author)
                let what = rest.count == 2 ? rest[1] : "The configuration"
                guard let version else {
                    return .success("\(what) now matches version \(rest[0]). It matched the latest version, so no new version was needed.\n" + problemLines(store.problems))
                }
                return .success("\(version.summary).\nRecorded as version \(version.shortID). The versions after it are kept.\n" + problemLines(store.problems))
            } catch {
                return .failure(error.message + "\n")
            }
        default:
            return .failure("Unknown command: config \(command).\n\n\(configHelp)\n", exitCode: 2)
        }
    }

    private static func noFolder(_ store: ConfigurationStore) -> String {
        "There is no configuration folder at \(store.folder.path) yet, so there is no history.\n"
    }

    /// Said after a change: history that could not be kept, and a move of saved-filters.json to
    /// lists.json that the change set off and that failed. A change is what moves that file; a
    /// command that only reads reads it where it is.
    static func historyWarning(_ store: ConfigurationStore) -> String {
        var text = store.historyProblem.map { "The change was made, but it was not kept as a version: \($0)\n" } ?? ""
        if case .failed = store.listsFileMove, let report = store.listsFileMove.report { text += "warning: \(report)\n" }
        return text
    }

    static func problemLines(_ problems: [ConfigurationProblem]) -> String {
        problems.map { "problem\t\($0.description)\n" }.joined()
    }

    static func validate(_ store: ConfigurationStore) -> ControlCommandResult {
        guard store.exists else {
            return .success("No configuration folder at \(store.folder.path) yet. The defaults are in use.\n")
        }
        let snapshot = store.reload()
        let shorthandsFile = FileManager.default.fileExists(atPath: store.shorthandsURL.path) ? [ShorthandsFile.fileName] : []
        let fileKindsFile = FileManager.default.fileExists(atPath: store.fileKindsURL.path) ? [FileKindsFile.fileName] : []
        // saved-filters.json, the lists' file until 2026-11-29, is the one in use until it is moved.
        let manager = FileManager.default
        let earlierInUse = !manager.fileExists(atPath: store.listsURL.path) && manager.fileExists(atPath: store.earlierListsURL.path)
        let files = [ConfigurationSettings.fileName] + shorthandsFile + [earlierInUse ? ListsFile.earlierFileName : ListsFile.fileName]
            + fileKindsFile
        var lines: [String] = []
        for file in files {
            let problems = snapshot.problems.filter { $0.file == file }
            if !FileManager.default.fileExists(atPath: store.url(for: file).path) {
                lines.append("ok\t\(file) (missing, so the defaults are used)")
            } else if problems.isEmpty {
                lines.append("ok\t\(file)")
            } else {
                for problem in problems {
                    lines.append("\(problem.refusesFile ? "invalid" : "problem")\t\(problem.description)")
                }
            }
        }
        for problem in snapshot.problems where !files.contains(problem.file) {
            lines.append("problem\t\(problem.description)")
        }
        // Two things sharing a shorthand is allowed. It is a warning, not a problem.
        let text = lines.map { $0 + "\n" }.joined() + clashLines(snapshot.shorthands)
        if snapshot.problems.isEmpty { return .success(text) }
        let count = snapshot.problems.count
        return ControlCommandResult(exitCode: 1, output: text, errorOutput: "\(count) \(count == 1 ? "problem" : "problems") found.\n")
    }

    struct ConfigurationReport: Codable {
        var folder: String
        var folderExists: Bool
        var settings: ConfigurationSettings
        var shorthands: ShorthandsReport
        /// Pull Requests first, then the lists in their order.
        var lists: [SavedFilter]
        /// The kinds of file and the size breakdowns, as `file-kinds.json` holds them, or the
        /// shipped ones when it is missing.
        var fileKinds: FileKindsFile
        var problems: [ConfigurationProblem]
    }

    static func report(_ store: ConfigurationStore) -> ConfigurationReport {
        let snapshot = store.exists ? store.reload() : .builtIn
        return ConfigurationReport(
            folder: store.folder.path, folderExists: store.exists, settings: snapshot.settings,
            shorthands: ShorthandsReport(snapshot.shorthands),
            lists: snapshot.filters,
            fileKinds: snapshot.fileKinds.file,
            problems: snapshot.problems)
    }

    static func showConfiguration(_ store: ConfigurationStore, json: Bool) -> ControlCommandResult {
        let report = report(store)
        if json { return encodeJSON(report) }
        let settings = report.settings
        var text = "Folder      \(report.folder)\(report.folderExists ? "" : " (not created yet)")\n"
        text += "\nSettings (settings.json)\n"
        text += "  appearance                \(settings.appearance.rawValue)\n"
        text += "  updatesAutomatically      \(settings.updatesAutomatically)\n"
        text += "  pullRequestSource         \(settings.pullRequestSource.rawValue)\n"
        text += "  syncIntervalSeconds       \(settings.syncIntervalSeconds)\n"
        text += "  watchedRepositories       \(settings.watchedRepositories.isEmpty ? "(none)" : settings.watchedRepositories.joined(separator: ", "))\n"
        text += "  unwatchedRepositories     \(settings.unwatchedRepositories.isEmpty ? "(none)" : settings.unwatchedRepositories.joined(separator: ", "))\n"
        text += "  sizeBreakdown             \(settings.sizeBreakdown)\n"
        let own = settings.sizeBreakdownByRepository.keys.sorted { $0.lowercased() < $1.lowercased() }
        text += "  sizeBreakdownByRepository \(own.isEmpty ? "(none)" : own.map { "\($0)=\(settings.sizeBreakdownByRepository[$0] ?? "")" }.joined(separator: ", "))\n"
        text += "  diffHidesWhitespace       \(settings.diffHidesWhitespace)\n"
        text += "  diffMarksChangedWords     \(settings.diffMarksChangedWords)\n"
        text += "  diffGraysUnchangedLines   \(settings.diffGraysUnchangedLines)\n"
        text += "  diffShowsLineNumbers      \(settings.diffShowsLineNumbers)\n"
        text += "  diffCodeSize              \(settings.diffCodeSize)\n"
        text += "  diffLineSpacing           \(settings.diffLineSpacing.rawValue)\n"
        if Experiment.allCases.isEmpty {
            text += "  experiments               none right now\n"
        } else {
            for experiment in Experiment.allCases {
                text += "  experiments.\(experiment.key)  \(settings.isOn(experiment))\n"
            }
        }
        text += "\nLists (\(ListsFile.fileName)), in the navigation list's order\n"
        for saved in report.lists {
            text += "  \(saved.id)\t\(saved.name)\t\(saved.summary)\n"
            // The sort, grouping and description, under the list, where it has any.
            if !saved.arrangement.isStandard { text += "    \(saved.arrangement.words)\n" }
            if let description = SavedFilter.cleanDescription(saved.description) { text += "    Description: \(description)\n" }
        }
        text += "\nKinds of file (\(FileKindsFile.fileName)), in the order they are tried\n"
        text += fileKindLines(report.fileKinds.rule).split(separator: "\n").map { "  \($0)\n" }.joined()
        text += "\nSize breakdowns (\(FileKindsFile.fileName))\n"
        for breakdown in report.fileKinds.breakdowns {
            text += "  \(breakdown.id)\t\(breakdown.name)\t\(breakdown.kinds.isEmpty ? "(the total alone)" : breakdown.kinds.joined(separator: ","))\n"
        }
        text += "\nShorthands (shorthands.json)\n"
        let shorthands = (store.exists ? store.snapshot : .builtIn).shorthands
        text += shorthandLines(shorthands).split(separator: "\n").map { "  \($0)\n" }.joined()
        if !report.problems.isEmpty {
            text += "\nProblems\n" + report.problems.map { "  \($0.description)\n" }.joined()
        }
        return .success(text)
    }

    static func history(_ store: ConfigurationStore, arguments: [String]) -> ControlCommandResult {
        var limit: Int?
        var json = false
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--limit":
                guard let value = iterator.next(), let number = Int(value), number > 0 else {
                    return .failure("--limit needs a number above zero.\n", exitCode: 2)
                }
                limit = number
            case "--json": json = true
            default: return .failure("Unknown option: \(argument).\n\n\(configHelp)\n", exitCode: 2)
            }
        }
        guard store.exists else { return .success("No configuration folder at \(store.folder.path) yet, so there is no history.\n") }
        do throws(ConfigurationError) {
            let versions = try store.versions(limit: limit)
            if json { return encodeJSON(versions) }
            let lines = versions.map { version in
                "\(version.shortID)\t\(historyTime(version.date))\t\(version.author.isEmpty ? "unknown" : version.author)\t\(version.summary)\n"
            }
            return .success(lines.joined())
        } catch {
            return .failure(error.message + "\n")
        }
    }

    static func historyTime(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).dateTimeSeparator(.space)) + " UTC"
    }

    static func encodeJSON(_ value: some Encodable) -> ControlCommandResult {
        do {
            let data = try PRInspectorJSON.encoder().encode(value)
            return .success(String(decoding: data, as: UTF8.self) + "\n")
        } catch {
            return .failure("Could not encode JSON: \(error)\n")
        }
    }
}
