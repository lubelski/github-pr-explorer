import Foundation
import GitHubPRExplorerCore

/// A title row being dragged among its siblings, and where it would land.
struct ListGroupDrag: Equatable {
    /// The title row being dragged, by `ListGroup.id`.
    var groupID: String
    /// Where it would land among its siblings, from 0 (before the first) to their count (after
    /// the last), when the pointer is over a sibling and the drop is allowed.
    var destination: Int?
    /// The title row the pointer is over, which shows the landing line.
    var targetID: String?
    /// True while the pointer is over the list's title rows, so the dragged row draws lifted.
    var isActive = true
}

/// Starred on Top and the order title rows are dragged into. Both belong to the chosen tab's
/// saved filter, Everything included, and are written to `saved-filters.json` at once, each as
/// one version recorded as made by the main window. They are properties of the view, not
/// conditions, so they are written even while a filter is applied on the tab and not saved.
extension AppModel {
    /// How the list orders rows beyond the usual order: the chosen filter's Starred on Top and
    /// dragged order, with the stars.
    var listOrdering: ListOrdering {
        ListOrdering(view: selectedFilter.view, stars: stars)
    }

    /// Starred on Top in the Group By menu.
    var isStarredOnTop: Bool { selectedFilter.starredOnTop }

    /// Turns Starred on Top on or off for the chosen tab's saved filter.
    func setStarredOnTop(_ on: Bool) {
        guard on != selectedFilter.starredOnTop, let savedFilterStore else { return }
        savedFilterStore.changeSavedFilter(id: selectedFilterID) { $0.starredOnTop = on }
    }

    /// Whether title rows can be dragged into an order: the window writes saved filters and
    /// the list is grouped.
    var canReorderGroups: Bool { canChangeSavedFilters && !listGrouping.isNone }

    /// Where the landing line of a title row being dragged is drawn, if anywhere.
    var listLanding: (row: ListSelection, below: Bool)? {
        guard let drag = listDrag, drag.isActive, let destination = drag.destination else { return nil }
        return listTree.landingLine(moving: drag.groupID, to: destination, closed: closedGroups)
    }

    /// Drops a dragged title row at `destination` among its siblings and writes the new order
    /// of its kind to the chosen filter. Returns whether anything was written.
    @discardableResult
    func moveGroup(_ id: String, to destination: Int) -> Bool {
        guard let savedFilterStore, let moved = listTree.groupOrder(afterMoving: id, to: destination) else { return false }
        return savedFilterStore.changeSavedFilter(id: selectedFilterID) { saved in
            saved.groupOrder[moved.property.rawValue] = moved.order
        }
    }
}
