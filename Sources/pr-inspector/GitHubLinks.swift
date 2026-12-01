import AppKit
import PRInspectorCore
import SwiftUI

// The ways out to GitHub (Figma row F.12), as the app opens them. The addresses are the core
// library's (`GitHubAddress`, `PullRequestAddresses`), built from what the index holds. Opening
// one goes through `GitHubOpener`, which hands it to the system to open in the person's browser:
// the app makes no request of its own, and a view never calls the network.
//
// In the pull request window a plain click opens a link (`GitHubLink`). In a row of the list a
// link takes a Command-click (`listRowLink`), so a stray click cannot send the reader to a
// browser: a plain click still selects the row. Both are proposed in F.12 and not yet answered
// by the owner.

/// The one way the app opens an address on GitHub. The app's is `system`; a check can put
/// another in the environment, so nothing opens.
struct GitHubOpener: Sendable {
    private let handler: @MainActor @Sendable (URL) -> Void

    init(_ handler: @escaping @MainActor @Sendable (URL) -> Void) {
        self.handler = handler
    }

    /// Hands the address to the system, which opens it in the person's browser.
    static var system: GitHubOpener {
        GitHubOpener { NSWorkspace.shared.open($0) }
    }

    @MainActor func open(_ address: URL) { handler(address) }

    @MainActor func open(_ addresses: [URL]) { addresses.forEach(handler) }
}

extension EnvironmentValues {
    @Entry var gitHubOpener: GitHubOpener = .system
}

/// Puts a row's copy commands on the clipboard: one pull request's link, branch name or number,
/// or several, one to a line.
@MainActor
enum PullRequestPasteboard {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

// MARK: - A plain click, in the pull request window

/// Words that open their address on GitHub with a plain click. They keep their look; while the
/// pointer is on them it is a pointing hand and they are underlined.
struct GitHubLink<Label: View>: View {
    let address: URL
    @ViewBuilder let label: () -> Label
    @Environment(\.gitHubOpener) private var opener
    @State private var isPointing = false

    var body: some View {
        Button { opener.open(address) } label: {
            label().underline(isPointing)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isPointing = $0 }
    }
}

// MARK: - A Command-click, in a row of the list

/// A place in a row's cell that is a link: where it is in the cell, and where it leads.
struct ListRowLink: Equatable {
    var frame: CGRect
    var address: URL
}

/// The links in a row's cell, in the order they are drawn, the one on top first. `HostingCell`
/// keeps them, and the table opens the one under a Command-click (`PullRequestTableView`).
struct ListRowLinks: PreferenceKey {
    /// The cell's own coordinates, which are its hosting view's.
    static let space = "listRowLinks"

    static var defaultValue: [ListRowLink] { [] }

    static func reduce(value: inout [ListRowLink], nextValue: () -> [ListRowLink]) {
        value += nextValue()
    }
}

extension View {
    /// Makes this part of a row's cell a link to `address` on GitHub, which a Command-click
    /// opens. It changes nothing drawn, and a plain click still selects the row. Without an
    /// address it is no link.
    func listRowLink(_ address: URL?) -> some View {
        background {
            if let address {
                GeometryReader { proxy in
                    Color.clear.preference(key: ListRowLinks.self,
                                           value: [ListRowLink(frame: proxy.frame(in: .named(ListRowLinks.space)), address: address)])
                }
            }
        }
    }
}
