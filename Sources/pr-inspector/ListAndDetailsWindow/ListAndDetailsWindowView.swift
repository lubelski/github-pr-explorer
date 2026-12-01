import PRInspectorCore
import SwiftUI

// The main window: a navigation list, a list of pull requests and a details pane, with no diff
// (Figma rows D.7 and E.1 to E.5). The three columns are the system's split view
// (`ColumnSplitView`), and the two lists are the system's list, so selecting, the arrow keys,
// Tab between the lists, dragging the column edges and opening a pull request with a
// double-click or Return all behave as they do in other Mac apps.
//
// What is selected is `MainWindowSelectionModel`'s, so it is remembered. Settings opens over the
// window as a sheet (`SettingsSheet`).

/// The window: navigation list, list, details.
struct ListAndDetailsWindowView: View {
    @Bindable var model: AppModel
    @Bindable var windowSelection: MainWindowSelectionModel
    @Bindable var settingsPresenter: SettingsPresenter
    var updater: AppUpdater
    let settings: SettingsSheetContext

    /// Below this window width the title bar's update indicator shows only its symbol, so the
    /// status at the right end does not run into the centered name.
    static let compactTitleBarWidth: CGFloat = 1200

    /// The size the window first opens at.
    static let defaultSize = CGSize(width: 1480, height: 900)

    /// The window's least height.
    static let minimumHeight: CGFloat = 560

    /// The window's least width, with or without the navigation list: each column at its least.
    static func minimumWidth(showsNavigationList: Bool) -> CGFloat {
        typealias Widths = ColumnSplitView.Widths
        return (showsNavigationList ? Widths.navigation.least + 1 : 0) + Widths.list.least + 1 + Widths.detailsLeast
    }

    @State private var windowWidth: CGFloat = 0

    var body: some View {
        ColumnSplitView(
            showsNavigationList: windowSelection.showsNavigationList,
            autosaveName: windowSelection.columnWidthsAutosaveName,
            navigation: AnyView(NavigationList(model: model, windowSelection: windowSelection)),
            list: AnyView(ListAndDetailsList(model: model, windowSelection: windowSelection)),
            details: AnyView(details.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)),
            navigationListCollapsed: { [windowSelection] collapsed in windowSelection.setNavigationListShown(!collapsed) })
        .background(Style.surface)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        .standardTitleBar(leading: AnyView(NavigationListButton(windowSelection: windowSelection))) {
            TitleBarStatus(model: model, updater: updater, compact: windowWidth < Self.compactTitleBarWidth,
                           openSettings: { [settingsPresenter] in settingsPresenter.open() })
        }
        .sheet(isPresented: $settingsPresenter.isPresented) {
            SettingsSheet(presenter: settingsPresenter, settings: settings)
        }
        .environment(\.openSettingsSection, openSettingsSection)
        .environment(\.shorthands, model.shorthands)
        .onAppear { windowSelection.validate() }
        .onChange(of: model.savedFilters.map(\.id)) { _, _ in windowSelection.validate() }
        // A list the model chose by itself, such as one just saved or duplicated, is selected.
        .onChange(of: model.selectedFilterID) { _, id in windowSelection.followChosenFilter(id) }
    }

    private var openSettingsSection: OpenSettingsSectionAction {
        OpenSettingsSectionAction { [settingsPresenter] section in settingsPresenter.open(section) }
    }

    // MARK: The details pane

    @ViewBuilder
    private var details: some View {
        if let id = windowSelection.selection.pullRequestID {
            if let pullRequest = model.index.pullRequest(id: id) {
                PullRequestDetails(model: model, pullRequest: pullRequest)
                    .id(id)
            } else {
                QuietEmptyState(text: "This pull request is not on this Mac right now.")
            }
        } else {
            QuietEmptyState(text: "Choose a pull request to see its details.")
        }
    }
}

// MARK: - The list

/// The list of pull requests: a header with the list's name, its count and the view editor's
/// button, then rows of three lines each, on the system's list, in the list's sort and grouping
/// as shown (`ListArrangement`), which may be a trial from the view editor.
///
/// A click selects, Up and Down select as they move, and a double-click or Return opens the
/// selected pull request in its own window. A click on empty space clears nothing: the system
/// list would clear the selection, and the binding refuses that.
///
/// A grouped list puts each group in a section of the system's list, with a heading of the
/// group's name and count that opens and closes it. The arrow keys move through the pull
/// requests and pass over the headings, as the system list does. Closing the group that holds
/// the selection keeps the selection and its details; the row shows again when the group opens.
struct ListAndDetailsList: View {
    @Bindable var model: AppModel
    let windowSelection: MainWindowSelectionModel
    /// The pull request window's opener, which the app always sets.
    @Environment(\.pullRequestWindowOpener) private var opener

    var body: some View {
        let arranged = model.arrangedPullRequests()
        let pullRequests = arranged.pullRequests
        let omits = model.lists.arrangement.rowOmits
        let selected = windowSelection.selection.pullRequestID
        VStack(spacing: 0) {
            header(count: arranged.count)
            Divider()
            if pullRequests.isEmpty {
                QuietEmptyState(text: "No open pull requests here.")
                    .background(Style.surface)
            } else {
                ScrollViewReader { proxy in
                    List(selection: Binding(get: { selected },
                                            set: { id in if let id { windowSelection.selectPullRequest(id) } })) {
                        if let groups = arranged.groups {
                            ForEach(groups) { group in
                                Section(isExpanded: Binding(get: { windowSelection.isGroupOpen(group) },
                                                            set: { windowSelection.setGroup(group, open: $0) })) {
                                    ForEach(group.pullRequests) { pullRequest in
                                        ListAndDetailsRowView(row: row(pullRequest, omitting: omits))
                                            .tag(pullRequest.id)
                                            .id(pullRequest.id)
                                    }
                                } header: {
                                    ListAndDetailsGroupHeading(group: group, isOpen: windowSelection.isGroupOpen(group)) {
                                        windowSelection.setGroup(group, open: !windowSelection.isGroupOpen(group))
                                    }
                                }
                            }
                        } else {
                            ForEach(pullRequests) { pullRequest in
                                ListAndDetailsRowView(row: row(pullRequest))
                                    .tag(pullRequest.id)
                                    .id(pullRequest.id)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .contextMenu(forSelectionType: PullRequest.ID.self) { ids in
                        if let id = ids.first, ids.count == 1, let opener {
                            Button("Open in Window") { opener.open(id) }
                        }
                    } primaryAction: { ids in
                        if let id = ids.first, ids.count == 1 { opener?.open(id) }
                    }
                    .onAppear {
                        windowSelection.revealSelection(in: arranged)
                        if let selected { proxy.scrollTo(selected, anchor: .center) }
                    }
                    // Another list, or another sort or grouping: a selection in a group that
                    // only starts closed is shown.
                    .onChange(of: model.lists.chosen) { _, _ in
                        windowSelection.revealSelection(in: model.arrangedPullRequests())
                    }
                }
            }
        }
        .background(Style.surface)
    }

    /// A row. In a list grouped by repository or by author, its second line leaves out what
    /// the group's heading says.
    private func row(_ pullRequest: PullRequest, omitting omitted: ListAndDetailsRow.Omitted = .nothing) -> ListAndDetailsRow {
        let shorthands = model.shorthands
        let author = model.index.viewer.isViewer(pullRequest.author) ? "you" : shorthands.name(for: pullRequest.author).text
        return ListAndDetailsRow(pullRequest: pullRequest, status: model.status(for: pullRequest), now: model.now,
                                 repositoryName: shorthands.name(for: pullRequest.repository).text, authorName: author,
                                 omitting: omitted)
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
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A group's heading in a grouped list: a disclosure triangle, the group's name and how many
/// pull requests it holds. A click anywhere on it opens or closes the group.
struct ListAndDetailsGroupHeading: View {
    /// The system list's inset of a header cell from its row's edges: 8 points left, 9 right.
    static let cellInset: CGFloat = 9
    /// The system list's padding above and below a section header's content.
    static let cellPadding: CGFloat = 4

    let group: PullRequestGroup
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .frame(width: 10)
            Text(group.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(group.pullRequests.count)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(.leading, 3)
        .padding(.trailing, 12)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The system list pins the heading under the list's header while its group scrolls
        // under it. It puts the heading in a cell 4 points taller above and below, inset 8
        // points from the row's left edge and 9 from its right, and fills the rest of the
        // pinned row with a system material. So the heading's own fill reaches the whole row,
        // and no row shows above, below or beside a pinned heading.
        .background {
            Style.surface
                .padding(.horizontal, -Self.cellInset)
                .padding(.vertical, -Self.cellPadding)
                .ignoresSafeArea()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(group.accessibilityLabel)
        .accessibilityValue(isOpen ? "Open" : "Closed")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: isOpen ? "Close" : "Open", toggle)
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

// MARK: - A row

/// One row: always three lines. The title cut at one line with the status badge at its right,
/// who and where, and the lines changed by kind of file, drawn quietly as a footnote.
struct ListAndDetailsRowView: View {
    let row: ListAndDetailsRow

    /// Every row is this tall, whatever it holds, so the list scans evenly. The system's list
    /// adds a little above and below it.
    static let height: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ListAndDetailsBadgeView(row: row)
            }
            Text(row.whoAndWhere)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            ListAndDetailsLineCounts(segments: row.segments)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The badge: the status's name, in the status's tone. Resting the pointer on it shows the
/// status and how long it has had it, and what the time is counted from, in a hover readout
/// that appears and goes with no animation.
struct ListAndDetailsBadgeView: View {
    let row: ListAndDetailsRow

    var body: some View {
        let color = row.badge.tone.color
        Text(row.badgeText)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(color.opacity(row.badge.tone == .neutral ? 0.12 : 0.15)))
            .hoverReadout { ListAndDetailsStatusReadout(row: row) }
            .accessibilityLabel("\(row.badge.name), for \(row.timeText)")
    }
}

/// What the badge's hover readout says. The index keeps no history of statuses, so it shows the status
/// now, how long, and what that is counted from.
struct ListAndDetailsStatusReadout: View {
    let row: ListAndDetailsRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StatusBadge(badge: row.badge)
                Text(row.timeText)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            Text(row.badge.meaning)
                .font(.system(size: 12))
            Text("For \(row.timeText), \(row.timeInStatus.basis).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            if row.timeInStatus.isEstimate {
                Text("Nothing dates this status itself, so the time is counted from the last change.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            if let note = row.mergeabilityNote {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 260, alignment: .leading)
        .padding(12)
    }
}

/// Lines changed by kind of file: "App +128/−80   Tests +71/−4". It is the row's footnote, so
/// it is drawn quietly: small regular text, the kinds in the secondary color, the numbers in a
/// soft green and red joined by a faint slash, and no border. The plus and minus signs tell added from removed without
/// the color. It takes the fullest form that fits the column (`ListAndDetailsPillSegment.Form`):
/// numbers shortened to thousands, then labels shortened to their first letter. It is never
/// clipped. Resting the pointer on it says how a file's kind is decided.
struct ListAndDetailsLineCounts: View {
    let segments: [ListAndDetailsPillSegment]

    var body: some View {
        if segments.isEmpty {
            Text(ListAndDetailsRow.noLinesChanged)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(height: 16)
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach(ListAndDetailsPillSegment.Form.allCases, id: \.self) { form in
                    counts(form)
                }
            }
            .help(PullRequestFileKind.explanation)
        }
    }

    private func counts(_ form: ListAndDetailsPillSegment.Form) -> some View {
        HStack(spacing: 10) {
            ForEach(segments) { segment in
                HStack(spacing: 3) {
                    Text(segment.label(form)).foregroundStyle(.secondary)
                    HStack(spacing: 0) {
                        Text(segment.added(form)).foregroundStyle(Style.addedMuted)
                        Text("/").foregroundStyle(.tertiary)
                        Text(segment.removed(form)).foregroundStyle(Style.removedMuted)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(segment.text(.full))
            }
        }
        .font(.system(size: 10.5).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
        .frame(height: 16)
    }
}
