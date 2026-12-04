import Foundation
import PRInspectorCore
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
    /// The images descriptions draw, and where they ask for more. With no source, as in
    /// renders, nothing is asked and images draw as their alt text. `SyncModel` sets the source.
    let descriptionImages = DescriptionImageLibrary()
    /// Told when the person picks Sync Now. Set only by the app, so renders never sync.
    @ObservationIgnored var onSyncNow: (() -> Void)?
    /// The short names drawn for repositories and people, from `shorthands.json`. None by
    /// default, and then every label is as it was.
    var shorthands = Shorthands.none
    /// The kinds of file, from `file-kinds.json`, and which size breakdown each repository's
    /// Size column shows, from `settings.json`. The total alone by default.
    var sizeBreakdowns = SizeBreakdownChoice.standard
    /// The kinds of file the pull request window sorts each folder's files into.
    var fileKinds: FileKinds { sizeBreakdowns.kinds }
    /// How the pull request window's Changes lens draws a diff: its helpers, and the size and
    /// spacing of its code, from `settings.json`.
    var diffSettings = DiffSettings.standard
    /// Writes the diff's settings to the configuration folder. Set by the app. Without one, as
    /// in renders, a change is kept in this model only.
    @ObservationIgnored var diffSettingsStore: DiffSettingsStore?

    /// The lists, the one chosen, and what is tried on it in the view editor and not saved
    /// (`ListFilterState`). The lists are Everything, then the saved filters from
    /// `lists.json`, in their order. What is tried is window state that is not
    /// remembered: it is dropped on Clear and Revert, on choosing another list, and on
    /// quitting. See `AppModel+SavedFilters.swift`.
    var lists = ListFilterState() {
        didSet {
            if lists.chosenID != oldValue.chosenID { didChooseFilter(from: oldValue.chosenID) }
        }
    }
    /// Everything, then the saved filters, in their order.
    var savedFilters: [SavedFilter] { lists.lists }
    /// Whether the view editor is open, from its button in the list's header or Edit List… on
    /// a list's row.
    var showsViewEditor = false
    /// Whether Save List…’s popover is open, from the header of a filtered Pull Requests.
    var showsSaveListPopover = false
    /// Whether the name popover of the view editor's Save List… or Save as New List… is open.
    var showsEditorNewListPopover = false
    /// The name and description typed in the view editor and not yet tried on the list. They
    /// wait for a pause in typing (`typingPause`), so the list, its counts and the navigation
    /// list are not worked out again on every key. See `typeListName`.
    @ObservationIgnored var typedName: String?
    @ObservationIgnored var typedDescription: String?
    @ObservationIgnored var typedTextTask: Task<Void, Never>?
    /// Writes saved filters to the configuration folder. Set by the app, and by renders to a
    /// temporary folder. Without one, the window cannot change saved filters.
    @ObservationIgnored var savedFilterStore: SavedFilterStore?
    /// The pull request selected, or nil. The window's selection (`MainWindowSelectionModel`) sets
    /// it, and is what is remembered.
    var selection: PullRequest.ID? {
        didSet {
            if let selection, selection != oldValue { onSelect?(selection) }
        }
    }

    /// The saved filter the list shows, by id. Choosing one drops a filter applied on it before.
    /// The window's selection says which list is open, and sets this to match.
    var selectedFilterID: String { lists.chosenID }
    /// The version, build and commit shown at the right end of the title bar.
    let build: BuildInfo

    @ObservationIgnored private var statesByID: [PullRequest.ID: PullRequestStates] = [:]

    init(index: any PullRequestIndex, now: Date, selection: PullRequestReference? = nil,
         build: BuildInfo = .current) {
        self.index = index
        self.now = now
        self.build = build
        // Renders set a pull request here to start from. The main window's selection replaces it.
        self.selection = selection.flatMap { index.pullRequest($0)?.id }
    }

    /// What a filter needs to match: who "me" is and each pull request's states, from the
    /// states this model has worked out already.
    var filterContext: FilterContext {
        // Every open pull request's states are worked out once and kept, so the closure reads
        // a plain dictionary and needs nothing from the main actor.
        for pr in index.allPullRequests where pr.state == .open && statesByID[pr.id] == nil {
            statesByID[pr.id] = pr.states(for: index.viewer)
        }
        let known = statesByID, viewer = index.viewer
        return FilterContext(viewer: viewer) { known[$0.id] ?? $0.states(for: viewer) }
    }

    /// Whether Sync Now means anything: only when pull requests come from GitHub.
    var canSyncNow: Bool { syncSummary != nil }

    func syncNow() { onSyncNow?() }

    /// Window state, not configuration: where the window was left, kept in `UserDefaults`.
    /// Settings that change what the app does belong in the configuration folder instead.
    ///
    /// Every key is `Window.` and a name.
    enum WindowState {
        static let prefix = "Window."
    }

    var selectedPullRequest: PullRequest? {
        selection.flatMap { index.pullRequest(id: $0) }
    }

    /// Takes in a change to the configuration, from Settings, a hand edit or `ctl`.
    func apply(_ configuration: ConfigurationSnapshot, previous: ConfigurationSnapshot?) {
        shorthands = configuration.shorthands
        sizeBreakdowns = configuration.sizeBreakdownChoice
        if diffSettings != configuration.settings.diff { diffSettings = configuration.settings.diff }
        applySavedFilters(configuration.filters)
    }

    /// Changes the diff's settings from the Changes lens's controls. They are written to
    /// `settings.json` and come back through `apply`, as a change made on disk does.
    func changeDiffSettings(_ change: (inout DiffSettings) -> Void) {
        var changed = diffSettings
        change(&changed)
        guard changed != diffSettings else { return }
        if let diffSettingsStore {
            diffSettingsStore.changeDiffSettings(from: diffSettings, to: changed)
        } else {
            diffSettings = changed
        }
    }

    // MARK: Where the index comes from

    /// Shows the mock world, as the app did before there was a sync. A pull request shows only when
    /// one is chosen.
    func showMock() {
        replaceIndex(MockWorld.standard.index, now: MockWorld.now)
        syncSummary = nil
    }

    /// Shows an index from the sync. A pull request no longer in the index stays selected, and
    /// shows selected again if it comes back.
    func showGitHub(index: any PullRequestIndex, now: Date, summary: SyncStatusSummary?) {
        replaceIndex(index, now: now)
        syncSummary = summary
    }

    /// Moves the clock on, so ages read right while nothing new is synced.
    func setNow(_ now: Date, summary: SyncStatusSummary?) {
        self.now = now
        statesByID = [:]
        syncSummary = summary
    }

    private func replaceIndex(_ new: any PullRequestIndex, now: Date) {
        index = new
        self.now = now
        statesByID = [:]
    }

    func states(for pr: PullRequest) -> PullRequestStates {
        if let known = statesByID[pr.id] { return known }
        let states = pr.states(for: index.viewer)
        statesByID[pr.id] = states
        return states
    }
}
