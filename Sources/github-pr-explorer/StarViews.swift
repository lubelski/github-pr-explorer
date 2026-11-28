import AppKit
import GitHubPRExplorerCore
import SwiftUI

extension Style {
    /// A filled star: a warm yellow, deeper in light mode so it reads on white.
    static let star = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 0.80, blue: 0.26, alpha: 1)
            : NSColor(srgbRed: 0.93, green: 0.65, blue: 0.0, alpha: 1)
    })
}

extension EnvironmentValues {
    /// The title row a render draws as if the pointer were over it, to show the outline star.
    @Entry var previewHoveredGroupID: String?
}

/// The star on a row: filled in a warm yellow when the thing is starred, an outline while the
/// pointer is over a row that is not, and nothing otherwise. A click toggles it, and does not
/// select the row or open or close it.
struct StarToggle: View {
    let isStarred: Bool
    /// The pointer is over the row, so an outline shows when it is not starred.
    var isHovering = false
    /// Settings shows the outline always, so every row shows what a click would do.
    var showsOutline = false
    var isEnabled = true
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isStarred ? "star.fill" : "star")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isStarred ? AnyShapeStyle(Style.star) : AnyShapeStyle(.tertiary))
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isStarred || isHovering || showsOutline ? 1 : 0)
        .disabled(!isEnabled)
        .help(isStarred ? "Starred. Click to unstar." : "Star")
        .accessibilityLabel(isStarred ? "Unstar" : "Star")
    }
}

/// The small eye with a slash beside a starred repository's star when `watchedRepositories`
/// leaves it out and pull requests come from GitHub. A click opens the "Starred, not watched"
/// popover.
struct UnwatchedStarMark: View {
    let model: AppModel
    let repository: Repository
    @State private var showsPopover = false

    var body: some View {
        Button { showsPopover = true } label: {
            Image(systemName: "eye.slash")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Starred, not watched: only pull requests that involve you are synced from \(repository.fullName)")
        .accessibilityLabel("Starred, not watched")
        .popover(isPresented: $showsPopover, arrowEdge: .bottom) {
            StarredNotWatchedPopover(repository: repository) {
                model.watch(repository)
                showsPopover = false
            } dismiss: {
                showsPopover = false
            }
        }
    }
}

/// "Starred, not watched": what the mark means, and Watch Repository, which adds it to
/// `watchedRepositories` so every open pull request in it is synced.
struct StarredNotWatchedPopover: View {
    let repository: Repository
    let watch: () -> Void
    let dismiss: () -> Void

    static let width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Starred, not watched")
                .font(.headline)
            Text("Only pull requests that involve you are synced from \(repository.fullName).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Not Now", action: dismiss)
                    .keyboardShortcut(.cancelAction)
                Button("Watch Repository", action: watch)
                    .keyboardShortcut(.defaultAction)
                    .help("Add \(repository.fullName) to the watched repositories, so every open pull request in it is synced")
            }
            .padding(.top, 4)
        }
        .padding(16)
        .frame(width: Self.width)
    }
}
