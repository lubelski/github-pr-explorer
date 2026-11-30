import Foundation
import GitHubPRExplorerCore

/// `stars`: read and change `stars.json`, what is starred, in the favorites' order. The same
/// file the star on a row of Saved Filters or Repositories and Settings, Saved Filters write. Every change is
/// recorded in the folder's history as made by "ctl". MCP's star tools call the same functions.
extension ControlCommand {
    static let starsHelp = """
        \(name) stars <command> [--config <folder>]

        A star marks a repository or a saved filter, and is the same everywhere in the app.
        The stars are one list, in the favorites' order. Starring a repository does not change
        what is synced: `\(name) config set watchedRepositories` does. A filter can test
        whether a repository is starred, with the field repositoryStarred.

        Commands:
          stars list [--json]                     Every star in order: position, kind, what it
                                                  is for, and a note when it names nothing.
          stars add <kind> <thing> [--position N] Star one, last or at a position. 1 is first.
          stars remove <kind> <thing>             Take a star away.
          stars move <kind> <thing> <position>    Move a star. 1 is first.

        Kinds: \(StarKind.allCases.map(\.rawValue).joined(separator: ", ")). A repository is written owner/name. A
        saved filter is its id, and Everything's id is everything.

        Examples:
          \(name) stars add repository acme/api
          \(name) stars add savedFilter needs-my-review
          \(name) stars move repository acme/api 1
          \(name) stars remove savedFilter needs-my-review
        """

    static func stars(_ arguments: [String], folder: URL) -> ControlCommandResult {
        guard let command = arguments.first, command != "--help", command != "-h" else {
            return arguments.isEmpty ? .failure(starsHelp + "\n", exitCode: 2) : .success(starsHelp + "\n")
        }
        var rest = Array(arguments.dropFirst())
        if rest.contains("--help") || rest.contains("-h") { return .success(starsHelp + "\n") }
        let store = ConfigurationStore(folder: folder)
        let kinds = StarKind.allCases.map(\.rawValue).joined(separator: " or ")
        func change(_ action: () throws(ConfigurationError) -> String) -> ControlCommandResult {
            do throws(ConfigurationError) {
                return .success(try action() + ".\n" + historyWarning(store))
            } catch {
                return .failure(error.message + "\n")
            }
        }
        switch command {
        case "list":
            let json = rest.contains("--json")
            if let unknown = rest.first(where: { $0 != "--json" }) {
                return .failure("Unknown option: \(unknown).\n\n\(starsHelp)\n", exitCode: 2)
            }
            let snapshot = currentSnapshot(store)
            if json { return encodeJSON(StarsReport(snapshot)) }
            return .success(starLines(snapshot) + problemLines(snapshot.problems.filter { $0.file == StarsFile.fileName }))
        case "add":
            var position: Int?
            if let flag = rest.firstIndex(of: "--position") {
                guard flag + 1 < rest.count, let number = Int(rest[flag + 1]) else {
                    return .failure("--position needs a number, 1 for first.\n", exitCode: 2)
                }
                position = number
                rest.removeSubrange(flag...flag + 1)
            }
            guard rest.count == 2, let kind = StarKind(rawValue: rest[0]) else {
                return .failure("stars add needs a kind (\(kinds)) and the thing, such as `stars add repository acme/api`.\n", exitCode: 2)
            }
            return change { () throws(ConfigurationError) in try store.addStar(kind, rest[1], at: position, author: .commandLine) }
        case "remove":
            guard rest.count == 2, let kind = StarKind(rawValue: rest[0]) else {
                return .failure("stars remove needs a kind (\(kinds)) and the thing, such as `stars remove repository acme/api`.\n", exitCode: 2)
            }
            return change { () throws(ConfigurationError) in try store.removeStar(kind, rest[1], author: .commandLine) }
        case "move":
            guard rest.count == 3, let kind = StarKind(rawValue: rest[0]), let position = Int(rest[2]) else {
                return .failure("stars move needs a kind (\(kinds)), the thing and a position, such as `stars move repository acme/api 1`.\n", exitCode: 2)
            }
            return change { () throws(ConfigurationError) in try store.moveStar(kind, rest[1], to: position, author: .commandLine) }
        default:
            return .failure("Unknown command: stars \(command).\n\n\(starsHelp)\n", exitCode: 2)
        }
    }

    /// One line per star, tab separated: position, kind, what it is for, and a note.
    static func starLines(_ snapshot: ConfigurationSnapshot) -> String {
        let report = StarsReport(snapshot)
        guard !report.stars.isEmpty else { return "No stars.\n" }
        return report.stars.map { star in
            "\(star.position)\t\(star.kind)\t\(star.for)" + (star.note.map { "\t\($0)" } ?? "") + "\n"
        }.joined()
    }

    /// What `stars list --json`, `config show --json` and MCP's `stars_list` give.
    struct StarsReport: Codable, Equatable {
        struct Entry: Codable, Equatable {
            /// 1 is first.
            var position: Int
            var kind: String
            var `for`: String
            /// A saved filter's name, when it is one that exists.
            var name: String?
            /// For a starred repository: whether `watchedRepositories` holds it. Nil otherwise.
            var watched: Bool?
            /// "no saved filter has this id" for a star on a saved filter that is gone.
            var note: String?
        }
        var stars: [Entry]

        init(_ snapshot: ConfigurationSnapshot) {
            let watched = Set(snapshot.settings.watchedRepositories.map { $0.lowercased() })
            stars = snapshot.stars.entries.enumerated().map { offset, star in
                switch star.kind {
                case .repository:
                    return Entry(position: offset + 1, kind: star.kind.rawValue, for: star.target,
                                 watched: watched.contains(star.target.lowercased()))
                case .savedFilter:
                    let saved = snapshot.filter(id: star.target)
                    return Entry(position: offset + 1, kind: star.kind.rawValue, for: star.target, name: saved?.name,
                                 note: saved == nil ? "no saved filter has this id" : nil)
                }
            }
        }
    }
}
