import AppKit
import GitHubPRExplorerCore
import SwiftUI

// The `pullRequestWindow` experiment: how the rest of the app opens a pull request's window.
// The seams call only what is here, and with the switch off the opener is nil, so a row of the
// list and the menus behave as they did. See `planning/experiments/pullRequestWindow.md`.

/// Opens pull requests in windows of their own. Present in the environment only while the
/// `pullRequestWindow` switch is on.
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
    /// row the keys are on that is not selected still selects it, as it does with the switch off.
    func opensOnReturn(cursor: String?, selected: String?) -> Bool {
        guard let cursor, cursor == selected, case .pullRequest(let id)? = WindowPane(entry: cursor) else { return false }
        open(id)
        return true
    }
}

extension EnvironmentValues {
    /// Nil unless the `pullRequestWindow` switch is on.
    @Entry var pullRequestWindowOpener: PullRequestWindowOpener?
}

extension View {
    /// Puts the opener in the environment while the switch is on, and nil while it is off.
    func pullRequestWindowOpening(isOn: Bool) -> some View {
        modifier(PullRequestWindowOpening(isOn: isOn))
    }
}

private struct PullRequestWindowOpening: ViewModifier {
    let isOn: Bool
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        let openWindow = openWindow
        content.environment(\.pullRequestWindowOpener, isOn
            ? PullRequestWindowOpener { openWindow(id: PullRequestWindows.id, value: $0) }
            : nil)
    }
}

/// File, Open in New Window, for the pull request selected in the main window's list. While the
/// switch is off the group is empty, so the menu is as it was.
struct PullRequestWindowCommands: Commands {
    let model: AppModel
    let isOn: Bool

    var body: some Commands {
        CommandGroup(after: .newItem) {
            if isOn {
                PullRequestWindowMenuItem(model: model)
            }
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
/// restored at launch, so with the switch off none can appear.
struct PullRequestWindows: Scene {
    static let id = "pull-request"

    let model: AppModel
    let isOn: Bool

    var body: some Scene {
        WindowGroup(id: Self.id, for: PullRequest.ID.self) { $id in
            PullRequestWindowRoot(model: model, id: id, isOn: isOn)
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
    let isOn: Bool

    var body: some View {
        if isOn, let id, let pullRequest = model.index.pullRequest(id: id) {
            PullRequestWindowView(model: model, pullRequest: pullRequest)
        } else {
            ContentUnavailableView {
                Label(isOn ? "Pull Request Not Found" : "Pull Request Windows Are Off", systemImage: "macwindow")
            } description: {
                Text(isOn
                     ? "This pull request is no longer in the list of pull requests on this Mac."
                     : "Turn on \u{201C}\(Experiment.pullRequestWindow.title)\u{201D} in Settings, Experiments to read a pull request here.")
            }
            .frame(minWidth: 480, minHeight: 320)
            .pullRequestWindowTitleBar(title: PullRequestWindowTitle.missing) { EmptyView() }
        }
    }
}
