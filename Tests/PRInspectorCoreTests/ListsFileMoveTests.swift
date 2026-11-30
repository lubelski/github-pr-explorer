import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// The one-time move of `saved-filters.json`, the lists' file until 2026-11-29, to `lists.json`.
/// Every test builds a folder as the earlier release left it, in a temporary folder, and never
/// touches the real one.
@Suite struct ListsFileMoveTests {
    /// A `saved-filters.json` as an earlier release could have left it: a `$schema` link to the
    /// earlier schema, a retired top-level key, retired keys and `showsAsTab` on a list, a
    /// condition on the retired `repositoryStarred`, the retired status `checking`, a sort, a
    /// grouping and Pull Requests' own arrangement. Placeholder names only.
    static let earlierFile = """
        {
          "$schema" : "https://github.com/lubelski/pr-inspector/schemas/saved-filters.schema.json",
          "everything" : {"groupBy" : ["organization"], "starredOnTop" : true},
          "formatVersion" : 1,
          "pullRequestsList" : {"grouping" : {"by" : "status"}},
          "savedFilters" : [
            {"id" : "ada-and-sam", "name" : "Ada and Sam", "showsAsTab" : false, "groupBy" : ["author"], "starredOnTop" : false,
             "description" : "Work by Ada Park and Sam Rivera",
             "sortLevels" : [{"by" : "status"}, {"by" : "updated", "direction" : "ascending"}],
             "grouping" : {"by" : "author", "order" : "count", "startsOpen" : false},
             "filter" : {"sets" : [{"conditions" : [{"field" : "author", "values" : ["ada-park", "sam-rivera"]}]}]}},
            {"id" : "starred-blocked", "name" : "Starred and blocked", "groupOrder" : {"repository" : ["acme/web", "acme/api"]},
             "filter" : {"sets" : [{"conditions" : [{"field" : "repositoryStarred", "values" : ["true"]},
                                                     {"field" : "status", "values" : ["checking", "mergeConflicts"]}]}]}}
          ]
        }
        """

    /// A folder as the release before the move left it: settings, the README and the lists in
    /// `saved-filters.json`, all recorded in History.
    static func earlierFolder(_ lists: String = earlierFile, gitPath: String = ConfigurationHistory.defaultGitPath) throws -> TemporaryConfiguration {
        let config = TemporaryConfiguration(gitPath: gitPath)
        try config.write(#"{"formatVersion": 1}"#, to: "settings.json")
        try config.write("# PR Inspector configuration\n", to: "README.md")
        try config.write(ConfigurationReadme.gitignore, to: ".gitignore")
        try config.write(lists, to: "saved-filters.json")
        if config.store.history.availability() == nil {
            try config.store.history.commitPending(summary: "Created the configuration folder", author: .app)
        }
        return config
    }

    static func object(_ text: String) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary)
    }

    // MARK: Only the earlier file

    @Test func theEarlierFileIsMovedWithEveryKeyAsOneVersion() throws {
        let config = try Self.earlierFolder()
        let before = try config.versions()
        let snapshot = try config.store.prepare(author: .app)

        #expect(config.store.listsFileMove == .moved(lists: 2, renamedIDs: [:], earlierFileKept: false))
        #expect(!config.exists("saved-filters.json"))
        #expect(config.exists("lists.json"))

        // Every key is kept, the retired ones too. Only the lists' key and the schema link change.
        var expected = try Self.object(Self.earlierFile) as! [String: Any]
        expected["lists"] = expected.removeValue(forKey: "savedFilters")
        expected["$schema"] = "https://github.com/lubelski/pr-inspector/schemas/lists.schema.json"
        #expect(try Self.object(config.read("lists.json")) == NSDictionary(dictionary: expected))

        // The lists read as they did.
        #expect(snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
        #expect(snapshot.savedFilters[0].showsAsTab == false)
        #expect(snapshot.savedFilters[0].description == "Work by Ada Park and Sam Rivera")
        #expect(snapshot.savedFilters[0].arrangement.grouping == ListGrouping(by: .author, order: .count, startsOpen: false))
        #expect(snapshot.pullRequestsArrangement.grouping.by == .status)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")

        // One version, saying what happened, with both files in it.
        let versions = try config.versions()
        #expect(versions.count == before.count + 1)
        #expect(versions[0].summary == "Moved saved-filters.json to lists.json, its key savedFilters renamed lists, keeping all 2 lists")
        #expect(versions[0].author == ChangeAuthor.app.rawValue)
        #expect(Set(versions[0].files) == ["lists.json", "saved-filters.json"])
        // The earlier file is still in History, byte for byte.
        #expect(try config.store.history.git(["show", "\(before[0].id):saved-filters.json"]) == Self.earlierFile)

        // Once only: the next start finds nothing to move and records nothing.
        try config.store.prepare(author: .app)
        #expect(config.store.listsFileMove == .nothingToMove)
        #expect(try config.versions().count == versions.count)
    }

    @Test func untilItIsMovedTheEarlierFileIsReadInPlace() throws {
        let config = try Self.earlierFolder()
        // Reading, as `ctl` does to look, moves nothing.
        let snapshot = config.store.reload()
        #expect(snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        #expect(config.exists("saved-filters.json") && !config.exists("lists.json"))
    }

    @Test func editsMadeOnDiskBeforeTheMoveAreRecordedFirst() throws {
        let config = try Self.earlierFolder()
        let edited = Self.earlierFile.replacingOccurrences(of: "\"Ada and Sam\"", with: "\"Ada and Sam, edited\"")
        try config.write(edited, to: "saved-filters.json")
        try config.store.prepare(author: .app)
        let versions = try config.versions()
        #expect(versions[0].summary.hasPrefix("Moved saved-filters.json to lists.json"))
        #expect(versions[1].author == ChangeAuthor.editedOnDisk.rawValue)
        #expect(try config.store.history.git(["show", "\(versions[1].id):saved-filters.json"]) == edited)
        #expect(config.store.snapshot.savedFilters[0].name == "Ada and Sam, edited")
    }

    @Test func aListWithTheIDOfPullRequestsIsGivenAnother() throws {
        let file = #"{"formatVersion": 1, "savedFilters": [{"id": "pull-requests", "name": "My pull requests", "filter": {"sets": []}}, {"id": "mine", "name": "Mine", "filter": {"sets": []}}]}"#
        let config = try Self.earlierFolder(file)
        // Read in place, it is not refused for having the id Pull Requests now has.
        #expect(config.store.reload().problems.isEmpty)
        let snapshot = try config.store.prepare(author: .app)
        #expect(config.store.listsFileMove == .moved(lists: 2, renamedIDs: ["pull-requests": "pull-requests-2"], earlierFileKept: false))
        #expect(snapshot.savedFilters.map(\.id) == ["pull-requests-2", "mine"])
        #expect(snapshot.savedFilters[0].name == "My pull requests")
        #expect(try config.versions()[0].summary.contains("the list pull-requests has the id pull-requests-2"))
    }

    // MARK: Both files

    @Test func withBothFilesTheNewOneIsUsedAndTheEarlierOneIsLeftAndReported() throws {
        let config = try Self.earlierFolder()
        let lists = #"{"formatVersion": 1, "lists": [{"id": "mine", "name": "Mine", "filter": {"sets": []}}]}"#
        try config.write(lists, to: "lists.json")
        let snapshot = try config.store.prepare(author: .app)

        #expect(config.store.listsFileMove == .bothExist)
        #expect(snapshot.savedFilters.map(\.id) == ["mine"])
        #expect(try config.read("saved-filters.json") == Self.earlierFile, "the earlier file is never changed")
        #expect(try config.read("lists.json") == lists)
        let problem = try #require(snapshot.problems.first { $0.file == "saved-filters.json" })
        #expect(!problem.refusesFile)
        #expect(problem.problem.contains("lists.json is used and saved-filters.json is not read. Nothing was deleted."))
        // A change to the lists is still made, to lists.json.
        try config.store.addSavedFilter(SavedFilter(id: "blocked", name: "Blocked", filter: .everything), author: .commandLine)
        #expect(try config.read("saved-filters.json") == Self.earlierFile)
    }

    // MARK: An earlier file with a problem

    @Test func anEarlierFileThatDoesNotValidateIsLeftAndStillRead() throws {
        // A valid version is in History, then a hand edit breaks it.
        let config = try Self.earlierFolder()
        let broken = #"{"formatVersion": 1, "savedFilters": [{"id": "x", "name": "X", "filter": {"sets": [{"conditions": [{"field": "colour", "values": ["red"]}]}]}}]}"#
        try config.write(broken, to: "saved-filters.json")
        let snapshot = try config.store.prepare(author: .app)

        guard case .earlierFileHasProblem(let problem) = config.store.listsFileMove else {
            Issue.record("expected the move to wait for the file to be fixed, not \(config.store.listsFileMove)")
            return
        }
        #expect(problem.contains("saved-filters.json, at savedFilters[0].filter.sets[0].conditions[0].field"))
        #expect(try config.read("saved-filters.json") == broken, "it is never changed")
        #expect(!config.exists("lists.json"))
        // The last version that worked is in use, as for any refused file.
        let refused = try #require(snapshot.problems.first { $0.file == "saved-filters.json" })
        #expect(refused.refusesFile && refused.lastGoodInUse)
        #expect(snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
        // A change to the lists waits for it to be fixed, so nothing writes lists.json over it.
        #expect(throws: ConfigurationError.self) {
            try config.store.addSavedFilter(SavedFilter(id: "blocked", name: "Blocked", filter: .everything), author: .commandLine)
        }
        #expect(!config.exists("lists.json"))
        // `config validate` names the file in use, and where in it, as it is written.
        let validated = ControlCommand.run(["config", "validate", "--config", config.folder.path])
        #expect(validated.exitCode == 1)
        #expect(validated.output.contains("invalid\tsaved-filters.json, at savedFilters[0].filter.sets[0].conditions[0].field"), "\(validated.output)")
        #expect(!validated.output.contains("lists.json"))

        // Fixed, it is moved at the next start.
        try config.write(Self.earlierFile, to: "saved-filters.json")
        try config.store.prepare(author: .app)
        #expect(config.store.listsFileMove == .moved(lists: 2, renamedIDs: [:], earlierFileKept: false))
        #expect(!config.exists("saved-filters.json"))
    }

    @Test func anEarlierFileThatIsNotJSONIsLeftAsItIs() throws {
        let config = try Self.earlierFolder("{ not json")
        let snapshot = try config.store.prepare(author: .app)
        guard case .earlierFileHasProblem = config.store.listsFileMove else {
            Issue.record("\(config.store.listsFileMove)")
            return
        }
        #expect(try config.read("saved-filters.json") == "{ not json")
        #expect(!config.exists("lists.json"))
        #expect(snapshot.problems.contains { $0.file == "saved-filters.json" && $0.refusesFile })
    }

    // MARK: A move that fails part way

    @Test func aMoveThatFailsLeavesTheEarlierFileInUseAndIsTriedAgain() throws {
        let config = try Self.earlierFolder()
        // A folder no new file can be made in: lists.json cannot be written.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: config.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: config.folder.path) }
        let snapshot = try config.store.prepare(author: .app)

        guard case .failed = config.store.listsFileMove else {
            Issue.record("expected the move to fail, not \(config.store.listsFileMove)")
            return
        }
        #expect(config.store.listsFileMove.report?.contains("saved-filters.json is still used") == true)
        #expect(try config.read("saved-filters.json") == Self.earlierFile)
        #expect(!config.exists("lists.json"))
        #expect(snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: config.folder.path).filter { $0.contains(".moving-") }
        #expect(leftovers.isEmpty)

        // The next start tries again.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: config.folder.path)
        try config.store.prepare(author: .app)
        #expect(config.store.listsFileMove == .moved(lists: 2, renamedIDs: [:], earlierFileKept: false))
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
    }

    @Test func withoutHistoryTheEarlierFileIsKeptBesideTheNewOne() throws {
        let config = try Self.earlierFolder(gitPath: "/nonexistent/git")
        try config.store.prepare(author: .app)
        #expect(config.store.listsFileMove == .moved(lists: 2, renamedIDs: [:], earlierFileKept: true))
        #expect(try config.read("saved-filters.json") == Self.earlierFile, "History cannot hold it, so it is not removed")
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
        // From then on it is the case of both files.
        try config.store.prepare(author: .app)
        #expect(config.store.listsFileMove == .bothExist)
        #expect(config.store.snapshot.problems.contains { $0.file == "saved-filters.json" && !$0.refusesFile })
    }

    // MARK: Restoring a version from before the move

    @Test func restoringTheWholeFolderFromBeforeTheMoveBringsTheListsBackAsListsJSON() throws {
        let config = try Self.earlierFolder()
        let beforeMove = try #require(try config.versions().first)
        try config.store.prepare(author: .app)
        try config.store.removeSavedFilter(id: "ada-and-sam", author: .commandLine)
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["starred-blocked"])

        let restored = try #require(try config.store.restore(beforeMove.shortID, author: .commandLine))
        #expect(restored.summary == "Restored the configuration to version \(beforeMove.shortID), with its saved-filters.json moved to lists.json")
        #expect(!config.exists("saved-filters.json"))
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
        #expect(config.store.snapshot.problems.isEmpty, "\(config.store.snapshot.problems)")
        var expected = try Self.object(Self.earlierFile) as! [String: Any]
        expected["lists"] = expected.removeValue(forKey: "savedFilters")
        expected["$schema"] = "https://github.com/lubelski/pr-inspector/schemas/lists.schema.json"
        #expect(try Self.object(config.read("lists.json")) == NSDictionary(dictionary: expected))
    }

    @Test func restoringTheListsAloneFromBeforeTheMoveTakesTheEarlierFile() throws {
        for name in ["lists.json", "saved-filters.json"] {
            let config = try Self.earlierFolder()
            let beforeMove = try #require(try config.versions().first)
            try config.store.prepare(author: .app)
            try config.store.removeSavedFilter(id: "ada-and-sam", author: .commandLine)

            let restored = try #require(try config.store.restore(beforeMove.shortID, file: name, author: .commandLine))
            #expect(restored.summary == "Restored lists.json to version \(beforeMove.shortID), from its saved-filters.json", "\(name)")
            #expect(Set(restored.files) == ["lists.json"], "\(name)")
            #expect(!config.exists("saved-filters.json"), "\(name)")
            #expect(config.store.snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"], "\(name)")
        }
    }

    @Test func restoringTheEarlierNameFromAfterTheMoveRestoresListsJSON() throws {
        let config = try Self.earlierFolder()
        try config.store.prepare(author: .app)
        let afterMove = try #require(try config.versions().first)
        try config.store.removeSavedFilter(id: "ada-and-sam", author: .commandLine)
        try config.store.restore(afterMove.shortID, file: "saved-filters.json", author: .commandLine)
        #expect(!config.exists("saved-filters.json"))
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["ada-and-sam", "starred-blocked"])
    }

    // MARK: Who moves it

    @Test func aCommandThatOnlyReadsNeverMovesIt() throws {
        let config = try Self.earlierFolder()
        let before = try config.versions().count
        for arguments in [["configuration-guide"], ["config", "path"], ["config", "validate"], ["config", "show"],
                          ["config", "history"], ["lists", "list"], ["lists", "show", "ada-and-sam"], ["shorthands", "list"],
                          ["config", "--help"], ["lists", "--help"]] {
            let result = ControlCommand.run(arguments + ["--config", config.folder.path])
            #expect(result.exitCode == 0, "\(arguments): \(result.errorOutput)")
            #expect(try config.read("saved-filters.json") == Self.earlierFile, "\(arguments)")
            #expect(!config.exists("lists.json"), "\(arguments)")
        }
        #expect(ControlCommand.run(["lists", "list", "--config", config.folder.path]).output.contains("ada-and-sam\t"),
                "the earlier file is read where it is")
        #expect(try config.versions().count == before, "looking records nothing")
    }

    @Test func theToolMovesItBeforeItsFirstChange() throws {
        let config = try Self.earlierFolder()
        let result = ControlCommand.run(["lists", "move", "starred-blocked", "1", "--config", config.folder.path])
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(!config.exists("saved-filters.json") && config.exists("lists.json"))
        let versions = try config.versions()
        #expect(versions[0].summary == "Moved the list Starred and blocked to position 1")
        #expect(versions[1].summary.hasPrefix("Moved saved-filters.json to lists.json"))
        #expect(versions[1].author == ChangeAuthor.commandLine.rawValue)
        #expect(config.store.reload().savedFilters.map(\.id) == ["starred-blocked", "ada-and-sam"])
    }

    @Test func theMCPServerMovesItOnlyWithAChange() throws {
        let config = try Self.earlierFolder()
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        _ = server.call("lists_list", [:])
        _ = server.call("configuration_validate", [:])
        #expect(config.exists("saved-filters.json") && !config.exists("lists.json"))
        guard case .success = server.call("list_remove", ["id": "ada-and-sam"]) else {
            Issue.record("list_remove failed")
            return
        }
        #expect(!config.exists("saved-filters.json") && config.exists("lists.json"))
        #expect(try config.versions()[1].author == ChangeAuthor.mcp.rawValue)
        #expect(config.store.reload().savedFilters.map(\.id) == ["starred-blocked"])
    }
}
