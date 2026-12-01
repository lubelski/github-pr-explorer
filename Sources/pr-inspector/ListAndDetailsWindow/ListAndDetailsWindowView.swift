import PRInspectorCore
import SwiftUI

// The main window: a navigation list and the list of pull requests, with no diff (Figma rows
// D.7, E.1 to E.5 and F.7). The details pane that sat beside the list went on 2026-11-30, by the
// owner's decision: "nix details pane altogether. just lean in on big PR rows in the main
// list." The two columns are the system's split view (`ColumnSplitView`), the navigation list
// is the system's list, and the list of pull requests is the system's table
// (`PullRequestTable`), so selecting, the arrow keys, Tab between them, dragging the column
// edges and opening a pull request with a double-click or Return all behave as they do in other
// Mac apps.
//
// What is selected is `MainWindowSelectionModel`'s, so it is remembered. Settings is a window of
// its own (`SettingsWindow`), which the cog in the title bar opens.

/// The window: navigation list, then the list.
struct ListAndDetailsWindowView: View {
    @Bindable var model: AppModel
    @Bindable var windowSelection: MainWindowSelectionModel
    /// Which section the Settings window shows, so the cog can open it.
    let settingsNavigation: SettingsNavigation
    var updater: AppUpdater

    /// Below this window width the title bar's update indicator shows only its symbol, so the
    /// status at the right end does not run into the centered name.
    static let compactTitleBarWidth: CGFloat = 1200

    /// The size the window first opens at.
    static let defaultSize = CGSize(width: 1480, height: 900)

    /// The window's least height.
    static let minimumHeight: CGFloat = 560

    /// The window's least width, with or without the navigation list: each column at its least.
    /// Narrower than the table's columns, which then scroll sideways.
    static func minimumWidth(showsNavigationList: Bool) -> CGFloat {
        typealias Widths = ColumnSplitView.Widths
        return (showsNavigationList ? Widths.navigation.least + 1 : 0) + Widths.listLeast
    }

    @State private var windowWidth: CGFloat = 0
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ColumnSplitView(
            showsNavigationList: windowSelection.showsNavigationList,
            autosaveName: windowSelection.columnWidthsAutosaveName,
            navigation: AnyView(NavigationList(model: model, windowSelection: windowSelection)),
            list: AnyView(ListAndDetailsList(model: model, windowSelection: windowSelection)),
            navigationListCollapsed: { [windowSelection] collapsed in windowSelection.setNavigationListShown(!collapsed) })
        .background(Style.surface)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        .standardTitleBar(leading: AnyView(NavigationListButton(windowSelection: windowSelection))) {
            TitleBarStatus(model: model, updater: updater, compact: windowWidth < Self.compactTitleBarWidth,
                           openSettings: { [settingsOpener] in settingsOpener.open() })
        }
        .environment(\.openSettingsSection, openSettingsSection)
        .environment(\.shorthands, model.shorthands)
        .onAppear { windowSelection.validate() }
        .onChange(of: model.savedFilters.map(\.id)) { _, _ in windowSelection.validate() }
        // A list the model chose by itself, such as one just saved or duplicated, is selected.
        .onChange(of: model.selectedFilterID) { _, id in windowSelection.followChosenFilter(id) }
    }

    private var settingsOpener: SettingsOpener {
        SettingsOpener(navigation: settingsNavigation, openWindow: openWindow)
    }

    private var openSettingsSection: OpenSettingsSectionAction {
        OpenSettingsSectionAction { [settingsOpener] section in settingsOpener.open(section) }
    }
}

// MARK: - The list

/// The list of pull requests: a header with the list's name, its count and the view editor's
/// button, then the table of tall rows (`PullRequestTable`), in the list's sort and grouping as
/// shown (`ListArrangement`), which may be a trial from the view editor.
///
/// A click selects, Up and Down select as they move, Shift and Command add to the selection,
/// and a double-click or Return opens what is selected in windows of their own. Command-Return
/// opens it on GitHub, and a Command-click on something a row names on GitHub opens that. A
/// right-click offers the opens, the copies and the row's other places on GitHub. A click on
/// empty space clears nothing. A click on a column's header that sorts changes the list's one
/// sort, as the view editor does, so a saved list says Edited until it is saved. A right-click
/// on the header turns columns on and off, the same way.
///
/// A grouped list puts a heading before each group, with the group's name and count, that opens
/// and closes it. The arrow keys pass over the headings. Closing the group that holds the
/// selection keeps the selection; the row shows again when the group opens.
struct ListAndDetailsList: View {
    @Bindable var model: AppModel
    let windowSelection: MainWindowSelectionModel
    /// The pull request window's opener, which the app always sets.
    @Environment(\.pullRequestWindowOpener) private var opener
    /// How an address on GitHub opens.
    @Environment(\.gitHubOpener) private var gitHubOpener
    /// Set in renders, whose window is never in front.
    @Environment(\.listSelectionLooksFocused) private var selectionLooksFocused

    var body: some View {
        let arranged = model.arrangedPullRequests()
        VStack(spacing: 0) {
            header(count: arranged.count)
            if arranged.pullRequests.isEmpty {
                Divider()
                QuietEmptyState(text: "No open pull requests here.")
                    .background(Style.surface)
            } else {
                PullRequestTable(
                    items: items(arranged),
                    selectedID: windowSelection.selection.pullRequestID,
                    firstSortLevel: model.lists.arrangement.sortLevels.first,
                    hiddenColumns: model.lists.arrangement.hiddenColumns,
                    revealKey: windowSelection.selection.listID,
                    selectionLooksFocused: selectionLooksFocused,
                    commands: windowSelection.tableCommands,
                    actions: actions)
                .onAppear { windowSelection.revealSelection(in: arranged) }
                // Another list, or another sort or grouping: a selection in a group that only
                // starts closed is shown.
                .onChange(of: model.lists.chosen) { _, _ in
                    windowSelection.revealSelection(in: model.arrangedPullRequests())
                }
            }
        }
        .background(Style.surface)
    }

    /// The table's lines: headings and rows. In a list grouped by repository, a row leaves out
    /// the repository its heading names.
    private func items(_ arranged: ArrangedPullRequests) -> [PullRequestTableItem] {
        let omits = model.lists.arrangement.rowOmits
        let shorthands = model.shorthands
        let now = model.now
        let sizes = model.sizeBreakdowns
        return PullRequestTableItem.items(arranged, isOpen: { windowSelection.isGroupOpen($0) }) { pullRequest in
            PullRequestTableRow(pullRequest: pullRequest, states: model.states(for: pullRequest), now: now,
                                shorthands: shorthands, omitting: omits,
                                breakdown: sizes.breakdown(for: pullRequest.repository), kinds: sizes.kinds)
        }
    }

    private var actions: PullRequestTable.Actions {
        let arranged = { [model] in model.arrangedPullRequests() }
        return PullRequestTable.Actions(
            select: { [windowSelection] id in windowSelection.selectPullRequest(id) },
            open: { [opener] ids in ids.forEach { opener?.open($0) } },
            openOnGitHub: { [gitHubOpener] addresses in gitHubOpener.open(addresses) },
            copy: { PullRequestPasteboard.copy($0) },
            keyStateChanged: { [windowSelection] state in windowSelection.listKeyState = state },
            toggleHeading: { [windowSelection] id in
                guard let group = arranged().groups?.first(where: { $0.id == id }) else { return }
                windowSelection.setGroup(group, open: !windowSelection.isGroupOpen(group))
            },
            sortByHeader: { [model] key in
                model.setArrangement(model.lists.arrangement.sortedFromHeader(by: key))
            },
            showColumn: { [model] column, isShown in
                model.setArrangement(model.lists.arrangement.showing(column, isShown))
            })
    }

    /// The list's name as shown: on a saved list, the name tried in the view editor.
    private var title: String {
        model.selectedFilter.isPullRequests ? NavigationListRow.title(of: model.selectedFilter) : model.lists.name
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let mark = model.lists.mark {
                        Text(mark.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .help(mark.help)
                    }
                }
                // The count, then the list's description where it has one, on one line, so the
                // header is the same height whichever list is shown.
                Text(model.lists.headerLine(matching: count, open: model.openPullRequests.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(model.lists.description ?? "")
            }
            Spacer(minLength: 8)
            ListAndDetailsHeaderButtons(model: model)
            ViewEditorButton(model: model)
        }
        .layoutProbe("list.header")
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The buttons before the view editor's button while the list is changed and not saved: Clear
/// and Save List… on Pull Requests, Revert and Save on a saved list
/// (`ListFilterState.headerButtons`). They do what the view editor's footer does.
struct ListAndDetailsHeaderButtons: View {
    @Bindable var model: AppModel

    var body: some View {
        ForEach(model.headerButtons) { button in
            Group {
                switch button.kind {
                case .clear, .revert:
                    Button(button.title) { model.revertTypedTextAndChange() }
                case .save:
                    Button(button.title) {
                        model.commitTypedText()
                        model.saveChangeToSelectedList()
                    }
                case .saveList, .saveAsNewList:
                    Button(button.title) {
                        model.commitTypedText()
                        model.showsSaveListPopover.toggle()
                    }
                    .popover(isPresented: $model.showsSaveListPopover, arrowEdge: .bottom) {
                        NewListPopover(model: model) { model.showsSaveListPopover = false }
                    }
                case .deleteList:
                    EmptyView()
                }
            }
            .controlSize(.small)
            .disabled(!button.isEnabled)
            .help(button.help)
        }
    }
}
