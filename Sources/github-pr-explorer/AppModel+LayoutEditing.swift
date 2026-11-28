import Foundation
import GitHubPRExplorerCore

/// Writes a layout edited on the page. `ConfigurationModel` is the one in the app.
@MainActor
protocol LayoutWriter: AnyObject {
    /// Writes the layout as one version, recorded as made by the main window: over the file
    /// with its id when there is one, and as a new file when there is not. Says whether it was
    /// written. A refused change is logged and beeps.
    func writeEditedLayout(_ layout: PageLayout, summary: String) -> Bool
    /// Ids a new layout must not take.
    var takenLayoutIDs: Set<String> { get }
}

/// Edit Layout as the window holds it: the edit itself, which is a pure value in the core
/// library, and what only the window needs while it lasts.
struct LayoutEditingSession: Hashable {
    var editor: LayoutEditor
    /// What is being dragged, set when a drag starts. A drop reads it, so nothing has to be
    /// decoded from the pasteboard.
    var drag: LayoutDragItem?
    /// Where the drag would land now, for the line that shows it.
    var dropTarget: LayoutDropTarget?
    /// The view that set `dropTarget`, so leaving one view does not clear another's.
    var dropOwner: String?
    /// Save was refused. Settings, Debugging says why.
    var saveFailed = false
    /// Escape with unsaved changes asks first.
    var confirmingDiscard = false
}

extension AppModel {
    var isEditingLayout: Bool { layoutEditing != nil }

    /// Edit This Layout… and New Layout… need a pull request's page to edit on.
    var canStartLayoutEdit: Bool { layoutEditing == nil && selectedPullRequest != nil }

    /// The tab shown while editing, kept inside the edited layout's tabs.
    var editingTabIndex: Int {
        let count = layoutEditing?.editor.draft.tabs.count ?? 0
        return min(max(0, selectedTab), max(0, count - 1))
    }

    /// Edit This Layout…: the page becomes its own editor for the layout it shows, or for the
    /// layout `id` when Settings asks for one. Panes over the page close, and a pull request is
    /// selected if none is. An edit already under way with unsaved changes is kept, never
    /// replaced.
    func beginEditingLayout(id: String? = nil) {
        if let session = layoutEditing {
            guard !session.editor.hasUnsavedChanges else { return }
            layoutEditing = nil
        }
        if let id, library.layouts.contains(where: { $0.id == id }) { layoutID = id }
        prepareToEdit()
        layoutEditing = LayoutEditingSession(editor: LayoutEditor(editing: layout))
        noticeLayoutOnDisk()
    }

    /// New Layout…: edits a copy of the layout the page shows, under a new name. Nothing is
    /// written until Save.
    func beginNewLayout() {
        guard layoutEditing == nil else { return }
        prepareToEdit()
        let taken = (layoutWriter?.takenLayoutIDs ?? []).union(library.layouts.map(\.id))
        layoutEditing = LayoutEditingSession(editor: LayoutEditor(newFrom: layout, takenIDs: taken,
                                                                  takenNames: library.layouts.map(\.name)))
    }

    private func prepareToEdit() {
        if selectedPullRequest == nil {
            selection = listedPullRequests.first?.id ?? index.allPullRequests.first { $0.state == .open }?.id
        }
        panePath = PaneStackPath()
    }

    /// Changes the edit. Every change the page makes in edit mode comes through here.
    func editLayout(_ change: (inout LayoutEditor) -> Void) {
        guard var session = layoutEditing else { return }
        change(&session.editor)
        session.saveFailed = false
        let tabs = session.editor.draft.tabs.count
        if selectedTab >= tabs { selectedTab = max(0, tabs - 1) }
        layoutEditing = session
    }

    /// Ends a drag on a target. Says whether the layout changed.
    @discardableResult
    func dropLayoutItem(on target: LayoutDropTarget) -> Bool {
        guard let item = layoutEditing?.drag else { return false }
        var changed = false
        editLayout { changed = $0.drop(item, on: target) }
        // A block dropped on a tab's title, or a tab dragged, shows that tab.
        if changed, case .tab(let index) = target {
            selectedTab = index
        }
        layoutEditing?.drag = nil
        layoutEditing?.dropTarget = nil
        layoutEditing?.dropOwner = nil
        return changed
    }

    /// Marks where a drag would land, or clears the mark when `target` is nil.
    func setLayoutDropTarget(_ target: LayoutDropTarget?, owner: String) {
        guard var session = layoutEditing else { return }
        if target == nil {
            guard session.dropOwner == owner else { return }
            session.dropTarget = nil
            session.dropOwner = nil
        } else {
            guard session.dropTarget != target || session.dropOwner != owner else { return }
            session.dropTarget = target
            session.dropOwner = owner
        }
        layoutEditing = session
    }

    /// Save: writes the layout as one version and leaves edit mode. With nothing changed it
    /// writes nothing. A refused save stays in edit mode, so the edit is not lost.
    @discardableResult
    func saveLayoutEdit() -> Bool {
        guard let session = layoutEditing, session.editor.canSave else { return false }
        let editor = session.editor
        guard editor.hasUnsavedChanges else {
            layoutEditing = nil
            return true
        }
        guard let writer = layoutWriter else {
            layoutEditing?.saveFailed = true
            return false
        }
        let taken = writer.takenLayoutIDs.union(library.layouts.map(\.id))
        let layout = editor.layoutToSave(takenIDs: taken)
        guard writer.writeEditedLayout(layout, summary: editor.versionSummary(saving: layout)) else {
            layoutEditing?.saveFailed = true
            return false
        }
        let tab = selectedTab
        layoutEditing = nil
        layoutID = layout.id
        selectedTab = min(tab, max(0, layout.tabs.count - 1))
        return true
    }

    /// Revert: discards the edit and leaves edit mode. The file was never touched.
    func revertLayoutEdit() {
        layoutEditing = nil
        selectedTab = currentTabIndex
    }

    /// Escape: leaves edit mode at once when nothing changed, and otherwise asks first.
    func requestLeavingLayoutEdit() {
        guard let session = layoutEditing else { return }
        if session.editor.hasUnsavedChanges {
            layoutEditing?.confirmingDiscard = true
        } else {
            revertLayoutEdit()
        }
    }

    /// Tells the edit what its layout's file now holds, after any change to the configuration
    /// folder. The edit is never changed by it: the bar says the file changed, Save replaces
    /// it, and Revert shows the new version.
    func noticeLayoutOnDisk() {
        guard let session = layoutEditing, !session.editor.isNew else { return }
        let id = session.editor.base.id
        let onDisk = library.layouts.first { $0.id == id }
        var editor = session.editor
        editor.observe(onDisk: onDisk)
        if editor != session.editor { layoutEditing?.editor = editor }
    }
}

extension ConfigurationModel: LayoutWriter {
    func writeEditedLayout(_ layout: PageLayout, summary: String) -> Bool {
        change {
            if store.snapshot.entry(id: layout.id) != nil {
                try store.saveLayout(layout, summary: summary, author: .mainWindow)
            } else {
                // New Layout…, or a layout whose file was deleted while it was edited, or the
                // copy of Decision first kept in the app when the folder has no layouts.
                try store.addLayout(layout, summary: summary, author: .mainWindow)
            }
        }
    }

    var takenLayoutIDs: Set<String> { store.takenLayoutIDs }
}
