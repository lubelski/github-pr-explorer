import Foundation

/// A problem with one file in the configuration folder.
public struct ConfigurationProblem: Sendable, Hashable, CustomStringConvertible, Codable {
    /// The file, relative to the configuration folder, such as `lists.json`.
    public var file: String
    /// Where in the file, such as `watchedRepositories[0]`. Empty for the whole file.
    public var path: String
    public var problem: String
    /// True when the file was refused: it is not applied, and the last version that worked,
    /// if there was one, is still in use. False for a file that was applied but points at
    /// something missing.
    public var refusesFile: Bool
    /// True when a refused file had an earlier version that worked, and that version is in use.
    public var lastGoodInUse: Bool

    public init(file: String, path: String = "", problem: String, refusesFile: Bool = true, lastGoodInUse: Bool = false) {
        self.file = file
        self.path = path
        self.problem = problem
        self.refusesFile = refusesFile
        self.lastGoodInUse = lastGoodInUse
    }

    init(_ error: ConfigurationFileError, file: String, lastGoodInUse: Bool) {
        self.init(file: file, path: error.path, problem: error.problem, refusesFile: true, lastGoodInUse: lastGoodInUse)
    }

    /// What happens because of the problem, in a sentence.
    public var consequence: String {
        guard refusesFile else { return "" }
        return lastGoodInUse ? "The last version that worked is still in use." : "It is not in use."
    }

    public var description: String {
        let place = path.isEmpty ? file : "\(file), at \(path)"
        let sentence = problem.last.map { ".!?".contains($0) } == true ? problem : problem + "."
        return [place + ": " + sentence, consequence].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Everything the configuration folder says, as one value, and what is wrong with it.
public struct ConfigurationSnapshot: Sendable, Hashable {
    public var settings: ConfigurationSettings
    /// From `shorthands.json`. None when the file is missing.
    public var shorthands: Shorthands
    /// The lists from `lists.json`, in their order, without Pull Requests.
    public var savedFilters: [SavedFilter]
    /// Pull Requests' own sort and grouping, from `pullRequestsList` in `lists.json`.
    public var pullRequestsArrangement: ListArrangement
    /// The kinds of file and the size breakdowns, from `file-kinds.json`. The shipped ones when
    /// the file is missing.
    public var fileKinds: FileKinds
    public var problems: [ConfigurationProblem]

    public init(settings: ConfigurationSettings = .defaults, shorthands: Shorthands = .none,
                savedFilters: [SavedFilter] = ListsFile.defaults.lists,
                pullRequestsArrangement: ListArrangement = .standard,
                fileKinds: FileKinds = .standard,
                problems: [ConfigurationProblem] = []) {
        self.settings = settings
        self.shorthands = shorthands
        self.savedFilters = savedFilters
        self.pullRequestsArrangement = pullRequestsArrangement
        self.fileKinds = fileKinds
        self.problems = problems
    }

    /// The size breakdown the Size column shows for a repository's pull requests: the
    /// repository's own, or else the one for every repository. One the settings name that
    /// `file-kinds.json` does not have shows the total alone, and is a problem.
    public func sizeBreakdown(for repository: Repository) -> SizeBreakdown {
        sizeBreakdownChoice.breakdown(for: repository)
    }

    /// The kinds of file, and which size breakdown each repository shows.
    public var sizeBreakdownChoice: SizeBreakdownChoice { SizeBreakdownChoice(kinds: fileKinds, settings: settings) }

    /// The size breakdown for every repository, or the total alone when it cannot be found.
    public var sizeBreakdownEverywhere: SizeBreakdown {
        fileKinds.breakdown(id: settings.sizeBreakdown) ?? .totalOnly
    }

    /// Pull Requests first, with its arrangement, then the lists in their order.
    public var filters: [SavedFilter] { [.everything(arranged: pullRequestsArrangement)] + savedFilters }

    /// A list by id, Pull Requests included.
    public func filter(id: String) -> SavedFilter? { filters.first { $0.id == id } }

    /// The defaults, as before there is a folder.
    public static var builtIn: ConfigurationSnapshot { ConfigurationSnapshot() }
}

/// Why the store could not make a change. The files are as they were.
public struct ConfigurationError: Error, Sendable, Hashable, CustomStringConvertible {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// The configuration folder: reads it, checks it, writes changes to it, and keeps its history.
///
/// The folder holds `settings.json`, `shorthands.json` when any are set, `lists.json`,
/// `file-kinds.json` once the kinds of file or the size breakdowns change, and a `README.md`
/// that explains them. A folder from before 2026-11-29 has `saved-filters.json`
/// in place of `lists.json`, which `moveEarlierListsFile` moves once (`ConfigurationStore+ListsFileMove.swift`). A folder from before 2026-11-29 may also hold
/// `stars.json` and a `layouts/` folder of layout files (`retiredFiles`). Nothing reads them any
/// more, and they are left as they are. A file that does not validate is never applied: the last version that
/// worked stays in use and the problem is reported with the file, where in it, and what is
/// wrong. Every valid change is committed to the folder's git repository, whoever made it, by
/// `ConfigurationHistory`. History never stops a save: when git fails, the change is made and
/// `historyProblem` says why it was not kept.
///
/// The store is not tied to a thread, but it is not meant to be shared between them: the app
/// uses it on the main actor, and `ctl` from its one thread.
public final class ConfigurationStore {
    public static let readmeFileName = "README.md"
    /// Files and folders that earlier versions kept here and nothing reads now. They are left as
    /// they are, never checked and never a problem, and History keeps their versions.
    /// `stars.json` held the stars and the favorites' order until 2026-11-29.
    public static let retiredFiles: Set<String> = ["stars.json", "layouts"]

    /// `~/Library/Application Support/pr-inspector/config`, inside `SupportFolder.defaultFolder`.
    /// Only the app and `ctl` use it, after `SupportFolder.prepareForLaunch()` has moved the
    /// earlier folder. Tests and renders always pass a temporary folder instead.
    public static var defaultFolder: URL {
        SupportFolder.defaultFolder.appending(path: "config", directoryHint: .isDirectory)
    }

    public let folder: URL
    public let history: ConfigurationHistory
    public private(set) var snapshot: ConfigurationSnapshot = .builtIn
    /// Why the last history operation did not work, or nil when history is working.
    public private(set) var historyProblem: String?
    /// What the last `prepare(author:)` found of `saved-filters.json`, the lists' file until
    /// 2026-11-29, and did with it. See `ConfigurationStore+ListsFileMove.swift`.
    public private(set) var listsFileMove: ListsFileMove = .nothingToMove
    /// Whether the last `prepare(author:)` replaced a README an earlier version wrote. See
    /// `ConfigurationStore+Readme.swift`.
    public private(set) var readmeUpdated = false

    private var lastGoodSettings: ConfigurationSettings?
    private var lastGoodShorthands: ShorthandsFile?
    private var lastGoodSavedFilters: ListsFile?
    private var lastGoodFileKinds: FileKindsFile?

    public init(folder: URL, gitPath: String = ConfigurationHistory.defaultGitPath, commitDate: (() -> Date)? = nil) {
        // Outside the app and the tool, the real folder stops the process (`SupportFolder`).
        SupportFolder.refuseTheRealFolderOutsideTheApp(folder)
        self.folder = folder
        self.history = ConfigurationHistory(folder: folder, gitPath: gitPath, commitDate: commitDate)
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: folder.path) }
    public var settingsURL: URL { folder.appending(path: ConfigurationSettings.fileName) }
    public var shorthandsURL: URL { folder.appending(path: ShorthandsFile.fileName) }
    public var listsURL: URL { folder.appending(path: ListsFile.fileName) }
    public var fileKindsURL: URL { folder.appending(path: FileKindsFile.fileName) }
    /// `saved-filters.json`, the lists' file until 2026-11-29.
    public var earlierListsURL: URL { folder.appending(path: ListsFile.earlierFileName) }
    public func url(for file: String) -> URL { folder.appending(path: file) }

    // MARK: Loading

    /// Makes the folder if it is not there: `settings.json` with the defaults, the lists, the
    /// README, and the history's first version, recorded as made by `author`. Then reads it,
    /// recording any change made on disk since the last version as "edited on disk". Then moves
    /// a `saved-filters.json` from before 2026-11-29 to `lists.json`, once, recorded as made by
    /// `author` (`moveEarlierListsFile`), and replaces a README an earlier version wrote and
    /// nobody edited with the current text, recorded the same way (`updateReadmeFromEarlierVersion`).
    @discardableResult
    public func prepare(author: ChangeAuthor) throws(ConfigurationError) -> ConfigurationSnapshot {
        let manager = FileManager.default
        let isNew = !exists
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let readme = folder.appending(path: Self.readmeFileName)
            if !manager.fileExists(atPath: readme.path) {
                try Data(ConfigurationReadme.text.utf8).write(to: readme, options: .atomic)
            }
            let ignore = folder.appending(path: ".gitignore")
            if !manager.fileExists(atPath: ignore.path) {
                try Data(ConfigurationReadme.gitignore.utf8).write(to: ignore, options: .atomic)
            }
            if !manager.fileExists(atPath: settingsURL.path) {
                try ConfigurationSettings.defaults.encoded().write(to: settingsURL, options: .atomic)
            }
            // A new folder starts with the lists written out, so they can be seen and edited.
            // A folder made before saved lists has no file, which means the same defaults, and
            // gets one with the first change to them.
            if isNew, !manager.fileExists(atPath: listsURL.path) {
                try ListsFile.defaults.encoded().write(to: listsURL, options: .atomic)
            }
        } catch {
            throw ConfigurationError("Could not create the configuration folder at \(folder.path): \(error.localizedDescription)")
        }
        if isNew || !history.hasRepository {
            reload(committingAs: author, summary: isNew ? "Created the configuration folder" : "Started keeping the configuration's history")
        } else {
            reload(committingAs: .editedOnDisk)
        }
        listsFileMove = moveEarlierListsFile(author: author)
        readmeUpdated = updateReadmeFromEarlierVersion(author: author)
        return snapshot
    }

    /// Reads every file again and applies the ones that validate. With an author, any change
    /// on disk since the last version is committed, refused files left out. `ctl` reads
    /// without an author, so looking never writes history.
    @discardableResult
    public func reload(committingAs author: ChangeAuthor? = nil, summary: String? = nil) -> ConfigurationSnapshot {
        var problems: [ConfigurationProblem] = []

        // settings.json. Missing means the defaults.
        var settings = ConfigurationSettings.defaults
        if let data = try? Data(contentsOf: settingsURL) {
            do throws(ConfigurationFileError) {
                settings = try ConfigurationSettings.decode(data)
                lastGoodSettings = settings
            } catch {
                if lastGoodSettings == nil, let committed = committedContents(ConfigurationSettings.fileName) {
                    lastGoodSettings = try? ConfigurationSettings.decode(committed)
                }
                problems.append(ConfigurationProblem(error, file: ConfigurationSettings.fileName, lastGoodInUse: lastGoodSettings != nil))
                settings = lastGoodSettings ?? .defaults
            }
        } else {
            lastGoodSettings = nil
        }

        // shorthands.json. Missing means none.
        var shorthands = Shorthands.none
        if let data = try? Data(contentsOf: shorthandsURL) {
            do throws(ConfigurationFileError) {
                let file = try ShorthandsFile.decode(data)
                lastGoodShorthands = file
                shorthands = file.lookup
            } catch {
                if lastGoodShorthands == nil, let committed = committedContents(ShorthandsFile.fileName) {
                    lastGoodShorthands = try? ShorthandsFile.decode(committed)
                }
                problems.append(ConfigurationProblem(error, file: ShorthandsFile.fileName, lastGoodInUse: lastGoodShorthands != nil))
                shorthands = lastGoodShorthands?.lookup ?? .none
            }
        } else {
            lastGoodShorthands = nil
        }

        // lists.json. Missing means the defaults, unless saved-filters.json, its name until
        // 2026-11-29, is there and has not been moved yet: then that is read in its place, so a
        // move that has not happened, or failed, loses nothing.
        let listsFile = ListsFile.fileName, earlierFile = ListsFile.earlierFileName
        let hasLists = FileManager.default.fileExists(atPath: listsURL.path)
        let hasEarlier = FileManager.default.fileExists(atPath: earlierListsURL.path)
        let readsEarlier = !hasLists && hasEarlier
        var savedFilters = ListsFile.defaults
        if let data = try? Data(contentsOf: readsEarlier ? earlierListsURL : listsURL) {
            let name = readsEarlier ? earlierFile : listsFile
            do throws(ConfigurationFileError) {
                savedFilters = readsEarlier ? try ListsFile.decodeEarlier(data) : try ListsFile.decode(data)
                lastGoodSavedFilters = savedFilters
                // A sort or grouping value this app does not have is a problem with that list,
                // not with the file: the file is used, without the value.
                let notes = readsEarlier ? ListsFile.earlierArrangementNotes(data) : ListsFile.arrangementNotes(data)
                problems += notes.map {
                    ConfigurationProblem(file: name, path: $0.path, problem: $0.message, refusesFile: false)
                }
            } catch {
                if lastGoodSavedFilters == nil {
                    if let committed = committedContents(listsFile) {
                        lastGoodSavedFilters = try? ListsFile.decode(committed)
                    } else if let committed = committedContents(earlierFile) {
                        lastGoodSavedFilters = try? ListsFile.decodeEarlier(committed)
                    }
                }
                problems.append(ConfigurationProblem(error, file: name, lastGoodInUse: lastGoodSavedFilters != nil))
                savedFilters = lastGoodSavedFilters ?? .defaults
            }
        } else {
            lastGoodSavedFilters = nil
        }
        if hasLists && hasEarlier {
            // Both are there: lists.json is used, and saved-filters.json is left as it is, never
            // deleted, and named so a person can check it and remove it.
            problems.append(ConfigurationProblem(
                file: earlierFile,
                problem: "\(earlierFile) is the name the lists had until 2026-11-29, and \(listsFile) is also here, so \(listsFile) is used and \(earlierFile) is not read. Nothing was deleted. Check that \(listsFile) has every list you want, then delete \(earlierFile)",
                refusesFile: false))
        }

        // file-kinds.json. Missing means the shipped kinds and breakdowns.
        var fileKinds = FileKindsFile.defaults
        if let data = try? Data(contentsOf: fileKindsURL) {
            do throws(ConfigurationFileError) {
                fileKinds = try FileKindsFile.decode(data)
                lastGoodFileKinds = fileKinds
            } catch {
                if lastGoodFileKinds == nil, let committed = committedContents(FileKindsFile.fileName) {
                    lastGoodFileKinds = try? FileKindsFile.decode(committed)
                }
                problems.append(ConfigurationProblem(error, file: FileKindsFile.fileName, lastGoodInUse: lastGoodFileKinds != nil))
                fileKinds = lastGoodFileKinds ?? .defaults
            }
        } else {
            lastGoodFileKinds = nil
        }
        // A breakdown the settings name that the kinds file does not have: the settings are
        // used, and that repository's Size column shows the total alone.
        problems += Self.missingBreakdowns(settings, in: fileKinds)

        // A folder from before 2026-11-29 may hold layouts/, with files that once drew the pull
        // request page, and stars.json, which held the stars and favorites the main window had.
        // Nothing reads them now, so they are not checked and never a problem.

        snapshot = ConfigurationSnapshot(settings: settings, shorthands: shorthands,
                                         savedFilters: savedFilters.lists,
                                         pullRequestsArrangement: savedFilters.pullRequestsList,
                                         fileKinds: fileKinds.rule,
                                         problems: problems)

        if let author, exists {
            let refused = Set(problems.filter(\.refusesFile).map(\.file))
            do throws(ConfigurationHistoryError) {
                try history.commitPending(summary: summary, author: author, excluding: refused)
                historyProblem = nil
            } catch {
                historyProblem = error.message
            }
        }
        return snapshot
    }

    /// The size breakdowns `settings` names that `fileKinds` does not have, as problems with
    /// `settings.json` that refuse nothing. `total`, the default, is never one: without it the
    /// total alone shows, which is what it is.
    static func missingBreakdowns(_ settings: ConfigurationSettings, in fileKinds: FileKindsFile) -> [ConfigurationProblem] {
        let known = Set(fileKinds.breakdowns.map(\.id))
        let named = [("sizeBreakdown", settings.sizeBreakdown)]
            + settings.sizeBreakdownByRepository.keys.sorted().map { ("sizeBreakdownByRepository.\($0)", settings.sizeBreakdownByRepository[$0] ?? "") }
        return named.compactMap { path, id in
            guard id != FileKindsFile.totalOnlyID, !known.contains(id) else { return nil }
            return ConfigurationProblem(
                file: ConfigurationSettings.fileName, path: path,
                problem: "there is no size breakdown \"\(id)\" in \(FileKindsFile.fileName), so the Size column shows the total alone. Breakdowns: \(fileKinds.breakdowns.map(\.id).joined(separator: ", "))",
                refusesFile: false)
        }
    }

    /// A file as the last version recorded it, so a file that is wrong when the app starts, or
    /// when `ctl` reads it, still has a last good version to fall back on.
    private func committedContents(_ file: String) -> Data? {
        guard history.hasRepository, history.availability() == nil,
              let text = try? history.git(["show", "HEAD:\(file)"]) else { return nil }
        return Data(text.utf8)
    }

    /// Every problem, as `config validate` prints them.
    public var problems: [ConfigurationProblem] { snapshot.problems }

    // MARK: Changing

    /// Changes `settings.json`, writes it atomically, and records the change.
    ///
    /// It refuses when `settings.json` on disk has a problem, so a hand edit that is being
    /// fixed is never overwritten. Restore an earlier version, or fix the file, first.
    public func updateSettings(author: ChangeAuthor, summary: String, _ change: (inout ConfigurationSettings) -> Void) throws(ConfigurationError) {
        try prepare(author: author)
        if let problem = snapshot.problems.first(where: { $0.file == ConfigurationSettings.fileName && $0.refusesFile }) {
            throw ConfigurationError("settings.json has a problem, so it was not changed: \(problem). Fix the file, or restore an earlier version from History.")
        }
        var settings = snapshot.settings
        change(&settings)
        let data: Data
        do { data = try settings.encoded() } catch { throw ConfigurationError("Could not encode the settings: \(error)") }
        do throws(ConfigurationFileError) {
            _ = try ConfigurationSettings.decode(data)
        } catch {
            throw ConfigurationError(error.description)
        }
        try write(data, to: ConfigurationSettings.fileName)
        reload(committingAs: author, summary: summary)
    }

    /// The keys `set(key:value:)` takes.
    public static var settableKeys: [String] {
        ["appearance", "updatesAutomatically",
         "pullRequestSource", "syncIntervalSeconds", "watchedRepositories", "unwatchedRepositories",
         "sizeBreakdown", "sizeBreakdownByRepository"] + diffKeys + Experiment.allCases.map { "experiments.\($0.key)" }
    }

    /// The diff's settings, in the order the guide lists them.
    public static var diffKeys: [String] {
        ["diffHidesWhitespace", "diffMarksChangedWords", "diffGraysUnchangedLines", "diffShowsLineNumbers",
         "diffCodeSize", "diffLineSpacing"]
    }

    /// One setting `set(key:value:)` takes, described for the configuration guide: what it
    /// does, the values it takes, and its default. Built from the same types `set` checks
    /// against, so the two cannot drift.
    public struct SettingDescription: Codable, Sendable, Hashable {
        public var key: String
        public var meaning: String
        /// The values it takes, when they are a fixed list.
        public var values: [String]?
        /// What a value is, when the values are not a fixed list.
        public var form: String?
        /// The default, as `config set` would take it.
        public var defaultValue: String
    }

    /// Every key in `settableKeys`, described, in the same order.
    public static var settingDescriptions: [SettingDescription] {
        settableKeys.compactMap(settingDescription(for:))
    }

    /// Nil for a key `set` does not take. A test checks every settable key has one.
    public static func settingDescription(for key: String) -> SettingDescription? {
        let defaults = ConfigurationSettings.defaults
        let flag = ["true", "false"]
        switch key {
        case "appearance":
            return .init(key: key, meaning: "Light, dark, or whatever the system uses.",
                         values: Appearance.allCases.map(\.rawValue), defaultValue: defaults.appearance.rawValue)
        case "updatesAutomatically":
            return .init(key: key, meaning: "Whether a release build checks for, downloads and installs updates without asking.",
                         values: flag, defaultValue: String(defaults.updatesAutomatically))
        case "pullRequestSource":
            return .init(key: key, meaning: "Where the pull requests come from: mock is the built-in placeholder pull requests, github reads real ones through the gh login on this Mac.",
                         values: PullRequestSource.allCases.map(\.rawValue), defaultValue: defaults.pullRequestSource.rawValue)
        case "syncIntervalSeconds":
            let range = ConfigurationSettings.syncIntervalRange
            return .init(key: key, meaning: "How often the list of pull requests is synced while the source is github.",
                         form: "a whole number of seconds from \(range.lowerBound) to \(range.upperBound)", defaultValue: String(defaults.syncIntervalSeconds))
        case "watchedRepositories":
            return .init(key: key, meaning: "Repositories whose every open pull request is synced, besides the ones that involve the signed-in person.",
                         form: "repositories written as owner/name, separated by commas, such as \"acme/api, acme/web\". An empty value watches none",
                         defaultValue: defaults.watchedRepositories.joined(separator: ", "))
        case "unwatchedRepositories":
            return .init(key: key, meaning: "Repositories kept in Settings, Repositories with watching off: only their pull requests that involve the signed-in person are synced. One also in watchedRepositories is watched. `repositories watch` and `repositories unwatch` move one between the two.",
                         form: "repositories written as owner/name, separated by commas, such as \"acme/docs\". An empty value keeps none",
                         defaultValue: defaults.unwatchedRepositories.joined(separator: ", "))
        case "sizeBreakdown":
            return .init(key: key, meaning: "What the Size column shows for every repository: the id of a size breakdown in \(FileKindsFile.fileName). \(FileKindsFile.totalOnlyID) shows the total alone; \(FileKindsFile.codeTestsDocsID) adds a line for each kind of file, then the sum under a rule.",
                         form: "a size breakdown's id, as `size-breakdowns list` shows them, such as \(FileKindsFile.codeTestsDocsID)",
                         defaultValue: defaults.sizeBreakdown)
        case "sizeBreakdownByRepository":
            return .init(key: key, meaning: "Repositories that show a size breakdown of their own instead of sizeBreakdown. `size-breakdowns use <id> --repository <owner/name>` changes one at a time.",
                         form: "repositories written as owner/name, each with = and a size breakdown's id, separated by commas, such as \"acme/api=\(FileKindsFile.codeTestsDocsID), acme/web=\(FileKindsFile.totalOnlyID)\". An empty value gives none a breakdown of its own",
                         defaultValue: "")
        case "diffHidesWhitespace":
            return .init(key: key, meaning: "In the pull request window's diffs, lines that changed only in spaces and tabs show as unchanged, and each file says how many changed lines that leaves. Off by default, as on GitHub, since indentation can be meaning. Hide whitespace in the Changes toolbar's Aa popover sets it.",
                         values: flag, defaultValue: String(defaults.diffHidesWhitespace))
        case "diffMarksChangedWords":
            return .init(key: key, meaning: "A line where a few words changed shows once, with the removed words struck and the added ones marked. A line with too much changed to read that way shows the old line above the new one. false always shows the old line above the new.",
                         values: flag, defaultValue: String(defaults.diffMarksChangedWords))
        case "diffGraysUnchangedLines":
            return .init(key: key, meaning: "Unchanged lines in a diff are drawn gray, so the changed ones carry the color. false draws them in full color.",
                         values: flag, defaultValue: String(defaults.diffGraysUnchangedLines))
        case "diffShowsLineNumbers":
            return .init(key: key, meaning: "Each line of a diff shows its old and new line numbers. Off by default. Line numbers in the Changes toolbar's Aa popover sets it.",
                         values: flag, defaultValue: String(defaults.diffShowsLineNumbers))
        case "diffCodeSize":
            let range = DiffSettings.codeSizeRange
            return .init(key: key, meaning: "The size of the code in a diff, in points. The Size slider in the Changes toolbar's Aa popover sets it.",
                         form: "a whole number of points from \(range.lowerBound) to \(range.upperBound)", defaultValue: String(defaults.diffCodeSize))
        case "diffLineSpacing":
            return .init(key: key, meaning: "The room between lines of code in a diff: compact, standard or roomy.",
                         values: DiffLineSpacing.allCases.map(\.rawValue), defaultValue: defaults.diffLineSpacing.rawValue)
        default:
            guard key.hasPrefix("experiments."), let experiment = Experiment(key: String(key.dropFirst("experiments.".count))) else { return nil }
            return .init(key: key, meaning: "The experiment \(experiment.title): \(experiment.summary)", values: flag, defaultValue: "false")
        }
    }

    /// Sets one setting from text, as `ctl config set` does. Returns what changed, in a sentence.
    @discardableResult
    public func set(key: String, value: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let summary: String
        let change: (inout ConfigurationSettings) -> Void
        switch key {
        case "appearance":
            guard let appearance = Appearance(rawValue: value) else {
                throw ConfigurationError("appearance is one of \(Appearance.allCases.map(\.rawValue).joined(separator: ", ")), not \"\(value)\".")
            }
            summary = "Set appearance to \(appearance.title)"
            change = { $0.appearance = appearance }
        case "updatesAutomatically":
            guard let flag = Self.bool(value) else { throw ConfigurationError("\(key) is true or false, not \"\(value)\".") }
            summary = flag ? "Updates install automatically" : "Updates wait to be checked for by hand"
            change = { $0.updatesAutomatically = flag }
        case "pullRequestSource":
            guard let source = PullRequestSource(rawValue: value) else {
                throw ConfigurationError("pullRequestSource is one of \(PullRequestSource.allCases.map(\.rawValue).joined(separator: ", ")), not \"\(value)\".")
            }
            summary = "Pull requests come from \(source == .mock ? "the mock data" : "GitHub")"
            change = { $0.pullRequestSource = source }
        case "syncIntervalSeconds":
            let range = ConfigurationSettings.syncIntervalRange
            guard let seconds = Int(value), range.contains(seconds) else {
                throw ConfigurationError("syncIntervalSeconds is a whole number of seconds from \(range.lowerBound) to \(range.upperBound), not \"\(value)\".")
            }
            summary = "Sync every \(seconds.isMultiple(of: 60) ? "\(seconds / 60) min" : "\(seconds) s")"
            change = { $0.syncIntervalSeconds = seconds }
        case "watchedRepositories":
            // A comma-separated list. An empty value watches none.
            let unique = try Self.repositoryList(value)
            summary = unique.isEmpty ? "Watch no repositories in full" : "Watch \(unique.joined(separator: ", ")) in full"
            change = { $0.watchedRepositories = unique }
        case "unwatchedRepositories":
            let unique = try Self.repositoryList(value)
            summary = unique.isEmpty ? "Keep no repositories with watching off"
                : "Keep \(unique.joined(separator: ", ")) in Settings, Repositories with watching off"
            change = { $0.unwatchedRepositories = unique }
        case "sizeBreakdown":
            let breakdown = try knownBreakdown(value)
            summary = "The Size column shows \(breakdown.name) for every repository"
            change = { $0.sizeBreakdown = breakdown.id }
        case "sizeBreakdownByRepository":
            // owner/name=id pairs, separated by commas. An empty value gives none its own.
            var chosen: [String: String] = [:]
            var names: [String] = []
            for pair in value.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }) {
                let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2 else {
                    throw ConfigurationError("\"\(pair)\" is not a repository and a breakdown, such as acme/api=\(FileKindsFile.codeTestsDocsID). Separate several with commas.")
                }
                let name = try plainRepository(parts[0])
                let breakdown = try knownBreakdown(parts[1])
                if let earlier = names.first(where: { $0.lowercased() == name.lowercased() }) { chosen[earlier] = nil; names.removeAll { $0 == earlier } }
                chosen[name] = breakdown.id
                names.append(name)
            }
            summary = names.isEmpty ? "No repository has a size breakdown of its own"
                : "Size breakdowns of their own for \(names.joined(separator: ", "))"
            change = { $0.sizeBreakdownByRepository = chosen }
        case "diffHidesWhitespace", "diffMarksChangedWords", "diffGraysUnchangedLines", "diffShowsLineNumbers":
            guard let flag = Self.bool(value) else { throw ConfigurationError("\(key) is true or false, not \"\(value)\".") }
            switch key {
            case "diffHidesWhitespace":
                summary = flag ? "Diffs hide whitespace" : "Diffs show whitespace"
                change = { $0.diffHidesWhitespace = flag }
            case "diffMarksChangedWords":
                summary = flag ? "Diffs mark changed words inside one line" : "Diffs show the old line above the new"
                change = { $0.diffMarksChangedWords = flag }
            case "diffGraysUnchangedLines":
                summary = flag ? "Diffs draw unchanged lines gray" : "Diffs draw unchanged lines in full color"
                change = { $0.diffGraysUnchangedLines = flag }
            default:
                summary = flag ? "Diffs show line numbers" : "Diffs hide line numbers"
                change = { $0.diffShowsLineNumbers = flag }
            }
        case "diffCodeSize":
            let range = DiffSettings.codeSizeRange
            guard let points = Int(value), range.contains(points) else {
                throw ConfigurationError("diffCodeSize is a whole number of points from \(range.lowerBound) to \(range.upperBound), not \"\(value)\".")
            }
            summary = "Code in diffs is \(points) points"
            change = { $0.diffCodeSize = points }
        case "diffLineSpacing":
            guard let spacing = DiffLineSpacing(rawValue: value) else {
                throw ConfigurationError("diffLineSpacing is one of \(DiffLineSpacing.allCases.map(\.rawValue).joined(separator: ", ")), not \"\(value)\".")
            }
            summary = "Code in diffs has \(spacing.title.lowercased()) spacing"
            change = { $0.diffLineSpacing = spacing }
        default:
            if key.hasPrefix("experiments."), let experiment = Experiment(key: String(key.dropFirst("experiments.".count))) {
                guard let flag = Self.bool(value) else { throw ConfigurationError("\(key) is true or false, not \"\(value)\".") }
                summary = "Turned \(flag ? "on" : "off") the experiment \(experiment.title)"
                change = { $0.set(experiment, on: flag) }
            } else {
                throw ConfigurationError("There is no setting \"\(key)\". Settings: \(Self.settableKeys.joined(separator: ", ")).")
            }
        }
        try updateSettings(author: author, summary: summary, change)
        return summary
    }

    /// A breakdown `file-kinds.json` has, by id, or an error that lists the ones it has.
    private func knownBreakdown(_ id: String) throws(ConfigurationError) -> SizeBreakdown {
        let kinds = snapshot.fileKinds
        if let breakdown = kinds.breakdown(id: id) { return breakdown }
        if id == FileKindsFile.totalOnlyID { return .totalOnly }
        throw ConfigurationError("There is no size breakdown \"\(id)\". Breakdowns: \(kinds.breakdowns.map(\.id).joined(separator: ", ")).")
    }

    /// Repositories separated by commas, each checked, the first spelling of each kept.
    static func repositoryList(_ value: String) throws(ConfigurationError) -> [String] {
        let names = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for name in names where Repository(fullName: name) == nil || !Repository.isPlainName(name) {
            throw ConfigurationError("\"\(name)\" is not a repository written as owner/name, such as acme/api. Separate several with commas.")
        }
        var unique: [String] = []
        for name in names where !unique.contains(where: { $0.lowercased() == name.lowercased() }) { unique.append(name) }
        return unique
    }

    /// `owner/name`, checked, as typed.
    private func plainRepository(_ name: String) throws(ConfigurationError) -> String {
        guard Repository(fullName: name) != nil, Repository.isPlainName(name) else {
            throw ConfigurationError("\"\(name)\" is not a repository written as owner/name, such as acme/api.")
        }
        return name
    }

    private static func bool(_ text: String) -> Bool? {
        switch text.lowercased() {
        case "true", "yes", "on", "1": true
        case "false", "no", "off", "0": false
        default: nil
        }
    }

    // MARK: Shorthands

    /// Sets the shorthand for one repository, person or organization, replacing the one it had, and writes
    /// `shorthands.json`. A shorthand another thing already has is allowed: Settings and
    /// `shorthands list` warn about it. Returns what changed, in a sentence.
    ///
    /// It refuses when `shorthands.json` on disk has a problem, so a hand edit that is being
    /// fixed is never overwritten.
    @discardableResult
    public func setShorthand(_ kind: ShorthandKind, for target: String, to shorthand: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        let identity = kind.normalizedIdentity(target)
        guard kind.isValidIdentity(identity) else {
            throw ConfigurationError("\"\(target)\" is not \(kind.identityDescription).")
        }
        let text = shorthand.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            throw ConfigurationError("The shorthand for \(identity) is empty. To take it away, remove it instead.")
        }
        let entry = Shorthand(kind: kind, target: identity, shorthand: text)
        var summary = "Set the shorthand for \(identity) to \(text)"
        try updateShorthands(author: author) { file in
            if let position = file.shorthands.firstIndex(where: { $0.id == entry.id }) {
                // The identity keeps the spelling it was first written with.
                let target = file.shorthands[position].target
                summary = file.shorthands[position].shorthand == text
                    ? "\(target) already has the shorthand \(text)" : "Set the shorthand for \(target) to \(text)"
                file.shorthands[position].shorthand = text
            } else {
                file.shorthands.append(entry)
            }
            return summary
        }
        return summary
    }

    /// Takes away the shorthand for one repository, person or organization, so its full name shows again.
    @discardableResult
    public func removeShorthand(_ kind: ShorthandKind, for target: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        let identity = kind.normalizedIdentity(target)
        var summary = ""
        try updateShorthands(author: author) { file throws(ConfigurationError) in
            guard let found = file.shorthands.first(where: { $0.id == Shorthand.key(kind, identity) }) else {
                throw ConfigurationError("\(identity) has no shorthand.")
            }
            file.shorthands.removeAll { $0.id == found.id }
            summary = "Removed the shorthand \(found.shorthand) for \(found.target)"
            return summary
        }
        return summary
    }

    private func updateShorthands(author: ChangeAuthor, _ change: (inout ShorthandsFile) throws(ConfigurationError) -> String) throws(ConfigurationError) {
        try prepare(author: author)
        if let problem = snapshot.problems.first(where: { $0.file == ShorthandsFile.fileName && $0.refusesFile }) {
            throw ConfigurationError("shorthands.json has a problem, so it was not changed: \(problem). Fix the file, or restore an earlier version from History.")
        }
        var file = (try? Data(contentsOf: shorthandsURL)).flatMap { try? ShorthandsFile.decode($0) } ?? ShorthandsFile()
        let summary = try change(&file)
        let data: Data
        do { data = try file.encoded() } catch { throw ConfigurationError("Could not encode the shorthands: \(error)") }
        do throws(ConfigurationFileError) {
            _ = try ShorthandsFile.decode(data)
        } catch {
            throw ConfigurationError(error.description)
        }
        try write(data, to: ShorthandsFile.fileName)
        reload(committingAs: author, summary: summary)
    }

    // MARK: History

    /// The versions, newest first.
    public func versions(limit: Int? = nil) throws(ConfigurationError) -> [ConfigurationVersion] {
        do { return try history.versions(limit: limit) } catch { throw ConfigurationError(error.message) }
    }

    /// What a version changed, as a unified diff.
    public func diff(_ version: String) throws(ConfigurationError) -> String {
        do { return try history.diff(version) } catch { throw ConfigurationError(error.message) }
    }

    /// Brings back the whole folder, or one file, as it was in a version. The restore is itself
    /// a new version, so the versions after it are kept and can be brought back too.
    ///
    /// A version from before 2026-11-29 holds the lists as `saved-filters.json`. Restoring the
    /// whole folder to one brings that file back, and it is then moved to `lists.json` in the same
    /// version, so the lists come back under today's name. Restoring `lists.json` alone, or
    /// `saved-filters.json`, from such a version writes its `saved-filters.json` as `lists.json`.
    @discardableResult
    public func restore(_ version: String, file: String? = nil, author: ChangeAuthor) throws(ConfigurationError) -> ConfigurationVersion? {
        // Anything changed on disk and not recorded yet is recorded first, so the restore
        // cannot lose it.
        try prepare(author: author)
        let target: ConfigurationVersion
        var what = file ?? "the configuration"
        var note = ""
        do throws(ConfigurationHistoryError) {
            let id = try history.resolve(version)
            guard let found = try history.versions().first(where: { $0.id == id }) else {
                throw ConfigurationHistoryError("There is no version \(version) in the history.")
            }
            target = found
            if file == ListsFile.fileName || file == ListsFile.earlierFileName,
               !history.contains(ListsFile.fileName, in: id) {
                what = ListsFile.fileName
                do throws(ConfigurationError) {
                    if let data = try earlierListsFile(in: id) {
                        try write(data, to: ListsFile.fileName)
                        note = ", from its \(ListsFile.earlierFileName)"
                    } else {
                        // Neither file was there then, which means the default lists.
                        try? FileManager.default.removeItem(at: listsURL)
                    }
                } catch {
                    throw ConfigurationHistoryError(error.message)
                }
            } else {
                try history.restoreFiles(to: id, file: file == ListsFile.earlierFileName ? ListsFile.fileName : file)
                if file == ListsFile.earlierFileName { what = ListsFile.fileName }
            }
        } catch {
            throw ConfigurationError(error.message)
        }
        // The whole folder as it was before 2026-11-29 brings back saved-filters.json and no
        // lists.json. It is moved now, in this same version, when it reads as lists; one that does
        // not stays, and is read where it is.
        if file == nil, Self.exists(earlierListsURL), !Self.exists(listsURL),
           let data = try? Data(contentsOf: earlierListsURL),
           (try? ListsFile.decodeEarlier(data)) != nil,
           let conversion = ListsFile.convertingEarlier(data),
           Self.keepsEverything(original: data, converted: conversion) {
            try write(conversion.data, to: ListsFile.fileName)
            try? FileManager.default.removeItem(at: earlierListsURL)
            note = ", with its \(ListsFile.earlierFileName) moved to \(ListsFile.fileName)"
        }
        let before = try versions(limit: 1).first?.id
        reload(committingAs: author, summary: "Restored \(what) to version \(target.shortID)\(note)")
        if let historyProblem { throw ConfigurationError("The files were restored, but the restore was not recorded: \(historyProblem)") }
        let latest = try versions(limit: 1).first
        return latest?.id == before ? nil : latest
    }

    // MARK: Writing

    /// Writes a file atomically: to a temporary file beside it, then renamed over it, so a
    /// reader never sees half a file.
    func write(_ data: Data, to file: String) throws(ConfigurationError) {
        let target = url(for: file)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        } catch {
            throw ConfigurationError("Could not write \(file): \(error.localizedDescription)")
        }
    }
}
