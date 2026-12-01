import AppKit
import SwiftUI

/// Where the layout workflows find the views they check. A view marked with `layoutProbe(_:)`
/// puts a small AppKit view behind itself, and the probe asks those views for their frames in
/// the window, so a frame is right whichever hosting view in the window it sits in.
///
/// Only `--run-layout-workflows` puts a probe in the environment. Everywhere else, the app and
/// the renders included, there is none, and `layoutProbe(_:)` hands back its view untouched.
@MainActor
final class LayoutProbe {
    /// A marked view: the AppKit view behind it, and for text, the height of one line.
    struct Mark {
        weak var view: NSView?
        var lineHeight: CGFloat?
    }

    private(set) var marks: [String: Mark] = [:]

    func register(_ id: String, view: NSView, lineHeight: CGFloat?) {
        marks[id] = Mark(view: view, lineHeight: lineHeight)
    }

    func unregister(_ id: String, view: NSView) {
        if marks[id]?.view === view { marks[id] = nil }
    }

    /// The text a mark is on, so its lines can be counted: the system font at a size and weight.
    struct Text {
        var size: CGFloat
        var weight: NSFont.Weight

        /// The height of one line.
        var lineHeight: CGFloat {
            NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size, weight: weight))
        }
    }
}

extension EnvironmentValues {
    /// Nil everywhere but in `--run-layout-workflows`.
    @Entry var layoutProbe: LayoutProbe?
}

extension View {
    /// Marks this view for the layout workflows' checks, by `id`, such as `details.title`. Give
    /// text its font's size and weight, so its lines can be counted. Without a probe in the
    /// environment it adds nothing.
    func layoutProbe(_ id: String, text: LayoutProbe.Text? = nil) -> some View {
        modifier(LayoutProbeMark(id: id, text: text))
    }
}

private struct LayoutProbeMark: ViewModifier {
    let id: String
    let text: LayoutProbe.Text?
    @Environment(\.layoutProbe) private var probe

    func body(content: Content) -> some View {
        if let probe {
            content.background(LayoutProbeAnchor(id: id, lineHeight: text?.lineHeight, probe: probe))
        } else {
            content
        }
    }
}

/// The AppKit view behind a marked view, the same size as it.
private struct LayoutProbeAnchor: NSViewRepresentable {
    let id: String
    let lineHeight: CGFloat?
    let probe: LayoutProbe

    func makeNSView(context: Context) -> AnchorView {
        AnchorView(id: id, lineHeight: lineHeight, probe: probe)
    }

    func updateNSView(_ view: AnchorView, context: Context) {}

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        view.probe.unregister(view.id, view: view)
    }

    final class AnchorView: NSView {
        let id: String
        let lineHeight: CGFloat?
        let probe: LayoutProbe

        init(id: String, lineHeight: CGFloat?, probe: LayoutProbe) {
            self.id = id
            self.lineHeight = lineHeight
            self.probe = probe
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                probe.register(id, view: self, lineHeight: lineHeight)
            } else {
                probe.unregister(id, view: self)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
