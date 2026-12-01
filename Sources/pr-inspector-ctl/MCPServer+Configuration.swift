import Foundation
import PRInspectorCore

/// The guide, the general settings and the history as tools of `ctl mcp`. Each runs the same
/// `config` command the command line runs, through the same store, with changes recorded as made
/// by "MCP", so the two always agree.
extension MCPServer {
    static var configurationTools: [Tool] {
        let version = ["type": "string", "minLength": 1,
                       "description": "A version's id, or the start of it, as configuration_versions_list gives it, such as 1a2b3c4."] as [String: Any]
        let files = [ConfigurationSettings.fileName, ShorthandsFile.fileName, ListsFile.fileName, FileKindsFile.fileName]
        let settingKeys = ConfigurationStore.settableKeys
        return [
            Tool(name: "configuration_guide",
                 description: "Call this first. How to configure PR Inspector: where the configuration folder is, each file, the filter language with every field, operator and value, the sort and grouping keys, the general settings and their values, which tool changes each thing, and a worked example of adding a list. Reads nothing and changes nothing.",
                 inputSchema: ["type": "object", "properties": [
                    "json": ["type": "boolean", "default": false, "description": "The same guide as JSON instead of plain text."],
                 ] as [String: Any]], readOnly: true),
            Tool(name: "configuration_show",
                 description: "Everything configured, as JSON: the folder, the general settings, the lists in order with Pull Requests first, the shorthands, and any problems. The same as `config show --json`.",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "setting_set",
                 description: "Change one general setting in \(ConfigurationSettings.fileName), as `config set` does. Answers with what changed in a sentence. configuration_guide lists each setting's values and default.",
                 inputSchema: ["type": "object", "required": ["key", "value"], "properties": [
                    "key": ["type": "string", "enum": settingKeys],
                    "value": ["description": "The new value: a string, true or false, a number, or for watchedRepositories and unwatchedRepositories a list of owner/name or one string with them separated by commas (an empty list or string holds none), and for sizeBreakdownByRepository a list of owner/name=breakdown or one string with them separated by commas.",
                              "anyOf": [["type": "string"], ["type": "boolean"], ["type": "integer"],
                                        ["type": "array", "items": ["type": "string"]]]] as [String: Any],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "configuration_validate",
                 description: "Check every file in the configuration folder, as `config validate` does: one line per file, ok or the problem with where in the file. An error when any file has a problem. Changes nothing.",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "configuration_versions_list",
                 description: "The versions of the configuration folder, newest first, as JSON: id, date, who made the change (Settings window, main window, edited on disk, ctl, MCP or app), what changed, and the files it touched. The same as `config history --json`.",
                 inputSchema: ["type": "object", "properties": [
                    "limit": ["type": "integer", "minimum": 1, "description": "At most this many versions."],
                 ] as [String: Any]], readOnly: true),
            Tool(name: "configuration_version_diff",
                 description: "What one version changed, as a unified diff. The same as `config diff`.",
                 inputSchema: ["type": "object", "required": ["version"], "properties": ["version": version] as [String: Any]], readOnly: true),
            Tool(name: "configuration_version_restore",
                 description: "Bring back the whole folder, or one file, as it was in a version, as `config restore` does. The restore is a new version, so the versions after it are kept and nothing is lost. A version from before 2026-11-29 holds the lists as \(ListsFile.earlierFileName); restoring it, or \(ListsFile.fileName) from it, brings them back as \(ListsFile.fileName).",
                 inputSchema: ["type": "object", "required": ["version"], "properties": [
                    "version": version,
                    "file": ["type": "string", "enum": files, "description": "Only this file. Leave it out to restore the whole folder."],
                 ] as [String: Any]], readOnly: false),
        ]
    }

    /// Runs a configuration tool. Nil when `name` is not one.
    func callConfigurationTool(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure>? {
        /// One `config` command, with changes recorded as made by MCP. A command that fails, or
        /// `validate` finding a problem, is a tool error with what the command printed.
        func config(_ command: [String]) -> Result<String, Failure> {
            let result = ControlCommand.config(command, folder: folder, author: .mcp)
            let text = (result.output + result.errorOutput).trimmingCharacters(in: .newlines)
            return result.exitCode == 0 ? .success(text) : .failure(.init(text))
        }
        /// A value from the agent, refused when the command line would read it as an option.
        func value(_ key: String) -> Result<String, Failure>? {
            guard let text = arguments[key] as? String else { return nil }
            return text.hasPrefix("-") ? .failure(.init("\"\(text)\" is not a \(key).")) : .success(text)
        }
        switch name {
        case "configuration_guide":
            let guide = ConfigurationGuide.make(folder: folder)
            guard arguments["json"] as? Bool == true else { return .success(guide.text) }
            let encoded = ControlCommand.encodeJSON(guide)
            return encoded.exitCode == 0 ? .success(encoded.output.trimmingCharacters(in: .newlines)) : .failure(.init(encoded.errorOutput))
        case "configuration_show":
            return config(["show", "--json"])
        case "setting_set":
            guard let key = arguments["key"] as? String, let raw = arguments["value"] else {
                return .failure(.init("setting_set needs key and value. Keys: \(ConfigurationStore.settableKeys.joined(separator: ", "))."))
            }
            guard let value = Self.settingText(raw) else {
                return .failure(.init("value is a string, true or false, a whole number, or a list of strings."))
            }
            if key.hasPrefix("-") || value.hasPrefix("-") { return .failure(.init("\"\(key.hasPrefix("-") ? key : value)\" is not a setting's key or value.")) }
            return config(["set", key, value])
        case "configuration_validate":
            return config(["validate"])
        case "configuration_versions_list":
            var command = ["history", "--json"]
            if let limit = arguments["limit"] {
                guard let number = limit as? Int, number > 0 else { return .failure(.init("limit is a whole number above zero.")) }
                command += ["--limit", String(number)]
            }
            return config(command)
        case "configuration_version_diff":
            guard let version = value("version") else { return .failure(.init("configuration_version_diff needs a version.")) }
            return version.flatMap { config(["diff", $0]) }
        case "configuration_version_restore":
            guard let version = value("version") else { return .failure(.init("configuration_version_restore needs a version.")) }
            guard arguments["file"] != nil else { return version.flatMap { config(["restore", $0]) } }
            guard let file = value("file") else { return .failure(.init("file is the name of one file, such as settings.json.")) }
            return version.flatMap { version in file.flatMap { config(["restore", version, $0]) } }
        default:
            return nil
        }
    }

    /// A tool's value as `config set` takes it: a string as it is, true or false, a number, or a
    /// list joined with commas. Nil for anything else.
    static func settingText(_ value: Any) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
            guard number.doubleValue == number.doubleValue.rounded() else { return nil }
            return String(number.intValue)
        }
        if let items = value as? [Any] {
            let texts = items.compactMap { $0 as? String }
            return texts.count == items.count ? texts.joined(separator: ", ") : nil
        }
        return nil
    }
}
