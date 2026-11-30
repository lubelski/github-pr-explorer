import Foundation
import PRInspectorCore

/// The sync as tools of `ctl mcp`: `sync_status`, `sync_check` and `sync_run`, the same as
/// `ctl sync status`, `sync check` and `sync run`, through the same functions.
///
/// The server answers one request at a time, and a full sync can take minutes, so `sync_run`
/// starts the sync in the background of this process and answers at once, and `sync_status`
/// follows it. `sync_check` is a few seconds at most and answers when it is done.
///
/// A tool that waits on the sync blocks the thread that called `handle`. The tool calls it from
/// its main thread, and tests from a dispatch queue, never from a Swift concurrency thread, so the
/// sync always has threads of its own to run on.
extension MCPServer {
    /// The longest `sync_run` waits before answering, so the answer comes well inside the time an
    /// MCP client gives a tool.
    static let longestSyncWait = 50

    static var syncTools: [Tool] { [
        Tool(name: "sync_status",
             description: "How syncing from GitHub stands, as `sync status` prints it: the signed-in account, how many pull requests are in the index, when the last sync finished and what it cost, the rate limit left, and any problem with what to do about it. While a sync that sync_run started is running, says so and shows its progress. Also says whether pullRequestSource is github and whether the app is running. Reads the index and the settings; changes nothing and uses no network.",
             inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
        Tool(name: "sync_check",
             description: "Check the gh login on this Mac, as `sync check` does: asks gh for its token, and GitHub whose it is, in two small requests. Answers with the account, or with what the person has to do when gh is missing or signed out: signing in is the one step that needs the person. Saves nothing. Call this before setting pullRequestSource to github.",
             inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true, openWorld: true),
        Tool(name: "sync_run",
             description: "Start one sync from GitHub, the same one the app runs on its timer and `sync run` runs: the open pull requests that involve the signed-in account and every open one in watchedRepositories, with detail for up to 60 that are new or changed. It writes the index next to the configuration folder, a cache, and never the configuration. It runs in the background and this answers at once, or after waitSeconds; a first sync can take a few minutes, so follow it with sync_status. Refused when gh has no login, and when the app is running with pullRequestSource github, since the app then syncs on its own.",
             inputSchema: ["type": "object", "properties": [
                "waitSeconds": ["type": "integer", "minimum": 0, "maximum": longestSyncWait, "default": 0,
                                "description": "Wait up to this many seconds for the sync to finish before answering. With 0 the answer comes as soon as the sync has started."],
             ] as [String: Any]], readOnly: false, openWorld: true),
    ] }

    /// Runs a sync tool. Nil when `name` is not one.
    func callSyncTool(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure>? {
        guard ["sync_status", "sync_check", "sync_run"].contains(name) else { return nil }
        guard let indexFolder else { return .failure(.init("This server was started without an index folder, so it cannot sync.")) }
        switch name {
        case "sync_status": return syncStatus(indexFolder: indexFolder)
        case "sync_check": return syncCheck(indexFolder: indexFolder)
        default: return syncRun(indexFolder: indexFolder, arguments)
        }
    }

    // MARK: sync_status

    private func syncStatus(indexFolder: URL) -> Result<String, Failure> {
        let now = syncDependencies.now()
        var text = ""
        let state = syncRunner.state
        if state.isRunning, let started = state.startedAt {
            let status = state.latest ?? GitHubSyncStatus()
            text += "Running        a sync this server started at \(started.formatted(.iso8601)) (\(RelativeAge.ago(started, now: now))), now \(Self.phaseWords(status.phase))\n"
            text += ControlCommand.statusText(status, location: JSONFileIndexStorage(folder: indexFolder).location, now: now)
        } else {
            switch ControlCommand.savedSyncStatus(indexFolder: indexFolder) {
            case .failure(let error): return .failure(.init(error.message.trimmingCharacters(in: .newlines)))
            case .success(nil): text += ControlCommand.noSyncYetText(indexFolder: indexFolder)
            case .success(let status?):
                text += ControlCommand.statusText(status, location: JSONFileIndexStorage(folder: indexFolder).location, now: now)
                if let problem = status.problem, let step = Self.personStep(problem) { text += step + "\n" }
            }
        }
        let source = ControlCommand.settingsSource(folder)
        text += "Source         \(source.rawValue)\n"
        let appRunning = syncDependencies.appIsRunning()
        text += "App            \(appRunning ? "running" : "not running")\n"
        if source == .mock {
            text += "\n" + ControlCommand.mockSourceNote.replacingOccurrences(of: "`\(ControlCommand.name) config set pullRequestSource github`", with: "setting_set with pullRequestSource github")
        } else if appRunning {
            text += "\nThe app is running with GitHub as its source, so it syncs on its own, and this is how its last saved run went.\n"
        }
        return .success(text.trimmingCharacters(in: .newlines))
    }

    static func phaseWords(_ phase: GitHubSyncStatus.Phase) -> String {
        switch phase {
        case .idle: "finishing"
        case .checkingLogin: "checking the gh login"
        case .listing: "listing the open pull requests"
        case .fetchingDetail: "fetching detail, checks and changed files"
        }
    }

    /// What the person has to do when the problem is the `gh` login, which only they can fix.
    static func personStep(_ problem: GitHubSyncProblem) -> String? {
        let after = "Then call sync_check again. PR Inspector reads the token from the gh login each time it syncs and never stores one."
        switch problem {
        case .ghMissing:
            return "This needs the person: install the GitHub command line tool with `brew install gh`, then run `gh auth login` in Terminal and sign in to github.com. \(after)"
        case .signedOut:
            return "This needs the person: run `gh auth login` in Terminal and sign in to github.com. \(after)"
        case .loginFailed:
            return "This needs the person: run `gh auth status` in Terminal and fix what it reports, usually with `gh auth login`. \(after)"
        default:
            return nil
        }
    }

    // MARK: sync_check

    private func syncCheck(indexFolder: URL) -> Result<String, Failure> {
        let folder = folder, dependencies = syncDependencies
        let outcome = Self.waitFor {
            await ControlCommand.performSync(.loginCheck, configFolder: folder, indexFolder: indexFolder, dependencies: dependencies)
        }
        var text = ControlCommand.outcomeText(outcome, now: dependencies.now())
        guard let problem = outcome.status.problem else {
            return .success((text + "The gh login works. Nothing was saved.").trimmingCharacters(in: .newlines))
        }
        if let step = Self.personStep(problem) { text += step }
        return .failure(.init(text.trimmingCharacters(in: .newlines)))
    }

    // MARK: sync_run

    private func syncRun(indexFolder: URL, _ arguments: [String: Any]) -> Result<String, Failure> {
        var wait = 0
        if let value = arguments["waitSeconds"] {
            guard let number = value as? Int, (0...Self.longestSyncWait).contains(number) else {
                return .failure(.init("waitSeconds is a whole number from 0 to \(Self.longestSyncWait)."))
            }
            wait = number
        }
        let folder = folder, dependencies = syncDependencies
        let now = dependencies.now()
        let state = syncRunner.state
        if state.isRunning, let started = state.startedAt {
            return .success("A sync this server started at \(started.formatted(.iso8601)) (\(RelativeAge.ago(started, now: now))) is still running, now \(Self.phaseWords(state.latest?.phase ?? .checkingLogin)). Call sync_status to follow it.")
        }
        if let refusal = ControlCommand.appSyncsItself(configFolder: folder, dependencies: dependencies) {
            return .failure(.init(refusal.replacingOccurrences(of: "`\(ControlCommand.name) sync status`", with: "sync_status").trimmingCharacters(in: .newlines)))
        }
        // The login first, from gh alone with no network, so a missing login is answered now and
        // nothing is started or saved.
        let login: Result<Void, GitHubAccessError> = Self.waitFor {
            do throws(GitHubAccessError) {
                _ = try await dependencies.tokenProvider.token()
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        if case .failure(let error) = login {
            let problem: GitHubSyncProblem = switch error {
            case .ghMissing: .ghMissing
            case .signedOut: .signedOut
            case .failed(let message): .loginFailed(message)
            }
            return .failure(.init("No sync was started: \(problem.explanation)\n\(Self.personStep(problem) ?? "")".trimmingCharacters(in: .newlines)))
        }

        let started = syncRunner.start(at: now) { onUpdate in
            await ControlCommand.performSync(.full, configFolder: folder, indexFolder: indexFolder, dependencies: dependencies, onUpdate: onUpdate)
        }
        guard started else { return syncRun(indexFolder: indexFolder, [:]) }
        if wait > 0, let outcome = syncRunner.wait(seconds: wait) {
            let text = ControlCommand.outcomeText(outcome, now: dependencies.now())
                .replacingOccurrences(of: "`\(ControlCommand.name) config set pullRequestSource github`", with: "setting_set with pullRequestSource github")
                .trimmingCharacters(in: .newlines)
            return outcome.status.problem == nil ? .success(text) : .failure(.init(text))
        }
        var text = "Started a sync at \(now.formatted(.iso8601))\(wait > 0 ? ", still running after \(wait) s" : ""). It runs in the background of this MCP server, which keeps answering. A first sync can take a few minutes: it lists the open pull requests that involve the signed-in account and every one in watchedRepositories, then fetches detail, checks and changed files for up to 60 that are new or changed. Call sync_status to follow it: it says Running until the sync is done. The index is saved after the list and again at the end. If this server stops first, the sync stops with it, and what was saved stays.\n"
        if ControlCommand.settingsSource(folder) == .mock {
            text += "\nThe app shows the mock data until pullRequestSource is github: setting_set with pullRequestSource github.\n"
        }
        return .success(text.trimmingCharacters(in: .newlines))
    }

    /// Runs `work` and blocks this thread until it is done. See the note on the extension.
    static func waitFor<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
        let box = ResultBox<T>()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            box.value = await work()
            done.signal()
        }
        done.wait()
        return box.value!
    }
}

/// A value handed from a task to the thread waiting on it, behind a lock.
final class ResultBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T?
    var value: T? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// The one sync `sync_run` may have going in this server: when it started, its status as it
/// goes, and how it ended. One at a time: a second `sync_run` while it runs starts nothing.
final class SyncRunner: @unchecked Sendable {
    struct State {
        var isRunning = false
        var startedAt: Date?
        /// The status as the sync last reported it.
        var latest: GitHubSyncStatus?
        var outcome: ControlCommand.SyncOutcome?
    }

    private let lock = NSLock()
    private var current = State()
    private var task: Task<Void, Never>?
    private let group = DispatchGroup()

    var state: State { lock.withLock { current } }

    /// Starts `work` in the background, unless a sync is running. Returns whether it started.
    func start(at date: Date, _ work: @escaping @Sendable (_ onUpdate: @escaping @Sendable (GitHubSyncStatus) -> Void) async -> ControlCommand.SyncOutcome) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !current.isRunning else { return false }
        current = State(isRunning: true, startedAt: date)
        group.enter()
        task = Task.detached { [self] in
            let outcome = await work { status in
                self.lock.withLock { if self.current.isRunning { self.current.latest = status } }
            }
            lock.withLock {
                current.isRunning = false
                current.latest = outcome.status
                current.outcome = outcome
            }
            group.leave()
        }
        return true
    }

    /// Blocks up to `seconds` for the sync to finish. Its outcome, or nil when it is still running.
    func wait(seconds: Int) -> ControlCommand.SyncOutcome? {
        _ = group.wait(timeout: .now() + .seconds(seconds))
        let state = state
        return state.isRunning ? nil : state.outcome
    }

    /// For tests: waits for the sync to finish, without blocking a thread.
    func finished() async {
        await lock.withLock { task }?.value
    }
}
