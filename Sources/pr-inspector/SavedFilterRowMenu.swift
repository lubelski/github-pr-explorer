import PRInspectorCore
import SwiftUI

/// A list's row in the navigation list: a right-click offers Rename…, Edit List…, Duplicate
/// and Delete…. Edit List… chooses the list and opens the view editor on it, from its button in
/// the list's header (`ViewEditor`). The Pull Requests row has no menu.
struct SavedFilterRowMenu: ViewModifier {
    @Bindable var model: AppModel
    let saved: SavedFilter
    @State private var renaming = false
    @State private var newName = ""
    @State private var deleting = false

    func body(content: Content) -> some View {
        content
            .contextMenu { menu }
            .alert("Rename List", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Rename") { model.renameFilter(saved.id, to: newName) }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete \u{201C}\(saved.name)\u{201D}?", isPresented: $deleting) {
                Button("Delete", role: .destructive) { model.deleteFilter(saved.id) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("History in Settings keeps it, and can bring it back.")
            }
    }

    @ViewBuilder private var menu: some View {
        Group {
            Button("Rename\u{2026}") {
                newName = saved.name
                renaming = true
            }
            Button("Edit List\u{2026}") { model.editList(saved.id) }
            Button("Duplicate") { model.duplicateFilter(saved.id) }
            Divider()
            Button("Delete\u{2026}") { deleting = true }
        }
        .disabled(!model.canChangeSavedFilters)
    }
}
