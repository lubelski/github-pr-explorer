import AppKit
import GitHubPRExplorerCore
import SwiftUI

// A diff's rows, inline or side by side, as the pull request window draws them, and their
// colors and sizes.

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

/// The sizes of a diff's rows. Every row is the same height, so nothing is measured per row.
enum DiffRowMetrics {
    static let font = Font.system(size: 12, design: .monospaced)
    static let rowHeight: CGFloat = 19
    static let numberWidth: CGFloat = 40
    static let markerWidth: CGFloat = 16
}

/// A line's code, moved left by the horizontal scroll and clipped to its column.
struct ScrolledCode: View {
    let text: String
    let language: SyntaxTint.Language
    let shift: CGFloat

    var body: some View {
        // The code is an overlay, so a line longer than its column never widens the row.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                DiffColors.code(text, language: language)
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: -shift)
            }
            .clipped()
    }
}

/// A thin bar at the start of the line whose thread is open in the pane beside it.
struct OpenThreadBar: View {
    var body: some View {
        Rectangle().fill(Color.accentColor).frame(width: 3)
    }
}

/// The colors a diff line is drawn in. A removed or added line is always marked with its symbol
/// too, so the color is never the only sign.
enum DiffColors {
    static func background(_ kind: DiffRow.Kind) -> Color {
        switch kind {
        case .added: Style.added.opacity(0.13)
        case .removed: Style.removed.opacity(0.12)
        case .hunkHeader: Color.primary.opacity(0.045)
        case .context: .clear
        }
    }

    static func gutter(_ kind: DiffRow.Kind) -> Color {
        switch kind {
        case .added: Style.added.opacity(0.08)
        case .removed: Style.removed.opacity(0.08)
        case .hunkHeader, .context: .clear
        }
    }

    static func marker(_ kind: DiffRow.Kind) -> Color {
        switch kind {
        case .added: Style.added
        case .removed: Style.removed
        case .hunkHeader, .context: .secondary
        }
    }

    static let keyword = Color(nsColor: .systemPurple)
    static let string = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.98, green: 0.62, blue: 0.38, alpha: 1)
            : NSColor(srgbRed: 0.70, green: 0.30, blue: 0.05, alpha: 1)
    })
    static let number = Color(nsColor: .systemBlue)
    static let comment = Color.secondary

    /// A line of code with best-effort tinting.
    static func code(_ text: String, language: SyntaxTint.Language) -> Text {
        guard language != .plain else { return Text(verbatim: text) }
        var attributed = AttributedString()
        for run in SyntaxTint.runs(text, language: language) {
            var part = AttributedString(run.text)
            switch run.kind {
            case .keyword: part.foregroundColor = keyword
            case .string: part.foregroundColor = string
            case .number: part.foregroundColor = number
            case .comment: part.foregroundColor = comment
            case nil: break
            }
            attributed.append(part)
        }
        return Text(attributed)
    }
}

/// The small "1 thread · Ada Park" marker at the end of a line. It opens the line's first thread.
struct ThreadMarkerButton: View {
    let marker: DiffThreadMarker
    let isOpen: Bool
    let open: (String) -> Void
    @Environment(\.shorthands) private var shorthands

    var body: some View {
        Button { if let first = marker.threadIDs.first { open(first) } } label: {
            Text(marker.label(using: shorthands))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOpen ? Color.white : Color.accentColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(isOpen ? Color.accentColor : Color.accentColor.opacity(0.13)))
                // Opaque underneath, so a long line running under the marker does not show through.
                .background(Capsule().fill(Style.surface))
        }
        .buttonStyle(.plain)
        .help("Open the thread on this line")
        .padding(.trailing, 10)
    }
}

struct InlineDiffRow: View {
    let row: DiffRow
    let language: SyntaxTint.Language
    let shift: CGFloat
    let openThreadID: String?
    let openThread: (String) -> Void

    var body: some View {
        if row.kind == .hunkHeader {
            Text(verbatim: row.text)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.leading, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(DiffColors.background(.hunkHeader))
        } else {
            let isOpen = row.threads.map { marker in openThreadID.map(marker.threadIDs.contains) ?? false } ?? false
            HStack(spacing: 0) {
                number(row.oldLineNumber)
                number(row.newLineNumber)
                Text(verbatim: row.marker)
                    .foregroundStyle(DiffColors.marker(row.kind))
                    .frame(width: DiffRowMetrics.markerWidth)
                    .padding(.leading, 6)
                ScrolledCode(text: row.text + (row.hasNoNewlineAtEnd ? "  ⊘ no newline at end of file" : ""),
                             language: language, shift: shift)
            }
            .frame(maxHeight: .infinity)
            .background(DiffColors.background(row.kind))
            .overlay(alignment: .leading) { if isOpen { OpenThreadBar() } }
            .overlay(alignment: .trailing) {
                if let marker = row.threads {
                    ThreadMarkerButton(marker: marker, isOpen: isOpen, open: openThread)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func number(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .foregroundStyle(.tertiary)
            .frame(width: DiffRowMetrics.numberWidth, alignment: .trailing)
            .frame(maxHeight: .infinity)
            .background(DiffColors.gutter(row.kind))
    }
}

struct SideBySideDiffRow: View {
    let row: SideBySideRow
    let half: CGFloat
    let language: SyntaxTint.Language
    let shift: CGFloat
    let openThreadID: String?
    let openThread: (String) -> Void

    var body: some View {
        if let hunk = row.hunk {
            HStack(spacing: 0) {
                Text("Old · \(hunk.oldRange)")
                    .padding(.leading, 14)
                    .frame(width: half, alignment: .leading)
                Divider()
                Text("New · \(hunk.newRange)\(hunk.section.isEmpty ? "" : "  \(hunk.section)")")
                    .padding(.leading, 14)
                    .frame(width: half, alignment: .leading)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxHeight: .infinity)
            .background(DiffColors.background(.hunkHeader))
        } else {
            HStack(spacing: 0) {
                side(row.left, number: row.left?.oldLineNumber, isOld: true)
                Divider()
                side(row.right, number: row.right?.newLineNumber, isOld: false)
            }
        }
    }

    @ViewBuilder private func side(_ line: DiffRow?, number: Int?, isOld: Bool) -> some View {
        if let line {
            // A context line's thread shows once, on the new side.
            let marker = isOld && line.kind == .context ? nil : line.threads
            let isOpen = marker.map { marker in openThreadID.map(marker.threadIDs.contains) ?? false } ?? false
            HStack(spacing: 0) {
                Text(number.map(String.init) ?? "")
                    .foregroundStyle(.tertiary)
                    .frame(width: DiffRowMetrics.numberWidth, alignment: .trailing)
                Text(verbatim: line.marker)
                    .foregroundStyle(DiffColors.marker(line.kind))
                    .frame(width: DiffRowMetrics.markerWidth)
                    .padding(.leading, 4)
                ScrolledCode(text: line.text, language: language, shift: shift)
            }
            .frame(width: half)
            .frame(maxHeight: .infinity)
            .background(DiffColors.background(line.kind))
            .overlay(alignment: .leading) { if isOpen { OpenThreadBar() } }
            .overlay(alignment: .trailing) {
                if let marker {
                    ThreadMarkerButton(marker: marker, isOpen: isOpen, open: openThread)
                }
            }
        } else {
            // Filler where this side has no line.
            Color.primary.opacity(0.035)
                .frame(width: half)
                .frame(maxHeight: .infinity)
        }
    }
}
