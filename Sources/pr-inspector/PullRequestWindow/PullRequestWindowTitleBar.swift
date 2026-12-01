import AppKit
import PRInspectorCore
import SwiftUI

/// The pull request window's title bar: an ordinary title bar with only the pull request in it,
/// centered: its repository and number, light, then its title (Figma rows G.3 and G.4). The
/// title bar's scope is the whole pull request, and what acts on it is one level down, at the
/// header's right end. The repository and number are the header's small light type, the title
/// its weight, so the header itself starts at the branch.
///
/// It is the main window's kind of title bar with the pull request named in place of the app,
/// so several open windows can be told apart. The window's title is `windowTitle`, for the
/// Window menu and Mission Control. AppKit, for the reason `StandardTitleBar` gives: SwiftUI
/// cannot center a title without a toolbar. It is its own copy, not a change to
/// `StandardTitleBar`, so the main window's bar cannot change with it.
extension View {
    /// `reference` is drawn light before `title`, as "acme/api #4826"; nil draws the title alone.
    func pullRequestWindowTitleBar(windowTitle: String, reference: String? = nil, title: String) -> some View {
        modifier(PullRequestWindowTitleBarModifier(windowTitle: windowTitle, reference: reference, title: title))
    }
}

private struct PullRequestWindowTitleBarModifier: ViewModifier {
    let windowTitle: String
    let reference: String?
    let title: String

    func body(content: Content) -> some View {
        content
            .navigationTitle(windowTitle)
            // The centered label is the only title drawn.
            .toolbar(removing: .title)
            .background(PullRequestWindowTitleBar(windowTitle: windowTitle, reference: reference, title: title))
    }
}

private struct PullRequestWindowTitleBar: NSViewRepresentable {
    let windowTitle: String
    let reference: String?
    let title: String

    func makeNSView(context: Context) -> TitleBarView { TitleBarView() }

    func updateNSView(_ view: TitleBarView, context: Context) {
        view.windowTitle = windowTitle
        view.label = PullRequestWindowTitleBarLabel(reference: reference, title: title)
        view.apply()
    }

    final class TitleBarView: NSView {
        var windowTitle = ""
        var label = PullRequestWindowTitleBarLabel(reference: nil, title: "")
        private var field: NSTextField?
        private var visibilityObservation: NSKeyValueObservation?

        private static let labelID = NSUserInterfaceItemIdentifier("PullRequestWindowTitleLabel")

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
            if window.title != windowTitle { window.title = windowTitle }
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
            guard let bar = window.standardWindowButton(.closeButton)?.superview else { return }
            placeLabel(in: bar, after: window.standardWindowButton(.zoomButton))
        }

        /// Centered in the bar, and never under the window buttons: a long title is cut short
        /// at its end instead, and with too little room to say anything it is not drawn.
        private func placeLabel(in bar: NSView, after zoom: NSButton?) {
            let text = label.attributedText
            if let field, field.superview === bar {
                if field.attributedStringValue != text { field.attributedStringValue = text }
                field.toolTip = label.title
                return
            }
            bar.subviews.first { $0.identifier == Self.labelID }?.removeFromSuperview()
            let field = TitleLabel(labelWithAttributedString: text)
            field.identifier = Self.labelID
            field.alignment = .center
            field.lineBreakMode = .byTruncatingTail
            field.maximumNumberOfLines = 1
            field.toolTip = label.title
            field.translatesAutoresizingMaskIntoConstraints = false
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            bar.addSubview(field)
            let centered = field.centerXAnchor.constraint(equalTo: bar.centerXAnchor)
            centered.priority = .defaultHigh
            var constraints = [centered, field.centerYAnchor.constraint(equalTo: bar.centerYAnchor)]
            if let zoom {
                constraints.append(field.leadingAnchor.constraint(greaterThanOrEqualTo: zoom.trailingAnchor, constant: 16))
            }
            constraints.append(field.trailingAnchor.constraint(lessThanOrEqualTo: bar.trailingAnchor, constant: -16))
            NSLayoutConstraint.activate(constraints)
            self.field = field
        }
    }
}

/// What the title bar draws: the repository and number in the header's small light type, then
/// the title in the header's weight, on one line.
struct PullRequestWindowTitleBarLabel: Equatable {
    let reference: String?
    let title: String

    static let referenceSize: CGFloat = 11.5
    static let titleSize: CGFloat = NSFont.systemFontSize

    var attributedText: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let text = NSMutableAttributedString()
        if let reference {
            text.append(NSAttributedString(string: reference + "  ", attributes: [
                .font: NSFont.systemFont(ofSize: Self.referenceSize),
                .foregroundColor: NSColor.secondaryLabelColor,
                // Sits on the title's baseline, as the header's small type did beside it.
                .baselineOffset: 0.5,
            ]))
        }
        text.append(NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: Self.titleSize, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
        ]))
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        return text
    }
}

/// The title bar's title, which is not drawn when it is too narrow to show more than a word or
/// two.
private final class TitleLabel: NSTextField {
    static let leastWidth: CGFloat = 140

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let tooNarrow = newSize.width < Self.leastWidth && newSize.width < intrinsicContentSize.width
        if isHidden != tooNarrow { isHidden = tooNarrow }
    }
}
