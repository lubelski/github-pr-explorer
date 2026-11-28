import Foundation

// Edit Layout's operations, as pure changes to a layout value. The page in edit mode only
// calls these, so everything a drag, a size toggle or a tab's menu does is tested here, and
// the file that comes out is the same format `ctl`, MCP and a hand edit read and write.

/// Where a block is: its tab, its column in that tab, and its place in that column.
public struct BlockLocation: Sendable, Hashable {
    public var tab: Int
    public var column: Int
    public var index: Int

    public init(tab: Int, column: Int, index: Int) {
        self.tab = tab
        self.column = column
        self.index = index
    }
}

/// A place a block can be put: before the block now at `index` in that column, or at its end
/// when `index` is the column's count. It is read against the layout as it is before the move.
public struct BlockSlot: Sendable, Hashable {
    public var tab: Int
    public var column: Int
    public var index: Int

    public init(tab: Int, column: Int, index: Int) {
        self.tab = tab
        self.column = column
        self.index = index
    }
}

extension PageLayout {
    /// True when the layout places neither header block. The page then draws the header fixed
    /// above the tabs, as it did before the header was blocks, so a file written before then
    /// looks the same. When it places either, the header is wherever the layout puts it, and a
    /// header block the layout leaves out is not drawn.
    public var headerIsFixed: Bool { !placements.contains { $0.kind.isHeader } }

    /// Whether the layout places this kind anywhere, on any tab.
    public func contains(_ kind: BlockKind) -> Bool { placements.contains { $0.kind == kind } }

    /// Where the first block of this kind is.
    public func location(of kind: BlockKind) -> BlockLocation? {
        for (t, tab) in tabs.enumerated() {
            for (c, column) in tab.columns.enumerated() {
                if let i = column.blocks.firstIndex(where: { $0.kind == kind }) {
                    return BlockLocation(tab: t, column: c, index: i)
                }
            }
        }
        return nil
    }

    public func placement(at location: BlockLocation) -> BlockPlacement? {
        guard tabs.indices.contains(location.tab),
              tabs[location.tab].columns.indices.contains(location.column),
              tabs[location.tab].columns[location.column].blocks.indices.contains(location.index) else { return nil }
        return tabs[location.tab].columns[location.column].blocks[location.index]
    }

    /// The kinds the layout does not place, in the order `BlockKind` lists them: what Edit
    /// Layout's tray offers. While the header is fixed its two blocks are on the page, above the
    /// tabs, so they are not offered.
    public var kindsNotPlaced: [BlockKind] {
        let fixed = headerIsFixed
        return BlockKind.allCases.filter { !contains($0) && !(fixed && $0.isHeader) }
    }

    // MARK: The header

    /// Turns a fixed header into two placed blocks where the page draws it today, as near as
    /// blocks can: "Title and status" at the top of the first tab's first column, and "Actions"
    /// at the top of its last column (under "Title and status" when there is one column). It
    /// changes nothing when either is placed already.
    ///
    /// - Returns: For each block added, the column of the first tab it went into. Each went in
    ///   at the top, so a slot read before this moves down by one for each in its column.
    @discardableResult
    public mutating func placeHeaderBlocks() -> [Int] {
        guard headerIsFixed, !tabs.isEmpty else { return [] }
        if tabs[0].columns.isEmpty {
            tabs[0].columns.append(LayoutColumn(width: 1, blocks: []))
        }
        let last = tabs[0].columns.count - 1
        if last == 0 {
            tabs[0].columns[0].blocks.insert(contentsOf: [BlockPlacement(.titleAndStatus), BlockPlacement(.actions)], at: 0)
            return [0, 0]
        }
        tabs[0].columns[0].blocks.insert(BlockPlacement(.titleAndStatus), at: 0)
        tabs[0].columns[last].blocks.insert(BlockPlacement(.actions), at: 0)
        return [0, last]
    }

    // MARK: Blocks

    private func isValid(_ slot: BlockSlot) -> Bool {
        tabs.indices.contains(slot.tab) && tabs[slot.tab].columns.indices.contains(slot.column)
    }

    /// Moves a block to a slot: another place in its column, another column, or another tab's
    /// column. A slot just before or after the block itself changes nothing.
    public mutating func moveBlock(from location: BlockLocation, to slot: BlockSlot) {
        guard let placement = placement(at: location), isValid(slot) else { return }
        var index = min(max(0, slot.index), tabs[slot.tab].columns[slot.column].blocks.count)
        if slot.tab == location.tab, slot.column == location.column, location.index < index {
            index -= 1
        }
        tabs[location.tab].columns[location.column].blocks.remove(at: location.index)
        tabs[slot.tab].columns[slot.column].blocks.insert(placement, at: index)
    }

    /// Moves a block onto another tab, as dropping it on the tab's title does: to the end of
    /// that tab's first column, which is made when the tab has none. Onto its own tab it
    /// changes nothing.
    public mutating func moveBlock(from location: BlockLocation, toTab tab: Int) {
        guard let placement = placement(at: location), tabs.indices.contains(tab), tab != location.tab else { return }
        tabs[location.tab].columns[location.column].blocks.remove(at: location.index)
        append(placement, toTab: tab)
    }

    /// Puts a block of a kind the layout does not place yet at a slot. A kind already placed is
    /// moved there instead, so Edit Layout never places a kind twice.
    public mutating func insertBlock(_ placement: BlockPlacement, at slot: BlockSlot) {
        if let existing = location(of: placement.kind) {
            moveBlock(from: existing, to: slot)
            return
        }
        guard isValid(slot) else { return }
        let index = min(max(0, slot.index), tabs[slot.tab].columns[slot.column].blocks.count)
        tabs[slot.tab].columns[slot.column].blocks.insert(placement, at: index)
    }

    /// Puts a block of a kind the layout does not place yet at the end of a tab's first column.
    public mutating func addBlock(_ placement: BlockPlacement, toTab tab: Int) {
        if let existing = location(of: placement.kind) {
            moveBlock(from: existing, toTab: tab)
            return
        }
        guard tabs.indices.contains(tab) else { return }
        append(placement, toTab: tab)
    }

    private mutating func append(_ placement: BlockPlacement, toTab tab: Int) {
        if tabs[tab].columns.isEmpty {
            tabs[tab].columns.append(LayoutColumn(width: 1, blocks: []))
        }
        tabs[tab].columns[0].blocks.append(placement)
    }

    /// Takes a block off the page. Its kind is then offered in the tray.
    public mutating func removeBlock(at location: BlockLocation) {
        guard placement(at: location) != nil else { return }
        tabs[location.tab].columns[location.column].blocks.remove(at: location.index)
    }

    public mutating func setSize(_ size: BlockSize, at location: BlockLocation) {
        guard placement(at: location) != nil else { return }
        tabs[location.tab].columns[location.column].blocks[location.index].size = size
    }

    // MARK: Tabs

    /// Adds a tab at the end, with one empty column, named "Tab 2", "Tab 3" and so on, a name no
    /// tab has. Returns its index.
    @discardableResult
    public mutating func addTab(named name: String? = nil) -> Int {
        let taken = Set(tabs.map { $0.name.localizedLowercase })
        var chosen = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if chosen.isEmpty {
            var number = tabs.count + 1
            while taken.contains("tab \(number)") { number += 1 }
            chosen = "Tab \(number)"
        }
        tabs.append(LayoutTab(name: chosen, columns: [LayoutColumn(width: 1, blocks: [])]))
        return tabs.count - 1
    }

    /// Renames a tab. An empty name changes nothing, since a tab needs one.
    public mutating func renameTab(_ tab: Int, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tabs.indices.contains(tab), !trimmed.isEmpty else { return }
        tabs[tab].name = trimmed
    }

    /// Moves a tab so it ends up at `destination` in the new order.
    public mutating func moveTab(from source: Int, to destination: Int) {
        guard tabs.indices.contains(source) else { return }
        let target = min(max(0, destination), tabs.count - 1)
        guard target != source else { return }
        let tab = tabs.remove(at: source)
        tabs.insert(tab, at: target)
    }

    /// Removes a tab, and with it its blocks, which go back to the tray. The last tab cannot be
    /// removed, since a layout needs one.
    public mutating func removeTab(_ tab: Int) {
        guard tabs.count > 1, tabs.indices.contains(tab) else { return }
        tabs.remove(at: tab)
    }

    // MARK: Columns

    /// Adds an empty column at the trailing side of a tab, as wide as the narrowest column, so
    /// the others keep their proportions.
    public mutating func addColumn(toTab tab: Int) {
        guard tabs.indices.contains(tab) else { return }
        let width = tabs[tab].columns.map(\.width).min() ?? 1
        tabs[tab].columns.append(LayoutColumn(width: width, blocks: []))
    }

    /// Removes a column, and with it its blocks, which go back to the tray. A tab keeps at
    /// least one column.
    public mutating func removeColumn(_ column: Int, inTab tab: Int) {
        guard tabs.indices.contains(tab), tabs[tab].columns.count > 1,
              tabs[tab].columns.indices.contains(column) else { return }
        tabs[tab].columns.remove(at: column)
    }

    /// The narrowest share a column may take of the two either side of an edge being dragged.
    public static let minimumColumnShare = 0.15

    /// Drags the edge after `edge` in a tab: the two columns either side of it split their
    /// combined width so the leading one has `leadingShare` of it, held between 15 and 85 per
    /// cent. Other columns keep their widths. Widths are kept to two decimal places, so the
    /// file stays readable.
    public mutating func resizeColumns(inTab tab: Int, edge: Int, leadingShare: Double) {
        guard tabs.indices.contains(tab), edge >= 0, edge + 1 < tabs[tab].columns.count, leadingShare.isFinite else { return }
        let total = tabs[tab].columns[edge].width + tabs[tab].columns[edge + 1].width
        let share = min(max(leadingShare, Self.minimumColumnShare), 1 - Self.minimumColumnShare)
        let leading = (total * share * 100).rounded() / 100
        let trailing = ((total - leading) * 100).rounded() / 100
        guard leading > 0, trailing > 0 else { return }
        tabs[tab].columns[edge].width = leading
        tabs[tab].columns[edge + 1].width = trailing
    }

    // MARK: Ids

    /// An id made from a name, such as `review-first` from "Review first", that none of
    /// `taken` has.
    public static func id(forName name: String, taken: some Collection<String>) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var slug = ""
        for character in folded {
            if character.isASCII, character.isLetter || character.isNumber {
                slug.append(character)
            } else if !slug.isEmpty, slug.last != "-" {
                slug.append("-")
            }
        }
        while slug.hasSuffix("-") { slug.removeLast() }
        if slug.isEmpty { slug = "layout" }
        if slug.count > 48 {
            slug = String(slug.prefix(48))
            while slug.hasSuffix("-") { slug.removeLast() }
        }
        let used = Set(taken)
        guard used.contains(slug) else { return slug }
        var number = 2
        while used.contains("\(slug)-\(number)") { number += 1 }
        return "\(slug)-\(number)"
    }
}

// MARK: - The edit

/// What is being dragged in Edit Layout.
public enum LayoutDragItem: Sendable, Hashable {
    /// A block on the page.
    case block(BlockLocation)
    /// One half of a header that is still fixed above the tabs.
    case fixedHeader(BlockKind)
    /// A kind from the tray, "Blocks not on this page".
    case tray(BlockKind)
    /// A tab's title.
    case tab(Int)
}

/// Where a drag in Edit Layout can end.
public enum LayoutDropTarget: Sendable, Hashable {
    /// A place in a column.
    case slot(BlockSlot)
    /// A tab's title: a block goes to that tab, and a tab takes its place.
    case tab(Int)
    /// The tray: a block dropped there leaves the page.
    case tray
}

/// A block Edit Layout's controls act on: one placed, or one half of a fixed header.
public enum LayoutBlockReference: Sendable, Hashable {
    case placed(BlockLocation)
    case fixedHeader(BlockKind)
}

/// One edit of a layout on the page, from Edit This Layout… or New Layout… until Save or Revert.
///
/// The file is untouched until Save, which writes `draft` as one version however many changes
/// it holds. Nothing here touches the disk.
public struct LayoutEditor: Sendable, Hashable {
    /// What the file on disk held when the edit began, or when it was last saved.
    public private(set) var base: PageLayout
    /// The layout as edited so far. The page in edit mode draws it.
    public var draft: PageLayout
    /// A layout from New Layout…, which has no file until Save.
    public private(set) var isNew: Bool
    /// What has happened to the layout's file on disk since the edit began.
    public private(set) var diskState: DiskState = .unchanged

    public enum DiskState: Sendable, Hashable {
        case unchanged
        /// Someone changed the file on disk. The edit is kept, and Save replaces the file.
        case changed
        /// Someone deleted the file. The edit is kept, and Save writes it again.
        case deleted
    }

    /// Edits a layout that has a file.
    public init(editing layout: PageLayout) {
        base = layout
        draft = layout
        isNew = false
    }

    /// New Layout…: a copy of `layout` with a new name, "Decision first copy", and an id made
    /// from that name. Nothing is written until Save, which makes the id again from whatever
    /// name the layout has then.
    public init(newFrom layout: PageLayout, takenIDs: some Collection<String>, takenNames: some Collection<String>) {
        let names = Set(takenNames.map(\.localizedLowercase))
        var name = "\(layout.name) copy"
        var number = 2
        while names.contains(name.localizedLowercase) {
            name = "\(layout.name) copy \(number)"
            number += 1
        }
        var copy = layout
        copy.name = name
        copy.id = PageLayout.id(forName: name, taken: takenIDs)
        base = copy
        draft = copy
        isNew = true
    }

    /// Whether Save would write anything: always for a new layout.
    public var hasUnsavedChanges: Bool { isNew || draft != base }

    /// The name as Save writes it.
    public var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A layout needs a name, so Save waits for one.
    public var canSave: Bool { !trimmedName.isEmpty }

    /// The tray: kinds the layout does not place.
    public var trayKinds: [BlockKind] { draft.kindsNotPlaced }

    /// Takes in the layout file as it now is on disk, or nil when it is gone. A new layout has
    /// no file yet, so it is not affected.
    public mutating func observe(onDisk layout: PageLayout?) {
        guard !isNew else { return }
        guard let layout else {
            diskState = .deleted
            return
        }
        diskState = layout == base ? .unchanged : .changed
    }

    // MARK: Changes

    /// Ends a drag. Says whether the layout changed.
    @discardableResult
    public mutating func drop(_ item: LayoutDragItem, on target: LayoutDropTarget) -> Bool {
        let before = draft
        switch (item, target) {
        case (.block(let location), .slot(let slot)):
            draft.moveBlock(from: location, to: slot)
        case (.block(let location), .tab(let tab)):
            draft.moveBlock(from: location, toTab: tab)
        case (.block(let location), .tray):
            draft.removeBlock(at: location)
        case (.fixedHeader(let kind), .slot(var slot)):
            guard draft.headerIsFixed else { break }
            let added = draft.placeHeaderBlocks()
            if slot.tab == 0 { slot.index += added.filter { $0 == slot.column }.count }
            if let location = draft.location(of: kind) { draft.moveBlock(from: location, to: slot) }
        case (.fixedHeader(let kind), .tab(let tab)):
            guard draft.headerIsFixed else { break }
            draft.placeHeaderBlocks()
            if let location = draft.location(of: kind) { draft.moveBlock(from: location, toTab: tab) }
        case (.fixedHeader(let kind), .tray):
            remove(.fixedHeader(kind))
        case (.tray(let kind), .slot(let slot)):
            draft.insertBlock(BlockPlacement(kind), at: slot)
        case (.tray(let kind), .tab(let tab)):
            draft.addBlock(BlockPlacement(kind), toTab: tab)
        case (.tab(let source), .tab(let destination)):
            draft.moveTab(from: source, to: destination)
        case (.tray, .tray), (.tab, .slot), (.tab, .tray):
            break
        }
        return draft != before
    }

    /// The remove button: the block goes back to the tray. Removing half of a fixed header
    /// places the other half where the header was.
    public mutating func remove(_ block: LayoutBlockReference) {
        switch block {
        case .placed(let location):
            draft.removeBlock(at: location)
        case .fixedHeader(let kind):
            guard draft.headerIsFixed else { return }
            draft.placeHeaderBlocks()
            if let location = draft.location(of: kind) { draft.removeBlock(at: location) }
        }
    }

    /// The size toggle. A fixed header is drawn large, so making half of it small places both
    /// halves where the header was first.
    public mutating func setSize(_ size: BlockSize, of block: LayoutBlockReference) {
        switch block {
        case .placed(let location):
            draft.setSize(size, at: location)
        case .fixedHeader(let kind):
            guard draft.headerIsFixed, size != .large else { return }
            draft.placeHeaderBlocks()
            if let location = draft.location(of: kind) { draft.setSize(size, at: location) }
        }
    }

    /// The size a block is drawn at.
    public func size(of block: LayoutBlockReference) -> BlockSize {
        switch block {
        case .placed(let location): draft.placement(at: location)?.size ?? .large
        case .fixedHeader: .large
        }
    }

    // MARK: Saving

    /// The layout Save writes: the name trimmed, and for a new layout an id made from it that
    /// none of `takenIDs` has.
    public func layoutToSave(takenIDs: some Collection<String>) -> PageLayout {
        var layout = draft
        layout.name = trimmedName
        if isNew {
            layout.id = PageLayout.id(forName: layout.name, taken: takenIDs)
        }
        return layout
    }

    /// The version's summary in History.
    public func versionSummary(saving layout: PageLayout) -> String {
        if isNew { return "Made the layout \(layout.name) on a pull request's page" }
        if layout.name != base.name {
            let rest = layout.tabs == base.tabs ? "" : " and changed it"
            return "Renamed the layout \(base.name) to \(layout.name)\(rest) on a pull request's page"
        }
        return "Changed the layout \(layout.name) on a pull request's page"
    }
}
