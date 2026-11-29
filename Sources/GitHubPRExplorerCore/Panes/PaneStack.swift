import CoreGraphics
import Foundation

// Ported from `mac-os-agent` (`Sources/MacOSAgentCore/PaneStack.swift`, MAC-31 and MAC-32), where
// Settings sections use the same stack. It is copied, not shared: the two repositories do not
// depend on each other. Only the path model is kept: the window lays the stack out itself
// (`WindowStackRule`).

/// Where a stack of panes is: the items opened above its base, in order.
///
/// A stack shows a base pane, and each entry of the path opens one more pane over the one
/// before it. The path holds only item ids, any number of them. It says nothing about what an
/// id means. On the pull request page the base is the page's blocks, the first entry is a
/// file's diff, and the second a review thread (`PullRequestPane`).
///
/// Depth counts panes above the base: depth 0 is the base alone, and depth 2 is the base with
/// two panes over it, the second of which is on top.
public struct PaneStackPath: Sendable, Equatable, Hashable, CustomStringConvertible {
    /// The opened items, oldest first. `entries[0]` is the item opened from the base.
    public private(set) var entries: [String]

    public init(_ entries: [String] = []) {
        self.entries = entries
    }

    /// How many panes are open above the base.
    public var depth: Int { entries.count }

    /// True when only the base shows.
    public var isAtBase: Bool { entries.isEmpty }

    /// The item whose pane shows at a depth, or nil for the base and for a depth not open.
    public func entry(at depth: Int) -> String? {
        guard depth >= 1, depth <= entries.count else { return nil }
        return entries[depth - 1]
    }

    /// The item opened from the pane at a depth, which that pane marks as open. Nil when nothing
    /// is open from it, as on the top pane.
    public func opened(from depth: Int) -> String? {
        entry(at: depth + 1)
    }

    /// The path up to a depth: what the stack shows when that pane is on top.
    public func prefix(_ depth: Int) -> PaneStackPath {
        PaneStackPath(Array(entries.prefix(max(0, depth))))
    }

    /// Opens an item from the pane at a depth: the panes above that depth close and the item's
    /// pane goes on top. From the top pane this pushes one more pane. From a covered pane it
    /// replaces everything above it.
    public mutating func open(_ id: String, from depth: Int) {
        entries = Array(entries.prefix(max(0, depth))) + [id]
    }

    /// Opens an item from the top pane, one level deeper.
    public mutating func open(_ id: String) {
        open(id, from: depth)
    }

    /// Closes the top pane. Returns false when only the base shows, so there was nothing to
    /// close and the key that asked can mean what it meant before.
    @discardableResult
    public mutating func goBack() -> Bool {
        guard !entries.isEmpty else { return false }
        entries.removeLast()
        return true
    }

    /// Closes every pane above a depth, so the pane at that depth is on top. A depth at or
    /// above the top changes nothing.
    public mutating func goBack(to depth: Int) {
        if depth < entries.count { entries = Array(entries.prefix(max(0, depth))) }
    }

    /// Replaces the whole path, such as to open a thread from the page with its file under it.
    public mutating func replace(with entries: [String]) {
        self.entries = entries
    }

    /// The path as one string, entries joined by `/`.
    public var description: String { entries.joined(separator: "/") }
}
