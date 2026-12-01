import Foundation
import PRInspectorCore

/// `configuration-guide` and MCP's `configuration_guide`: everything an agent needs to configure
/// the app with this tool alone. Where the folder is, each file, the filter language with every
/// field, operator and value, the sort and grouping keys, the columns a list can turn off, the
/// general settings, which command and tool changes each thing, and one worked example.
///
/// Every list of names and values in it is built from the types the app and the validator use
/// (`FilterField`, `FilterValues`, `ListSortKey`, `ListGroupKey`, `PullRequestTableColumn`,
/// `ConfigurationStore.settingDescriptions` and the rest), so a new field or value shows here without anyone editing this file. The plain
/// text is drawn from the same value `--json` prints.
struct ConfigurationGuide: Codable, Equatable {
    struct File: Codable, Equatable {
        var name: String
        var holds: String
        /// The commands that change it, as `pr-inspector-ctl` takes them. Empty for one that is
        /// not configuration.
        var changedWith: [String]
    }

    struct Value: Codable, Equatable {
        var value: String
        var meaning: String
    }

    struct Field: Codable, Equatable {
        var field: String
        /// The field's name in the window's filter editor.
        var title: String
        /// The values it takes, when they are fixed words.
        var values: [Value]?
        /// What a value is, when the field takes names instead.
        var valueForm: String?
        var example: String
    }

    struct Operator: Codable, Equatable {
        var `operator`: String
        var meaning: String
    }

    struct FilterLanguage: Codable, Equatable {
        var shape: String
        var example: String
        var operators: [Operator]
        var defaultOperator: String
        var fields: [Field]
    }

    struct SortKey: Codable, Equatable {
        var key: String
        var title: String
        var meaning: String
        var descending: String
        var ascending: String
    }

    struct Sorting: Codable, Equatable {
        var shape: String
        var keys: [SortKey]
        var directions: [String]
        var defaultDirection: String
        var withNoLevels: String
    }

    struct GroupKey: Codable, Equatable {
        var key: String
        var title: String
        /// The orders its groups can take. Empty for none.
        var orders: [String]
        var defaultOrder: String?
    }

    struct GroupOrder: Codable, Equatable {
        var order: String
        var title: String
        var meaning: String
    }

    struct Grouping: Codable, Equatable {
        var shape: String
        var keys: [GroupKey]
        var orders: [GroupOrder]
        var startsOpenByDefault: Bool
    }

    struct Column: Codable, Equatable {
        var column: String
        /// The column's title in the table's header.
        var title: String
        var canBeTurnedOff: Bool
    }

    struct Columns: Codable, Equatable {
        var shape: String
        var columns: [Column]
    }

    struct ShorthandKind: Codable, Equatable {
        var kind: String
        var `for`: String
    }

    /// One thing a person may ask for, and how to do it.
    struct Task: Codable, Equatable {
        var what: String
        var command: String
        /// Nil where there is no tool.
        var mcpTool: String?
    }

    struct Step: Codable, Equatable {
        var what: String
        /// The arguments after `pr-inspector-ctl`.
        var arguments: [String]
        var mcpTool: String
        /// The tool's arguments, as JSON.
        var mcpArguments: String
    }

    var title: String
    var folder: String
    var about: [String]
    var files: [File]
    var lists: [String]
    /// How to go from the placeholder pull requests to real ones from GitHub.
    var realPullRequests: [String]
    var filterLanguage: FilterLanguage
    var sorting: Sorting
    var grouping: Grouping
    var columns: Columns
    var settings: [ConfigurationStore.SettingDescription]
    var shorthandKinds: [ShorthandKind]
    /// The Size column's breakdowns and the kinds of file: how they work, in a few sentences.
    var sizeBreakdowns: [String]
    /// The kinds of file and breakdowns that ship, as a missing `file-kinds.json` means them.
    var shippedFileKinds: FileKindsFile
    var tasks: [Task]
    var example: [Step]

    // MARK: Building it

    static func make(folder: URL) -> ConfigurationGuide {
        let ctl = ControlCommand.name
        let fields = FilterField.allCases.map { field -> Field in
            if let fixed = FilterValues.fixed(for: field) {
                return Field(field: field.rawValue, title: field.name,
                             values: fixed.map { Value(value: $0, meaning: FilterValues.meaning(of: $0, for: field) ?? $0) },
                             valueForm: nil, example: fixed[0])
            }
            let form = field.openValueForm
            return Field(field: field.rawValue, title: field.name, values: nil, valueForm: form?.form, example: form?.example ?? "")
        }
        let operators = FilterOperator.allCases.map { op in
            Operator(operator: op.rawValue, meaning: op == .is
                     ? "the pull request has one of the values"
                     : "the pull request has none of the values")
        }
        let sortKeys = ListSortKey.allCases.map {
            SortKey(key: $0.rawValue, title: $0.title, meaning: $0.meaning,
                    descending: $0.words(.descending), ascending: $0.words(.ascending))
        }
        let groupKeys = ListGroupKey.allCases.map {
            GroupKey(key: $0.rawValue, title: $0.title, orders: $0.orders.map(\.rawValue),
                     defaultOrder: $0 == .none ? nil : $0.defaultOrder.rawValue)
        }
        let groupOrders = ListGroupOrder.allCases.map { order in
            let onlyFor = ListGroupKey.allCases.filter { $0.orders.contains(order) }
            let limit = onlyFor.count == 1 ? " Only for grouping by \(onlyFor[0].rawValue)." : ""
            return GroupOrder(order: order.rawValue, title: order.title, meaning: order.words + "." + limit)
        }

        return ConfigurationGuide(
            title: "PR Inspector: how to configure it",
            folder: folder.path,
            about: [
                "Everything that can be configured is a plain file in the configuration folder. The app watches the folder and applies a change as soon as a file is saved, so there is nothing to restart.",
                "Change the files with \(ctl) or its MCP tools, which check a change before writing it. Editing a file by hand also works. A file that does not validate is never applied: the app keeps the last version that worked and shows the problem. Run `\(ctl) config validate` after a hand edit.",
                "Every valid change is kept as a version in the folder's history, with who made it, so any change can be undone with `\(ctl) config restore`.",
                "Every command takes --config <folder> to use another folder.",
            ],
            files: [
                File(name: ConfigurationSettings.fileName,
                     holds: "The general settings, listed under General settings below. The repositories in Settings, Repositories are two of them: watchedRepositories, watched in full, and unwatchedRepositories, kept there with watching off.",
                     changedWith: ["config set <key> <value>", "repositories watch", "repositories unwatch", "repositories remove"]),
                File(name: ListsFile.fileName,
                     holds: "The lists, under lists, in the order the navigation list shows them, after the built-in Pull Requests row. Also pullRequestsList, the sort, grouping and columns of Pull Requests itself. A folder with no file uses two lists, \(ListsFile.defaults.lists.map { "\"\($0.name)\"" }.joined(separator: " and ")).",
                     changedWith: ["lists add", "lists change", "lists move", "lists remove"]),
                File(name: ShorthandsFile.fileName,
                     holds: "Short names the app draws in place of repositories, people and organizations, such as Web for acme/web. Display only: nothing sent to GitHub changes. Missing means none.",
                     changedWith: ["shorthands set", "shorthands remove"]),
                File(name: FileKindsFile.fileName,
                     holds: "The kinds of file, such as Tests and Docs, under kinds, in the order they are tried, each with an id, a name, an icon (an SF Symbol's name), an optional description and path patterns; displayOrder, the kinds' ids in the order the pull request window shows them; and the size breakdowns, under breakdowns, each an id, a name and its kinds. Missing means the shipped ones, listed under Size breakdowns below. Which breakdown shows is sizeBreakdown and sizeBreakdownByRepository in settings.json.",
                     changedWith: ["file-kinds set", "file-kinds remove", "size-breakdowns set", "size-breakdowns remove"]),
                File(name: "README.md",
                     holds: "An explanation of the folder for whoever opens it. Not configuration.",
                     changedWith: []),
            ],
            lists: [
                "A list is a row in the main window's navigation list, below Pull Requests. It shows the open pull requests its filter matches, in its sort and grouping.",
                "Each list has an id (lowercase letters, digits and hyphens, such as conflicts-in-api), a name, a filter, and optionally a description (one line shown quietly in the list's header), sort levels, a grouping and the columns of its table it turns off.",
                "Pull Requests is built in, with the id \(SavedFilter.pullRequestsID). It is always first and matches every open pull request. Only its sort, grouping and columns can change.",
                "A filter applies to the open pull requests in the index: the built-in placeholder pull requests, or the ones synced from GitHub, as the pullRequestSource setting says.",
                "Try a filter with `lists evaluate --filter <json>` before saving it as a list. It prints how many match and which.",
            ],
            realPullRequests: [
                "A new copy shows built-in placeholder pull requests. Real ones come from GitHub through the gh login on this Mac, and the app never asks for a token or stores one.",
                "1. Check the login: `\(ctl) sync check`, MCP: sync_check. When gh is missing or signed out, it says what the person must do, such as run `gh auth login` in Terminal. Signing in is the one step only the person can take.",
                "2. Optionally, watch whole repositories as well as the pull requests that involve the person: `\(ctl) repositories watch acme/api`, once for each, MCP: repository_watch. Or all at once with `\(ctl) config set watchedRepositories acme/api,acme/web`, MCP: setting_set.",
                "3. Switch the source: `\(ctl) config set pullRequestSource github`, MCP: setting_set. A running app starts syncing at once and again every syncIntervalSeconds.",
                "4. When the app is not running, sync from here: `\(ctl) sync run`, MCP: sync_run, which starts the sync in the background and answers at once. A first sync can take a few minutes. The app shows the result when it next starts. While the app is running with pullRequestSource github, sync run is refused, since the app syncs on its own.",
                "5. Follow it: `\(ctl) sync status`, MCP: sync_status. It uses no network.",
                "The synced pull requests are kept in the index, a cache in the index folder next to the configuration folder. Deleting it is always safe. Every command takes --index <folder> to use another.",
            ],
            filterLanguage: FilterLanguage(
                shape: "A filter is {\"sets\": [...]}. The sets are joined by OR: a pull request matches when any set matches. A set is {\"conditions\": [...]}, joined by AND: it matches when every condition does. A set with no conditions matches every pull request. A condition is {\"field\": ..., \"operator\": ..., \"values\": [...]}, and its values are alternatives. Sets do not nest. The fields status, merge, review and checks are a pull request's four states, each filtered, sorted and grouped by itself, such as merge conflicts and review approved. \(FilterValues.formerDescription)",
                example: exampleFilterJSON,
                operators: operators,
                defaultOperator: FilterOperator.is.rawValue,
                fields: fields),
            sorting: Sorting(
                shape: "sortLevels is a list of {\"by\": key, \"direction\": direction}, first to last. Later levels break the ties of earlier ones. On the command line: --sort checks,updated:ascending.",
                keys: sortKeys,
                directions: ListSortDirection.allCases.map(\.rawValue),
                defaultDirection: ListSortKey.defaultDirection.rawValue,
                withNoLevels: "With no sort levels a list is \(ListArrangement.fallbackWords), and after the last level ties go \(ListArrangement.fallbackWords). --sort none clears them."),
            grouping: Grouping(
                shape: "grouping is {\"by\": key, \"order\": order, \"startsOpen\": true or false}. On the command line: --group-by, --group-order and --groups-start open|closed.",
                keys: groupKeys, orders: groupOrders,
                startsOpenByDefault: ListGrouping(by: .repository).startsOpen),
            columns: Columns(
                shape: "hiddenColumns is a list of the columns of the list's table to turn off, such as [\"size\", \"statusAndMerge\"]. The rest show, and others take the room. Left out or empty, every column shows, as on a list saved before columns could be turned off. The Pull Request column always shows. In the window, a right-click on the table's header turns a column on or off. On the command line: --hidden-columns size,statusAndMerge, and --hidden-columns none shows every column.",
                columns: PullRequestTableColumn.allCases.map {
                    Column(column: $0.rawValue, title: $0.title, canBeTurnedOff: $0.canBeTurnedOff)
                }),
            settings: ConfigurationStore.settingDescriptions,
            shorthandKinds: PRInspectorCore.ShorthandKind.allCases.map { ShorthandKind(kind: $0.rawValue, for: $0.identityDescription) },
            sizeBreakdowns: [
                "The list's Size column shows each pull request's files and the lines added and removed as one total. A size breakdown adds a line for each of its kinds of file, with the kind's icon, then the sum under a rule. A kind with no files in a pull request has no line.",
                "Which breakdown shows is a setting: sizeBreakdown for every repository, and sizeBreakdownByRepository for repositories with their own. `\(ctl) size-breakdowns use <id> [--repository <owner/name>]` or MCP size_breakdown_use sets either. \(FileKindsFile.totalOnlyID), the default, shows the total alone.",
                FileKinds.standard.explanation + " The pull request window's tabs, the tab a folder opens on, and the totals in its Changes lens are the kinds of file too, in displayOrder: the kinds' ids it lists, then those it leaves out, in the order they are tried. A file without displayOrder shows them as \(FileKindsFile.shippedDisplayOrder.joined(separator: ", ")). The display order changes no file's kind. `\(ctl) file-kinds display-order` or MCP file_kinds_display_order sets it.",
                FileKinds.breakdownExplanation,
                MCPServer.patternWords,
                "To make a breakdown of your own: add its kinds with `\(ctl) file-kinds set` (a new kind goes first, so its paths are tried before the others'), then the breakdown with `\(ctl) size-breakdowns set`, then choose it with `\(ctl) size-breakdowns use`. Check patterns with `\(ctl) file-kinds match <path>...`. Or edit \(FileKindsFile.fileName) by hand: `\(ctl) file-kinds list --json` prints the whole file as it is, or the shipped one when it is missing, to start from.",
                "A breakdown shows once the index holds every changed file of a pull request; before then the Size column shows the total, and its tooltip says why.",
            ],
            shippedFileKinds: .defaults,
            tasks: tasks,
            example: example)
    }

    static let tasks: [Task] = [
        Task(what: "Read this guide", command: "configuration-guide [--json]", mcpTool: "configuration_guide"),
        Task(what: "See every setting, list, shorthand and problem", command: "config show [--json]", mcpTool: "configuration_show"),
        Task(what: "Change a general setting", command: "config set <key> <value>", mcpTool: "setting_set"),
        Task(what: "Check every file", command: "config validate", mcpTool: "configuration_validate"),
        Task(what: "Show every list, with counts", command: "lists list [--json]", mcpTool: "lists_list"),
        Task(what: "Show one list", command: "lists show <id> [--json]", mcpTool: "list_show"),
        Task(what: "Try a filter before saving it as a list", command: "lists evaluate --filter <json>", mcpTool: "filter_evaluate"),
        Task(what: "Add a list", command: "lists add <id> --name <name> --filter <json> [--description <text>] [--sort <levels>] [--group-by <key>] [--group-order <order>] [--groups-start open|closed] [--hidden-columns <columns>] [--position N]", mcpTool: "list_add"),
        Task(what: "Change a list's name, id, filter, description, sort, grouping or columns", command: "lists change <id> [--name <name>] [--new-id <id>] [--filter <json>] [list options]", mcpTool: "list_change"),
        Task(what: "Turn a list's columns off or on", command: "lists change <id> --hidden-columns <columns>|none", mcpTool: "list_change"),
        Task(what: "Change how Pull Requests is sorted or grouped, or its columns", command: "lists change \(SavedFilter.pullRequestsID) [--sort <levels>] [--group-by <key>] [--group-order <order>] [--groups-start open|closed] [--hidden-columns <columns>|none]", mcpTool: "list_change"),
        Task(what: "Move a list (1 is first after Pull Requests)", command: "lists move <id> <position>", mcpTool: "list_move"),
        Task(what: "Remove a list", command: "lists remove <id>", mcpTool: "list_remove"),
        Task(what: "List the shorthands", command: "shorthands list [--json]", mcpTool: "shorthands_list"),
        Task(what: "Set a shorthand", command: "shorthands set <kind> <for> <shorthand>", mcpTool: "shorthand_set"),
        Task(what: "Remove a shorthand", command: "shorthands remove <kind> <for>", mcpTool: "shorthand_remove"),
        Task(what: "List the repositories in Settings, Repositories, and which are watched in full", command: "repositories list [--json]", mcpTool: "repositories_list"),
        Task(what: "Watch a repository in full, adding it to Settings, Repositories", command: "repositories watch <owner/name>", mcpTool: "repository_watch"),
        Task(what: "Stop watching a repository in full, and keep it in Settings, Repositories", command: "repositories unwatch <owner/name>", mcpTool: "repository_watch"),
        Task(what: "Take a repository out of Settings, Repositories", command: "repositories remove <owner/name>", mcpTool: "repository_remove"),
        Task(what: "List the size breakdowns, and which is in use where", command: "size-breakdowns list [--json]", mcpTool: "size_breakdowns_list"),
        Task(what: "Show a size breakdown for every repository, or for one", command: "size-breakdowns use <id> [--repository <owner/name>]", mcpTool: "size_breakdown_use"),
        Task(what: "Make a repository show the size breakdown for every repository again", command: "size-breakdowns clear <owner/name>", mcpTool: "size_breakdown_clear"),
        Task(what: "Add or change a size breakdown", command: "size-breakdowns set <id> [--name <name>] [--kinds <id,id,...>] [--position N]", mcpTool: "size_breakdown_set"),
        Task(what: "Remove a size breakdown", command: "size-breakdowns remove <id>", mcpTool: "size_breakdown_remove"),
        Task(what: "List the kinds of file, or print file-kinds.json whole", command: "file-kinds list [--json]", mcpTool: "file_kinds_list"),
        Task(what: "Add or change a kind of file", command: "file-kinds set <id> [--name <name>] [--icon <symbol>] [--path <pattern>]... [--description <text>] [--position N]", mcpTool: "file_kind_set"),
        Task(what: "Remove a kind of file", command: "file-kinds remove <id>", mcpTool: "file_kind_remove"),
        Task(what: "Set the order the pull request window shows the kinds of file in", command: "file-kinds display-order <id,id,...> | --shipped", mcpTool: "file_kinds_display_order"),
        Task(what: "See which kind of file each path is", command: "file-kinds match <path>... [--breakdown <id>]", mcpTool: "file_kinds_match"),
        Task(what: "List the versions of the configuration, newest first", command: "config history [--limit N] [--json]", mcpTool: "configuration_versions_list"),
        Task(what: "See what a version changed", command: "config diff <version>", mcpTool: "configuration_version_diff"),
        Task(what: "Bring back the folder, or one file, as it was in a version", command: "config restore <version> [file]", mcpTool: "configuration_version_restore"),
        Task(what: "Check the gh login before reading from GitHub (two small requests; saves nothing)", command: "sync check", mcpTool: "sync_check"),
        Task(what: "Sync from GitHub now (uses the network; MCP starts it in the background)", command: "sync run", mcpTool: "sync_run"),
        Task(what: "See how the last sync went, or the one running (no network)", command: "sync status [--json]", mcpTool: "sync_status"),
    ]

    // MARK: The worked example

    static let exampleID = "conflicts-in-api"

    /// Pull requests in acme/api whose branch conflicts with its target.
    static var exampleFilter: PullRequestFilter {
        PullRequestFilter([
            FilterCondition(field: .merge, .is, values: [PullRequestStates.Merge.conflicts.rawValue]),
            FilterCondition(field: .repository, .is, values: ["acme/api"]),
        ])
    }

    static var exampleFilterJSON: String { compactJSON(exampleFilter) }

    static var example: [Step] {
        let filter = exampleFilterJSON
        let sort = [ListSortLevel(.checks), ListSortLevel(.updated, .ascending)]
        let sortArgument = sort.map { "\($0.by.rawValue)\($0.direction == ListSortKey.defaultDirection ? "" : ":\($0.direction.rawValue)")" }.joined(separator: ",")
        let sortJSON = compactJSON(sort)
        return [
            Step(what: "Try the filter: pull requests in acme/api whose branch conflicts with its target.",
                 arguments: ["lists", "evaluate", "--filter", filter, "--limit", "5"],
                 mcpTool: "filter_evaluate", mcpArguments: #"{"filter": \#(filter), "limit": 5}"#),
            Step(what: "Save it as a list, those with checks running first and then the oldest, grouped by author.",
                 arguments: ["lists", "add", exampleID, "--name", "Conflicts in api", "--filter", filter,
                             "--description", "What needs a rebase in acme/api", "--sort", sortArgument,
                             "--group-by", ListGroupKey.author.rawValue],
                 mcpTool: "list_add",
                 mcpArguments: #"{"id": "\#(exampleID)", "name": "Conflicts in api", "filter": \#(filter), "description": "What needs a rebase in acme/api", "sortLevels": \#(sortJSON), "groupBy": "\#(ListGroupKey.author.rawValue)"}"#),
            Step(what: "Check it: its count, its conditions, its sort and grouping.",
                 arguments: ["lists", "show", exampleID],
                 mcpTool: "list_show", mcpArguments: #"{"id": "\#(exampleID)"}"#),
        ]
    }

    static func compactJSON(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? encoder.encode(value)) ?? Data(), as: UTF8.self)
    }

    /// An argument as a shell reads it back: in single quotes when it holds anything but plain
    /// characters.
    static func shellQuoted(_ argument: String) -> String {
        if argument.wholeMatch(of: /[A-Za-z0-9_.,:\/@=-]+/) != nil { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    // MARK: Plain text

    var text: String {
        let ctl = ControlCommand.name
        var lines: [String] = [title, ""]
        func section(_ heading: String) { lines += ["", heading, String(repeating: "-", count: heading.count)] }
        func item(_ text: String, indent: String = "  ") { lines.append(indent + text) }

        lines += about
        section("Configuration folder")
        item(folder)

        section("Files")
        let width = (files.map(\.name.count).max() ?? 0) + 2
        for file in files {
            item(file.name.padding(toLength: width, withPad: " ", startingAt: 0) + file.holds)
            if !file.changedWith.isEmpty {
                item(String(repeating: " ", count: width) + "Changed with: " + file.changedWith.map { "\(ctl) \($0)" }.joined(separator: ", "))
            }
        }

        section("Lists (\(ListsFile.fileName))")
        lines += lists.map { "- " + $0 }

        section("Real pull requests from GitHub")
        lines += realPullRequests

        section("Filter language")
        lines.append(filterLanguage.shape)
        lines.append("Example: " + filterLanguage.example)
        lines.append("Operators (\(filterLanguage.defaultOperator) when left out):")
        for op in filterLanguage.operators { item("\(op.operator): \(op.meaning)") }
        lines.append("Fields:")
        for field in filterLanguage.fields {
            item("\(field.field) (\(field.title))")
            if let values = field.values {
                for value in values { item("\(value.value): \(value.meaning)", indent: "      ") }
            } else if let form = field.valueForm {
                item("A value is \(form). Example: \(field.example)", indent: "      ")
            }
        }

        section("Sort")
        lines.append(sorting.shape)
        lines.append("Keys:")
        for key in sorting.keys {
            item("\(key.key) (\(key.title)): \(key.meaning). descending is \(key.descending), ascending \(key.ascending).")
        }
        lines.append("Directions: \(sorting.directions.joined(separator: ", ")). Default: \(sorting.defaultDirection).")
        lines.append(sorting.withNoLevels)

        section("Grouping")
        lines.append(grouping.shape)
        lines.append("Keys:")
        for key in grouping.keys {
            if key.orders.isEmpty {
                item("\(key.key): not grouped.")
            } else {
                item("\(key.key) (\(key.title)): orders \(key.orders.joined(separator: ", ")). Default order: \(key.defaultOrder ?? "").")
            }
        }
        lines.append("Orders:")
        for order in grouping.orders { item("\(order.order) (\(order.title)): \(order.meaning)") }
        lines.append("startsOpen is \(grouping.startsOpenByDefault) by default. A person can still open and close each group in the window.")

        section("Columns")
        lines.append(columns.shape)
        lines.append("Columns, in the table's order:")
        for column in columns.columns {
            item("\(column.column) (\(column.title))" + (column.canBeTurnedOff ? "" : ": always shows."))
        }

        section("General settings (\(ConfigurationSettings.fileName))")
        lines.append("Change one with `\(ctl) config set <key> <value>`. A key left out of the file takes its default.")
        for setting in settings {
            item("\(setting.key): \(setting.meaning)")
            let takes = setting.values.map { "Values: " + $0.joined(separator: ", ") + "." } ?? setting.form.map { "A value is " + $0 + "." } ?? ""
            item("\(takes) Default: \(setting.defaultValue.isEmpty ? "none" : setting.defaultValue).", indent: "      ")
        }

        if !settings.contains(where: { $0.key.hasPrefix("experiments.") }) {
            item("experiments: features being tried, each off by default. There are none right now.")
        }

        section("Shorthands (\(ShorthandsFile.fileName))")
        lines.append("A shorthand is {kind, for, shorthand}. Kinds:")
        for kind in shorthandKinds { item("\(kind.kind): for is \(kind.for)") }
        lines.append("Example: \(ctl) shorthands set repository acme/web Web")

        section("Size breakdowns and kinds of file (\(FileKindsFile.fileName))")
        lines += sizeBreakdowns
        lines.append("Shipped kinds of file, in the order they are tried:")
        for kind in shippedFileKinds.kinds {
            item("\(kind.id) (\(kind.name), icon \(kind.icon)): \(kind.description ?? "")")
            item(kind.paths.isEmpty ? "No paths: the files no other kind matches." : "Paths: " + kind.paths.joined(separator: "  "), indent: "      ")
        }
        lines.append("Shipped display order: " + (shippedFileKinds.displayOrder ?? FileKindsFile.shippedDisplayOrder).joined(separator: ", ") + ".")
        lines.append("Shipped size breakdowns:")
        for breakdown in shippedFileKinds.breakdowns {
            item("\(breakdown.id) (\(breakdown.name)): " + (breakdown.kinds.isEmpty ? "the total alone." : "a line each for " + breakdown.kinds.joined(separator: ", ") + ", then the sum."))
        }

        section("What changes what")
        for task in tasks {
            item(task.what)
            item("\(ctl) \(task.command)" + (task.mcpTool.map { "   MCP: \($0)" } ?? "   (no MCP tool)"), indent: "      ")
        }

        section("Worked example: add a list")
        for (number, step) in example.enumerated() {
            lines.append("\(number + 1). \(step.what)")
            item(([ctl] + step.arguments.map(Self.shellQuoted)).joined(separator: " "), indent: "     ")
            item("MCP: \(step.mcpTool) \(step.mcpArguments)", indent: "     ")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension ControlCommand {
    static let configurationGuideHelp = """
        \(name) configuration-guide [--json] [--config <folder>]

        Start here. Prints what an agent or a person needs to configure PR Inspector with this
        tool alone: where the configuration folder is, each file and what it holds, every filter
        field with its operators and values, the sort and grouping keys, the columns a list can
        turn off, the general settings with their values, which command or MCP tool changes each
        thing, and a worked example of adding a list. It reads nothing from the folder and
        changes nothing.

        Options:
          --json              Print the same as JSON.
          --config <folder>   Name this folder in the guide instead of the app's.
        """

    static func configurationGuide(_ arguments: [String], folder: URL) -> ControlCommandResult {
        if arguments.contains("--help") || arguments.contains("-h") { return .success(configurationGuideHelp + "\n") }
        if let unknown = arguments.first(where: { $0 != "--json" }) {
            return .failure("Unknown option: \(unknown).\n\n\(configurationGuideHelp)\n", exitCode: 2)
        }
        let guide = ConfigurationGuide.make(folder: folder)
        return arguments.contains("--json") ? encodeJSON(guide) : .success(guide.text)
    }
}
