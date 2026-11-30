import Foundation
import Testing
@testable import github_pr_explorer_ctl
@testable import GitHubPRExplorerCore

/// Stars: the file, its schema, the store, the filter field, `ctl stars` and the MCP tools.
/// The row menus' Star and Unstar are in `ListRowMenuTests`.
@Suite struct StarsTests {
    let world = MockWorld.standard

    // MARK: The file

    static let badFiles = [
        #"{"stars": []}"#,
        #"{"formatVersion": 2, "stars": []}"#,
        #"{"formatVersion": 1}"#,
        #"{"formatVersion": 1, "stars": [{"kind": "label", "for": "bug"}]}"#,
        #"{"formatVersion": 1, "stars": [{"kind": "repository"}]}"#,
        #"{"formatVersion": 1, "stars": [{"kind": "repository", "for": "acme/api", "colour": "gold"}]}"#,
        #"{"formatVersion": 1, "stars": [{"kind": "savedFilter", "for": "Not An Id"}]}"#,
        #"{"formatVersion": 1, "stars": [], "favorites": []}"#,
    ]

    @Test func aValidFileReadsInOrder() throws {
        let text = #"{"$schema": "../schemas/stars.schema.json", "formatVersion": 1, "stars": [{"kind": "savedFilter", "for": "everything"}, {"kind": "repository", "for": "acme/web"}, {"kind": "repository", "for": "globex/billing"}]}"#
        let file = try StarsFile.decode(Data(text.utf8))
        #expect(file.stars == [.savedFilter("everything"), .repository("acme/web"), .repository("globex/billing")])
        let stars = file.lookup
        #expect(stars.isStarred(repository: "ACME/Web"), "matched ignoring case, as GitHub does")
        #expect(!stars.isStarred(repository: "acme/api"))
        #expect(stars.isStarred(savedFilter: "everything"))
        #expect(stars.position(of: .repository, "globex/billing") == 3)
        #expect(try StarsFile.decode(file.encoded()) == file)
    }

    @Test func invalidFilesSayWhereAndWhat() throws {
        for text in Self.badFiles {
            #expect(throws: LayoutFileError.self, "the app accepted \(text)") { try StarsFile.decode(Data(text.utf8)) }
        }
        do {
            _ = try StarsFile.decode(Data(#"{"formatVersion": 1, "stars": [{"kind": "label", "for": "bug"}]}"#.utf8))
            Issue.record("an unknown kind was accepted")
        } catch {
            #expect(error.path == "stars[0].kind")
            #expect(error.problem.contains("\"repository\", \"savedFilter\""))
        }
        // The same thing twice, ignoring case: the app refuses it. The schema cannot say so.
        let twice = #"{"formatVersion": 1, "stars": [{"kind": "repository", "for": "acme/api"}, {"kind": "repository", "for": "Acme/API"}]}"#
        do {
            _ = try StarsFile.decode(Data(twice.utf8))
            Issue.record("a repository starred twice was accepted")
        } catch {
            #expect(error.path == "stars[1].for")
        }
        // A saved filter's id where a repository belongs.
        let login = #"{"formatVersion": 1, "stars": [{"kind": "repository", "for": "acme"}]}"#
        #expect(throws: LayoutFileError.self) { try StarsFile.decode(Data(login.utf8)) }
    }

    @Test func schemaMatchesTheTypeAndRefusesWhatTheAppRefuses() throws {
        let schema = try SchemaTests.schema("stars.schema.json")
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(Set(properties.keys) == Set(StarsFile.keys + ["$schema"]))
        let entry = try #require((schema["$defs"] as? [String: [String: Any]])?["star"]?["properties"] as? [String: [String: Any]])
        #expect(Set(entry.keys) == Set(StarsFile.entryKeys))
        #expect(entry["kind"]?["enum"] as? [String] == StarKind.allCases.map(\.rawValue))
        guard case .object(let top) = StarsFile.shape, case .array(.object(let item)) = top["stars"] else {
            Issue.record("unexpected shape"); return
        }
        #expect(Set(top.keys) == Set(StarsFile.keys))
        #expect(Set(item.keys) == Set(StarsFile.entryKeys))
        for (name, property) in properties.merging(entry, uniquingKeysWith: { a, _ in a }) {
            #expect((property["description"] as? String)?.isEmpty == false, "\(name) has no description")
        }
        let validator = MiniSchemaValidator(root: schema)
        for text in Self.badFiles {
            #expect(!validator.validate(try SchemaTests.json(Data(text.utf8))).isEmpty, "the schema accepted \(text)")
        }
        let good = StarsFile(stars: [.repository("acme/api"), .savedFilter("needs-my-review"), .savedFilter("everything")])
        #expect(validator.validate(try SchemaTests.json(good.encoded())).isEmpty)
    }

    // MARK: The store

    @Test func aMissingFileMeansNoStarsAndNoFileIsWrittenUntilTheFirst() throws {
        let config = TemporaryConfiguration()
        let store = config.store
        try store.prepare(author: .app)
        #expect(store.snapshot.stars.isEmpty)
        #expect(!config.exists("stars.json"), "no file until the first star")
        #expect(store.problems.isEmpty)
    }

    @Test func theStoreStarsMovesAndUnstarsInOrderAndKeepsHistory() throws {
        let config = TemporaryConfiguration()
        let store = config.store
        #expect(try store.addStar(.repository, "acme/api", author: .mainWindow) == "Starred acme/api")
        try store.addStar(.savedFilter, "everything", author: .settingsWindow)
        try store.addStar(.repository, " globex/billing ", author: .commandLine)
        #expect(store.snapshot.stars.entries == [.repository("acme/api"), .savedFilter("everything"), .repository("globex/billing")])
        // Starring again changes nothing and records nothing.
        let before = try store.versions().count
        #expect(try store.addStar(.repository, "ACME/api", author: .mainWindow) == "acme/api is already starred")
        #expect(try store.versions().count == before)
        // At a position.
        try store.addStar(.repository, "acme/web", at: 1, author: .mcp)
        #expect(store.snapshot.stars.entries.first == .repository("acme/web"))
        // Moving is one write and one version.
        #expect(try store.moveStar(.repository, "globex/billing", to: 1, author: .mainWindow)
                == "Moved the star on globex/billing to position 1")
        #expect(store.snapshot.stars.entries.map(\.target) == ["globex/billing", "acme/web", "acme/api", "everything"])
        #expect(try store.versions().count == before + 2)
        try store.removeStar(.repository, "acme/web", author: .mainWindow)
        #expect(store.snapshot.stars.entries.map(\.target) == ["globex/billing", "acme/api", "everything"])
        // setStarred is a toggle that does nothing when there is nothing to do.
        #expect(try store.setStarred(.repository, "acme/docs", false, author: .mainWindow) == "acme/docs is not starred")
        try store.setStarred(.repository, "acme/api", false, author: .mainWindow)
        #expect(!store.snapshot.stars.isStarred(repository: "acme/api"))

        let versions = try store.versions()
        #expect(versions.prefix(3).map(\.summary) == ["Unstarred acme/api", "Unstarred acme/web",
                                                       "Moved the star on globex/billing to position 1"])
        #expect(versions[0].author == "main window")
        #expect(versions[0].files == ["stars.json"])

        // Mistakes are refused and change nothing.
        #expect(throws: ConfigurationError.self) { try store.addStar(.repository, "acme", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.addStar(.savedFilter, "no-such-filter", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.removeStar(.repository, "acme/web", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.moveStar(.repository, "globex/billing", to: 9, author: .commandLine) }
    }

    @Test func aBrokenFileKeepsTheLastGoodOneAndIsNotOverwritten() throws {
        let config = TemporaryConfiguration()
        let store = config.store
        try store.addStar(.repository, "acme/api", author: .mainWindow)
        try config.write(#"{"formatVersion": 1, "stars": [{"kind": "repo", "for": "acme/api"}]}"#, to: "stars.json")
        store.reload(committingAs: .editedOnDisk)
        let problem = try #require(store.problems.first { $0.file == "stars.json" })
        #expect(problem.lastGoodInUse)
        #expect(store.snapshot.stars.isStarred(repository: "acme/api"))
        #expect(throws: ConfigurationError.self) { try store.addStar(.repository, "acme/web", author: .mainWindow) }
    }

    @Test func aStarOnASavedFilterOutlivesItAndFollowsANewID() throws {
        let config = TemporaryConfiguration()
        let store = config.store
        try store.addStar(.savedFilter, "mine", author: .settingsWindow)
        // A new id: the star follows, in the same version.
        let versions = try store.versions().count
        try store.changeSavedFilter(id: "mine", author: .commandLine) { $0.id = "my-pull-requests" }
        #expect(store.snapshot.stars.entries == [.savedFilter("my-pull-requests")])
        #expect(try store.versions().count == versions + 1)
        #expect(Set(try store.versions()[0].files) == ["saved-filters.json", "stars.json"])
        // Deleted: the star stays, and is not a problem, so restoring the filter brings it back.
        try store.removeSavedFilter(id: "my-pull-requests", author: .commandLine)
        #expect(store.snapshot.stars.isStarred(savedFilter: "my-pull-requests"))
        #expect(store.problems.isEmpty, "\(store.problems)")
    }

    // MARK: The filter field

    @Test func theFilterTestsWhetherTheRepositoryIsStarred() throws {
        let stars = Stars([.repository("acme/api"), .repository("globex/billing"), .savedFilter("mine")])
        let context = FilterContext(viewer: world.viewer, stars: stars, now: world.now)
        let open = world.pullRequests.filter { $0.state == .open }
        let starred = PullRequestFilter([FilterCondition(field: .repositoryStarred, values: ["true"])])
        let matches = starred.pullRequests(in: open, context: context)
        #expect(!matches.isEmpty)
        #expect(Set(matches.map(\.repository.fullName)) == ["acme/api", "globex/billing"])
        let notStarred = PullRequestFilter([FilterCondition(field: .repositoryStarred, .isNot, values: ["true"])])
        #expect(notStarred.pullRequests(in: open, context: context).count == open.count - matches.count)
        // With no stars, nothing is in a starred repository.
        #expect(starred.pullRequests(in: open, context: FilterContext(viewer: world.viewer, now: world.now)).isEmpty)

        #expect(starred.summary == "In a starred repository.")
        #expect(notStarred.summary == "Not in a starred repository.")
        #expect(PullRequestFilter([FilterCondition(field: .repositoryStarred, values: ["false"]),
                                   FilterCondition(field: .status, values: ["blocked"])]).summary
                == "Not in a starred repository and blocked.")
        #expect(FilterValues.fixed(for: .repositoryStarred) == ["true", "false"])
        #expect(FilterValueNames().title("true", field: .repositoryStarred) == "Yes")
        // A file, ctl and MCP read it through the same checks.
        let json = #"{"sets": [{"conditions": [{"field": "repositoryStarred", "values": ["true"]}]}]}"#
        #expect(try PullRequestFilter.decode(Data(json.utf8)) == starred)
        #expect(throws: LayoutFileError.self) {
            try PullRequestFilter.decode(Data(#"{"sets": [{"conditions": [{"field": "repositoryStarred", "values": ["yes"]}]}]}"#.utf8))
        }
        // The value picker counts open pull requests for each value.
        let choices = FilterValueChoices(field: .repositoryStarred, pullRequests: world.pullRequests, context: context, names: FilterValueNames())
        #expect(choices.choices.map(\.value) == ["true", "false"])
        #expect(choices.choices.map(\.count) == [matches.count, open.count - matches.count])
    }

    // MARK: ctl

    @Test func ctlListsAddsMovesAndRemoves() throws {
        let config = TemporaryConfiguration()
        func run(_ arguments: String...) -> ControlCommandResult {
            ControlCommand.run(arguments + ["--config", config.folder.path])
        }
        #expect(run("stars", "list").output == "No stars.\n")
        #expect(run("stars", "add", "repository", "acme/api").output == "Starred acme/api.\n")
        #expect(run("stars", "add", "savedFilter", "needs-my-review").exitCode == 0)
        #expect(run("stars", "add", "repository", "acme/web", "--position", "1").exitCode == 0)
        #expect(run("stars", "list").output == """
            1\trepository\tacme/web
            2\trepository\tacme/api
            3\tsavedFilter\tneeds-my-review

            """)
        #expect(run("stars", "move", "savedFilter", "needs-my-review", "1").output == "Moved the star on the saved filter needs-my-review to position 1.\n")
        var result = run("stars", "list", "--json")
        let report = try JSONDecoder().decode(ControlCommand.StarsReport.self, from: Data(result.output.utf8))
        #expect(report.stars.map(\.for) == ["needs-my-review", "acme/web", "acme/api"])
        #expect(report.stars[0].name == "Needs my review")
        #expect(report.stars[1].watched == false)

        // A star on a saved filter that is gone is noted, not a problem.
        #expect(run("filters", "remove", "needs-my-review").exitCode == 0)
        #expect(run("stars", "list").output.hasPrefix("1\tsavedFilter\tneeds-my-review\tno saved filter has this id\n"))
        result = run("config", "validate")
        #expect(result.exitCode == 0)
        #expect(result.output.contains("ok\tstars.json\n"))
        #expect(run("config", "show").output.contains("Stars (stars.json), in order\n  1\tsavedFilter\tneeds-my-review"))
        #expect(run("config", "show", "--json").output.contains("\"stars\" : {"))

        // A filter on starred repositories, from the command line.
        result = run("filters", "evaluate", "--filter", #"{"sets": [{"conditions": [{"field": "repositoryStarred", "values": ["true"]}]}]}"#)
        #expect(result.exitCode == 0)
        let lines = result.output.split(separator: "\n").dropFirst(2)
        #expect(!lines.isEmpty)
        #expect(lines.allSatisfy { $0.hasPrefix("acme/web#") || $0.hasPrefix("acme/api#") || $0.hasPrefix("…") })

        #expect(run("stars", "remove", "repository", "acme/web").output == "Unstarred acme/web.\n")
        #expect(run("stars", "remove", "repository", "acme/web").exitCode == 1)
        #expect(run("stars", "add", "label", "bug").exitCode == 2)
        #expect(run("stars", "move", "repository", "acme/api").exitCode == 2)
        #expect(run("stars").exitCode == 2)
        #expect(try config.versions().first?.author == "ctl")
    }

    @Test func mcpToolsDoWhatCtlDoes() throws {
        let config = TemporaryConfiguration()
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        func call(_ tool: String, _ arguments: [String: Any] = [:]) throws -> (text: String, isError: Bool) {
            let message: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
            let line = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
            let reply = try #require(server.handle(line))
            let response = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
            let result = try #require(response["result"] as? [String: Any])
            let content = try #require(result["content"] as? [[String: Any]])
            return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
        }
        #expect(try call("star_add", ["kind": "repository", "for": "acme/api"]).text == "Starred acme/api.")
        #expect(try !call("star_add", ["kind": "savedFilter", "for": "everything", "position": 1]).isError)
        let moved = try call("star_move", ["kind": "repository", "for": "acme/api", "position": 1])
        #expect(moved.text.hasSuffix("The order is now: repository acme/api, savedFilter everything."))
        let listed = try call("stars_list")
        let report = try JSONDecoder().decode(ControlCommand.StarsReport.self, from: Data(listed.text.utf8))
        #expect(report.stars.map(\.for) == ["acme/api", "everything"])
        #expect(try call("star_remove", ["kind": "savedFilter", "for": "everything"]).text == "Unstarred the saved filter everything.")
        #expect(try call("star_remove", ["kind": "savedFilter", "for": "everything"]).isError)
        #expect(try call("star_add", ["kind": "folder", "for": "x"]).isError)
        #expect(try config.versions().first?.author == "MCP")
        // filter_evaluate reads the stars too.
        let evaluated = try call("filter_evaluate", ["filter": ["sets": [["conditions": [["field": "repositoryStarred", "values": ["true"]]]]]]])
        let evaluation = try JSONDecoder().decode(ControlCommand.FilterEvaluationReport.self, from: Data(evaluated.text.utf8))
        #expect(evaluation.counts.matching > 0)
        #expect(evaluation.matches.allSatisfy { $0.reference.hasPrefix("acme/api#") })
    }
}
