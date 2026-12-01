import Foundation
import PRInspectorCore

/// The size breakdown and kind of file tools of `ctl mcp`: the same as `ctl size-breakdowns`
/// and `ctl file-kinds`, through the same store and the same changes, recorded as made by "MCP".
extension MCPServer {
    static var fileKindTools: [Tool] {
        let id = ["type": "string", "pattern": "^[a-z0-9][a-z0-9-]*$", "description": "Lowercase letters, digits and hyphens."] as [String: Any]
        let position = ["type": "integer", "minimum": 1, "description": "Where it goes: 1 is first."] as [String: Any]
        let repository = ["type": "string", "description": "A repository written as owner/name, such as acme/api."] as [String: Any]
        return [
            Tool(name: "size_breakdowns_list",
                 description: "What the list's Size column shows: every size breakdown with its kinds of file, in the order its lines are drawn (none shows the total alone), the breakdown in use for every repository, and those repositories with their own.",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "size_breakdown_use",
                 description: "Show a size breakdown in the Size column for every repository, or with repository, for that one. \(FileKindsFile.totalOnlyID) shows the total alone; \(FileKindsFile.codeTestsDocsID) a line each for code, tests, docs and other files, then the sum.",
                 inputSchema: ["type": "object", "required": ["breakdown"], "properties": [
                    "breakdown": ["type": "string", "description": "The breakdown's id, as size_breakdowns_list gives it."],
                    "repository": repository,
                 ] as [String: Any]], readOnly: false),
            Tool(name: "size_breakdown_clear",
                 description: "Take away a repository's own size breakdown, so it shows the one for every repository.",
                 inputSchema: ["type": "object", "required": ["repository"], "properties": ["repository": repository] as [String: Any]], readOnly: false),
            Tool(name: "size_breakdown_set",
                 description: "Add a size breakdown, or change one. A new one needs a name and its kinds. \(FileKinds.breakdownExplanation)",
                 inputSchema: ["type": "object", "required": ["id"], "properties": [
                    "id": id,
                    "name": ["type": "string", "minLength": 1, "description": "What Settings calls it, such as \"Web, API, generated\"."],
                    "kinds": ["type": "array", "items": ["type": "string"],
                              "description": "Kinds of file by id, in the order the lines are drawn. Put a catch-all such as other last."],
                    "position": position,
                 ] as [String: Any]], readOnly: false),
            Tool(name: "size_breakdown_remove",
                 description: "Remove a size breakdown that is not in use. The configuration's history keeps it.",
                 inputSchema: ["type": "object", "required": ["id"], "properties": ["id": ["type": "string"]] as [String: Any]], readOnly: false),
            Tool(name: "file_kinds_list",
                 description: "The kinds of file and the size breakdowns, as \(FileKindsFile.fileName) holds them, kinds in the order they are tried. \(FileKinds.standard.explanation)",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "file_kind_set",
                 description: "Add a kind of file, or change one. A new kind needs a name, an icon and paths, and goes first unless position says otherwise. Each file is the first kind, from the top, with a path that matches it. \(Self.patternWords)",
                 inputSchema: ["type": "object", "required": ["id"], "properties": [
                    "id": id,
                    "name": ["type": "string", "minLength": 1, "description": "What the app calls it, such as Generated."],
                    "icon": ["type": "string", "minLength": 1, "description": "An SF Symbol's name, such as gearshape.2."],
                    "description": ["type": "string", "description": "One line for people saying which files are this kind. An empty string removes it."],
                    "paths": ["type": "array", "items": ["type": "string"], "description": "Path patterns. They replace the kind's patterns."],
                    "position": position,
                 ] as [String: Any]], readOnly: false),
            Tool(name: "file_kind_remove",
                 description: "Remove a kind of file that no size breakdown lists. The configuration's history keeps it.",
                 inputSchema: ["type": "object", "required": ["id"], "properties": ["id": ["type": "string"]] as [String: Any]], readOnly: false),
            Tool(name: "file_kinds_display_order",
                 description: "Set the order the pull request window shows the kinds of file in: its tabs, the tab a folder opens on, and the totals in its Changes lens. Kinds left out come after, in the order they are tried. Which kind a file is does not change. shipped goes back to \(FileKindsFile.shippedDisplayOrder.joined(separator: ", ")).",
                 inputSchema: ["type": "object", "properties": [
                    "order": ["type": "array", "items": ["type": "string"], "description": "Kinds' ids, first shown first."],
                    "shipped": ["type": "boolean", "description": "true goes back to the shipped order. Give this or order."],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "file_kinds_match",
                 description: "Which kind of file each path is, or with breakdown, which of that breakdown's lines it counts in. Use it to check patterns. Changes nothing.",
                 inputSchema: ["type": "object", "required": ["paths"], "properties": [
                    "paths": ["type": "array", "minItems": 1, "items": ["type": "string"], "description": "Paths in a repository, such as app/checkout/Form.test.tsx."],
                    "breakdown": ["type": "string", "description": "A size breakdown's id."],
                 ] as [String: Any]], readOnly: true),
        ]
    }

    static let patternWords = "Patterns read as .gitignore's do: * is any run of characters in one name, ? one character, ** any number of folders, {a,b} either. A pattern with no / matches a file's name in any folder; one with a / matches the whole path from the top. Letters match whatever their case unless the pattern has a capital letter."

    /// Runs a size breakdown or kind of file tool. Nil when `name` is not one.
    func callFileKindTool(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure>? {
        let store = ConfigurationStore(folder: folder)
        func strings(_ key: String) -> [String]? {
            guard let items = arguments[key] as? [Any] else { return nil }
            let texts = items.compactMap { $0 as? String }
            return texts.count == items.count ? texts : nil
        }
        func change(_ make: () throws(ConfigurationError) -> String) -> Result<String, Failure> {
            do throws(ConfigurationError) {
                var answer = try make() + "."
                if let problem = store.historyProblem { answer += "\nThe change was made, but it was not kept as a version: \(problem)" }
                for problem in store.snapshot.problems where !problem.refusesFile && problem.path.hasPrefix("sizeBreakdown") {
                    answer += "\nProblem: \(problem.description)"
                }
                return .success(answer)
            } catch {
                return .failure(.init(error.message))
            }
        }
        switch name {
        case "size_breakdowns_list":
            return encoded(ControlCommand.SizeBreakdownsReport(ControlCommand.currentSnapshot(store)))
        case "size_breakdown_use":
            guard let id = arguments["breakdown"] as? String else { return .failure(.init("size_breakdown_use needs breakdown.")) }
            return change { () throws(ConfigurationError) in
                try store.chooseSizeBreakdown(id, for: arguments["repository"] as? String, author: .mcp)
            }
        case "size_breakdown_clear":
            guard let repository = arguments["repository"] as? String else { return .failure(.init("size_breakdown_clear needs repository.")) }
            return change { () throws(ConfigurationError) in try store.clearSizeBreakdown(for: repository, author: .mcp) }
        case "size_breakdown_set":
            guard let id = arguments["id"] as? String else { return .failure(.init("size_breakdown_set needs id.")) }
            if arguments["kinds"] != nil, strings("kinds") == nil { return .failure(.init("kinds is a list of kinds' ids.")) }
            let edit = ControlCommand.SizeBreakdownChange(id: id, name: arguments["name"] as? String, kinds: strings("kinds"),
                                                          position: arguments["position"] as? Int)
            return change { () throws(ConfigurationError) in try edit.apply(store, author: .mcp) }
        case "size_breakdown_remove":
            guard let id = arguments["id"] as? String else { return .failure(.init("size_breakdown_remove needs id.")) }
            return change { () throws(ConfigurationError) in try store.removeSizeBreakdown(id: id, author: .mcp) }
        case "file_kinds_list":
            return encoded(ControlCommand.currentSnapshot(store).fileKinds.file)
        case "file_kind_set":
            guard let id = arguments["id"] as? String else { return .failure(.init("file_kind_set needs id.")) }
            if arguments["paths"] != nil, strings("paths") == nil { return .failure(.init("paths is a list of path patterns.")) }
            let edit = ControlCommand.FileKindChange(id: id, name: arguments["name"] as? String, icon: arguments["icon"] as? String,
                                                     description: arguments["description"] as? String, paths: strings("paths"),
                                                     position: arguments["position"] as? Int)
            return change { () throws(ConfigurationError) in try edit.apply(store, author: .mcp) }
        case "file_kind_remove":
            guard let id = arguments["id"] as? String else { return .failure(.init("file_kind_remove needs id.")) }
            return change { () throws(ConfigurationError) in try store.removeFileKind(id: id, author: .mcp) }
        case "file_kinds_display_order":
            if arguments["shipped"] as? Bool == true {
                return change { () throws(ConfigurationError) in try store.setFileKindDisplayOrder(nil, author: .mcp) }
            }
            guard let order = strings("order"), !order.isEmpty else {
                return .failure(.init("file_kinds_display_order needs order, a list of kinds' ids, or shipped: true."))
            }
            return change { () throws(ConfigurationError) in try store.setFileKindDisplayOrder(order, author: .mcp) }
        case "file_kinds_match":
            guard let paths = strings("paths"), !paths.isEmpty else { return .failure(.init("file_kinds_match needs paths, a list of paths.")) }
            return ControlCommand.matches(paths, breakdown: arguments["breakdown"] as? String, snapshot: ControlCommand.currentSnapshot(store))
                .flatMap(encoded)
        default:
            return nil
        }
    }

    private func encoded(_ value: some Encodable) -> Result<String, Failure> {
        do {
            return .success(String(decoding: try PRInspectorJSON.encoder().encode(value), as: UTF8.self))
        } catch {
            return .failure(.init("Could not encode the result: \(error)"))
        }
    }
}
