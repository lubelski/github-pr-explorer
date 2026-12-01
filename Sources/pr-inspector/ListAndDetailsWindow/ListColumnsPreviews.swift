import AppKit
import PRInspectorCore
import SwiftUI

/// Render states for columns a list turns off (Figma row F.6, cell B): a saved list with two
/// columns off as a trial, at the window's default and least widths; Pull Requests with all but
/// two off, where the Pull Request column reaches its most and the others share the rest; the
/// header's menu; and the view editor's Columns section.
///
/// A menu cannot be drawn offscreen, so the header's menu is drawn as its items, beside the
/// header where a right-click opens it. The items are the ones the table puts in the real menu
/// (`PullRequestTable.Coordinator.columnMenuItems`), with their checks and the one turned off.
@MainActor
enum ListColumnsPreviews {
    /// What the drawn reader turns off: the size, and the status and merge.
    static let turnedOff: Set<PullRequestTableColumn> = [.size, .statusAndMerge]

    /// All but the reviewers and the checks, so the Pull Request column reaches its most.
    static let mostlyOff: Set<PullRequestTableColumn> = [.size, .opened, .statusAndMerge, .reviewAndComments]

    /// Where the header's menu is drawn: where a right-click on the Opened column's title opens
    /// it.
    static let menuOrigin = CGPoint(x: 930, y: 84)

    static func states() -> [SettingsPreviews.State] {
        let size = ListAndDetailsPreviews.size
        let least = CGSize(width: ListAndDetailsWindowView.minimumWidth(showsNavigationList: true), height: size.height)
        return [
            // Needs my review with Size and Status · Merge turned off and not saved: Edited, and
            // the other columns take the room.
            SettingsPreviews.State(name: "list-and-details-columns-off", size: size) { savedListWithColumnsOff() },
            SettingsPreviews.State(name: "list-and-details-columns-off-least", size: least) { savedListWithColumnsOff() },
            // Pull Requests showing only the reviewers and the checks, kept at once as its sort
            // is: the Pull Request column at its most, and the two left share the rest.
            SettingsPreviews.State(name: "list-and-details-columns-mostly-off", size: size) {
                let app = SavedFilterPreviews.app(SavedFilterPreviews.filterStore([])) { app in
                    app.setArrangement(ListArrangement(hiddenColumns: mostlyOff))
                }
                return ListAndDetailsPreviews.window(app, selection: MainWindowSelection(pullRequestID: app.arrangedPullRequests().pullRequests.first?.id))
            },
            // The header's right-click menu, drawn as its items, over the list with two off.
            SettingsPreviews.State(name: "list-and-details-columns-menu", size: size) {
                AnyView(ZStack(alignment: .topLeading) {
                    savedListWithColumnsOff()
                    ColumnMenuPreview(items: PullRequestTable.Coordinator.columnMenuItems(hidden: turnedOff, target: nil))
                        .offset(x: menuOrigin.x, y: menuOrigin.y)
                })
            },
            // The view editor on that list: the Columns section with the two unchecked.
            SettingsPreviews.State(name: "filters-view-editor-columns", size: SavedFilterPreviews.size) {
                let app = SavedFilterPreviews.app { app in
                    app.chooseFilter(SavedFilter.needsMyReview.id)
                    app.setArrangement(ListArrangement(hiddenColumns: turnedOff))
                }
                return SavedFilterPreviews.window(app, popover: ViewEditor(model: app), at: SavedFilterPreviews.viewEditorOrigin,
                                                  selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id))
            },
        ]
    }

    /// Needs my review, its first pull request selected, with `turnedOff` tried on it, in a
    /// window that writes its lists to a temporary folder, so Save is there to press.
    static func savedListWithColumnsOff() -> AnyView {
        let app = SavedFilterPreviews.app(SavedFilterPreviews.filterStore([])) { app in
            app.chooseFilter(SavedFilter.needsMyReview.id)
            for column in turnedOff { app.setArrangement(app.lists.arrangement.showing(column, false)) }
        }
        let first = app.arrangedPullRequests().pullRequests.first?.id
        return ListAndDetailsPreviews.window(app, selection: MainWindowSelection(listID: SavedFilter.needsMyReview.id, pullRequestID: first))
    }
}

/// A menu drawn as its items for a render: each item's title, a check where it is on, and gray
/// where it is turned off, in a menu's rounded frame.
struct ColumnMenuPreview: View {
    let items: [NSMenuItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .opacity(item.state == .on ? 1 : 0)
                        .frame(width: 14)
                    Text(item.title)
                        .font(.system(size: 13))
                }
                .foregroundStyle(item.isEnabled ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .frame(height: 22)
            }
        }
        .padding(5)
        .frame(width: 190)
        .background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial))
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
    }
}
