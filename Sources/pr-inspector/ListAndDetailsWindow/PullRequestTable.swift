import AppKit
import PRInspectorCore
import SwiftUI

// The list of pull requests as a table of tall rows (Figma rows F.7, F.11 and F.13): the
// system's table, `NSTableView`, with its header of seven columns, its column widths, its
// sideways scrolling when the columns outgrow the window, and its clicks, keys and multiple
// selection. Each cell is SwiftUI (`PullRequestTableCells`).
//
// AppKit, because SwiftUI's `Table` gives no way to draw the selected row, and its `List` no
// header or sideways scrolling. The one place the table leaves the system's answer is how a
// selected row is drawn: a tint and a bar at its leading edge, in front and behind, so the row
// keeps its colors (F.11). The shape is carved out; what selects is still the system's.
//
// The things a row names on GitHub are links that a Command-click opens (F.12): the cells mark
// where they are (`listRowLink`), and the table opens the one under a Command-click before it
// would add the row to the selection. Every other click is the table's, as before.
//
// A right-click on the header is a menu of every column with a check, which turns a column on
// or off (F.6, cell B). The Pull Request column is in it and always on. The choice is the
// list's (`ListArrangement.hiddenColumns`), so on a saved list it is a trial until saved, and
// the columns left take the room (`PullRequestTableView.fitColumns`).

/// One line of the table: a group's heading in a grouped list, or a pull request.
enum PullRequestTableItem: Hashable, Identifiable {
    case heading(Heading)
    case row(PullRequestTableRow)

    struct Heading: Hashable {
        var id: String
        var title: String
        var count: Int
        var isOpen: Bool
        var accessibilityLabel: String
    }

    var id: String {
        switch self {
        case .heading(let heading): "heading:" + heading.id
        case .row(let row): row.id
        }
    }

    var row: PullRequestTableRow? { if case .row(let row) = self { row } else { nil } }

    /// The lines of an arranged list: each group's heading, then its pull requests when it is
    /// open; or the pull requests alone when the list is not grouped.
    static func items(_ arranged: ArrangedPullRequests, isOpen: (PullRequestGroup) -> Bool,
                      row: (PullRequest) -> PullRequestTableRow) -> [PullRequestTableItem] {
        guard let groups = arranged.groups else { return arranged.pullRequests.map { .row(row($0)) } }
        return groups.flatMap { group -> [PullRequestTableItem] in
            let open = isOpen(group)
            let heading = PullRequestTableItem.heading(Heading(id: group.id, title: group.title, count: group.pullRequests.count,
                                                               isOpen: open, accessibilityLabel: group.accessibilityLabel))
            return [heading] + (open ? group.pullRequests.map { .row(row($0)) } : [])
        }
    }
}

struct PullRequestTable: NSViewRepresentable {
    var items: [PullRequestTableItem]
    /// The model's selected pull request.
    var selectedID: PullRequest.ID?
    /// The list's first sort level, for the header's sort indicator.
    var firstSortLevel: ListSortLevel?
    /// The columns the list turns off.
    var hiddenColumns: Set<PullRequestTableColumn> = []
    /// Changes when another list shows: the selection is scrolled to the middle.
    var revealKey: String
    /// For renders, whose window is never in front: draw the selection as in front (true) or
    /// behind (false). Nil leaves it to the window.
    var selectionLooksFocused: Bool?
    /// What the File menu asks of the list.
    var commands: PullRequestTableCommands?
    var actions: Actions

    struct Actions {
        /// A pull request selected by a click or a key: the last one added to the selection.
        var select: (PullRequest.ID) -> Void
        /// Return, a double-click or Open in Window.
        var open: ([PullRequest.ID]) -> Void
        /// Command-Return, Open on GitHub and the row menu's other opens, and a Command-click on
        /// a link in a row.
        var openOnGitHub: ([URL]) -> Void
        /// The row menu's copy commands.
        var copy: (String) -> Void
        /// Whether the window is key and the list has the keyboard, for the File menu.
        var keyStateChanged: (PullRequestTableKeyState) -> Void
        /// A click on a group's heading.
        var toggleHeading: (String) -> Void
        /// A click on a column's header, for a column that sorts.
        var sortByHeader: (ListSortKey) -> Void
        /// A column turned on (true) or off (false) from the header's menu.
        var showColumn: (PullRequestTableColumn, Bool) -> Void
    }

    /// Each column's width: its least, where it starts, and its most. The Pull Request column
    /// takes what the window gives or takes away, between its least and its most; below its
    /// least the table scrolls sideways, and past its most the other columns shown share what
    /// is left, each up to its most (`PullRequestTableView.fitColumns`). The others start as
    /// narrow as their content allows with the header's sort indicator beside the title, so all
    /// seven fit a laptop's window (1,280 points) beside the navigation list.
    static func widths(_ column: PullRequestTableColumn) -> (least: CGFloat, start: CGFloat, most: CGFloat) {
        switch column {
        case .pullRequest: (240, 400, 900)
        case .size: (128, 148, 240)
        case .opened: (110, 132, 260)
        case .reviewers: (118, 140, 260)
        case .statusAndMerge: (100, 122, 220)
        case .reviewAndComments: (120, 146, 240)
        case .checksAndLastPush: (116, 146, 240)
        }
    }

    /// A cell's room on each side of its content. The header's titles line up with the content
    /// under them.
    static let cellLeading: CGFloat = 10
    static let cellTrailing: CGFloat = 8

    /// The room before a column's content: a little more in the first, clear of the selection's
    /// bar.
    static func leading(_ column: PullRequestTableColumn) -> CGFloat {
        column == .pullRequest ? cellLeading : cellLeading - 2
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let table = PullRequestTableView()
        table.style = .plain
        table.rowSizeStyle = .custom
        table.selectionHighlightStyle = .regular
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        table.backgroundColor = .textBackgroundColor
        table.usesAlternatingRowBackgroundColors = false
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsColumnReordering = false
        table.allowsColumnResizing = true
        table.allowsTypeSelect = true
        table.floatsGroupRows = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.headerView = PullRequestTableHeaderView()
        for column in PullRequestTableColumn.allCases {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
            let headerCell = PullRequestTableHeaderCell(textCell: column.title)
            headerCell.leadingInset = Self.leading(column) - PullRequestTableHeaderCell.systemInset
            tableColumn.headerCell = headerCell
            tableColumn.title = column.title
            let widths = Self.widths(column)
            tableColumn.minWidth = widths.least
            tableColumn.width = widths.start
            tableColumn.maxWidth = widths.most
            tableColumn.resizingMask = column == .pullRequest ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            if let key = column.sortKey {
                tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: false)
                tableColumn.headerToolTip = "Sort the list by \(key.title.lowercased())"
            }
            table.addTableColumn(tableColumn)
        }

        let coordinator = context.coordinator
        table.dataSource = coordinator
        table.delegate = coordinator
        table.target = coordinator
        table.action = #selector(Coordinator.clicked(_:))
        table.doubleAction = #selector(Coordinator.doubleClicked(_:))
        table.returnPressed = { [weak coordinator] in coordinator?.openSelection() }
        table.commandReturnPressed = { [weak coordinator] in coordinator?.openSelectionOnGitHub() }
        table.linkClicked = { [weak coordinator] address in coordinator?.actions?.openOnGitHub([address]) }
        table.keyStateChanged = { [weak coordinator] state in coordinator?.actions?.keyStateChanged(state) }
        let menu = NSMenu()
        menu.delegate = coordinator
        table.menu = menu
        // The header's right-click: the columns, each with a check.
        let headerMenu = NSMenu()
        headerMenu.autoenablesItems = false
        headerMenu.delegate = coordinator
        table.headerView?.menu = headerMenu
        coordinator.headerMenu = headerMenu
        coordinator.table = table
        commands?.coordinator = coordinator

        let scroll = PullRequestTableScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        coordinator.update(with: self)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        commands?.coordinator = context.coordinator
        // Nil but in the layout workflows, which mark each cell's content (`LayoutProbe`).
        context.coordinator.probe = context.environment.layoutProbe
        context.coordinator.update(with: self)
    }

    // MARK: - The coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        weak var table: PullRequestTableView?
        /// The header's menu of columns, which `menuNeedsUpdate` tells from the rows' menu.
        weak var headerMenu: NSMenu?
        var probe: LayoutProbe?
        private var items: [PullRequestTableItem] = []
        private(set) var hiddenColumns: Set<PullRequestTableColumn> = []
        private var rowsByID: [PullRequest.ID: Int] = [:]
        private(set) var actions: Actions?
        private var looksFocused: Bool?
        private var revealKey: String?
        /// The pull requests selected, in the order they were added.
        private var selectedIDs: [PullRequest.ID] = []
        private var isSettingSelection = false
        private var isSettingSort = false
        /// How each row's title and labels fit the Pull Request column at its width now.
        private var layouts: [PullRequest.ID: RowLayout] = [:]
        private var layoutWidth: CGFloat = 0

        struct RowLayout: Equatable {
            var titleLines: Int
            var labelsShown: Int
        }

        func update(with table: PullRequestTable) {
            guard let tableView = self.table else { return }
            actions = table.actions
            if looksFocused != table.selectionLooksFocused {
                looksFocused = table.selectionLooksFocused
                tableView.enumerateAvailableRowViews { rowView, _ in
                    (rowView as? PullRequestTableRowView)?.looksFocused = table.selectionLooksFocused
                }
            }
            if items != table.items {
                items = table.items
                rowsByID = Dictionary(items.enumerated().compactMap { position, item in item.row.map { ($0.id, position) } },
                                      uniquingKeysWith: { first, _ in first })
                layouts = layouts.filter { rowsByID[$0.key] != nil }
                tableView.reloadData()
                showSelection(of: table.selectedID, reselect: true)
            } else {
                showSelection(of: table.selectedID, reselect: false)
            }
            showSort(table.firstSortLevel)
            showColumns(hiding: table.hiddenColumns)
            if revealKey != table.revealKey {
                revealKey = table.revealKey
                // Once the table has its size.
                DispatchQueue.main.async { [weak self] in self?.scrollSelectionIntoView(centered: true) }
            }
        }

        // MARK: Selection

        /// Selects what the model has selected. A selection of several that holds it stays as
        /// it is, since the model keeps only one.
        private func showSelection(of id: PullRequest.ID?, reselect: Bool) {
            guard let tableView = table else { return }
            var scrolls = false
            if let id {
                if !selectedIDs.contains(id) {
                    selectedIDs = [id]
                    scrolls = true
                }
            } else {
                selectedIDs = []
            }
            let rows = IndexSet(selectedIDs.compactMap { rowsByID[$0] })
            if rows != tableView.selectedRowIndexes || reselect {
                isSettingSelection = true
                tableView.selectRowIndexes(rows, byExtendingSelection: false)
                isSettingSelection = false
            }
            if scrolls { scrollSelectionIntoView(centered: false) }
        }

        func scrollSelectionIntoView(centered: Bool) {
            guard let tableView = table, let id = selectedIDs.last, let row = rowsByID[id] else { return }
            tableView.layoutSubtreeIfNeeded()
            var rect = tableView.rect(ofRow: row)
            if centered {
                let visible = tableView.visibleRect.height
                if visible > rect.height { rect = rect.insetBy(dx: 0, dy: -(visible - rect.height) / 2) }
            }
            rect.origin.x = tableView.visibleRect.minX
            rect.size.width = 1
            tableView.scrollToVisible(rect)
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSettingSelection, let tableView = table else { return }
            let selected = tableView.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].row?.id : nil }
            // Keep the order they were added in, the newest last.
            selectedIDs = selectedIDs.filter(selected.contains) + selected.filter { !selectedIDs.contains($0) }
            let last = tableView.selectedRow
            if items.indices.contains(last), let id = items[last].row?.id {
                selectedIDs.removeAll { $0 == id }
                selectedIDs.append(id)
                actions?.select(id)
            }
        }

        /// A click on empty space, or one that would leave nothing selected, clears nothing, as
        /// the list did before. Headings are never selected.
        func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
            let rows = IndexSet(proposed.filter { items.indices.contains($0) && items[$0].row != nil })
            return rows.isEmpty && !tableView.selectedRowIndexes.isEmpty ? tableView.selectedRowIndexes : rows
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            items.indices.contains(row) && items[row].row != nil
        }

        // MARK: Opening

        /// The pull requests a click on `row` means: the selection when the row is in it, or
        /// the row alone.
        private func rows(clicked row: Int) -> [PullRequestTableRow] {
            guard let tableView = table, items.indices.contains(row), let clicked = items[row].row else { return [] }
            return tableView.selectedRowIndexes.contains(row) ? selectedRows() : [clicked]
        }

        /// The selection in the list's order.
        private func selectedRows() -> [PullRequestTableRow] {
            table?.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].row : nil } ?? []
        }

        /// The selection's pull requests in the list's order.
        func orderedSelection() -> [PullRequest.ID] {
            selectedRows().map(\.id)
        }

        func openSelection() {
            let ids = orderedSelection()
            if !ids.isEmpty { actions?.open(ids) }
        }

        /// Command-Return: what is selected, on GitHub.
        func openSelectionOnGitHub() {
            let addresses = selectedRows().map(\.addresses.pullRequest)
            if !addresses.isEmpty { actions?.openOnGitHub(addresses) }
        }

        @objc func doubleClicked(_ sender: Any?) {
            guard let tableView = table else { return }
            let ids = rows(clicked: tableView.clickedRow).map(\.id)
            if !ids.isEmpty { actions?.open(ids) }
        }

        /// A click on a group's heading opens or closes it.
        @objc func clicked(_ sender: Any?) {
            guard let tableView = table, items.indices.contains(tableView.clickedRow),
                  case .heading(let heading) = items[tableView.clickedRow] else { return }
            actions?.toggleHeading(heading.id)
        }

        // MARK: The columns

        /// Hides the columns the list turns off and shows the rest, then fits them to the
        /// table's width, so the columns left take the room. A row is as tall as the cells it
        /// shows, so every row's height is worked out again.
        private func showColumns(hiding hidden: Set<PullRequestTableColumn>) {
            guard let tableView = table, hidden != hiddenColumns else { return }
            hiddenColumns = hidden
            for tableColumn in tableView.tableColumns {
                guard let column = PullRequestTableColumn(rawValue: tableColumn.identifier.rawValue) else { continue }
                tableColumn.isHidden = hidden.contains(column) && column.canBeTurnedOff
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                tableView.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<items.count))
            }
            (tableView.enclosingScrollView as? PullRequestTableScrollView)?.fitAgain()
        }

        /// The header's menu: every column with a check, the Pull Request column checked and
        /// turned off (`PullRequestTableColumn.menuItems`).
        static func columnMenuItems(hidden: Set<PullRequestTableColumn>, target: AnyObject?) -> [NSMenuItem] {
            PullRequestTableColumn.menuItems(hidden: hidden).map { entry in
                let item = NSMenuItem(title: entry.title, action: entry.isEnabled ? #selector(Coordinator.chooseColumn(_:)) : nil, keyEquivalent: "")
                item.target = entry.isEnabled ? target : nil
                item.state = entry.isShown ? .on : .off
                item.isEnabled = entry.isEnabled
                item.toolTip = entry.help
                item.representedObject = entry.column.rawValue
                return item
            }
        }

        @objc private func chooseColumn(_ item: NSMenuItem) {
            guard let name = item.representedObject as? String, let column = PullRequestTableColumn(rawValue: name) else { return }
            actions?.showColumn(column, item.state != .on)
        }

        // MARK: The row's menu

        /// A row's right-click menu (F.12): Open in Window and Open on GitHub, with the keys the
        /// File menu answers, then the copy commands, then the other places on GitHub. For
        /// several pull requests, what is about one is left out (`PullRequestRowMenuItem`). The
        /// header's menu is the columns.
        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            if menu === headerMenu {
                Self.columnMenuItems(hidden: hiddenColumns, target: self).forEach(menu.addItem)
                return
            }
            guard let tableView = table else { return }
            let rows = rows(clicked: tableView.clickedRow)
            for (position, section) in PullRequestRowMenuItem.sections(count: rows.count).enumerated() {
                if position > 0 { menu.addItem(.separator()) }
                for command in section {
                    let item = NSMenuItem(title: command.title(count: rows.count), action: #selector(chooseFromMenu(_:)),
                                          keyEquivalent: command.key == nil ? "" : "\r")
                    item.keyEquivalentModifierMask = command.key == .commandReturn ? .command : []
                    item.target = self
                    item.representedObject = RowMenuChoice(command: command, rows: rows)
                    menu.addItem(item)
                }
            }
        }

        private struct RowMenuChoice {
            var command: PullRequestRowMenuItem
            var rows: [PullRequestTableRow]
        }

        @objc private func chooseFromMenu(_ item: NSMenuItem) {
            guard let choice = item.representedObject as? RowMenuChoice else { return }
            switch choice.command {
            case .openInWindow: actions?.open(choice.rows.map(\.id))
            case .copy(let copy): actions?.copy(copy.text(choice.rows))
            default: if let addresses = choice.command.addresses(choice.rows) { actions?.openOnGitHub(addresses) }
            }
        }

        // MARK: Sorting

        /// Shows the list's first sort level as the header's sort indicator, on the column that
        /// shows it, if any.
        private func showSort(_ level: ListSortLevel?) {
            guard let tableView = table else { return }
            var wanted: [NSSortDescriptor] = []
            if let level, PullRequestTableColumn.showing(level.by) != nil {
                wanted = [NSSortDescriptor(key: level.by.rawValue, ascending: level.direction == .ascending)]
            }
            guard tableView.sortDescriptors != wanted else { return }
            isSettingSort = true
            tableView.sortDescriptors = wanted
            isSettingSort = false
        }

        /// A click on a header changes the list's one sort, as the view editor does. Which
        /// direction it runs is the list's rule (`ListArrangement.sortedFromHeader`), not the
        /// table's, and the indicator follows the list once it has changed.
        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isSettingSort else { return }
            let key = tableView.sortDescriptors.first?.key.flatMap(ListSortKey.init(rawValue:))
            isSettingSort = true
            tableView.sortDescriptors = oldDescriptors
            isSettingSort = false
            if let key { actions?.sortByHeader(key) }
        }

        // MARK: Rows

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            items.indices.contains(row) && items[row].row == nil
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            guard items.indices.contains(row) else { return PullRequestTableMetrics.headingHeight }
            switch items[row] {
            case .heading: return PullRequestTableMetrics.headingHeight
            case .row(let pullRequest):
                return PullRequestTableMetrics.rowHeight(pullRequest, titleLines: layout(pullRequest).titleLines, hiding: hiddenColumns)
            }
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            if items.indices.contains(row), items[row].row == nil {
                return tableView.makeView(withIdentifier: PullRequestTableHeadingRowView.identifier, owner: nil) as? PullRequestTableHeadingRowView
                    ?? PullRequestTableHeadingRowView()
            }
            let view = tableView.makeView(withIdentifier: PullRequestTableRowView.identifier, owner: nil) as? PullRequestTableRowView
                ?? PullRequestTableRowView()
            view.looksFocused = looksFocused
            return view
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard items.indices.contains(row) else { return nil }
            switch items[row] {
            case .heading(let heading):
                let cell = HostingCell.make(in: tableView, identifier: "heading", leading: 0, trailing: 0)
                cell.show(PullRequestTableHeading(heading: heading))
                return cell
            case .row(let pullRequest):
                guard let identifier = tableColumn?.identifier, let column = PullRequestTableColumn(rawValue: identifier.rawValue) else {
                    return nil
                }
                let cell = HostingCell.make(in: tableView, identifier: column.rawValue,
                                            leading: PullRequestTable.leading(column), trailing: PullRequestTable.cellTrailing)
                cell.probeMark = probe.map { ($0, "list.cell:\(column.rawValue):\(pullRequest.id)") }
                switch column {
                case .pullRequest:
                    let fit = layout(pullRequest)
                    cell.show(PullRequestTableTitleCell(row: pullRequest, titleLines: fit.titleLines, labelsShown: fit.labelsShown))
                case .size: cell.show(PullRequestTableSizeCell(row: pullRequest))
                case .opened: cell.show(PullRequestTableOpenedCell(row: pullRequest))
                case .reviewers: cell.show(PullRequestTableReviewersCell(row: pullRequest))
                case .statusAndMerge: cell.show(PullRequestTableStatusCell(row: pullRequest))
                case .reviewAndComments: cell.show(PullRequestTableReviewCell(row: pullRequest))
                case .checksAndLastPush: cell.show(PullRequestTableChecksCell(row: pullRequest))
                }
                return cell
            }
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            items.indices.contains(row) ? items[row].row?.title : nil
        }

        // MARK: Fitting the title and labels

        private var pullRequestColumnWidth: CGFloat {
            table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(PullRequestTableColumn.pullRequest.rawValue))?.width
                ?? PullRequestTable.widths(.pullRequest).start
        }

        /// How the title and labels fit the Pull Request column now.
        private func layout(_ row: PullRequestTableRow) -> RowLayout {
            let width = pullRequestColumnWidth
            if width != layoutWidth {
                layoutWidth = width
                layouts = [:]
            }
            if let known = layouts[row.id] { return known }
            let room = width - PullRequestTable.cellLeading - PullRequestTable.cellTrailing
            let fit = RowLayout(titleLines: PullRequestTableTitleFit.lines(row.title, width: room),
                                labelsShown: PullRequestLabelsLine.fitting(row.labels, width: room))
            layouts[row.id] = fit
            return fit
        }

        /// A wider or narrower Pull Request column can change how many lines a title takes, and
        /// so the row's height.
        func tableViewColumnDidResize(_ notification: Notification) {
            guard let tableView = table,
                  let column = notification.userInfo?["NSTableColumn"] as? NSTableColumn,
                  column.identifier.rawValue == PullRequestTableColumn.pullRequest.rawValue else { return }
            let before = layouts
            layouts = [:]
            layoutWidth = column.width
            var changed = IndexSet()
            for (position, item) in items.enumerated() {
                guard let row = item.row else { continue }
                if before[row.id] != layout(row) { changed.insert(position) }
            }
            guard !changed.isEmpty else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                tableView.noteHeightOfRows(withIndexesChanged: changed)
            }
            let visible = tableView.rows(in: tableView.visibleRect)
            let shown = changed.filter { $0 >= visible.location && $0 < visible.location + visible.length }
            if !shown.isEmpty { tableView.reloadData(forRowIndexes: IndexSet(shown), columnIndexes: IndexSet(integer: 0)) }
        }
    }
}

/// How many lines a title takes at a width, measured as SwiftUI draws it: 13 points, semibold,
/// at most two.
@MainActor
enum PullRequestTableTitleFit {
    static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)

    static func lines(_ title: String, width: CGFloat) -> Int {
        guard width > 0 else { return 1 }
        let line = ceil(font.ascender - font.descender + font.leading)
        let rect = (title as NSString).boundingRect(with: NSSize(width: width, height: 10_000),
                                                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                    attributes: [.font: font])
        return min(PullRequestTableMetrics.titleLineLimit, max(1, Int((rect.height / line).rounded())))
    }
}

// MARK: - The table view

/// The header, drawn in the list's own color. The system draws it over a material that lets
/// the rows show through as they scroll under it, and that a render cannot draw.
final class PullRequestTableHeaderView: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        super.draw(dirtyRect)
    }
}

/// A column's title, moved in to line up with the content under it.
final class PullRequestTableHeaderCell: NSTableHeaderCell {
    /// Where the system draws a title, from the column's edge.
    static let systemInset: CGFloat = 3
    var leadingInset: CGFloat = 0

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        var frame = cellFrame
        frame.origin.x += leadingInset
        frame.size.width -= leadingInset
        super.drawInterior(withFrame: frame, in: controlView)
    }
}

/// The table's scroll view. When the window's width changes, or a column is turned on or off,
/// the columns are fitted to the width again (`PullRequestTableView.fitColumns`). The table
/// fits its first column as the window is resized, but not for the width it is first given, and
/// it leaves room empty past that column's most.
final class PullRequestTableScrollView: NSScrollView {
    private var fittedWidth: CGFloat = 0

    override func layout() {
        super.layout()
        let width = contentView.bounds.width
        guard width > 0, width != fittedWidth, let table = documentView as? PullRequestTableView else { return }
        fittedWidth = width
        table.fitColumns(to: width)
    }

    /// Fits the columns again at the next layout, as after a column is turned on or off.
    func fitAgain() {
        fittedWidth = 0
        needsLayout = true
    }
}

/// Whether the list's window is key and the list has the keyboard: File, Open in Window answers
/// Return only then, so Return still reaches a text field, a sheet or a popover.
struct PullRequestTableKeyState: Equatable {
    var windowIsKey = false
    var listIsFirstResponder = false
}

/// What the File menu asks of the list: what is selected in it, in the list's order.
@MainActor
final class PullRequestTableCommands {
    weak var coordinator: PullRequestTable.Coordinator?

    var selection: [PullRequest.ID] { coordinator?.orderedSelection() ?? [] }
}

/// The table, with Return opening the selection, as a double-click does, and Command-Return
/// opening it on GitHub. The File menu's commands answer the same keys while the list has the
/// keyboard; these are for when it does not catch them.
///
/// A Command-click on a link in a row opens it and leaves the selection as it was. A
/// Command-click anywhere else adds the row to the selection or takes it away, as in any Mac list,
/// and every other click is the table's own.
final class PullRequestTableView: NSTableView {
    var returnPressed: (() -> Void)?
    var commandReturnPressed: (() -> Void)?
    var linkClicked: ((URL) -> Void)?
    var keyStateChanged: ((PullRequestTableKeyState) -> Void)?

    // MARK: Fitting the columns

    /// What the last fit gave each column other than the Pull Request column, past the width
    /// it had, so the next fit can take it back.
    private var givenRoom: [NSUserInterfaceItemIdentifier: CGFloat] = [:]

    /// Fits the columns shown to `width`, the room the scroll view gives the table. The Pull
    /// Request column takes what the window gives or takes away, between its least and its
    /// most, by the table's own rule (`firstColumnOnlyAutoresizingStyle`); below its least the
    /// table scrolls sideways. Past its most, the other columns shown share what is left, each
    /// up to its most, so turning columns off never leaves room empty at the trailing edge.
    /// What an earlier fit gave them is taken back first, so the Pull Request column always
    /// gives and takes first. A width a person dragged a column to is kept.
    func fitColumns(to width: CGFloat) {
        for tableColumn in tableColumns {
            guard let given = givenRoom[tableColumn.identifier] else { continue }
            tableColumn.width = max(tableColumn.minWidth, tableColumn.width - given)
        }
        givenRoom = [:]
        sizeToFit()

        let shown = tableColumns.filter { !$0.isHidden }
        let used = shown.reduce(0) { $0 + $1.width + intercellSpacing.width }
        var room = floor(width - used)
        var growing = shown.filter { $0.identifier.rawValue != PullRequestTableColumn.pullRequest.rawValue && $0.width < $0.maxWidth }
        while room >= 1, !growing.isEmpty {
            // Whole points, the rest to the last, so a render is the same on every run.
            let share = max(1, floor(room / CGFloat(growing.count)))
            for (position, tableColumn) in growing.enumerated() where room >= 1 {
                let wanted = position == growing.count - 1 ? room : share
                let given = min(wanted, tableColumn.maxWidth - tableColumn.width)
                tableColumn.width += given
                givenRoom[tableColumn.identifier, default: 0] += given
                room -= given
            }
            growing = growing.filter { $0.width < $0.maxWidth }
        }
    }

    /// The modifier keys that matter here, with Caps Lock and the keypad's left out.
    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection([.command, .shift, .option, .control])
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 {
            switch Self.modifiers(event.modifierFlags) {
            case []: returnPressed?(); return
            case .command: commandReturnPressed?(); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    // MARK: Links

    /// A Command-click on a link is the link's. Every other click goes to the table as it came.
    override func mouseDown(with event: NSEvent) {
        if opensLink(event) { return }
        super.mouseDown(with: event)
    }

    /// For a Command-click on a link, opens it and returns true. The second click of a
    /// double-click opens nothing more, and is the link's too. Any other click returns false and
    /// opens nothing.
    func opensLink(_ event: NSEvent) -> Bool {
        guard Self.modifiers(event.modifierFlags) == .command, let address = link(at: convert(event.locationInWindow, from: nil)) else {
            return false
        }
        if event.clickCount == 1 { linkClicked?(address) }
        return true
    }

    /// The address of the link at `point`, in the table's coordinates, if a row's cell has one
    /// there.
    func link(at point: NSPoint) -> URL? {
        let row = row(at: point)
        let column = column(at: point)
        guard row >= 0, column >= 0, let cell = view(atColumn: column, row: row, makeIfNecessary: false) as? HostingCell else {
            return nil
        }
        return cell.link(at: cell.convert(point, from: self))
    }

    /// While Command is held over a link, the pointer is a pointing hand.
    private var linkTracking: NSTrackingArea?
    private var showsLinkPointer = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if linkTracking == nil {
            let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            linkTracking = area
        }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateLinkPointer(event.modifierFlags, at: event.locationInWindow)
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        if let location = window?.mouseLocationOutsideOfEventStream { updateLinkPointer(event.modifierFlags, at: location) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        updateLinkPointer([], at: event.locationInWindow)
    }

    private func updateLinkPointer(_ flags: NSEvent.ModifierFlags, at locationInWindow: NSPoint) {
        let overLink = Self.modifiers(flags) == .command && link(at: convert(locationInWindow, from: nil)) != nil
        if overLink {
            NSCursor.pointingHand.set()
            showsLinkPointer = true
        } else if showsLinkPointer {
            NSCursor.arrow.set()
            showsLinkPointer = false
        }
    }

    // MARK: Having the keyboard

    private var keyState = PullRequestTableKeyState()

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { report(PullRequestTableKeyState(windowIsKey: window?.isKeyWindow == true, listIsFirstResponder: true)) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { report(PullRequestTableKeyState(windowIsKey: window?.isKeyWindow == true, listIsFirstResponder: false)) }
        return resigned
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged(_:)),
                                                   name: NSWindow.didBecomeKeyNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged(_:)),
                                                   name: NSWindow.didResignKeyNotification, object: window)
        }
        windowKeyChanged(nil)
    }

    @objc private func windowKeyChanged(_ notification: Notification?) {
        report(PullRequestTableKeyState(windowIsKey: window?.isKeyWindow == true, listIsFirstResponder: window?.firstResponder === self))
    }

    /// After the event that changed it, so no view's state changes while SwiftUI updates.
    private func report(_ state: PullRequestTableKeyState) {
        guard state != keyState else { return }
        keyState = state
        DispatchQueue.main.async { [weak self] in self?.keyStateChanged?(state) }
    }
}

/// A cell: SwiftUI content, with room on each side. It takes no clicks itself, so every click
/// is the table's: selecting, extending the selection, a double-click, a right-click. Pointing
/// still reaches the content, for its hover readouts. It keeps where its content's links are,
/// for the table's Command-click.
final class HostingCell: NSTableCellView {
    private let hosting = NSHostingView(rootView: AnyView(EmptyView()))
    private var leadingConstraint: NSLayoutConstraint?
    private var trailingConstraint: NSLayoutConstraint?
    /// The content's links, in the hosting view's coordinates, the one on top first.
    private(set) var links: [ListRowLink] = []

    static func make(in tableView: NSTableView, identifier: String, leading: CGFloat, trailing: CGFloat) -> HostingCell {
        let id = NSUserInterfaceItemIdentifier("cell." + identifier)
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? HostingCell ?? HostingCell(identifier: id)
        cell.leadingConstraint?.constant = leading
        cell.trailingConstraint?.constant = -trailing
        return cell
    }

    private init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        let leading = hosting.leadingAnchor.constraint(equalTo: leadingAnchor)
        let trailing = hosting.trailingAnchor.constraint(equalTo: trailingAnchor)
        NSLayoutConstraint.activate([
            leading, trailing,
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        leadingConstraint = leading
        trailingConstraint = trailing
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Set only in the layout workflows: the probe, and the name the cell's content is marked by.
    var probeMark: (LayoutProbe, String)?

    func show(_ content: some View) {
        if let (probe, id) = probeMark {
            hosting.rootView = AnyView(framed(content.layoutProbe(id)).environment(\.layoutProbe, probe))
        } else {
            hosting.rootView = AnyView(framed(content))
        }
    }

    private func framed(_ content: some View) -> some View {
        content
            .padding(.vertical, PullRequestTableMetrics.rowPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .coordinateSpace(.named(ListRowLinks.space))
            .onPreferenceChange(ListRowLinks.self) { [weak self] links in
                MainActor.assumeIsolated { self?.links = links }
            }
    }

    /// The address of the link at `point`, in the cell's coordinates.
    func link(at point: NSPoint) -> URL? {
        let inContent = hosting.convert(point, from: self)
        return links.first { $0.frame.contains(inContent) }?.address
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Row views

/// A pull request's row. Selected, it is a light tint of the accent color with a bar at its
/// leading edge while the list is in front, and the same in gray behind it, so the text, the
/// faces and the states keep their colors (Figma row F.11). The system's solid fill turned every
/// color white and changed the row's character twice. Rows are parted by a hairline.
final class PullRequestTableRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("row")

    /// Set in renders, whose window is never in front.
    var looksFocused: Bool? {
        didSet { if looksFocused != oldValue { needsDisplay = true } }
    }

    static let barWidth: CGFloat = 3

    convenience init() {
        self.init(frame: .zero)
        identifier = Self.identifier
    }

    private var drawsFocused: Bool { looksFocused ?? isEmphasized }

    /// The cells keep their colors when selected.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        let focused = drawsFocused
        let tint = focused ? NSColor.controlAccentColor.withAlphaComponent(0.11) : NSColor.labelColor.withAlphaComponent(0.055)
        tint.setFill()
        bounds.fill()
        let bar = focused ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor
        bar.setFill()
        let barRect = NSRect(x: 0, y: 0, width: Self.barWidth, height: bounds.height)
        barRect.fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: isFlipped ? bounds.maxY - 1 : 0, width: bounds.width, height: 1).fill()
    }
}

/// A group's heading, which stays at the top while its group scrolls under it. It is drawn in
/// the list's own color, so no row shows through it.
final class PullRequestTableHeadingRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("heading")

    convenience init() {
        self.init(frame: .zero)
        identifier = Self.identifier
    }

    override func drawBackground(in dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: isFlipped ? bounds.maxY - 1 : 0, width: bounds.width, height: 1).fill()
    }
}

extension EnvironmentValues {
    /// For renders, whose window is never in front: draw the list's selection as in front
    /// (true) or behind (false). Nil leaves it to the window.
    @Entry var listSelectionLooksFocused: Bool? = nil
}
