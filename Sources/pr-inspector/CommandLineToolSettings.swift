import AppKit
import PRInspectorCore
import SwiftUI

/// Settings, Command Line Tool: where `pr-inspector-ctl` is in this copy of the app, and an MCP
/// configuration that runs it, each with a button that copies it, so a person can point their
/// coding agent at the tool. Nothing is installed outside the app (planning/decided.md, "An agent
/// can set up an installed copy").
struct CommandLineToolSettingsView: View {
    /// The tool in the running app's bundle, or nil when the app runs without one.
    let tool: CommandLineTool?
    @State private var copied: Copied?

    private enum Copied { case path, configuration }

    var body: some View {
        Form {
            Section {
                Text("A coding agent can set up PR Inspector for you with its command line tool: your lists, shorthands and general settings. Give the agent the tool's path, or add the tool to it as an MCP server.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("The agent starts by running the tool with `configuration-guide`, which prints everything it needs to know.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let tool {
                Section {
                    LabeledContent {
                        Button(copied == .path ? "Copied" : "Copy Path") {
                            copy(tool.path, as: .path)
                        }
                    } label: {
                        Text(tool.path)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("Path")
                }
                Section {
                    Text(tool.mcpConfiguration)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Spacer()
                        Button(copied == .configuration ? "Copied" : "Copy Configuration") {
                            copy(tool.mcpConfiguration, as: .configuration)
                        }
                    }
                } header: {
                    Text("MCP Server")
                } footer: {
                    FileFootnote(text: "Paste this into your agent's MCP configuration. The path is this copy of the app's, so copy it again if you move the app.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
            } else {
                Section {
                    Text("This copy of PR Inspector is not running from an app, so the command line tool is not beside it. An installed copy shows the tool's path and an MCP configuration here.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("Path")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func copy(_ text: String, as which: Copied) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = which
    }
}
