import GitHubPRExplorerCore
import SwiftUI

/// What a saved filter's tab offered before the window had no tabs, now on its row: in Saved
/// Filters, and on its favorite in the navigation list. A right-click offers Edit Filter…,
/// Rename…, Duplicate, Delete… and Manage Saved Filters…; on Everything only the last. Edit
/// Filter… opens the saved filter's popover beside the row (`SavedFilterPopover`).
struct SavedFilterRowMenu: ViewModifier {
    @Bindable var model: AppModel
    let saved: SavedFilter
    @Environment(\.openSettingsSection) private var openSettingsSection
    @State private var renaming = false
    @State private var newName = ""
    @State private var deleting = false

    func body(content: Content) -> some View {
        content
            .contextMenu { menu }
            .popover(isPresented: Binding(get: { model.editingFilterID == saved.id },
                                          set: { if !$0, model.editingFilterID == saved.id { model.editingFilterID = nil } }),
                     arrowEdge: .trailing) {
                SavedFilterPopover(model: model, saved: saved) { model.editingFilterID = nil }
            }
            .alert("Rename Saved Filter", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Rename") { model.renameFilter(saved.id, to: newName) }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Saved Filters, its list and Settings show the new name. Its id stays the same.")
            }
            .confirmationDialog("Delete \u{201C}\(saved.name)\u{201D}?", isPresented: $deleting) {
                Button("Delete", role: .destructive) { model.deleteFilter(saved.id) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Settings, History keeps it, and can bring it back.")
            }
    }

    @ViewBuilder private var menu: some View {
        if !saved.isEverything {
            Group {
                Button("Edit Filter\u{2026}") { model.editingFilterID = saved.id }
                Button("Rename\u{2026}") {
                    newName = saved.name
                    renaming = true
                }
                Button("Duplicate") { model.duplicateFilter(saved.id) }
                Divider()
                Button("Delete\u{2026}") { deleting = true }
            }
            .disabled(!model.canChangeSavedFilters)
            Divider()
        }
        Button("Manage Saved Filters\u{2026}") { openSettingsSection?(.savedFilters) }
    }
}
