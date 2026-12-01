import Foundation
import PRInspectorCore

/// The repository tools of `ctl mcp`: the same as `ctl repositories list`, `watch`, `unwatch`
/// and `remove`, through the same store, with changes recorded as made by "MCP".
extension MCPServer {
    static var repositoryTools: [Tool] {
        let repository = ["type": "string", "description": "A repository written as owner/name, such as acme/api."] as [String: Any]
        return [
            Tool(name: "repositories_list",
                 description: "The repositories in Settings, Repositories, as JSON: each with whether it is watched in full, and its shorthand and its own size breakdown when it has them. A watched repository has every open pull request fetched, besides the ones that involve the signed-in person.",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "repository_watch",
                 description: "Watch a repository in full, or with watch false, stop watching it and keep it in Settings, Repositories. Adds it when it is not there. Changes watchedRepositories and unwatchedRepositories in settings.json.",
                 inputSchema: ["type": "object", "required": ["repository"], "properties": [
                    "repository": repository,
                    "watch": ["type": "boolean", "default": true, "description": "false keeps it listed with watching off."],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "repository_remove",
                 description: "Take a repository out of Settings, Repositories: it is no longer watched in full. Its shorthand and its own size breakdown stay. The configuration's history keeps it.",
                 inputSchema: ["type": "object", "required": ["repository"], "properties": ["repository": repository] as [String: Any]], readOnly: false),
        ]
    }

    /// Runs a repository tool. Nil when `name` is not one.
    func callRepositoryTool(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure>? {
        let store = ConfigurationStore(folder: folder)
        func change(_ make: () throws(ConfigurationError) -> String) -> Result<String, Failure> {
            do throws(ConfigurationError) {
                var answer = try make() + "."
                if let problem = store.historyProblem { answer += "\nThe change was made, but it was not kept as a version: \(problem)" }
                return .success(answer)
            } catch {
                return .failure(.init(error.message))
            }
        }
        switch name {
        case "repositories_list":
            do {
                let data = try PRInspectorJSON.encoder().encode(ControlCommand.RepositoriesReport(ControlCommand.currentSnapshot(store)))
                return .success(String(decoding: data, as: UTF8.self))
            } catch {
                return .failure(.init("Could not encode the result: \(error)"))
            }
        case "repository_watch":
            guard let repository = arguments["repository"] as? String else { return .failure(.init("repository_watch needs repository.")) }
            let watch = arguments["watch"] as? Bool ?? true
            return change { () throws(ConfigurationError) in try store.setRepositoryWatched(repository, watch, author: .mcp) }
        case "repository_remove":
            guard let repository = arguments["repository"] as? String else { return .failure(.init("repository_remove needs repository.")) }
            return change { () throws(ConfigurationError) in try store.removeRepository(repository, author: .mcp) }
        default:
            return nil
        }
    }
}
