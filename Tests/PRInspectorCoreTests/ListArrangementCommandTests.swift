import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// A list's description, sort and grouping from `ctl filters` and MCP, always with `--config`
/// and a temporary folder, on the mock world.
@Suite struct ListArrangementCommandTests {
    let config = TemporaryConfiguration()

    func run(_ arguments: String...) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func setShowAndClearOnASavedList() throws {
        var result = run("lists", "change", "mine", "--description", "What I opened", "--sort", "status,updated:ascending")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "List Mine: gave it a description, sorted it by Status, draft first, then Updated, oldest first.\n")

        result = run("lists", "change", "mine", "--group-by", "repository", "--group-order", "count", "--groups-start", "closed")
        #expect(result.output == "List Mine: grouped it by Repository, the most pull requests first, starting closed.\n")

        result = run("lists", "show", "mine")
        #expect(result.output.contains("Description: What I opened\n"))
        #expect(result.output.contains("Sorted by Status, draft first, then Updated, oldest first. Grouped by Repository, the most pull requests first, starting closed.\n"))

        result = run("lists", "list")
        let mine = try #require(result.output.split(separator: "\n").first { $0.hasPrefix("mine\t") })
        #expect(mine.hasSuffix("\tBy me. Sorted by Status, draft first, then Updated, oldest first. Grouped by Repository, the most pull requests first, starting closed. Description: \u{201C}What I opened\u{201D}"))
        // A list with none of them reads as before.
        #expect(result.output.contains("needs-my-review\t53\tNeeds my review\tReview requested from me.\n"))

        result = run("lists", "show", "mine", "--json")
        let report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(result.output.utf8))
        #expect(report.description == "What I opened")
        #expect(report.sortLevels == [ListSortLevel(.status), ListSortLevel(.updated, .ascending)])
        #expect(report.grouping == ListGrouping(by: .repository, order: .count, startsOpen: false))

        // Changing what it is grouped by keeps an order that fits, and the start.
        result = run("lists", "change", "mine", "--group-by", "status")
        #expect(config.store.reload().savedFilters.first { $0.id == "mine" }?.arrangement.grouping == ListGrouping(by: .status, order: .count, startsOpen: false))

        result = run("lists", "change", "mine", "--description", "", "--sort", "none", "--group-by", "none")
        #expect(result.output == "List Mine: removed its description, sorted it most recently updated first again, stopped grouping it.\n")
        let cleared = try #require(config.store.reload().savedFilters.first { $0.id == "mine" })
        #expect(cleared.description == nil && cleared.arrangement.isStandard)
        #expect(try config.versions().prefix(4).allSatisfy { $0.author == "ctl" })
    }

    @Test func addWithListOptions() throws {
        let result = run("lists", "add", "big", "--name", "Big", "--filter", #"{"sets": []}"#, "--sort", "size", "--group-by", "author",
                         "--description", "The largest changes")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Added the list Big: Every open pull request. Sorted by Size of Change, largest first. Grouped by Author, in name order, starting open.\n")
        let big = try #require(config.store.reload().savedFilters.last)
        #expect(big.description == "The largest changes")
        #expect(big.arrangement.sortLevels == [ListSortLevel(.size)])
    }

    @Test func pullRequestsTakesOnlySortAndGrouping() throws {
        var result = run("lists", "change", "pull-requests", "--sort", "created", "--group-by", "status")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Pull Requests: sorted it by Created, newest first, grouped it by Status, in the order of their values, starting open.\n")
        #expect(config.store.reload().pullRequestsArrangement.grouping.by == .status)
        #expect(try config.read(ListsFile.fileName).contains("pullRequestsList"))

        result = run("lists", "show", "pull-requests")
        #expect(result.output.contains("Only its sort, grouping and columns can change."))
        #expect(result.output.contains("Sorted by Created, newest first. Grouped by Status, in the order of their values, starting open."))

        result = run("config", "show")
        #expect(result.output.contains("  pull-requests\tPull Requests\tEvery open pull request.\n    Sorted by Created, newest first. Grouped by Status, in the order of their values, starting open.\n"))

        for refused in [["--name", "All"], ["--description", "All of them"], ["--filter", #"{"sets": []}"#]] {
            result = ControlCommand.run(["lists", "change", "pull-requests"] + refused + ["--config", config.folder.path])
            #expect(result.exitCode == 1)
            #expect(result.errorOutput.contains("only its sort, grouping and columns can change, not \(refused[0])"))
        }
        result = run("lists", "change", "pull-requests")
        #expect(result.exitCode == 2)
    }

    @Test func mistakesSayWhatIsAllowed() throws {
        var result = run("lists", "change", "mine", "--sort", "priority")
        #expect(result.exitCode == 1)
        #expect(result.errorOutput.contains("Write a key, updated, created, size, status"))
        result = run("lists", "change", "mine", "--sort", "size:sideways")
        #expect(result.errorOutput.contains("\"sideways\" is not a direction. Directions: descending, ascending."))
        result = run("lists", "change", "mine", "--sort", "size,size:ascending")
        #expect(result.errorOutput.contains("size is in the sort levels twice"))
        result = run("lists", "change", "mine", "--group-by", "label")
        #expect(result.errorOutput.contains("Groupings: none, repository, author, status, merge, review, checks."))
        result = run("lists", "change", "mine", "--group-order", "count")
        #expect(result.errorOutput.contains("The list is not grouped, so its groups have no order."))
        result = run("lists", "change", "mine", "--group-by", "repository", "--group-order", "status")
        #expect(result.errorOutput.contains("Groups by repository can be in these orders: name, count. Not natural."))
        result = run("lists", "change", "mine", "--groups-start", "ajar")
        #expect(result.errorOutput.contains("Groups start open or closed"))
        #expect(try config.versions().map(\.summary).allSatisfy { !$0.hasPrefix("List Mine") }, "mistakes change nothing")
    }

    @Test func helpListsTheKeysFromTheTypes() {
        let help = run("lists", "--help").output
        #expect(help.contains("--group-by <grouping>               \(ListGroupKey.allCases.map(\.rawValue).joined(separator: ", "))."))
        #expect(help.contains(ListArrangement.sortKeyExplanation))
        #expect(help.contains(ListArrangement.groupOrderExplanation))
        for key in ListSortKey.allCases { #expect(help.contains("\(key.rawValue) (")) }
    }

    @Test func aProblemInOneListIsShownAndTheFileIsUsed() throws {
        try config.store.prepare(author: .app)
        try config.write(#"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "sortLevels": [{"by": "priority"}, {"by": "size"}]}]}"#,
                         to: ListsFile.fileName)
        var result = run("config", "validate")
        #expect(result.exitCode == 1)
        #expect(result.output.contains("problem\tlists.json, at lists[0].sortLevels[0].by: \"priority\" is not a sort key."))
        result = run("lists", "list")
        #expect(result.output.contains("a\t218\tA\tEvery open pull request. Sorted by Size of Change, largest first. Not grouped.\n"))
        #expect(result.output.contains("problem\tlists.json, at lists[0].sortLevels[0].by"))
    }
}

/// The same over MCP.
@Suite struct ListArrangementMCPTests {
    let config = TemporaryConfiguration()

    var server: MCPServer {
        MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
    }

    func call(_ tool: String, _ arguments: [String: Any]) throws -> (text: String, isError: Bool) {
        let message: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
        let line = String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
        let text = try #require(server.handle(line))
        let response = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let result = try #require(response["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test func changeAndRead() throws {
        var answer = try call("list_change", [
            "id": "mine", "description": "What I opened",
            "sortLevels": [["by": "status"], ["by": "updated", "direction": "ascending"]],
            "groupBy": "author", "groupOrder": "count", "groupsStartOpen": false,
        ])
        #expect(!answer.isError, "\(answer.text)")
        let report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(answer.text.utf8))
        #expect(report.description == "What I opened")
        #expect(report.sortLevels == [ListSortLevel(.status), ListSortLevel(.updated, .ascending)])
        #expect(report.grouping == ListGrouping(by: .author, order: .count, startsOpen: false))
        #expect(report.arrangement == "Sorted by Status, draft first, then Updated, oldest first. Grouped by Author, the most pull requests first, starting closed.")
        #expect(try config.versions().first?.author == "MCP")

        answer = try call("list_change", ["id": "pull-requests", "groupBy": "repository"])
        #expect(!answer.isError, "\(answer.text)")
        answer = try call("lists_list", [:])
        let listed = try JSONDecoder().decode([ControlCommand.SavedFilterReport].self, from: Data(answer.text.utf8))
        #expect(listed[0].grouping.by == .repository && listed[0].builtIn)

        answer = try call("list_change", ["id": "pull-requests", "name": "All"])
        #expect(answer.isError && answer.text.contains("only its sortLevels, groupBy, groupOrder, groupsStartOpen and hiddenColumns can change"))
        answer = try call("list_change", ["id": "mine", "sortLevels": [["by": "priority"]]])
        #expect(answer.isError && answer.text.contains("Keys: updated, created, size, status, merge, review, checks."))
        answer = try call("list_change", ["id": "mine", "sortLevels": "status"])
        #expect(answer.isError)
        answer = try call("list_add", ["id": "big", "name": "Big", "filter": ["sets": []], "sortLevels": [["by": "size"]], "groupBy": "status"])
        #expect(!answer.isError, "\(answer.text)")
        #expect(config.store.reload().savedFilters.last?.arrangement.grouping.order == .natural)
    }

    @Test func theToolsListTheKeysFromTheTypes() throws {
        let properties = MCPServer.arrangementProperties
        let groupBy = try #require(properties["groupBy"] as? [String: Any])
        #expect(groupBy["enum"] as? [String] == ListGroupKey.allCases.map(\.rawValue))
        let levels = try #require(((properties["sortLevels"] as? [String: Any])?["items"] as? [String: Any])?["properties"] as? [String: Any])
        #expect((levels["by"] as? [String: Any])?["enum"] as? [String] == ListSortKey.allCases.map(\.rawValue))
        #expect((levels["direction"] as? [String: Any])?["enum"] as? [String] == ListSortDirection.allCases.map(\.rawValue))
        let change = try #require(MCPServer.tools.first { $0.name == "list_change" })
        let changeProperties = try #require(change.inputSchema["properties"] as? [String: Any])
        #expect(Set(changeProperties.keys).isSuperset(of: ["description", "sortLevels", "groupBy", "groupOrder", "groupsStartOpen"]))
    }
}
