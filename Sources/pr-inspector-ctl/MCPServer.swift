import Foundation
import PRInspectorCore

/// `pr-inspector-ctl mcp`: a Model Context Protocol server over standard input and
/// output, so an agent in a chat can do what `ctl` does without a shell.
///
/// It speaks JSON-RPC 2.0, one message per line, and offers tools: the configuration guide, the
/// general settings and the history (`MCPServer+Configuration.swift`), the lists, the
/// shorthands (`MCPServer+Shorthands.swift`), the repositories in Settings
/// (`MCPServer+Repositories.swift`), the size breakdowns and kinds of file
/// (`MCPServer+FileKinds.swift`) and the sync (`MCPServer+Sync.swift`). They call the same
/// functions as `ctl configuration-guide`, `ctl config`, `ctl lists`, `ctl shorthands`,
/// `ctl repositories`, `ctl size-breakdowns`, `ctl file-kinds` and `ctl sync`, so the two always agree, and every
/// change is recorded in the configuration's history as made by "MCP".
extension ControlCommand {
    static let mcpHelp = """
        \(name) mcp [--config <folder>] [--source mock|github] [--index <folder>]

        Runs a Model Context Protocol server on standard input and output, one JSON-RPC
        message per line, until standard input closes. Point an MCP client at this command.

        Tools: \(MCPServer.tools.map(\.name).joined(separator: ", ")).

        Example client configuration:
          {"mcpServers": {"pr-inspector": {"command": "\(name)", "args": ["mcp"]}}}
        """

    /// Runs the server when the command is `mcp`, reading lines from `input` until it returns
    /// nil and writing each response to `output`. Returns nil for any other command.
    static func serveMCPIfAsked(_ arguments: [String], sourceFromSettings: Bool,
                                syncDependencies: SyncDependencies = SyncDependencies(),
                                input: () -> String?, output: (String) -> Void) -> ControlCommandResult? {
        var arguments = arguments
        let folder: URL
        switch configurationFolder(from: &arguments) {
        case .success(let url): folder = url
        case .failure: return nil
        }
        let indexFolder: URL
        switch Self.indexFolder(from: &arguments) {
        case .success(let url): indexFolder = url
        case .failure: return nil
        }
        var source: PullRequestSource?
        if let flag = arguments.firstIndex(of: "--source"), flag + 1 < arguments.count,
           let parsed = PullRequestSource(rawValue: arguments[flag + 1]) {
            source = parsed
            arguments.removeSubrange(flag...flag + 1)
        }
        guard arguments.first == "mcp" else { return nil }
        if arguments.contains("--help") || arguments.contains("-h") { return .success(mcpHelp + "\n") }
        guard arguments.count == 1 else { return .failure("Unknown option for mcp: \(arguments.dropFirst().joined(separator: " ")).\n\n\(mcpHelp)\n", exitCode: 2) }
        let server = MCPServer(folder: folder, indexFolder: indexFolder, syncDependencies: syncDependencies) {
            let chosen = source ?? (sourceFromSettings ? settingsSource(folder) : .mock)
            return chosen == .mock ? .success(IndexChoice(world: .standard)) : IndexChoice.synced(indexFolder)
        }
        while let line = input() {
            if let response = server.handle(line) { output(response) }
        }
        return .success("")
    }
}

/// The protocol and the tools, apart from where lines come from, so tests can feed it lines.
final class MCPServer {
    struct Tool {
        var name: String
        var description: String
        var inputSchema: [String: Any]
        var readOnly: Bool
        /// Whether it reaches beyond this Mac: the sync tools, which talk to GitHub.
        var openWorld = false
    }

    static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    let folder: URL
    let index: () -> Result<ControlCommand.IndexChoice, ControlCommand.ControlCommandResultError>
    /// The synced index's folder, for the sync tools. Nil refuses them, so a server made without
    /// one never reaches GitHub.
    let indexFolder: URL?
    let syncDependencies: ControlCommand.SyncDependencies
    /// The sync `sync_run` started, while it runs and after. See `MCPServer+Sync.swift`.
    let syncRunner = SyncRunner()

    init(folder: URL, indexFolder: URL? = nil, syncDependencies: ControlCommand.SyncDependencies = .init(),
         index: @escaping () -> Result<ControlCommand.IndexChoice, ControlCommand.ControlCommandResultError>) {
        self.folder = folder
        self.indexFolder = indexFolder
        self.syncDependencies = syncDependencies
        self.index = index
    }

    // MARK: JSON-RPC

    /// Answers one line. Nil for a notification, which gets no answer.
    func handle(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let message = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any] else {
            return Self.encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error: not a JSON object."]])
        }
        let id = message["id"]
        guard let method = message["method"] as? String else {
            // A response from the client, which this server never asks for. Ignore it.
            return nil
        }
        let params = message["params"] as? [String: Any] ?? [:]
        guard let id else { return nil }   // A notification, such as notifications/initialized.

        let result: [String: Any]
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String
            let version = asked.flatMap { Self.supportedProtocolVersions.contains($0) ? $0 : nil } ?? Self.supportedProtocolVersions[0]
            result = [
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "pr-inspector", "version": "1"],
                "instructions": "Configure PR Inspector: its general settings, its lists, its shorthands, the repositories it watches, its size breakdowns and kinds of file, and their history, and sync its pull requests from GitHub. Call configuration_guide first: it lists the files, every filter field and value, the sort and grouping keys, the columns a list can turn off, the settings and their values, and which tool changes each. A list is a row of the main window's navigation list: a filter, a sort, a grouping, the table's columns it turns off and a one-line description. Pull Requests, the first row, is built in with the id \(SavedFilter.pullRequestsID); only its sort, grouping and columns can change. Try a filter with filter_evaluate before saving it as a list. Filters use one language: sets joined by OR, each holding conditions joined by AND. To show real pull requests: sync_check, then setting_set pullRequestSource github, then sync_run and sync_status.",
            ]
        case "ping":
            result = [:]
        case "tools/list":
            result = ["tools": Self.tools.map { tool in
                ["name": tool.name, "description": tool.description, "inputSchema": tool.inputSchema,
                 "annotations": ["readOnlyHint": tool.readOnly, "openWorldHint": tool.openWorld]] as [String: Any]
            }]
        case "tools/call":
            guard let name = params["name"] as? String else {
                return Self.encode(["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": "tools/call needs a tool name."]])
            }
            guard Self.tools.contains(where: { $0.name == name }) else {
                return Self.encode(["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": "There is no tool \(name)."]])
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            switch call(name, arguments) {
            case .success(let text): result = ["content": [["type": "text", "text": text]], "isError": false]
            case .failure(let error): result = ["content": [["type": "text", "text": error.message]], "isError": true]
            }
        default:
            return Self.encode(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)."]])
        }
        return Self.encode(["jsonrpc": "2.0", "id": id, "result": result])
    }

    static func encode(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Tools

    typealias Failure = ControlCommand.ControlCommandResultError

    private var store: ConfigurationStore { ConfigurationStore(folder: folder) }

    func call(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure> {
        switch name {
        case "lists_list":
            let snapshot = ControlCommand.currentSnapshot(store)
            return json(ControlCommand.savedFilterReports(snapshot, choice: try? index().get()))

        case "list_show":
            guard let id = arguments["id"] as? String else { return .failure(.init("list_show needs an id.")) }
            let snapshot = ControlCommand.currentSnapshot(store)
            guard let report = ControlCommand.savedFilterReports(snapshot, choice: try? index().get()).first(where: { $0.id == id }) else {
                return .failure(.init(ControlCommand.noFilter(id, snapshot)))
            }
            return json(report)

        case "filter_evaluate":
            let filter: PullRequestFilter
            if let object = arguments["filter"] {
                switch Self.filter(from: object) {
                case .success(let parsed): filter = parsed
                case .failure(let error): return .failure(error)
                }
            } else if let id = arguments["id"] as? String {
                let snapshot = ControlCommand.currentSnapshot(store)
                guard let saved = snapshot.filter(id: id) else { return .failure(.init(ControlCommand.noFilter(id, snapshot))) }
                filter = saved.filter
            } else {
                return .failure(.init("filter_evaluate needs a list's id or a filter."))
            }
            let limit = (arguments["limit"] as? Int) ?? 50
            return index().flatMap { json(ControlCommand.evaluationReport(filter, choice: $0, limit: max(0, limit))) }

        case "list_add":
            guard let id = arguments["id"] as? String, let filterName = arguments["name"] as? String, let object = arguments["filter"] else {
                return .failure(.init("list_add needs id, name and filter."))
            }
            let filter: PullRequestFilter
            switch Self.filter(from: object) {
            case .success(let parsed): filter = parsed
            case .failure(let error): return .failure(error)
            }
            var saved = SavedFilter(id: id, name: filterName, filter: filter,
                                    description: SavedFilter.cleanDescription(arguments["description"] as? String))
            let store = store
            do throws(ConfigurationError) {
                saved.arrangement = try Self.arrangementChange(arguments).applied(to: .standard)
                try store.addSavedFilter(saved, at: arguments["position"] as? Int, author: .mcp)
                return reportAfterChange(store, id: saved.id)
            } catch {
                return .failure(.init(error.message))
            }

        case "list_change":
            guard let id = arguments["id"] as? String else { return .failure(.init("list_change needs the id of the list to change.")) }
            var filter: PullRequestFilter?
            if let object = arguments["filter"] {
                switch Self.filter(from: object) {
                case .success(let parsed): filter = parsed
                case .failure(let error): return .failure(error)
                }
            }
            let newName = arguments["name"] as? String, newID = arguments["newId"] as? String
            let description = arguments["description"] as? String
            let store = store
            do throws(ConfigurationError) {
                let change = try Self.arrangementChange(arguments)
                if id == SavedFilter.pullRequestsID {
                    // Pull Requests is built in: only its sort, grouping and columns change.
                    if let refused = ["name", "newId", "filter", "description"].first(where: { arguments[$0] != nil }) {
                        return .failure(.init("Pull Requests is built in: only its sortLevels, groupBy, groupOrder, groupsStartOpen and hiddenColumns can change, not \(refused)."))
                    }
                    guard !change.isEmpty else { return .failure(.init("Give Pull Requests sortLevels, groupBy, groupOrder, groupsStartOpen or hiddenColumns to change.")) }
                    try store.changeListArrangement(id: id, author: .mcp) { (arrangement) throws(ConfigurationError) in
                        arrangement = try change.applied(to: arrangement)
                    }
                    return reportAfterChange(store, id: id)
                }
                // Worked out from the list as it is, before anything is written.
                let current = ControlCommand.currentSnapshot(store).savedFilters.first { $0.id == id }?.arrangement ?? .standard
                let arrangement = try change.applied(to: current)
                let changed = try store.changeSavedFilter(id: id, author: .mcp) { saved in
                    if let newName { saved.name = newName }
                    if let newID { saved.id = newID }
                    if let filter { saved.filter = filter }
                    if let description { saved.description = SavedFilter.cleanDescription(description) }
                    if !change.isEmpty { saved.arrangement = arrangement }
                }
                return reportAfterChange(store, id: changed.id)
            } catch {
                return .failure(.init(error.message))
            }

        case "list_move":
            guard let id = arguments["id"] as? String, let position = arguments["position"] as? Int else {
                return .failure(.init("list_move needs id and position."))
            }
            let store = store
            do throws(ConfigurationError) {
                try store.moveSavedFilter(id: id, to: position, author: .mcp)
                return json(ControlCommand.savedFilterReports(store.snapshot, choice: nil).map(\.id))
            } catch {
                return .failure(.init(error.message))
            }

        case "list_remove":
            guard let id = arguments["id"] as? String else { return .failure(.init("list_remove needs an id.")) }
            let store = store
            do throws(ConfigurationError) {
                try store.removeSavedFilter(id: id, author: .mcp)
                return .success("Removed the list \(id). The configuration's history keeps it.")
            } catch {
                return .failure(.init(error.message))
            }

        default:
            return callShorthandTool(name, arguments) ?? callConfigurationTool(name, arguments) ?? callFileKindTool(name, arguments)
                ?? callRepositoryTool(name, arguments) ?? callSyncTool(name, arguments) ?? .failure(.init("There is no tool \(name)."))
        }
    }

    private func reportAfterChange(_ store: ConfigurationStore, id: String) -> Result<String, Failure> {
        guard let report = ControlCommand.savedFilterReports(store.snapshot, choice: try? index().get()).first(where: { $0.id == id }) else {
            return .failure(.init("The change was made, but the list \(id) could not be read back."))
        }
        var text = (try? json(report).get()) ?? ""
        if let problem = store.historyProblem { text += "\nThe change was made, but it was not kept as a version: \(problem)" }
        return .success(text)
    }

    /// The sort, grouping and columns a tool's arguments ask for: `sortLevels`, a list of `{by,
    /// direction}` (empty goes back to the default), `groupBy`, `groupOrder`, `groupsStartOpen`
    /// and `hiddenColumns`, a list of column names (empty shows every column).
    static func arrangementChange(_ arguments: [String: Any]) throws(ConfigurationError) -> ListArrangement.Change {
        var change = ListArrangement.Change()
        if let value = arguments["sortLevels"] {
            guard let items = value as? [Any] else {
                throw ConfigurationError("sortLevels is a list of {\"by\": key, \"direction\": \"descending\" or \"ascending\"}. Keys: \(ListArrangement.sortKeyList).")
            }
            var levels: [ListSortLevel] = []
            for item in items {
                guard let object = item as? [String: Any], let by = object["by"] as? String else {
                    throw ConfigurationError("Each sort level is {\"by\": key, \"direction\": \"descending\" or \"ascending\"}. Keys: \(ListArrangement.sortKeyList).")
                }
                levels.append(try ListArrangement.sortLevel(by: by, direction: object["direction"] as? String))
            }
            change.sortLevels = levels
        }
        if let text = arguments["groupBy"] as? String { change.groupBy = try ListArrangement.groupKey(fromArgument: text) }
        if let text = arguments["groupOrder"] as? String { change.groupOrder = try ListArrangement.groupOrder(fromArgument: text) }
        if let open = arguments["groupsStartOpen"] as? Bool { change.groupsStartOpen = open }
        if let value = arguments["hiddenColumns"] {
            guard let names = value as? [String] else {
                throw ConfigurationError("hiddenColumns is a list of column names, such as [\"size\", \"statusAndMerge\"]. Columns: \(PullRequestTableColumn.turnedOffNames). An empty list shows every column.")
            }
            change.hiddenColumns = try ListArrangement.hiddenColumns(named: names)
        }
        return change
    }

    /// The sort, grouping and column arguments' schemas, built from the types so they cannot
    /// drift.
    static var arrangementProperties: [String: Any] { [
        "sortLevels": [
            "type": "array",
            "description": "Sort levels, first to last; later levels break ties. An empty list goes back to the default, \(ListArrangement.fallbackWords). Keys: \(ListArrangement.sortKeyExplanation).",
            "items": [
                "type": "object", "required": ["by"], "additionalProperties": false,
                "properties": [
                    "by": ["type": "string", "enum": ListSortKey.allCases.map(\.rawValue)],
                    "direction": ["type": "string", "enum": ListSortDirection.allCases.map(\.rawValue), "default": ListSortKey.defaultDirection.rawValue,
                                  "description": "descending puts the newest, the largest or the most urgent on top."],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
        "groupBy": ["type": "string", "enum": ListGroupKey.allCases.map(\.rawValue), "description": "What the list is grouped by. none stops grouping it."],
        "groupOrder": ["type": "string", "enum": ListGroupOrder.allCases.map(\.rawValue),
                       "description": "How the groups are put in order. \(ListArrangement.groupOrderExplanation). name is the group's name, count the most pull requests first. Changing groupBy keeps the order when it fits, and otherwise takes the default."],
        "groupsStartOpen": ["type": "boolean", "description": "Whether the groups start open. A person can still open and close each one in the window."],
        "hiddenColumns": [
            "type": "array",
            "items": ["type": "string", "enum": PullRequestTableColumn.canBeTurnedOff.map(\.rawValue)] as [String: Any],
            "description": "The columns of the list's table to turn off, all of them: the ones left out show. An empty list shows every column. The Pull Request column always shows. Columns: \(ListArrangement.columnExplanation).",
        ] as [String: Any],
    ] }

    /// Reads a filter from a tool's arguments through the same checks a file gets.
    static func filter(from object: Any) -> Result<PullRequestFilter, Failure> {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return .failure(.init("filter must be an object with sets, such as {\"sets\": [{\"conditions\": [...]}]}."))
        }
        return ControlCommand.parseFilter(String(decoding: data, as: UTF8.self))
    }

    private func json(_ value: some Encodable) -> Result<String, Failure> {
        do {
            return .success(String(decoding: try PRInspectorJSON.encoder().encode(value), as: UTF8.self))
        } catch {
            return .failure(.init("Could not encode the result: \(error)"))
        }
    }

    // MARK: Tool list

    /// The filter's input schema, the same shape as `schemas/lists.schema.json`.
    static var filterSchema: [String: Any] { [
        "type": "object",
        "description": "Sets joined by OR. A set is conditions joined by AND. No sets match every open pull request.",
        "required": ["sets"],
        "additionalProperties": false,
        "properties": [
            "sets": [
                "type": "array",
                "items": [
                    "type": "object", "required": ["conditions"], "additionalProperties": false,
                    "properties": [
                        "conditions": [
                            "type": "array",
                            "items": [
                                "type": "object", "required": ["field", "values"], "additionalProperties": false,
                                "properties": [
                                    "field": ["type": "string", "enum": FilterField.allCases.map(\.rawValue)],
                                    "operator": ["type": "string", "enum": FilterOperator.allCases.map(\.rawValue), "default": "is"],
                                    "values": [
                                        "type": "array", "minItems": 1, "items": ["type": "string"],
                                        "description": "Alternatives. " + FilterValues.description,
                                    ] as [String: Any],
                                ] as [String: Any],
                            ] as [String: Any],
                        ] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ] }

    static var descriptionSchema: [String: Any] {
        ["type": "string", "description": "One line shown quietly under the list's name. An empty string removes it."]
    }

    static var tools: [Tool] { configurationTools + [
        Tool(name: "lists_list",
             description: "Every list in the navigation list's order, Pull Requests first: id, name, description, the filter in plain words and as JSON, its sort levels, grouping and the columns it turns off as JSON and in plain words, and how many open pull requests match, by status.",
             inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
        Tool(name: "list_show",
             description: "One list by id, with its conditions, description, sort, grouping, the columns it turns off, and counts.",
             inputSchema: ["type": "object", "required": ["id"], "properties": ["id": ["type": "string"]]], readOnly: true),
        Tool(name: "filter_evaluate",
             description: "Run a list's filter by id, or a filter not saved as a list yet, over the open pull requests: the plain-words summary, \"7 of 218 match\" with the count by status, and the matches.",
             inputSchema: ["type": "object", "properties": [
                "id": ["type": "string", "description": "A list's id. Give this or filter."],
                "filter": filterSchema,
                "limit": ["type": "integer", "minimum": 0, "default": 50, "description": "At most this many matches in the answer."],
             ] as [String: Any]], readOnly: true),
        Tool(name: "list_add",
             description: "Add a list, last or at a position (1 is first after Pull Requests), optionally with a description, sort levels, a grouping and columns turned off.",
             inputSchema: ["type": "object", "required": ["id", "name", "filter"], "properties": [
                "id": ["type": "string", "pattern": "^[a-z0-9][a-z0-9-]*$", "description": "Lowercase letters, digits and hyphens."],
                "name": ["type": "string", "minLength": 1],
                "filter": filterSchema,
                "position": ["type": "integer", "minimum": 1],
                "description": descriptionSchema,
             ].merging(arrangementProperties) { $1 } as [String: Any]], readOnly: false),
        Tool(name: "list_change",
             description: "Change a list's name, id, filter, description, sort levels, grouping or the columns it turns off. Only the fields given change. Pull Requests (id \(SavedFilter.pullRequestsID)), the first row, is built in: only its sortLevels, groupBy, groupOrder, groupsStartOpen and hiddenColumns can change.",
             inputSchema: ["type": "object", "required": ["id"], "properties": [
                "id": ["type": "string", "description": "The list to change."],
                "newId": ["type": "string", "pattern": "^[a-z0-9][a-z0-9-]*$"],
                "name": ["type": "string", "minLength": 1],
                "filter": filterSchema,
                "description": descriptionSchema,
             ].merging(arrangementProperties) { $1 } as [String: Any]], readOnly: false),
        Tool(name: "list_move",
             description: "Move a list to a position: 1 is first after Pull Requests. Returns the new order.",
             inputSchema: ["type": "object", "required": ["id", "position"], "properties": [
                "id": ["type": "string"], "position": ["type": "integer", "minimum": 1],
             ] as [String: Any]], readOnly: false),
        Tool(name: "list_remove",
             description: "Remove a list. The configuration's history keeps it, so it can be restored.",
             inputSchema: ["type": "object", "required": ["id"], "properties": ["id": ["type": "string"]]], readOnly: false),
    ] + shorthandTools + repositoryTools + fileKindTools + syncTools }
}
