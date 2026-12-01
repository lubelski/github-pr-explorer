import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// Settings, Repositories: the repositories it lists, watched or kept with watching off, as
/// `settings.json` holds them, and the same changes through the store, `ctl repositories` and
/// its MCP tools. Always against a temporary folder.
@Suite struct RepositorySettingsTests {
    let config = TemporaryConfiguration()

    var folder: [String] { ["--config", config.folder.path] }

    @Test func theTableListsWatchedAndUnwatchedOnceEach() throws {
        let settings = ConfigurationSettings(watchedRepositories: ["acme/web", "acme/API"],
                                             unwatchedRepositories: ["acme/docs", "acme/api"])
        let entries = settings.repositoryEntries
        // By name ignoring case, and one in both lists is watched, spelled as watchedRepositories has it.
        #expect(entries == [RepositoryEntry(name: "acme/API", isWatched: true), RepositoryEntry(name: "acme/docs", isWatched: false),
                            RepositoryEntry(name: "acme/web", isWatched: true)])
        #expect(settings.repositoryEntry(named: "ACME/DOCS")?.isWatched == false)
        #expect(settings.repositoryEntry(named: "acme/infra") == nil)
    }

    @Test func unwatchedRepositoriesIsASettingLikeAnyOther() throws {
        // Decoded, refused when a name is not owner/name, and set from text as config set does.
        let decoded = try ConfigurationSettings.decode(Data(#"{"formatVersion": 1, "unwatchedRepositories": ["acme/docs"]}"#.utf8))
        #expect(decoded.unwatchedRepositories == ["acme/docs"])
        do {
            _ = try ConfigurationSettings.decode(Data(#"{"formatVersion": 1, "unwatchedRepositories": ["acme"]}"#.utf8))
            Issue.record("a name that is not owner/name was accepted")
        } catch {
            #expect(error.path == "unwatchedRepositories[0]")
        }
        let summary = try config.store.set(key: "unwatchedRepositories", value: "acme/docs, acme/DOCS,globex/billing", author: .commandLine)
        #expect(summary.contains("acme/docs, globex/billing"))
        #expect(config.store.snapshot.settings.unwatchedRepositories == ["acme/docs", "globex/billing"])
        #expect(ConfigurationStore.settableKeys.contains("unwatchedRepositories"))
        #expect(ConfigurationStore.settingDescription(for: "unwatchedRepositories") != nil)
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "unwatchedRepositories", value: "acme", author: .commandLine) }
        // Left out, it is empty, so a file from before reads as it did.
        #expect(try ConfigurationSettings.decode(Data(#"{"formatVersion": 1}"#.utf8)).unwatchedRepositories.isEmpty)
    }

    @Test func watchingMovesARepositoryBetweenTheLists() throws {
        let store = config.store
        #expect(try store.setRepositoryWatched("acme/api", true, author: .settingsWindow) == "Added acme/api to Settings, Repositories, watched in full")
        #expect(store.snapshot.settings.watchedRepositories == ["acme/api"])
        // Off keeps it listed.
        try store.setRepositoryWatched("ACME/API", false, author: .settingsWindow)
        #expect(store.snapshot.settings.watchedRepositories.isEmpty)
        #expect(store.snapshot.settings.unwatchedRepositories == ["acme/api"], "it keeps the spelling it was added with")
        // On again moves it back.
        try store.setRepositoryWatched("acme/api", true, author: .settingsWindow)
        #expect(store.snapshot.settings.watchedRepositories == ["acme/api"])
        #expect(store.snapshot.settings.unwatchedRepositories.isEmpty)
        // Already so: nothing is written, and no version is added.
        let before = try config.versions().count
        #expect(try store.setRepositoryWatched("acme/api", true, author: .settingsWindow) == "acme/api is already watched in full")
        #expect(try config.versions().count == before)
        // A new one with watching off.
        try store.setRepositoryWatched("acme/docs", false, author: .settingsWindow)
        #expect(store.snapshot.settings.repositoryEntries.map(\.name) == ["acme/api", "acme/docs"])
        #expect(try config.versions().first?.author == ChangeAuthor.settingsWindow.rawValue)
        #expect(throws: ConfigurationError.self) { try store.setRepositoryWatched("acme", true, author: .settingsWindow) }
    }

    @Test func removingTakesItOutOfTheTableAndLeavesItsOtherSettings() throws {
        let store = config.store
        try store.setRepositoryWatched("acme/web", true, author: .settingsWindow)
        try store.setShorthand(.repository, for: "acme/web", to: "Web", author: .settingsWindow)
        try store.chooseSizeBreakdown(FileKindsFile.codeTestsDocsID, for: "acme/web", author: .settingsWindow)
        let summary = try store.removeRepository("acme/WEB", author: .settingsWindow)
        #expect(summary == "Removed acme/web from Settings, Repositories. It is no longer watched in full")
        let snapshot = store.snapshot
        #expect(snapshot.settings.repositoryEntries.isEmpty)
        #expect(snapshot.shorthands.shorthand(.repository, for: "acme/web") == "Web")
        #expect(snapshot.settings.ownSizeBreakdown(for: "acme/web") == FileKindsFile.codeTestsDocsID)
        #expect(throws: ConfigurationError.self) { try store.removeRepository("acme/web", author: .settingsWindow) }
    }

    @Test func aRowCountsOpenPullRequestsAndSaysWhenItWasLastRead() throws {
        let world = MockWorld.standard
        let settings = ConfigurationSettings(watchedRepositories: ["acme/api"], unwatchedRepositories: ["acme/nowhere", "globex/docs"],
                                             sizeBreakdownByRepository: ["ACME/API": FileKindsFile.totalOnlyID])
        let shorthands = Shorthands([Shorthand(kind: .repository, target: "acme/api", shorthand: "API")])
        let rows = RepositoryTable.rows(settings: settings, shorthands: shorthands, pullRequests: world.pullRequests)
        #expect(rows.map(\.name) == ["acme/api", "acme/nowhere", "globex/docs"])
        let api = try #require(rows.first)
        let openInAPI = world.pullRequests.count { $0.repository.fullName == "acme/api" && $0.state == .open }
        #expect(api.openCount == openInAPI && openInAPI > 0)
        let newest = world.pullRequests.filter { $0.repository.fullName == "acme/api" }.map(\.provenance.metadata.fetchedAt).max()
        #expect(api.lastSync == newest)
        #expect(api.shorthand == "API")
        #expect(api.sizeBreakdown == FileKindsFile.totalOnlyID)
        // Nothing in the index: never read, and no count.
        #expect(rows[1].openCount == 0 && rows[1].lastSync == nil)

        // While the source is GitHub, a watched repository is read in full by every list pass.
        let listedAt = world.now.addingTimeInterval(60)
        let synced = RepositoryTable.rows(settings: settings, shorthands: .none, pullRequests: world.pullRequests, listedAt: listedAt)
        #expect(synced[0].lastSync == listedAt)
        #expect(synced[1].lastSync == nil, "a repository that is not watched is not read by the list pass in full")
        #expect(RepositoryTable.countLine(rows) == "1 watched of 3")
        #expect(RepositoryTable.countLine([]) == "None yet")
    }

    // MARK: The command line

    @Test func theCommandLineChangesWhatSettingsChanges() throws {
        var result = ControlCommand.run(["repositories", "watch", "acme/api"] + folder)
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Added acme/api to Settings, Repositories, watched in full.\n")
        result = ControlCommand.run(["repositories", "unwatch", "acme/docs"] + folder)
        #expect(result.exitCode == 0)
        try config.store.setShorthand(.repository, for: "acme/api", to: "API", author: .commandLine)
        result = ControlCommand.run(["repositories", "list"] + folder)
        #expect(result.output == "acme/api\twatched\tshorthand API\nacme/docs\tnot watched\n")
        result = ControlCommand.run(["repositories", "list", "--json"] + folder)
        let report = try PRInspectorJSON.decoder().decode(ControlCommand.RepositoriesReport.self, from: Data(result.output.utf8))
        #expect(report.repositories.map(\.name) == ["acme/api", "acme/docs"])
        #expect(report.repositories.map(\.watched) == [true, false])
        result = ControlCommand.run(["repositories", "remove", "acme/docs"] + folder)
        #expect(result.exitCode == 0)
        #expect(config.store.reload().settings.unwatchedRepositories.isEmpty)
        #expect(try config.versions().first?.author == ChangeAuthor.commandLine.rawValue)
        // Mistakes.
        #expect(ControlCommand.run(["repositories", "remove", "acme/docs"] + folder).exitCode == 1)
        #expect(ControlCommand.run(["repositories", "watch"] + folder).exitCode == 2)
        #expect(ControlCommand.run(["repositories", "fly"] + folder).exitCode == 2)
        #expect(ControlCommand.run(["repositories", "--help"] + folder).output.contains("repositories unwatch"))
        #expect(ControlCommand.run(["config", "show"] + folder).output.contains("unwatchedRepositories     (none)"))
    }

    @Test func anEmptyFolderListsNone() throws {
        let result = ControlCommand.run(["repositories", "list"] + folder)
        #expect(result.output.hasPrefix("No repositories in Settings, Repositories."))
        #expect(!config.store.exists, "listing never makes the folder")
    }

    // MARK: MCP

    func call(_ tool: String, _ arguments: [String: Any] = [:]) -> Result<String, ControlCommand.ControlCommandResultError> {
        MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }.call(tool, arguments)
    }

    @Test func theMCPToolsChangeWhatSettingsChanges() throws {
        #expect(MCPServer.tools.contains { $0.name == "repositories_list" })
        #expect(try call("repository_watch", ["repository": "acme/web"]).get() == "Added acme/web to Settings, Repositories, watched in full.")
        #expect(try call("repository_watch", ["repository": "acme/web", "watch": false]).get().hasPrefix("Stopped watching acme/web in full"))
        let listed = try call("repositories_list").get()
        let report = try PRInspectorJSON.decoder().decode(ControlCommand.RepositoriesReport.self, from: Data(listed.utf8))
        #expect(report.repositories.map(\.name) == ["acme/web"] && report.repositories.first?.watched == false)
        #expect(try config.versions().first?.author == ChangeAuthor.mcp.rawValue)
        #expect((try? call("repository_remove", ["repository": "acme/web"]).get()) != nil)
        #expect((try? call("repository_remove", ["repository": "acme/web"]).get()) == nil)
        #expect((try? call("repository_watch").get()) == nil)
        // setting_set takes the list too.
        #expect((try? call("setting_set", ["key": "unwatchedRepositories", "value": ["acme/docs"]]).get()) != nil)
        #expect(config.store.reload().settings.unwatchedRepositories == ["acme/docs"])
    }
}
