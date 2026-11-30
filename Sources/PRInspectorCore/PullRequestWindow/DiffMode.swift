import Foundation

/// How a diff is drawn.
public enum DiffMode: String, Codable, Sendable, Hashable, CaseIterable {
    /// One column, removed lines above the added lines that replace them.
    case inline
    /// The old file on the left and the new on the right, line against line.
    case sideBySide

    public var title: String {
        switch self {
        case .inline: "Inline"
        case .sideBySide: "Side by side"
        }
    }
}
