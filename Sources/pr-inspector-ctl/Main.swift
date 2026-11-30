import Foundation
import PRInspectorCore

@main
struct PRInspectorControl {
    static func main() async {
        // First: this is the real tool, so it uses the real ~/Library/Application Support. Only
        // this and the app's main opt in; tests call `ControlCommand.run` and never get here.
        SupportFolder.useTheRealFolder()
        let arguments = Array(CommandLine.arguments.dropFirst())
        // `--version` is answered before anything else, so it reads only the enclosing app's
        // Info.plist and never touches Application Support.
        if arguments.first == "--version" {
            let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
            finish(ControlCommand.version(arguments, build: .enclosingApp(ofExecutable: executable)))
        }
        // Then, before any command reads the configuration folder or the index: move the folder
        // in Application Support from its name before the rename. See `SupportFolder`. Only a
        // failure is worth a line: a successful move is silent, so a script reading the output
        // sees only what it asked for.
        let migration = SupportFolder.prepareForLaunch()
        if case .failed = migration, let report = migration.report {
            FileHandle.standardError.write(Data(("warning: " + report + "\n").utf8))
        }
        // `mcp` serves until standard input closes, answering each line as it arrives.
        if let result = ControlCommand.serveMCPIfAsked(arguments, sourceFromSettings: true, input: { readLine(strippingNewline: true) },
                                                       output: { line in FileHandle.standardOutput.write(Data((line + "\n").utf8)) }) {
            finish(result)
        }
        // list and show follow the pullRequestSource setting when --source is not given.
        finish(await ControlCommand.runAsync(arguments, sourceFromSettings: true))
    }

    static func finish(_ result: ControlCommandResult) -> Never {
        if !result.output.isEmpty {
            FileHandle.standardOutput.write(Data(result.output.utf8))
        }
        if !result.errorOutput.isEmpty {
            FileHandle.standardError.write(Data(result.errorOutput.utf8))
        }
        exit(result.exitCode)
    }
}
