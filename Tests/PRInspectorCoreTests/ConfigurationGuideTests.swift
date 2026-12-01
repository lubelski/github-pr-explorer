import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// `configuration-guide`, always with `--config` and a temporary folder.
@Suite struct ConfigurationGuideTests {
    let config = TemporaryConfiguration()

    var guide: ConfigurationGuide { ConfigurationGuide.make(folder: config.folder) }

    func run(_ arguments: [String]) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func printsTextAndJSONWithoutTouchingTheFolder() throws {
        let text = run(["configuration-guide"])
        #expect(text.exitCode == 0, "\(text.errorOutput)")
        #expect(text.output == guide.text)
        #expect(text.output.contains(config.folder.standardizedFileURL.path))
        #expect(text.output.contains("Lists (lists.json)\n------------------\n- A list is a row in the main window's navigation list"))
        // One name, so nothing explains a second one.
        #expect(!text.output.lowercased().contains("saved filter"))
        #expect(!text.output.contains("filters ") && !text.output.contains("saved_filter"))

        let json = run(["configuration-guide", "--json"])
        #expect(json.exitCode == 0)
        let decoded = try PRInspectorJSON.decoder().decode(ConfigurationGuide.self, from: Data(json.output.utf8))
        #expect(decoded == ConfigurationGuide.make(folder: config.folder.standardizedFileURL))

        #expect(run(["configuration-guide", "--help"]).output.contains("Start here"))
        #expect(run(["configuration-guide", "--verbose"]).exitCode == 2)
        #expect(!config.store.exists, "the guide reads and makes nothing")

        // The top-level help points at it first.
        let help = ControlCommand.run(["--help"]).output
        let start = try #require(help.range(of: "configuration-guide"))
        #expect(start.lowerBound < help.range(of: "pull-requests list")!.lowerBound)
    }

    /// Fails when a field, value, key or setting is added to the core definitions without
    /// reaching the guide, in its JSON and in its text.
    @Test func everyDefinitionIsInTheGuide() throws {
        let guide = guide
        let text = guide.text

        #expect(guide.filterLanguage.fields.map(\.field) == FilterField.allCases.map(\.rawValue))
        for field in FilterField.allCases {
            let entry = try #require(guide.filterLanguage.fields.first { $0.field == field.rawValue })
            #expect(text.contains("  \(field.rawValue) (\(field.name))"))
            if let fixed = FilterValues.fixed(for: field) {
                #expect(entry.values?.map(\.value) == fixed, "every value of \(field.rawValue)")
                for value in fixed {
                    #expect(FilterValues.meaning(of: value, for: field) != nil, "\(field.rawValue) \(value) has words")
                    #expect(text.contains("      \(value): "), "\(field.rawValue) \(value) is in the text")
                }
            } else {
                // A field that takes names says what form a name takes, with an example the
                // validator accepts.
                let form = try #require(field.openValueForm, "\(field.rawValue) has no fixed values, so it needs a value form")
                #expect(entry.valueForm == form.form && entry.example == form.example)
                #expect(FilterCondition(field: field, values: [form.example]).problem() == nil, "\(form.example) is a valid \(field.rawValue)")
                #expect(text.contains("A value is \(form.form). Example: \(form.example)"))
            }
        }
        #expect(guide.filterLanguage.operators.map(\.operator) == FilterOperator.allCases.map(\.rawValue))
        for op in FilterOperator.allCases { #expect(text.contains("  \(op.rawValue): ")) }

        #expect(guide.sorting.keys.map(\.key) == ListSortKey.allCases.map(\.rawValue))
        #expect(guide.sorting.directions == ListSortDirection.allCases.map(\.rawValue))
        for key in ListSortKey.allCases { #expect(text.contains("  \(key.rawValue) (\(key.title)): ")) }
        #expect(guide.grouping.keys.map(\.key) == ListGroupKey.allCases.map(\.rawValue))
        for key in ListGroupKey.allCases {
            #expect(guide.grouping.keys.first { $0.key == key.rawValue }?.orders == key.orders.map(\.rawValue))
            #expect(text.contains("  \(key.rawValue)"))
        }
        #expect(guide.grouping.orders.map(\.order) == ListGroupOrder.allCases.map(\.rawValue))
        for order in ListGroupOrder.allCases { #expect(text.contains("  \(order.rawValue) (\(order.title)): ")) }

        // Every setting `config set` takes, with the values it accepts.
        #expect(guide.settings.map(\.key) == ConfigurationStore.settableKeys)
        let fileKeys = ConfigurationSettings.keys.filter { $0 != "formatVersion" && $0 != "experiments" }
        #expect(Set(fileKeys).isSubset(of: Set(guide.settings.map(\.key))), "every key of settings.json is described")
        for setting in guide.settings {
            #expect(setting.values != nil || setting.form != nil, "\(setting.key) says what it takes")
            #expect(text.contains("  \(setting.key): "))
        }
        #expect(guide.settings.first { $0.key == "appearance" }?.values == Appearance.allCases.map(\.rawValue))
        #expect(guide.settings.first { $0.key == "pullRequestSource" }?.values == PullRequestSource.allCases.map(\.rawValue))
        #expect(guide.shorthandKinds.map(\.kind) == PRInspectorCore.ShorthandKind.allCases.map(\.rawValue))

        // Each setting's default is one `config set` takes.
        let other = TemporaryConfiguration()
        for setting in guide.settings {
            #expect(throws: Never.self) { try other.store.set(key: setting.key, value: setting.defaultValue, author: .commandLine) }
        }
        #expect(try other.store.reload().settings == ConfigurationSettings.defaults)
    }

    @Test func everyToolIsInTheGuideAndEveryToolNamedThereExists() {
        let named = Set(guide.tasks.compactMap(\.mcpTool) + guide.example.map(\.mcpTool))
        let offered = Set(MCPServer.tools.map(\.name))
        #expect(named.subtracting(offered).isEmpty, "the guide names \(named.subtracting(offered).sorted())")
        #expect(offered.subtracting(named).isEmpty, "the guide leaves out \(offered.subtracting(named).sorted())")
    }

    @Test func theWorkedExampleRunsOnTheCommandLine() throws {
        for step in guide.example {
            let result = run(step.arguments)
            #expect(result.exitCode == 0, "\(step.arguments.joined(separator: " ")): \(result.errorOutput)")
        }
        let shown = run(["lists", "show", ConfigurationGuide.exampleID, "--json"])
        let report = try JSONDecoder().decode(ControlCommand.SavedFilterReport.self, from: Data(shown.output.utf8))
        #expect(report.filter == ConfigurationGuide.exampleFilter)
        #expect(report.sortLevels == [ListSortLevel(.checks), ListSortLevel(.updated, .ascending)])
        #expect(report.grouping.by == .author)
        #expect(report.counts?.matching ?? 0 > 0, "the example matches something in the mock world")
        // Placeholder names only.
        #expect(guide.text.contains("acme/api") && !guide.text.contains("github.com/"))
    }

    @Test func theWorkedExampleRunsOverMCP() throws {
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        for step in guide.example {
            let arguments = try #require(try JSONSerialization.jsonObject(with: Data(step.mcpArguments.utf8)) as? [String: Any])
            let answer = server.call(step.mcpTool, arguments)
            #expect((try? answer.get()) != nil, "\(step.mcpTool): \(answer)")
        }
        #expect(config.store.reload().savedFilters.contains { $0.id == ConfigurationGuide.exampleID })
        #expect(try config.versions().first?.author == "MCP")
    }
}

/// The guide, settings and history tools of `ctl mcp`, against a temporary folder.
@Suite struct MCPConfigurationToolTests {
    let config = TemporaryConfiguration()

    var server: MCPServer {
        MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
    }

    func call(_ server: MCPServer, _ tool: String, _ arguments: [String: Any] = [:]) throws -> (text: String, isError: Bool) {
        let request: [String: Any] = ["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": tool, "arguments": arguments]]
        let line = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let response = try #require(server.handle(line))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
        let result = try #require(object["result"] as? [String: Any], "\(response)")
        let content = try #require(result["content"] as? [[String: Any]])
        return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test func instructionsSayToCallTheGuideFirst() throws {
        let line = #"{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}}"#
        let response = try #require(server.handle(line))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
        let instructions = try #require((object["result"] as? [String: Any])?["instructions"] as? String)
        #expect(instructions.contains("Call configuration_guide first"))
        #expect(MCPServer.tools.first?.name == "configuration_guide")
    }

    @Test func theGuideTool() throws {
        let server = server
        var answer = try call(server, "configuration_guide")
        #expect(!answer.isError)
        #expect(answer.text == ConfigurationGuide.make(folder: config.folder).text)
        answer = try call(server, "configuration_guide", ["json": true])
        let decoded = try PRInspectorJSON.decoder().decode(ConfigurationGuide.self, from: Data(answer.text.utf8))
        #expect(decoded == ConfigurationGuide.make(folder: config.folder))
        #expect(!config.store.exists, "the guide makes nothing")
    }

    @Test func showSetAndValidate() throws {
        let server = server
        var answer = try call(server, "configuration_show")
        #expect(!answer.isError)
        var report = try PRInspectorJSON.decoder().decode(ControlCommand.ConfigurationReport.self, from: Data(answer.text.utf8))
        #expect(!report.folderExists && report.settings == .defaults)

        answer = try call(server, "setting_set", ["key": "appearance", "value": "dark"])
        #expect(!answer.isError && answer.text == "Set appearance to Dark.", "\(answer.text)")
        answer = try call(server, "setting_set", ["key": "updatesAutomatically", "value": false])
        #expect(!answer.isError, "\(answer.text)")
        answer = try call(server, "setting_set", ["key": "syncIntervalSeconds", "value": 600])
        #expect(answer.text == "Sync every 10 min.")
        answer = try call(server, "setting_set", ["key": "watchedRepositories", "value": ["acme/api", "acme/web"]])
        #expect(answer.text == "Watch acme/api, acme/web in full.")
        #expect(try config.versions().first?.author == "MCP")

        answer = try call(server, "configuration_show")
        report = try PRInspectorJSON.decoder().decode(ControlCommand.ConfigurationReport.self, from: Data(answer.text.utf8))
        #expect(report.settings.appearance == .dark && !report.settings.updatesAutomatically)
        #expect(report.settings.syncIntervalSeconds == 600 && report.settings.watchedRepositories == ["acme/api", "acme/web"])
        // The command line sees the same.
        #expect(ControlCommand.run(["config", "show", "--config", config.folder.path]).output.contains("  appearance                dark\n"))

        // Mistakes are tool errors and change nothing.
        let before = try config.versions().count
        answer = try call(server, "setting_set", ["key": "appearance", "value": "purple"])
        #expect(answer.isError && answer.text.contains("system, light, dark"))
        answer = try call(server, "setting_set", ["key": "defaultLayout", "value": "tabbed"])
        #expect(answer.isError && answer.text.contains("There is no setting"))
        answer = try call(server, "setting_set", ["key": "syncIntervalSeconds", "value": 1.5])
        #expect(answer.isError)
        answer = try call(server, "setting_set", ["key": "appearance", "value": "--help"])
        #expect(answer.isError)
        answer = try call(server, "setting_set", ["key": "appearance"])
        #expect(answer.isError)
        #expect(try config.versions().count == before)

        answer = try call(server, "configuration_validate")
        #expect(!answer.isError && answer.text == "ok\tsettings.json\nok\tlists.json", "\(answer.text)")
        try config.write(#"{"formatVersion": 1, "appearance": "purple"}"#, to: "settings.json")
        answer = try call(server, "configuration_validate")
        #expect(answer.isError && answer.text.contains("invalid\tsettings.json"))
        #expect(answer.text.contains("1 problem found."))
    }

    @Test func historyDiffAndRestore() throws {
        let server = server
        var answer = try call(server, "configuration_versions_list")
        #expect(!answer.isError && answer.text.contains("No configuration folder"), "nothing yet, and nothing made")
        #expect(!config.store.exists)

        _ = try call(server, "setting_set", ["key": "appearance", "value": "dark"])
        let dark = try #require(try config.versions().first)
        _ = try call(server, "setting_set", ["key": "appearance", "value": "light"])

        answer = try call(server, "configuration_versions_list", ["limit": 2])
        let versions = try PRInspectorJSON.decoder().decode([ConfigurationVersion].self, from: Data(answer.text.utf8))
        #expect(versions.map(\.summary) == ["Set appearance to Light", "Set appearance to Dark"])
        #expect(versions.allSatisfy { $0.author == "MCP" })
        answer = try call(server, "configuration_versions_list", ["limit": 0])
        #expect(answer.isError)

        answer = try call(server, "configuration_version_diff", ["version": dark.shortID])
        #expect(!answer.isError && answer.text.contains(#"+  "appearance" : "dark""#), "\(answer.text)")
        answer = try call(server, "configuration_version_diff", ["version": "0000000"])
        #expect(answer.isError)

        answer = try call(server, "configuration_version_restore", ["version": dark.shortID, "file": "settings.json"])
        #expect(!answer.isError, "\(answer.text)")
        #expect(answer.text.contains("Restored settings.json to version \(dark.shortID)"))
        #expect(config.store.reload().settings.appearance == .dark)
        #expect(try config.versions().first?.author == "MCP")

        _ = try call(server, "setting_set", ["key": "appearance", "value": "system"])
        answer = try call(server, "configuration_version_restore", ["version": dark.shortID])
        #expect(!answer.isError, "\(answer.text)")
        #expect(config.store.reload().settings.appearance == .dark)

        answer = try call(server, "configuration_version_restore", ["version": "--help"])
        #expect(answer.isError)
        answer = try call(server, "configuration_version_restore", ["version": dark.shortID, "file": 3])
        #expect(answer.isError)
    }
}
