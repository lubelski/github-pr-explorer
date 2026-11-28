import GitHubPRExplorerCore
import SwiftUI

// The panes of the window's stack, behind the `paneStackWindow` experiment: the navigation
// list, the lists of things (saved filters, repositories, people), a saved filter's pull
// requests, one repository's or author's pull requests, and a list's overview. Each list is
// drawn at the width its pane is given, which is its own width (`WindowGeometry`), and fills
// it: nothing beside it belongs to it. See `PaneStackWindowView`.
//
// In every list a click on a row selects it, a click on the selected row releases it, and a
// click on empty space releases the list's selection (`StackScrollList`).

/// What the panes' rows count: open pull requests by saved filter, repository and author.
@MainActor
struct StackCounts {
    let model: AppModel

    var open: [PullRequest] { model.openPullRequests }

    func count(savedFilter id: String) -> Int? {
        guard let saved = model.savedFilters.first(where: { $0.id == id }) else { return nil }
        if saved.filter.matchesEverything { return open.count }
        let context = model.filterContext
        return open.count { saved.filter.matches($0, context: context) }
    }

    var byRepository: [String: Int] {
        Dictionary(grouping: open, by: { $0.repository.fullName.lowercased() }).mapValues(\.count)
    }

    func count(repository fullName: String) -> Int {
        open.count { $0.repository.fullName.lowercased() == fullName.lowercased() }
    }
}

// MARK: - Rows and keys

/// One row of a list in the stack: an icon, a name, and things at the trailing edge. The row
/// the pane has selected is filled, as a list's selection is. The row the arrow keys are on,
/// when it is not the selected one, has a ring.
struct StackRow<Trailing: View>: View {
    var icon: String?
    let title: Text
    var isSelected = false
    var isCursor = false
    var indent: CGFloat = 0
    let action: () -> Void
    @ViewBuilder var trailing: (_ isHovering: Bool) -> Trailing

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 7) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                    .accessibilityHidden(true)
            }
            title
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            trailing(isHovering)
        }
        .padding(.leading, 8 + indent)
        .padding(.trailing, 8)
        .frame(height: 28)
        .background(StackSelectionFill(isSelected: isSelected, isCursor: isCursor))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { isHovering = $0 }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}

/// A row's selection: filled when selected, a ring where the arrow keys are.
struct StackSelectionFill: View {
    let isSelected: Bool
    var isCursor = false

    var body: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.18))
        } else if isCursor {
            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1)
        }
    }
}

/// A row's count of open pull requests, in secondary text.
struct StackCount: View {
    let count: Int?

    var body: some View {
        if let count {
            Text("\(count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// A small heading over a group of rows, such as "Favorites" or an organization's name.
struct StackSectionHeading: View {
    let title: String
    var count: Int?

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            StackCount(count: count)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The keys of a list that has the keyboard. Up and down move (`move`): in a list of things
/// they move the cursor, and in a list of pull requests they select, so the page swaps. Return
/// selects the cursor's row, or releases it when it is the selected one (`toggle`). Right
/// selects it (`select`), and Left releases the selection of the pane under this one (`back`).
struct StackListKeys: ViewModifier {
    let rows: [String]
    let cursor: String?
    let move: (String) -> Void
    let toggle: (String) -> Void
    let select: (String) -> Void
    let back: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .onKeyPress(.downArrow) { step(1) }
            .onKeyPress(.upArrow) { step(-1) }
            .onKeyPress(.rightArrow) { act(select) }
            .onKeyPress(.return) { act(toggle) }
            .onKeyPress(.leftArrow) {
                guard let back else { return .ignored }
                back()
                return .handled
            }
    }

    private func step(_ offset: Int) -> KeyPress.Result {
        guard let row = WindowNavigation.row(movingFrom: cursor, by: offset, in: rows) else { return .ignored }
        move(row)
        return .handled
    }

    private func act(_ action: (String) -> Void) -> KeyPress.Result {
        guard let cursor, rows.contains(cursor) else { return .ignored }
        action(cursor)
        return .handled
    }
}

/// A list's rows in a scroll view, where a click on empty space, below the rows or beside
/// them, releases the list's selection. Rows take their own clicks first.
struct StackScrollList<Content: View>: View {
    let release: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) { content }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: release)
            }
        }
    }
}

/// A list pane's top: a field that narrows its rows, then its title.
struct StackListHeader<Trailing: View>: View {
    let title: Text
    @Binding var search: String
    var prompt = "Search"
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(prompt, text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear the search")
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(.quaternary.opacity(0.7)))
            HStack(spacing: 6) {
                title
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                trailing
            }
            .padding(.leading, 2)
            .frame(height: 22)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }
}

extension StackListHeader where Trailing == EmptyView {
    init(title: Text, search: Binding<String>, prompt: String = "Search") {
        self.init(title: title, search: search, prompt: prompt) { EmptyView() }
    }
}

/// Empty space that says what would go there: one quiet line.
struct QuietEmptyState: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Style.pageBackground)
    }
}

/// The first row of a list of pull requests, "Overview": selecting it opens the whole list's
/// overview as the pane over the list. To take it out, set
/// `WindowNavigation.listsOfferOverviewRow` to false.
struct StackOverviewRow: View {
    let isSelected: Bool
    var isCursor = false
    let action: () -> Void

    var body: some View {
        StackRow(icon: "rectangle.grid.2x2", title: Text("Overview"), isSelected: isSelected, isCursor: isCursor,
                 action: action) { _ in EmptyView() }
            .help("An overview of every pull request in this list")
    }
}

/// The overview of a whole list, as a title row's overview is drawn: the blocks of an
/// `OverviewLayout`, top to bottom.
struct WholeListOverview: View {
    let overview: GroupOverview
    let context: OverviewContext
    var layout: OverviewLayout = .standard

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 28) {
                ForEach(Array(layout.blocks.enumerated()), id: \.offset) { _, placement in
                    OverviewBlockView(placement: placement, overview: overview, context: context)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 32)
            .frame(maxWidth: ListGroupOverview.maximumWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Style.pageBackground)
    }
}

// MARK: - The navigation list

/// The stack's base: the favorites, then the collections.
struct NavigationPane: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    var focusedDepth: FocusState<Int?>.Binding
    let openSettings: () -> Void

    /// The favorites shown: the stars in `stars.json`'s order, leaving out saved filters
    /// that are gone.
    static func favorites(_ model: AppModel) -> [Star] {
        Favorites.visible(model.stars, savedFilterIDs: Set(model.savedFilters.map(\.id)))
    }

    private var rows: [NavigationRow] {
        Self.favorites(model).map(NavigationRow.favorite) + NavigationRow.collections
    }

    var body: some View {
        let favorites = Self.favorites(model)
        let counts = StackCounts(model: model)
        let byRepository = counts.byRepository
        let rows = rows
        let selected = NavigationRow.selected(in: rows, navigation: navigator.navigation)?.id
        let cursor = navigator.keyCursors[0] ?? selected
        StackScrollList(release: { navigator.release(at: 0) }) {
            StackSectionHeading(title: "Favorites")
            if favorites.isEmpty {
                Text("Star a saved filter or a repository to keep it here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            ForEach(Array(favorites.enumerated()), id: \.element.id) { offset, star in
                let row = NavigationRow.favorite(star)
                FavoriteRow(model: model, star: star, isSelected: selected == row.id, isCursor: cursor == row.id && selected != row.id,
                            count: star.kind == .repository ? (byRepository[star.target.lowercased()] ?? 0) : counts.count(savedFilter: star.target),
                            choose: { navigator.click(row, openSettings: openSettings) })
                    .draggable(star.id)
                    .dropDestination(for: String.self) { items, _ in
                        _ = move(items.first, to: offset, favorites: favorites)
                    }
            }
            Divider()
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            ForEach(NavigationRow.collections) { row in
                StackRow(icon: icon(row), title: Text(title(row)), isSelected: selected == row.id,
                         isCursor: cursor == row.id && selected != row.id,
                         action: { navigator.click(row, openSettings: openSettings) }) { _ in
                    StackCount(count: count(row, counts: counts))
                }
            }
        }
        .padding(.bottom, 8)
        .background(Style.surface)
        .focusable()
        .focusEffectDisabled()
        .focused(focusedDepth, equals: 0)
        .modifier(StackListKeys(
            rows: rows.map(\.id), cursor: cursor,
            move: { navigator.setCursor($0, at: 0) },
            toggle: { id in if let row = rows.first(where: { $0.id == id }) { navigator.click(row, openSettings: openSettings) } },
            select: { id in
                guard let row = rows.first(where: { $0.id == id }) else { return }
                if let pane = row.pane { navigator.select(pane, at: 0) } else { openSettings() }
            },
            back: nil))
    }

    /// A favorite dropped on the row at `offset` takes that place. The star moves in
    /// `stars.json`, one write and one version, as made by the main window.
    private func move(_ id: String?, to offset: Int, favorites: [Star]) -> Bool {
        guard let id, let star = favorites.first(where: { $0.id == id }),
              let position = Favorites.filePosition(moving: star, toVisibleIndex: offset, stars: model.stars,
                                                    savedFilterIDs: Set(model.savedFilters.map(\.id)))
        else { return false }
        return model.starStore?.moveStar(star, to: position) ?? false
    }

    private func icon(_ row: NavigationRow) -> String {
        switch row {
        case .favorite(let star): star.kind == .repository ? "folder" : "line.3.horizontal.decrease"
        case .allPullRequests: "square.stack"
        case .collection(.savedFilters): "line.3.horizontal.decrease"
        case .collection(.repositories): "folder"
        case .collection(.people): "person.2"
        case .settings: "gearshape"
        }
    }

    private func title(_ row: NavigationRow) -> String {
        switch row {
        case .allPullRequests: "All Pull Requests"
        case .collection(let collection): collection.title
        case .settings: "Settings"
        case .favorite(let star): star.target
        }
    }

    private func count(_ row: NavigationRow, counts: StackCounts) -> Int? {
        switch row {
        case .allPullRequests: counts.open.count
        case .collection(.savedFilters): model.savedFilters.count
        case .collection(.repositories): Set(counts.open.map { $0.repository.fullName.lowercased() }).count
        case .collection(.people): Set(counts.open.map(\.author.login)).count
        default: nil
        }
    }
}

/// A favorite: its kind's icon, its name, and its count. A starred repository that is not
/// watched keeps its eye mark. Under the pointer its star shows, and a click on it unstars.
struct FavoriteRow: View {
    let model: AppModel
    let star: Star
    let isSelected: Bool
    var isCursor = false
    let count: Int?
    let choose: () -> Void

    var body: some View {
        StackRow(icon: star.kind == .repository ? "folder" : "line.3.horizontal.decrease", title: title,
                 isSelected: isSelected, isCursor: isCursor, action: choose) { hovering in
            if star.kind == .repository, let repository = Repository(fullName: star.target),
               model.isStarredButNotWatched(repository) {
                UnwatchedStarMark(model: model, repository: repository)
            }
            if hovering {
                StarToggle(isStarred: true, isHovering: true, isEnabled: model.canChangeStars) {
                    model.starStore?.setStarred(star.kind, star.target, false, fromSettings: false)
                }
            }
            StackCount(count: count)
        }
        .help(help)
    }

    private var title: Text {
        switch star.kind {
        case .savedFilter:
            Text(model.savedFilters.first { $0.id == star.target }?.name ?? star.target)
        case .repository:
            Text(Repository(fullName: star.target).map { model.shorthands.name(for: $0).text } ?? star.target)
        }
    }

    private var help: String {
        switch star.kind {
        case .savedFilter: "Saved filter. Drag to reorder your favorites."
        case .repository: "\(star.target). Drag to reorder your favorites."
        }
    }
}

// MARK: - Lists of things

/// Saved Filters, Repositories or People: a list of those things. Selecting one slides in its
/// pull requests as the next pane.
struct CollectionPane: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let collection: WindowCollection
    let depth: Int
    var focusedDepth: FocusState<Int?>.Binding

    @State private var search = ""

    /// One row: what it opens, and how it is drawn.
    struct Row: Identifiable {
        enum Kind {
            case heading(String, count: Int)
            case savedFilter(SavedFilter, count: Int?)
            case repository(Repository, count: Int)
            case person(Person, count: Int)
        }

        let id: String
        let kind: Kind
        var pane: WindowPane? {
            switch kind {
            case .heading: nil
            case .savedFilter(let saved, _): .savedFilter(id: saved.id)
            case .repository(let repository, _): .repository(fullName: repository.fullName)
            case .person(let person, _): .author(login: person.login)
            }
        }
    }

    var body: some View {
        let rows = rows
        let choosable = rows.compactMap { $0.pane == nil ? nil : $0.id }
        let selected = navigator.navigation.selection(at: depth)
        let cursor = navigator.cursor(at: depth)
        let pane = { (id: String) in rows.first(where: { $0.id == id })?.pane }
        VStack(spacing: 0) {
            StackListHeader(title: Text(collection.title), search: $search)
            Divider()
            if rows.isEmpty {
                Text(search.isEmpty ? emptyText : "Nothing matches \u{201C}\(search)\u{201D}.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { navigator.release(at: depth) }
                Spacer()
            } else {
                StackScrollList(release: { navigator.release(at: depth) }) {
                    ForEach(rows) { row in
                        rowView(row, isSelected: selected == row.id, isCursor: cursor == row.id && selected != row.id)
                    }
                }
            }
        }
        .background(Style.surface)
        .focusable()
        .focusEffectDisabled()
        .focused(focusedDepth, equals: depth)
        .modifier(StackListKeys(
            rows: choosable, cursor: cursor,
            move: { navigator.setCursor($0, at: depth) },
            toggle: { if let pane = pane($0) { navigator.toggle(pane, at: depth) } },
            select: { if let pane = pane($0) { navigator.select(pane, at: depth) } },
            back: { navigator.release(at: depth - 1) }))
    }

    @ViewBuilder
    private func rowView(_ row: Row, isSelected: Bool, isCursor: Bool) -> some View {
        let toggle = { if let pane = row.pane { navigator.toggle(pane, at: depth) } }
        switch row.kind {
        case .heading(let name, let count):
            StackSectionHeading(title: name, count: count)
        case .savedFilter(let saved, let count):
            StackRow(icon: saved.isEverything ? "square.stack" : "line.3.horizontal.decrease", title: Text(saved.name),
                     isSelected: isSelected, isCursor: isCursor, action: toggle) { hovering in
                StarToggle(isStarred: model.stars.isStarred(savedFilter: saved.id), isHovering: hovering,
                           isEnabled: model.canChangeStars) {
                    model.starStore?.setStarred(.savedFilter, saved.id, !model.stars.isStarred(savedFilter: saved.id), fromSettings: false)
                }
                StackCount(count: count)
            }
            .help(saved.isEverything ? "Every open pull request" : saved.summary)
        case .repository(let repository, let count):
            StackRow(icon: nil, title: Text(model.shorthands.shorthand(.repository, for: repository.fullName) ?? repository.name),
                     isSelected: isSelected, isCursor: isCursor, indent: 8, action: toggle) { hovering in
                if model.isStarredButNotWatched(repository) {
                    UnwatchedStarMark(model: model, repository: repository)
                }
                StarToggle(isStarred: model.isStarred(repository), isHovering: hovering, isEnabled: model.canChangeStars) {
                    model.toggleStar(repository)
                }
                StackCount(count: count)
            }
            .help(repository.fullName)
        case .person(let person, let count):
            let name = model.shorthands.name(for: person)
            StackRow(icon: "person", title: Text(model.index.viewer.isViewer(person) ? "\(name.text) (you)" : name.text),
                     isSelected: isSelected, isCursor: isCursor, action: toggle) { _ in
                StackCount(count: count)
            }
            .help(person.login)
        }
    }

    private var rows: [Row] {
        let counts = StackCounts(model: model)
        let words = search.trimmingCharacters(in: .whitespaces).lowercased()
        func matches(_ texts: String...) -> Bool { words.isEmpty || texts.contains { $0.lowercased().contains(words) } }
        switch collection {
        case .savedFilters:
            return model.savedFilters.filter { matches($0.name) }.map {
                Row(id: WindowPane.savedFilter(id: $0.id).entry, kind: .savedFilter($0, count: counts.count(savedFilter: $0.id)))
            }
        case .repositories:
            let byRepository = counts.byRepository
            var known = Set(model.index.allPullRequests.map(\.repository))
            for star in model.stars.entries(of: .repository) {
                if let repository = Repository(fullName: star.target),
                   !known.contains(where: { $0.fullName.lowercased() == repository.fullName.lowercased() }) {
                    known.insert(repository)
                }
            }
            let shown = known.filter { matches($0.fullName, model.shorthands.shorthand(.repository, for: $0.fullName) ?? "") }
            let owners = Dictionary(grouping: shown, by: \.owner)
            return owners.keys.sorted { $0.lowercased() < $1.lowercased() }.flatMap { owner -> [Row] in
                let repositories = owners[owner, default: []].sorted { $0.name.lowercased() < $1.name.lowercased() }
                let total = repositories.reduce(0) { $0 + (byRepository[$1.fullName.lowercased()] ?? 0) }
                let name = model.shorthands.name(forOrganization: owner).text
                return [Row(id: "organization:\(owner)", kind: .heading(name, count: total))]
                    + repositories.map { repository in
                        Row(id: WindowPane.repository(fullName: repository.fullName).entry,
                            kind: .repository(repository, count: byRepository[repository.fullName.lowercased()] ?? 0))
                    }
            }
        case .people:
            let viewer = model.index.viewer
            let byAuthor = Dictionary(grouping: counts.open, by: \.author.login)
            let people = byAuthor.values.compactMap(\.first?.author)
                .filter { matches($0.displayName, $0.login, model.shorthands.name(for: $0).text) }
                .sorted { first, second in
                    if viewer.isViewer(first) != viewer.isViewer(second) { return viewer.isViewer(first) }
                    return first.displayName.lowercased() < second.displayName.lowercased()
                }
            return people.map { Row(id: WindowPane.author(login: $0.login).entry, kind: .person($0, count: byAuthor[$0.login]?.count ?? 0)) }
        }
    }

    private var emptyText: String {
        switch collection {
        case .savedFilters: "No saved filters."
        case .repositories: "No repositories in the index yet."
        case .people: "Nobody has an open pull request."
        }
    }
}

// MARK: - Pull request lists

/// A saved filter's pull requests, drawn as the list draws them with the experiment off: the
/// search, the tree with its grouping, and the filter and group by buttons, titled with the
/// filter's name in place of the tab row. Its rows are drawn by `StackPullRequestTree`, so a
/// click on the selected row releases it and a title row's overview is its pane.
struct SavedFilterPane: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let filterID: String
    let depth: Int
    var focusedDepth: FocusState<Int?>.Binding

    var body: some View {
        let saved = navigator.savedFilter(filterID) ?? .everything
        PullRequestList(model: model, title: saved.isEverything ? "All Pull Requests" : saved.name,
                        stack: StackListContext(navigator: navigator, depth: depth, focusedDepth: focusedDepth))
            .onChange(of: model.listSelection) { _, selection in
                navigator.listSelectionChanged(to: selection, listAt: depth)
            }
    }
}

/// One repository's or one author's open pull requests, as a flat list, most recently updated
/// first, after an Overview row.
struct PullRequestListPane: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pane: WindowPane
    let depth: Int
    var focusedDepth: FocusState<Int?>.Binding

    @State private var search = ""

    var body: some View {
        let shown = Self.pullRequests(for: pane, searching: search, model: model)
        let selected = navigator.navigation.selection(at: depth)
        let cursor = navigator.cursor(at: depth)
        let overview = WindowPane.listOverview.entry
        let offersOverview = WindowNavigation.listsOfferOverviewRow && !shown.isEmpty
        let rows = (offersOverview ? [overview] : []) + shown.map { WindowPane.pullRequest(id: $0.id).entry }
        VStack(spacing: 0) {
            StackListHeader(title: title, search: $search, prompt: "Search title, number, author, path") {
                if case .repository(let fullName) = pane, let repository = Repository(fullName: fullName) {
                    if model.isStarredButNotWatched(repository) {
                        UnwatchedStarMark(model: model, repository: repository)
                    }
                    StarToggle(isStarred: model.isStarred(repository), showsOutline: true, isEnabled: model.canChangeStars) {
                        model.toggleStar(repository)
                    }
                }
            }
            Divider()
            if shown.isEmpty {
                Text(search.isEmpty ? "No open pull requests." : "Nothing matches \u{201C}\(search)\u{201D}.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(16)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    StackScrollList(release: { navigator.release(at: depth) }) {
                        if offersOverview {
                            StackOverviewRow(isSelected: selected == overview, isCursor: cursor == overview && selected != overview) {
                                navigator.toggle(.listOverview, at: depth)
                            }
                            .id(overview)
                        }
                        ForEach(shown) { pr in
                            let id = WindowPane.pullRequest(id: pr.id).entry
                            PullRequestRow(pullRequest: pr, status: model.status(for: pr),
                                           isViewer: model.index.viewer.isViewer(pr.author),
                                           namedByAncestors: named, shorthands: model.shorthands)
                                .padding(.horizontal, 8)
                                .background(StackSelectionFill(isSelected: selected == id, isCursor: cursor == id && selected != id))
                                .contentShape(Rectangle())
                                .onTapGesture { navigator.toggle(.pullRequest(id: pr.id), at: depth) }
                                .padding(.horizontal, 6)
                                .id(id)
                        }
                    }
                    .onChange(of: cursor) { _, row in if let row { proxy.scrollTo(row) } }
                }
            }
        }
        .background(Style.surface)
        .focusable()
        .focusEffectDisabled()
        .focused(focusedDepth, equals: depth)
        // In a list of pull requests the page follows the arrow keys, as it does with the
        // experiment off: each step is a swap.
        .modifier(StackListKeys(
            rows: rows, cursor: cursor,
            move: { row in
                navigator.setCursor(nil, at: depth)
                if let pane = WindowPane(entry: row) { navigator.select(pane, at: depth) }
            },
            toggle: { if let pane = WindowPane(entry: $0) { navigator.toggle(pane, at: depth) } },
            select: { if let pane = WindowPane(entry: $0) { navigator.select(pane, at: depth) } },
            back: { navigator.release(at: depth - 1) }))
    }

    private var named: Set<ListGrouping.Property> {
        if case .repository = pane { return [.repository] }
        return [.author]
    }

    private var title: Text {
        switch pane {
        case .repository(let fullName):
            Text(Repository(fullName: fullName).map { model.shorthands.name(for: $0).text } ?? fullName)
        case .author(let login):
            Text(model.shorthands.name(forLogin: login).text)
        default:
            Text("")
        }
    }

    /// A repository's or an author's open pull requests, most recently updated first.
    static func pullRequests(for pane: WindowPane, searching words: String, model: AppModel) -> [PullRequest] {
        let found = words.isEmpty ? model.openPullRequests : model.index.search(words, shorthands: model.shorthands).filter { $0.state == .open }
        let ordered = SavedFilter.everything.filter.pullRequests(in: found, context: model.filterContext)
        switch pane {
        case .repository(let fullName): return ordered.filter { $0.repository.fullName.lowercased() == fullName.lowercased() }
        case .author(let login): return ordered.filter { $0.author.login.lowercased() == login.lowercased() }
        default: return []
        }
    }
}

/// The overview of the whole list under it, the pane its Overview row opens: the overview a
/// title row has, for everything the list holds. A card selects its pull request in the list,
/// so the page takes the overview's place.
struct StackListOverview: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let listDepth: Int

    var body: some View {
        switch navigator.navigation.pane(at: listDepth) {
        case .savedFilter(let id)?:
            let saved = navigator.savedFilter(id) ?? .everything
            let name = saved.isEverything ? "All Pull Requests" : saved.name
            if model.listedPullRequests.isEmpty {
                QuietEmptyState(text: "Nothing to show here right now.")
            } else {
                WholeListOverview(
                    overview: GroupOverview.wholeList(model.listTree, name: DisplayName(name), viewer: model.index.viewer,
                                                      status: model.status(for:)),
                    context: OverviewContext(
                        viewer: model.index.viewer, now: model.now, shorthands: model.shorthands,
                        unnarrowedCount: nil, narrowedBy: model.narrowedBy,
                        select: { model.listSelection = $0 },
                        listHeading: OverviewListHeading(kind: saved.isEverything ? "Every open pull request" : "Saved filter",
                                                         symbol: saved.isEverything ? "square.stack" : "line.3.horizontal.decrease")))
            }
        case let pane? where pane.isPullRequestList:
            let all = PullRequestListPane.pullRequests(for: pane, searching: "", model: model)
            if all.isEmpty {
                QuietEmptyState(text: "Nothing here has an open pull request right now.")
            } else {
                overview(all, of: pane)
            }
        default:
            QuietEmptyState(text: "Nothing to show here right now.")
        }
    }

    private func overview(_ pullRequests: [PullRequest], of pane: WindowPane) -> some View {
        let tree = ListTree(grouping: .none, pullRequests: pullRequests, viewer: model.index.viewer,
                            status: model.status(for:), shorthands: model.shorthands)
        let property: ListGrouping.Property
        let name: DisplayName
        let heading: OverviewListHeading
        switch pane {
        case .repository(let fullName):
            property = .repository
            name = Repository(fullName: fullName).map { model.shorthands.name(for: $0) } ?? DisplayName(fullName)
            heading = OverviewListHeading(kind: "Repository", symbol: "folder")
        default:
            property = .author
            if case .author(let login) = pane { name = model.shorthands.name(forLogin: login) } else { name = DisplayName("") }
            heading = OverviewListHeading(kind: "Author", symbol: "person")
        }
        return WholeListOverview(
            overview: GroupOverview.wholeList(tree, name: name, property: property, viewer: model.index.viewer, status: model.status(for:)),
            context: OverviewContext(
                viewer: model.index.viewer, now: model.now, shorthands: model.shorthands,
                unnarrowedCount: nil, narrowedBy: "",
                select: { selection in
                    if case .pullRequest(let id) = selection { navigator.select(.pullRequest(id: id), at: listDepth) }
                },
                listHeading: heading))
    }
}
