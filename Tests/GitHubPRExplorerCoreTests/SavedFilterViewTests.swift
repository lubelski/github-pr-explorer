import Foundation
import Testing
@testable import github_pr_explorer_ctl
@testable import GitHubPRExplorerCore

/// A saved filter's view, `starredOnTop` and `groupOrder` beside `groupBy`, and Everything's
/// view under `everything`: the file, the store, `ctl filters` and MCP. Always in a temporary
/// folder.
@Suite struct SavedFilterViewTests {
    let config = TemporaryConfiguration()

    // MARK: The file

    /// A file written before these keys existed reads unchanged and writes back the same bytes.
    @Test func anOldFileReadsAndWritesTheSame() throws {
        let old = try SavedFilterFile.defaults.encoded()
        let text = String(decoding: old, as: UTF8.self)
        #expect(!text.contains("starredOnTop") && !text.contains("groupOrder") && !text.contains("everything\""))
        let file = try SavedFilterFile.decode(old)
        #expect(file.everything == .standard)
        #expect(file.savedFilters.allSatisfy { !$0.starredOnTop && $0.groupOrder.isEmpty })
        #expect(try file.encoded() == old)
        let minimal = #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}}]}"#
        #expect(try SavedFilterFile.decode(Data(minimal.utf8)).filters.first == .everything)
    }

    @Test func theNewKeysReadAndWrite() throws {
        let text = #"""
            {"formatVersion": 1,
             "everything": {"groupBy": ["organization", "repository"], "starredOnTop": true, "groupOrder": {"organization": ["globex", "acme"]}},
             "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "starredOnTop": true,
                               "groupOrder": {"repository": ["acme/web", "acme/api"]}}]}
            """#
        let file = try SavedFilterFile.decode(Data(text.utf8))
        #expect(file.everything == SavedFilterView(groupBy: ["organization", "repository"], starredOnTop: true,
                                                   groupOrder: ["organization": ["globex", "acme"]]))
        #expect(file.savedFilters[0].starredOnTop && file.savedFilters[0].groupOrder == ["repository": ["acme/web", "acme/api"]])
        let everything = try #require(file.filters.first)
        #expect(everything.isEverything && everything.name == "Everything" && everything.filter == .everything)
        #expect(everything.starredOnTop && everything.groupBy == ["organization", "repository"])
        #expect(try SavedFilterFile.decode(try file.encoded()) == file)

        let validator = MiniSchemaValidator(root: try SchemaTests.schema("saved-filters.schema.json"))
        #expect(validator.validate(try SchemaTests.json(Data(text.utf8))).isEmpty)
    }

    static let badFiles = [
        #"{"formatVersion": 1, "savedFilters": [], "everything": {"name": "All"}}"#,
        #"{"formatVersion": 1, "savedFilters": [], "everything": {"groupBy": ["a", "b", "c"]}}"#,
        #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "starredOnTop": "yes"}]}"#,
        #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupOrder": {"repository": "acme/api"}}]}"#,
        #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupOrder": {"repository": [""]}}]}"#,
    ]

    @Test func badViewsFailTheAppAndTheSchema() throws {
        let validator = MiniSchemaValidator(root: try SchemaTests.schema("saved-filters.schema.json"))
        for text in Self.badFiles {
            #expect(throws: LayoutFileError.self, "the app accepted \(text)") { try SavedFilterFile.decode(Data(text.utf8)) }
            #expect(!validator.validate(try SchemaTests.json(Data(text.utf8))).isEmpty, "the schema accepted \(text)")
        }
        // A kind not written as a grouping is, such as "Repository": the schema says so with
        // propertyNames, which the test's validator does not read, and the app refuses it.
        let capital = #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupOrder": {"Repository": ["acme/api"]}}]}"#
        #expect(throws: LayoutFileError.self) { try SavedFilterFile.decode(Data(capital.utf8)) }
        // The same repository twice, ignoring case: the app refuses it.
        let twice = #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupOrder": {"repository": ["acme/api", "ACME/api"]}}]}"#
        #expect(throws: LayoutFileError.self) { try SavedFilterFile.decode(Data(twice.utf8)) }
    }

    @Test func theSchemaDescribesTheView() throws {
        let schema = try SchemaTests.schema("saved-filters.schema.json")
        let definitions = try #require(schema["$defs"] as? [String: [String: Any]])
        let view = try #require(definitions["view"]?["properties"] as? [String: Any])
        #expect(Set(view.keys) == Set(SavedFilterView.shape.keys))
    }

    // MARK: The store

    @Test func startingWritesNothing() throws {
        let store = config.store
        try store.prepare(author: .app)
        let before = try config.read("saved-filters.json")
        try store.prepare(author: .app)
        #expect(try config.read("saved-filters.json") == before)
        #expect(try config.versions().count == 1)
    }

    @Test func everythingsViewCanChangeAndNothingElse() throws {
        let store = config.store
        try store.changeSavedFilter(id: "everything", author: .mainWindow) {
            $0.starredOnTop = true
            $0.groupBy = ["organization", "repository"]
        }
        #expect(store.snapshot.filters.first?.starredOnTop == true)
        #expect(store.snapshot.everythingView.groupBy == ["organization", "repository"])
        #expect(try config.read("saved-filters.json").contains(#""everything" : {"#))
        let versions = try config.versions()
        #expect(versions[0].author == "main window")
        #expect(versions[0].summary == "Saved filter Everything: grouped it by organization, then repository, put starred things on top")

        for change in [{ (filter: inout SavedFilter) in filter.name = "All" },
                       { $0.filter = SavedFilter.mine.filter },
                       { $0.showsAsTab = false },
                       { $0.id = "all" }] {
            #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "everything", author: .mainWindow, change) }
        }
        #expect(throws: ConfigurationError.self) { try store.removeSavedFilter(id: "everything", author: .mainWindow) }
        #expect(throws: ConfigurationError.self) { try store.moveSavedFilter(id: "everything", to: 1, author: .mainWindow) }

        // Back to the standard view: the key leaves the file.
        try store.changeSavedFilter(id: "everything", author: .mainWindow) { $0.view = .standard }
        #expect(try !config.read("saved-filters.json").contains("everything"))
        // Other changes keep Everything's view.
        try store.changeSavedFilter(id: "everything", author: .mainWindow) { $0.starredOnTop = true }
        try store.moveSavedFilter(id: "mine", to: 1, author: .commandLine)
        #expect(store.snapshot.everythingView.starredOnTop)
    }

    @Test func aDraggedOrderIsOneVersion() throws {
        let store = config.store
        try store.prepare(author: .app)
        let count = try config.versions().count
        try store.setGroupOrder(["acme/web", "acme/api"], for: "repository", inFilter: "mine", author: .mainWindow)
        #expect(store.snapshot.filter(id: "mine")?.groupOrder == ["repository": ["acme/web", "acme/api"]])
        let versions = try config.versions()
        #expect(versions.count == count + 1)
        #expect(versions[0].summary == "Saved filter Mine: ordered its repositories: acme/web, acme/api")
        try store.setGroupOrder(["globex"], for: "organization", inFilter: "everything", author: .mainWindow)
        #expect(store.snapshot.everythingView.groupOrder == ["organization": ["globex"]])
        try store.setGroupOrder([], for: "repository", inFilter: "mine", author: .mainWindow)
        #expect(store.snapshot.filter(id: "mine")?.groupOrder.isEmpty == true)
        #expect(try config.versions()[0].summary == "Saved filter Mine: dropped its order of repositories")
    }

    // MARK: ctl

    func run(_ arguments: String...) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func theCommandLineReadsAndChangesBoth() throws {
        var result = run("filters", "change", "everything", "--starred-on-top", "true", "--group-order", "repository=acme/web,acme/api")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(store.everythingView == SavedFilterView(starredOnTop: true, groupOrder: ["repository": ["acme/web", "acme/api"]]))
        #expect(try config.versions()[0].author == "ctl")

        result = run("filters", "show", "everything")
        #expect(result.output.contains("Starred on top."))
        #expect(result.output.contains("Order of repository: acme/web, acme/api."))
        result = run("filters", "show", "everything", "--json")
        let report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(result.output.utf8))
        #expect(report.starredOnTop && report.groupOrder == ["repository": ["acme/web", "acme/api"]])

        result = run("filters", "change", "mine", "--group-order", "organization=globex")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        result = run("filters", "change", "mine", "--group-order", "organization=")
        #expect(config.store.reload().filter(id: "mine")?.groupOrder.isEmpty == true)

        #expect(run("filters", "change", "mine", "--starred-on-top", "maybe").exitCode == 2)
        #expect(run("filters", "change", "mine", "--group-order", "acme/web").exitCode == 2)
        #expect(run("filters", "change", "everything", "--name", "All").exitCode != 0)

        result = run("filters", "add", "starred", "--name", "Starred", "--filter", #"{"sets": []}"#, "--starred-on-top", "true")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(config.store.reload().filter(id: "starred")?.starredOnTop == true)
    }

    var store: ConfigurationSnapshot { config.store.reload() }

    // MARK: MCP

    @Test func mcpReadsAndChangesBoth() throws {
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        func call(_ tool: String, _ arguments: [String: Any]) throws -> (text: String, isError: Bool) {
            let request: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
            let line = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
            let reply = try #require(server.handle(line))
            let response = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
            let result = try #require(response["result"] as? [String: Any])
            let content = try #require(result["content"] as? [[String: Any]])
            return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
        }
        var answer = try call("saved_filter_change", ["id": "everything", "starredOnTop": true,
                                                      "groupOrder": ["organization": ["globex", "acme"]]])
        #expect(!answer.isError, "\(answer.text)")
        let report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(answer.text.utf8))
        #expect(report.builtIn && report.starredOnTop && report.groupOrder == ["organization": ["globex", "acme"]])
        #expect(try config.versions()[0].author == "MCP")

        answer = try call("saved_filter_change", ["id": "everything", "groupOrder": ["organization": [String]()]])
        #expect(!answer.isError, "\(answer.text)")
        #expect(store.everythingView == SavedFilterView(starredOnTop: true))

        answer = try call("saved_filter_change", ["id": "everything", "name": "All"])
        #expect(answer.isError)
        answer = try call("saved_filter_change", ["id": "mine", "groupOrder": ["repository": "acme/api"]])
        #expect(answer.isError)
        answer = try call("saved_filter_add", ["id": "web-first", "name": "Web first", "filter": ["sets": [Any]()],
                                               "starredOnTop": true, "groupOrder": ["repository": ["acme/web"]]])
        #expect(!answer.isError, "\(answer.text)")
        #expect(store.filter(id: "web-first")?.groupOrder == ["repository": ["acme/web"]])
    }
}
