import GitHubPRExplorerCore
import SwiftUI

/// A saved filter's list of pull requests, as a pane of the window: the search, the line for a
/// filter applied and not saved, and the tree of rows (`StackPullRequestTree`), where a click on
/// the selected row releases it. The pane's title bar names the saved filter and holds the group
/// by and filter buttons.
struct PullRequestList: View {
    @Bindable var model: AppModel
    let stack: StackListContext
    @FocusState private var searchFocused: Bool
    /// The Set Shorthand popover, when a row's right-click menu asked for it.
    @State private var shorthandEditor: ShorthandEditorRequest?

    var body: some View {
        let listed = model.listedPullRequests
        VStack(spacing: 0) {
            searchField
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 8)

            if model.hasUnsavedFilter {
                AppliedFilterLine(model: model)
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                    .padding(.bottom, 7)
            }

            Divider()

            if listed.isEmpty {
                if model.hasUnsavedFilter {
                    ContentUnavailableView {
                        Label("No Matches", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text(model.searchText.isEmpty
                             ? "No open pull request matches the filter applied on \u{201C}\(model.selectedFilter.name)\u{201D}."
                             : "No open pull request matches the search and the filter applied on \u{201C}\(model.selectedFilter.name)\u{201D}.")
                    } actions: {
                        Button("Change Filter\u{2026}") { model.showsFilterPopover = true }
                        Button("Clear Filter") { model.clearAppliedFilter() }
                    }
                    .frame(maxHeight: .infinity)
                } else if model.searchText.isEmpty {
                    ContentUnavailableView {
                        Label(model.selectedFilter.isEverything ? "No Open Pull Requests" : "Nothing Here Right Now", systemImage: "tray")
                    } description: {
                        Text(model.selectedFilter.isEverything
                             ? "Every open pull request shows here."
                             : "Nothing matches \u{201C}\(model.selectedFilter.name)\u{201D} right now: \(model.selectedFilter.summary)")
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ContentUnavailableView.search(text: model.searchText)
                        .frame(maxHeight: .infinity)
                }
            } else {
                StackPullRequestTree(model: model, stack: stack, shorthandEditor: $shorthandEditor)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Style.surface)
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search title, number, author, path", text: $model.searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                // The arrow keys move through the list while typing a search.
                .onKeyPress(.downArrow) { model.moveSelection(by: 1); return .handled }
                .onKeyPress(.upArrow) { model.moveSelection(by: -1); return .handled }
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear the search")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(.quaternary.opacity(0.7)))
    }
}

/// One pull request in the list, in three lines: the title across the full width, which may
/// wrap to a second line; then the repository, number and author, and the detail of the
/// status, with a badge naming the status at the right of those two lines. The badge reads
/// like "Check failed" and the detail like "e2e-chrome, 3 threads unresolved". The badge is
/// never truncated: a long repository name gives way in the middle, and the author is left
/// out before the number is ever hidden.
struct PullRequestRow: View {
    let pullRequest: PullRequest
    let status: StatusSentence
    /// The viewer wrote it, so the author shows as "you".
    var isViewer = false
    /// What the title rows above it already say. Inside a repository the row does not repeat
    /// the repository's name, and inside an organization it names the repository without it.
    var namedByAncestors: Set<ListGrouping.Property> = []
    /// Short names for the repository and the author. The hover keeps the full names.
    var shorthands: Shorthands = .none

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(pullRequest.title)
                .font(.system(size: 13))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 1)
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    repositoryLine
                    StatusDetailText(status: status)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                StatusBadge(badge: status.badge)
            }
        }
        .padding(.vertical, 4)
        .help("\(pullRequest.title)\n\(pullRequest.repository.fullName) #\(pullRequest.number) by \(pullRequest.author.displayName)\n\(status.text)")
        .accessibilityElement(children: .combine)
    }

    /// "acme/api #4826 · Ada Park", or without the author when that does not fit. A shorthand
    /// takes the place of the repository's or the author's name, as in "API #4826 · Ada".
    /// Inside a repository it is "#4826 · Ada Park", inside an organization "api #4826 · Ada
    /// Park" (or the repository's shorthand, which stands alone), and inside an author
    /// "acme/api #4826".
    private var repositoryLine: some View {
        let repository: String? = if namedByAncestors.contains(.repository) {
            nil
        } else if let short = shorthands.shorthand(.repository, for: pullRequest.repository.fullName) {
            short
        } else if namedByAncestors.contains(.organization) {
            pullRequest.repository.name
        } else {
            // With the organization's shorthand, if it has one: "Acme/api".
            shorthands.name(for: pullRequest.repository).text
        }
        let number = repository == nil ? "#\(pullRequest.number)" : " #\(pullRequest.number)"
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                if let repository { Text(verbatim: repository) }
                Text(verbatim: number)
                // Inside an author's row the author goes without saying.
                if !namedByAncestors.contains(.author) {
                    Text(verbatim: " · ").foregroundStyle(.tertiary)
                    Text(isViewer ? "you" : shorthands.name(for: pullRequest.author).text)
                }
            }
            .fixedSize()
            HStack(spacing: 0) {
                if let repository {
                    Text(verbatim: repository)
                        .truncationMode(.middle)
                }
                Text(verbatim: number)
                    .fixedSize()
                    .layoutPriority(1)
            }
        }
        .font(Style.secondary)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}
