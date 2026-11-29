import GitHubPRExplorerCore
import SwiftUI

// The main window: a navigation list, a list of pull requests and a details pane, with no diff
// (Figma row D.7, first drawing). It began as the `listAndDetailsWindow` experiment, adopted on
// 2026-11-29 in place of the window of stacked panes; see `planning/experiments/listAndDetailsWindow.md`.
//
// It draws the navigation list (`NavigationPane`), the lists of saved filters, repositories and
// people (`CollectionPane`), Settings' panes (`SettingsListPane`, `SettingsSectionPane`), the
// Filter popover, the title bar and its status. It moves through a chain of selections,
// `PaneStackNavigator`, so Settings… and Command-comma, the favorites, and what was open are
// remembered.

/// The window: navigation list, list, details.
struct ListAndDetailsWindowView: View {
    @Bindable var model: AppModel
    @Bindable var navigator: PaneStackNavigator
    var updater: AppUpdater
    let settings: SettingsPaneContext

    static let navigationWidth: CGFloat = 200
    static let listWidth: CGFloat = 420
    /// The least the details pane is given: the description beside the rail.
    static let detailsLeastWidth: CGFloat = 560
    /// Below this window width the title bar's update indicator shows only its symbol, so the
    /// status at the right end does not run into the centered name.
    static let compactTitleBarWidth: CGFloat = 1200

    /// The window's least width, with or without the navigation list.
    static func minimumWidth(showsNavigationList: Bool) -> CGFloat {
        (showsNavigationList ? navigationWidth + 1 : 0) + listWidth + 1 + detailsLeastWidth
    }

    @FocusState private var focusedDepth: Int?
    @State private var windowWidth: CGFloat = 0

    var body: some View {
        let shown = ListAndDetailsShown(navigation: navigator.navigation)
        HStack(spacing: 0) {
            if navigator.showsNavigationList {
                NavigationPane(model: model, navigator: navigator, focusedDepth: $focusedDepth)
                    .frame(width: Self.navigationWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Style.surface)
                Divider()
            }
            middle(shown)
                .frame(width: Self.listWidth)
                .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            details(shown)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Style.surface)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        .standardTitleBar(leading: AnyView(NavigationListButton(navigator: navigator))) {
            TitleBarStatus(model: model, updater: updater, compact: windowWidth < Self.compactTitleBarWidth,
                           openSettings: { [navigator] in navigator.openSettings() })
        }
        .environment(\.openSettingsSection, openSettingsSection)
        .environment(\.shorthands, model.shorthands)
        .onAppear { navigator.validate() }
        .onChange(of: model.savedFilters.map(\.id)) { _, _ in navigator.validate() }
        // A saved filter the Filter popover saved takes the list's place, as in the default window.
        .onChange(of: model.selectedFilterID) { _, id in navigator.followChosenFilter(id) }
    }

    private var openSettingsSection: OpenSettingsSectionAction {
        OpenSettingsSectionAction { [navigator] section in navigator.openSettings(section) }
    }

    // MARK: The middle column

    @ViewBuilder
    private func middle(_ shown: ListAndDetailsShown) -> some View {
        switch shown.middle {
        case .nothing:
            QuietEmptyState(text: "Choose a list in the navigation list.")
        case .collection(let collection, let depth):
            CollectionPane(model: model, navigator: navigator, collection: collection, depth: depth,
                           focusedDepth: $focusedDepth)
        case .settings(let depth):
            SettingsListPane(navigator: navigator, depth: depth, focusedDepth: $focusedDepth)
        case .list(let pane, let depth, let from):
            ListAndDetailsList(model: model, navigator: navigator, pane: pane, depth: depth, from: from,
                               focusedDepth: $focusedDepth)
        }
    }

    // MARK: The details pane

    @ViewBuilder
    private func details(_ shown: ListAndDetailsShown) -> some View {
        switch shown.details {
        case .nothing(let text):
            QuietEmptyState(text: text)
        case .settingsSection(let pane):
            if let section = PaneStackNavigator.settingsSection(pane) {
                SettingsSectionPane(section: section, settings: settings)
            } else {
                QuietEmptyState(text: "This section is not in Settings.")
            }
        case .pullRequest(let id):
            if let pullRequest = model.index.pullRequest(id: id) {
                ListAndDetailsPane(model: model, pullRequest: pullRequest)
                    .id(id)
            } else {
                QuietEmptyState(text: "This pull request is not on this Mac right now.")
            }
        }
    }
}

/// What the window shows for the chain of selections: what the middle column holds and what
/// the details pane holds.
struct ListAndDetailsShown {
    enum Middle {
        case nothing
        case collection(WindowCollection, depth: Int)
        case settings(depth: Int)
        /// A list of pull requests at a depth, and the collection it was chosen from, if any.
        case list(WindowPane, depth: Int, from: WindowCollection?)
    }

    enum Details {
        case nothing(String)
        case settingsSection(WindowPane)
        case pullRequest(PullRequest.ID)
    }

    let middle: Middle
    let details: Details

    init(navigation: WindowNavigation) {
        func isList(_ pane: WindowPane?) -> Bool {
            switch pane {
            case .savedFilter?, .repository?, .author?: true
            default: false
            }
        }
        func listDetails(_ depth: Int) -> Details {
            if case .pullRequest(let id)? = navigation.pane(at: depth + 1) { return .pullRequest(id) }
            return .nothing("Choose a pull request to see its details.")
        }
        let first = navigation.pane(at: 1)
        switch first {
        case .some(let pane) where isList(pane):
            middle = .list(pane, depth: 1, from: nil)
            details = listDetails(1)
        case .collection(let collection)?:
            if let second = navigation.pane(at: 2), isList(second) {
                middle = .list(second, depth: 2, from: collection)
                details = listDetails(2)
            } else {
                middle = .collection(collection, depth: 1)
                details = .nothing("Choose one to see its pull requests.")
            }
        case .settings?:
            middle = .settings(depth: 1)
            if let section = navigation.pane(at: 2), case .settingsSection = section {
                details = .settingsSection(section)
            } else {
                details = .nothing("Choose a section of Settings.")
            }
        default:
            middle = .nothing
            details = .nothing("")
        }
    }
}

// MARK: - The list

/// The list of pull requests: a header with the list's name, its count and Filter…, then rows of
/// three lines each.
struct ListAndDetailsList: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pane: WindowPane
    let depth: Int
    /// The collection the list was chosen from, so the header can go back to it.
    let from: WindowCollection?
    var focusedDepth: FocusState<Int?>.Binding

    var body: some View {
        let pullRequests = Self.pullRequests(for: pane, model: model)
        let selected: PullRequest.ID? = if case .pullRequest(let id)? = navigator.navigation.pane(at: depth + 1) { id } else { nil }
        VStack(spacing: 0) {
            header(count: pullRequests.count)
            Divider()
            if pullRequests.isEmpty {
                QuietEmptyState(text: "No open pull requests here.")
                    .background(Style.surface)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(pullRequests) { pullRequest in
                                ListAndDetailsRowView(row: row(pullRequest), isSelected: pullRequest.id == selected) {
                                    navigator.toggle(.pullRequest(id: pullRequest.id), at: depth)
                                }
                                .id(pullRequest.id)
                                Divider()
                            }
                        }
                    }
                    .onChange(of: selected) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                    .onAppear {
                        if let selected { proxy.scrollTo(selected, anchor: .center) }
                    }
                }
            }
        }
        .background(Style.surface)
        .focusable()
        .focusEffectDisabled()
        .focused(focusedDepth, equals: depth)
        .onKeyPress(.downArrow) { step(1, in: pullRequests, selected: selected) }
        .onKeyPress(.upArrow) { step(-1, in: pullRequests, selected: selected) }
        .onKeyPress(.leftArrow) {
            guard from != nil else { return .ignored }
            navigator.release(at: depth - 1)
            return .handled
        }
        .onAppear { focusedDepth.wrappedValue = depth }
    }

    /// The up and down arrows move the selection, the details following.
    private func step(_ offset: Int, in pullRequests: [PullRequest], selected: PullRequest.ID?) -> KeyPress.Result {
        guard !pullRequests.isEmpty else { return .ignored }
        let index = selected.flatMap { id in pullRequests.firstIndex { $0.id == id } }
        let next = index.map { min(max(0, $0 + offset), pullRequests.count - 1) } ?? (offset > 0 ? 0 : pullRequests.count - 1)
        navigator.select(.pullRequest(id: pullRequests[next].id), at: depth)
        return .handled
    }

    private func row(_ pullRequest: PullRequest) -> ListAndDetailsRow {
        let shorthands = model.shorthands
        let author = model.index.viewer.isViewer(pullRequest.author) ? "you" : shorthands.name(for: pullRequest.author).text
        return ListAndDetailsRow(pullRequest: pullRequest, status: model.status(for: pullRequest), now: model.now,
                                 repositoryName: shorthands.name(for: pullRequest.repository).text, authorName: author)
    }

    /// What the list holds: a saved filter's pull requests, with a filter applied from Filter…,
    /// or one repository's or author's open pull requests, most recently updated first.
    static func pullRequests(for pane: WindowPane, model: AppModel) -> [PullRequest] {
        switch pane {
        case .savedFilter:
            return model.currentFilter.pullRequests(in: model.openPullRequests, context: model.filterContext)
        case .repository(let fullName):
            return everything(model).filter { $0.repository.fullName.lowercased() == fullName.lowercased() }
        case .author(let login):
            return everything(model).filter { $0.author.login.lowercased() == login.lowercased() }
        default:
            return []
        }
    }

    /// Every open pull request, in Everything's order.
    private static func everything(_ model: AppModel) -> [PullRequest] {
        SavedFilter.everything.filter.pullRequests(in: model.openPullRequests, context: model.filterContext)
    }

    private var title: String {
        switch pane {
        case .savedFilter(let id):
            let saved = navigator.savedFilter(id) ?? .everything
            return saved.isEverything ? "All Pull Requests" : saved.name
        case .repository(let fullName):
            return Repository(fullName: fullName).map { model.shorthands.name(for: $0).text } ?? fullName
        case .author(let login):
            return model.shorthands.name(forLogin: login).text
        default:
            return ""
        }
    }

    private var isSavedFilter: Bool {
        if case .savedFilter = pane { true } else { false }
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let from {
                Button {
                    navigator.release(at: depth - 1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Back to \(from.title)")
                .accessibilityLabel("Back to \(from.title)")
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isSavedFilter && model.hasUnsavedFilter {
                        Text("Filtered")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .help("A filter is applied and not saved. Filter… changes or clears it.")
                    }
                }
                Text(ListAndDetailsHeader.count(count))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if isSavedFilter {
                ListAndDetailsFilterButton(model: model)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Filter…": opens the default window's Filter popover on the list's saved filter.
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

// MARK: - A row

/// One row: always three lines. The title cut at one line with the status badge at its right,
/// who and where, and the pill of lines changed by kind of file.
struct ListAndDetailsRowView: View {
    let row: ListAndDetailsRow
    let isSelected: Bool
    let action: () -> Void

    /// Every row is this tall, whatever it holds, so the list scans evenly.
    static let height: CGFloat = 78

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
            ListAndDetailsPill(segments: row.segments)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The badge: a short status name and the time in it, in the status's tone. Hovering shows the
/// status and how long, and what the time is counted from.
struct ListAndDetailsBadgeView: View {
    let row: ListAndDetailsRow
    @State private var showsHistory = false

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
            .onHover { showsHistory = $0 }
            .popover(isPresented: $showsHistory, arrowEdge: .bottom) {
                ListAndDetailsStatusPopover(row: row)
            }
            .accessibilityLabel("\(row.badge.name), \(row.badgeText)")
    }
}

/// What the badge's popover says. The index keeps no history of statuses, so it shows the status
/// now, how long, and what that is counted from.
struct ListAndDetailsStatusPopover: View {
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
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 260, alignment: .leading)
        .padding(12)
    }
}

/// Lines changed by kind of file, as one segmented pill: "App +128 −80 | Tests +71 −4". It takes
/// the fullest form that fits the column (`ListAndDetailsPillSegment.Form`): numbers shortened
/// to thousands, then labels shortened to their first letter. It is never clipped.
struct ListAndDetailsPill: View {
    let segments: [ListAndDetailsPillSegment]

    var body: some View {
        if segments.isEmpty {
            Text(ListAndDetailsRow.noLinesChanged)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(height: 20)
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach(ListAndDetailsPillSegment.Form.allCases, id: \.self) { form in
                    pill(form)
                }
            }
        }
    }

    private func pill(_ form: ListAndDetailsPillSegment.Form) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(segments.enumerated()), id: \.element.id) { offset, segment in
                if offset > 0 {
                    Rectangle().fill(Style.hairline).frame(width: 1)
                }
                HStack(spacing: 4) {
                    Text(segment.label(form)).fontWeight(.semibold)
                    Text(segment.added(form)).foregroundStyle(Style.added)
                    Text(segment.removed(form)).foregroundStyle(Style.removed)
                }
                .padding(.horizontal, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(segment.text(.full))
            }
        }
        .font(.system(size: 10.5).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
        .frame(height: 20)
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Style.hairline))
    }
}
