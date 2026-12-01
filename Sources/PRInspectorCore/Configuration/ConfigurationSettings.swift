import Foundation

/// The general settings, stored as `settings.json` in the configuration folder.
///
/// Only `formatVersion` is required. A key left out takes its default, so a person or an agent
/// can write just the one setting they care about. A key the app does not know makes the file
/// invalid, so a misspelled setting is reported instead of ignored. The schema is
/// `schemas/settings.schema.json` in the repository, and a test keeps the two in step.
public struct ConfigurationSettings: Codable, Sendable, Hashable {
    public static let currentFormatVersion = 1
    public static let fileName = "settings.json"

    public var formatVersion: Int
    /// Light, dark, or whatever the system uses.
    public var appearance: Appearance
    /// Whether a release build checks for, downloads and installs updates without asking.
    /// A build with no update feed ignores it.
    public var updatesAutomatically: Bool
    /// The experiments that are on, by name. One left out is off.
    public var experiments: [String: Bool]
    /// Where the pull requests the window shows come from: the built-in mock world, or GitHub
    /// through the `gh` login. Mock by default, so nothing changes until a person opts in.
    public var pullRequestSource: PullRequestSource
    /// How often the light list pass runs while the source is GitHub, in seconds.
    public var syncIntervalSeconds: Int
    /// Repositories, as `owner/name`, whose every open pull request is fetched, besides the
    /// ones that involve the signed-in person.
    public var watchedRepositories: [String]
    /// Repositories, as `owner/name`, kept in Settings, Repositories with watching off. Only the
    /// pull requests in them that involve the signed-in person are fetched, as for any other
    /// repository. One also in `watchedRepositories` is watched.
    public var unwatchedRepositories: [String]
    /// The size breakdown the Size column shows for every repository, by its id in
    /// `file-kinds.json`. `total`, the default, shows the total alone.
    public var sizeBreakdown: String
    /// Repositories, as `owner/name`, that show a size breakdown of their own instead of
    /// `sizeBreakdown`, each with the breakdown's id.
    public var sizeBreakdownByRepository: [String: String]
    /// The diff's helpers, size and spacing, as `DiffSettings` describes them. `diff` reads and
    /// writes them as one value.
    public var diffHidesWhitespace: Bool
    public var diffMarksChangedWords: Bool
    public var diffGraysUnchangedLines: Bool
    public var diffShowsLineNumbers: Bool
    /// Points, within `DiffSettings.codeSizeRange`.
    public var diffCodeSize: Int
    public var diffLineSpacing: DiffLineSpacing

    public static let syncIntervalRange = 60...3600

    public init(formatVersion: Int = currentFormatVersion, appearance: Appearance = .system,
                updatesAutomatically: Bool = true, experiments: [String: Bool] = [:],
                pullRequestSource: PullRequestSource = .mock, syncIntervalSeconds: Int = 300,
                watchedRepositories: [String] = [], unwatchedRepositories: [String] = [],
                sizeBreakdown: String = FileKindsFile.totalOnlyID,
                sizeBreakdownByRepository: [String: String] = [:], diff: DiffSettings = .standard) {
        self.formatVersion = formatVersion
        self.appearance = appearance
        self.updatesAutomatically = updatesAutomatically
        self.experiments = experiments
        self.pullRequestSource = pullRequestSource
        self.syncIntervalSeconds = syncIntervalSeconds
        self.watchedRepositories = watchedRepositories
        self.unwatchedRepositories = unwatchedRepositories
        self.sizeBreakdown = sizeBreakdown
        self.sizeBreakdownByRepository = sizeBreakdownByRepository
        diffHidesWhitespace = diff.hidesWhitespace
        diffMarksChangedWords = diff.marksChangedWords
        diffGraysUnchangedLines = diff.graysUnchangedLines
        diffShowsLineNumbers = diff.showsLineNumbers
        diffCodeSize = diff.codeSize
        diffLineSpacing = diff.lineSpacing
    }

    /// The watched repositories that parse as `owner/name`. `decode` refuses a file with one
    /// that does not, so in a file the app applied this is all of them.
    public var watchedRepositoryList: [Repository] {
        watchedRepositories.compactMap(Repository.init(fullName:))
    }

    public static let defaults = ConfigurationSettings()

    /// The keys a settings file may hold, for the unknown-key check and `config set`.
    public static let keys = ["formatVersion", "appearance", "updatesAutomatically", "experiments",
                              "pullRequestSource", "syncIntervalSeconds", "watchedRepositories",
                              "unwatchedRepositories", "sizeBreakdown", "sizeBreakdownByRepository",
                              "diffHidesWhitespace", "diffMarksChangedWords", "diffGraysUnchangedLines",
                              "diffShowsLineNumbers", "diffCodeSize", "diffLineSpacing"]

    /// Keys of settings that have gone. A file written while one was a setting may still hold
    /// it, so it is read without a problem and ignored: the next write leaves it out.
    /// `hidesBotEventsInActivity` folded bot events in the page's Activity block, which went
    /// with the old window on 2026-11-29. `defaultLayout` named the layout a page was drawn
    /// from; the page went with the old window, and Settings, Layouts after it.
    public static let retiredKeys: Set<String> = ["hidesBotEventsInActivity", "defaultLayout"]

    enum CodingKeys: String, CodingKey {
        case formatVersion, appearance, updatesAutomatically, experiments
        case pullRequestSource, syncIntervalSeconds, watchedRepositories, unwatchedRepositories
        case sizeBreakdown, sizeBreakdownByRepository
        case diffHidesWhitespace, diffMarksChangedWords, diffGraysUnchangedLines, diffShowsLineNumbers
        case diffCodeSize, diffLineSpacing
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.defaults
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance) ?? defaults.appearance
        updatesAutomatically = try container.decodeIfPresent(Bool.self, forKey: .updatesAutomatically)
            ?? defaults.updatesAutomatically
        experiments = try container.decodeIfPresent([String: Bool].self, forKey: .experiments) ?? defaults.experiments
        pullRequestSource = try container.decodeIfPresent(PullRequestSource.self, forKey: .pullRequestSource) ?? defaults.pullRequestSource
        syncIntervalSeconds = try container.decodeIfPresent(Int.self, forKey: .syncIntervalSeconds) ?? defaults.syncIntervalSeconds
        watchedRepositories = try container.decodeIfPresent([String].self, forKey: .watchedRepositories) ?? defaults.watchedRepositories
        unwatchedRepositories = try container.decodeIfPresent([String].self, forKey: .unwatchedRepositories)
            ?? defaults.unwatchedRepositories
        sizeBreakdown = try container.decodeIfPresent(String.self, forKey: .sizeBreakdown) ?? defaults.sizeBreakdown
        sizeBreakdownByRepository = try container.decodeIfPresent([String: String].self, forKey: .sizeBreakdownByRepository)
            ?? defaults.sizeBreakdownByRepository
        diffHidesWhitespace = try container.decodeIfPresent(Bool.self, forKey: .diffHidesWhitespace) ?? defaults.diffHidesWhitespace
        diffMarksChangedWords = try container.decodeIfPresent(Bool.self, forKey: .diffMarksChangedWords) ?? defaults.diffMarksChangedWords
        diffGraysUnchangedLines = try container.decodeIfPresent(Bool.self, forKey: .diffGraysUnchangedLines)
            ?? defaults.diffGraysUnchangedLines
        diffShowsLineNumbers = try container.decodeIfPresent(Bool.self, forKey: .diffShowsLineNumbers) ?? defaults.diffShowsLineNumbers
        diffCodeSize = try container.decodeIfPresent(Int.self, forKey: .diffCodeSize) ?? defaults.diffCodeSize
        diffLineSpacing = try container.decodeIfPresent(DiffLineSpacing.self, forKey: .diffLineSpacing) ?? defaults.diffLineSpacing
    }

    public func isOn(_ experiment: Experiment) -> Bool { experiments[experiment.key] ?? false }

    public mutating func set(_ experiment: Experiment, on: Bool) {
        experiments[experiment.key] = on ? true : nil
    }

    /// Sorted keys and pretty printed, the same bytes on every run.
    public func encoded() throws -> Data {
        var data = try PRInspectorJSON.encoder().encode(self)
        data.append(0x0A)
        return data
    }

    /// Reads a settings file. Problems name where in the file and what is wrong.
    public static func decode(_ data: Data, fileName: String = fileName) throws(ConfigurationFileError) -> ConfigurationSettings {
        try JSONKeyCheck.check(data, fileName: fileName, allowed: JSONKeyCheck.settingsShape)
        var settings: ConfigurationSettings
        do {
            settings = try PRInspectorJSON.decoder().decode(ConfigurationSettings.self, from: data)
        } catch let error as DecodingError {
            throw ConfigurationFileError.describe(error, fileName: fileName)
        } catch {
            throw ConfigurationFileError(fileName: fileName, problem: error.localizedDescription)
        }
        guard settings.formatVersion == currentFormatVersion else {
            throw ConfigurationFileError(fileName: fileName, path: "formatVersion",
                                  problem: "format version \(settings.formatVersion) is not one this app reads. It reads version \(currentFormatVersion).")
        }
        if !syncIntervalRange.contains(settings.syncIntervalSeconds) {
            throw ConfigurationFileError(fileName: fileName, path: "syncIntervalSeconds",
                                  problem: "the sync interval is \(settings.syncIntervalSeconds) seconds. It must be from \(syncIntervalRange.lowerBound) to \(syncIntervalRange.upperBound).")
        }
        for (key, names) in [("watchedRepositories", settings.watchedRepositories), ("unwatchedRepositories", settings.unwatchedRepositories)] {
            for (position, name) in names.enumerated() where Repository(fullName: name) == nil || !Repository.isPlainName(name) {
                throw ConfigurationFileError(fileName: fileName, path: "\(key)[\(position)]",
                                      problem: "\"\(name)\" is not a repository written as owner/name, such as acme/api")
            }
        }
        if !DiffSettings.codeSizeRange.contains(settings.diffCodeSize) {
            let range = DiffSettings.codeSizeRange
            throw ConfigurationFileError(fileName: fileName, path: "diffCodeSize",
                                  problem: "the code size is \(settings.diffCodeSize) points. It must be from \(range.lowerBound) to \(range.upperBound).")
        }
        if !SavedFilter.isValidID(settings.sizeBreakdown) {
            throw ConfigurationFileError(fileName: fileName, path: "sizeBreakdown",
                                  problem: "\"\(settings.sizeBreakdown)\" is not a size breakdown's id. An id is lowercase letters, digits and hyphens, such as \"\(FileKindsFile.codeTestsDocsID)\"")
        }
        var seenRepositories: [String: String] = [:]
        for name in settings.sizeBreakdownByRepository.keys.sorted() {
            let path = "sizeBreakdownByRepository.\(name)"
            guard Repository(fullName: name) != nil, Repository.isPlainName(name) else {
                throw ConfigurationFileError(fileName: fileName, path: path,
                                      problem: "\"\(name)\" is not a repository written as owner/name, such as acme/api")
            }
            if let earlier = seenRepositories[name.lowercased()] {
                throw ConfigurationFileError(fileName: fileName, path: path,
                                      problem: "\(name) is also given a breakdown as \(earlier). Keep one of them")
            }
            seenRepositories[name.lowercased()] = name
            let id = settings.sizeBreakdownByRepository[name] ?? ""
            if !SavedFilter.isValidID(id) {
                throw ConfigurationFileError(fileName: fileName, path: path,
                                      problem: "\"\(id)\" is not a size breakdown's id. An id is lowercase letters, digits and hyphens, such as \"\(FileKindsFile.codeTestsDocsID)\"")
            }
        }
        // An ended experiment's key is dropped, not refused, so a file from before still loads.
        settings.experiments = settings.experiments.filter { !Experiment.retiredKeys.contains($0.key) }
        for name in settings.experiments.keys.sorted() where Experiment(key: name) == nil {
            let known = Experiment.allCases.map(\.key)
            throw ConfigurationFileError(fileName: fileName, path: "experiments.\(name)",
                                  problem: "there is no experiment \"\(name)\". " + (known.isEmpty
                                    ? "There are no experiments right now, so this must be {}."
                                    : "Known experiments: \(known.joined(separator: ", "))."))
        }
        return settings
    }
}

/// Where the window's pull requests come from.
public enum PullRequestSource: String, Codable, Sendable, Hashable, CaseIterable {
    /// The built-in mock world: placeholder pull requests, no network, no sign-in.
    case mock
    /// GitHub, read through the `gh` login on this Mac.
    case github

    public init(from decoder: any Decoder) throws {
        self = try decodeNamedValue(decoder, as: PullRequestSource.self)
    }

    public var title: String {
        switch self {
        case .mock: "Mock data"
        case .github: "GitHub"
        }
    }
}

/// Light, dark, or the system's choice.
public enum Appearance: String, Codable, Sendable, Hashable, CaseIterable {
    case system
    case light
    case dark

    public init(from decoder: any Decoder) throws {
        self = try decodeNamedValue(decoder, as: Appearance.self)
    }

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// Features being tried. Each is a switch in Settings, Experiments, off by default, and stored
/// in `settings.json` under `experiments` by its key. With a switch off, the app is as it was.
///
/// A case shows in Settings with its title and description, and
/// `config set experiments.<key> true` turns it on.
///
/// There are none right now. The last three ended on 2026-11-29: `pullRequestWindow` and
/// `listAndDetailsWindow` were adopted as the app's windows, and `paneStackWindow` went with the
/// old window. Their keys are in `retiredKeys`, so a settings file that still names one loads.
public enum Experiment: CaseIterable, Sendable, Hashable, Identifiable {
    public var id: String { key }

    /// The name in `settings.json`, under `experiments`.
    public var key: String {
        switch self {}
    }

    /// The switch's title in Settings.
    public var title: String {
        switch self {}
    }

    /// One line under the switch: what turning it on changes.
    public var summary: String {
        switch self {}
    }

    public init?(key: String) {
        guard let found = Self.allCases.first(where: { $0.key == key }) else { return nil }
        self = found
    }

    /// Keys of experiments that have ended. A settings file written while one was a switch may
    /// still name it, so it is read without a problem and dropped: the next write leaves it out.
    /// A key that never was an experiment still makes the file invalid.
    public static let retiredKeys: Set<String> = ["paneStackWindow", "pullRequestWindow", "listAndDetailsWindow"]
}

/// Decodes a string that must be one of an enum's names, with an error that lists the names,
/// instead of the decoder's own "Cannot initialize ... from invalid String value".
func decodeNamedValue<T: RawRepresentable & CaseIterable>(_ decoder: any Decoder, as type: T.Type) throws -> T where T.RawValue == String {
    let container = try decoder.singleValueContainer()
    let text = try container.decode(String.self)
    guard let value = T(rawValue: text) else {
        let known = T.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not one of \(known)")
    }
    return value
}
