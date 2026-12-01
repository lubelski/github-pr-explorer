import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// Columns a list turns off (Figma row F.6, cell B): the header's menu, the choice as part of
/// the list's arrangement, in `lists.json` beside the sort and grouping, as a trial until saved
/// on a saved list and kept at once on Pull Requests, and from `ctl lists` and MCP.
@Suite struct ListColumnsTests {
    let offTwo: Set<PullRequestTableColumn> = [.size, .statusAndMerge]

    // MARK: The menu

    @Test func theMenuListsEveryColumnWithTheMainOneAlwaysOn() {
        let items = PullRequestTableColumn.menuItems(hidden: offTwo)
        #expect(items.map(\.column) == PullRequestTableColumn.allCases)
        #expect(items.map(\.title) == PullRequestTableColumn.allCases.map(\.title))
        #expect(items.filter { !$0.isShown }.map(\.column) == [.size, .statusAndMerge])
        #expect(items.filter { !$0.isEnabled }.map(\.column) == [.pullRequest])
        #expect(items[0].isShown && items[0].help == "The Pull Request column always shows")
        #expect(items.dropFirst().allSatisfy { $0.help == nil })
        #expect(PullRequestTableColumn.canBeTurnedOff == Array(PullRequestTableColumn.allCases.dropFirst()))
    }

    @Test func turningAColumnOnAndOff() {
        let off = ListArrangement.standard.showing(.size, false)
        #expect(off.hiddenColumns == [.size])
        #expect(!off.shows(.size) && off.shows(.opened))
        #expect(off.showing(.size, true) == .standard, "turned back on, the list is as it was")
        #expect(off.showing(.size, false) == off)
        #expect(ListArrangement.standard.showing(.pullRequest, false) == .standard, "the Pull Request column always shows")
        // Even set directly, the Pull Request column is never off.
        var arrangement = ListArrangement(hiddenColumns: [.pullRequest, .size])
        #expect(arrangement.hiddenColumns == [.size])
        arrangement.hiddenColumns.insert(.pullRequest)
        #expect(arrangement.hiddenColumns == [.size])
        // A sort from the header keeps the columns.
        #expect(off.sortedFromHeader(by: .checks).hiddenColumns == [.size])
    }

    @Test func plainWords() {
        #expect(PullRequestTableColumn.words([.opened]) == "Opened")
        #expect(PullRequestTableColumn.words([.statusAndMerge, .size]) == "Size and Status \u{00B7} Merge")
        #expect(PullRequestTableColumn.words([.reviewers, .size, .opened]) == "Size, Opened and Reviewers")
        #expect(ListArrangement.standard.words == "Sorted most recently updated first. Not grouped.", "no third sentence with every column on")
        #expect(ListArrangement(hiddenColumns: offTwo).words
                == "Sorted most recently updated first. Not grouped. Columns turned off: Size and Status \u{00B7} Merge.")
    }

    // MARK: The file

    @Test func aListSavedBeforeColumnsShowsEveryColumn() throws {
        let file = try ListsFile.decode(Data(#"{"formatVersion": 1, "lists": [{"id": "mine", "name": "Mine", "filter": {"sets": []}, "sortLevels": [{"by": "size"}]}]}"#.utf8))
        #expect(file.lists[0].arrangement.hiddenColumns.isEmpty)
        #expect(file.pullRequestsList.hiddenColumns.isEmpty)
        // Written again, it has no key for them.
        #expect(!String(decoding: try file.encoded(), as: UTF8.self).contains("hiddenColumns"))
    }

    @Test func theChoiceIsWrittenBesideTheSortAndGroupingInTheTablesOrder() throws {
        var mine = SavedFilter.mine
        mine.arrangement = ListArrangement(sortLevels: [ListSortLevel(.size)], hiddenColumns: [.checksAndLastPush, .opened])
        let file = ListsFile(lists: [mine], pullRequestsList: ListArrangement(hiddenColumns: [.reviewers]))
        let text = String(decoding: try file.encoded(), as: UTF8.self)
        #expect(text.contains(#""hiddenColumns" : ["#))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let list = try #require((object["lists"] as? [[String: Any]])?.first)
        #expect(list["hiddenColumns"] as? [String] == ["opened", "checksAndLastPush"])
        #expect((object["pullRequestsList"] as? [String: Any])?["hiddenColumns"] as? [String] == ["reviewers"])
        let read = try ListsFile.decode(Data(text.utf8))
        #expect(read == file)
        #expect(ListsFile.arrangementNotes(Data(text.utf8)).isEmpty)
    }

    @Test func aColumnTheAppDoesNotHaveOrCannotTurnOffIsLeftOutAndReported() throws {
        let text = """
            {"formatVersion": 1,
             "pullRequestsList": {"hiddenColumns": ["pullRequest", "size"]},
             "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "hiddenColumns": ["opened", "labels", "opened"]}]}
            """
        let file = try ListsFile.decode(Data(text.utf8))
        #expect(file.lists[0].arrangement.hiddenColumns == [.opened])
        #expect(file.pullRequestsList.hiddenColumns == [.size])
        let notes = ListsFile.arrangementNotes(Data(text.utf8))
        #expect(notes.map(\.path) == ["lists[0].hiddenColumns[1]", "pullRequestsList.hiddenColumns[0]"])
        #expect(notes[0].message == "\"labels\" is not a column. Columns that can be turned off: size, opened, reviewers, statusAndMerge, reviewAndComments, checksAndLastPush. It is left out until the file is fixed.")
        #expect(notes[1].message.hasPrefix("the Pull Request column cannot be turned off, so it shows."))

        // The store uses the file and shows the problems, as for a sort key it does not have.
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write(text, to: ListsFile.fileName)
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.savedFilters.map(\.id) == ["a"])
        #expect(snapshot.problems.filter { $0.file == ListsFile.fileName }.count == 2)
        #expect(snapshot.problems.allSatisfy { !$0.refusesFile })
    }

    @Test func aValueOfTheWrongTypeRefusesTheFile() {
        for text in [
            #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "hiddenColumns": "size"}]}"#,
            #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "hiddenColumns": [3]}]}"#,
            #"{"formatVersion": 1, "lists": [], "pullRequestsList": {"hiddenColumns": {"size": true}}}"#,
        ] {
            #expect(throws: ConfigurationFileError.self, "\(text)") { try ListsFile.decode(Data(text.utf8)) }
        }
    }

    // MARK: A trial until saved

    func mine() -> ListFilterState {
        ListFilterState(lists: [.everything, .needsMyReview, .mine], chosenID: SavedFilter.mine.id)
    }

    @Test func onASavedListItIsATrialThatSaveKeepsAndRevertDrops() throws {
        var state = mine()
        #expect(state.setArrangement(state.arrangement.showing(.size, false)) == nil, "nothing is written yet")
        #expect(state.arrangement.hiddenColumns == [.size])
        #expect(state.chosen.arrangement.hiddenColumns.isEmpty)
        #expect(state.mark == .edited)
        #expect(state.headerButtons(canChangeLists: true).map(\.kind) == [.revert, .save])
        // Turned back on, it is no change.
        _ = state.setArrangement(state.arrangement.showing(.size, true))
        #expect(state.mark == nil)

        _ = state.setArrangement(state.arrangement.showing(.size, false).showing(.opened, false))
        state.discardChange()
        #expect(state.arrangement.hiddenColumns.isEmpty, "Revert shows every column again")

        _ = state.setArrangement(state.arrangement.showing(.reviewers, false))
        let result = state.saveChangeToChosenList()
        let saved = try #require(result)
        #expect(saved.arrangement.hiddenColumns == [.reviewers])
        #expect(state.mark == nil)
        #expect(state.chosen.arrangement.hiddenColumns == [.reviewers])
    }

    @Test func onPullRequestsItIsKeptAtOnceAndSaveListCarriesIt() throws {
        var state = ListFilterState(lists: [.everything, .needsMyReview, .mine])
        let written = state.setArrangement(state.arrangement.showing(.size, false))
        #expect(written?.hiddenColumns == [.size])
        #expect(state.mark == nil)
        #expect(state.chosen.arrangement.hiddenColumns == [.size])

        state.apply(PullRequestFilter([FilterCondition(field: .merge, values: ["conflicts"])]))
        let result = state.saveAsNewList(named: "Conflicts")
        let made = try #require(result)
        #expect(made.arrangement.hiddenColumns == [.size], "the new list keeps the columns it showed")
    }

    // MARK: History

    @Test func aChangeIsDescribedInHistory() throws {
        let config = TemporaryConfiguration()
        try config.store.changeListArrangement(id: "mine", author: .mainWindow) { $0.hiddenColumns = [.size] }
        #expect(try config.versions().first?.summary == "List Mine: turned off the Size column")
        try config.store.changeListArrangement(id: "mine", author: .mainWindow) { $0.hiddenColumns = [.opened, .reviewers] }
        #expect(try config.versions().first?.summary == "List Mine: turned off the Opened and Reviewers columns, turned on the Size column")
        try config.store.changeListArrangement(id: SavedFilter.pullRequestsID, author: .mainWindow) { $0.hiddenColumns = [.checksAndLastPush] }
        #expect(try config.versions().first?.summary == "Pull Requests: turned off the Checks \u{00B7} Last Push column")
        #expect(config.store.reload().pullRequestsArrangement.hiddenColumns == [.checksAndLastPush])
    }
}

/// The columns from `ctl lists`, always with `--config` and a temporary folder.
@Suite struct ListColumnsCommandTests {
    let config = TemporaryConfiguration()

    func run(_ arguments: String...) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func setReadAndClear() throws {
        var result = run("lists", "change", "mine", "--hidden-columns", "statusAndMerge,size")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "List Mine: turned off the Size and Status \u{00B7} Merge columns.\n")
        #expect(config.store.reload().savedFilters.first { $0.id == "mine" }?.arrangement.hiddenColumns == [.size, .statusAndMerge])
        #expect(try config.read(ListsFile.fileName).contains("\"hiddenColumns\""))

        result = run("lists", "show", "mine")
        #expect(result.output.contains("Sorted most recently updated first. Not grouped. Columns turned off: Size and Status \u{00B7} Merge.\n"))
        result = run("lists", "list")
        #expect(result.output.contains("mine\t12\tMine\tBy me. Sorted most recently updated first. Not grouped. Columns turned off: Size and Status \u{00B7} Merge.\n"))
        result = run("lists", "show", "mine", "--json")
        let report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(result.output.utf8))
        #expect(report.hiddenColumns == ["size", "statusAndMerge"])

        result = run("lists", "change", "mine", "--hidden-columns", "none")
        #expect(result.output == "List Mine: turned on the Size and Status \u{00B7} Merge columns.\n")
        #expect(config.store.reload().savedFilters.first { $0.id == "mine" }?.arrangement.isStandard == true)
    }

    @Test func pullRequestsAndANewList() throws {
        var result = run("lists", "change", "pull-requests", "--hidden-columns", "opened")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Pull Requests: turned off the Opened column.\n")
        #expect(config.store.reload().pullRequestsArrangement.hiddenColumns == [.opened])

        result = run("lists", "add", "lean", "--name", "Lean", "--filter", #"{"sets": []}"#, "--hidden-columns", "size,opened,reviewers")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output.hasSuffix("Columns turned off: Size, Opened and Reviewers.\n"))
    }

    @Test func mistakesSayWhatIsAllowedAndChangeNothing() throws {
        var result = run("lists", "change", "mine", "--hidden-columns", "pullRequest")
        #expect(result.exitCode == 1)
        #expect(result.errorOutput.contains("The Pull Request column always shows, so it cannot be turned off. Columns that can: size, opened, reviewers, statusAndMerge, reviewAndComments, checksAndLastPush."))
        result = run("lists", "change", "mine", "--hidden-columns", "size,labels")
        #expect(result.errorOutput.contains("\"labels\" is not a column."))
        #expect(try config.versions().map(\.summary).allSatisfy { !$0.hasPrefix("List Mine") })
    }

    @Test func helpAndTheGuideNameEveryColumn() throws {
        let help = run("lists", "--help").output
        #expect(help.contains("--hidden-columns <columns>"))
        for column in PullRequestTableColumn.canBeTurnedOff { #expect(help.contains("\(column.rawValue) (\(column.title))")) }

        let guide = ConfigurationGuide.make(folder: config.folder)
        #expect(guide.columns.columns.map(\.column) == PullRequestTableColumn.allCases.map(\.rawValue))
        #expect(guide.columns.columns.filter { !$0.canBeTurnedOff }.map(\.column) == ["pullRequest"])
        let text = guide.text
        #expect(text.contains("\nColumns\n-------\nhiddenColumns is a list of the columns"))
        for column in PullRequestTableColumn.allCases { #expect(text.contains("  \(column.rawValue) (\(column.title))")) }
        #expect(text.contains("  pullRequest (Pull Request): always shows."))
        #expect(guide.tasks.contains { $0.command.contains("--hidden-columns") && $0.mcpTool == "list_change" })
    }
}

/// The columns over MCP.
@Suite struct ListColumnsMCPTests {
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
        var answer = try call("list_change", ["id": "mine", "hiddenColumns": ["reviewers", "size"]])
        #expect(!answer.isError, "\(answer.text)")
        var report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(answer.text.utf8))
        #expect(report.hiddenColumns == ["size", "reviewers"])
        #expect(report.arrangement.hasSuffix("Columns turned off: Size and Reviewers."))
        #expect(try config.versions().first?.author == "MCP")

        answer = try call("list_show", ["id": "mine"])
        report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(answer.text.utf8))
        #expect(report.hiddenColumns == ["size", "reviewers"])

        answer = try call("list_change", ["id": "pull-requests", "hiddenColumns": ["checksAndLastPush"]])
        #expect(!answer.isError, "\(answer.text)")
        answer = try call("lists_list", [:])
        let listed = try JSONDecoder().decode([ControlCommand.SavedFilterReport].self, from: Data(answer.text.utf8))
        #expect(listed[0].builtIn && listed[0].hiddenColumns == ["checksAndLastPush"])

        answer = try call("list_change", ["id": "mine", "hiddenColumns": [String]()])
        #expect(!answer.isError)
        #expect(config.store.reload().savedFilters.first { $0.id == "mine" }?.arrangement.hiddenColumns.isEmpty == true)

        answer = try call("list_change", ["id": "mine", "hiddenColumns": ["pullRequest"]])
        #expect(answer.isError && answer.text.contains("always shows"))
        answer = try call("list_change", ["id": "mine", "hiddenColumns": "size"])
        #expect(answer.isError && answer.text.contains("hiddenColumns is a list of column names"))
    }

    @Test func theToolsNameTheColumnsFromTheTypes() throws {
        let columns = try #require(MCPServer.arrangementProperties["hiddenColumns"] as? [String: Any])
        #expect((columns["items"] as? [String: Any])?["enum"] as? [String] == PullRequestTableColumn.canBeTurnedOff.map(\.rawValue))
        for name in ["list_add", "list_change"] {
            let tool = try #require(MCPServer.tools.first { $0.name == name })
            let properties = try #require(tool.inputSchema["properties"] as? [String: Any])
            #expect(properties["hiddenColumns"] != nil, "\(name)")
        }
    }
}
