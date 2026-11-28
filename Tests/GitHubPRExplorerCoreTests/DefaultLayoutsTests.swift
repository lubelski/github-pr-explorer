import Foundation
import Testing
@testable import github_pr_explorer_ctl
@testable import GitHubPRExplorerCore

/// No layout is special: the layouts that ship are where a folder starts, and can be renamed,
/// changed and deleted like any other. Restore Default Layouts adds them back.
@Suite struct DefaultLayoutsTests {
    /// A folder as the app left it before the default layouts were files: no layout files and
    /// no marker, with its history.
    func olderFolder() throws -> TemporaryConfiguration {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        for name in try FileManager.default.contentsOfDirectory(atPath: config.store.layoutsURL.path) {
            try FileManager.default.removeItem(at: config.store.layoutsURL.appending(path: name))
        }
        config.store.reload(committingAs: .app, summary: "Created the configuration folder, as an older app did")
        return config
    }

    let shipped = LayoutLibrary.builtIn()

    @Test func aNewFolderStartsWithTheDefaultsAsFiles() throws {
        let config = TemporaryConfiguration()
        let snapshot = try config.store.prepare(author: .app)
        #expect(snapshot.layouts.map(\.layout) == shipped.layouts)
        #expect(snapshot.layouts.allSatisfy { $0.isWritten })
        #expect(try config.read("layouts/decision-first.json") == String(decoding: LayoutLibrary.builtInFiles()[0].data, as: UTF8.self),
                "the shipped bytes")
        // Restoring changes nothing and records nothing.
        let plan = try config.store.restoreDefaultLayouts(author: .settingsWindow)
        #expect(plan.changesNothing)
        #expect(try config.versions().count == 1)
    }

    @Test func anOlderFolderShowsTheDefaultsAndWritesNothingOnStart() throws {
        let config = try olderFolder()
        let before = try config.versions().count
        try config.store.set(key: "defaultLayout", value: "tabbed", author: .commandLine)
        let count = try config.versions().count
        #expect(count == before + 1)

        // A fresh start, as the app after an update: same layouts, same default, no version.
        let store = ConfigurationStore(folder: config.folder)
        let snapshot = try store.prepare(author: .app)
        #expect(snapshot.layouts.map(\.id) == ["decision-first", "tabbed"])
        #expect(snapshot.layouts.allSatisfy { !$0.isWritten })
        #expect(snapshot.defaultLayout.id == "tabbed")
        #expect(snapshot.problems.isEmpty)
        #expect(try config.versions().count == count)
        #expect(!config.exists("layouts/tabbed.json"))
        #expect(!config.exists(ConfigurationStore.defaultsWrittenMarker))
    }

    @Test func anOlderFolderKeepsAFileWithADefaultsID() throws {
        let config = try olderFolder()
        let ours = myLayout.replacingOccurrences(of: "\"id\": \"mine\", \"name\": \"Mine\"", with: "\"id\": \"tabbed\", \"name\": \"Our tabbed\"")
        try config.write(ours, to: "layouts/tabbed.json")
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.layouts.map(\.layout.name) == ["Decision first", "Our tabbed"])
        #expect(snapshot.entry(id: "tabbed")?.isWritten == true)
        #expect(snapshot.entry(id: "decision-first")?.isWritten == false)
    }

    @Test func renamingInAnOlderFolderWritesTheDefaultsInTheSameVersion() throws {
        let config = try olderFolder()
        let summary = try config.store.renameLayout(id: "tabbed", to: "Review", author: .settingsWindow)
        #expect(summary == "Renamed the layout Tabbed to Review")
        let latest = try #require(try config.versions().first)
        #expect(latest.summary == summary)
        #expect(Set(latest.files) == ["layouts/decision-first.json", "layouts/tabbed.json", ConfigurationStore.defaultsWrittenMarker])
        let snapshot = config.store.snapshot
        #expect(snapshot.layouts.map(\.layout.name) == ["Decision first", "Review"])
        #expect(snapshot.layouts.allSatisfy { $0.isWritten })
        #expect(snapshot.entry(id: "tabbed")?.layout.tabs == shipped.layout(id: "tabbed").tabs)
    }

    @Test func deletingADefaultInAnOlderFolderStaysDeleted() throws {
        let config = try olderFolder()
        try config.store.deleteLayout(id: "tabbed", author: .settingsWindow)
        #expect(config.store.snapshot.layouts.map(\.id) == ["decision-first"])
        #expect(config.exists("layouts/decision-first.json"))
        let fresh = ConfigurationStore(folder: config.folder).reload()
        #expect(fresh.layouts.map(\.id) == ["decision-first"], "the marker keeps it deleted")
    }

    @Test func aDefaultCanBeEditedAndDeletedLikeAnyOther() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        var edited = try #require(config.store.snapshot.entry(id: "decision-first")).layout
        edited.tabs[0].columns.removeLast()
        try config.store.saveLayout(edited, author: .settingsWindow)
        #expect(config.store.snapshot.entry(id: "decision-first")?.layout == edited)
        #expect(try config.versions().first?.summary == "Changed the layout Decision first")

        // Deleting the default layout moves the default to the first layout left, in one version.
        let summary = try config.store.deleteLayout(id: "decision-first", author: .commandLine)
        #expect(summary == "Deleted the layout Decision first; the default is now Tabbed")
        #expect(config.store.snapshot.settings.defaultLayout == "tabbed")
        #expect(Set(try #require(try config.versions().first).files) == ["layouts/decision-first.json", "settings.json"])
        #expect(config.store.snapshot.problems.isEmpty)
    }

    @Test func restoreAddsADeletedDefaultBack() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.store.deleteLayout(id: "tabbed", author: .settingsWindow)
        let plan = try config.store.restoreDefaultLayouts(author: .settingsWindow)
        #expect(plan.items.map(\.action) == [.unchanged, .added])
        #expect(plan.summary == "Restored the default layouts: added Tabbed")
        #expect(config.store.snapshot.entry(id: "tabbed")?.layout == shipped.layout(id: "tabbed"))
        #expect(try config.versions().first?.files == ["layouts/tabbed.json"])
    }

    @Test func restoreKeepsAnEditedDefaultUnderANewName() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        var edited = shipped.layout(id: "decision-first")
        edited.tabs[0].columns.removeLast()
        try config.store.saveLayout(edited, author: .settingsWindow)
        try config.store.renameLayout(id: "tabbed", to: "Our tabs", author: .settingsWindow)
        var tabbed = try #require(config.store.snapshot.entry(id: "tabbed")).layout
        tabbed.tabs.removeLast()
        try config.store.saveLayout(tabbed, author: .settingsWindow)
        let before = try config.versions().count

        let preview = config.store.defaultLayoutsRestorePlan()
        #expect(preview.newDefaultLayout == "decision-first-edited", "the default follows the edited layout")
        let plan = try config.store.restoreDefaultLayouts(author: .settingsWindow)
        #expect(plan == preview)
        #expect(plan.items.map(\.action) == [.editedKeptAs(id: "decision-first-edited", name: "Decision first, edited"),
                                             .editedKeptAs(id: "tabbed-edited", name: "Our tabs")])
        #expect(try config.versions().count == before + 1, "one version")

        let snapshot = config.store.snapshot
        #expect(snapshot.layouts.map(\.layout.name) == ["Decision first", "Decision first, edited", "Our tabs", "Tabbed"])
        #expect(snapshot.entry(id: "decision-first")?.layout == shipped.layout(id: "decision-first"))
        #expect(snapshot.entry(id: "decision-first-edited")?.layout.tabs == edited.tabs)
        #expect(snapshot.entry(id: "tabbed")?.layout == shipped.layout(id: "tabbed"))
        #expect(snapshot.entry(id: "tabbed-edited")?.layout.tabs == tabbed.tabs)
        #expect(snapshot.settings.defaultLayout == "decision-first-edited")
        #expect(snapshot.defaultLayout.tabs == edited.tabs, "pages look as they did")
        #expect(snapshot.problems.isEmpty)

        // A second restore finds everything in place.
        #expect(try config.store.restoreDefaultLayouts(author: .settingsWindow).changesNothing)
        #expect(try config.versions().count == before + 1)
    }

    @Test func restoreInAnOlderFolderWritesTheDefaultsOnlyWhenSomethingChanges() throws {
        let config = try olderFolder()
        let before = try config.versions().count
        #expect(try config.store.restoreDefaultLayouts(author: .settingsWindow).changesNothing)
        #expect(try config.versions().count == before, "nothing to add, so nothing is written")
        #expect(!config.exists(ConfigurationStore.defaultsWrittenMarker))
    }

    @Test func everyLayoutDeleted() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.store.deleteLayout(id: "decision-first", author: .settingsWindow)
        try config.store.deleteLayout(id: "tabbed", author: .settingsWindow)
        let snapshot = config.store.snapshot
        #expect(snapshot.layouts.isEmpty)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        #expect(snapshot.library.layouts == [.decisionFirst], "the window falls back on the compiled copy")
        #expect(snapshot.defaultLayout == .decisionFirst)
        #expect(ConfigurationStore(folder: config.folder).reload().layouts.isEmpty, "it stays empty")
        #expect(throws: ConfigurationError.self) { try config.store.renameLayout(id: "tabbed", to: "X", author: .settingsWindow) }

        let plan = try config.store.restoreDefaultLayouts(author: .settingsWindow)
        #expect(plan.summary == "Restored the default layouts: added Decision first and Tabbed")
        #expect(config.store.snapshot.layouts.map(\.layout) == shipped.layouts)
    }

    @Test func renameRefusesAnEmptyName() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        #expect(throws: ConfigurationError.self) { try config.store.renameLayout(id: "tabbed", to: "  ", author: .settingsWindow) }
        #expect(throws: ConfigurationError.self) { try config.store.renameLayout(id: "nope", to: "X", author: .settingsWindow) }
    }

    @Test func aBrokenDefaultFileStopsARestore() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write("{ oops", to: "layouts/tabbed.json")
        config.store.reload(committingAs: .editedOnDisk)
        #expect(throws: ConfigurationError.self) { try config.store.restoreDefaultLayouts(author: .settingsWindow) }
        #expect(try config.read("layouts/tabbed.json") == "{ oops", "a hand edit being fixed is never overwritten")
    }

    // MARK: ctl and MCP

    func run(_ config: TemporaryConfiguration, _ arguments: String...) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func theCommandLineDoesWhatSettingsDoes() throws {
        let config = TemporaryConfiguration()
        var result = run(config, "layouts", "rename", "tabbed", "Review")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Renamed the layout Tabbed to Review.\n")
        result = run(config, "layouts", "set-default", "tabbed")
        #expect(result.output == "Set the default layout to Review.\n")
        result = run(config, "layouts", "list")
        #expect(result.output == "decision-first\tDecision first\tlayouts/decision-first.json\ntabbed\tReview\tlayouts/tabbed.json\tdefault\n")
        result = run(config, "layouts", "restore-defaults", "--dry-run")
        #expect(result.output.contains("Tabbed was changed. The changed one is kept as \u{201C}Review\u{201D}"))
        #expect(!config.exists("layouts/tabbed-edited.json"), "a dry run changes nothing")
        result = run(config, "layouts", "restore-defaults")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output.hasPrefix("Restored the default layouts: kept the changed Tabbed as Review.\n"))
        result = run(config, "layouts", "delete", "decision-first")
        #expect(result.output == "Deleted the layout Decision first. History keeps it.\n")
        #expect(run(config, "layouts", "delete", "nope").exitCode == 1)
        #expect(run(config, "layouts", "rename", "tabbed").exitCode == 2)
        #expect(try config.versions().allSatisfy { $0.author == "ctl" })
        #expect(config.store.reload().settings.defaultLayout == "tabbed-edited")
    }

    @Test func mcpDoesWhatSettingsDoes() throws {
        let config = TemporaryConfiguration()
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        func call(_ tool: String, _ arguments: [String: Any] = [:]) -> (text: String, isError: Bool) {
            switch server.call(tool, arguments) {
            case .success(let text): (text, false)
            case .failure(let error): (error.message, true)
            }
        }
        var answer = call("layouts_list")
        let listed = try GitHubPRExplorerJSON.decoder().decode([ControlCommand.ConfigurationReport.Layout].self, from: Data(answer.text.utf8))
        #expect(listed.map(\.id) == ["decision-first", "tabbed"])
        #expect(listed[0].isDefault && listed[0].shape == "1 tab, 7 blocks")
        #expect(!config.store.exists, "looking never creates the folder")

        answer = call("layout_show", ["id": "tabbed"])
        #expect(try PageLayout.decode(Data(answer.text.utf8), fileName: "tabbed.json") == shipped.layout(id: "tabbed"))
        answer = call("layout_rename", ["id": "tabbed", "name": "Review"])
        #expect(!answer.isError, "\(answer.text)")
        answer = call("layout_duplicate", ["id": "tabbed", "newId": "triage", "name": "Triage"])
        #expect(answer.text == "Wrote layouts/triage.json as \u{201C}Triage\u{201D}, id triage.")
        answer = call("layout_set_default", ["id": "triage"])
        #expect(answer.text == "Set the default layout to Triage.")
        answer = call("layout_delete", ["id": "triage"])
        #expect(answer.text == "Deleted the layout Triage; the default is now Decision first. The configuration's history keeps it.")
        answer = call("layouts_restore_defaults", ["dryRun": true])
        #expect(answer.text.contains("kept as \u{201C}Review\u{201D}"))
        answer = call("layouts_restore_defaults")
        #expect(answer.text.hasPrefix("Restored the default layouts: kept the changed Tabbed as Review."))
        #expect(call("layout_delete", ["id": "nope"]).isError)
        #expect(call("layout_rename", ["id": "tabbed"]).isError)
        #expect(try config.versions().dropLast().allSatisfy { $0.author == "MCP" })
    }
}
