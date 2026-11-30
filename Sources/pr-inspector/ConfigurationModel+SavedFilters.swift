import PRInspectorCore

/// Saved filters, which the window calls lists, changed from the main window. Each change is one
/// write of `saved-filters.json` and one version in History, through the store, recorded as
/// made by the main window.
extension ConfigurationModel: SavedFilterStore {
    @discardableResult
    func addSavedFilter(_ saved: SavedFilter, at position: Int?) -> Bool {
        change { try store.addSavedFilter(saved, at: position, author: .mainWindow) }
    }

    @discardableResult
    func changeSavedFilter(id: String, _ change: @escaping (inout SavedFilter) -> Void) -> Bool {
        self.change { try store.changeSavedFilter(id: id, author: .mainWindow, change) }
    }

    @discardableResult
    func moveSavedFilter(id: String, to position: Int) -> Bool {
        change { try store.moveSavedFilter(id: id, to: position, author: .mainWindow) }
    }

    @discardableResult
    func removeSavedFilter(id: String) -> Bool {
        change { try store.removeSavedFilter(id: id, author: .mainWindow) }
    }

    @discardableResult
    func changeListArrangement(id: String, to arrangement: ListArrangement) -> Bool {
        change { try store.changeListArrangement(id: id, author: .mainWindow) { $0 = arrangement } }
    }
}
