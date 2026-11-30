import GitHubPRExplorerCore
import SwiftUI

/// Render states for the main window, drawn offscreen from the mock
/// world: a pull request selected, nothing selected, a laptop's width, the hard cases (a very
/// long title, every kind of file, an empty description, a very long description with images,
/// a selection far down a long list), favorites, the first layout, and the window's other
/// columns (a list of saved filters, Settings).
///
/// The hard cases the mock world lacks are put together here, for renders only, in an index of
/// their own, so the mock world, which the other renders and the tests share, does not change.
///
/// The badge's hover readout, hovering, clicks, keys and scrolling cannot be drawn offscreen.
@MainActor
enum ListAndDetailsPreviews {
    static let size = CGSize(width: 1480, height: 900)
    static let laptop = CGSize(width: 1280, height: 800)

    static func states() -> [SettingsPreviews.State] {
        let world = MockWorld.standard
        let open = world.pullRequests.filter { $0.state == .open }
        let example = open.first { $0.reference == MockWorld.workedExample }
        let longTitle = open.first { $0.title.count >= 150 }
        let emptyBody = open.first { $0.body.isEmpty }
        let withImages = open.first { $0.body.contains("![") }
        let everyKind = open.first { pullRequest in
            Set(ListAndDetailsPillSegment.segments(pullRequest.files).map(\.kind)).count == PullRequestFileKind.allCases.count
        } ?? withImages.map(Self.everyKind)
        let farDown = open.dropFirst(60).first

        var states: [SettingsPreviews.State] = []
        func add(_ name: String, _ pullRequest: PullRequest?, size: CGSize = size, opener: Bool = true,
                 replacing: Bool = false, navigation: ((AppModel) -> WindowNavigation)? = nil) {
            if pullRequest == nil && navigation == nil && !name.hasSuffix("nothing-selected") {
                FileHandle.standardError.write(Data("No mock pull request for \(name)\n".utf8))
                return
            }
            states.append(SettingsPreviews.State(name: name, size: size) {
                window(pullRequest, replacing: replacing, opener: opener, navigation: navigation)
            })
        }
        add("list-and-details-selected", example)
        add("list-and-details-nothing-selected", nil)
        add("list-and-details-laptop", example, size: laptop)
        add("list-and-details-long-title", longTitle)
        add("list-and-details-long-title-laptop", longTitle, size: laptop)
        add("list-and-details-every-kind", everyKind, replacing: true)
        add("list-and-details-empty-description", emptyBody)
        add("list-and-details-long-description", example.map { long($0, in: world.pullRequests) }, replacing: true)
        add("list-and-details-long-list", farDown)
        // The window as it first shows, with the least size the app gives it: the description
        // must still take its whole column, as it did not before it was measured apart from
        // what it draws.
        if let example {
            states.append(SettingsPreviews.State(name: "list-and-details-first-layout", size: size, measuresLeastSize: true) {
                AnyView(window(example, replacing: false, opener: true, navigation: nil)
                    .frame(minWidth: ListAndDetailsWindowView.minimumWidth(showsNavigationList: true), minHeight: 560))
            })
        }
        // Two repositories and two saved filters starred: the favorites below the fixed rows,
        // with a starred repository chosen and a pull request selected in it.
        if let example {
            states.append(SettingsPreviews.State(name: "list-and-details-favorites", size: size) {
                ListAndDetailsPreviews.window(StarPreviews.app { _ in }, navigation: WindowNavigation(entries: [
                    WindowPane.repository(fullName: example.repository.fullName).entry, WindowPane.pullRequest(id: example.id).entry,
                ]))
            })
        }
        add("list-and-details-saved-filters", nil) { _ in WindowNavigation(entries: [WindowPane.collection(.savedFilters).entry]) }
        // Settings open over the window, on General, with a pull request selected behind it.
        states.append(SettingsPreviews.State(name: "list-and-details-settings-modal", size: size) {
            let settings = settingsContext(for: nil)
            return SettingsPreviews.withSheet(window(example, replacing: false, opener: true, navigation: nil, settings: settings),
                                              section: .general, settings: settings)
        })
        return states
    }

    /// The window over a model of the mock world, with `pullRequest` selected in All Pull
    /// Requests. With `replacing`, the pull request takes the place of the one with its id.
    static func window(_ pullRequest: PullRequest?, replacing: Bool, opener: Bool,
                       navigation: ((AppModel) -> WindowNavigation)?, settings: SettingsPaneContext? = nil) -> AnyView {
        let world = MockWorld.standard
        var pullRequests = world.pullRequests
        if replacing, let pullRequest, let index = pullRequests.firstIndex(where: { $0.id == pullRequest.id }) {
            pullRequests[index] = pullRequest
        }
        let index = InMemoryPullRequestIndex(pullRequests: pullRequests, viewer: world.viewer)
        let model = AppModel(index: index, now: world.now, selection: pullRequest?.reference, build: .preview)
        let navigator = PaneStackNavigator(model: model)
        let chain = navigation?(model)
            ?? .opening(savedFilter: SavedFilter.everythingID, selection: pullRequest?.id, stars: model.stars)
        navigator.show(chain)
        let settings = settings ?? settingsContext(for: model)
        return AnyView(ListAndDetailsWindowView(model: model, navigator: navigator, settingsPresenter: SettingsPresenter(),
                                                updater: .unavailable(), settings: settings)
            .environment(\.pullRequestWindowOpener, opener ? PullRequestWindowOpener { _ in } : nil)
            .environment(\.historyNow, MockWorld.now))
    }

    /// The window over a model already made, such as one writing to a temporary configuration
    /// folder, showing `navigation`, or else the model's saved filter and selected pull request.
    static func window(_ model: AppModel, navigation: WindowNavigation? = nil,
                       configuration: ConfigurationModel? = nil) -> AnyView {
        let navigator = PaneStackNavigator(model: model)
        navigator.show(navigation ?? .opening(savedFilter: model.selectedFilterID, selection: model.selection, stars: model.stars))
        let settings = settingsContext(for: model, configuration: configuration)
        return AnyView(ListAndDetailsWindowView(model: model, navigator: navigator, settingsPresenter: SettingsPresenter(),
                                                updater: .unavailable(), settings: settings)
            .environment(\.pullRequestWindowOpener, PullRequestWindowOpener { _ in })
            .environment(\.historyNow, MockWorld.now))
    }

    /// What Settings is given in a render: a temporary configuration folder of its own, and the
    /// window's index and clock, or the mock world's when there is no window model.
    static func settingsContext(for model: AppModel?, configuration: ConfigurationModel? = nil) -> SettingsPaneContext {
        SettingsPaneContext(
            configuration: configuration ?? SettingsPreviews.model(SettingsPreviews.store()),
            context: SettingsContext(build: .preview, world: .standard, updater: .unavailable(), sync: SettingsPreviews.previewSync(),
                                     index: index(of: model), now: now(of: model)))
    }

    private static func index(of model: AppModel?) -> (@MainActor () -> any PullRequestIndex)? {
        guard let model else { return nil }
        return { model.index }
    }

    private static func now(of model: AppModel?) -> (@MainActor () -> Date)? {
        guard let model else { return nil }
        return { model.now }
    }

    /// A pull request given a file of every kind, so its pill and Code Change have all four.
    static func everyKind(_ pullRequest: PullRequest) -> PullRequest {
        var changed = pullRequest
        let present = Set(ListAndDetailsPillSegment.segments(changed.files).map(\.kind))
        let samples: [PullRequestFileKind: ChangedFile] = [
            .application: ChangedFile(path: "app/checkout/address/AddressForm.tsx", changeKind: .modified, additions: 210, deletions: 180, patch: nil),
            .tests: ChangedFile(path: "app/checkout/address/AddressForm.test.tsx", changeKind: .modified, additions: 40, deletions: 0, patch: nil),
            .docs: ChangedFile(path: "docs/checkout/address-form.md", changeKind: .modified, additions: 13, deletions: 3, patch: nil),
            .other: ChangedFile(path: "api/__generated__/schema.json", changeKind: .modified, additions: 1420, deletions: 1388, patch: nil),
        ]
        for kind in PullRequestFileKind.allCases where !present.contains(kind) {
            if let file = samples[kind] { changed.files.append(file) }
        }
        return changed
    }

    /// The worked example given a very long description: the mock world's longest bodies one
    /// after another, with images.
    static func long(_ pullRequest: PullRequest, in all: [PullRequest]) -> PullRequest {
        var long = pullRequest
        let longest = all.filter { $0.id != pullRequest.id }.sorted { $0.body.count > $1.body.count }.prefix(4)
        let images = """
        ![Before: the hand-built address inputs](https://assets.acme.example/checkout/before.png)
        ![After: the shared field components](https://assets.acme.example/checkout/after.png)
        ![Errors under each field](https://assets.acme.example/checkout/errors.png)
        ![](https://assets.acme.example/checkout/mobile.png)
        """
        long.body = ([pullRequest.body, images] + longest.map(\.body)).joined(separator: "\n\n---\n\n")
        return long
    }
}
