import Foundation

// A hover readout: a small panel of text shown while the pointer rests on something, such as
// the status badge in the main window's list. It behaves like a system tooltip. It appears and
// goes with no animation, waits a moment before it shows so that running the pointer down the
// list does not leave a trail of them, and shows the next one quickly while the pointer moves
// from one badge to the next. The app shows it; these are the rules it follows.

/// When a hover readout shows.
///
/// - Cold: the pointer comes to rest on a badge with no readout shown recently. It waits
///   `coldDelay`, so a pointer passing over on its way somewhere else shows nothing.
/// - Warm: the pointer left a shown readout less than `warmWindow` ago. The next one waits only
///   `warmDelay`, so moving along a column of badges reads each one, while a quick sweep that
///   crosses a badge in less than `warmDelay` still shows nothing.
///
/// A readout dismissed by a click, a key, scrolling or the window going inactive does not make
/// the next one warm. The user turned to something else.
public struct HoverReadoutTiming: Sendable, Hashable {
    public var coldDelay: TimeInterval
    public var warmDelay: TimeInterval
    public var warmWindow: TimeInterval
    /// When the pointer last left a readout that was showing, or nil.
    public private(set) var lastLeftShownReadout: Date?

    public static let standard = HoverReadoutTiming(coldDelay: 0.5, warmDelay: 0.1, warmWindow: 0.5)

    public init(coldDelay: TimeInterval, warmDelay: TimeInterval, warmWindow: TimeInterval) {
        self.coldDelay = coldDelay
        self.warmDelay = warmDelay
        self.warmWindow = warmWindow
    }

    /// How long to wait, from `now`, before showing a readout the pointer just came to.
    public func delayBeforeShowing(at now: Date) -> TimeInterval {
        guard let left = lastLeftShownReadout else { return coldDelay }
        let since = now.timeIntervalSince(left)
        return since >= 0 && since < warmWindow ? warmDelay : coldDelay
    }

    /// The pointer left a readout that was showing.
    public mutating func pointerLeftShownReadout(at now: Date) {
        lastLeftShownReadout = now
    }

    /// The readout was dismissed by something other than the pointer leaving.
    public mutating func dismissed() {
        lastLeftShownReadout = nil
    }
}

/// Where a hover readout goes: centred below the thing it describes, with a small gap, moved
/// sideways to stay on the screen, and above it when there is no room below.
///
/// Rectangles are in screen coordinates with the origin at the bottom left, as AppKit has them.
public enum HoverReadoutPlacement {
    public static let gap: CGFloat = 4

    public static func frame(size: CGSize, below anchor: CGRect, within screen: CGRect) -> CGRect {
        var x = anchor.midX - size.width / 2
        x = min(x, screen.maxX - size.width)
        x = max(x, screen.minX)
        var y = anchor.minY - gap - size.height
        if y < screen.minY {
            let above = anchor.maxY + gap
            y = above + size.height <= screen.maxY ? above : screen.minY
        }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
