import Foundation

/// How the pull request window's Changes lens draws a diff: its four basic helpers, and the
/// size and spacing of its code. Each is a setting in `settings.json`, under a key that starts
/// with `diff`, so the lens's own controls, Settings, `pr-inspector-ctl config set` and MCP's
/// `setting_set` all change the same thing (Figma rows F.14, F.16, F.17 and F.18).
public struct DiffSettings: Sendable, Hashable {
    /// Lines that changed only in spaces and tabs show as unchanged, and each file says how many
    /// changed lines that left. Off by default, as on GitHub: in some languages indentation is
    /// meaning, and hiding it is the reader's choice.
    public var hidesWhitespace: Bool
    /// A line where a few words changed shows once, with the removed words struck and the added
    /// ones marked. Off shows the old line above the new one.
    public var marksChangedWords: Bool
    /// Unchanged lines are drawn gray, so the changed ones carry the color. Proposed by the
    /// session and not yet answered by the owner, so it is a switch.
    public var graysUnchangedLines: Bool
    /// Each line's old and new numbers, at its left. Off by default: "I concur" (the owner, on
    /// F.14, 2026-11-30).
    public var showsLineNumbers: Bool
    /// The code's size in points.
    public var codeSize: Int
    /// The room between lines of code.
    public var lineSpacing: DiffLineSpacing

    public static let codeSizeRange = 9...16

    public init(hidesWhitespace: Bool = false, marksChangedWords: Bool = true, graysUnchangedLines: Bool = true,
                showsLineNumbers: Bool = false, codeSize: Int = 11, lineSpacing: DiffLineSpacing = .standard) {
        self.hidesWhitespace = hidesWhitespace
        self.marksChangedWords = marksChangedWords
        self.graysUnchangedLines = graysUnchangedLines
        self.showsLineNumbers = showsLineNumbers
        self.codeSize = codeSize
        self.lineSpacing = lineSpacing
    }

    public static let standard = DiffSettings()

    /// The height of one line of code, in points: the size times the spacing's factor, rounded
    /// up to a whole point so lines stack on whole points.
    public var lineHeight: Double {
        (Double(codeSize) * lineSpacing.factor).rounded(.up)
    }

    /// The options the lines of a diff are worked out with. The others only change how they are
    /// drawn.
    public var layoutOptions: DiffLayout.Options {
        DiffLayout.Options(hidesWhitespace: hidesWhitespace, marksChangedWords: marksChangedWords)
    }
}

/// The room between lines of code in a diff.
public enum DiffLineSpacing: String, Codable, Sendable, Hashable, CaseIterable {
    case compact
    case standard
    case roomy

    public init(from decoder: any Decoder) throws {
        self = try decodeNamedValue(decoder, as: DiffLineSpacing.self)
    }

    public var title: String {
        switch self {
        case .compact: "Compact"
        case .standard: "Standard"
        case .roomy: "Roomy"
        }
    }

    /// A line's height as a multiple of the code's size. Standard at 11 points is the 19-point
    /// line of Figma row F.18.
    public var factor: Double {
        switch self {
        case .compact: 1.4
        case .standard: 1.7
        case .roomy: 2.0
        }
    }
}

extension ConfigurationSettings {
    /// The diff's settings, as one value.
    public var diff: DiffSettings {
        get {
            DiffSettings(hidesWhitespace: diffHidesWhitespace, marksChangedWords: diffMarksChangedWords,
                         graysUnchangedLines: diffGraysUnchangedLines, showsLineNumbers: diffShowsLineNumbers,
                         codeSize: diffCodeSize, lineSpacing: diffLineSpacing)
        }
        set {
            diffHidesWhitespace = newValue.hidesWhitespace
            diffMarksChangedWords = newValue.marksChangedWords
            diffGraysUnchangedLines = newValue.graysUnchangedLines
            diffShowsLineNumbers = newValue.showsLineNumbers
            diffCodeSize = newValue.codeSize
            diffLineSpacing = newValue.lineSpacing
        }
    }
}
