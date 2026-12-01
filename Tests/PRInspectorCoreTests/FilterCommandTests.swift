import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// Written with "blocked", the status value from before each status named its reason, so these
/// tests also show that `ctl` and MCP still take it, meaning merge conflicts or check failed.
/// Written in the form from before the four states, as an older agent might still write it:
/// "blocked" reads as merge conflicts or a failed check.
let blockedInAPIFilter = #"{"sets": [{"conditions": [{"field": "status", "values": ["blocked"]}, {"field": "repository", "values": ["acme/api"]}]}]}"#
let blockedInAPISummary = "Merge conflicts and in acme/api. Or checks failed and in acme/api."

/// `ctl filters`, always with `--config` and a temporary folder, on the mock world.
@Suite struct FilterCommandTests {
    let config = TemporaryConfiguration()

    func run(_ arguments: String...) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func listBeforeTheFolderExists() {
        let result = run("lists", "list")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == """
            pull-requests\t218\tPull Requests\tEvery open pull request.
            needs-my-review\t53\tNeeds my review\tReview requested from me.
            mine\t12\tMine\tBy me.

            """)
        #expect(!config.store.exists, "looking never creates the folder")
    }

    @Test func addEvaluateMoveChangeRemove() throws {
        var result = run("lists", "add", "blocked-in-api", "--name", "Blocked in api", "--filter", blockedInAPIFilter)
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Added the list Blocked in api: \(blockedInAPISummary)\n")

        result = run("lists", "evaluate", "blocked-in-api", "--json")
        let report = try JSONDecoder().decode(ControlCommand.FilterEvaluationReport.self, from: Data(result.output.utf8))
        #expect(report.counts.total == 218)
        #expect(report.counts.matching == report.matches.count)
        #expect(Set(report.counts.byStatus.keys).isSubset(of: PullRequestStates.Status.allCases.map(\.rawValue)))
        #expect(report.counts.byStatus.values.reduce(0, +) == report.counts.matching)
        #expect(!report.matches.isEmpty)
        #expect(report.matches.allSatisfy { $0.reference.hasPrefix("acme/api#") && ($0.merge == "conflicts" || $0.checks.contains("failed")) })

        result = run("lists", "move", "blocked-in-api", "1")
        #expect(result.output == "The order is now: Pull Requests, Blocked in api, Needs my review, Mine.\n")

        result = run("lists", "change", "blocked-in-api", "--name", "API blocked")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "List Blocked in api: renamed it API blocked.\n")

        // Whether a list showed as a tab went with the tabs, and so did the options that set it.
        #expect(run("lists", "change", "blocked-in-api", "--tab", "true").exitCode == 2)
        #expect(run("lists", "add", "other", "--name", "Other", "--filter", blockedInAPIFilter, "--hidden").exitCode == 2)

        // The grouping options went with the list's old grouping, and came back with the new
        // one, which `ListArrangementCommandTests` covers.
        result = run("lists", "change", "blocked-in-api", "--group-by", "author")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "List API blocked: grouped it by Author, in name order, starting open.\n")

        result = run("lists", "show", "blocked-in-api", "--json")
        let shown = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(result.output.utf8))
        #expect(shown.name == "API blocked" && shown.position == 1)

        result = run("lists", "remove", "blocked-in-api")
        #expect(result.exitCode == 0)
        #expect(config.store.reload().savedFilters.map(\.id) == ["needs-my-review", "mine"])
        #expect(try config.versions().allSatisfy { $0.author == "ctl" })
    }

    @Test func evaluateAFilterNotSaved() {
        let result = run("lists", "evaluate", "--filter", blockedInAPIFilter, "--limit", "2")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        let lines = result.output.split(separator: "\n")
        #expect(lines[0] == blockedInAPISummary)
        #expect(lines[1].contains(" of 218 match, ") && lines[1].contains(" open"))
        #expect(lines.last?.hasPrefix("… and ") == true)
        #expect(!config.store.exists)
    }

    @Test func mistakesSayWhatIsWrong() {
        var result = run("lists", "add", "x", "--name", "X", "--filter", #"{"sets": [{"conditions": [{"field": "status", "values": ["purple"]}]}]}"#)
        #expect(result.exitCode == 1)
        #expect(result.errorOutput.contains("sets[0].conditions[0].values[0]: \"purple\" is not a value of status"))
        result = run("lists", "remove", "pull-requests")
        #expect(result.exitCode == 1)
        #expect(result.errorOutput.contains("Pull Requests is built in"))
        result = run("lists", "show", "nope")
        #expect(result.errorOutput == "No list has the id \"nope\". Lists: pull-requests, needs-my-review, mine.\n")
        result = run("lists", "add", "x", "--name", "X")
        #expect(result.exitCode == 2)
        result = run("lists", "list", "--bogus", "1")
        #expect(result.exitCode == 2)
    }

    @Test func validateAndShowIncludeTheFile() throws {
        try config.store.prepare(author: .app)
        try config.write(#"{"formatVersion": 1, "lists": "none"}"#, to: "lists.json")
        var result = run("config", "validate")
        #expect(result.exitCode == 1)
        #expect(result.output.contains("invalid\tlists.json"))
        result = run("config", "show")
        #expect(result.output.contains("Lists (lists.json), in the navigation list's order\n  pull-requests\tPull Requests\tEvery open"))
    }
}

/// `ctl mcp`, fed lines directly.
@Suite struct MCPServerTests {
    let config = TemporaryConfiguration()

    var server: MCPServer {
        MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
    }

    func send(_ server: MCPServer, _ object: [String: Any]) throws -> [String: Any] {
        let line = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        let response = try #require(server.handle(line))
        #expect(!response.contains("\n"), "one message per line")
        return try #require(try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
    }

    func call(_ server: MCPServer, _ tool: String, _ arguments: [String: Any] = [:], id: Int = 9) throws -> (text: String, isError: Bool) {
        let response = try send(server, ["jsonrpc": "2.0", "id": id, "method": "tools/call", "params": ["name": tool, "arguments": arguments]])
        let result = try #require(response["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test func initializeAndListTools() throws {
        let server = server
        let hello = try send(server, ["jsonrpc": "2.0", "id": 1, "method": "initialize",
                                      "params": ["protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "test", "version": "1"]]])
        let result = try #require(hello["result"] as? [String: Any])
        #expect(result["protocolVersion"] as? String == "2025-06-18")
        #expect(server.handle(#"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#) == nil)
        let list = try send(server, ["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
        let tools = try #require((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == [
            "configuration_guide", "configuration_show", "setting_set", "configuration_validate",
            "configuration_versions_list", "configuration_version_diff", "configuration_version_restore",
            "lists_list", "list_show", "filter_evaluate", "list_add",
            "list_change", "list_move", "list_remove",
            "shorthands_list", "shorthand_set", "shorthand_remove",
            "repositories_list", "repository_watch", "repository_remove",
            "size_breakdowns_list", "size_breakdown_use", "size_breakdown_clear", "size_breakdown_set", "size_breakdown_remove",
            "file_kinds_list", "file_kind_set", "file_kind_remove", "file_kinds_display_order", "file_kinds_match",
            "sync_status", "sync_check", "sync_run",
        ])
        #expect(tools.allSatisfy { ($0["inputSchema"] as? [String: Any])?["type"] as? String == "object" })
        let unknown = try send(server, ["jsonrpc": "2.0", "id": 3, "method": "resources/list"])
        #expect((unknown["error"] as? [String: Any])?["code"] as? Int == -32601)
        let garbage = try #require(server.handle("not json"))
        #expect(garbage.contains("-32700"))
    }

    @Test func theSameOperationsAsTheCommandLine() throws {
        let server = server
        let filter = try JSONSerialization.jsonObject(with: Data(blockedInAPIFilter.utf8))

        var answer = try call(server, "filter_evaluate", ["filter": filter, "limit": 1])
        #expect(!answer.isError, "\(answer.text)")
        let report = try JSONDecoder().decode(ControlCommand.FilterEvaluationReport.self, from: Data(answer.text.utf8))
        #expect(report.summary == blockedInAPISummary)
        #expect(report.matches.count == 1 && report.truncated)

        answer = try call(server, "list_add", ["id": "blocked-in-api", "name": "Blocked in api", "filter": filter,
                                                       "position": 1])
        #expect(!answer.isError, "\(answer.text)")
        let added = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(answer.text.utf8))
        #expect(added.position == 1 && added.counts?.matching == report.counts.matching)

        answer = try call(server, "list_change", ["id": "mine", "name": "My pull requests"])
        #expect(!answer.isError, "\(answer.text)")
        answer = try call(server, "list_move", ["id": "mine", "position": 1])
        #expect(try JSONDecoder().decode([String].self, from: Data(answer.text.utf8)) == ["pull-requests", "mine", "blocked-in-api", "needs-my-review"])

        answer = try call(server, "lists_list")
        let listed = try JSONDecoder().decode([ControlCommand.SavedFilterReport].self, from: Data(answer.text.utf8))
        #expect(listed.map(\.id) == ["pull-requests", "mine", "blocked-in-api", "needs-my-review"])
        #expect(listed[0].builtIn && listed[0].counts?.matching == 218)

        // The command line sees the same file.
        let fromCommandLine = ControlCommand.run(["lists", "list", "--config", config.folder.path])
        #expect(fromCommandLine.output.split(separator: "\n").map { String($0.split(separator: "\t")[0]) }
                == ["pull-requests", "mine", "blocked-in-api", "needs-my-review"])

        answer = try call(server, "list_remove", ["id": "blocked-in-api"])
        #expect(!answer.isError)
        #expect(try config.versions().first?.author == "MCP")
    }

    @Test func mistakesAreToolErrors() throws {
        let server = server
        var answer = try call(server, "list_remove", ["id": "pull-requests"])
        #expect(answer.isError && answer.text.contains("Pull Requests is built in"))
        answer = try call(server, "filter_evaluate", ["filter": ["sets": [["conditions": [["field": "colour", "values": ["red"]]]]]]])
        #expect(answer.isError && answer.text.contains("sets[0].conditions[0].field"))
        answer = try call(server, "list_show", [:])
        #expect(answer.isError)
        let missing = try send(server, ["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "warp_drive"]])
        #expect(missing["error"] != nil)
        // As with `config set`, a change prepares the folder first, so only its creation is recorded.
        #expect(try config.versions().map(\.summary) == ["Created the configuration folder"], "mistakes change nothing")
    }

    @Test func servesLinesUntilInputCloses() {
        var lines = [#"{"jsonrpc": "2.0", "id": 1, "method": "ping"}"#, #"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#]
        var written: [String] = []
        let result = ControlCommand.serveMCPIfAsked(["mcp", "--config", config.folder.path], sourceFromSettings: false,
                                                    input: { lines.isEmpty ? nil : lines.removeFirst() },
                                                    output: { written.append($0) })
        #expect(result?.exitCode == 0)
        #expect(written == [#"{"id":1,"jsonrpc":"2.0","result":{}}"#])
        #expect(ControlCommand.serveMCPIfAsked(["lists", "list"], sourceFromSettings: false, input: { nil }, output: { _ in }) == nil)
    }
}
