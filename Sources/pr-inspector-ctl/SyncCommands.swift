import Foundation
import PRInspectorCore

/// `sync`: run one sync from GitHub, check the gh login, and report how the sync stands. And
/// the index list and show read: the mock world, or the one the sync wrote.
extension ControlCommand {
    static let syncHelp = """
        \(name) sync <command> [--index <folder>] [--config <folder>] [--json]

        The sync reads open pull requests from GitHub through the gh login on this Mac: the
        ones that involve you, and every open one in the repositories in watchedRepositories.
        It is read-only. The index it writes is a cache next to the configuration folder, in
        ~/Library/Application Support/pr-inspector/index, and is safe to delete.

        Commands:
          sync run      Run one sync now, the same one the app runs on its timer, and print
                        what it did: pull requests, requests made, points spent, time taken,
                        and the rate limit left. Exits 1 when it could not finish. Refused
                        while the app is running with pullRequestSource github, since the
                        app then syncs on its own.
          sync check    Check the gh login and print the account. Two small requests, and
                        nothing is saved.
          sync status   How the last sync went, from the saved index. Uses no network.

        Options:
          --index <folder>    Use this index folder instead of the app's.
          --config <folder>   Read watchedRepositories from this configuration folder.
          --json              Print the status as JSON.

        `pull-requests list --source github` and `pull-request show --source github` read the
        synced index.
        """

    /// What list and show read: an index, the moment ages are measured from, and the
    /// repositories it covers.
    struct IndexChoice {
        var index: any PullRequestIndex
        var now: Date
        var repositories: [Repository]

        init(world: MockWorld) {
            index = world.index
            now = world.now
            repositories = world.repositories
        }

        init(snapshot: GitHubIndexSnapshot, now: Date) {
            let index = snapshot.index
            self.index = index
            self.now = now
            repositories = Array(Set(index.allPullRequests.map(\.repository))).sorted()
        }

        static func synced(_ folder: URL, now: Date = Date()) -> Result<IndexChoice, ControlCommandResultError> {
            let storage = JSONFileIndexStorage(folder: folder)
            do {
                guard let snapshot = try storage.load() else {
                    return .failure(.init("There is no synced index at \(storage.location.path) yet. Run `\(name) sync run` first.\n"))
                }
                return .success(IndexChoice(snapshot: snapshot, now: now))
            } catch {
                return .failure(.init("The synced index at \(storage.location.path) could not be read. It is a cache: delete it and run `\(name) sync run`.\n"))
            }
        }
    }

    /// Takes `--index <folder>` out of the arguments, wherever it is.
    static func indexFolder(from arguments: inout [String]) -> Result<URL, ControlCommandResultError> {
        guard let index = arguments.firstIndex(of: "--index") else { return .success(JSONFileIndexStorage.defaultFolder) }
        guard index + 1 < arguments.count else { return .failure(.init("--index needs a folder.\n")) }
        let path = (arguments[index + 1] as NSString).expandingTildeInPath
        arguments.removeSubrange(index...index + 1)
        return .success(URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL)
    }

    /// The `pullRequestSource` setting, without creating the folder or recording anything.
    static func settingsSource(_ folder: URL) -> PullRequestSource {
        let store = ConfigurationStore(folder: folder)
        guard store.exists else { return .mock }
        return store.reload().settings.pullRequestSource
    }

    /// `sync status` and `sync --help`, which need no network. `sync run` and `sync check` go
    /// through `runAsync`.
    static func syncStatusOrHelp(_ arguments: [String], indexFolder: URL) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(syncHelp + "\n", exitCode: 2) : .success(syncHelp + "\n")
        }
        let json = arguments.contains("--json")
        switch command {
        case "status":
            switch savedSyncStatus(indexFolder: indexFolder) {
            case .failure(let error): return .failure(error.message)
            case .success(nil): return .success(noSyncYetText(indexFolder: indexFolder))
            case .success(let status?):
                if json { return encodeJSON(status) }
                return .success(statusText(status, location: JSONFileIndexStorage(folder: indexFolder).location, now: Date()))
            }
        case "run", "check":
            return .failure("sync \(command) runs only from the command line tool itself.\n")
        default:
            return .failure("Unknown command: sync \(command).\n\n\(syncHelp)\n", exitCode: 2)
        }
    }

    /// The status the last sync saved in the index, or nil when no sync has saved one. Reads the
    /// index file and nothing else, and writes nothing: `sync status` and MCP's `sync_status`.
    static func savedSyncStatus(indexFolder: URL) -> Result<GitHubSyncStatus?, ControlCommandResultError> {
        let storage = JSONFileIndexStorage(folder: indexFolder)
        do {
            return .success(try storage.load()?.status)
        } catch {
            return .failure(.init("The synced index at \(storage.location.path) could not be read. It is a cache: delete it and run `\(name) sync run`.\n"))
        }
    }

    static func noSyncYetText(indexFolder: URL) -> String {
        "No sync has run yet. The index would be at \(JSONFileIndexStorage(folder: indexFolder).location.path).\n"
    }

    /// What the real tool needs to reach GitHub. Tests give a fake transport and token, and say
    /// whether the app is running.
    struct SyncDependencies: Sendable {
        var transport: any GitHubTransport = URLSessionGitHubTransport()
        var tokenProvider: any GitHubTokenProvider = GitHubCLITokenProvider()
        var now: @Sendable () -> Date = { Date() }
        /// Whether the app is running on this Mac. See `appSyncsItself`.
        var appIsRunning: @Sendable () -> Bool = { RunningApp.isRunning() }
    }

    /// One sync, as `sync run` and `sync check` and their MCP tools run it, and what came of it.
    struct SyncOutcome: Sendable {
        var kind: GitHubSync.RunKind
        var status: GitHubSyncStatus
        /// Why the saved index could not be read, when it could not. The run builds it again.
        var loadProblem: String?
        var location: URL
        var source: PullRequestSource
    }

    /// Runs one sync, the same one the app runs on its timer, with the watched repositories from
    /// the configuration folder, which it reads and never writes.
    ///
    /// A full run saves the index, as the app's does. A login check saves nothing: it asks `gh`
    /// for the token and GitHub who it belongs to, and reports, so a check is a read. The app's
    /// own Check Again, in Settings, is unchanged. `onUpdate` hears the status as the run goes.
    static func performSync(_ kind: GitHubSync.RunKind, configFolder: URL, indexFolder: URL,
                            dependencies: SyncDependencies,
                            onUpdate: @escaping @Sendable (GitHubSyncStatus) -> Void = { _ in }) async -> SyncOutcome {
        let store = ConfigurationStore(folder: configFolder)
        let settings = store.exists ? store.reload().settings : .defaults
        let file = JSONFileIndexStorage(folder: indexFolder)
        let storage: any GitHubIndexStorage = kind == .loginCheck ? ReadOnlyIndexStorage(file) : file
        let sync = GitHubSync(transport: dependencies.transport, tokenProvider: dependencies.tokenProvider,
                              storage: storage, now: dependencies.now, onUpdate: { onUpdate($0.status) })
        let loadProblem = await sync.loadSaved()
        await sync.configure(watchedRepositories: settings.watchedRepositoryList, interval: TimeInterval(settings.syncIntervalSeconds))
        let status = await sync.run(kind)
        return SyncOutcome(kind: kind, status: status, loadProblem: loadProblem, location: file.location, source: settings.pullRequestSource)
    }

    /// What `sync run` and `sync check` print, and their MCP tools answer.
    static func outcomeText(_ outcome: SyncOutcome, now: Date) -> String {
        var text = outcome.loadProblem.map { "note\t\($0)\n" } ?? ""
        text += outcome.kind == .full ? runText(outcome.status, location: outcome.location, now: now)
                                      : statusText(outcome.status, location: outcome.location, now: now)
        if outcome.kind == .full, outcome.source == .mock {
            text += "\n" + mockSourceNote
        }
        return text
    }

    static let mockSourceNote = "The app shows the mock data until pullRequestSource is github: `\(name) config set pullRequestSource github`.\n"

    /// Why a sync from the tool would be wasted, or nil when it would not: the app is running and
    /// its source is GitHub, so it syncs on its own timer, and began a run as soon as the source
    /// became GitHub. The app keeps its index in memory and saves it after each run, so a sync
    /// from here would be written over at the app's next save and never shown in its window,
    /// and it would spend the same rate limit twice.
    static func appSyncsItself(configFolder: URL, dependencies: SyncDependencies) -> String? {
        guard settingsSource(configFolder) == .github, dependencies.appIsRunning() else { return nil }
        return "PR Inspector is running and its pullRequestSource is github, so the app syncs from GitHub itself: it started when the source became github, runs again every syncIntervalSeconds, and starts again when watchedRepositories changes. A sync from here would be written over by the app's next save and would not show in its window, so none was started. `\(name) sync status` shows how the app's last sync went.\n"
    }

    /// Runs a command, including `sync run` and `sync check`, which use the network.
    static func runAsync(_ arguments: [String], sourceFromSettings: Bool = false,
                         dependencies: SyncDependencies = SyncDependencies()) async -> ControlCommandResult {
        var rest = arguments
        guard let first = rest.firstIndex(where: { !$0.hasPrefix("--") && !isOptionValue(at: $0, in: arguments) }),
              rest[first] == "sync", first + 1 < rest.count, ["run", "check"].contains(rest[first + 1]),
              !rest.contains("--help"), !rest.contains("-h")
        else {
            return run(arguments, sourceFromSettings: sourceFromSettings)
        }
        let kind: GitHubSync.RunKind = rest[first + 1] == "run" ? .full : .loginCheck
        rest.removeSubrange(first...first + 1)
        let configFolder: URL
        switch configurationFolder(from: &rest) {
        case .success(let url): configFolder = url
        case .failure(let error): return .failure(error.message, exitCode: 2)
        }
        let indexFolder: URL
        switch self.indexFolder(from: &rest) {
        case .success(let url): indexFolder = url
        case .failure(let error): return .failure(error.message, exitCode: 2)
        }
        let json = rest.contains("--json")
        rest.removeAll { $0 == "--json" }
        if let unknown = rest.first {
            return .failure("Unknown option: \(unknown).\n\n\(syncHelp)\n", exitCode: 2)
        }
        if kind == .full, let refusal = appSyncsItself(configFolder: configFolder, dependencies: dependencies) {
            return .failure(refusal)
        }

        let outcome = await performSync(kind, configFolder: configFolder, indexFolder: indexFolder, dependencies: dependencies)
        if json {
            var result = encodeJSON(outcome.status)
            if outcome.status.problem != nil { result.exitCode = 1 }
            return result
        }
        let text = outcomeText(outcome, now: dependencies.now())
        return outcome.status.problem == nil ? .success(text) : ControlCommandResult(exitCode: 1, output: text, errorOutput: "")
    }

    /// True when `text` follows an option that takes a value, such as the folder after `--config`.
    private static func isOptionValue(at text: String, in arguments: [String]) -> Bool {
        guard let position = arguments.firstIndex(of: text), position > 0 else { return false }
        return ["--config", "--index", "--source"].contains(arguments[position - 1])
    }

    static func runText(_ status: GitHubSyncStatus, location: URL, now: Date) -> String {
        let run = status.lastRun
        var text = ""
        text += "Account        \(status.accountLogin ?? "unknown")\n"
        text += "Pull requests  \(status.pullRequestCount) (\(status.detailedCount) with full detail)\n"
        text += "Requests       \(run.totalRequests): \(run.graphQLRequests) GraphQL, \(run.restRequests) REST (\(run.restNotModified) not modified)\n"
        text += "Points spent   GraphQL \(run.graphQLPoints), REST \(run.restPoints)\n"
        text += "Took           \(String(format: "%.1f", status.lastRunSeconds ?? 0)) s\n"
        text += rateLimitLines(status, now: now)
        text += "Saved to       \(location.path)\n"
        text += problemAndWarningLines(status, now: now)
        return text
    }

    static func statusText(_ status: GitHubSyncStatus, location: URL, now: Date) -> String {
        var text = ""
        text += "Account        \(status.accountLogin ?? "unknown")\(status.hasLogin == false ? " (no gh login)" : "")\n"
        text += "Pull requests  \(status.pullRequestCount) (\(status.detailedCount) with full detail)\n"
        text += "Last sync      \(status.lastSuccessAt.map { "\($0.formatted(.iso8601)) (\(RelativeAge.ago($0, now: now)))" } ?? "never")\n"
        if let attempt = status.lastAttemptAt, attempt != status.lastSuccessAt {
            text += "Last attempt   \(attempt.formatted(.iso8601)) (\(RelativeAge.ago(attempt, now: now)))\n"
        }
        let run = status.lastRun
        text += "Last run       \(run.totalRequests) requests, GraphQL \(run.graphQLPoints) points, REST \(run.restPoints), \(String(format: "%.1f", status.lastRunSeconds ?? 0)) s\n"
        text += rateLimitLines(status, now: now)
        text += "Index          \(location.path)\n"
        text += problemAndWarningLines(status, now: now)
        return text
    }

    private static func rateLimitLines(_ status: GitHubSyncStatus, now: Date) -> String {
        var text = ""
        for (key, label) in [("graphql", "GraphQL"), ("core", "REST")] {
            guard let reading = status.rateLimits[key] else { continue }
            text += "Rate limit     \(label) \(reading.summary), resets in \(RelativeAge.short(max(0, reading.resetAt.timeIntervalSince(now)))), read \(RelativeAge.ago(reading.readAt, now: now))\n"
        }
        return text
    }

    private static func problemAndWarningLines(_ status: GitHubSyncStatus, now: Date) -> String {
        var text = ""
        if let problem = status.problem {
            text += "problem\t\(problem.shortText(now: now)). \(problem.explanation)\n"
        }
        for warning in status.warnings { text += "warning\t\(warning)\n" }
        return text
    }
}

/// The index file, read as usual and never written: for a login check, which is a read.
struct ReadOnlyIndexStorage: GitHubIndexStorage {
    let file: JSONFileIndexStorage
    init(_ file: JSONFileIndexStorage) { self.file = file }
    var location: URL { file.location }
    func load() throws -> GitHubIndexSnapshot? { try file.load() }
    func save(_ snapshot: GitHubIndexSnapshot) throws {}
}
