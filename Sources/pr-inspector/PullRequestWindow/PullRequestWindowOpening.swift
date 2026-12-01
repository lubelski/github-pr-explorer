import AppKit
import PRInspectorCore
import SwiftUI

// The pull request window: how the rest of the app opens a pull request's window. It began as
// the `pullRequestWindow` experiment, adopted on 2026-11-29; its record is
// `planning/experiments/pullRequestWindow.md`.

/// Opens pull requests in windows of their own. The app puts one in the main window's
/// environment; a view drawn without it, such as in a render, has none.
struct PullRequestWindowOpener {
    let open: (PullRequest.ID) -> Void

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

extension FocusedValues {
    /// The pull request selected in the main window's list, while the main window is the key
    /// window. Nil while a pull request window is in front, or no pull request is selected.
    @Entry var mainWindowSelectedPullRequest: PullRequest.ID?
}

/// File, Open in New Window (Command-O), for the pull request selected in the main window's
/// list. A menu command acts on the window in front, so it is there only while the main window
/// is: with a pull request window in front, which already shows its pull request, it is
/// disabled.
struct PullRequestWindowCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .newItem) {
            PullRequestWindowMenuItem()
        }
    }
}

private struct PullRequestWindowMenuItem: View {
    @FocusedValue(\.mainWindowSelectedPullRequest) private var selected
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open in New Window") {
            if let selected { openWindow(id: PullRequestWindows.id, value: selected) }
        }
        .keyboardShortcut("o")
        .disabled(selected == nil)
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
        .defaultSize(PullRequestWindowView.defaultSize)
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
            PullRequestWindowView(model: model, pullRequest: pullRequest, windowState: .standard)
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
