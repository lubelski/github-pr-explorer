import GitHubPRExplorerCore
import SwiftUI

/// What the pull request list needs to draw its rows as a list of the window's stack.
struct StackListContext {
    let navigator: PaneStackNavigator
    /// The depth of the list's pane in the stack.
    let depth: Int
    var focusedDepth: FocusState<Int?>.Binding
}

/// A saved filter's tree of pull requests, drawn for the stack.
///
/// The rows are the list's rows (the title rows with their
/// triangles, stars, counts and drags, the pull request rows, the right-click menu and the Set
/// Shorthand popover), with the stack's rules for selecting:
///
/// - A click selects a row, and a click on the selected row releases it. A click on empty
///   space in the list releases its selection.
/// - A pull request row opens its page as the pane over the list, and a title row its
///   overview. The first row, "Overview", opens the whole list's overview.
/// - A double click on a title row does nothing more than a click: the triangle, Left and
///   Right open and close it.
/// - Up and down select the row before or after, so the pane over the list swaps. Return
///   selects the row the keys are on, or releases it when it is selected.
struct StackPullRequestTree: View {
    @Bindable var model: AppModel
    let stack: StackListContext
    @Binding var shorthandEditor: ShorthandEditorRequest?
    /// The pull request window's opener. This tree is the old window's, which is no longer
    /// shown, and the hook is kept as it was.
    @Environment(\.pullRequestWindowOpener) private var pullRequestWindow

    /// The pane a row of the tree opens.
    static func pane(for row: ListSelection) -> WindowPane {
        switch row {
        case .pullRequest(let id): .pullRequest(id: id)
        case .group(let id): .groupOverview(id: id)
        }
    }

    var body: some View {
        let navigator = stack.navigator, depth = stack.depth
        let rows = model.listTree.rows(closed: model.closedGroups)
        let selected = navigator.navigation.selection(at: depth)
        let cursor = navigator.cursor(at: depth)
        let landing = model.listLanding
        let overview = WindowPane.listOverview.entry
        let offersOverview = WindowNavigation.listsOfferOverviewRow
        let ids = (offersOverview ? [overview] : []) + rows.map { Self.pane(for: $0.id).entry }
        ScrollViewReader { proxy in
            StackScrollList(release: { navigator.release(at: depth) }) {
                if offersOverview {
                    StackOverviewRow(isSelected: selected == overview, isCursor: cursor == overview && selected != overview) {
                        navigator.toggle(.listOverview, at: depth)
                    }
                    .padding(.horizontal, 2)
                    .id(overview)
                }
                ForEach(rows) { row in
                    let entry = Self.pane(for: row.id).entry
                    rowView(row)
                        .modifier(ListRowOrderMarks(model: model, row: row, landing: landing))
                        .modifier(ShorthandPopoverAnchor(row: row.id, request: $shorthandEditor, shorthands: model.shorthands))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(StackSelectionFill(isSelected: selected == entry, isCursor: cursor == entry && selected != entry))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // A double-click opens the pull request's window.
                            if pullRequestWindow?.opensOnDoubleClick(row.id) == true {
                                navigator.select(Self.pane(for: row.id), at: depth)
                                return
                            }
                            navigator.toggle(Self.pane(for: row.id), at: depth)
                        }
                        .contextMenu {
                            ListRowContextMenu(model: model, rows: [row.id]) { shorthandEditor = $0 }
                        }
                        .padding(.horizontal, 8)
                        .id(entry)
                }
            }
            .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
            .onChange(of: cursor) { _, row in if let row { proxy.scrollTo(row) } }
        }
        .focusable()
        .focusEffectDisabled()
        .focused(stack.focusedDepth, equals: depth)
        .onKeyPress(.downArrow) { step(1, in: ids) }
        .onKeyPress(.upArrow) { step(-1, in: ids) }
        .onKeyPress(.return) {
            // Return on the selected row opens the pull request's window.
            if pullRequestWindow?.opensOnReturn(cursor: cursor, selected: selected) == true { return .handled }
            guard let cursor, let pane = WindowPane(entry: cursor) else { return .ignored }
            navigator.toggle(pane, at: depth)
            return .handled
        }
        .onKeyPress(.leftArrow) { left() }
        .onKeyPress(.rightArrow) { right(cursor: cursor) }
    }

    @ViewBuilder
    private func rowView(_ row: ListRow) -> some View {
        switch row.content {
        case .group(let group, let isOpen):
            ListGroupRow(model: model, group: group, isOpen: isOpen)
        case .pullRequest(let pr):
            PullRequestRow(pullRequest: pr, status: model.status(for: pr),
                           isViewer: model.index.viewer.isViewer(pr.author),
                           namedByAncestors: row.namedByAncestors,
                           shorthands: model.shorthands)
                .padding(.leading, CGFloat(row.depth) * ListTreeMetrics.indentStep)
                .background(alignment: .leading) { ListTreeGuides(depth: row.depth) }
        }
    }

    /// Up and down select the row before or after: the pane over the list swaps.
    private func step(_ offset: Int, in ids: [String]) -> KeyPress.Result {
        let navigator = stack.navigator
        guard let next = WindowNavigation.row(movingFrom: navigator.cursor(at: stack.depth), by: offset, in: ids),
              let pane = WindowPane(entry: next) else { return .ignored }
        navigator.setCursor(nil, at: stack.depth)
        navigator.select(pane, at: stack.depth)
        return .handled
    }

    /// Left, as in Finder: closes an open title row, or selects the row that holds the
    /// selection. Where there is nothing to do in the tree, it releases the pane under the
    /// list's selection, so the list closes.
    private func left() -> KeyPress.Result {
        let selection = model.listSelection, closed = model.closedGroups
        if !model.listGrouping.isNone, selection != nil {
            withAnimation(.snappy(duration: 0.2)) { model.moveSelectionOut() }
        }
        if model.listSelection == selection, model.closedGroups == closed {
            stack.navigator.release(at: stack.depth - 1)
        }
        return .handled
    }

    /// Right: opens a closed title row, and on an open one selects its first row. With nothing
    /// selected, it selects the row the keys are on.
    private func right(cursor: String?) -> KeyPress.Result {
        if model.listSelection?.groupID != nil {
            withAnimation(.snappy(duration: 0.2)) { model.moveSelectionIn() }
        } else if stack.navigator.navigation.selection(at: stack.depth) == nil, let cursor, let pane = WindowPane(entry: cursor) {
            stack.navigator.select(pane, at: stack.depth)
        }
        return .handled
    }
}
