import AppKit
import PRInspectorCore
import SwiftUI

// The view editor, after Figma row E.8: one large popover that holds everything a list is. Its
// name and description, its filter's sets of conditions with a live count, its sort levels, its
// grouping and the columns its table shows, then a footer with Delete List…, Revert, Save as
// New List… and Save. On Pull Requests it has no List section and no Delete, and its footer
// reads Clear and Save List….
//
// The shape is the app's own; everything in it is a system control used as a Mac app uses it.
// Every change shows in the list behind it at once, as a trial (`ListFilterState`): the header
// says Edited or Filtered, and nothing is written until Save. There is no Apply and no Cancel.
// Closing the popover keeps the trial as it is.

/// How the view editor is laid out.
enum ViewEditorMetrics {
    static let width: CGFloat = 560
    /// The labels at the left of the Sort and Group rows: "First by", "Then by", "By".
    static let labelWidth: CGFloat = 58
    /// The pop-up buttons for a sort key and for what to group by, which fill this width.
    static let sortKeyWidth: CGFloat = 170
    /// The direction pop-up buttons, as wide as the longest direction title any key has, so
    /// every sort row's buttons are one width and its remove button sits in one column.
    @MainActor static let directionWidth: CGFloat = ViewEditorPopUpButton<ListSortDirection>
        .width(fitting: ListSortKey.allCases.flatMap { key in
            ListSortDirection.allCases.map(key.directionTitle)
        })
    static let horizontalPadding: CGFloat = 16
    /// What is left of the screen's height for the sections, so the popover with its arrow and
    /// footer stays on screen under the list's header.
    static let screenAllowance: CGFloat = 230
    /// In a render, which has no screen of its own, the sections are given this height.
    static let renderMaximumHeight: CGFloat = 820
}

/// The button in the list's header that opens the view editor: a sliders symbol and a small
/// chevron, the system's own push button.
struct ViewEditorButton: View {
    @Bindable var model: AppModel

    private var isPullRequests: Bool { model.selectedFilter.isPullRequests }

    var body: some View {
        Button {
            model.showsViewEditor.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "slider.horizontal.3")
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .font(.system(size: 8, weight: .semibold))
            }
        }
        .controlSize(.small)
        .help(isPullRequests ? "Filter, sort and group the pull requests, and choose the columns"
                             : "Edit this list: its name, description, filter, sort, grouping and columns")
        .accessibilityLabel(isPullRequests ? "Filter, Sort and Group" : "Edit List")
        .popover(isPresented: $model.showsViewEditor, arrowEdge: .bottom) {
            ViewEditor(model: model)
        }
    }
}

/// The view editor's content. `draft` and `confirmingDelete` are for renders, which draw it in
/// a given state.
struct ViewEditor: View {
    @Bindable var model: AppModel
    /// The filter's sets as they are edited, with a line that has no value yet. What it makes
    /// is tried on the list as soon as it changes.
    @State private var draft: FilterDraft
    @State private var confirmingDelete: Bool
    @Environment(\.isRenderingPreview) private var isRenderingPreview

    init(model: AppModel, draft: FilterDraft? = nil, confirmingDelete: Bool = false) {
        self.model = model
        _draft = State(initialValue: draft ?? FilterDraft(model.currentFilter))
        _confirmingDelete = State(initialValue: confirmingDelete)
    }

    private var isPullRequests: Bool { model.selectedFilter.isPullRequests }

    /// The sections' greatest height: what the screen leaves, so the footer always shows.
    private var maximumHeight: CGFloat {
        if isRenderingPreview { return ViewEditorMetrics.renderMaximumHeight }
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(240, screen - ViewEditorMetrics.screenAllowance)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if !isPullRequests {
                        ViewEditorListSection(model: model)
                        Divider()
                    }
                    ViewEditorFilterSection(draft: $draft, model: model)
                    Divider()
                    ViewEditorSortSection(model: model)
                    Divider()
                    ViewEditorGroupSection(model: model)
                    Divider()
                    ViewEditorColumnsSection(model: model)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: maximumHeight)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            ViewEditorFooter(model: model, confirmingDelete: $confirmingDelete)
        }
        .frame(width: ViewEditorMetrics.width)
        // A change to the filter is tried on the list at once.
        .onChange(of: draft) { _, new in model.applyFilter(new.filter) }
        // Revert, Clear, Save List… or a change on disk: the sets follow the list. A line with
        // no value yet stays, as it changes nothing.
        .onChange(of: model.currentFilter) { _, shown in
            if !draft.filter.isEquivalent(to: shown) { draft = FilterDraft(shown) }
        }
        // Closing keeps what was typed as a trial, and saves nothing.
        .onDisappear { model.commitTypedText() }
    }
}

// MARK: - Sections

/// A section's heading: a small word in capitals, as the drawing has it.
struct ViewEditorSectionHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 10)
            trailing
        }
    }
}

extension ViewEditorSectionHeading where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// A section's padding.
private struct ViewEditorSectionPadding: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, ViewEditorMetrics.horizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// List: the name, in larger type, and a line of description. Only on a saved list.
///
/// The fields hold what is typed. It goes to the list a moment after typing pauses
/// (`AppModel.typeListName`), so the list and its counts are not worked out again on every
/// key. Revert, Save and a change on disk put the fields back to what the list now has.
struct ViewEditorListSection: View {
    let model: AppModel
    @State private var name: String
    @State private var description: String

    init(model: AppModel) {
        self.model = model
        _name = State(initialValue: model.lists.nameAsTyped)
        _description = State(initialValue: model.lists.descriptionAsTyped)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewEditorSectionHeading(title: "List")
            TextField("Name", text: $name, prompt: Text("Name"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 15, weight: .semibold))
                .controlSize(.large)
                .onSubmit { model.commitTypedText() }
            TextField("Description", text: $description,
                      prompt: Text("A line about this list, shown under its name"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.commitTypedText() }
        }
        .modifier(ViewEditorSectionPadding())
        .onChange(of: name) { _, typed in model.typeListName(typed) }
        .onChange(of: description) { _, typed in model.typeListDescription(typed) }
        .onChange(of: model.lists.nameAsTyped) { _, now in
            if !model.hasTypedTextWaiting, now != name { name = now }
        }
        .onChange(of: model.lists.descriptionAsTyped) { _, now in
            if !model.hasTypedTextWaiting, now != description { description = now }
        }
    }
}

/// Filter: the sets of conditions, with the live count and its breakdown by status at the
/// section's head, and "Add a Set" under the sets.
struct ViewEditorFilterSection: View {
    @Binding var draft: FilterDraft
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewEditorSectionHeading(title: "Filter") {
                FilterMatchSummary(evaluation: model.evaluate(draft.filter))
            }
            FilterSetsEditor(draft: $draft, model: model)
            if !draft.sets.isEmpty {
                Button {
                    withAnimation(.snappy(duration: 0.22)) { _ = draft.addSet() }
                } label: {
                    Label("Add a Set", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.accentColor)
                .help("Add another set of conditions. A pull request matches when any set does.")
                .fixedSize()
            }
        }
        .modifier(ViewEditorSectionPadding())
    }
}

/// Sort: one row per level, "First by" then "Then by", each with the key, a direction whose
/// titles fit the key, and a button that removes it. "Add a Sort Level" until every key is
/// used. With no levels the section says the list is in its default order.
struct ViewEditorSortSection: View {
    let model: AppModel

    private var arrangement: ListArrangement { model.lists.arrangement }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewEditorSectionHeading(title: "Sort")
            if arrangement.sortLevels.isEmpty {
                Text(ListArrangement.noSortLevelsWords)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(arrangement.sortLevels.enumerated()), id: \.offset) { position, level in
                row(position, level)
            }
            if let next = arrangement.nextSortKey {
                Button {
                    change { $0.sortLevels.append(ListSortLevel(next)) }
                } label: {
                    Label("Add a Sort Level", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.accentColor)
                .help("Sort the pull requests that tie on the levels above")
                .fixedSize()
            }
        }
        .modifier(ViewEditorSectionPadding())
    }

    private func row(_ position: Int, _ level: ListSortLevel) -> some View {
        HStack(spacing: 8) {
            Text(position == 0 ? "First by" : "Then by")
                .foregroundStyle(.secondary)
                .frame(width: ViewEditorMetrics.labelWidth, alignment: .leading)
            ViewEditorPopUpButton(
                position == 0 ? "First by" : "Then by",
                items: arrangement.sortKeys(forLevel: position).map { ($0, $0.title) },
                selection: Binding(
                    get: { level.by },
                    set: { key in change { $0.sortLevels[position].by = key } }))
            .frame(width: ViewEditorMetrics.sortKeyWidth)
            ViewEditorPopUpButton(
                "Direction",
                items: ListSortDirection.allCases.map { ($0, level.by.directionTitle($0)) },
                selection: Binding(
                    get: { level.direction },
                    set: { direction in change { $0.sortLevels[position].direction = direction } }))
            .frame(width: ViewEditorMetrics.directionWidth)
            Button {
                change { $0.sortLevels.remove(at: position) }
            } label: {
                Image(systemName: "minus")
            }
            .buttonStyle(.borderless)
            .help("Remove this sort level")
            .accessibilityLabel("Remove sort level")
            Spacer(minLength: 0)
        }
    }

    private func change(_ edit: (inout ListArrangement) -> Void) {
        var changed = arrangement
        edit(&changed)
        model.setArrangement(changed)
    }
}

/// Group: what to group by, and when grouped, the order of the groups (only the orders that
/// fit) and whether they start open.
struct ViewEditorGroupSection: View {
    let model: AppModel

    private var grouping: ListGrouping { model.lists.arrangement.grouping }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewEditorSectionHeading(title: "Group")
            HStack(spacing: 8) {
                Text("By")
                    .foregroundStyle(.secondary)
                    .frame(width: ViewEditorMetrics.labelWidth, alignment: .leading)
                ViewEditorPopUpButton(
                    "Group by",
                    items: ListGroupKey.allCases.map { ($0, $0.title) },
                    selection: Binding(
                        get: { grouping.by },
                        set: { key in change { $0.choose(key) } }))
                .frame(width: ViewEditorMetrics.sortKeyWidth)
                if grouping.isGrouped {
                    Text("ordered")
                        .foregroundStyle(.secondary)
                    Picker("Order of the groups", selection: Binding(
                        get: { grouping.order },
                        set: { order in change { $0.order = order } })) {
                        ForEach(grouping.by.orders) { order in
                            Text(order.editorTitle).tag(order)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                Spacer(minLength: 0)
            }
            if grouping.isGrouped {
                Toggle("Start with groups open", isOn: Binding(
                    get: { grouping.startsOpen },
                    set: { open in change { $0.startsOpen = open } }))
                    .toggleStyle(.checkbox)
                    .padding(.leading, ViewEditorMetrics.labelWidth + 8)
            }
        }
        .modifier(ViewEditorSectionPadding())
    }

    private func change(_ edit: (inout ListGrouping) -> Void) {
        var arrangement = model.lists.arrangement
        edit(&arrangement.grouping)
        model.setArrangement(arrangement)
    }
}

/// Columns: a checkbox for each column of the list's table, the same as the header's right-click
/// menu, read down the first column and then the second, in the table's order. The Pull Request
/// column is checked and turned off: it always shows. A column turned off is tried on the list
/// at once, as a sort is.
struct ViewEditorColumnsSection: View {
    let model: AppModel

    /// Rows of the grid, so the checkboxes read down and then across.
    static let gridColumns = 2

    private var items: [PullRequestTableColumn.MenuItem] {
        PullRequestTableColumn.menuItems(hidden: model.lists.arrangement.hiddenColumns)
    }

    var body: some View {
        let items = items
        let rows = Int((Double(items.count) / Double(Self.gridColumns)).rounded(.up))
        VStack(alignment: .leading, spacing: 8) {
            ViewEditorSectionHeading(title: "Columns")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Show")
                    .foregroundStyle(.secondary)
                    .frame(width: ViewEditorMetrics.labelWidth, alignment: .leading)
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    ForEach(0..<rows, id: \.self) { row in
                        GridRow {
                            ForEach(0..<Self.gridColumns, id: \.self) { column in
                                let position = column * rows + row
                                if items.indices.contains(position) {
                                    checkbox(items[position])
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .modifier(ViewEditorSectionPadding())
    }

    private func checkbox(_ item: PullRequestTableColumn.MenuItem) -> some View {
        Toggle(item.title, isOn: Binding(
            get: { item.isShown },
            set: { shown in model.setArrangement(model.lists.arrangement.showing(item.column, shown)) }))
            .toggleStyle(.checkbox)
            .disabled(!item.isEnabled)
            .help(item.help ?? "Show the \(item.title) column. A right-click on the list's header does the same.")
    }
}

// MARK: - A pop-up button that fills its width

/// The system pop-up button, filling the width it is given. SwiftUI's menu picker is never
/// wider than its longest item, so two pickers whose items differ, such as the directions
/// "Newest on Top" and "Most Urgent on Top", come out at different widths in the same column.
/// This is the same `NSPopUpButton` the picker draws, only sized by its frame.
struct ViewEditorPopUpButton<Value: Hashable>: NSViewRepresentable {
    let label: String
    let items: [(value: Value, title: String)]
    @Binding var selection: Value

    init(_ label: String, items: [(Value, String)], selection: Binding<Value>) {
        self.label = label
        self.items = items.map { (value: $0.0, title: $0.1) }
        self._selection = selection
    }

    /// The width a pop-up button needs to show the longest of `titles` without cutting it.
    @MainActor static func width(fitting titles: [String]) -> CGFloat {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.addItems(withTitles: titles)
        return ceil(button.intrinsicContentSize.width)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose(_:))
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        let titles = items.map(\.title)
        if button.itemTitles != titles {
            button.removeAllItems()
            button.addItems(withTitles: titles)
        }
        if let index = items.firstIndex(where: { $0.value == selection }) {
            button.selectItem(at: index)
        }
        button.setAccessibilityLabel(label)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView button: NSPopUpButton,
                      context: Context) -> CGSize? {
        let ideal = button.intrinsicContentSize
        return CGSize(width: proposal.width ?? ideal.width, height: ideal.height)
    }

    final class Coordinator: NSObject {
        var parent: ViewEditorPopUpButton

        init(_ parent: ViewEditorPopUpButton) { self.parent = parent }

        @MainActor @objc func choose(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.items.indices.contains(index) else { return }
            parent.selection = parent.items[index].value
        }
    }
}

// MARK: - The footer

/// The bar across the bottom: Delete List… at the left; Revert, Save as New List… and Save at
/// the right. On Pull Requests, Clear and Save List…. They are the header's buttons, enabled
/// alike (`ListFilterState.editorButtons`). Delete List… asks in place.
struct ViewEditorFooter: View {
    @Bindable var model: AppModel
    @Binding var confirmingDelete: Bool

    var body: some View {
        Group {
            if confirmingDelete {
                DeleteListConfirmation(name: model.selectedFilter.name) {
                    let id = model.selectedFilter.id
                    confirmingDelete = false
                    model.deleteFilter(id)
                } cancel: {
                    confirmingDelete = false
                }
            } else {
                let buttons = model.editorButtons
                HStack(spacing: 8) {
                    ForEach(buttons.leading) { button($0) }
                    Spacer(minLength: 12)
                    ForEach(buttons.trailing) { button($0) }
                }
            }
        }
        .padding(.horizontal, ViewEditorMetrics.horizontalPadding)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func button(_ button: ListHeaderButton) -> some View {
        switch button.kind {
        case .deleteList:
            Button(button.title, role: .destructive) { confirmingDelete = true }
                .buttonStyle(.borderless)
                .foregroundStyle(button.isEnabled ? Color.red : Color.secondary)
                .disabled(!button.isEnabled)
                .help(button.help)
        case .clear, .revert:
            Button(button.title) { model.revertTypedTextAndChange() }
                .disabled(!button.isEnabled)
                .help(button.help)
        case .save:
            Button(button.title) {
                model.commitTypedText()
                model.saveChangeToSelectedList()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(!button.isEnabled)
            .help(button.help)
        case .saveList, .saveAsNewList:
            Button(button.title) {
                model.commitTypedText()
                model.showsEditorNewListPopover = true
            }
            .disabled(!button.isEnabled)
            .help(button.help)
            .popover(isPresented: $model.showsEditorNewListPopover, arrowEdge: .bottom) {
                NewListPopover(model: model) { model.showsEditorNewListPopover = false }
            }
        }
    }
}

/// Asking before a list is deleted, in place of the footer's buttons, so the popover stays
/// where it is. It says plainly that History keeps it. Delete is not the default button, so
/// Return never deletes.
struct DeleteListConfirmation: View {
    let name: String
    let delete: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .foregroundStyle(.red)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Delete \u{201C}\(name)\u{201D}?")
                    .font(.system(size: 12, weight: .semibold))
                Text("History in Settings keeps it, and can bring it back.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Keep", action: cancel)
                .keyboardShortcut(.cancelAction)
            Button("Delete", role: .destructive, action: delete)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
    }
}

// MARK: - Naming a new list

/// The name of a new list, from Save List… in the header or in the view editor, and Save as
/// New List… in the view editor: a name, filled in and selected, then Cancel and Save. Return
/// saves and Escape cancels. The new list has what the list shows now, is added last to the
/// navigation list and chosen, and the list it came from is left as it is saved.
struct NewListPopover: View {
    let model: AppModel
    var close: () -> Void = {}
    @State private var name: String

    init(model: AppModel, close: @escaping () -> Void = {}) {
        self.model = model
        self.close = close
        _name = State(initialValue: model.suggestedNewListName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ListNameRow(name: $name, submit: save)
            HStack {
                Spacer()
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!ListFilterState.canSave(name: name))
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private func save() {
        guard ListFilterState.canSave(name: name), model.saveAsNewList(named: name) else { return }
        close()
    }
}

/// "Name" and its field, which takes the focus when it appears. A field that takes the focus
/// has all of its text selected, as a Mac field does, so typing replaces the name filled in.
struct ListNameRow: View {
    @Binding var name: String
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text("Name")
                .foregroundStyle(.secondary)
            TextField("Name", text: $name)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(submit)
        }
        .onAppear { focused = true }
    }
}
