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

/// The main window's list, as the File menu sees it while the main window is in front.
struct MainWindowListFocus {
    /// The pull request the model has selected.
    var selected: PullRequest.ID?
    var keyState: PullRequestTableKeyState
    let commands: PullRequestTableCommands

    /// What the list has selected, in its order, or else the model's selection, which may be a
    /// pull request the list does not show now.
    @MainActor var ids: [PullRequest.ID] {
        let selection = commands.selection
        return selection.isEmpty ? [selected].compactMap { $0 } : selection
    }

    /// Whether the list has the keyboard. Only then is Return the key of File, Open in Window,
    /// since a menu item answers its key even while it is disabled, and Return must still reach a
    /// text field, a sheet or a popover.
    var listHasKeyboard: Bool { keyState.windowIsKey && keyState.listIsFirstResponder }

    /// Return opens the selection only while the list has the keyboard.
    var opensInWindow: Bool { selected != nil && listHasKeyboard }

    /// Command-Return, while the main window is key.
    var opensOnGitHub: Bool { selected != nil && keyState.windowIsKey }
}

extension FocusedValues {
    /// The main window's list, while the main window is in front.
    @Entry var mainWindowList: MainWindowListFocus?
    /// The pull request's address on GitHub, while its window is in front.
    @Entry var pullRequestWindowAddress: URL?
}

/// File, Open in Window (Return) and Open on GitHub (Command-Return), as F.12 proposes: the
/// pull requests selected in the main window's list, or the pull request whose window is in
/// front. A menu command acts on the window in front, so Open in Window is disabled while a pull
/// request window is, since that window already shows its pull request. Open in Window has Return
/// for its key only while the list has the keyboard.
struct PullRequestWindowCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            OpenInWindowMenuItem()
            OpenOnGitHubMenuItem(model: model)
        }
    }
}

private struct OpenInWindowMenuItem: View {
    @FocusedValue(\.mainWindowList) private var list
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(PullRequestRowMenuItem.openInWindow.title(count: 1)) {
            for id in list?.ids ?? [] { openWindow(id: PullRequestWindows.id, value: id) }
        }
        // Return only while the list has the keyboard: AppKit's menu takes a key it matches
        // even for an item that is disabled.
        .keyboardShortcut(list?.listHasKeyboard == true ? KeyboardShortcut(.return, modifiers: []) : nil)
        .disabled(!(list?.opensInWindow ?? false))
    }
}

private struct OpenOnGitHubMenuItem: View {
    let model: AppModel
    @FocusedValue(\.mainWindowList) private var list
    @FocusedValue(\.pullRequestWindowAddress) private var windowAddress
    @Environment(\.gitHubOpener) private var gitHubOpener

    var body: some View {
        Button(PullRequestRowMenuItem.openOnGitHub.title(count: 1)) {
            if let windowAddress {
                gitHubOpener.open(windowAddress)
            } else {
                gitHubOpener.open((list?.ids ?? []).compactMap { model.index.pullRequest(id: $0) }.map { GitHubAddress.pullRequest($0.reference) })
            }
        }
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(windowAddress == nil && !(list?.opensOnGitHub ?? false))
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
            .pullRequestWindowTitleBar(windowTitle: PullRequestWindowTitle.missing, title: PullRequestWindowTitle.missing)
        }
    }
}
