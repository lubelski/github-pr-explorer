import Foundation
import GitHubPRExplorerCore
import Observation

/// What the main window shows: which pull request, which saved filter, and the filter applied.
///
/// It reads everything from the index it is given. Nothing here builds data or touches the
/// network. In GitHub mode `SyncModel` hands it a new index whenever the sync changes one.
@MainActor
@Observable
final class AppModel {
    private(set) var index: any PullRequestIndex
    /// The clock every age and running time is measured from. The mock world is seen from a
    /// fixed moment, so the app uses that moment and renders stay the same from run to run.
    /// In GitHub mode it is the real time, moved on by `SyncModel`.
    private(set) var now: Date
    /// The sync's status for the title bar. Nil in mock mode, where the title bar is as it was.
    var syncSummary: SyncStatusSummary?
    /// Told when the selection changes, so the sync can fetch that pull request sooner. It is
    /// a request to the sync, never a fetch.
    @ObservationIgnored var onSelect: ((PullRequest.ID) -> Void)?
    /// Told when the person picks Sync Now. Set only by the app, so renders never sync.
    @ObservationIgnored var onSyncNow: (() -> Void)?
    /// The layouts in the configuration folder, for the title bar's warning when a layout file
    /// could not be read.
    var library: LayoutLibrary
    /// The short names drawn for repositories and people, from `shorthands.json`. None by
    /// default, and then every label is as it was.
    var shorthands = Shorthands.none
    /// What is starred, from `stars.json`: repositories and saved filters in one list. See
    /// `AppModel+Stars.swift`.
    var stars = Stars.none
    /// `watchedRepositories` from `settings.json`, for the "starred, not watched" mark.
    var watchedRepositories: [String] = []
    /// Whether pull requests come from GitHub, from `pullRequestSource`. Only then can a
    /// starred repository be "not watched". Renders set it to show the mark.
    var pullRequestsComeFromGitHub = false
    /// Writes stars and watched repositories to the configuration folder. Set by the app, and
    /// by renders to a temporary folder. Without one, the window cannot change stars.
    @ObservationIgnored var starStore: StarStore?

    /// Everything, then the saved filters from `saved-filters.json`, in their order. See
    /// `AppModel+SavedFilters.swift`.
    var savedFilters: [SavedFilter] = [.everything] + SavedFilterFile.defaults.savedFilters
    /// A filter applied from the Filter popover and not saved. It takes the place of the list's
    /// saved filter, and the list's title bar shows a dot. Like the search it is window state
    /// that is not remembered: it is dropped on Clear, on choosing another saved filter, and on
    /// quitting.
    var appliedFilter: PullRequestFilter?
    /// The saved filter whose editing popover is open, from its row's right-click menu.
    var editingFilterID: String?
    /// Whether the Filter popover is open.
    var showsFilterPopover = false
    /// Writes saved filters to the configuration folder. Set by the app, and by renders to a
    /// temporary folder. Without one, the window cannot change saved filters.
    @ObservationIgnored var savedFilterStore: SavedFilterStore?
    /// The pull request selected, or nil. The window's chain of selections
    /// (`PaneStackNavigator`) sets it, and is what is remembered.
    var selection: PullRequest.ID? {
        didSet {
            if let selection, selection != oldValue { onSelect?(selection) }
        }
    }

    /// The saved filter the list shows, by id. Choosing one drops a filter applied on it before.
    /// The window's chain says which saved filter's list is open, and sets this to match.
    var selectedFilterID: String = SavedFilter.everythingID {
        didSet {
            guard selectedFilterID != oldValue else { return }
            didChooseFilter(from: oldValue)
        }
    }
    /// The version, build and commit shown at the right end of the title bar.
    let build: BuildInfo

    @ObservationIgnored private var statusByID: [PullRequest.ID: StatusSentence] = [:]

    init(index: any PullRequestIndex, now: Date, library: LayoutLibrary, selection: PullRequestReference? = nil,
         build: BuildInfo = .current) {
        self.index = index
        self.now = now
        self.library = library
        self.build = build
        // Renders set a pull request here to start from. The window's chain replaces it.
        self.selection = selection.flatMap { index.pullRequest($0)?.id }
    }

    /// What a filter needs to match: who "me" is and each pull request's status, from the
    /// statuses this model has worked out already.
    var filterContext: FilterContext {
        // Every open pull request's status is worked out once and kept, so the closure reads
        // a plain dictionary and needs nothing from the main actor.
        for pr in index.allPullRequests where pr.state == .open && statusByID[pr.id] == nil {
            statusByID[pr.id] = pr.statusSentence(for: index.viewer, now: now)
        }
        let known = statusByID, viewer = index.viewer, now = now
        return FilterContext(viewer: viewer, stars: stars) { known[$0.id] ?? $0.statusSentence(for: viewer, now: now) }
    }

    /// Whether Sync Now means anything: only when pull requests come from GitHub.
    var canSyncNow: Bool { syncSummary != nil }

    func syncNow() { onSyncNow?() }

    /// Window state, not configuration: where the window was left, kept in `UserDefaults`.
    /// Settings that change what the app does belong in the configuration folder instead.
    ///
    /// Every key is `Window.` and a name. The windows before it kept theirs under `MainWindow.`
    /// and `PaneStackWindow.`, which are read once, on the first launch of this window, and not
    /// written (`EarlierWindowState`).
    enum WindowState {
        static let prefix = "Window."
        /// Set once what the windows before remembered has been carried over.
        static let formatVersion = "formatVersion"

        /// The window with a row of tabs, before the one window.
        static let tabbedPrefix = "MainWindow."
        /// The `paneStackWindow` experiment's window, before the one window.
        static let stackPrefix = "PaneStackWindow."
        /// Where the three fixed views kept their choice before saved filters.
        static let listView = "listView"
        static let selectedFilter = "selectedFilter"
        static let selection = "selection"
    }

    var selectedPullRequest: PullRequest? {
        selection.flatMap { index.pullRequest(id: $0) }
    }

    /// Takes in a change to the configuration, from Settings, a hand edit or `ctl`.
    func apply(_ configuration: ConfigurationSnapshot, previous: ConfigurationSnapshot?) {
        library = configuration.library
        shorthands = configuration.shorthands
        stars = configuration.stars
        watchedRepositories = configuration.settings.watchedRepositories
        pullRequestsComeFromGitHub = configuration.settings.pullRequestSource == .github
        applySavedFilters(configuration.filters)
    }

    // MARK: Where the index comes from

    /// Shows the mock world, as the app did before there was a sync. A pull request shows only when
    /// one is chosen.
    func showMock() {
        replaceIndex(MockWorld.standard.index, now: MockWorld.now)
        syncSummary = nil
    }

    /// Shows an index from the sync. A pull request no longer in the index keeps its details,
    /// which say so.
    func showGitHub(index: any PullRequestIndex, now: Date, summary: SyncStatusSummary?) {
        replaceIndex(index, now: now)
        syncSummary = summary
    }

    /// Moves the clock on, so ages read right while nothing new is synced.
    func setNow(_ now: Date, summary: SyncStatusSummary?) {
        self.now = now
        statusByID = [:]
        syncSummary = summary
    }

    private func replaceIndex(_ new: any PullRequestIndex, now: Date) {
        index = new
        self.now = now
        statusByID = [:]
    }

    func status(for pr: PullRequest) -> StatusSentence {
        if let known = statusByID[pr.id] { return known }
        let status = pr.statusSentence(for: index.viewer, now: now)
        statusByID[pr.id] = status
        return status
    }
}
