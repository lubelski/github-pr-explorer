import PRInspectorCore
import SwiftUI

// The pull request window's two areas (Figma row G.4): the main area and the sidebar, each with
// its own strip of tabs, and between them a handle that sets the sidebar's width. A tab dragged
// from one strip to the other lives there; while it is dragged a ghost of it follows the
// pointer and a caret in the strip marks where it would land. What is where is window state,
// `PullRequestWindowArrangement`.

/// The coordinate space of the window's body, under the header, where a dragged tab and the
/// handle measure from. Neither moves while it is dragged.
enum PullRequestWindowBodySpace {
    static let name = "pull-request-window-body"
}

/// A tab being dragged: which, where the pointer is in the body, and where it would land, or nil
/// where it would not: outside the areas, or the main area's last tab over the sidebar.
struct PullRequestWindowTabDrag: Equatable {
    var lens: PullRequestWindowLens
    var location: CGPoint
    var target: Target?

    struct Target: Equatable {
        var area: PullRequestWindowArea
        /// The position among the area's tabs as drawn, the dragged one included.
        var position: Int
    }
}

/// Where each tab is drawn, in the body's coordinate space, so a drag can say which position
/// it is over.
struct PullRequestWindowTabFrames: PreferenceKey {
    static let defaultValue: [PullRequestWindowLens: CGRect] = [:]
    static func reduce(value: inout [PullRequestWindowLens: CGRect], nextValue: () -> [PullRequestWindowLens: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

// MARK: - The strip of tabs

/// An area's strip of tabs: each lens's name with its count drawn light, the chosen one raised
/// onto what it shows, as G.4 draws it. A click chooses a tab; a drag carries it to a place in
/// this strip or the other one. A right-click moves it to the other area. Where the strip is
/// short of room the counts go, then it scrolls.
struct PullRequestWindowTabStrip: View {
    let area: PullRequestWindowArea
    let pullRequest: PullRequest
    let arrangement: PullRequestWindowArrangement
    /// The tab being dragged, from either strip, drawn faint where it was.
    let dragged: PullRequestWindowLens?
    /// Where a dragged tab would land in this strip, marked by a caret.
    let dropPosition: Int?
    let choose: (PullRequestWindowLens) -> Void
    let move: (PullRequestWindowLens, PullRequestWindowArea) -> Void
    let drag: (PullRequestWindowLens, CGPoint) -> Void
    let drop: (PullRequestWindowLens, CGPoint) -> Void

    static let height: CGFloat = 32

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tabs(counts: true)
            tabs(counts: false)
            ScrollView(.horizontal, showsIndicators: false) { tabs(counts: false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height, alignment: .bottom)
        .background(alignment: .bottom) {
            // The strip's floor, which the chosen tab covers so it joins what it shows.
            ZStack(alignment: .bottom) {
                Style.surface
                Color.primary.opacity(0.035)
                Rectangle().fill(Style.hairline).frame(height: 1)
            }
        }
        .layoutProbe("window.tabs-\(area.rawValue)")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(area == .main ? "Main area tabs" : "Sidebar tabs")
    }

    private func tabs(counts: Bool) -> some View {
        let tabs = arrangement.tabs(in: area)
        return HStack(spacing: 2) {
            ForEach(Array(tabs.enumerated()), id: \.element) { position, lens in
                tab(lens, counts: counts)
                    .overlay(alignment: .leading) {
                        if dropPosition == position { PullRequestWindowDropCaret().offset(x: -2) }
                    }
                    .overlay(alignment: .trailing) {
                        if dropPosition == tabs.count, position == tabs.count - 1 { PullRequestWindowDropCaret().offset(x: 2) }
                    }
            }
        }
        .padding(.horizontal, 6)
        .fixedSize()
    }

    private func tab(_ lens: PullRequestWindowLens, counts: Bool) -> some View {
        let isChosen = arrangement.chosen(in: area) == lens
        let other: PullRequestWindowArea = area == .main ? .sidebar : .main
        return Button { choose(lens) } label: {
            PullRequestWindowTabLabel(lens: lens, count: counts ? lens.count(for: pullRequest) : nil, isChosen: isChosen)
        }
        .buttonStyle(.plain)
        .opacity(dragged == lens ? 0.35 : 1)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: PullRequestWindowTabFrames.self,
                                       value: [lens: proxy.frame(in: .named(PullRequestWindowBodySpace.name))])
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named(PullRequestWindowBodySpace.name))
                .onChanged { drag(lens, $0.location) }
                .onEnded { drop(lens, $0.location) })
        .contextMenu {
            Button("Move to \(other == .main ? "Main Area" : "Sidebar")") { move(lens, other) }
                .disabled(!arrangement.canMove(lens, to: other))
        }
        .help("\(lens.meaning) (\u{2318}\(lens.commandNumber)). Drag to move it to the \(other.title)")
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
        .accessibilityAction(named: "Move to the \(other.title)") {
            if arrangement.canMove(lens, to: other) { move(lens, other) }
        }
    }
}

/// A tab's face: the lens's name and its count drawn light. Chosen, it is raised on the surface
/// with rounded top corners and a hairline edge, and its floor is open onto what it shows.
struct PullRequestWindowTabLabel: View {
    let lens: PullRequestWindowLens
    let count: Int?
    let isChosen: Bool

    static let height: CGFloat = 28

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
        HStack(spacing: 5) {
            Text(lens.title)
                .font(.system(size: 12.5, weight: isChosen ? .semibold : .regular))
                .foregroundStyle(isChosen ? .primary : .secondary)
            if let count {
                Text(verbatim: "\(count)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background {
            if isChosen {
                shape.fill(Style.surface)
                    .overlay(shape.stroke(Style.hairline, lineWidth: 1).padding(.bottom, -1).clipped())
            }
        }
        .contentShape(Rectangle())
    }
}

/// Where a dragged tab would land: a short upright bar in the accent color, between two tabs.
struct PullRequestWindowDropCaret: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Color.accentColor)
            .frame(width: 2, height: 22)
            .accessibilityHidden(true)
    }
}

/// The tab being dragged, under the pointer: its face lifted on a card with a shadow. Faint where
/// it would not land.
struct PullRequestWindowTabGhost: View {
    let lens: PullRequestWindowLens
    let count: Int?
    let lands: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        PullRequestWindowTabLabel(lens: lens, count: count, isChosen: false)
            .background(shape.fill(Style.surface))
            .overlay(shape.strokeBorder(Style.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .opacity(lands ? 0.95 : 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - The handle

/// The line between the main area and the sidebar, which is a handle: dragged, it sets the
/// sidebar's width. A hairline with a grip at its middle, as G.4 draws it, and the system's
/// column resize pointer over it.
struct PullRequestWindowResizeHandle: View {
    /// The distance dragged along the body, leading negative, from where the drag began.
    let drag: (CGFloat) -> Void
    let end: () -> Void

    static let width: CGFloat = 9

    var body: some View {
        ZStack {
            Style.surface
            Rectangle().fill(Style.hairline).frame(width: 1)
            Capsule().fill(Color.primary.opacity(0.2)).frame(width: 5, height: 34)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .pointerStyle(.columnResize)
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .named(PullRequestWindowBodySpace.name))
                .onChanged { drag($0.translation.width) }
                .onEnded { _ in end() })
        .help("Drag to set the sidebar\u{2019}s width")
        .accessibilityElement()
        .accessibilityLabel("Sidebar width")
    }
}

// MARK: - Toggles

/// A button that shows or hides a part of the window, drawn as one of the system's sidebar
/// symbols: on while the part shows. The header's sidebar toggle and the Changes toolbar's Files
/// toggle.
struct PullRequestWindowToggle: View {
    let symbol: String
    let name: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Image(systemName: symbol)
        }
        .toggleStyle(.button)
        .help(isOn ? "Hide \(name)" : "Show \(name)")
        .accessibilityLabel(isOn ? "Hide \(name)" : "Show \(name)")
    }
}

/// Command-1 to Command-5 choose a lens's tab wherever it lives, a tab in a hidden sidebar
/// included, so the keys are not on the tabs, which are not drawn there. Buttons with no face.
struct PullRequestWindowTabKeys: View {
    let choose: (PullRequestWindowLens) -> Void

    var body: some View {
        ZStack {
            ForEach(PullRequestWindowLens.allCases) { lens in
                Button(lens.title) { choose(lens) }
                    .keyboardShortcut(KeyEquivalent(Character(String(lens.commandNumber))), modifiers: .command)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
