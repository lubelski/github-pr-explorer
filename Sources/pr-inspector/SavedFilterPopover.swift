import GitHubPRExplorerCore
import SwiftUI

/// The popover that edits one saved filter, from Edit Filter… on its row, after Figma row 13. It
/// is a sibling of the Filter popover and shares its parts: where that one has its title, this
/// one has the name field. Save writes
/// `saved-filters.json` through `ConfigurationStore`. Cancel, Escape or a click outside
/// discards.
struct SavedFilterPopover: View {
    let model: AppModel
    let saved: SavedFilter
    var close: () -> Void = {}
    @State private var name: String
    @State private var draft: FilterDraft
    @State private var confirmingDelete: Bool
    @FocusState private var nameFocused: Bool

    init(model: AppModel, saved: SavedFilter, draft: FilterDraft? = nil, confirmingDelete: Bool = false,
         close: @escaping () -> Void = {}) {
        self.model = model
        self.saved = saved
        self.close = close
        _name = State(initialValue: saved.name)
        _draft = State(initialValue: draft ?? FilterDraft(saved.filter))
        _confirmingDelete = State(initialValue: confirmingDelete)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasChanges: Bool {
        trimmedName != saved.name || draft.filter != saved.filter
    }

    var body: some View {
        VStack(spacing: 0) {
            FilterPopoverHeader(summary: draft.filter.summary) {
                TextField("Name", text: $name, prompt: Text("Name"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: 300)
                    .focused($nameFocused)
                    .onSubmit(save)
            } trailing: {
                Text("Saved filter")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Divider()
            FilterSetsEditor(draft: $draft, model: model)
            Divider()
            VStack(spacing: 12) {
                FilterMatchRow(evaluation: model.evaluate(draft.filter)) {
                    withAnimation(.snappy(duration: 0.22)) { _ = draft.addSet() }
                }
                if confirmingDelete {
                    DeleteFilterConfirmation(name: saved.name) {
                        close()
                        model.deleteFilter(saved.id)
                    } cancel: {
                        withAnimation(.snappy(duration: 0.2)) { confirmingDelete = false }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    HStack {
                        FilterLinkButton("Delete Filter\u{2026}", role: .destructive) {
                            withAnimation(.snappy(duration: 0.2)) { confirmingDelete = true }
                        }
                        Spacer()
                        Button("Cancel", action: close)
                            .keyboardShortcut(.cancelAction)
                        Button("Save", action: save)
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(.borderedProminent)
                            .disabled(trimmedName.isEmpty || !hasChanges)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: FilterPopoverMetrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .disabled(!model.canChangeSavedFilters)
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        guard hasChanges else { close(); return }
        if model.saveEdits(to: saved.id, name: trimmedName, filter: draft.filter) {
            close()
        }
    }
}

/// Asking before a saved filter is deleted, in place of the footer's buttons, so the popover
/// stays where it is. It says plainly that History keeps it.
struct DeleteFilterConfirmation: View {
    let name: String
    let delete: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("Delete \u{201C}\(name)\u{201D}?")
                    .font(.system(size: 12, weight: .semibold))
                Text("Settings, History keeps it, and can bring it back.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Keep", action: cancel)
                .keyboardShortcut(.cancelAction)
            Button("Delete", role: .destructive, action: delete)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
    }
}
