import PRInspectorCore
import SwiftUI

/// The Filter popover, after Figma row 11: a filter made on the spot. It starts from what the
/// tab shows now: its saved filter's conditions, or the filter already applied on it. Nothing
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
                        FilterLinkButton("Save as List\u{2026}") { withAnimation(.snappy(duration: 0.2)) { saving = true } }
                            .disabled(!model.canChangeSavedFilters || draft.isEmpty)
                            .help(model.canChangeSavedFilters ? "Keep this filter as a list in the navigation list" : "Lists cannot be changed here")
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

/// Saving a filter: a name. On a saved filter's list it offers to update that one or to save a
/// new one. Used in the Filter popover's footer.
struct SaveFilterForm: View {
    enum Choice: Hashable { case update, new }

    let model: AppModel
    let filter: PullRequestFilter
    let done: () -> Void
    let cancel: () -> Void
    var cancelTitle = "Back"
    @State private var name = ""
    @State private var choice: Choice
    @FocusState private var nameFocused: Bool

    init(model: AppModel, filter: PullRequestFilter, name: String = "", choice: Choice? = nil, cancelTitle: String = "Back",
         done: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.model = model
        self.cancelTitle = cancelTitle
        self.filter = filter
        self.done = done
        self.cancel = cancel
        _name = State(initialValue: name)
        _choice = State(initialValue: choice ?? (model.selectedFilter.isEverything ? .new : .update))
    }

    private var current: SavedFilter { model.selectedFilter }
    private var canSave: Bool { choice == .update || !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !current.isEverything {
                Picker("Save", selection: $choice) {
                    Text("Update \u{201C}\(current.name)\u{201D}").tag(Choice.update)
                    Text("Save as a new list").tag(Choice.new)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            if choice == .new {
                HStack(spacing: 8) {
                    Text("Name")
                        .foregroundStyle(.secondary)
                    TextField("Name", text: $name, prompt: Text(suggestedName))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .focused($nameFocused)
                        .onSubmit(save)
                }
            }
            HStack {
                Text(choice == .new ? "It becomes the last list in the navigation list."
                                    : "\u{201C}\(current.name)\u{201D} changes for good, in saved-filters.json.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                Spacer()
                Button(cancelTitle, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(choice == .update ? "Update" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
        }
        .onAppear { nameFocused = choice == .new }
        .onChange(of: choice) { _, new in nameFocused = new == .new }
    }

    /// A name drawn from the filter, offered as the field's placeholder: its plain words, short.
    private var suggestedName: String {
        let words = filter.summary.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return words.count > 40 ? String(words.prefix(39)) + "\u{2026}" : words
    }

    private func save() {
        guard canSave else { return }
        let made = switch choice {
        case .update: model.updateSelectedFilter(with: filter)
        case .new: model.saveNewFilter(filter, name: name)
        }
        if made { done() }
    }
}
