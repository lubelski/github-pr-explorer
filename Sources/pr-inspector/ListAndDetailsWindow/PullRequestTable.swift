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
    /// Changes when another list shows: the selection is scrolled to the middle.
    var revealKey: String
    /// For renders, whose window is never in front: draw the selection as in front (true) or
    /// behind (false). Nil leaves it to the window.
    var selectionLooksFocused: Bool?
    var actions: Actions

    struct Actions {
        /// A pull request selected by a click or a key: the last one added to the selection.
        var select: (PullRequest.ID) -> Void
        /// Return, a double-click or Open in Window.
        var open: ([PullRequest.ID]) -> Void
        /// A click on a group's heading.
        var toggleHeading: (String) -> Void
        /// A click on a column's header, for a column that sorts.
        var sortByHeader: (ListSortKey) -> Void
    }

    /// Each column's width: its least, where it starts, and its most. The Pull Request column
    /// takes what the window gives or takes away, down to its least; past that the table
    /// scrolls sideways. The others start as narrow as their content allows with the header's
    /// sort indicator beside the title, so all seven fit a laptop's window (1,280 points) beside
    /// the navigation list.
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
        let menu = NSMenu()
        menu.delegate = coordinator
        table.menu = menu
        coordinator.table = table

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
        context.coordinator.update(with: self)
    }

    // MARK: - The coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        weak var table: PullRequestTableView?
        private var items: [PullRequestTableItem] = []
        private var rowsByID: [PullRequest.ID: Int] = [:]
        private var actions: Actions?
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
        private func ids(clicked row: Int) -> [PullRequest.ID] {
            guard let tableView = table, items.indices.contains(row), let id = items[row].row?.id else { return [] }
            return tableView.selectedRowIndexes.contains(row) ? orderedSelection() : [id]
        }

        /// The selection in the list's order.
        private func orderedSelection() -> [PullRequest.ID] {
            table?.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].row?.id : nil } ?? []
        }

        func openSelection() {
            let ids = orderedSelection()
            if !ids.isEmpty { actions?.open(ids) }
        }

        @objc func doubleClicked(_ sender: Any?) {
            guard let tableView = table else { return }
            let ids = ids(clicked: tableView.clickedRow)
            if !ids.isEmpty { actions?.open(ids) }
        }

        /// A click on a group's heading opens or closes it.
        @objc func clicked(_ sender: Any?) {
            guard let tableView = table, items.indices.contains(tableView.clickedRow),
                  case .heading(let heading) = items[tableView.clickedRow] else { return }
            actions?.toggleHeading(heading.id)
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let tableView = table else { return }
            let ids = ids(clicked: tableView.clickedRow)
            guard !ids.isEmpty else { return }
            let item = NSMenuItem(title: ids.count == 1 ? "Open in Window" : "Open \(ids.count) in Windows",
                                  action: #selector(openFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = ids
            menu.addItem(item)
        }

        @objc private func openFromMenu(_ item: NSMenuItem) {
            if let ids = item.representedObject as? [PullRequest.ID] { actions?.open(ids) }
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
                return PullRequestTableMetrics.rowHeight(pullRequest, titleLines: layout(pullRequest).titleLines)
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
                switch column {
                case .pullRequest:
                    let fit = layout(pullRequest)
                    cell.show(PullRequestTableTitleCell(row: pullRequest, titleLines: fit.titleLines, labelsShown: fit.labelsShown))
                case .size: cell.show(PullRequestTableSizeCell(size: pullRequest.size))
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

/// The table's scroll view. When the window's width changes, the Pull Request column takes the
/// change, down to its least, before the table scrolls sideways. The table does this as the
/// window is resized, but not for the width it is first given.
final class PullRequestTableScrollView: NSScrollView {
    private var fittedWidth: CGFloat = 0

    override func layout() {
        super.layout()
        let width = contentView.bounds.width
        guard width > 0, width != fittedWidth, let table = documentView as? NSTableView else { return }
        fittedWidth = width
        table.sizeToFit()
    }
}

/// The table, with Return opening the selection, as a double-click does.
final class PullRequestTableView: NSTableView {
    var returnPressed: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            returnPressed?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// A cell: SwiftUI content, with room on each side. It takes no clicks itself, so every click
/// is the table's: selecting, extending the selection, a double-click, a right-click. Pointing
/// still reaches the content, for its hover readouts.
final class HostingCell: NSTableCellView {
    private let hosting = NSHostingView(rootView: AnyView(EmptyView()))
    private var leadingConstraint: NSLayoutConstraint?
    private var trailingConstraint: NSLayoutConstraint?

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

    func show(_ content: some View) {
        hosting.rootView = AnyView(
            content
                .padding(.vertical, PullRequestTableMetrics.rowPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        )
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
