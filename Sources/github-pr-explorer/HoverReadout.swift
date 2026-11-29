import AppKit
import GitHubPRExplorerCore
import SwiftUI

// A hover readout: a few styled lines shown while the pointer rests on a view, like a system
// tooltip and unlike a SwiftUI popover, which zooms open and shut each time. It appears and
// goes with no animation, in a borderless panel that never takes focus, never makes the window
// lose key status and lets every click through. The timing and placement rules are in the core
// library (`HoverReadoutTiming`, `HoverReadoutPlacement`).
//
// One readout shows at a time, app-wide. It goes when the pointer leaves, on any click, key or
// scroll, when the window resizes, stops being key or closes, when the app stops being active,
// and when the view it describes leaves the window.

extension View {
    /// Shows `readout` in a hover readout while the pointer rests on this view.
    func hoverReadout<Readout: View>(@ViewBuilder _ readout: @escaping () -> Readout) -> some View {
        modifier(HoverReadoutModifier(readout: { AnyView(readout()) }))
    }
}

private struct HoverReadoutModifier: ViewModifier {
    let readout: () -> AnyView
    @State private var anchor = HoverReadoutAnchor()

    func body(content: Content) -> some View {
        content
            .background(HoverReadoutAnchorView(anchor: anchor))
            .onHover { hovering in
                if hovering {
                    HoverReadoutController.shared.pointerEntered(anchor, readout: readout)
                } else {
                    HoverReadoutController.shared.pointerExited(anchor)
                }
            }
            .onDisappear { HoverReadoutController.shared.anchorWentAway(anchor) }
    }
}

/// The view a readout describes, found through an AppKit view behind it, for its place on the
/// screen and its window.
@MainActor
final class HoverReadoutAnchor {
    weak var view: NSView?
}

private struct HoverReadoutAnchorView: NSViewRepresentable {
    let anchor: HoverReadoutAnchor

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.anchor = anchor
        anchor.view = view
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.anchor = anchor
        anchor.view = view
    }

    /// Takes no clicks, so the row under it is selected as before.
    final class AnchorView: NSView {
        weak var anchor: HoverReadoutAnchor?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil, let anchor {
                HoverReadoutController.shared.anchorWentAway(anchor)
            }
        }
    }
}

/// Shows and hides the one readout.
@MainActor
final class HoverReadoutController {
    static let shared = HoverReadoutController()

    private var timing = HoverReadoutTiming.standard
    /// The anchor whose readout is waiting to show or showing.
    private var current: HoverReadoutAnchor?
    private var pending: Task<Void, Never>?
    private var isShowing = false
    private lazy var panel = HoverReadoutPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var eventMonitor: Any?
    private var observers: [NSObjectProtocol] = []

    func pointerEntered(_ anchor: HoverReadoutAnchor, readout: @escaping () -> AnyView) {
        if let current, current !== anchor { end(pointerLeft: true) }
        guard current == nil, NSApp.isActive, let window = anchor.view?.window, window.isKeyWindow else { return }
        current = anchor
        watch(window)
        let delay = timing.delayBeforeShowing(at: .now)
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.show(anchor, readout: readout)
        }
    }

    func pointerExited(_ anchor: HoverReadoutAnchor) {
        guard current === anchor else { return }
        end(pointerLeft: true)
    }

    func anchorWentAway(_ anchor: HoverReadoutAnchor) {
        guard current === anchor else { return }
        end(pointerLeft: false)
    }

    /// A click, a key, a scroll, or the window or app no longer active.
    func dismiss() {
        guard current != nil else { return }
        end(pointerLeft: false)
    }

    private func show(_ anchor: HoverReadoutAnchor, readout: () -> AnyView) {
        pending = nil
        guard current === anchor, NSApp.isActive, let view = anchor.view, let window = view.window,
              window.isKeyWindow else {
            end(pointerLeft: false)
            return
        }
        let hosting = NSHostingView(rootView: HoverReadoutChrome(content: readout()))
        panel.contentView = hosting
        let size = hosting.fittingSize
        let anchorFrame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? anchorFrame.insetBy(dx: -2000, dy: -2000)
        panel.appearance = window.effectiveAppearance
        panel.setFrame(HoverReadoutPlacement.frame(size: size, below: anchorFrame, within: screen), display: true)
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
        panel.invalidateShadow()
        isShowing = true
    }

    private func end(pointerLeft: Bool) {
        pending?.cancel()
        pending = nil
        if isShowing {
            if pointerLeft { timing.pointerLeftShownReadout(at: .now) } else { timing.dismissed() }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            panel.contentView = nil
            isShowing = false
        } else if !pointerLeft {
            timing.dismissed()
        }
        current = nil
        stopWatching()
    }

    private func watch(_ window: NSWindow) {
        stopWatching()
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        ) { event in
            MainActor.assumeIsolated { HoverReadoutController.shared.dismiss() }
            return event
        }
        let center = NotificationCenter.default
        let dismiss: @Sendable (Notification) -> Void = { _ in
            MainActor.assumeIsolated { HoverReadoutController.shared.dismiss() }
        }
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification,
                     NSWindow.didResizeNotification, NSWindow.willMiniaturizeNotification] {
            observers.append(center.addObserver(forName: name, object: window, queue: .main, using: dismiss))
        }
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification,
                                            object: nil, queue: .main, using: dismiss))
    }

    private func stopWatching() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}

/// A borderless panel that never becomes key or main, never animates, and lets the pointer
/// through to the window under it.
private final class HoverReadoutPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType,
                  defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = true
        becomesKeyOnlyIfNeeded = true
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
    }
}

/// The readout's frame: rounded, on the popover's material, with a hairline edge.
private struct HoverReadoutChrome: View {
    let content: AnyView

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        content
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
            .padding(1)
    }
}
