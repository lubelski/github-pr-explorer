import Foundation
import PRInspectorCore

/// `repositories`: read and change the repositories Settings, Repositories lists, and which of
/// them are watched in full: `watchedRepositories` and `unwatchedRepositories` in
/// `settings.json`. The same changes Settings makes, through the same store, recorded in the
/// folder's history as made by "ctl".
extension ControlCommand {
    static let repositoriesHelp = """
        \(name) repositories <command> [--config <folder>]

        The repositories in Settings, Repositories. A watched repository has every open pull
        request in it fetched, besides the ones that involve you. One kept with watching off
        stays in the list, with only the pull requests that involve you fetched, as for any
        other repository. Its shorthand and its own size breakdown are kept elsewhere
        (`shorthands`, `size-breakdowns`) and are shown here too.

        Commands:
          repositories list [--json]        Each repository: watched or not, its shorthand and
                                            its own size breakdown, if it has them.
          repositories watch <owner/name>   Watch it in full. Adds it when it is not listed.
          repositories unwatch <owner/name> Stop watching it in full, and keep it listed. Adds
                                            it, not watched, when it is not listed.
          repositories remove <owner/name>  Take it out of the list. Its shorthand and its own
                                            size breakdown stay.

        They are watchedRepositories and unwatchedRepositories in settings.json, which
        `config set` also changes. A repository in both is watched.

        Examples:
          \(name) repositories watch acme/api
          \(name) repositories unwatch acme/docs
          \(name) repositories remove acme/docs
        """

    static func repositories(_ arguments: [String], folder: URL) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(repositoriesHelp + "\n", exitCode: 2) : .success(repositoriesHelp + "\n")
        }
        let rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return .success(repositoriesHelp + "\n") }
        let store = ConfigurationStore(folder: folder)
        switch command {
        case "list":
            let json = rest.contains("--json")
            if let unknown = rest.first(where: { $0 != "--json" }) {
                return .failure("Unknown option: \(unknown).\n\n\(repositoriesHelp)\n", exitCode: 2)
            }
            let snapshot = currentSnapshot(store)
            let report = RepositoriesReport(snapshot)
            if json { return encodeJSON(report) }
            return .success(repositoryLines(report)
                + problemLines(snapshot.problems.filter { $0.file == ConfigurationSettings.fileName && $0.path.contains("atchedRepositories") }))
        case "watch", "unwatch", "remove":
            guard rest.count == 1 else {
                return .failure("repositories \(command) needs one repository written as owner/name, such as `repositories \(command) acme/api`.\n", exitCode: 2)
            }
            do throws(ConfigurationError) {
                let summary = command == "remove"
                    ? try store.removeRepository(rest[0], author: .commandLine)
                    : try store.setRepositoryWatched(rest[0], command == "watch", author: .commandLine)
                return .success(summary + ".\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }
        default:
            return .failure("Unknown command: repositories \(command).\n\n\(repositoriesHelp)\n", exitCode: 2)
        }
    }

    /// One line per repository, tab separated: the name, watched or not, then its shorthand and
    /// its own size breakdown when it has them.
    static func repositoryLines(_ report: RepositoriesReport) -> String {
        guard !report.repositories.isEmpty else {
            return "No repositories in Settings, Repositories. Only the pull requests that involve you are fetched.\n"
        }
        return report.repositories.map { repository in
            var line = "\(repository.name)\t\(repository.watched ? "watched" : "not watched")"
            if let shorthand = repository.shorthand { line += "\tshorthand \(shorthand)" }
            if let breakdown = repository.sizeBreakdown { line += "\tsize breakdown \(breakdown)" }
            return line + "\n"
        }.joined()
    }

    /// The repositories in Settings, Repositories, as `repositories list --json` and the MCP tool
    /// `repositories_list` give them.
    struct RepositoriesReport: Codable {
        struct Entry: Codable {
            var name: String
            var watched: Bool
            /// Its own shorthand in shorthands.json, if it has one.
            var shorthand: String?
            /// Its own size breakdown's id, if it has one.
            var sizeBreakdown: String?
        }
        var repositories: [Entry]

        init(_ snapshot: ConfigurationSnapshot) {
            repositories = RepositoryTable.rows(settings: snapshot.settings, shorthands: snapshot.shorthands, pullRequests: [])
                .map { Entry(name: $0.name, watched: $0.isWatched, shorthand: $0.shorthand, sizeBreakdown: $0.sizeBreakdown) }
        }
    }
}
