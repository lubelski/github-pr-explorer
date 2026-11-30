import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// `config`, always with `--config` and a temporary folder.
@Suite struct ConfigurationCommandTests {
    let config = TemporaryConfiguration()

    func run(_ arguments: String...) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    @Test func pathPrintsTheFolderWithoutMakingIt() {
        let result = run("config", "path")
        #expect(result.exitCode == 0)
        #expect(result.output == config.folder.standardizedFileURL.path + "\n")
        #expect(!config.store.exists)
        // With no --config, the app and the tool print the real folder. Under tests the default is
        // the stand-in (`SupportFolder.applicationSupport`), so this never reaches the real one,
        // and the real path is checked as a path only.
        #expect(ControlCommand.run(["config", "path"]).output == ConfigurationStore.defaultFolder.standardizedFileURL.path + "\n")
        #expect(SupportFolder.realDefaultFolder.appending(path: "config").path.hasSuffix("/Library/Application Support/pr-inspector/config"))
    }

    @Test func validateBeforeAndAfter() throws {
        var result = run("config", "validate")
        #expect(result.exitCode == 0)
        #expect(result.output.contains("No configuration folder"))
        #expect(!config.store.exists, "looking never creates the folder")

        try config.store.prepare(author: .app)
        result = run("config", "validate")
        #expect(result.exitCode == 0)
        #expect(result.output == "ok\tsettings.json\nok\tlists.json\n")

        // Layout files from before Settings, Layouts went are not read, so not checked, even
        // a broken one, and the retired defaultLayout is no problem.
        try config.write(#"{"formatVersion": 1, "id": "broken", "name": "B", "tabs": []}"#, to: "layouts/broken.json")
        try config.write(#"{"formatVersion": 1, "id": "#, to: "layouts/half.json")
        try config.write(#"{"formatVersion": 1, "defaultLayout": "broken"}"#, to: "settings.json")
        result = run("config", "validate")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "ok\tsettings.json\nok\tlists.json\n")

        try config.write(myStars, to: "stars.json")
        try config.write(#"{"formatVersion": 1, "stars": []"#, to: "shorthands.json")
        result = run("config", "validate")
        #expect(result.exitCode == 1)
        #expect(result.output.hasPrefix("""
            ok\tsettings.json
            invalid\tshorthands.json
            """))
        #expect(result.output.hasSuffix("""
            ok\tlists.json

            """))
        #expect(result.errorOutput == "1 problem found.\n")
        #expect(try config.versions().count == 1, "validate records nothing")
    }

    @Test func setShowAndHistory() throws {
        var result = run("config", "set", "syncIntervalSeconds", "600")
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(result.output == "Sync every 10 min.\n")
        // A setting that has gone.
        result = run("config", "set", "defaultLayout", "tabbed")
        #expect(result.exitCode == 1)
        #expect(result.errorOutput.contains("There is no setting \"defaultLayout\""))
        result = run("config", "set", "appearance", "dark")
        #expect(result.output == "Set appearance to Dark.\n")
        result = run("config", "set", "appearance", "purple")
        #expect(result.exitCode == 1)
        #expect(result.errorOutput.contains("system, light, dark"))
        #expect(run("config", "set", "appearance").exitCode == 2)

        result = run("config", "show")
        #expect(result.output.contains("  appearance                dark\n"))
        #expect(result.output.contains("  syncIntervalSeconds       600\n"))
        #expect(!result.output.contains("ayout"))

        result = run("config", "show", "--json")
        let report = try PRInspectorJSON.decoder().decode(ControlCommand.ConfigurationReport.self, from: Data(result.output.utf8))
        #expect(report.settings.syncIntervalSeconds == 600)
        #expect(!result.output.contains("ayout"))

        result = run("config", "history")
        let lines = result.output.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
        #expect(lines.count == 3)
        #expect(lines.map { $0[2] } == ["ctl", "ctl", "ctl"])
        #expect(lines.map { $0[3] } == ["Set appearance to Dark", "Sync every 10 min", "Created the configuration folder"])
        #expect(lines.allSatisfy { $0[0].count == 7 && $0[1].hasSuffix(" UTC") })
        #expect(run("config", "history", "--limit", "1").output.split(separator: "\n").count == 1)
        #expect(run("config", "history", "--limit", "zero").exitCode == 2)
        let versions = try PRInspectorJSON.decoder().decode([ConfigurationVersion].self, from: Data(run("config", "history", "--json").output.utf8))
        #expect(versions.count == 3)
    }

    @Test func diffAndRestore() throws {
        _ = run("config", "set", "appearance", "light")
        _ = run("config", "set", "appearance", "dark")
        let lines = run("config", "history").output.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
        let lightVersion = lines[1][0]

        let diff = run("config", "diff", lightVersion)
        #expect(diff.exitCode == 0)
        #expect(diff.output.contains("+  \"appearance\" : \"light\","))
        #expect(run("config", "diff", "nope").exitCode == 1)

        let restore = run("config", "restore", lightVersion, "settings.json")
        #expect(restore.exitCode == 0, "\(restore.errorOutput)")
        #expect(restore.output.hasPrefix("Restored settings.json to version \(lightVersion)"))
        #expect(restore.output.contains("The versions after it are kept."))
        #expect(try config.read("settings.json").contains("\"light\""))
        #expect(run("config", "history").output.split(separator: "\n").count == 4)
    }

    @Test(arguments: [["config", "--help"], ["config", "set", "--help"]])
    func help(arguments: [String]) {
        let result = ControlCommand.run(arguments)
        #expect(result.exitCode == 0)
        #expect(result.output.contains("--config <folder>"))
    }

    @Test func unknownCommandsAreUsageErrors() {
        #expect(run("config", "frobnicate").exitCode == 2)
        #expect(run("layouts", "list").exitCode == 2, "the layouts commands have gone")
        #expect(run("config").exitCode == 2)
        #expect(ControlCommand.run(["config", "path", "--config"]).exitCode == 2)
    }
}
