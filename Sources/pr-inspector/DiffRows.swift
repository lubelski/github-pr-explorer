import AppKit
import PRInspectorCore
import SwiftUI

// A diff's lines, inline or side by side, as the pull request window's Changes lens draws them,
// and their colors and sizes (Figma rows F.14, F.16, F.17 and F.18). The lines themselves are
// worked out in the core library (`DiffLayout`); here they are only drawn.

/// "+48 −12", or "binary".
struct FileCounts: View {
    let file: ChangedFile

    var body: some View {
        if file.isBinary {
            Text("binary").foregroundStyle(.secondary)
        } else {
            HStack(spacing: 4) {
                Text(verbatim: "+\(file.additions)").foregroundStyle(Style.added)
                Text(verbatim: "−\(file.deletions)").foregroundStyle(Style.removed)
            }
            .monospacedDigit()
        }
    }
}

/// The sizes of a diff's lines, from the diff's settings. Every line is the same height, so
/// nothing is measured per line.
struct DiffRowMetrics {
    let settings: DiffSettings

    var codeSize: CGFloat { CGFloat(settings.codeSize) }
    var font: Font { .system(size: codeSize, design: .monospaced) }
    var rowHeight: CGFloat { CGFloat(settings.lineHeight) }
    /// Room for a five-digit line number in the code's size.
    var numberWidth: CGFloat { (codeSize * 3.2).rounded(.up) + 4 }

    /// The column the rail is drawn in, at the line's left. The code starts after it, 22 points
    /// in, as F.18 draws it.
    static let railColumn: CGFloat = 16
    static let railInset: CGFloat = 8
    static let railWidth: CGFloat = 3
    static let codeInset: CGFloat = 6
    static let markerWidth: CGFloat = 12
}

extension EnvironmentValues {
    /// How the Changes lens draws its diff. The standard settings by default.
    @Entry var diffSettings = DiffSettings.standard
}

/// A line's code, moved left by the horizontal scroll and clipped to its column.
struct ScrolledCode: View {
    let text: Text
    let shift: CGFloat

    var body: some View {
        // The code is an overlay, so a line longer than its column never widens the row.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                text
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: -shift)
            }
            .clipped()
    }
}

/// The colors a diff is drawn in. In light they are the hex values of Figma row F.18, which the
/// owner chose: "the red from B but the green from A" (2026-11-30). Dark was not drawn; its
/// values are the session's, the same hues lifted to read on a dark ground.
enum DiffColors {
    static func color(light: UInt32, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark, alpha: darkAlpha) : rgb(light)
        })
    }

    static func rgb(_ value: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    // The rail: a line where words changed, a line removed, a line added.
    static let railChanged = color(light: 0xC69707, dark: 0xD9A82A)
    static let railRemoved = color(light: 0xC24E3D, dark: 0xE2685A)
    static let railAdded = color(light: 0x388D62, dark: 0x4DB37F)

    /// The soft flat ground of a block removed or added whole: "can we try even softer on the
    /// background?" (the owner, on F.16).
    static let groundRemoved = color(light: 0xFEF9F9, dark: 0xE2685A, darkAlpha: 0.065)
    static let groundAdded = color(light: 0xF9FCFA, dark: 0x4DB37F, darkAlpha: 0.06)

    /// The text of a removed or added line, and of the words marked in a changed one:
    /// `#a32a22` and `#1f5a37`.
    static let textRemoved = color(light: 0xA32A22, dark: 0xF2998E)
    static let textAdded = color(light: 0x1F5A37, dark: 0x8AD3A8)

    /// Behind the words marked in a changed line.
    static let wordRemoved = color(light: 0xFBE9E6, dark: 0xE2685A, darkAlpha: 0.26)
    static let wordAdded = color(light: 0xE2F2E8, dark: 0x4DB37F, darkAlpha: 0.24)

    static let hunkHeader = Color.primary.opacity(0.035)
    static let filler = Color.primary.opacity(0.025)

    static func rail(_ rail: DiffRail) -> Color {
        switch rail {
        case .changed: railChanged
        case .removed: railRemoved
        case .added: railAdded
        }
    }

    static func ground(_ kind: DiffLine.Kind) -> Color {
        switch kind {
        case .removed: groundRemoved
        case .added: groundAdded
        case .hunkHeader: hunkHeader
        case .unchanged, .whitespaceOnly, .changed: .clear
        }
    }

    // Coloring by language.
    static let keyword = Color(nsColor: .systemPurple)
    static let string = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.98, green: 0.62, blue: 0.38, alpha: 1)
            : NSColor(srgbRed: 0.70, green: 0.30, blue: 0.05, alpha: 1)
    })
    static let number = Color(nsColor: .systemBlue)
    static let comment = Color.secondary

    /// Unchanged lines, when they are gray: the text a step lighter than secondary, and the
    /// language's colors faded with it, so the code keeps its shape.
    static let grayText = Color.primary.opacity(0.42)
    static let grayOpacity = 0.5

    static func syntax(_ kind: SyntaxTint.Kind) -> Color {
        switch kind {
        case .keyword: keyword
        case .string: string
        case .number: number
        case .comment: comment
        }
    }

    /// A line's code, colored by language. `base` colors the plain text: nil for the text color,
    /// or gray for an unchanged line, with the language's colors faded to match.
    static func code(_ text: String, language: SyntaxTint.Language, base: Color?, faded: Bool = false) -> AttributedString {
        var attributed = AttributedString()
        for run in SyntaxTint.runs(text, language: language) {
            var part = AttributedString(run.text)
            if let kind = run.kind {
                part.foregroundColor = faded ? syntax(kind).opacity(grayOpacity) : syntax(kind)
            } else if let base {
                part.foregroundColor = base
            }
            attributed.append(part)
        }
        return attributed
    }

    /// A line of a block removed or added whole, all in the line's red or green, as F.18 draws
    /// it. The language's colors are left out: an orange string in a green block read as removed.
    static func whole(_ text: String, color: Color) -> AttributedString {
        var attributed = AttributedString(text)
        attributed.foregroundColor = color
        return attributed
    }

    /// A changed line's words: the kept ones colored by language, the removed ones red and
    /// struck on their own ground, the added ones green on theirs. `textIsOld` says whether the
    /// line's text is the old line's, as on the left of side by side, so the removed words are
    /// part of it, or the new line's. A change of only spaces is not marked: the line shows its
    /// own spaces, the new line's inline.
    static func words(_ runs: [WordDiff.Run], text: String, textIsOld: Bool, language: SyntaxTint.Language) -> AttributedString {
        // The language's color for each character of the line's text.
        var kinds: [SyntaxTint.Kind?] = []
        kinds.reserveCapacity(text.count)
        for run in SyntaxTint.runs(text, language: language) {
            kinds.append(contentsOf: Array(repeating: run.kind, count: run.text.count))
        }
        var attributed = AttributedString()
        var position = 0
        for run in runs {
            if run.kind != .same, run.isWhitespace {
                // Spaces that changed: drawn plain, from this line's own side.
                if (run.kind == .removed) == textIsOld {
                    attributed.append(AttributedString(run.text))
                    position += run.text.count
                }
                continue
            }
            switch run.kind {
            case .same:
                attributed.append(tinted(run.text, from: position, kinds: kinds))
                position += run.text.count
            case .removed:
                var part = AttributedString(run.text)
                part.foregroundColor = textRemoved
                part.backgroundColor = wordRemoved
                part.strikethroughStyle = Text.LineStyle(pattern: .solid, color: textRemoved.opacity(0.7))
                attributed.append(part)
                if textIsOld { position += run.text.count }
            case .added:
                var part = AttributedString(run.text)
                part.foregroundColor = textAdded
                part.backgroundColor = wordAdded
                attributed.append(part)
                if !textIsOld { position += run.text.count }
            }
        }
        return attributed
    }

    /// Text kept in a changed line, colored by the language's kinds from `position` on.
    private static func tinted(_ text: String, from position: Int, kinds: [SyntaxTint.Kind?]) -> AttributedString {
        var attributed = AttributedString()
        var current = ""
        var currentKind: SyntaxTint.Kind?
        func flush() {
            guard !current.isEmpty else { return }
            var part = AttributedString(current)
            if let currentKind { part.foregroundColor = syntax(currentKind) }
            attributed.append(part)
            current = ""
        }
        for (offset, character) in text.enumerated() {
            let kind = position + offset < kinds.count ? kinds[position + offset] : nil
            if kind != currentKind { flush(); currentKind = kind }
            current.append(character)
        }
        flush()
        return attributed
    }

    /// The code of one line as it is drawn.
    static func text(of line: DiffLine, language: SyntaxTint.Language, textIsOld: Bool, graysUnchanged: Bool) -> Text {
        var code: AttributedString
        switch line.kind {
        case .unchanged, .whitespaceOnly, .hunkHeader:
            code = graysUnchanged ? Self.code(line.text, language: language, base: grayText, faded: true)
                : Self.code(line.text, language: language, base: nil)
        case .removed:
            code = whole(line.text, color: textRemoved)
        case .added:
            code = whole(line.text, color: textAdded)
        case .changed:
            code = line.words.map { words($0, text: line.text, textIsOld: textIsOld, language: language) }
                ?? Self.code(line.text, language: language, base: nil)
        }
        if line.hasNoNewlineAtEnd {
            var note = AttributedString("  ⊘ no newline at end of file")
            note.foregroundColor = .secondary
            code.append(note)
        }
        return Text(code)
    }
}

/// The small "1 thread · Ada Park" marker at the end of a line: how many review threads are on
/// it, and who started the first. It is a marker only. The window does not show the threads.
struct DiffThreadMarkerLabel: View {
    let marker: DiffThreadMarker
    @Environment(\.shorthands) private var shorthands

    var body: some View {
        Text(marker.label(using: shorthands))
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(Color.accentColor.opacity(0.13)))
            // Opaque underneath, so a long line running under the marker does not show through.
            .background(Capsule().fill(Style.surface))
            .help(marker.help)
            .padding(.trailing, 10)
    }
}

/// The rail at a changed line's left: amber where words changed, red where a line was removed,
/// green where one was added. Each line draws its piece the full height of the line, so a run
/// of changed lines has one unbroken rail, rounded only at its ends: "contiguous when sequential
/// will be easier on the eyes" (the owner, on F.16).
struct DiffRailMark: View {
    let line: DiffLine

    var body: some View {
        ZStack(alignment: .leading) {
            Color.clear
            if let rail = line.rail {
                let radius = DiffRowMetrics.railWidth / 2
                UnevenRoundedRectangle(topLeadingRadius: line.startsRail ? radius : 0,
                                       bottomLeadingRadius: line.endsRail ? radius : 0,
                                       bottomTrailingRadius: line.endsRail ? radius : 0,
                                       topTrailingRadius: line.startsRail ? radius : 0)
                    .fill(DiffColors.rail(rail))
                    .frame(width: DiffRowMetrics.railWidth)
                    .padding(.leading, DiffRowMetrics.railInset)
            }
        }
        .frame(width: DiffRowMetrics.railColumn)
    }
}

/// One column's line: the rail, the line numbers when they show, and the code, on the line's
/// ground. Inline, `numbers` holds the old and the new number; side by side, the side's own.
struct DiffLineContent: View {
    let line: DiffLine
    let numbers: [Int?]
    let language: SyntaxTint.Language
    let textIsOld: Bool
    let showsThread: Bool
    let shift: CGFloat
    @Environment(\.diffSettings) private var settings
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let metrics = DiffRowMetrics(settings: settings)
        HStack(spacing: 0) {
            DiffRailMark(line: line)
            if settings.showsLineNumbers {
                ForEach(Array(numbers.enumerated()), id: \.offset) { _, number in
                    Text(number.map(String.init) ?? "")
                        .foregroundStyle(.tertiary)
                        .frame(width: metrics.numberWidth, alignment: .trailing)
                }
            }
            // The color is the sign of what happened to a line. With the system set to
            // differentiate without color, the symbol shows beside it.
            if differentiateWithoutColor {
                Text(verbatim: line.marker)
                    .foregroundStyle(line.rail.map(DiffColors.rail) ?? .secondary)
                    .frame(width: DiffRowMetrics.markerWidth)
                    .padding(.leading, settings.showsLineNumbers ? 4 : 0)
            }
            ScrolledCode(text: DiffColors.text(of: line, language: language, textIsOld: textIsOld,
                                               graysUnchanged: settings.graysUnchangedLines),
                         shift: shift)
                .padding(.leading, settings.showsLineNumbers ? 10 : DiffRowMetrics.codeInset)
        }
        .frame(maxHeight: .infinity)
        .background(DiffColors.ground(line.kind))
        .overlay(alignment: .trailing) {
            if showsThread, let marker = line.threads {
                DiffThreadMarkerLabel(marker: marker)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([line.spokenKind, line.text].compactMap { $0 }.joined(separator: ": "))
    }
}

struct InlineDiffRow: View {
    let line: DiffLine
    let language: SyntaxTint.Language
    let shift: CGFloat

    var body: some View {
        if line.kind == .hunkHeader {
            Text(verbatim: line.text)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.leading, DiffRowMetrics.railColumn + DiffRowMetrics.codeInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(DiffColors.hunkHeader)
        } else {
            DiffLineContent(line: line, numbers: [line.oldLineNumber, line.newLineNumber], language: language,
                            textIsOld: false, showsThread: true, shift: shift)
        }
    }
}

struct SideBySideDiffRow: View {
    let row: DiffSideRow
    let half: CGFloat
    let language: SyntaxTint.Language
    let shift: CGFloat

    var body: some View {
        if let hunk = row.hunk {
            HStack(spacing: 0) {
                Text("Old · \(hunk.oldRange)")
                    .padding(.leading, DiffRowMetrics.railColumn + DiffRowMetrics.codeInset)
                    .frame(width: half, alignment: .leading)
                Divider()
                Text("New · \(hunk.newRange)\(hunk.section.isEmpty ? "" : "  \(hunk.section)")")
                    .padding(.leading, DiffRowMetrics.railColumn + DiffRowMetrics.codeInset)
                    .frame(width: half, alignment: .leading)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxHeight: .infinity)
            .background(DiffColors.hunkHeader)
        } else {
            HStack(spacing: 0) {
                side(row.left, number: row.left?.oldLineNumber, isOld: true)
                Divider()
                side(row.right, number: row.right?.newLineNumber, isOld: false)
            }
        }
    }

    @ViewBuilder private func side(_ line: DiffLine?, number: Int?, isOld: Bool) -> some View {
        if let line {
            // An unchanged line's thread shows once, on the new side.
            let isShared = line.kind == .unchanged || line.kind == .whitespaceOnly
            DiffLineContent(line: line, numbers: [number], language: language, textIsOld: isOld,
                            showsThread: !(isOld && isShared), shift: shift)
                .frame(width: half)
        } else {
            // Filler where this side has no line.
            DiffColors.filler
                .frame(width: half)
                .frame(maxHeight: .infinity)
        }
    }
}
