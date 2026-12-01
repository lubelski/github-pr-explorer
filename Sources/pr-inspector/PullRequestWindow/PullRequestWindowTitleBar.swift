import AppKit
import PRInspectorCore
import SwiftUI

/// The pull request window's title bar: an ordinary title bar with the pull request's
/// title and number centered in it, and Comment and Approve at its right end (Figma row D.7).
///
/// It is the main window's kind of title bar with the pull request named in place of the app,
/// so several open windows can be told apart. The window's title is the same text, for the
/// Window menu and Mission Control. AppKit, for the reason `StandardTitleBar` gives: SwiftUI
/// cannot center a title, or put a view at the end of the bar, without a toolbar. It is its own
/// copy, not a change to `StandardTitleBar`, so the main window's bar cannot change with it.
extension View {
    func pullRequestWindowTitleBar(title: String, @ViewBuilder trailing: () -> some View) -> some View {
        modifier(PullRequestWindowTitleBarModifier(title: title, trailing: AnyView(trailing())))
    }
}

private struct PullRequestWindowTitleBarModifier: ViewModifier {
    let title: String
    let trailing: AnyView

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            // The centered label is the only title drawn.
            .toolbar(removing: .title)
            .background(PullRequestWindowTitleBar(title: title, trailing: trailing))
    }
}

private struct PullRequestWindowTitleBar: NSViewRepresentable {
    let title: String
    let trailing: AnyView

    func makeNSView(context: Context) -> TitleBarView { TitleBarView() }

    func updateNSView(_ view: TitleBarView, context: Context) {
        view.title = title
        view.trailing = trailing
        view.apply()
    }

    final class TitleBarView: NSView {
        var title = ""
        var trailing: AnyView?
        private var label: NSTextField?
        private var trailingHost: NSHostingView<AnyView>?
        private var visibilityObservation: NSKeyValueObservation?

        private static let labelID = NSUserInterfaceItemIdentifier("PullRequestWindowTitleLabel")
        private static let trailingID = NSUserInterfaceItemIdentifier("PullRequestWindowTitleTrailing")

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            visibilityObservation = nil
            if let window {
                // SwiftUI may show the system's title again when the scene updates.
                visibilityObservation = window.observe(\.titleVisibility, options: [.new]) { window, _ in
                    MainActor.assumeIsolated {
                        if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
                    }
                }
            }
            apply()
        }

        func apply() {
            guard let window else { return }
            if window.toolbar != nil { window.toolbar = nil }
            if window.styleMask.contains(.fullSizeContentView) { window.styleMask.remove(.fullSizeContentView) }
            window.titlebarAppearsTransparent = false
            window.titlebarSeparatorStyle = .line
            if window.title != title { window.title = title }
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
            guard let bar = window.standardWindowButton(.closeButton)?.superview else { return }
            placeTrailing(in: bar)
            placeLabel(in: bar, after: window.standardWindowButton(.zoomButton))
        }

        private func placeTrailing(in bar: NSView) {
            guard let trailing else { return }
            if let trailingHost, trailingHost.superview === bar {
                trailingHost.rootView = trailing
                return
            }
            bar.subviews.first { $0.identifier == Self.trailingID }?.removeFromSuperview()
            let host = NSHostingView(rootView: trailing)
            host.identifier = Self.trailingID
            host.translatesAutoresizingMaskIntoConstraints = false
            host.setContentHuggingPriority(.required, for: .horizontal)
            host.setContentCompressionResistancePriority(.required, for: .horizontal)
            bar.addSubview(host)
            NSLayoutConstraint.activate([
                host.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -10),
                host.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            ])
            trailingHost = host
        }

        /// Centered in the bar, and never under the window buttons or the trailing buttons: a
        /// long title is cut short at its end instead, and with too little room to say anything
        /// it is not drawn, since the window's header has the title in full.
        private func placeLabel(in bar: NSView, after zoom: NSButton?) {
            if let label, label.superview === bar {
                if label.stringValue != title { label.stringValue = title }
                return
            }
            bar.subviews.first { $0.identifier == Self.labelID }?.removeFromSuperview()
            let label = TitleLabel(labelWithString: title)
            label.identifier = Self.labelID
            label.font = .titleBarFont(ofSize: NSFont.systemFontSize)
            label.textColor = .secondaryLabelColor
            label.alignment = .center
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            bar.addSubview(label)
            let centered = label.centerXAnchor.constraint(equalTo: bar.centerXAnchor)
            centered.priority = .defaultHigh
            var constraints = [centered, label.centerYAnchor.constraint(equalTo: bar.centerYAnchor)]
            if let zoom {
                constraints.append(label.leadingAnchor.constraint(greaterThanOrEqualTo: zoom.trailingAnchor, constant: 16))
            }
            if let trailingHost, trailingHost.superview === bar {
                constraints.append(label.trailingAnchor.constraint(lessThanOrEqualTo: trailingHost.leadingAnchor, constant: -16))
            } else {
                constraints.append(label.trailingAnchor.constraint(lessThanOrEqualTo: bar.trailingAnchor, constant: -16))
            }
            NSLayoutConstraint.activate(constraints)
            self.label = label
        }
    }
}

/// The title bar's title, which is not drawn when it is too narrow to show more than a word or
/// two, as at the window's least width with the panel buttons beside it.
private final class TitleLabel: NSTextField {
    static let leastWidth: CGFloat = 140

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let tooNarrow = newSize.width < Self.leastWidth && newSize.width < intrinsicContentSize.width
        if isHidden != tooNarrow { isHidden = tooNarrow }
    }
}

/// Open on GitHub, at the start of the pull request window's title bar's buttons (Figma row
/// F.16): the words, then an arrow that says it leaves the app. File, Open on GitHub
/// (Command-Return) does the same while the window is in front.
struct PullRequestWindowOpenOnGitHubButton: View {
    let address: URL
    @Environment(\.gitHubOpener) private var gitHubOpener

    var body: some View {
        Button { gitHubOpener.open(address) } label: {
            HStack(spacing: 3) {
                Text(PullRequestRowMenuItem.openOnGitHub.title(count: 1))
                Image(systemName: "arrow.up.right").imageScale(.small)
            }
        }
        .help("Open this pull request on GitHub")
    }
}
