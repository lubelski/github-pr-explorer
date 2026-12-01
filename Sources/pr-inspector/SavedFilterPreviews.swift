import AppKit
import PRInspectorCore
import SwiftUI

/// The render states for lists: a list's menu in the navigation list, the view editor (Figma
/// row E.8), and a list changed and not saved. Each fills a temporary configuration folder of
/// its own, removed when the renders are done. The data is the mock world.
///
/// A popover or a menu cannot be drawn offscreen, so a popover's content is drawn over the
/// window where it would open, in a popover's rounded frame with a shadow, and a row's menu is
/// drawn as a plain list of its items. The content is the real view.
@MainActor
enum SavedFilterPreviews {
    static let size = CGSize(width: 1560, height: 940)

    // MARK: Sample saved filters, placeholder names only

    static let blockedInAPI = SavedFilter(
        id: "conflicts-in-api", name: "Conflicts in api",
        filter: PullRequestFilter([FilterCondition(field: .merge, values: ["conflicts"]),
                                   FilterCondition(field: .repository, values: ["acme/api"])]))
    static let agents = SavedFilter(
        id: "agent-pull-requests", name: "Agent pull requests",
        filter: PullRequestFilter([FilterCondition(field: .author, values: [MockCast.agentOne.login, MockCast.agentTwo.login])]),
        showsAsTab: false)
    static let globex = SavedFilter(
        id: "globex", name: "Globex",
        filter: PullRequestFilter([FilterCondition(field: .organization, values: ["globex"])]),
        showsAsTab: false)
    static let readyToMerge = SavedFilter(
        id: "approved-and-clean", name: "Approved and clean",
        filter: PullRequestFilter([FilterCondition(field: .status, values: ["open"]),
                                   FilterCondition(field: .merge, values: ["clean"]),
                                   FilterCondition(field: .review, values: ["approved"])]))

    /// The shape of the filter Figma row 11 draws: conflicts or behind in api or web, not by a
    /// bot, or with a review requested from me and not a draft.
    static let figmaFilter = PullRequestFilter(sets: [
        FilterConditionSet([FilterCondition(field: .merge, values: ["conflicts", "behind"]),
                            FilterCondition(field: .repository, values: ["acme/api", "acme/web"]),
                            FilterCondition(field: .author, .isNot, values: [MockCast.deployPreviewBot.login])]),
        FilterConditionSet([FilterCondition(field: .review, values: [FilterValues.waitingOnMe]),
                            FilterCondition(field: .status, .isNot, values: ["draft"])]),
    ])

    /// A filter far longer than anyone writes, to show the middle scrolls and the top and
    /// bottom stay put.
    static let longFilter = PullRequestFilter(sets: figmaFilter.sets + [
        FilterConditionSet([FilterCondition(field: .organization, values: ["globex"]),
                            FilterCondition(field: .status, .isNot, values: ["draft"]),
                            FilterCondition(field: .merge, .isNot, values: ["clean"])]),
        FilterConditionSet([FilterCondition(field: .author, values: [MockCast.samRivera.login, MockCast.maxChen.login,
                                                                     MockCast.joLindqvist.login, MockCast.lenaOkafor.login,
                                                                     MockCast.tomasReyes.login, MockCast.miraHolm.login]),
                            FilterCondition(field: .review, values: ["changesRequested", "reviewRequired"])]),
        FilterConditionSet([FilterCondition(field: .repository, values: ["acme/infra", "acme/docs", "globex/billing"]),
                            FilterCondition(field: .checks, values: ["failed", "running"])]),
    ])

    /// A configuration whose saved filters are the defaults and four more.
    static func filterStore(_ filters: [SavedFilter] = [blockedInAPI, readyToMerge, agents, globex]) -> ConfigurationStore {
        let store = SettingsPreviews.store()
        _ = try? store.prepare(author: .app)
        for filter in filters { _ = try? store.addSavedFilter(filter, author: .mainWindow) }
        return store
    }

    /// The main window over that configuration, with the window writing saved filters to it
    /// and taking its changes back, as the app does.
    static func app(_ store: ConfigurationStore = filterStore(), configure: (AppModel) -> Void = { _ in }) -> AppModel {
        let world = MockWorld.standard
        let configuration = SettingsPreviews.model(store)
        let app = AppModel(index: world.index, now: world.now, selection: MockWorld.workedExample, build: .preview)
        app.savedFilterStore = configuration
        configuration.onApply = { [weak app] snapshot, previous in app?.apply(snapshot, previous: previous) }
        app.apply(configuration.snapshot, previous: nil)
        configure(app)
        return app
    }

    static func window(_ app: AppModel, selection: MainWindowSelection? = nil) -> AnyView {
        ListAndDetailsPreviews.window(app, selection: selection)
    }

    /// The window with a popover's content drawn where it opens: `at` is its top-leading
    /// corner in the window's content.
    static func window(_ app: AppModel, popover: some View, at origin: CGPoint,
                       second: (view: AnyView, origin: CGPoint)? = nil, selection: MainWindowSelection? = nil) -> AnyView {
        AnyView(ZStack(alignment: .topLeading) {
            ListAndDetailsPreviews.window(app, selection: selection)
            popover
                .modifier(PopoverChrome())
                .offset(x: origin.x, y: origin.y)
            if let second {
                second.view
                    .modifier(PopoverChrome())
                    .offset(x: second.origin.x, y: second.origin.y)
            }
        })
    }

    /// Where the view editor opens: under its button at the trailing end of the list's header,
    /// centred on it, as a popover is.
    static let viewEditorOrigin = CGPoint(x: 303, y: 40)
    /// Where Save List…'s popover opens, under its button in the list's header.
    static let saveListPopoverOrigin = CGPoint(x: 345, y: 40)

    /// Needs my review as Figma row E.8 draws it: a description, and as saved, one set, a
    /// review requested from me.
    static let drawnNeedsMyReview: SavedFilter = {
        var list = SavedFilter.needsMyReview
        list.description = "Reviews asked of me or my teams, and my own that are stuck"
        return list
    }()

    /// What row E.8 has tried on it: a second set, mine with a check failed, sorted by checks
    /// then updated, and grouped by repository with the most pull requests first.
    static let drawnFilter = PullRequestFilter(sets: [
        FilterConditionSet([FilterCondition(field: .review, values: [FilterValues.waitingOnMe])]),
        FilterConditionSet([FilterCondition(field: .author, values: [FilterValues.me]),
                            FilterCondition(field: .checks, values: ["failed"])]),
    ])
    static let drawnArrangement = ListArrangement(sortLevels: [ListSortLevel(.checks), ListSortLevel(.updated)],
                                                  grouping: ListGrouping(by: .repository, order: .count))

    /// The window with the drawn list chosen and row E.8's changes tried on it.
    static func drawnApp() -> AppModel {
        let store = filterStore([])
        _ = try? store.changeSavedFilter(id: SavedFilter.needsMyReview.id, author: .mainWindow) { $0 = drawnNeedsMyReview }
        return app(store) { app in
            app.chooseFilter(SavedFilter.needsMyReview.id)
            app.applyFilter(drawnFilter)
            app.setArrangement(drawnArrangement)
        }
    }

    static func states() -> [SettingsPreviews.State] {
        [
            // The right-click menu on a list's row in the navigation list, drawn as a list of
            // its items.
            State(name: "filters-row-menu") {
                window(app(), popover: TabMenuPreview(items: TabMenuPreview.savedFilterItems), at: CGPoint(x: 120, y: 100),
                       selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },

            // Pinned in docs/reference-renders/default-window. The view editor as row E.8
            // draws it: a saved list with a description, a filter of two sets, two sort levels
            // and a grouping, tried and not saved, so the list behind is grouped and Edited.
            State(name: "list-and-details-view-editor") {
                let app = drawnApp()
                return window(app, popover: ViewEditor(model: app), at: viewEditorOrigin,
                              selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },
            // Pinned. On Pull Requests: no List section and no Delete, Clear and Save List… in
            // the footer. A filter is tried, and Pull Requests is kept sorted by status.
            State(name: "list-and-details-view-editor-pull-requests") {
                let app = app { app in
                    app.applyFilter(blockedInAPI.filter)
                    app.setArrangement(ListArrangement(sortLevels: [ListSortLevel(.status)]))
                }
                return window(app, popover: ViewEditor(model: app), at: viewEditorOrigin)
            },
            // Pinned. A saved list with no sort and no grouping and nothing changed: the Sort
            // section says the order plainly, and Revert and Save are disabled.
            State(name: "list-and-details-view-editor-plain") {
                let app = app { $0.chooseFilter(SavedFilter.mine.id) }
                return window(app, popover: ViewEditor(model: app), at: viewEditorOrigin,
                              selection: MainWindowSelection(listID: SavedFilter.mine.id))
            },
            // On Pull Requests with no filter: the quick starts.
            State(name: "filters-view-editor-empty") {
                let app = app()
                return window(app, popover: ViewEditor(model: app), at: viewEditorOrigin)
            },
            // A very long filter on a short window: the sections scroll in a render's height and
            // the footer stays.
            State(name: "filters-view-editor-long") {
                let app = app { $0.applyFilter(longFilter) }
                return window(app, popover: ViewEditor(model: app), at: viewEditorOrigin)
            },
            // A line just added, with its value picker open over the editor: values with their
            // counts, narrowed by what is typed.
            State(name: "filters-view-editor-value-picker") {
                let app = app { $0.applyFilter(figmaFilter) }
                var draft = FilterDraft(figmaFilter)
                let line = draft.addCondition(toSet: draft.sets[1].id, field: .author)
                let picker = ValuePicker(draft: .constant(draft), conditionID: line, choices: app.valueChoices(for: .author))
                return window(app, popover: ViewEditor(model: app, draft: draft), at: viewEditorOrigin,
                              second: (AnyView(picker), CGPoint(x: 560, y: 330)))
            },
            State(name: "filters-view-editor-value-picker-statuses") {
                let app = app { $0.applyFilter(figmaFilter) }
                let draft = FilterDraft(figmaFilter)
                let line = draft.sets[0].conditions[0].id
                let picker = ValuePicker(draft: .constant(draft), conditionID: line,
                                         choices: app.valueChoices(for: draft.sets[0].conditions[0].field))
                return window(app, popover: ViewEditor(model: app, draft: draft), at: viewEditorOrigin,
                              second: (AnyView(picker), CGPoint(x: 640, y: 150)))
            },
            // Delete List… asks in the footer, and says History keeps it.
            State(name: "filters-view-editor-delete") {
                let app = drawnApp()
                return window(app, popover: ViewEditor(model: app, confirmingDelete: true), at: viewEditorOrigin,
                              selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },
            // Save as New List… asks for a name, filled in as a copy of the list's.
            State(name: "filters-view-editor-save-as-new") {
                let app = drawnApp()
                return window(app, popover: ViewEditor(model: app), at: viewEditorOrigin,
                              second: (AnyView(NewListPopover(model: app)), CGPoint(x: 555, y: 745)),
                              selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },

            // Tried and not saved: "Filtered" after the list's title.
            State(name: "filters-applied") {
                window(app { $0.applyFilter(figmaFilter) })
            },
            // Tried on a saved filter's list.
            State(name: "filters-applied-on-a-saved-filter") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    var draft = FilterDraft(app.currentFilter)
                    let line = draft.addCondition(toSet: draft.sets.first?.id, field: .checks)
                    draft.addValue("failed", to: line)
                    draft.addValue("running", to: line)
                    app.applyFilter(draft.filter)
                })
            },
            State(name: "filters-applied-no-matches") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    app.applyFilter(PullRequestFilter([FilterCondition(field: .organization, values: ["globex"]),
                                                       FilterCondition(field: .status, values: ["inMergeQueue"])]))
                })
            },
            // A saved list renamed, described and grouped in the view editor and not saved: the
            // header shows the name and description tried, and Edited.
            State(name: "filters-edited-name-and-grouping") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    app.applyListName("Mine, by repository")
                    app.applyListDescription("What I opened, grouped")
                    app.setArrangement(ListArrangement(grouping: ListGrouping(by: .repository)))
                }, selection: MainWindowSelection(listID: SavedFilter.mine.id))
            },
            // Pinned in docs/reference-renders/default-window. Pull Requests with a filter
            // applied: "Filtered", the count out of every open pull request, and Clear, Save
            // List… and the view editor's button.
            State(name: "list-and-details-filtered") {
                window(app { $0.applyFilter(blockedInAPI.filter) })
            },
            // Save List…'s popover open under its button, the name filled in. Focus and the
            // selected text cannot be drawn offscreen.
            State(name: "list-and-details-save-list-popover") {
                let app = app { $0.applyFilter(blockedInAPI.filter) }
                return window(app, popover: NewListPopover(model: app), at: saveListPopoverOrigin)
            },
            // A saved list whose filter is changed and not saved: "Edited", Revert, Save and
            // the view editor's button.
            State(name: "list-and-details-edited") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    var draft = FilterDraft(app.currentFilter)
                    let line = draft.addCondition(toSet: draft.sets.first?.id, field: .checks)
                    draft.addValue("failed", to: line)
                    draft.addValue("running", to: line)
                    app.applyFilter(draft.filter)
                }, selection: MainWindowSelection(listID: SavedFilter.mine.id))
            },
        ]
    }

    private static func State(name: String, size: CGSize = size, _ view: @escaping () -> AnyView) -> SettingsPreviews.State {
        SettingsPreviews.State(name: name, size: size, view: view)
    }
}

/// A list row's right-click menu, drawn as its items for a render. The items are the ones
/// `SavedFilterRowMenu` puts in its menu.
struct TabMenuPreview: View {
    static let savedFilterItems = ["Rename\u{2026}", "Edit List\u{2026}", "Duplicate", "-", "Delete\u{2026}"]
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { position, item in
                if item == "-" {
                    Divider().padding(.vertical, 4).padding(.horizontal, 8)
                } else {
                    Text(item)
                        .font(.system(size: 13))
                        .foregroundStyle(position == 0 ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(position == 0 ? Color.accentColor : Color.clear))
                }
            }
        }
        .padding(5)
        .frame(width: 220)
    }
}
