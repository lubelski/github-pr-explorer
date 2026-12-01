import PRInspectorCore
import SwiftUI

/// Render states for the main window, drawn offscreen from the mock
/// world: a pull request selected, with the window behind and in front, nothing selected, a
/// laptop's width, a very long title, every kind of file, a selection far down a long list, a
/// saved list selected in the navigation list, the window at its least size as it is first
/// drawn, Settings over the window, and lists sorted, grouped and with a description. The hard
/// set, `MockWorld.hardCases`, is drawn at three widths by `HardCasePreviews`.
///
/// A case the mock world lacks is put together here, for renders only, in an index of its own,
/// so the mock world, which the other renders and the tests share, does not change.
///
/// The hover readouts, hovering, clicks, keys and scrolling cannot be drawn offscreen. The
/// window is never in front offscreen, so the selection draws as it does behind, except in
/// `list-and-details-selected-front`.
@MainActor
enum ListAndDetailsPreviews {
    static let size = ListAndDetailsWindowView.defaultSize
    static let laptop = CGSize(width: 1280, height: 800)

    static func states() -> [SettingsPreviews.State] {
        let world = MockWorld.standard
        let open = world.pullRequests.filter { $0.state == .open }
        let example = open.first { $0.reference == MockWorld.workedExample }
        let longTitle = open.first { $0.title.count >= 150 }
        let withImages = open.first { $0.body.contains("![") }
        let everyKind = open.first { pullRequest in
            PullRequestKindTotal.totals(pullRequest.files).count == FileKinds.standard.kinds.count
        } ?? withImages.map(Self.everyKind)
        let farDown = open.dropFirst(60).first

        var states: [SettingsPreviews.State] = []
        func add(_ name: String, _ pullRequest: PullRequest?, size: CGSize = size, opener: Bool = true,
                 replacing: Bool = false, navigation: ((AppModel) -> MainWindowSelection)? = nil) {
            if pullRequest == nil && navigation == nil && !name.hasSuffix("nothing-selected") {
                FileHandle.standardError.write(Data("No mock pull request for \(name)\n".utf8))
                return
            }
            states.append(SettingsPreviews.State(name: name, size: size) {
                window(pullRequest, replacing: replacing, opener: opener, navigation: navigation)
            })
        }
        add("list-and-details-selected", example)
        // The same, with the window in front: the selection's tint and bar in the accent color.
        if let example {
            states.append(SettingsPreviews.State(name: "list-and-details-selected-front", size: size) {
                AnyView(window(example, replacing: false, opener: true, navigation: nil)
                    .environment(\.listSelectionLooksFocused, true))
            })
        }
        add("list-and-details-nothing-selected", nil)
        add("list-and-details-laptop", example, size: laptop)
        add("list-and-details-long-title", longTitle)
        add("list-and-details-long-title-laptop", longTitle, size: laptop)
        add("list-and-details-every-kind", everyKind, replacing: true)
        add("list-and-details-long-list", farDown)
        // The window as it first shows, with the least size the app gives it: the list must
        // still take the rest of the window.
        if let example {
            states.append(SettingsPreviews.State(name: "list-and-details-first-layout", size: size, measuresLeastSize: true) {
                AnyView(window(example, replacing: false, opener: true, navigation: nil)
                    .frame(minWidth: ListAndDetailsWindowView.minimumWidth(showsNavigationList: true), minHeight: 560))
            })
        }
        // A saved list selected in the navigation list, with its first pull request selected.
        add("list-and-details-saved-list", nil) { model in
            model.chooseFilter(SavedFilter.needsMyReview.id)
            let first = model.arrangedPullRequests().pullRequests.first
            return MainWindowSelection(listID: SavedFilter.needsMyReview.id, pullRequestID: first?.id)
        }
        // Pull Requests grouped by repository, the worked example selected: each heading names its
        // repository and count, and the rows leave the repository out.
        states.append(SettingsPreviews.State(name: "list-and-details-grouped-by-repository", size: size) {
            window(example, replacing: false, opener: true, navigation: nil,
                   lists: [.everything(arranged: ListArrangement(grouping: ListGrouping(by: .repository)))] + ListsFile.defaults.lists)
        })
        // Pull Requests grouped by status in the status order, with its first group closed by a
        // click and a pull request of the second selected.
        states.append(SettingsPreviews.State(name: "list-and-details-grouped-by-status-one-closed", size: size) {
            let arrangement = ListArrangement(grouping: ListGrouping(by: .status))
            return window(nil, replacing: false, opener: true, navigation: { model in
                let groups = model.arrangedPullRequests().groups ?? []
                return MainWindowSelection(pullRequestID: groups.dropFirst().first?.pullRequests.first?.id)
            }, lists: [.everything(arranged: arrangement)] + ListsFile.defaults.lists) { windowSelection in
                if let first = windowSelection.model.arrangedPullRequests().groups?.first {
                    windowSelection.setGroup(first, open: false)
                }
            }
        })
        // A saved list with a description and a sort of two levels: Status, most urgent first,
        // then Updated, oldest first.
        states.append(SettingsPreviews.State(name: "list-and-details-description-and-sort", size: size) {
            var needsMyReview = SavedFilter.needsMyReview
            needsMyReview.description = "Reviews asked of me, the most urgent first"
            needsMyReview.arrangement = ListArrangement(sortLevels: [ListSortLevel(.status), ListSortLevel(.updated, .ascending)])
            return window(nil, replacing: false, opener: true, navigation: { model in
                model.chooseFilter(needsMyReview.id)
                return MainWindowSelection(listID: needsMyReview.id, pullRequestID: model.arrangedPullRequests().pullRequests.first?.id)
            }, lists: [.everything, needsMyReview, .mine])
        })
        // The size breakdown "Code, tests, docs" on for every repository: a line per kind of
        // file, a rule and the sum, in the Size column (F.13 "Proposed B").
        if let example {
            states.append(SettingsPreviews.State(name: "list-and-details-size-breakdown", size: size) {
                window(example, replacing: false, opener: true, navigation: nil, sizeBreakdowns: Self.codeTestsDocs)
            })
        }
        // Settings open over the window, on General, with a pull request selected behind it.
        states.append(SettingsPreviews.State(name: "list-and-details-settings-modal", size: size) {
            let settings = settingsContext(for: nil)
            return SettingsPreviews.withSheet(window(example, replacing: false, opener: true, navigation: nil, settings: settings),
                                              section: .general, settings: settings)
        })
        return states
    }

    /// The window over a model of the mock world, with `pullRequest` selected in Pull Requests. With `replacing`, the pull request takes the place of the one with its id.
    /// `lists`, when given, takes the place of the default lists, so a render can give a list a
    /// sort, a grouping or a description. `prepare` gets the window's selection once it shows,
    /// such as to close a group. `world` is the standard mock world unless another is given,
    /// such as the hard set.
    static func window(_ pullRequest: PullRequest?, replacing: Bool, opener: Bool,
                       navigation: ((AppModel) -> MainWindowSelection)?, settings: SettingsSheetContext? = nil,
                       lists: [SavedFilter]? = nil, world: MockWorld = .standard,
                       sizeBreakdowns: SizeBreakdownChoice = .standard,
                       prepare: ((MainWindowSelectionModel) -> Void)? = nil) -> AnyView {
        var pullRequests = world.pullRequests
        if replacing, let pullRequest, let index = pullRequests.firstIndex(where: { $0.id == pullRequest.id }) {
            pullRequests[index] = pullRequest
        }
        let index = InMemoryPullRequestIndex(pullRequests: pullRequests, viewer: world.viewer)
        let model = AppModel(index: index, now: world.now, selection: pullRequest?.reference, build: .preview)
        model.sizeBreakdowns = sizeBreakdowns
        if let lists { model.applySavedFilters(lists) }
        let windowSelection = MainWindowSelectionModel(model: model)
        windowSelection.show(navigation?(model) ?? MainWindowSelection(pullRequestID: pullRequest?.id))
        prepare?(windowSelection)
        let settings = settings ?? settingsContext(for: model)
        return AnyView(ListAndDetailsWindowView(model: model, windowSelection: windowSelection, settingsPresenter: SettingsPresenter(),
                                                updater: .unavailable(), settings: settings)
            .environment(\.pullRequestWindowOpener, opener ? PullRequestWindowOpener { _ in } : nil)
            .environment(\.historyNow, MockWorld.now))
    }

    /// The window over a model already made, such as one writing to a temporary configuration
    /// folder, showing `selection`, or else the model's saved filter and selected pull request.
    static func window(_ model: AppModel, selection: MainWindowSelection? = nil,
                       configuration: ConfigurationModel? = nil) -> AnyView {
        let windowSelection = MainWindowSelectionModel(model: model)
        windowSelection.show(selection ?? MainWindowSelection(listID: model.selectedFilterID, pullRequestID: model.selection))
        let settings = settingsContext(for: model, configuration: configuration)
        return AnyView(ListAndDetailsWindowView(model: model, windowSelection: windowSelection, settingsPresenter: SettingsPresenter(),
                                                updater: .unavailable(), settings: settings)
            .environment(\.pullRequestWindowOpener, PullRequestWindowOpener { _ in })
            .environment(\.historyNow, MockWorld.now))
    }

    /// What Settings is given in a render: a temporary configuration folder of its own, and the
    /// window's index and clock, or the mock world's when there is no window model.
    static func settingsContext(for model: AppModel?, configuration: ConfigurationModel? = nil) -> SettingsSheetContext {
        SettingsSheetContext(
            configuration: configuration ?? SettingsPreviews.model(SettingsPreviews.store()),
            context: SettingsContext(build: .preview, world: .standard, updater: .unavailable(), sync: SettingsPreviews.previewSync(),
                                     index: index(of: model)))
    }

    private static func index(of model: AppModel?) -> (@MainActor () -> any PullRequestIndex)? {
        guard let model else { return nil }
        return { model.index }
    }

    /// The shipped kinds, with "Code, tests, docs" on for every repository.
    static let codeTestsDocs = SizeBreakdownChoice(kinds: .standard, everywhere: FileKindsFile.codeTestsDocsID)

    /// A pull request given a file of every kind, as a size breakdown would show them.
    static func everyKind(_ pullRequest: PullRequest) -> PullRequest {
        var changed = pullRequest
        let present = Set(PullRequestKindTotal.totals(changed.files).map(\.kind.id))
        let samples: [String: ChangedFile] = [
            "code": ChangedFile(path: "app/checkout/address/AddressForm.tsx", changeKind: .modified, additions: 210, deletions: 180, patch: nil),
            "tests": ChangedFile(path: "app/checkout/address/AddressForm.test.tsx", changeKind: .modified, additions: 40, deletions: 0, patch: nil),
            "docs": ChangedFile(path: "docs/checkout/address-form.md", changeKind: .modified, additions: 13, deletions: 3, patch: nil),
            "other": ChangedFile(path: "api/__generated__/schema.json", changeKind: .modified, additions: 1420, deletions: 1388, patch: nil),
        ]
        for kind in FileKinds.standard.kinds where !present.contains(kind.id) {
            if let file = samples[kind.id] { changed.files.append(file) }
        }
        changed.additions = changed.files.reduce(0) { $0 + $1.additions }
        changed.deletions = changed.files.reduce(0) { $0 + $1.deletions }
        return changed
    }
}
