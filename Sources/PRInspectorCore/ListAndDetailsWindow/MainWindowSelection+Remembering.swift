import Foundation

// What the main window remembers across launches: the selection, under `Window.navigation` in
// `UserDefaults`.
//
// It is kept as `{"entries": [...]}`, a list of entries such as `filter:needs-my-review` and
// `pullRequest:PR_1`. Releases have kept that shape under that key since it was added, so a value
// written by an earlier release still reads.

extension MainWindowSelection {
    /// The value kept in `UserDefaults`: `{"entries":["filter:<list>","pullRequest:<id>"]}`.
    public var storedValue: String {
        var entries = ["filter:\(listID)"]
        if let pullRequestID { entries.append("pullRequest:\(pullRequestID)") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(Stored(entries: entries))).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// What the window opens on from what it remembered. Nil when nothing was remembered, or it
    /// cannot be read.
    ///
    /// Releases 0.23.0 and later write a list, then the pull request selected in it, if any.
    /// Releases 0.21.0 to 0.22.3 wrote the chain of what was selected in the navigation list
    /// and the columns after it, which also had Saved Filters, Repositories and People. Such a
    /// value opens this way:
    /// - a saved filter's list, chosen from the navigation list (`filter:<id>` first) or from
    ///   Saved Filters (`collection:savedFilters`, then `filter:<id>`), opens on that list;
    /// - anything else, such as Repositories or People themselves, a repository, a person, or
    ///   nothing selected, opens on Pull Requests;
    /// - the pull request selected in the chain stays selected.
    ///
    /// Until 2026-11-29 Pull Requests' id was `everything`, so `filter:everything` opens on Pull
    /// Requests, and `rewritten` keeps it as `filter:pull-requests`.
    public static func remembered(_ storedValue: String?) -> MainWindowSelection? {
        guard let storedValue, let stored = try? JSONDecoder().decode(Stored.self, from: Data(storedValue.utf8)) else { return nil }
        let entries = stored.entries
        func value(_ entry: String?, kind: String) -> String? {
            guard let entry, entry.hasPrefix(kind + ":") else { return nil }
            let value = String(entry.dropFirst(kind.count + 1))
            return value.isEmpty ? nil : value
        }
        var list = value(entries.first, kind: "filter")
            ?? (entries.first == "collection:savedFilters" ? value(entries.dropFirst().first, kind: "filter") : nil)
        if list == SavedFilter.earlierPullRequestsID { list = SavedFilter.pullRequestsID }
        let pullRequest = entries.lazy.compactMap { value($0, kind: "pullRequest") }.first
        return MainWindowSelection(listID: list ?? SavedFilter.pullRequestsID, pullRequestID: pullRequest)
    }

    /// What to keep in place of a remembered value written by an earlier release, such as a
    /// chain through Repositories: the selection it opens on, as this release writes it. Nil when
    /// the value is already that, or there is none.
    public static func rewritten(_ storedValue: String?) -> String? {
        guard storedValue != nil else { return nil }
        let opened = remembered(storedValue) ?? .pullRequests
        return opened.storedValue == storedValue ? nil : opened.storedValue
    }

    private struct Stored: Codable {
        var entries: [String]
    }
}
