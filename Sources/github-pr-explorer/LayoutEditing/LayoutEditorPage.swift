import GitHubPRExplorerCore
import SwiftUI
import UniformTypeIdentifiers

/// Edit Layout, on the page (Figma row 17, "Edit Layout, on the page"): the pull request's page
/// as its own editor. Every block has a dashed outline in the accent color, a handle, a size
/// toggle and a remove button, and can be dragged to another place, column or tab. The tray at
/// the trailing side holds the blocks not on the page, and the bar at the bottom names the
/// layout and holds Revert and Save.
///
/// It draws `LayoutEditor.draft` and changes it only through the core library's operations, so
/// the file is untouched until Save.
struct LayoutEditorPage: View {
    @Bindable var model: AppModel
    let pullRequest: PullRequest

    static let trayWidth: CGFloat = 230

    var body: some View {
        if let session = model.layoutEditing {
            let draft = session.editor.draft
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        if draft.headerIsFixed {
                            FixedHeaderEditor(model: model, pullRequest: pullRequest)
                        }
                        EditableTabStrip(model: model, layout: draft)
                        Divider()
                        EditableBlockGrid(model: model, pullRequest: pullRequest, layout: draft, tabIndex: model.editingTabIndex)
                            .id("edit/\(model.editingTabIndex)")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Style.pageBackground)
                    Divider()
                    LayoutTray(model: model, kinds: session.editor.trayKinds, tabIndex: model.editingTabIndex)
                        .frame(width: Self.trayWidth)
                }
                LayoutEditBar(model: model)
            }
        }
    }
}

// MARK: - Dragging

/// A drag's payload. The item itself is kept in the model when the drag starts, so this only
/// marks the drag as Edit Layout's.
enum LayoutDragPayload {
    static let text = "github-pr-explorer.layout-edit"

    @MainActor
    static func provider(_ item: LayoutDragItem, model: AppModel) -> NSItemProvider {
        model.layoutEditing?.drag = item
        model.layoutEditing?.dropTarget = nil
        return NSItemProvider(object: text as NSString)
    }
}

/// A place a drag in Edit Layout can end. `target` says where, from where the pointer is in
/// the view.
struct LayoutDropDelegate: DropDelegate {
    let model: AppModel
    /// Names the view, so leaving it clears only its own mark.
    let owner: String
    let target: (CGPoint) -> LayoutDropTarget?

    func validateDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated { model.layoutEditing?.drag != nil }
    }

    func dropEntered(info: DropInfo) { mark(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        mark(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated { model.setLayoutDropTarget(nil, owner: owner) }
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            guard let target = target(info.location) else { return false }
            withAnimation(.snappy(duration: 0.2)) { model.dropLayoutItem(on: target) }
            return true
        }
    }

    private func mark(_ info: DropInfo) {
        MainActor.assumeIsolated {
            guard model.layoutEditing?.drag != nil else { return }
            model.setLayoutDropTarget(target(info.location), owner: owner)
        }
    }
}

extension View {
    /// Makes the view a place Edit Layout's drags can end.
    func layoutDrop(model: AppModel, owner: String, target: @escaping (CGPoint) -> LayoutDropTarget?) -> some View {
        onDrop(of: [UTType.plainText, UTType.utf8PlainText, UTType.text],
               delegate: LayoutDropDelegate(model: model, owner: owner, target: target))
    }
}

// MARK: - A block in edit mode

/// A block's frame in edit mode: a dashed outline in the accent color, and a row with the drag
/// handle, the title, the size toggle and the remove button. The block's content is drawn as
/// the page draws it, and takes no clicks.
struct EditableBlockFrame<Content: View>: View {
    @Bindable var model: AppModel
    let reference: LayoutBlockReference
    let kind: BlockKind
    var count: Int?
    /// Draws the line that shows a drag would land just before or just after this block.
    var insertsBefore = false
    var insertsAfter = false
    var menu: AnyView?
    @ViewBuilder let content: Content

    private var dragItem: LayoutDragItem {
        switch reference {
        case .placed(let location): .block(location)
        case .fixedHeader(let kind): .fixedHeader(kind)
        }
    }

    var body: some View {
        let size = model.layoutEditing?.editor.size(of: reference) ?? .large
        let lifted = model.layoutEditing?.drag == dragItem && model.layoutEditing?.dropTarget != nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 14)
                    .help("Drag to move this block")
                    .accessibilityHidden(true)
                Text(kind.title)
                    .font(Style.blockTitle)
                    .lineLimit(1)
                    .fixedSize()
                if let count {
                    Text("· \(count)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                BlockSizeToggle(size: size) { new in
                    withAnimation(.snappy(duration: 0.2)) { model.editLayout { $0.setSize(new, of: reference) } }
                }
                Button {
                    withAnimation(.snappy(duration: 0.2)) { model.editLayout { $0.remove(reference) } }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help("Take \(kind.title) off the page. It goes to the tray.")
                .accessibilityLabel("Remove \(kind.title)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            Divider()
            content
                .font(Style.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(RoundedRectangle(cornerRadius: Style.cornerRadius).fill(Style.surface))
        .overlay(
            RoundedRectangle(cornerRadius: Style.cornerRadius)
                .strokeBorder(Color.accentColor.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
        )
        .opacity(lifted ? 0.35 : 1)
        .overlay(alignment: .top) { if insertsBefore { InsertionLine().offset(y: -Style.blockSpacing / 2 - 1.5) } }
        .overlay(alignment: .bottom) { if insertsAfter { InsertionLine().offset(y: Style.blockSpacing / 2 + 1.5) } }
        .contentShape(Rectangle())
        .onDrag { LayoutDragPayload.provider(dragItem, model: model) }
        .contextMenu { if let menu { menu } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(kind.title), \(size == .large ? "large" : "small")")
    }
}

/// The line that shows where a dragged block would land.
struct InsertionLine: View {
    var body: some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(height: 3)
            .padding(.horizontal, 2)
            .allowsHitTesting(false)
    }
}

/// "S | L": the block's size, small or large.
struct BlockSizeToggle: View {
    let size: BlockSize
    let change: (BlockSize) -> Void

    var body: some View {
        HStack(spacing: 3) {
            option(.small, "S", "Small: a line or two")
            Text(verbatim: "|").foregroundStyle(.tertiary)
            option(.large, "L", "Large: the block's full content")
        }
        .font(.system(size: 11, weight: .medium))
    }

    private func option(_ value: BlockSize, _ letter: String, _ help: String) -> some View {
        Button { change(value) } label: {
            Text(verbatim: letter)
                .fontWeight(size == value ? .bold : .regular)
                .foregroundStyle(size == value ? Color.accentColor : Color.secondary)
                .frame(width: 14, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(value == .small ? "Small" : "Large")
        .accessibilityAddTraits(size == value ? .isSelected : [])
    }
}

// MARK: - The fixed header

/// The header while the layout places neither of its blocks: where it always is, above the
/// tabs, drawn as its two halves. Moving, resizing or removing either half places both as
/// blocks, where the header was.
struct FixedHeaderEditor: View {
    @Bindable var model: AppModel
    let pullRequest: PullRequest

    var body: some View {
        let context = BlockContext(viewer: model.index.viewer, now: model.now)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: Style.blockSpacing) {
                EditableBlockFrame(model: model, reference: .fixedHeader(.titleAndStatus), kind: .titleAndStatus) {
                    TitleAndStatusBlock(pullRequest: pullRequest, size: .large, context: context)
                }
                .layoutPriority(1)
                EditableBlockFrame(model: model, reference: .fixedHeader(.actions), kind: .actions) {
                    ActionsBlock(pullRequest: pullRequest, size: .large)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            Text("The header stays above the tabs until one of its two blocks is moved, resized or removed. Then both become blocks like any other.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Style.blockSpacing)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(Style.surface)
    }
}

// MARK: - Tabs

/// The tab strip in edit mode. Each tab can be chosen, dragged onto another to take its place,
/// renamed (double-click, or its menu) and removed, and a block dropped on a tab's title moves
/// to that tab. With one tab there is no strip, only a quiet "+ Tab".
struct EditableTabStrip: View {
    @Bindable var model: AppModel
    let layout: PageLayout
    @State private var renaming: Int?
    @State private var newName = ""

    var body: some View {
        let selected = model.editingTabIndex
        let target = model.layoutEditing?.dropTarget
        HStack(spacing: 18) {
            if layout.tabs.count > 1 {
                ForEach(Array(layout.tabs.enumerated()), id: \.offset) { index, tab in
                    tabButton(index: index, name: tab.name, selected: index == selected, targeted: target == .tab(index))
                }
            }
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    var added = 0
                    model.editLayout { added = $0.draft.addTab() }
                    model.selectedTab = added
                }
            } label: {
                Label("Tab", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .foregroundStyle(layout.tabs.count > 1 ? Color.accentColor : Color.secondary)
            .help("Add a tab")
            Spacer()
            Button {
                withAnimation(.snappy(duration: 0.2)) { model.editLayout { $0.draft.addColumn(toTab: selected) } }
            } label: {
                Label("Column", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Add a column at the trailing side of this tab")
        }
        .font(.system(size: 13))
        .padding(.horizontal, 20)
        .padding(.top, layout.tabs.count > 1 ? 6 : 8)
        .padding(.bottom, layout.tabs.count > 1 ? 0 : 8)
        .background(Style.surface)
        .alert("Rename Tab", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let renaming { model.editLayout { $0.draft.renameTab(renaming, to: newName) } }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func tabButton(index: Int, name: String, selected: Bool, targeted: Bool) -> some View {
        Button { model.selectedTab = index } label: {
            VStack(spacing: 6) {
                Text(name)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? .primary : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(Color.accentColor.opacity(targeted ? 1 : 0.6),
                                      style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: targeted ? [] : [4, 3])))
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(targeted ? 0.15 : 0)))
                Rectangle()
                    .fill(selected ? Color.accentColor : .clear)
                    .frame(height: 2)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { rename(index, name) })
        .onDrag { LayoutDragPayload.provider(.tab(index), model: model) }
        .layoutDrop(model: model, owner: "tab-\(index)") { _ in .tab(index) }
        .contextMenu {
            Button("Rename Tab\u{2026}") { rename(index, name) }
            Button("Move Left") { model.editLayout { $0.draft.moveTab(from: index, to: index - 1) }; model.selectedTab = max(0, index - 1) }
                .disabled(index == 0)
            Button("Move Right") { model.editLayout { $0.draft.moveTab(from: index, to: index + 1) }; model.selectedTab = index + 1 }
                .disabled(index == layout.tabs.count - 1)
            Divider()
            Button("Remove Tab") { withAnimation(.snappy(duration: 0.2)) { model.editLayout { $0.draft.removeTab(index) } } }
                .disabled(layout.tabs.count <= 1)
        }
        .help("Drag a block here to move it to \u{201C}\(name)\u{201D}. Drag the tab to reorder. Double-click to rename.")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func rename(_ index: Int, _ name: String) {
        newName = name
        renaming = index
    }
}

// MARK: - The grid

/// The tab's columns in edit mode, at their widths, with an edge between each two that can be
/// dragged to change how they share the width. Each column takes drops along its whole height.
struct EditableBlockGrid: View {
    @Bindable var model: AppModel
    let pullRequest: PullRequest
    let layout: PageLayout
    let tabIndex: Int

    @State private var shareAtStart: Double?

    var body: some View {
        let tab = layout.tabs.indices.contains(tabIndex) ? layout.tabs[tabIndex] : LayoutTab(name: "", columns: [])
        let spacing = Style.blockSpacing
        GeometryReader { proxy in
            ScrollView(.vertical) {
                let width = tab.columns.count == 1 ? min(proxy.size.width, BlockGrid.singleColumnMaxWidth) : proxy.size.width
                let available = max(0, width - spacing * CGFloat(tab.columns.count + 1))
                let total = tab.columns.reduce(0) { $0 + $1.width }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(tab.columns.enumerated()), id: \.offset) { columnIndex, column in
                        if columnIndex > 0 {
                            ColumnEdge(model: model, tabIndex: tabIndex, edge: columnIndex - 1, tab: tab, available: available)
                        }
                        EditableColumn(model: model, pullRequest: pullRequest, layout: layout, tabIndex: tabIndex,
                                       columnIndex: columnIndex, column: column, canRemove: tab.columns.count > 1)
                            .frame(width: total > 0 ? available * column.width / total : 0)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .padding(spacing)
                .frame(minHeight: proxy.size.height, alignment: .top)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// One column in edit mode: its blocks, then the rest of its height, which takes a drop at its
/// end. An empty column says so, and can be removed when the tab has another.
struct EditableColumn: View {
    @Bindable var model: AppModel
    let pullRequest: PullRequest
    let layout: PageLayout
    let tabIndex: Int
    let columnIndex: Int
    let column: LayoutColumn
    let canRemove: Bool

    var body: some View {
        let target = model.layoutEditing?.dropTarget
        let context = BlockContext(viewer: model.index.viewer, now: model.now)
        let endSlot = LayoutDropTarget.slot(BlockSlot(tab: tabIndex, column: columnIndex, index: column.blocks.count))
        VStack(spacing: Style.blockSpacing) {
            ForEach(Array(column.blocks.enumerated()), id: \.offset) { index, placement in
                let location = BlockLocation(tab: tabIndex, column: columnIndex, index: index)
                EditableBlockFrame(
                    model: model, reference: .placed(location), kind: placement.kind,
                    count: placement.kind.count(for: pullRequest),
                    insertsBefore: target == .slot(BlockSlot(tab: tabIndex, column: columnIndex, index: index)),
                    insertsAfter: index == column.blocks.count - 1 && target == endSlot,
                    menu: AnyView(BlockMenu(model: model, layout: layout, location: location, columnCount: column.blocks.count))
                ) {
                    BlockContent(placement: placement, pullRequest: pullRequest, context: context)
                }
                .modifier(HalvesDrop(model: model, owner: "block-\(tabIndex)-\(columnIndex)-\(index)",
                                     before: BlockSlot(tab: tabIndex, column: columnIndex, index: index),
                                     after: BlockSlot(tab: tabIndex, column: columnIndex, index: index + 1)))
            }
            if column.blocks.isEmpty {
                VStack(spacing: 8) {
                    Text("Drop a block here")
                        .foregroundStyle(target == endSlot ? Color.accentColor : .secondary)
                    if canRemove {
                        Button("Remove Column") {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.editLayout { $0.draft.removeColumn(columnIndex, inTab: tabIndex) }
                            }
                        }
                        .controlSize(.small)
                    }
                }
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, minHeight: 120)
                .background(RoundedRectangle(cornerRadius: Style.cornerRadius)
                    .fill(Color.accentColor.opacity(target == endSlot ? 0.1 : 0.03)))
                .overlay(RoundedRectangle(cornerRadius: Style.cornerRadius)
                    .strokeBorder(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 3])))
                .layoutDrop(model: model, owner: "empty-\(tabIndex)-\(columnIndex)") { _ in endSlot }
            }
            // The rest of the column's height takes a drop at its end.
            Color.clear
                .contentShape(Rectangle())
                .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
                .layoutDrop(model: model, owner: "end-\(tabIndex)-\(columnIndex)") { _ in endSlot }
        }
    }
}

/// A block's drop: its upper half puts the dragged block before it, its lower half after.
struct HalvesDrop: ViewModifier {
    let model: AppModel
    let owner: String
    let before: BlockSlot
    let after: BlockSlot
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            .layoutDrop(model: model, owner: owner) { [height] point in
                .slot(point.y < height / 2 ? before : after)
            }
    }
}

/// A block's right-click menu in edit mode, which does what a drag does, for whoever would
/// rather not drag.
struct BlockMenu: View {
    @Bindable var model: AppModel
    let layout: PageLayout
    let location: BlockLocation
    let columnCount: Int

    var body: some View {
        let tab = layout.tabs[location.tab]
        let size = layout.placement(at: location)?.size ?? .large
        Button("Move Up") { move(to: .slot(BlockSlot(tab: location.tab, column: location.column, index: location.index - 1))) }
            .disabled(location.index == 0)
        Button("Move Down") { move(to: .slot(BlockSlot(tab: location.tab, column: location.column, index: location.index + 2))) }
            .disabled(location.index >= columnCount - 1)
        Button("Move to the Column on the Left") {
            let count = tab.columns[location.column - 1].blocks.count
            move(to: .slot(BlockSlot(tab: location.tab, column: location.column - 1, index: count)))
        }
        .disabled(location.column == 0)
        Button("Move to the Column on the Right") {
            let count = tab.columns[location.column + 1].blocks.count
            move(to: .slot(BlockSlot(tab: location.tab, column: location.column + 1, index: count)))
        }
        .disabled(location.column >= tab.columns.count - 1)
        if layout.tabs.count > 1 {
            Menu("Move to Tab") {
                ForEach(Array(layout.tabs.enumerated()), id: \.offset) { index, other in
                    Button(other.name) { move(to: .tab(index)) }
                        .disabled(index == location.tab)
                }
            }
        }
        Divider()
        Button(size == .large ? "Make Small" : "Make Large") {
            model.editLayout { $0.setSize(size == .large ? .small : .large, of: .placed(location)) }
        }
        Button("Remove from the Page") { model.editLayout { $0.remove(.placed(location)) } }
    }

    private func move(to target: LayoutDropTarget) {
        model.layoutEditing?.drag = .block(location)
        withAnimation(.snappy(duration: 0.2)) { model.dropLayoutItem(on: target) }
    }
}

/// The edge between two columns: drag it to change how they share their width.
struct ColumnEdge: View {
    @Bindable var model: AppModel
    let tabIndex: Int
    let edge: Int
    let tab: LayoutTab
    let available: CGFloat
    @State private var startWidth: CGFloat?
    @State private var hovering = false

    var body: some View {
        let total = tab.columns.reduce(0) { $0 + $1.width }
        let leading = tab.columns[edge].width, trailing = tab.columns[edge + 1].width
        let pairWidth = total > 0 ? available * (leading + trailing) / total : 0
        let leadingWidth = total > 0 ? available * leading / total : 0
        ZStack {
            Color.clear
            Capsule()
                .fill(Color.accentColor.opacity(hovering || startWidth != nil ? 0.9 : 0.3))
                .frame(width: hovering || startWidth != nil ? 4 : 2)
                .padding(.vertical, 4)
        }
        .frame(width: Style.blockSpacing)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .pointerStyle(.columnResize)
        .onHover { hovering = $0 }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let start = startWidth ?? leadingWidth
                    startWidth = start
                    guard pairWidth > 0 else { return }
                    let share = Double((start + drag.translation.width) / pairWidth)
                    model.editLayout { $0.draft.resizeColumns(inTab: tabIndex, edge: edge, leadingShare: share) }
                }
                .onEnded { _ in startWidth = nil }
        )
        .help("Drag to change how the two columns share the width")
        .accessibilityElement()
        .accessibilityLabel("Column edge")
        .accessibilityValue("\(Int((leading / max(0.0001, leading + trailing) * 100).rounded())) percent to the left")
        .accessibilityAdjustableAction { direction in
            let share = leading / max(0.0001, leading + trailing)
            let step = direction == .increment ? 0.05 : -0.05
            model.editLayout { $0.draft.resizeColumns(inTab: tabIndex, edge: edge, leadingShare: share + step) }
        }
    }
}

// MARK: - The tray

/// "Blocks not on this page": every kind the layout does not place, to drag onto the page or
/// add to the tab shown with its + button. A block dropped here leaves the page.
struct LayoutTray: View {
    @Bindable var model: AppModel
    let kinds: [BlockKind]
    let tabIndex: Int

    var body: some View {
        let targeted = model.layoutEditing?.dropTarget == .tray
        VStack(alignment: .leading, spacing: 6) {
            Text("Blocks not on this page")
                .font(.system(size: 13, weight: .semibold))
            Text(targeted ? "Drop here to take it off the page." : "Drag one onto the page.")
                .font(.system(size: 11))
                .foregroundStyle(targeted ? Color.accentColor : .secondary)
                .padding(.bottom, 6)
            if kinds.isEmpty {
                Text("Every block is on the page.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            ForEach(kinds, id: \.self) { kind in
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(kind.title)
                        .font(.system(size: 12))
                    Spacer(minLength: 4)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.layoutEditing?.drag = .tray(kind)
                            model.dropLayoutItem(on: .tab(tabIndex))
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .help("Add \(kind.title) to the end of this tab's first column")
                    .accessibilityLabel("Add \(kind.title)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Style.surface))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Style.hairline))
                .contentShape(Rectangle())
                .onDrag { LayoutDragPayload.provider(.tray(kind), model: model) }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(targeted ? Color.accentColor.opacity(0.08) : Color.clear)
        .background(Style.pageBackground)
        .contentShape(Rectangle())
        .layoutDrop(model: model, owner: "tray") { _ in .tray }
    }
}

// MARK: - The bar

/// The bar across the bottom of the page while editing: "Editing layout", the layout's name,
/// a note when there are unsaved changes or the file changed on disk, then Revert and Save.
/// Escape asks before discarding unsaved changes.
struct LayoutEditBar: View {
    @Bindable var model: AppModel

    var body: some View {
        let session = model.layoutEditing
        let editor = session?.editor
        HStack(spacing: 12) {
            Text(editor?.isNew == true ? "New layout" : "Editing layout")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            TextField("Layout name", text: Binding(
                get: { model.layoutEditing?.editor.draft.name ?? "" },
                set: { name in model.editLayout { $0.draft.name = name } }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
                .accessibilityLabel("Layout name")
            notes(session)
            Spacer(minLength: 8)
            Button("Revert") { withAnimation(.snappy(duration: 0.2)) { model.revertLayoutEdit() } }
                .help("Discard the changes and leave Edit Layout. The file was not touched.")
            Button("Save") { withAnimation(.snappy(duration: 0.2)) { _ = model.saveLayoutEdit() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(editor?.canSave != true)
                .help(editor?.canSave == true ? "Write the layout as one version in History (Command-S)" : "A layout needs a name")
        }
        .controlSize(.regular)
        .font(.system(size: 12))
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.08))
        .background(Style.surface)
        .overlay(alignment: .top) { Divider() }
        .background {
            Button("Leave Edit Layout") { model.requestLeavingLayoutEdit() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .confirmationDialog("Discard the changes to this layout?",
                            isPresented: Binding(get: { model.layoutEditing?.confirmingDiscard == true },
                                                 set: { if !$0 { model.layoutEditing?.confirmingDiscard = false } })) {
            Button("Discard Changes", role: .destructive) { model.revertLayoutEdit() }
            Button("Keep Editing", role: .cancel) { model.layoutEditing?.confirmingDiscard = false }
        } message: {
            Text("The layout's file has not been changed. Save writes the changes, and Discard leaves it as it is.")
        }
    }

    @ViewBuilder private func notes(_ session: LayoutEditingSession?) -> some View {
        if let session {
            if session.saveFailed {
                Label("Could not save. Settings, Debugging says why.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else {
                switch session.editor.diskState {
                case .changed:
                    Label("The file changed on disk. Save replaces it, and Revert shows the new version.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                case .deleted:
                    Label("The file was deleted on disk. Save writes it again.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                case .unchanged:
                    if session.editor.isNew {
                        Text("Not saved yet").foregroundStyle(.secondary)
                    } else if session.editor.hasUnsavedChanges {
                        Text("Edited").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Ways in

/// "Edit This Layout…" and "New Layout…", in the layout menu under the cog and in the View
/// menu, where Edit This Layout has Option-Command-L. Both need a pull request's page.
struct LayoutEditMenuItems: View {
    @Bindable var model: AppModel
    var withShortcut = false

    var body: some View {
        Button("Edit This Layout\u{2026}") { model.beginEditingLayout() }
            .keyboardShortcut(withShortcut ? KeyboardShortcut("l", modifiers: [.option, .command]) : nil)
            .disabled(!model.canStartLayoutEdit)
        Button("New Layout\u{2026}") { model.beginNewLayout() }
            .disabled(!model.canStartLayoutEdit)
    }
}

/// The pull request list while a layout is edited: dimmed, and taking no clicks.
struct DimmedWhileEditingLayout: ViewModifier {
    let isEditing: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isEditing ? 0.45 : 1)
            .allowsHitTesting(!isEditing)
            .disabled(isEditing)
            .accessibilityHidden(isEditing)
    }
}

extension EnvironmentValues {
    /// Starts Edit Layout in the main window on the layout with this id. Set by the app on the
    /// Settings section, for Settings, Layouts' Edit on a Pull Request…. Nil in renders.
    @Entry var editLayoutOnPage: ((String) -> Void)?
}
