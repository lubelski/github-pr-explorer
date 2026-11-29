import AppKit
import GitHubPRExplorerCore
import SwiftUI

// The pull request window: how the rest of the app opens a pull request's window. It began as
// the `pullRequestWindow` experiment, adopted on 2026-11-29; its record is
// `planning/experiments/pullRequestWindow.md`.

/// Opens pull requests in windows of their own. The app puts one in the main window's
/// environment; a view drawn without it, such as in a render, has none.
struct PullRequestWindowOpener {
    let open: (PullRequest.ID) -> Void

    /// The second click of a double-click on a pull request row opens its window. True when it
    /// did, so the row keeps its selection instead of the click releasing it.
    func opensOnDoubleClick(_ row: ListSelection) -> Bool {
        guard case .pullRequest(let id) = row, (NSApp.currentEvent?.clickCount ?? 1) >= 2 else { return false }
        open(id)
        return true
    }

    /// Return on the selected pull request row opens its window. True when it did. Return on a
    /// row the keys are on that is not selected still selects it.
    func opensOnReturn(cursor: String?, selected: String?) -> Bool {
        guard let cursor, cursor == selected, case .pullRequest(let id)? = WindowPane(entry: cursor) else { return false }
        open(id)
        return true
    }
}

extension EnvironmentValues {
    /// Nil where nothing put an opener in the environment.
    @Entry var pullRequestWindowOpener: PullRequestWindowOpener?
}

extension View {
    /// Puts the opener in the environment.
    func pullRequestWindowOpening() -> some View {
        modifier(PullRequestWindowOpening())
    }
}

private struct PullRequestWindowOpening: ViewModifier {
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        let openWindow = openWindow
        content.environment(\.pullRequestWindowOpener, PullRequestWindowOpener { openWindow(id: PullRequestWindows.id, value: $0) })
    }
}

/// File, Open in New Window, for the pull request selected in the main window's list.
struct PullRequestWindowCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            PullRequestWindowMenuItem(model: model)
        }
    }
}

private struct PullRequestWindowMenuItem: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open in New Window") {
            if let id = model.selection { openWindow(id: PullRequestWindows.id, value: id) }
        }
        .keyboardShortcut("o")
        .disabled(model.selection == nil)
    }
}

/// The windows themselves: one per pull request, as many as are opened. Opening a pull request
/// whose window is open brings that window forward, which `WindowGroup(for:)` does by itself.
///
/// The group adds no menu commands, so there is no New Window item, and its windows are not
/// restored at launch.
struct PullRequestWindows: Scene {
    static let id = "pull-request"

    let model: AppModel

    var body: some Scene {
        WindowGroup(id: Self.id, for: PullRequest.ID.self) { $id in
            PullRequestWindowRoot(model: model, id: id)
        }
        .defaultSize(width: 1360, height: 880)
        .windowResizability(.contentMinSize)
        .commandsRemoved()
        .restorationBehavior(.disabled)
    }
}

/// What a pull request window shows: the pull request, or why it cannot.
struct PullRequestWindowRoot: View {
    let model: AppModel
    let id: PullRequest.ID?

    var body: some View {
        if let id, let pullRequest = model.index.pullRequest(id: id) {
            PullRequestWindowView(model: model, pullRequest: pullRequest)
        } else {
            ContentUnavailableView {
                Label("Pull Request Not Found", systemImage: "macwindow")
            } description: {
                Text("This pull request is no longer in the list of pull requests on this Mac.")
            }
            .frame(minWidth: 480, minHeight: 320)
            .pullRequestWindowTitleBar(title: PullRequestWindowTitle.missing) { EmptyView() }
        }
    }
}
