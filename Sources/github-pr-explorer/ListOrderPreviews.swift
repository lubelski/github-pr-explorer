import GitHubPRExplorerCore
import SwiftUI

/// Render states for Starred on Top and for dragging title rows into an order. Each uses a
/// temporary configuration folder of its own, with acme/api and globex/billing starred, and
/// writes Starred on Top and the order to it the way the window does. A menu does not draw
/// offscreen, so the Group By menu is drawn as its items.
@MainActor
enum ListOrderPreviews {
    static let size = CGSize(width: 1560, height: 940)

    /// The tree by organization then repository, every repository's row closed, on Everything,
    /// with acme/api, acme/web and globex/docs starred, so a starred row moves past others.
    static func tree(configure: (AppModel) -> Void) -> AppModel {
        StarPreviews.app { app in
            app.toggleStar(Repository(owner: "acme", name: "web"))
            app.toggleStar(Repository(owner: "globex", name: "billing"))
            app.toggleStar(Repository(owner: "globex", name: "docs"))
            app.listSelection = .group("organization:acme|repository:acme/api")
            configure(app)
        }
    }

    static func states() -> [SettingsPreviews.State] {
        [
            // Starred on Top in a two-level tree: acme/api and acme/web first in acme, and
            // globex/docs first in globex, each band with a faint line before the rest.
            // Organizations stay put.
            SettingsPreviews.State(name: "list-starred-on-top-tree", size: size) {
                SavedFilterPreviews.window(tree { $0.setStarredOnTop(true) })
            },
            // The Group By menu with Starred on Top checked, in its own section above Collapse
            // All and Expand All.
            SettingsPreviews.State(name: "list-starred-on-top-menu", size: size) {
                let app = tree { $0.setStarredOnTop(true) }
                return SavedFilterPreviews.window(app, popover: GroupByMenuPreview(grouping: app.listGrouping, starredOnTop: true),
                                                  at: CGPoint(x: 280, y: 72))
            },
            // Starred on Top in a flat list, on Mine: pull requests from acme/api and
            // globex/billing first, a line, then the rest.
            SettingsPreviews.State(name: "list-starred-on-top-flat", size: size) {
                SavedFilterPreviews.window(StarPreviews.app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    app.listGrouping = .none
                    app.setStarredOnTop(true)
                    app.listSelection = app.listTree.ordered.first.map { .pullRequest($0.id) }
                })
            },
            // Grouped by author with Starred on Top, on Mine: inside the group, pull requests
            // from starred repositories first.
            SettingsPreviews.State(name: "list-starred-on-top-by-author", size: size) {
                SavedFilterPreviews.window(StarPreviews.app { app in
                    app.chooseFilter(SavedFilter.mine.id)
                    app.listGrouping = ListGrouping(.author)
                    app.setStarredOnTop(true)
                    app.listSelection = app.listTree.ordered.first.map { .pullRequest($0.id) }
                })
            },
            // A dragged order: globex before acme, and in acme web, then infra, then the rest
            // by name. Written to Everything's view by two drags.
            SettingsPreviews.State(name: "list-dragged-order", size: size) {
                SavedFilterPreviews.window(tree { app in
                    app.moveGroup("organization:globex", to: 0)
                    app.moveGroup("organization:acme|repository:acme/web", to: 0)
                    app.moveGroup("organization:acme|repository:acme/infra", to: 1)
                })
            },
            // Mid-drag, with Starred on Top: acme/infra lifted, landing before acme/docs, the
            // first of the rest. A drop above the line, among the starred, is not offered.
            SettingsPreviews.State(name: "list-dragging-row", size: size) {
                SavedFilterPreviews.window(tree { app in
                    app.setStarredOnTop(true)
                    let infra = "organization:acme|repository:acme/infra"
                    let siblings = app.listTree.siblings(of: infra)
                    let docs = siblings.firstIndex { $0.orderKey == "acme/docs" } ?? 1
                    app.listDrag = ListGroupDrag(groupID: infra, destination: docs, targetID: siblings[docs].id)
                })
            },
        ]
    }
}

/// The Group By menu drawn as its items for a render, with the checked ones marked. The items
/// are the ones `ListGroupingMenu` puts in its menu.
struct GroupByMenuPreview: View {
    let grouping: ListGrouping
    let starredOnTop: Bool

    private enum Item: Hashable {
        case heading(String)
        case item(String, checked: Bool, submenu: Bool)
        case divider
    }

    private var items: [Item] {
        var items: [Item] = [.heading("Group By"), .item("None", checked: grouping.isNone, submenu: false)]
        for property in ListGrouping.Property.allCases {
            items.append(.item(property.name, checked: grouping.first == property, submenu: true))
        }
        items += [.divider, .item("Starred on Top", checked: starredOnTop, submenu: false), .divider,
                  .item("Collapse All", checked: false, submenu: false), .item("Expand All", checked: false, submenu: false)]
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                switch item {
                case .heading(let text):
                    Text(text)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .frame(height: 20, alignment: .leading)
                case .divider:
                    Divider().padding(.vertical, 4).padding(.horizontal, 8)
                case .item(let text, let checked, let submenu):
                    let highlighted = text == "Starred on Top"
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .opacity(checked ? 1 : 0)
                            .frame(width: 14)
                        Text(text).font(.system(size: 13))
                        Spacer()
                        if submenu { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)) }
                    }
                    .foregroundStyle(highlighted ? Color.white : Color.primary)
                    .padding(.horizontal, 6)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(highlighted ? Color.accentColor : Color.clear))
                }
            }
        }
        .padding(5)
        .frame(width: 220)
    }
}
