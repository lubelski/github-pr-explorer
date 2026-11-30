import Foundation
import Testing
@testable import PRInspectorCore

/// Settings, Command Line Tool finds `pr-inspector-ctl` in the running app's bundle and builds an
/// MCP configuration from its path. Each test builds a stand-in app in a temporary folder,
/// removed afterwards.
struct CommandLineToolTests {
    final class TemporaryFolder {
        let root: URL

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appending(path: "pr-inspector-command-line-tool-test-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }

        /// An app named `name` in the folder, with the tool inside it when `tool` is true.
        func app(named name: String = "PR Inspector.app", tool: Bool = true, executable: Bool = true) throws -> URL {
            let app = root.appending(path: name, directoryHint: .isDirectory)
            let helpers = app.appending(path: "Contents/Helpers", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
            if tool {
                let file = helpers.appending(path: "pr-inspector-ctl")
                try Data("#!/bin/sh\n".utf8).write(to: file)
                try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644],
                                                      ofItemAtPath: file.path(percentEncoded: false))
            }
            return app
        }

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    @Test func findsTheToolInsideTheApp() throws {
        let folder = try TemporaryFolder()
        let app = try folder.app()
        let tool = try #require(CommandLineTool.inApp(at: app))
        #expect(tool.path == app.path(percentEncoded: false) + "Contents/Helpers/pr-inspector-ctl")
        #expect(tool.path.hasSuffix("/PR Inspector.app/Contents/Helpers/pr-inspector-ctl"))
        #expect(!tool.path.contains("%20"))
    }

    @Test func followsTheAppWhereverItSits() throws {
        let folder = try TemporaryFolder()
        let app = try folder.app(named: "Elsewhere/Copy of PR Inspector.app")
        let tool = try #require(CommandLineTool.inApp(at: app))
        #expect(tool.path.hasPrefix(folder.root.standardizedFileURL.path(percentEncoded: false)))
        #expect(tool.path.hasSuffix("/Elsewhere/Copy of PR Inspector.app/Contents/Helpers/pr-inspector-ctl"))
    }

    @Test func withoutABundleThereIsNoTool() throws {
        // As from `swift run` or the windowless renderer: the bundle is the build folder.
        let folder = try TemporaryFolder()
        #expect(CommandLineTool.inApp(at: folder.root) == nil)
        #expect(CommandLineTool.inApp(at: try folder.app(tool: false)) == nil)
    }

    @Test func aFileThatCannotRunIsNoTool() throws {
        let folder = try TemporaryFolder()
        #expect(CommandLineTool.inApp(at: try folder.app(executable: false)) == nil)
        let app = folder.root.appending(path: "Folder.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/Helpers/pr-inspector-ctl"),
                                                withIntermediateDirectories: true)
        #expect(CommandLineTool.inApp(at: app) == nil)
    }

    struct Configuration: Decodable, Equatable {
        struct Server: Decodable, Equatable {
            let command: String
            let args: [String]
        }
        let mcpServers: [String: Server]
    }

    @Test func theMCPConfigurationRunsTheToolAsAServer() throws {
        let tool = CommandLineTool(url: URL(filePath: "/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl"))
        #expect(tool.mcpConfiguration == """
            {
              "mcpServers" : {
                "pr-inspector" : {
                  "args" : [
                    "mcp"
                  ],
                  "command" : "/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl"
                }
              }
            }
            """)
    }

    @Test func thePathIsEscapedAsJSONNeeds() throws {
        let odd = #"/Volumes/Ada's "Apps"\Tools/PR Inspector.app/Contents/Helpers/pr-inspector-ctl"#
        let tool = CommandLineTool(url: URL(filePath: odd))
        let decoded = try JSONDecoder().decode(Configuration.self, from: Data(tool.mcpConfiguration.utf8))
        #expect(decoded == Configuration(mcpServers: ["pr-inspector": .init(command: odd, args: ["mcp"])]))
    }
}
