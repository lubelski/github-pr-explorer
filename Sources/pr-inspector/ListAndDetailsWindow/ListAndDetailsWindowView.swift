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

/// The list of pull requests: a header with the list's name, its count and Filter…, then rows of
/// three lines each, on the system's list.
///
/// A click selects, Up and Down select as they move, and a double-click or Return opens the
/// selected pull request in its own window. A click on empty space clears nothing: the system
/// list would clear the selection, and the binding refuses that.
struct ListAndDetailsList: View {
    @Bindable var model: AppModel
    let windowSelection: MainWindowSelectionModel
    /// The pull request window's opener, which the app always sets.
    @Environment(\.pullRequestWindowOpener) private var opener

    var body: some View {
        let pullRequests = model.currentFilter.pullRequests(in: model.openPullRequests, context: model.filterContext)
        let selected = windowSelection.selection.pullRequestID
        VStack(spacing: 0) {
            header(count: pullRequests.count)
            Divider()
            if pullRequests.isEmpty {
                QuietEmptyState(text: "No open pull requests here.")
                    .background(Style.surface)
            } else {
                ScrollViewReader { proxy in
                    List(selection: Binding(get: { selected },
                                            set: { id in if let id { windowSelection.selectPullRequest(id) } })) {
                        ForEach(pullRequests) { pullRequest in
                            ListAndDetailsRowView(row: row(pullRequest))
                                .tag(pullRequest.id)
                                .id(pullRequest.id)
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
                        if let selected { proxy.scrollTo(selected, anchor: .center) }
                    }
                }
            }
        }
        .background(Style.surface)
    }

    private func row(_ pullRequest: PullRequest) -> ListAndDetailsRow {
        let shorthands = model.shorthands
        let author = model.index.viewer.isViewer(pullRequest.author) ? "you" : shorthands.name(for: pullRequest.author).text
        return ListAndDetailsRow(pullRequest: pullRequest, status: model.status(for: pullRequest), now: model.now,
                                 repositoryName: shorthands.name(for: pullRequest.repository).text, authorName: author)
    }

    private var title: String {
        NavigationListRow.title(of: model.selectedFilter)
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
                Text(model.lists.countText(matching: count, open: model.openPullRequests.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            ListAndDetailsHeaderButtons(model: model)
            ListAndDetailsFilterButton(model: model)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Filter…": opens the Filter popover on the list's saved filter.
struct ListAndDetailsFilterButton: View {
    @Bindable var model: AppModel

    var body: some View {
        Button("Filter\u{2026}") { model.showsFilterPopover.toggle() }
            .controlSize(.small)
            .help("Filter the list by status, organization, repository, author, review state or draft")
            .popover(isPresented: $model.showsFilterPopover, arrowEdge: .bottom) {
                FilterPopover(model: model) { model.showsFilterPopover = false }
            }
    }
}

/// The buttons before Filter… while the list's filter is changed and not saved: Clear and Save
/// List… on Pull Requests, Revert and Save on a saved list (`ListFilterState.headerButtons`).
struct ListAndDetailsHeaderButtons: View {
    @Bindable var model: AppModel

    var body: some View {
        ForEach(model.headerButtons) { button in
            Group {
                switch button.kind {
                case .clear, .revert:
                    Button(button.title) { model.discardFilterChange() }
                case .save:
                    Button(button.title) { model.saveFilterChangeToSelectedList() }
                case .saveList:
                    Button(button.title) { model.showsSaveListPopover.toggle() }
                        .popover(isPresented: $model.showsSaveListPopover, arrowEdge: .bottom) {
                            SaveListPopover(model: model, filter: model.currentFilter) { model.showsSaveListPopover = false }
                        }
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
