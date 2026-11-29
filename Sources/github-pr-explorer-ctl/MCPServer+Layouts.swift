import Foundation
import GitHubPRExplorerCore

/// The layout tools of `ctl mcp`: the same as `ctl layouts`, through the same store, with
/// changes recorded as made by "MCP".
extension MCPServer {
    static var layoutTools: [Tool] {
        let id: [String: Any] = ["type": "string", "description": "A layout's id, such as decision-first."]
        return [
            Tool(name: "layouts_list",
                 description: "List every page layout by name: id, name, file, its shape (\"1 tab, 7 blocks\") and which is the default. No layout is special: the ones that ship with the app can be changed and deleted like any other.",
                 inputSchema: ["type": "object", "properties": [String: Any]()], readOnly: true),
            Tool(name: "layout_show",
                 description: "One layout as its JSON file holds it: tabs, columns at relative widths, and blocks with their sizes.",
                 inputSchema: ["type": "object", "required": ["id"], "properties": ["id": id]], readOnly: true),
            Tool(name: "layout_rename",
                 description: "Give a layout a new name. Its id and file stay.",
                 inputSchema: ["type": "object", "required": ["id", "name"], "properties": [
                    "id": id, "name": ["type": "string", "minLength": 1],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "layout_duplicate",
                 description: "Copy a layout to a new file. The copy is named after the original with \" copy\" unless a name is given.",
                 inputSchema: ["type": "object", "required": ["id"], "properties": [
                    "id": id,
                    "newId": ["type": "string", "pattern": "^[a-z0-9][a-z0-9-]*$", "description": "Lowercase letters, digits and hyphens. Made from the original's id when left out."],
                    "name": ["type": "string", "minLength": 1],
                 ] as [String: Any]], readOnly: false),
            Tool(name: "layout_delete",
                 description: "Delete a layout. The configuration's history keeps it. When it was the default, the first layout left by name becomes the default.",
                 inputSchema: ["type": "object", "required": ["id"], "properties": ["id": id]], readOnly: false),
            Tool(name: "layout_set_default",
                 description: "Make a layout the default one, marked Default in Settings, Layouts.",
                 inputSchema: ["type": "object", "required": ["id"], "properties": ["id": id]], readOnly: false),
            Tool(name: "layouts_restore_defaults",
                 description: "Add back the layouts that ship with the app. Nothing is overwritten: a missing one is added, an unchanged one is left alone, and a changed one is kept under a new id and name while the default is added under its own. One version in history.",
                 inputSchema: ["type": "object", "properties": [
                    "dryRun": ["type": "boolean", "default": false, "description": "Say what would happen and change nothing."],
                 ] as [String: Any]], readOnly: false),
        ]
    }

    /// Runs a layout tool. Nil when `name` is not one.
    func callLayoutTool(_ name: String, _ arguments: [String: Any]) -> Result<String, Failure>? {
        let store = ConfigurationStore(folder: folder)
        func answer(_ text: String) -> Result<String, Failure> {
            .success(text + (store.historyProblem.map { "\nThe change was made, but it was not kept as a version: \($0)" } ?? ""))
        }
        func layoutID() -> String? { arguments["id"] as? String }
        switch name {
        case "layouts_list":
            let report = ControlCommand.report(store)
            return encode(report.layouts)
        case "layout_show":
            guard let id = layoutID() else { return .failure(.init("layout_show needs an id.")) }
            let snapshot = store.exists ? store.reload() : .builtIn
            guard let entry = snapshot.entry(id: id) else {
                return .failure(.init(ControlCommand.noLayout(id, snapshot).trimmingCharacters(in: .newlines)))
            }
            guard let data = try? entry.layout.encoded() else { return .failure(.init("Could not encode the layout.")) }
            return .success(String(decoding: data, as: UTF8.self))
        case "layout_rename":
            guard let id = layoutID(), let newName = arguments["name"] as? String else {
                return .failure(.init("layout_rename needs id and name."))
            }
            do throws(ConfigurationError) {
                return answer(try store.renameLayout(id: id, to: newName, author: .mcp) + ".")
            } catch {
                return .failure(.init(error.message))
            }
        case "layout_duplicate":
            guard let id = layoutID() else { return .failure(.init("layout_duplicate needs an id.")) }
            do throws(ConfigurationError) {
                let entry = try store.duplicateLayout(id: id, as: arguments["newId"] as? String, name: arguments["name"] as? String, author: .mcp)
                return answer("Wrote \(entry.file) as \u{201C}\(entry.layout.name)\u{201D}, id \(entry.id).")
            } catch {
                return .failure(.init(error.message))
            }
        case "layout_delete":
            guard let id = layoutID() else { return .failure(.init("layout_delete needs an id.")) }
            do throws(ConfigurationError) {
                return answer(try store.deleteLayout(id: id, author: .mcp) + ". The configuration's history keeps it.")
            } catch {
                return .failure(.init(error.message))
            }
        case "layout_set_default":
            guard let id = layoutID() else { return .failure(.init("layout_set_default needs an id.")) }
            do throws(ConfigurationError) {
                return answer(try store.set(key: "defaultLayout", value: id, author: .mcp) + ".")
            } catch {
                return .failure(.init(error.message))
            }
        case "layouts_restore_defaults":
            if arguments["dryRun"] as? Bool == true {
                guard store.exists else { return .success("No configuration folder yet. It starts with the default layouts.") }
                store.reload()
                return .success(ControlCommand.restoreText(store.defaultLayoutsRestorePlan()))
            }
            do throws(ConfigurationError) {
                let plan = try store.restoreDefaultLayouts(author: .mcp)
                return answer(plan.summary + ".\n" + ControlCommand.restoreText(plan))
            } catch {
                return .failure(.init(error.message))
            }
        default:
            return nil
        }
    }

    private func encode(_ value: some Encodable) -> Result<String, Failure> {
        do {
            return .success(String(decoding: try GitHubPRExplorerJSON.encoder().encode(value), as: UTF8.self))
        } catch {
            return .failure(.init("Could not encode the result: \(error)"))
        }
    }
}
