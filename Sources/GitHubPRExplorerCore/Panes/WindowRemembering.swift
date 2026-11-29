import Foundation

// What the main window remembers across launches, and how what the windows before it
// remembered is carried into it once.

extension WindowNavigation {
    /// The chain that shows a saved filter's list, and the pull request `selection` in it: from
    /// its favorite in the navigation list when it is starred, from All Pull Requests for
    /// Everything, and through Saved Filters otherwise.
    public static func opening(savedFilter id: String, selection: PullRequest.ID?, stars: Stars) -> WindowNavigation {
        let filter = WindowPane.savedFilter(id: id).entry
        var entries = id == SavedFilter.everythingID || stars.isStarred(savedFilter: id)
            ? [filter] : [WindowPane.collection(.savedFilters).entry, filter]
        if let selection { entries.append(WindowPane.pullRequest(id: selection).entry) }
        return WindowNavigation(entries: entries)
    }
}

/// What the window remembers, as plain values: window state, never configuration. The app
/// keeps it in `UserDefaults` under `Window.` keys.
public struct RememberedWindowState: Sendable, Equatable {
    public var navigation: WindowNavigation

    public init(navigation: WindowNavigation = WindowNavigation()) {
        self.navigation = navigation
    }
}

/// The state the two windows before this one remembered, read once and carried into it. See
/// `RememberedWindowState.carried`.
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
        /// `navigation`, as `WindowNavigation.storedValue`.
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

extension RememberedWindowState {
    /// What the window opens on the first time, from what the windows before it remembered.
    ///
    /// The window with tabs comes first: its chosen tab becomes that saved filter selected in
    /// the navigation list (its favorite when starred, All Pull Requests for Everything,
    /// otherwise through Saved Filters), with the selected pull request selected in it. A tab
    /// chosen before saved filters, one of the three fixed views, reads as the saved filter that
    /// took its place. When it remembered nothing, the stack's chain is taken as it is. When
    /// neither did, the window opens on All Pull Requests.
    public static func carried(from earlier: EarlierWindowState, stars: Stars) -> RememberedWindowState {
        if earlier.tabbed.isEmpty && !earlier.stack.isEmpty {
            let navigation = earlier.stack.navigation.flatMap(WindowNavigation.init(storedValue:)) ?? WindowNavigation()
            return RememberedWindowState(navigation: navigation)
        }
        guard !earlier.tabbed.isEmpty else {
            return RememberedWindowState(navigation: .opening(savedFilter: SavedFilter.everythingID, selection: nil, stars: stars))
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
        return RememberedWindowState(navigation: .opening(savedFilter: filter, selection: selection, stars: stars))
    }
}
