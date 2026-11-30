import Foundation

// The main window with no window: what is selected in it (`MainWindowSelection`) and the rows of
// its navigation list (`NavigationListRow`).
//
// The navigation list holds one kind of item, a list of pull requests: first Pull Requests, every
// open pull request, which is the built-in saved filter Everything, then each saved filter in
// `saved-filters.json`'s order. Where a person reads it, a saved filter is called a list.

/// What the main window has selected: one list in the navigation list, always, and the pull
/// request selected in that list, if any. It is window state, remembered across launches.
public struct MainWindowSelection: Sendable, Hashable {
    /// The saved filter whose list shows. Everything's id, `everything`, is Pull Requests.
    public var listID: String
    /// The pull request selected in the list, whose details show.
    public var pullRequestID: PullRequest.ID?

    public init(listID: String = SavedFilter.everythingID, pullRequestID: PullRequest.ID? = nil) {
        self.listID = listID
        self.pullRequestID = pullRequestID
    }

    /// Pull Requests, with nothing selected in it: what a first launch opens on.
    public static let pullRequests = MainWindowSelection()

    /// The same, with a list that is gone replaced by Pull Requests. The pull request selected
    /// is kept: Pull Requests holds every open pull request, so it is still among them.
    public func validated(listIDs: Set<String>) -> MainWindowSelection {
        guard listID != SavedFilter.everythingID, !listIDs.contains(listID) else { return self }
        return MainWindowSelection(listID: SavedFilter.everythingID, pullRequestID: pullRequestID)
    }
}

/// A row of the navigation list.
public enum NavigationListRow: Sendable, Hashable, Identifiable {
    /// Every open pull request: the built-in saved filter Everything. Always first, and fixed.
    case pullRequests
    /// A saved filter from `saved-filters.json`, by id.
    case list(id: String)

    /// The id of the saved filter the row shows, which is also what the list selects by.
    public var id: String {
        switch self {
        case .pullRequests: SavedFilter.everythingID
        case .list(let id): id
        }
    }

    /// The Pull Requests row's title, and its list's.
    public static let pullRequestsTitle = "Pull Requests"

    /// Every row, in the order the navigation list shows them: Pull Requests, then the saved
    /// filters in their order. Everything is the Pull Requests row, so it is not listed again.
    public static func rows(savedFilters: [SavedFilter]) -> [NavigationListRow] {
        [.pullRequests] + savedFilters.filter { !$0.isEverything }.map { .list(id: $0.id) }
    }

    /// The title of the list a saved filter shows: "Pull Requests" for Everything, or its name.
    public static func title(of saved: SavedFilter) -> String {
        saved.isEverything ? pullRequestsTitle : saved.name
    }

    /// Where a list dragged in the navigation list goes in `saved-filters.json`, 1 first after
    /// Everything, as `ConfigurationStore.moveSavedFilter` takes it. `offsets` and `destination`
    /// are a drag's, counted among the lists below Pull Requests, with `destination` the place
    /// before the move, as SwiftUI gives it. Nil when it moves nothing.
    public static func filePosition(moving offsets: IndexSet, to destination: Int,
                                    in listIDs: [String]) -> (id: String, position: Int)? {
        guard offsets.count == 1, let from = offsets.first, listIDs.indices.contains(from) else { return nil }
        let to = min(max(0, destination > from ? destination - 1 : destination), listIDs.count - 1)
        guard to != from else { return nil }
        return (listIDs[from], to + 1)
    }
}
