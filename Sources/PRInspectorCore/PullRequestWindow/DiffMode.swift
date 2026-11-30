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

extension DiffMode {
    /// What a pull request window opens in when nothing was chosen before.
    public static let firstChoice = DiffMode.sideBySide

    /// The `UserDefaults` key for the mode last chosen in any pull request window. It is window
    /// state, not configuration: a new window opens in it, and a window already open keeps its own.
    public static let rememberedKey = "PullRequestWindow.diffMode"

    /// The mode last chosen, or `firstChoice` when none was, or what is kept cannot be read.
    public static func remembered(in windowState: UserDefaults) -> DiffMode {
        windowState.string(forKey: rememberedKey).flatMap(DiffMode.init(rawValue:)) ?? firstChoice
    }

    /// Keeps this mode for the next window.
    public func remember(in windowState: UserDefaults) {
        windowState.set(rawValue, forKey: Self.rememberedKey)
    }
}
