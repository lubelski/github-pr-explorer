import PRInspectorCore
import SwiftUI

// The main window's navigation list, on the system's list, and the quiet line its columns show
// when they have nothing to show. See `ListAndDetailsWindowView`.

/// The navigation list: Pull Requests, then, after a divider, every list in
/// `saved-filters.json`'s order, each with its count of open pull requests.
///
/// It is the system's list, so a click selects, Up and Down select as they move, a drag
/// reorders the lists, and a right-click opens a list's menu. One row is always selected: the
/// list's selection can be cleared only by the system, as by a click on empty space, and the
/// binding refuses that.
struct NavigationList: View {
    @Bindable var model: AppModel
    let windowSelection: MainWindowSelectionModel

    var body: some View {
        let counts = NavigationListCounts(model: model)
        let lists = model.savedFilters.filter { !$0.isEverything }
        List(selection: Binding(get: { Optional(windowSelection.selection.listID) },
                                set: { id in if let id { windowSelection.selectList(id) } })) {
            NavigationListRowView(icon: "square.stack", title: NavigationListRow.pullRequestsTitle, count: counts.open.count)
                .help("Every open pull request")
                .listRowSeparator(.hidden)
                .tag(NavigationListRow.pullRequests.id)
            if !lists.isEmpty {
                Divider()
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
                ForEach(lists) { saved in
                    NavigationListRowView(icon: "line.3.horizontal.decrease", title: saved.name,
                                          count: counts.count(savedFilter: saved.id))
                        .help(saved.summary)
                        .modifier(SavedFilterRowMenu(model: model, saved: saved))
                        .listRowSeparator(.hidden)
                        .tag(saved.id)
                }
                .onMove { offsets, destination in
                    model.moveLists(fromOffsets: offsets, toOffset: destination)
                }
            }
        }
        .listStyle(.inset)
    }
}

/// A row of the navigation list: an icon, a name, and its count of open pull requests.
struct NavigationListRowView: View {
    let icon: String
    let title: String
    let count: Int?

    var body: some View {
        Label {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
        } icon: {
            Image(systemName: icon)
        }
        .badge(count ?? 0)
    }
}

/// What the navigation list's rows count: open pull requests by saved filter.
@MainActor
struct NavigationListCounts {
    let model: AppModel

    var open: [PullRequest] { model.openPullRequests }

    func count(savedFilter id: String) -> Int? {
        guard let saved = model.savedFilters.first(where: { $0.id == id }) else { return nil }
        if saved.filter.matchesEverything { return open.count }
        let context = model.filterContext
        return open.count { saved.filter.matches($0, context: context) }
    }
}

/// Empty space that says what would go there: one quiet line.
struct QuietEmptyState: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.tertiary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Style.pageBackground)
    }
}
