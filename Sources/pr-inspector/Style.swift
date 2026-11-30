import AppKit
import PRInspectorCore
import SwiftUI

/// Sizes and colors the windows share. Colors are the system's, so light and dark both
/// work, except for added and removed lines, which have fixed colors of their own.
enum Style {
    static let cornerRadius: CGFloat = 8
    static let body = Font.system(size: 13)
    static let secondary = Font.system(size: 11)

    /// The page behind the cards: the surface tinted a step toward the text color, so cards
    /// stand off it in light and in dark. The system's window colors draw the same as the
    /// surface on this macOS, so the tint is drawn here.
    static var pageBackground: some View {
        ZStack {
            surface
            Color.primary.opacity(0.045)
        }
    }
    /// A card, a header and a list.
    static let surface = Color(nsColor: .textBackgroundColor)
    static let hairline = Color(nsColor: .separatorColor)
    static let added = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.36, green: 0.78, blue: 0.53, alpha: 1)
            : NSColor(srgbRed: 0.16, green: 0.60, blue: 0.38, alpha: 1)
    })
    static let removed = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.98, green: 0.42, blue: 0.42, alpha: 1)
            : NSColor(srgbRed: 0.88, green: 0.24, blue: 0.26, alpha: 1)
    })
    /// Added and removed lines where they are a footnote, as on a row of the list: a softer
    /// green and red, still plainly green and red, but quieter than the row's title and badge.
    static let addedMuted = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.42, green: 0.72, blue: 0.54, alpha: 1)
            : NSColor(srgbRed: 0.28, green: 0.59, blue: 0.43, alpha: 1)
    })
    static let removedMuted = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.83, green: 0.50, blue: 0.50, alpha: 1)
            : NSColor(srgbRed: 0.74, green: 0.38, blue: 0.39, alpha: 1)
    })
}

/// A small rounded tag, such as "needs you" or "owned by @acme/security".
struct Tag: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color == .secondary ? Color.secondary : color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 4).fill(color.opacity(0.14)))
    }
}

/// Whether views are being drawn to a file. Offscreen, a list's selection does not draw, so
/// views draw it themselves.
extension EnvironmentValues {
    @Entry var isRenderingPreview = false
    /// The short names drawn for repositories and people, from `shorthands.json`. None by
    /// default.
    @Entry var shorthands = Shorthands.none
}

extension StatusSentence.Badge.Tone {
    var color: Color {
        switch self {
        case .positive: .green
        case .negative: .red
        case .progress: .blue
        case .attention: .orange
        case .neutral: .secondary
        case .done: .purple
        }
    }
}

/// A status's name in a small filled capsule of its tone's color, such as "Merge conflicts" in
/// red. The words carry the meaning, so color is never the only sign. It is never truncated:
/// whatever sits beside it gives way first.
struct StatusBadge: View {
    let badge: StatusSentence.Badge

    var body: some View {
        let color = badge.tone.color
        Text(badge.name)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(badge.tone == .neutral ? 0.12 : 0.15)))
            .help(badge.meaning)
    }
}

/// Why the action buttons do nothing yet. It reads true whether pull requests come from the
/// mock world or from GitHub: the app reads, and does not write to GitHub yet.
enum ReadOnlyNote {
    static let short = "Read-only for now"
    static let help = "Read-only for now. This version reads pull requests and does not write to GitHub yet."
}
