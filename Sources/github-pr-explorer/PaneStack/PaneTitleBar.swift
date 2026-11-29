import GitHubPRExplorerCore
import SwiftUI

/// The title bar across the top of every pane above the navigation list
/// (`planning/window-principles.md`, "The title bar"). The base navigation list has none, since
/// it does not slide.
///
/// - Muted: small secondary text on the pane's own background, a hairline under it, about 28
///   points tall, so it names the pane and stays out of the way of the content.
/// - At the leading end, where sheets can lie on one another (the `paneStackWindow`
///   experiment), a very faint grip, then the title, left justified, so both sit inside the
///   least a covered pane shows (48 points) as far as that allows. Where they cannot, there is
///   no grip and the title sits at the leading end by itself. The owner: "in non-experimental
///   mode we can just get rid of the grab handle and let the title be left aligned." A long
///   title is cut at its trailing end.
/// - A list column that shows a list opened from another names the path, such as
///   "Repositories › acme/api". A click on an earlier part releases back to it.
/// - A saved filter's list with a filter applied and not saved has an orange dot after its
///   title, where the tab used to carry it.
/// - The grip is the sheet's handle. On every sliding pane, on top or covered, a drag that starts
///   on it does what a drag on the pane's leading edge does, with the resize pointer: it moves
///   that sheet. It is always shown, with no hover behavior.
/// - Nothing in the bar closes a pane. The owner, 2026-11-28: "I don't think we need the close
///   [x] at all. but let's put a very faint grab handle visual there instead." A pane closes
///   when its selection is released: a second click on the selected row, a click on empty
///   space in its list, or Escape. For VoiceOver the bar has a Close action that releases it.
/// - A pane's own controls that used to sit on a title line (a list's group by and filter
///   buttons, a repository's star) go at the trailing end.
///
/// A click on the bar that is not on a control does nothing.
struct PaneTitleBar<Background: View, Trailing: View>: View {
    static var height: CGFloat { PaneTitleBarMetrics.height }

    let title: String
    /// The panes before this one whose titles lead up to it, oldest first.
    var path: [PaneTitleStep] = []
    /// The drag the grip starts: what a drag on the pane's leading edge does.
    var drive: StackDrive?
    /// Whether the grip shows: only where sheets can lie on one another.
    var showsGrip = true
    var marksUnsavedFilter = false
    /// Releases the selection that opened the pane, for VoiceOver's Close action.
    let close: () -> Void
    @ViewBuilder let background: Background
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            if showsGrip {
                PaneGrip(drive: drive)
                    .padding(.leading, PaneTitleBarMetrics.gripLeading)
            }
            ForEach(Array(path.enumerated()), id: \.offset) { offset, step in
                Button(action: step.release) {
                    Text(step.title)
                        .font(.system(size: PaneTitleBarMetrics.fontSize))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Back to \(step.title)")
                .padding(.leading, offset == 0 ? leadingInset : 0)
                Text(verbatim: " \u{203A} ")
                    .font(.system(size: PaneTitleBarMetrics.fontSize))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(size: PaneTitleBarMetrics.fontSize))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.leading, path.isEmpty ? leadingInset : 0)
                .help(title)
                .accessibilityAddTraits(.isHeader)
            if marksUnsavedFilter {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 6, height: 6)
                    .padding(.leading, 5)
                    .help("A filter is applied here and not saved")
                    .accessibilityLabel("Filter applied, not saved")
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) { trailing }
                .padding(.trailing, 8)
        }
        .frame(height: PaneTitleBarMetrics.height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { background }
        .overlay(alignment: .bottom) { TitleBarHairline() }
        // A click on the bar that is not on a control does nothing: it does not reach the pane.
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Close") { close() }
    }

    /// Where the title starts: after the grip, or at the leading end where there is none.
    private var leadingInset: CGFloat { showsGrip ? PaneTitleBarMetrics.titleGap : PaneTitleBarMetrics.titleLeadingWithoutGrip }
}

/// An earlier part of a title bar's path: its title, and the release that goes back to it.
struct PaneTitleStep {
    let title: String
    let release: () -> Void
}

/// The title bar's numbers, in one place.
enum PaneTitleBarMetrics {
    /// The bar's height and its title's size are the core library's, since the step of an
    /// unhooked pane is worked out from them (`WindowStackLayout.drop`).
    static let height: CGFloat = WindowStackLayout.titleBarHeight
    static let fontSize: CGFloat = WindowStackLayout.titleFontSize
    /// The grip's room: 6 before it and 18 for it, so the title starts 26 points in and 22
    /// points of it show at the least a covered pane shows.
    static let gripLeading: CGFloat = 6
    static let gripSize: CGFloat = 18
    static let titleGap: CGFloat = 2
    /// Without a grip, the title starts where the list's own content does.
    static let titleLeadingWithoutGrip: CGFloat = 12
    /// How strongly the grip is drawn: faint enough to read as texture until looked for.
    static let gripOpacity: Double = 0.28
}

/// What a drag on a sheet's leading edge does, for the grip that starts one.
struct StackDrive {
    let drag: (CGFloat) -> Void
    let end: () -> Void
    let reset: () -> Void
}

/// A very faint grip: two columns of three dots, always all six. It is a second place to grab
/// the sheet's leading edge. Leaving out the corner
/// dot under a round corner was tried, and the owner called it "too cute by half" (2026-11-28).
struct PaneGrip: View {
    var drive: StackDrive?

    var body: some View {
        let dots = Canvas { context, size in
            let dot: CGFloat = 2, gap: CGFloat = 2
            let columns = 2, rows = 3
            let width = CGFloat(columns) * dot + CGFloat(columns - 1) * gap
            let height = CGFloat(rows) * dot + CGFloat(rows - 1) * gap
            let origin = CGPoint(x: (size.width - width) / 2, y: (size.height - height) / 2)
            for column in 0..<columns {
                for row in 0..<rows {
                    let rect = CGRect(x: origin.x + CGFloat(column) * (dot + gap),
                                      y: origin.y + CGFloat(row) * (dot + gap), width: dot, height: dot)
                    context.fill(Path(ellipseIn: rect), with: .foreground)
                }
            }
        }
        .foregroundStyle(Color.primary.opacity(PaneTitleBarMetrics.gripOpacity))
        .frame(width: PaneTitleBarMetrics.gripSize, height: PaneTitleBarMetrics.gripSize)
        .accessibilityHidden(true)
        if let drive {
            dots
                .contentShape(Rectangle())
                .pointerStyle(.columnResize)
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drive.drag($0.translation.width) }
                        .onEnded { _ in drive.end() }
                )
                .simultaneousGesture(TapGesture(count: 2).onEnded { drive.reset() })
                .help("Drag to resize or move this pane. Double-click to reset.")
        } else {
            dots
        }
    }
}

/// The hairline under a title bar.
struct TitleBarHairline: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: 1 / displayScale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
