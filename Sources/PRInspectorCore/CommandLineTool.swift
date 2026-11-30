import Foundation

/// `pr-inspector-ctl` as it ships inside the app, at `Contents/Helpers/pr-inspector-ctl`, and what
/// a person copies to point a coding agent at it: the tool's path, and an MCP server
/// configuration that runs `pr-inspector-ctl mcp`. Settings, Command Line Tool shows both.
///
/// Nothing here installs or links the tool anywhere. The path is the running copy's, wherever
/// that copy sits.
public struct CommandLineTool: Sendable, Hashable {
    /// The tool's file name.
    public static let name = "pr-inspector-ctl"
    /// Where the tool sits inside the app bundle, as `scripts/bundle.sh` puts it.
    public static let pathInApp = "Contents/Helpers/pr-inspector-ctl"
    /// The name the MCP configuration gives the server, the same as the server reports itself.
    public static let serverName = "pr-inspector"
    /// The argument that starts the MCP server.
    public static let serverArgument = "mcp"
    /// The command an agent runs first, to learn how everything is set up.
    public static let guideArgument = "configuration-guide"
    /// The app's bundle identifier, as `scripts/bundle.sh` writes it, for the tool to tell
    /// whether the app is running. It kept its name from before the rename, so installed copies
    /// keep updating.
    public static let appBundleIdentifier = "dev.lubelski.github-pr-explorer"

    /// The tool's file.
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// The tool inside the app bundle at `bundleURL`, or nil when there is none there: an app
    /// run outside a bundle, as from `swift run` or the windowless renderer, has no tool beside it.
    public static func inApp(at bundleURL: URL, fileManager: FileManager = .default) -> CommandLineTool? {
        let url = bundleURL.appending(path: pathInApp, directoryHint: .notDirectory)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory),
              !isDirectory.boolValue,
              fileManager.isExecutableFile(atPath: url.path(percentEncoded: false))
        else { return nil }
        return CommandLineTool(url: url.standardizedFileURL)
    }

    /// The tool's full path, as a person pastes it: no percent escapes.
    public var path: String { url.path(percentEncoded: false) }

    /// An MCP server configuration that runs the tool, in the form agents read:
    /// `{"mcpServers": {"pr-inspector": {"command": <path>, "args": ["mcp"]}}}`, pretty printed.
    /// Built with a JSON encoder, so the path is escaped as JSON needs.
    public var mcpConfiguration: String {
        struct Server: Encodable {
            let command: String
            let args: [String]
        }
        struct Configuration: Encodable {
            let mcpServers: [String: Server]
        }
        let configuration = Configuration(mcpServers: [Self.serverName: Server(command: path, args: [Self.serverArgument])])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // Encoding strings and arrays of strings cannot fail.
        let data = (try? encoder.encode(configuration)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
