import Foundation
import PRInspectorCore

/// `lists`: list, show, evaluate, add, change, move and remove the lists of the main window's
/// navigation list, the same `lists.json` the window writes. MCP's list tools call the same
/// functions, so the two always agree.
extension ControlCommand {
    static let listsHelp = """
        \(name) lists <command> [--config <folder>] [--source mock|github]

        Lists are the rows of the main window's navigation list. Pull Requests, the first row,
        is built in with the id \(SavedFilter.pullRequestsID): it matches every open pull request,
        and only its sort, grouping and columns can change. The rest are in lists.json in the
        configuration folder, in their order. A list shows the open pull requests in the index
        that its filter matches.

        Commands:
          lists list [--json]                 One line per list: id, how many open pull
                                              requests match, name, and the filter in plain
                                              words.
          lists show <id> [--json]            One list: its name, conditions and count.
          lists evaluate <id> [--json] [--limit N]
          lists evaluate --filter <json> [--json] [--limit N]
                                              The count, the count by status, and the matching
                                              pull requests. With --filter, try a filter before
                                              saving it as a list.
          lists add <id> --name <name> --filter <json> [--position N] [list options]
                                              Add a list, last or at a position. 1 is first
                                              after Pull Requests.
          lists change <id> [--name <name>] [--new-id <id>] [--filter <json>] [list options]
                                              Change a list. Only what is given changes. For
                                              \(SavedFilter.pullRequestsID), only --sort, --group-by,
                                              --group-order, --groups-start and --hidden-columns.
          lists move <id> <position>          Move a list. 1 is first after Pull Requests.
          lists remove <id>                   Remove a list. History keeps it.

        List options:
          --description <text>                One line shown under the list's name. "" removes it.
          --sort <levels>                     Sort levels separated by commas, each a key with
                                              :descending (the default) or :ascending after it,
                                              such as merge,updated:ascending. Later levels
                                              break ties. none goes back to the default, \(ListArrangement.fallbackWords).
          --group-by <grouping>               \(ListGroupKey.allCases.map(\.rawValue).joined(separator: ", ")).
          --group-order <order>               How the groups are put in order: \(ListGroupOrder.allCases.map(\.rawValue).joined(separator: ", ")).
          --groups-start open|closed          Whether the groups start open.
          --hidden-columns <columns>          The columns of the list's table to turn off,
                                              separated by commas, such as size,statusAndMerge.
                                              The rest show. none shows every column. The Pull
                                              Request column always shows.

        Sort keys: \(ListArrangement.sortKeyExplanation).
        Group orders: \(ListArrangement.groupOrderExplanation). name is the group's name, count
        the most pull requests first.
        Columns that can be turned off: \(ListArrangement.columnExplanation).

        A list's filter is JSON in the one filter language: sets joined by OR, each holding
        conditions joined by AND. A condition is a field, "is" or "isNot", and values that are
        alternatives. Fields: \(FilterField.allCases.map(\.rawValue).joined(separator: ", ")).
        Status, merge, review and checks are a pull request's four states, each filtered by
        itself. configuration-guide lists every value.
        The schema is schemas/\(ListsFile.schemaFileName) in the app's repository.

        Examples:
          \(name) lists list
          \(name) lists evaluate --filter '{"sets": [{"conditions": [{"field": "merge", "values": ["conflicts"]}, {"field": "review", "values": ["approved"]}]}]}'
          \(name) lists add conflicts-in-api --name "Conflicts in api" --filter '{"sets": [{"conditions": [{"field": "merge", "values": ["conflicts"]}, {"field": "repository", "values": ["acme/api"]}]}]}'
          \(name) lists change conflicts-in-api --name "API conflicts"
          \(name) lists change conflicts-in-api --description "What needs a rebase in the API" --sort checks,updated:ascending
          \(name) lists change mine --group-by repository --group-order count --groups-start closed
          \(name) lists change mine --hidden-columns size,statusAndMerge
          \(name) lists change \(SavedFilter.pullRequestsID) --group-by status
          \(name) lists move conflicts-in-api 1
        """

    // MARK: Reports, shared with MCP

    /// One list as `lists list --json`, `lists show --json` and MCP give it.
    struct SavedFilterReport: Codable, Equatable {
        struct Counts: Codable, Equatable {
            var matching: Int
            var total: Int
            var byStatus: [String: Int]
            /// "7 of 218 match, 5 open · 2 draft"
            var text: String
        }
        var id: String
        var name: String
        /// 0 for Pull Requests, then 1, 2, ... for the lists.
        var position: Int
        /// True for Pull Requests, which is built in.
        var builtIn: Bool
        var summary: String
        var filter: PullRequestFilter
        /// One line shown under the list's name, or nil.
        var description: String?
        var sortLevels: [ListSortLevel]
        var grouping: ListGrouping
        /// The table's columns the list turns off, by name, in the table's order. Empty when
        /// every column shows.
        var hiddenColumns: [String]
        /// "Sorted by Status, draft first. Grouped by Repository, in name order, starting open.",
        /// then "Columns turned off: Size." when any are.
        var arrangement: String
        /// Missing when the index could not be read.
        var counts: Counts?
    }

    /// What `lists evaluate --json` and MCP's `filter_evaluate` give.
    struct FilterEvaluationReport: Codable, Equatable {
        struct Match: Codable, Equatable {
            var reference: String
            /// The four states, as `status`, `merge` (missing once merged or closed), `review` and
            /// the filter language's `checks` values, then all four in words.
            var status: String
            var merge: String?
            var review: String
            var reviewRequestedFromYou: Bool
            var checks: [String]
            var states: String
            var title: String

            init(_ pr: PullRequest, states: PullRequestStates) {
                reference = pr.reference.description
                status = states.status.rawValue
                merge = states.merge?.rawValue
                review = states.review.rawValue
                reviewRequestedFromYou = states.isReviewRequestedFromViewer
                checks = states.checks.values.map(\.rawValue)
                self.states = states.text
                title = pr.title
            }
        }
        var summary: String
        var counts: SavedFilterReport.Counts
        var matches: [Match]
        /// True when `limit` left some matches out.
        var truncated: Bool
    }

    static func counts(_ evaluation: FilterEvaluation) -> SavedFilterReport.Counts {
        .init(matching: evaluation.count, total: evaluation.total,
              byStatus: Dictionary(uniqueKeysWithValues: evaluation.byStatus.map { ($0.status.rawValue, $0.count) }),
              text: evaluation.text)
    }

    /// What a filter needs.
    static func context(_ choice: IndexChoice) -> FilterContext {
        FilterContext(viewer: choice.index.viewer)
    }

    static func savedFilterReports(_ snapshot: ConfigurationSnapshot, choice: IndexChoice?) -> [SavedFilterReport] {
        let context = choice.map { context($0) }
        return snapshot.filters.enumerated().map { position, saved in
            var counts: SavedFilterReport.Counts?
            if let choice, let context {
                counts = Self.counts(saved.evaluate(choice.index.allPullRequests, context: context))
            }
            return SavedFilterReport(id: saved.id, name: saved.name, position: position, builtIn: saved.isPullRequests,
                                     summary: saved.summary, filter: saved.filter,
                                     description: SavedFilter.cleanDescription(saved.description),
                                     sortLevels: saved.arrangement.sortLevels, grouping: saved.arrangement.grouping,
                                     hiddenColumns: saved.arrangement.hiddenColumnNames,
                                     arrangement: saved.arrangement.words, counts: counts)
        }
    }

    static func evaluationReport(_ filter: PullRequestFilter, choice: IndexChoice, limit: Int?) -> FilterEvaluationReport {
        let context = context(choice)
        let evaluation = SavedFilter(id: "evaluated", name: "", filter: filter).evaluate(choice.index.allPullRequests, context: context)
        let shown = limit.map { Array(evaluation.matches.prefix($0)) } ?? evaluation.matches
        return FilterEvaluationReport(
            summary: filter.summary, counts: counts(evaluation),
            matches: shown.map { .init($0, states: context.states($0)) },
            truncated: shown.count < evaluation.count)
    }

    /// The configuration as it stands, without creating the folder.
    static func currentSnapshot(_ store: ConfigurationStore) -> ConfigurationSnapshot {
        store.exists ? store.reload() : .builtIn
    }

    /// The list options, `--sort`, `--group-by`, `--group-order`, `--groups-start` and
    /// `--hidden-columns`, as a change.
    static func arrangementChange(_ options: FilterOptions) -> Result<ListArrangement.Change, ControlCommandResultError> {
        var change = ListArrangement.Change()
        do throws(ConfigurationError) {
            if let text = options.values["--sort"] { change.sortLevels = try ListArrangement.sortLevels(fromArgument: text) }
            if let text = options.values["--group-by"] { change.groupBy = try ListArrangement.groupKey(fromArgument: text) }
            if let text = options.values["--group-order"] { change.groupOrder = try ListArrangement.groupOrder(fromArgument: text) }
            if let text = options.values["--groups-start"] { change.groupsStartOpen = try ListArrangement.groupsStartOpen(fromArgument: text) }
            if let text = options.values["--hidden-columns"] { change.hiddenColumns = try ListArrangement.hiddenColumns(fromArgument: text) }
        } catch {
            return .failure(.init(error.message))
        }
        return .success(change)
    }

    static let listOptions: Set<String> = ["--description", "--sort", "--group-by", "--group-order", "--groups-start", "--hidden-columns"]

    /// A line of `lists list`: the filter in plain words, then the sort, the grouping, the
    /// columns turned off and the description where a list has any.
    static func listWords(_ report: SavedFilterReport) -> String {
        var words = report.summary
        if !report.sortLevels.isEmpty || report.grouping.isGrouped || !report.hiddenColumns.isEmpty { words += " " + report.arrangement }
        if let description = report.description { words += " Description: \u{201C}\(description)\u{201D}" }
        return words
    }

    /// Reads a filter given as JSON text, with a problem that says where.
    static func parseFilter(_ text: String) -> Result<PullRequestFilter, ControlCommandResultError> {
        do throws(ConfigurationFileError) {
            return .success(try PullRequestFilter.decode(Data(text.utf8), fileName: "the filter"))
        } catch {
            return .failure(.init(error.description))
        }
    }

    // MARK: lists

    static func lists(_ arguments: [String], folder: URL, index: () -> Result<IndexChoice, ControlCommandResultError>) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(listsHelp + "\n", exitCode: 2) : .success(listsHelp + "\n")
        }
        let rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return .success(listsHelp + "\n") }
        let options: FilterOptions
        switch FilterOptions.parse(rest, flags: ["--json"]) {
        case .success(let parsed): options = parsed
        case .failure(let error): return .failure(error.message + "\n", exitCode: 2)
        }
        let store = ConfigurationStore(folder: folder)
        let usage = "Run `\(name) lists --help` for the commands.\n"

        switch command {
        case "list":
            guard options.positional.isEmpty, options.unknown(allowed: ["--json"]) == nil else { return .failure(usage, exitCode: 2) }
            let choice = try? index().get()
            let reports = savedFilterReports(currentSnapshot(store), choice: choice)
            if options.flags.contains("--json") { return encodeJSON(reports) }
            let lines = reports.map { report in
                let count = report.counts.map { String($0.matching) } ?? "-"
                return "\(report.id)\t\(count)\t\(report.name)\t\(listWords(report))\n"
            }
            return .success(lines.joined() + problemLines(store.exists ? store.problems.filter { [ListsFile.fileName, ListsFile.earlierFileName].contains($0.file) } : []))

        case "show":
            guard options.positional.count == 1, options.unknown(allowed: ["--json"]) == nil else {
                return .failure("lists show needs one id, such as `lists show mine`.\n", exitCode: 2)
            }
            let snapshot = currentSnapshot(store)
            guard let report = savedFilterReports(snapshot, choice: try? index().get()).first(where: { $0.id == options.positional[0] }) else {
                return .failure(noFilter(options.positional[0], snapshot))
            }
            if options.flags.contains("--json") { return encodeJSON(report) }
            return .success(filterText(report))

        case "evaluate":
            guard options.unknown(allowed: ["--json", "--filter", "--limit"]) == nil else { return .failure(usage, exitCode: 2) }
            var limit: Int?
            if let text = options.values["--limit"] {
                guard let number = Int(text), number >= 0 else { return .failure("--limit needs a number.\n", exitCode: 2) }
                limit = number
            }
            let filter: PullRequestFilter
            if let text = options.values["--filter"] {
                guard options.positional.isEmpty else { return .failure("Give a list's id or --filter, not both.\n", exitCode: 2) }
                switch parseFilter(text) {
                case .success(let parsed): filter = parsed
                case .failure(let error): return .failure(error.message + "\n")
                }
            } else {
                guard options.positional.count == 1 else {
                    return .failure("lists evaluate needs a list's id or --filter <json>.\n", exitCode: 2)
                }
                let snapshot = currentSnapshot(store)
                guard let saved = snapshot.filter(id: options.positional[0]) else { return .failure(noFilter(options.positional[0], snapshot)) }
                filter = saved.filter
            }
            let choice: IndexChoice
            switch index() {
            case .success(let found): choice = found
            case .failure(let error): return .failure(error.message)
            }
            let report = evaluationReport(filter, choice: choice, limit: limit)
            if options.flags.contains("--json") { return encodeJSON(report) }
            var text = "\(report.summary)\n\(report.counts.text)\n"
            text += report.matches.map { "\($0.reference)\t\($0.states)\t\($0.title)\n" }.joined()
            if report.truncated { text += "… and \(report.counts.matching - report.matches.count) more\n" }
            return .success(text)

        case "add":
            guard options.positional.count == 1, options.unknown(allowed: listOptions.union(["--name", "--filter", "--position"])) == nil else {
                return .failure("lists add needs an id, --name and --filter. \(usage)", exitCode: 2)
            }
            guard let name = options.values["--name"] else { return .failure("lists add needs --name <name>.\n", exitCode: 2) }
            guard let filterText = options.values["--filter"] else { return .failure("lists add needs --filter <json>.\n", exitCode: 2) }
            let filter: PullRequestFilter
            switch parseFilter(filterText) {
            case .success(let parsed): filter = parsed
            case .failure(let error): return .failure(error.message + "\n")
            }
            var position: Int?
            if let text = options.values["--position"] {
                guard let number = Int(text) else { return .failure("--position needs a number, 1 for first after Pull Requests.\n", exitCode: 2) }
                position = number
            }
            var saved = SavedFilter(id: options.positional[0], name: name, filter: filter,
                                    description: SavedFilter.cleanDescription(options.values["--description"]))
            do throws(ConfigurationError) {
                switch arrangementChange(options) {
                case .success(let change): saved.arrangement = try change.applied(to: .standard)
                case .failure(let error): return .failure(error.message + "\n")
                }
                try store.addSavedFilter(saved, at: position, author: .commandLine)
                let arranged = saved.arrangement.isStandard ? "" : " \(saved.arrangement.words)"
                return .success("Added the list \(saved.name): \(saved.summary)\(arranged)\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }

        case "change":
            guard options.positional.count == 1,
                  options.unknown(allowed: listOptions.union(["--name", "--new-id", "--filter"])) == nil else {
                return .failure("lists change needs one id and what to change. \(usage)", exitCode: 2)
            }
            let change: ListArrangement.Change
            switch arrangementChange(options) {
            case .success(let parsed): change = parsed
            case .failure(let error): return .failure(error.message + "\n")
            }
            if options.positional[0] == SavedFilter.pullRequestsID {
                // Pull Requests is built in: its name, filter and description cannot change.
                if let refused = ["--name", "--new-id", "--filter", "--description"].first(where: { options.values[$0] != nil }) {
                    return .failure("Pull Requests is built in: only its sort, grouping and columns can change, not \(refused).\n")
                }
                guard !change.isEmpty else {
                    return .failure("Give Pull Requests a --sort, --group-by, --group-order, --groups-start or --hidden-columns to change.\n", exitCode: 2)
                }
                do throws(ConfigurationError) {
                    try store.changeListArrangement(id: SavedFilter.pullRequestsID, author: .commandLine) { (arrangement) throws(ConfigurationError) in
                        arrangement = try change.applied(to: arrangement)
                    }
                    let summary = (try? store.versions(limit: 1).first?.summary) ?? nil
                    return .success((summary ?? "Changed Pull Requests") + ".\n" + historyWarning(store))
                } catch {
                    return .failure(error.message + "\n")
                }
            }
            var filter: PullRequestFilter?
            if let text = options.values["--filter"] {
                switch parseFilter(text) {
                case .success(let parsed): filter = parsed
                case .failure(let error): return .failure(error.message + "\n")
                }
            }
            let name = options.values["--name"], newID = options.values["--new-id"], description = options.values["--description"]
            do throws(ConfigurationError) {
                // The new sort, grouping and columns are worked out from the list as it is,
                // before anything is written, so one that does not fit writes nothing.
                let current = currentSnapshot(store).savedFilters.first { $0.id == options.positional[0] }?.arrangement ?? .standard
                let arrangement = try change.applied(to: current)
                let changed = try store.changeSavedFilter(id: options.positional[0], author: .commandLine) { saved in
                    if let name { saved.name = name }
                    if let newID { saved.id = newID }
                    if let filter { saved.filter = filter }
                    if let description { saved.description = SavedFilter.cleanDescription(description) }
                    if !change.isEmpty { saved.arrangement = arrangement }
                }
                let summary = (try? store.versions(limit: 1).first?.summary) ?? nil
                return .success((summary ?? "Changed the list \(changed.name)") + ".\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }

        case "move":
            guard options.positional.count == 2, options.unknown(allowed: []) == nil, let position = Int(options.positional[1]) else {
                return .failure("lists move needs an id and a position, such as `lists move mine 1`.\n", exitCode: 2)
            }
            do throws(ConfigurationError) {
                try store.moveSavedFilter(id: options.positional[0], to: position, author: .commandLine)
                let order = store.snapshot.filters.map(\.name).joined(separator: ", ")
                return .success("The order is now: \(order).\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }

        case "remove":
            guard options.positional.count == 1, options.unknown(allowed: []) == nil else {
                return .failure("lists remove needs one id.\n", exitCode: 2)
            }
            do throws(ConfigurationError) {
                try store.removeSavedFilter(id: options.positional[0], author: .commandLine)
                return .success("Removed the list \(options.positional[0]). `\(name) config history` can bring it back.\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }

        default:
            return .failure("Unknown command: lists \(command).\n\n\(listsHelp)\n", exitCode: 2)
        }
    }

    static func noFilter(_ id: String, _ snapshot: ConfigurationSnapshot) -> String {
        "No list has the id \"\(id)\". Lists: \(snapshot.filters.map(\.id).joined(separator: ", ")).\n"
    }

    static func filterText(_ report: SavedFilterReport) -> String {
        var text = "\(report.id)  \(report.name)\n"
        text += report.builtIn ? "Built in, always first. Only its sort, grouping and columns can change.\n"
            : "Position \(report.position) after Pull Requests.\n"
        if let description = report.description { text += "Description: \(description)\n" }
        if let counts = report.counts { text += counts.text + "\n" }
        text += report.arrangement + "\n"
        text += "\n\(report.summary)\n"
        for (number, set) in report.filter.sets.enumerated() {
            text += number == 0 ? "\n" : "or\n"
            if set.conditions.isEmpty { text += "  (any pull request)\n" }
            for condition in set.conditions {
                text += "  \(condition.field.rawValue) \(condition.operator.rawValue) \(condition.values.joined(separator: ", "))\n"
            }
        }
        return text
    }
}

/// `--key value` options, flags with no value, and positional words.
struct FilterOptions {
    var positional: [String] = []
    var values: [String: String] = [:]
    var flags: Set<String> = []

    static func parse(_ arguments: [String], flags known: Set<String>) -> Result<FilterOptions, ControlCommand.ControlCommandResultError> {
        var options = FilterOptions()
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            if known.contains(argument) {
                options.flags.insert(argument)
            } else if argument.hasPrefix("--") {
                guard let value = iterator.next() else { return .failure(.init("\(argument) needs a value.")) }
                options.values[argument] = value
            } else {
                options.positional.append(argument)
            }
        }
        return .success(options)
    }

    /// The first option not in `allowed`, or nil.
    func unknown(allowed: Set<String>) -> String? {
        (Set(values.keys).union(flags)).subtracting(allowed).sorted().first
    }
}
