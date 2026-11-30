import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// The sync tools of `ctl mcp`, against temporary configuration and index folders and a fake
/// GitHub. Nothing here reaches the network or runs gh.
@Suite struct SyncMCPToolTests {
    let config = TemporaryConfiguration()
    let indexFolder = FileManager.default.temporaryDirectory.appending(path: "pr-inspector-index-\(UUID().uuidString)", directoryHint: .isDirectory)
    let github = FakeGitHub()

    var indexFile: URL { indexFolder.appending(path: JSONFileIndexStorage.fileName) }

    func server(token: Result<String, GitHubAccessError> = .success(FakeGitHub.token), appIsRunning: Bool = false,
                transport: (any GitHubTransport)? = nil) -> MCPServer {
        let dependencies = ControlCommand.SyncDependencies(transport: transport ?? github, tokenProvider: FixedTokenProvider(token),
                                                           now: { FakeGitHub.now }, appIsRunning: { appIsRunning })
        return MCPServer(folder: config.folder, indexFolder: indexFolder, syncDependencies: dependencies) {
            .success(ControlCommand.IndexChoice(world: .standard))
        }
    }

    /// Calls a tool through JSON-RPC from a dispatch queue, as the tool's main thread would, never
    /// from a Swift concurrency thread. See `MCPServer+Sync.swift`.
    func call(_ server: MCPServer, _ tool: String, _ arguments: [String: Any] = [:]) async throws -> (text: String, isError: Bool) {
        let request: [String: Any] = ["jsonrpc": "2.0", "id": 9, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
        let line = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let box = UnsafeServer(server)
        let response: String? = await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: box.server.handle(line)) }
        }
        let text = try #require(response)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let result = try #require(object["result"] as? [String: Any], "\(object)")
        let content = try #require(result["content"] as? [[String: Any]])
        return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    struct UnsafeServer: @unchecked Sendable {
        let server: MCPServer
        init(_ server: MCPServer) { self.server = server }
    }

    func cleanUp() { try? FileManager.default.removeItem(at: indexFolder) }

    // MARK: sync_status

    @Test func statusBeforeAnySyncReadsAndWritesNothing() async throws {
        defer { cleanUp() }
        let answer = try await call(server(), "sync_status")
        #expect(!answer.isError)
        #expect(answer.text.hasPrefix("No sync has run yet."))
        #expect(answer.text.contains("Source         mock"))
        #expect(answer.text.contains("App            not running"))
        #expect(answer.text.contains("setting_set with pullRequestSource github"))
        #expect(!FileManager.default.fileExists(atPath: indexFolder.path), "a status never makes the index")
        #expect(!config.store.exists, "nor the configuration folder")
        #expect(github.sent.isEmpty)
    }

    // MARK: sync_check

    @Test func checkAnswersWithTheAccountAndSavesNothing() async throws {
        defer { cleanUp() }
        let answer = try await call(server(), "sync_check")
        #expect(!answer.isError, "\(answer.text)")
        #expect(answer.text.contains("Account        robin-quill"))
        #expect(answer.text.contains("The gh login works. Nothing was saved."))
        #expect(!answer.text.contains(FakeGitHub.token))
        #expect(Set(github.sent.map(\.kind)) == [.viewer, .teams])
        #expect(!FileManager.default.fileExists(atPath: indexFolder.path), "a check is a read")
        #expect(!config.store.exists)
    }

    @Test func checkLeavesAnExistingIndexAsItWas() async throws {
        defer { cleanUp() }
        let server = server()
        _ = try await call(server, "sync_run", ["waitSeconds": 30])
        let before = try Data(contentsOf: indexFile)
        let answer = try await call(server, "sync_check")
        #expect(!answer.isError)
        #expect(answer.text.contains("Pull requests  2"))
        #expect(try Data(contentsOf: indexFile) == before)
    }

    @Test(arguments: [GitHubAccessError.signedOut, .ghMissing, .failed("could not read the keyring")])
    func checkWithoutALoginSaysWhatThePersonMustDo(_ error: GitHubAccessError) async throws {
        defer { cleanUp() }
        let answer = try await call(server(token: .failure(error)), "sync_check")
        #expect(answer.isError)
        #expect(answer.text.contains("This needs the person"))
        #expect(answer.text.contains("gh auth"))
        #expect(answer.text.contains("Then call sync_check again."))
        if error == .ghMissing { #expect(answer.text.contains("brew install gh")) }
        #expect(github.sent.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: indexFolder.path))
    }

    // MARK: sync_run

    @Test func runStartsInTheBackgroundAndStatusFollowsIt() async throws {
        defer { cleanUp() }
        let server = server()
        let started = try await call(server, "sync_run")
        #expect(!started.isError, "\(started.text)")
        #expect(started.text.hasPrefix("Started a sync at 2026-11-25T18:00:00Z."))
        #expect(started.text.contains("Call sync_status to follow it"))
        #expect(started.text.contains("setting_set with pullRequestSource github"))
        await server.syncRunner.finished()

        let status = try await call(server, "sync_status")
        #expect(!status.isError)
        #expect(!status.text.contains("Running"))
        #expect(status.text.contains("Account        robin-quill"))
        #expect(status.text.contains("Pull requests  2 (2 with full detail)"))
        #expect(status.text.contains("Last sync      2026-11-25T18:00:00Z"))
        #expect(FileManager.default.fileExists(atPath: indexFile.path))
        #expect(!config.store.exists, "a sync never writes the configuration folder")
    }

    @Test func runCanWaitForTheResult() async throws {
        defer { cleanUp() }
        try config.store.set(key: "watchedRepositories", value: "acme/docs", author: .commandLine)
        try config.store.set(key: "pullRequestSource", value: "github", author: .commandLine)
        let answer = try await call(server(), "sync_run", ["waitSeconds": 30])
        #expect(!answer.isError, "\(answer.text)")
        #expect(answer.text.contains("Pull requests  3"), "it reads watchedRepositories")
        #expect(answer.text.contains("Rate limit     GraphQL 4,900 of 5,000 left"))
        #expect(!answer.text.contains("mock data"), "the source is already github")
        #expect(!answer.text.contains(FakeGitHub.token))
    }

    @Test func aSecondRunWhileOneRunsStartsNothing() async throws {
        defer { cleanUp() }
        let gate = GatedTransport(github)
        let server = server(transport: gate)
        _ = try await call(server, "sync_run")
        let again = try await call(server, "sync_run")
        #expect(!again.isError)
        #expect(again.text.contains("is still running"))
        let status = try await call(server, "sync_status")
        #expect(status.text.hasPrefix("Running        a sync this server started at 2026-11-25T18:00:00Z"))
        gate.open()
        await server.syncRunner.finished()
        #expect(github.count(.viewer) == 1, "only one sync ran")
        let after = try await call(server, "sync_status")
        #expect(after.text.contains("Pull requests  2"))
    }

    @Test func runWithoutALoginStartsNothing() async throws {
        defer { cleanUp() }
        let answer = try await call(server(token: .failure(.signedOut)), "sync_run")
        #expect(answer.isError)
        #expect(answer.text.hasPrefix("No sync was started: gh is not signed in to github.com."))
        #expect(answer.text.contains("This needs the person: run `gh auth login` in Terminal"))
        #expect(github.sent.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: indexFolder.path))
    }

    @Test func runIsLeftToTheAppWhenItSyncsItself() async throws {
        defer { cleanUp() }
        try config.store.set(key: "pullRequestSource", value: "github", author: .commandLine)
        let answer = try await call(server(appIsRunning: true), "sync_run")
        #expect(answer.isError)
        #expect(answer.text.contains("the app syncs from GitHub itself"))
        #expect(answer.text.contains("sync_status shows how the app's last sync went"))
        #expect(github.sent.isEmpty)
        let status = try await call(server(appIsRunning: true), "sync_status")
        #expect(status.text.contains("App            running"))
        #expect(status.text.contains("it syncs on its own"))
    }

    @Test func aRunningAppWithTheMockSourceDoesNotSync() async throws {
        defer { cleanUp() }
        let server = server(appIsRunning: true)
        let answer = try await call(server, "sync_run", ["waitSeconds": 30])
        #expect(!answer.isError, "\(answer.text)")
        #expect(answer.text.contains("Pull requests  2"))
    }

    @Test func runRefusesABadWait() async throws {
        let answer = try await call(server(), "sync_run", ["waitSeconds": 600])
        #expect(answer.isError)
        #expect(answer.text.contains("waitSeconds"))
        #expect(github.sent.isEmpty)
    }

    // MARK: The server

    @Test func aServerWithoutAnIndexFolderCannotSync() async throws {
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        for tool in ["sync_status", "sync_check", "sync_run"] {
            let answer = try await call(server, tool)
            #expect(answer.isError)
            #expect(answer.text.contains("without an index folder"))
        }
    }

    @Test func theToolsSayWhichReachGitHub() throws {
        let response = try #require(server().handle(#"{"jsonrpc": "2.0", "id": 1, "method": "tools/list"}"#))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
        let tools = try #require((object["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        func annotations(_ name: String) -> [String: Bool] {
            (tools.first { $0["name"] as? String == name }?["annotations"] as? [String: Bool]) ?? [:]
        }
        #expect(annotations("sync_status") == ["readOnlyHint": true, "openWorldHint": false])
        #expect(annotations("sync_check") == ["readOnlyHint": true, "openWorldHint": true])
        #expect(annotations("sync_run") == ["readOnlyHint": false, "openWorldHint": true])
        #expect(annotations("setting_set") == ["readOnlyHint": false, "openWorldHint": false])
    }
}

/// A transport that holds every request until it is opened, so a sync can be caught running.
final class GatedTransport: GitHubTransport, @unchecked Sendable {
    private let inner: any GitHubTransport
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ inner: any GitHubTransport) { self.inner = inner }

    func open() {
        let resumed = lock.withLock {
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        resumed.forEach { $0.resume() }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock {
                if isOpen { return true }
                waiting.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
        return try await inner.send(request)
    }
}
