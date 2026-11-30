import PRInspectorCore
import SwiftUI

/// The Filter popover, after Figma row 11: a filter made on the spot. It starts from what the
/// list shows now: its saved filter's conditions, or the filter already applied on it. Nothing
/// in the list changes until Apply. Cancel, Escape or a click outside discards the edits.
struct FilterPopover: View {
    let model: AppModel
    var close: () -> Void = {}
    @State private var draft: FilterDraft
    /// True while the footer asks for a name to save under.
    @State private var saving: Bool

    init(model: AppModel, draft: FilterDraft? = nil, saving: Bool = false, close: @escaping () -> Void = {}) {
        self.model = model
        self.close = close
        _draft = State(initialValue: draft ?? FilterDraft(model.currentFilter))
        _saving = State(initialValue: saving)
    }

    var body: some View {
        VStack(spacing: 0) {
            FilterPopoverHeader(summary: draft.filter.summary) {
                Text("Filter")
                    .font(.system(size: 15, weight: .semibold))
                if !model.selectedFilter.isEverything {
                    Text("from \(model.selectedFilter.name)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } trailing: {
                FilterLinkButton("Clear All") { withAnimation(.snappy(duration: 0.2)) { draft.removeAll() } }
                    .disabled(draft.sets.isEmpty)
            }
            Divider()
            FilterSetsEditor(draft: $draft, model: model)
            Divider()
            VStack(spacing: 12) {
                FilterMatchRow(evaluation: model.evaluate(draft.filter)) {
                    withAnimation(.snappy(duration: 0.22)) { _ = draft.addSet() }
                }
                if saving {
                    SaveFilterForm(model: model, filter: draft.filter) {
                        close()
                    } cancel: {
                        withAnimation(.snappy(duration: 0.2)) { saving = false }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    HStack {
                        FilterLinkButton(model.selectedFilter.isEverything ? "Save as List\u{2026}" : "Save as New List\u{2026}") {
                            withAnimation(.snappy(duration: 0.2)) { saving = true }
                        }
                        .disabled(!model.canChangeSavedFilters || draft.isEmpty)
                        .help(model.canChangeSavedFilters ? "Keep this filter as a new list in the navigation list"
                                                          : ListHeaderButton.cannotChangeListsHelp)
                        Spacer()
                        Button("Cancel", action: close)
                            .keyboardShortcut(.cancelAction)
                        Button("Apply") {
                            model.applyFilter(draft.filter)
                            close()
                        }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.regular)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: FilterPopoverMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Saving a filter as a new list: a name, filled in from the filter and selected. Used in the
/// Filter popover's footer. Writing an edited list's own filter is Save in the list's header.
struct SaveFilterForm: View {
    let model: AppModel
    let filter: PullRequestFilter
    let done: () -> Void
    let cancel: () -> Void
    var cancelTitle = "Back"
    @State private var name: String

    init(model: AppModel, filter: PullRequestFilter, name: String? = nil, cancelTitle: String = "Back",
         done: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.model = model
        self.cancelTitle = cancelTitle
        self.filter = filter
        self.done = done
        self.cancel = cancel
        _name = State(initialValue: name ?? model.suggestedListName(for: filter))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ListNameRow(name: $name, submit: save)
            HStack {
                Text("It becomes the last list in the navigation list.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                Spacer()
                Button(cancelTitle, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!ListFilterState.canSave(name: name))
            }
        }
    }

    private func save() {
        guard ListFilterState.canSave(name: name), model.saveNewFilter(filter, name: name) else { return }
        done()
    }
}

/// Save List…'s popover, from the header of a filtered Pull Requests: a name, filled in from the
/// filter and selected, then Cancel and Save. Return saves and Escape cancels. The new list is
/// added last to the navigation list and chosen, and Pull Requests is left with no filter.
struct SaveListPopover: View {
    let model: AppModel
    let filter: PullRequestFilter
    var close: () -> Void = {}
    @State private var name: String

    init(model: AppModel, filter: PullRequestFilter, close: @escaping () -> Void = {}) {
        self.model = model
        self.filter = filter
        self.close = close
        _name = State(initialValue: model.suggestedListName(for: filter))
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
        guard ListFilterState.canSave(name: name), model.saveNewFilter(filter, name: name) else { return }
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
