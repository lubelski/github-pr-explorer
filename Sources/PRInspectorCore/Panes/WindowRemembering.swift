import Foundation

// What the main window remembers across launches, and how what the windows before it
// remembered is carried into it.
//
// It is kept as it was kept when the window was a chain of panes, `{"entries": [...]}`, with an
// entry per pane such as `filter:needs-my-review` and `pullRequest:PR_1`, so a value written by
// any earlier build still reads, and one written by this build reads in an earlier one.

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
    /// A chain from before the navigation list held only lists opens this way:
    /// - a saved filter's list, chosen from the navigation list or from Saved Filters, opens on
    ///   that list;
    /// - anything else, such as Saved Filters, Repositories or People themselves, a repository,
    ///   a person, or nothing selected, opens on Pull Requests;
    /// - the pull request selected in the chain stays selected.
    public static func remembered(_ storedValue: String?) -> MainWindowSelection? {
        guard let storedValue, let stored = try? JSONDecoder().decode(Stored.self, from: Data(storedValue.utf8)) else { return nil }
        let entries = stored.entries
        func value(_ entry: String?, kind: String) -> String? {
            guard let entry, entry.hasPrefix(kind + ":") else { return nil }
            let value = String(entry.dropFirst(kind.count + 1))
            return value.isEmpty ? nil : value
        }
        let list = value(entries.first, kind: "filter")
            ?? (entries.first == "collection:savedFilters" ? value(entries.dropFirst().first, kind: "filter") : nil)
        let pullRequest = entries.lazy.compactMap { value($0, kind: "pullRequest") }.first
        return MainWindowSelection(listID: list ?? SavedFilter.everythingID, pullRequestID: pullRequest)
    }

    private struct Stored: Codable {
        var entries: [String]
    }
}

/// The state the two windows before the one window remembered, read once and carried into it.
/// See `MainWindowSelection.carried`.
public struct EarlierWindowState: Sendable, Equatable {
    /// The window with a row of tabs, under `MainWindow.`.
    public struct TabbedWindow: Sendable, Equatable {
        /// `selectedFilter`: the chosen tab's saved filter.
        public var selectedFilter: String?
        /// `listView`: one of the three fixed views from before saved filters.
        public var listView: String?
        /// `selection`: `pull-request:<id>`, or `group:<id>` for a title row.
        public var selection: String?

        public init(selectedFilter: String? = nil, listView: String? = nil, selection: String? = nil) {
            self.selectedFilter = selectedFilter
            self.listView = listView
            self.selection = selection
        }

        public var isEmpty: Bool { selectedFilter == nil && listView == nil && selection == nil }
    }

    /// The stack of panes' window, under `PaneStackWindow.`.
    public struct StackWindow: Sendable, Equatable {
        /// `navigation`, kept as `MainWindowSelection.storedValue` is.
        public var navigation: String?

        public init(navigation: String? = nil) {
            self.navigation = navigation
        }

        public var isEmpty: Bool { navigation == nil }
    }

    public var tabbed: TabbedWindow
    public var stack: StackWindow

    public init(tabbed: TabbedWindow = TabbedWindow(), stack: StackWindow = StackWindow()) {
        self.tabbed = tabbed
        self.stack = stack
    }
}

extension MainWindowSelection {
    /// What the window opens on the first time, from what the windows before it remembered.
    ///
    /// The window with tabs comes first: its chosen tab's saved filter is selected, with its
    /// selected pull request. A tab chosen before saved filters, one of the three fixed views,
    /// reads as the saved filter that took its place. When it remembered nothing, the stack's
    /// chain is read as `remembered` reads one. When neither did, Pull Requests.
    public static func carried(from earlier: EarlierWindowState) -> MainWindowSelection {
        if earlier.tabbed.isEmpty {
            return remembered(earlier.stack.navigation) ?? .pullRequests
        }
        let tabbed = earlier.tabbed
        let filter = tabbed.selectedFilter ?? {
            switch tabbed.listView {
            case "needsMyReview": SavedFilter.needsMyReview.id
            case "mine": SavedFilter.mine.id
            default: SavedFilter.everythingID
            }
        }()
        let prefix = "pull-request:"
        let selection = tabbed.selection.flatMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil }
        return MainWindowSelection(listID: filter, pullRequestID: selection)
    }
}
