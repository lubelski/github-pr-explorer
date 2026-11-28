import Foundation
import GitHubPRExplorerCore

/// The star tools of `ctl mcp`: the same as `ctl stars list`, `add`, `remove` and `move`,
/// through the same store, with changes recorded as made by "MCP".
extension MCPServer {
    static var starTools: [Tool] {
        let kinds = StarKind.allCases.map(\.rawValue)
        let identity = "What is starred: owner/name for a repository, such as acme/api; a saved filter's id, such as needs-my-review, or everything."
        return [
            Tool(name: "stars_list",
                 description: "List every star in the favorites' order: repositories and saved filters in one list. A starred repository says whether watchedRepositories holds it, since starring does not change what is synced.",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "star_add",
                 description: "Star a repository or a saved filter, last or at a position (1 is first). Starring a thing already starred changes nothing.",
                 inputSchema: ["type": "object", "required": ["kind", "for"], "properties": [
                    "kind": ["type": "string", "enum": kinds],
                    "for": ["type": "string", "description": identity],
                    "position": ["type": "integer", "minimum": 1],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "star_remove",
                 description: "Take a star away. The repository or saved filter itself is unchanged, and the configuration's history keeps the star.",
                 inputSchema: ["type": "object", "required": ["kind", "for"], "properties": [
                    "kind": ["type": "string", "enum": kinds],
                    "for": ["type": "string", "description": identity],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "star_move",
                 description: "Move a star to a position in the favorites' order: 1 is first. Returns the new order.",
                 inputSchema: ["type": "object", "required": ["kind", "for", "position"], "properties": [
                    "kind": ["type": "string", "enum": kinds],
                    "for": ["type": "string", "description": identity],
                    "position": ["type": "integer", "minimum": 1],
                 ] as [String: Any]], readOnly: false),
        ]
    }

    /// Runs a star tool. Nil when `name` is not one.
    func callStarTool(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure>? {
        let store = ConfigurationStore(folder: folder)
        let kind = (arguments["kind"] as? String).flatMap(StarKind.init(rawValue:))
        let target = arguments["for"] as? String
        let kinds = StarKind.allCases.map(\.rawValue).joined(separator: ", ")
        func answer(_ action: () throws(ConfigurationError) -> String) -> Result<String, Failure> {
            do throws(ConfigurationError) {
                var text = try action() + "."
                if let problem = store.historyProblem { text += "\nThe change was made, but it was not kept as a version: \(problem)" }
                return .success(text)
            } catch {
                return .failure(.init(error.message))
            }
        }
        switch name {
        case "stars_list":
            do {
                let data = try GitHubPRExplorerJSON.encoder().encode(ControlCommand.StarsReport(ControlCommand.currentSnapshot(store)))
                return .success(String(decoding: data, as: UTF8.self))
            } catch {
                return .failure(.init("Could not encode the result: \(error)"))
            }
        case "star_add":
            guard let kind, let target else { return .failure(.init("star_add needs kind (\(kinds)) and for.")) }
            return answer { () throws(ConfigurationError) in
                try store.addStar(kind, target, at: arguments["position"] as? Int, author: .mcp)
            }
        case "star_remove":
            guard let kind, let target else { return .failure(.init("star_remove needs kind (\(kinds)) and for.")) }
            return answer { () throws(ConfigurationError) in try store.removeStar(kind, target, author: .mcp) }
        case "star_move":
            guard let kind, let target, let position = arguments["position"] as? Int else {
                return .failure(.init("star_move needs kind (\(kinds)), for and position."))
            }
            return answer { () throws(ConfigurationError) in
                let summary = try store.moveStar(kind, target, to: position, author: .mcp)
                let order = store.snapshot.stars.entries.map { "\($0.kind.rawValue) \($0.target)" }.joined(separator: ", ")
                return "\(summary). The order is now: \(order)"
            }
        default:
            return nil
        }
    }
}
