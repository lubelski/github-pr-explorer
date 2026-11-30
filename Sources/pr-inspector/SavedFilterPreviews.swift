import AppKit
import PRInspectorCore
import SwiftUI

/// The render states for lists: a list's menu in the navigation list, the Filter popover, a
/// filter applied and not saved, and editing a list from its row (Figma rows 11 and 13). Each fills a temporary configuration folder of its own, removed when the renders are
/// done. The data is the mock world.
///
/// A popover or a menu cannot be drawn offscreen, so a popover's content is drawn over the
/// window where it would open, in a popover's rounded frame with a shadow, and a row's menu is
/// drawn as a plain list of its items. The content is the real view.
@MainActor
enum SavedFilterPreviews {
    static let size = CGSize(width: 1560, height: 940)

    // MARK: Sample saved filters, placeholder names only

    static let blockedInAPI = SavedFilter(
        id: "blocked-in-api", name: "Blocked in api",
        filter: PullRequestFilter([FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed"]),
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
        id: "ready-to-merge", name: "Ready to merge",
        filter: PullRequestFilter([FilterCondition(field: .status, values: ["ready"]),
                                   FilterCondition(field: .draft, values: ["false"])]))

    /// The filter Figma row 11 draws: blocked or changes requested in api or web, not by a bot,
    /// or with a review requested from me and not a draft.
    static let figmaFilter = PullRequestFilter(sets: [
        FilterConditionSet([FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed", "changesRequested"]),
                            FilterCondition(field: .repository, values: ["acme/api", "acme/web"]),
                            FilterCondition(field: .author, .isNot, values: [MockCast.deployPreviewBot.login])]),
        FilterConditionSet([FilterCondition(field: .reviewState, values: [FilterValues.waitingOnMe]),
                            FilterCondition(field: .draft, values: ["false"])]),
    ])

    /// A filter far longer than anyone writes, to show the middle scrolls and the top and
    /// bottom stay put.
    static let longFilter = PullRequestFilter(sets: figmaFilter.sets + [
        FilterConditionSet([FilterCondition(field: .organization, values: ["globex"]),
                            FilterCondition(field: .status, .isNot, values: ["draft", "ready"])]),
        FilterConditionSet([FilterCondition(field: .author, values: [MockCast.samRivera.login, MockCast.maxChen.login,
                                                                     MockCast.joLindqvist.login, MockCast.lenaOkafor.login,
                                                                     MockCast.tomasReyes.login, MockCast.miraHolm.login]),
                            FilterCondition(field: .reviewState, values: ["changesRequested", "reviewRequired"])]),
        FilterConditionSet([FilterCondition(field: .repository, values: ["acme/infra", "acme/docs", "globex/billing"]),
                            FilterCondition(field: .status, values: ["failing", "running"])]),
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

    /// Where the Filter popover opens, under the filter button at the trailing end of the list's
    /// title bar.
    static let filterPopoverOrigin = CGPoint(x: 300, y: 30)
    /// Where Save List…'s popover opens, under its button in the list's header.
    static let saveListPopoverOrigin = CGPoint(x: 345, y: 40)
    /// Where a list's popover opens, beside its row in the navigation list.
    static func rowPopoverOrigin(_ y: CGFloat) -> CGPoint { CGPoint(x: 210, y: y) }

    static func states() -> [SettingsPreviews.State] {
        [
            // The right-click menu on a list's row in the navigation list, drawn as a list of
            // its items.
            State(name: "filters-row-menu") {
                window(app(), popover: TabMenuPreview(items: TabMenuPreview.savedFilterItems), at: CGPoint(x: 120, y: 100),
                       selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },

            // The Filter popover with nothing yet: the starter.
            State(name: "filters-popover-empty") {
                let app = app()
                return window(app, popover: FilterPopover(model: app), at: filterPopoverOrigin)
            },
            // The filter Figma row 11 draws, counted live.
            State(name: "filters-popover") {
                let app = app()
                return window(app, popover: FilterPopover(model: app, draft: FilterDraft(figmaFilter)), at: filterPopoverOrigin)
            },
            // Opened on a saved filter's list, it starts from that filter.
            State(name: "filters-popover-from-a-saved-filter") {
                let app = app { $0.chooseFilter(SavedFilter.mine.id) }
                var draft = FilterDraft(app.currentFilter)
                let line = draft.addCondition(toSet: draft.sets.first?.id, field: .status)
                draft.addValue("checkFailed", to: line)
                draft.addValue("failing", to: line)
                return window(app, popover: FilterPopover(model: app, draft: draft), at: filterPopoverOrigin)
            },
            // A very long filter: the middle scrolls, the top and the footer stay.
            State(name: "filters-popover-long") {
                let app = app()
                return window(app, popover: FilterPopover(model: app, draft: FilterDraft(longFilter)), at: filterPopoverOrigin)
            },
            // A line just added, with its value picker open over the popover: values with
            // their counts, narrowed by what is typed.
            State(name: "filters-popover-value-picker") {
                let app = app()
                var draft = FilterDraft(figmaFilter)
                let line = draft.addCondition(toSet: draft.sets[1].id, field: .author)
                let picker = ValuePicker(draft: .constant(draft), conditionID: line, choices: app.valueChoices(for: .author))
                return window(app, popover: FilterPopover(model: app, draft: draft), at: filterPopoverOrigin,
                              second: (AnyView(picker), CGPoint(x: 330, y: 360)))
            },
            State(name: "filters-popover-value-picker-statuses") {
                let app = app()
                var draft = FilterDraft(figmaFilter)
                let line = draft.sets[0].conditions[0].id
                let picker = ValuePicker(draft: .constant(draft), conditionID: line, choices: app.valueChoices(for: .status))
                return window(app, popover: FilterPopover(model: app, draft: draft), at: filterPopoverOrigin,
                              second: (AnyView(picker), CGPoint(x: 470, y: 205)))
            },
            // Save as List… asks for a name in the footer.
            State(name: "filters-popover-saving") {
                let app = app()
                return window(app, popover: FilterPopover(model: app, draft: FilterDraft(figmaFilter), saving: true),
                              at: filterPopoverOrigin)
            },

            // Applied and not saved: "Filtered" after the list's title.
            State(name: "filters-applied") {
                window(app { $0.applyFilter(figmaFilter) })
            },
            // Applied on a saved filter's list.
            State(name: "filters-applied-on-a-saved-filter") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    var draft = FilterDraft(app.currentFilter)
                    let line = draft.addCondition(toSet: draft.sets.first?.id, field: .status)
                    draft.addValue("checkFailed", to: line)
                    draft.addValue("changesRequested", to: line)
                    app.applyFilter(draft.filter)
                })
            },
            State(name: "filters-applied-no-matches") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    app.applyFilter(PullRequestFilter([FilterCondition(field: .organization, values: ["globex"]),
                                                       FilterCondition(field: .status, values: ["merging"])]))
                })
            },
            // Pinned in docs/reference-renders/default-window. Pull Requests with a filter
            // applied: "Filtered", the count out of every open pull request, and Clear, Save
            // List… and Filter….
            State(name: "list-and-details-filtered") {
                window(app { $0.applyFilter(blockedInAPI.filter) })
            },
            // Save List…'s popover open under its button, the name filled in. Focus and the
            // selected text cannot be drawn offscreen.
            State(name: "list-and-details-save-list-popover") {
                let app = app { $0.applyFilter(blockedInAPI.filter) }
                return window(app, popover: SaveListPopover(model: app, filter: app.currentFilter), at: saveListPopoverOrigin)
            },
            // A saved list whose filter is changed and not saved: "Edited", Revert, Save and
            // Filter….
            State(name: "list-and-details-edited") {
                window(app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    var draft = FilterDraft(app.currentFilter)
                    let line = draft.addCondition(toSet: draft.sets.first?.id, field: .status)
                    draft.addValue("checkFailed", to: line)
                    draft.addValue("changesRequested", to: line)
                    app.applyFilter(draft.filter)
                }, selection: MainWindowSelection(listID: SavedFilter.mine.id))
            },
            // Editing a list, from Edit Filter… on its row in the navigation list.
            State(name: "filters-edit-saved-filter") {
                let store = filterStore()
                _ = try? store.changeSavedFilter(id: SavedFilter.needsMyReview.id, author: .mainWindow) { saved in
                    saved.filter = PullRequestFilter(sets: [
                        FilterConditionSet([FilterCondition(field: .reviewState, values: [FilterValues.waitingOnMe]),
                                            FilterCondition(field: .draft, values: ["false"])]),
                        FilterConditionSet([FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed"]),
                                            FilterCondition(field: .repository, values: ["acme/api"])]),
                    ])
                }
                let app = app(store) { $0.chooseFilter(SavedFilter.needsMyReview.id) }
                return window(app, popover: SavedFilterPopover(model: app, saved: app.selectedFilter),
                              at: rowPopoverOrigin(36), selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },
            // Delete Filter… asks in place, and says History keeps it.
            State(name: "filters-edit-saved-filter-delete") {
                let app = app { $0.chooseFilter(blockedInAPI.id) }
                return window(app, popover: SavedFilterPopover(model: app, saved: app.selectedFilter, confirmingDelete: true),
                              at: rowPopoverOrigin(92), selection: MainWindowSelection(listID: blockedInAPI.id))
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
    static let savedFilterItems = ["Rename\u{2026}", "Edit Filter\u{2026}", "Duplicate", "-", "Delete\u{2026}"]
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
