import AppKit
import PRInspectorCore
import SwiftUI

// What acts on the whole pull request, at the header's right end (Figma row G.4): one split
// button, Approve, whose arrow opens a menu with View on GitHub and Comment, then the sidebar
// toggle. The owner: "possible these actions should all be down one level, just left of the
// sidebar toggle. could also be a split button with big approve and then 'view on github' and
// 'comment' as menu items in the split dropdown".

/// Approve with its menu. Approve and Comment are disabled, as the main window's action buttons
/// are: the app reads pull requests and does not write to GitHub yet, and what the window does
/// after Approve is not decided. View on GitHub works, through the opener in the environment.
///
/// AppKit's segmented control, two segments, because a split button whose big half is disabled
/// while its menu still works is not something SwiftUI's `Menu` or AppKit's `NSComboButton` can
/// draw: each enables or disables the whole control. A segment that shows a menu indicator opens
/// its menu at once on a click.
struct PullRequestWindowApproveButton: View {
    let address: URL
    @Environment(\.gitHubOpener) private var gitHubOpener

    var body: some View {
        PullRequestWindowApproveControl(open: { gitHubOpener.open(address) })
            .fixedSize()
            .accessibilityLabel("Approve and more actions")
    }
}

/// The menu's items, in order, as they read.
enum PullRequestWindowActionMenuItem: CaseIterable {
    case viewOnGitHub
    case comment

    var title: String {
        switch self {
        case .viewOnGitHub: "View on GitHub \u{2197}"
        case .comment: "Comment\u{2026}"
        }
    }

    /// Whether the item does anything yet. Comment writes to GitHub, which the app does not do.
    var isEnabled: Bool { self == .viewOnGitHub }
}

private struct PullRequestWindowApproveControl: NSViewRepresentable {
    let open: () -> Void

    static let approveSegment = 0
    static let menuSegment = 1

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.segmentCount = 2
        control.trackingMode = .momentary
        control.setLabel("Approve", forSegment: Self.approveSegment)
        control.setEnabled(false, forSegment: Self.approveSegment)
        control.setToolTip(ReadOnlyNote.help, forSegment: Self.approveSegment)
        control.setLabel("", forSegment: Self.menuSegment)
        control.setShowsMenuIndicator(true, forSegment: Self.menuSegment)
        control.setToolTip("View on GitHub, or comment", forSegment: Self.menuSegment)
        control.setMenu(context.coordinator.menu, forSegment: Self.menuSegment)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.open = open
    }

    @MainActor
    final class Coordinator: NSObject {
        var open: () -> Void = {}
        let menu = NSMenu()

        override init() {
            super.init()
            menu.autoenablesItems = false
            for item in PullRequestWindowActionMenuItem.allCases {
                let menuItem = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                menuItem.isEnabled = item.isEnabled
                switch item {
                case .viewOnGitHub:
                    menuItem.target = self
                    menuItem.action = #selector(viewOnGitHub)
                    menuItem.toolTip = "Open this pull request on GitHub"
                case .comment:
                    menuItem.toolTip = ReadOnlyNote.help
                }
                menu.addItem(menuItem)
            }
        }

        @objc func viewOnGitHub() { open() }
    }
}

/// A button that shows or hides a region of the window, drawn as the system's sidebar symbols:
/// on while the region shows.
struct PullRequestWindowRegionToggle: View {
    let panel: PullRequestWindowPanel
    let symbol: String
    @Binding var arrangement: PullRequestWindowArrangement

    var body: some View {
        let isShown = Binding(get: { arrangement.draws(panel) },
                              set: { _ in arrangement = arrangement.toggling(panel) })
        Toggle(isOn: isShown) {
            Image(systemName: symbol)
        }
        .toggleStyle(.button)
        .disabled(!arrangement.canToggle(panel))
        .help(help)
        .accessibilityLabel(arrangement.draws(panel) ? "Hide \(panel.title)" : "Show \(panel.title)")
    }

    private var help: String {
        guard arrangement.canToggle(panel) else { return "The Description lens shows the description" }
        return arrangement.draws(panel) ? "Hide \(panel.title)" : "Show \(panel.title)"
    }
}
