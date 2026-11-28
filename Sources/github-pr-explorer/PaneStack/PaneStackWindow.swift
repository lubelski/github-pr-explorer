import GitHubPRExplorerCore
import SwiftUI

/// The main window as one stack of panes over a navigation list, behind the `paneStackWindow`
/// experiment (Figma row 21), judged against `planning/window-principles.md`. With the
/// experiment off the app draws `MainWindowView`, as it always has.
///
/// Each pane is a sheet of paper. The base is the navigation list, at its own width. Selecting a
/// row slides its pane in over the space beside the list, and every selection after that is one
/// more pane over the one before: another list, an overview, a pull request's page, its diff,
/// a thread. Releasing a selection (a click on the selected row, a click on empty space in its
/// list, or Escape) closes its pane and every pane above.
///
/// - A covered pane is dimmed a little and shows less of itself (`WindowStackLayout`), and is
///   otherwise exactly as it was: same layout, scroll position and selection, and every part
///   of it that shows takes clicks.
/// - Going deeper or shallower slides a pane; selecting a sibling swaps it in place
///   (`StackMotion`).
/// - Every edge is a handle: a top list's trailing edge sets its width, and the edge where one
///   pane lies on another sets how much of the lower one shows.
/// - With nothing selected, the space beside the top list is empty but for one quiet line.
struct PaneStackWindowView: View {
    @Bindable var model: AppModel
    @Bindable var navigator: PaneStackNavigator
    var updater: AppUpdater
    /// What Settings' panes draw: Settings is a row of the navigation list, and each of its
    /// sections a pane.
    let settings: SettingsPaneContext

    @State private var windowWidth: CGFloat = 0
    /// The stack as last drawn, so the motion can be chosen from it and the stack now.
    @State private var drawnStack: [String] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedDepth: Int?

    var body: some View {
        GeometryReader { proxy in
            stack(size: proxy.size)
        }
        .background(Style.pageBackground)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        // No button to show and hide the list: the list is not toggled any more.
        .standardTitleBar {
            // Settings… and Manage Layouts… under the cog open Settings' panes in this window.
            TitleBarStatus(model: model, updater: updater, compact: windowWidth < MainWindowView.compactTitleBarWidth,
                           openSettings: { [navigator] in navigator.openSettings() },
                           openSettingsSection: openSettingsSection)
        }
        // Manage Saved Filters… and anything else that opens Settings on a section.
        .environment(\.openSettingsSection, openSettingsSection)
        // Settings, Layouts' Edit on a Pull Request… leaves Settings for a page in edit mode.
        .environment(\.editLayoutOnPage, { [navigator] id in navigator.editLayoutOnPage(id) })
        .background { shortcuts }
        .environment(\.shorthands, model.shorthands)
        .onAppear {
            navigator.validate()
            drawnStack = navigator.stack
            focusFrontmostList()
        }
        .onChange(of: model.savedFilters.map(\.id)) { _, _ in navigator.validate() }
        .onChange(of: navigator.stack) { _, stack in
            drawnStack = stack
            focusFrontmostList()
        }
    }

    private var openSettingsSection: OpenSettingsSectionAction {
        OpenSettingsSectionAction { [navigator] section in navigator.openSettings(section) }
    }

    // MARK: The stack

    /// One pane of the stack as it is drawn.
    struct Level: Identifiable {
        enum Content {
            case navigation
            case pane(WindowPane)
            case diff(path: String)
            case thread(id: String)
        }

        let depth: Int
        let content: Content
        /// The pane's entry. A sibling swaps in place: the level stays, its content changes.
        let entry: String

        var id: Int { depth }

        /// Its kind, for its widths. With `fileList`, the page shows a tab whose file list is
        /// the diff's navigation, so the page and the diff take their file list kinds.
        func kind(fileList: Bool) -> WindowStackLayout.Kind {
            switch content {
            case .navigation: .navigation
            case .pane(let pane): fileList && pane.kind == .page ? .fileListPage : pane.kind
            case .diff: fileList ? .fileListDiff : .diff
            case .thread: .thread
            }
        }
    }

    /// The navigation list, the panes over it, and over the page its own panes.
    private var levels: [Level] {
        var levels = [Level(depth: 0, content: .navigation, entry: "navigation")]
        let navigation = navigator.navigation
        for depth in stride(from: 1, through: navigation.depth, by: 1) {
            guard let pane = navigation.pane(at: depth) else { continue }
            levels.append(Level(depth: depth, content: .pane(pane), entry: pane.entry))
        }
        if navigation.pageDepth != nil {
            let path = model.panePath
            for offset in stride(from: 1, through: path.depth, by: 1) {
                let depth = levels.count
                switch path.pane(at: offset) {
                case .files(let file)?: levels.append(Level(depth: depth, content: .diff(path: file), entry: "file:\(file)"))
                case .thread(let id)?: levels.append(Level(depth: depth, content: .thread(id: id), entry: "thread:\(id)"))
                case nil: break
                }
            }
        }
        return levels
    }

    /// The shown tab's split into its file list and the rest, when the open page shows a tab
    /// whose file list is the diff's navigation (`LayoutTab.fileListSplit`).
    private var fileListSplit: FileListSplit? {
        guard navigator.navigation.pageDepth != nil, !model.isEditingLayout else { return nil }
        let layout = model.layout, index = model.currentTabIndex
        return layout.tabs.indices.contains(index) ? layout.tabs[index].fileListSplit : nil
    }

    private func stack(size: CGSize) -> some View {
        let levels = levels
        let fileList = fileListSplit != nil
        let kinds = levels.map { $0.kind(fileList: fileList) }
        let placement = navigator.geometry.place(kinds, windowWidth: size.width, mode: model.diffMode)
        let tops = topEdges(placement, fileList: fileList)
        let topDepth = levels.count - 1
        let current = navigator.stack
        let motion = WindowStackMotion.between(drawnStack, current)
        return ZStack(alignment: .topLeading) {
            emptySpace(levels.last, kind: kinds.last, placement: placement, size: size)
            ForEach(levels) { level in
                let depth = level.depth
                let drawn = placement.drawnWidths[depth]
                let height = max(0, size.height - tops[depth])
                let kind = kinds[depth]
                ZStack(alignment: .topLeading) {
                    paneContent(level, drawnWidth: drawn)
                        .frame(width: drawn, height: height, alignment: .topLeading)
                        // A sibling swaps in place: the frame, corner and shadow stay.
                        .id(level.entry)
                        .transition(StackMotion.swap(reduceMotion: reduceMotion))
                }
                .frame(width: drawn, height: height, alignment: .topLeading)
                .environment(\.paneStackActions, PaneStackActions(goBack: { navigator.release(at: depth - 1) }))
                .environment(\.paneIsCovered, depth < topDepth)
                .modifier(CoveredShade(isCovered: depth < topDepth))
                .modifier(PaneCard(level: depth))
                .overlay(alignment: .trailing) { if kind.isList { TrailingHairline() } }
                .frame(width: drawn, height: height, alignment: .topLeading)
                .offset(x: placement.leadingEdges[depth], y: tops[depth])
                .transition(StackMotion.slide(reduceMotion: reduceMotion, distance: size.width))
                .zIndex(Double(depth))
            }
            handles(levels, kinds: kinds, placement: placement, tops: tops, size: size)
                .zIndex(Double(levels.count + 1))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .animation(StackMotion.animation(for: motion, reduceMotion: reduceMotion), value: current)
    }

    /// Beside a top list with nothing selected: one quiet line that says what would go there.
    @ViewBuilder
    private func emptySpace(_ top: Level?, kind: WindowStackLayout.Kind?, placement: WindowStackLayout.Placement,
                            size: CGSize) -> some View {
        let leading = placement.topTrailingEdge
        if let top, kind?.isList == true, size.width - leading >= StackEmptySpace.leastWidth {
            QuietEmptyState(text: StackEmptySpace.text(for: top.content, model: model))
                .frame(width: size.width - leading, height: size.height)
                .offset(x: leading)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func paneContent(_ level: Level, drawnWidth: CGFloat) -> some View {
        switch level.content {
        case .navigation:
            NavigationPane(model: model, navigator: navigator, focusedDepth: $focusedDepth)
        case .pane(let pane):
            switch pane {
            case .collection(let collection):
                CollectionPane(model: model, navigator: navigator, collection: collection, depth: level.depth,
                               focusedDepth: $focusedDepth)
            case .savedFilter(let id):
                SavedFilterPane(model: model, navigator: navigator, filterID: id, depth: level.depth,
                                focusedDepth: $focusedDepth)
            case .repository, .author:
                PullRequestListPane(model: model, navigator: navigator, pane: pane, depth: level.depth,
                                    focusedDepth: $focusedDepth)
            case .pullRequest(let id):
                StackPullRequestPage(model: model, navigator: navigator, pullRequestID: id)
            case .listOverview:
                StackListOverview(model: model, navigator: navigator, listDepth: level.depth - 1)
            case .groupOverview(let id):
                if let group = model.listTree.group(id: id) {
                    ListGroupOverview(model: model, group: group)
                } else {
                    QuietEmptyState(text: "This group is not in the list right now.")
                }
            case .settings:
                SettingsListPane(navigator: navigator, depth: level.depth, focusedDepth: $focusedDepth)
            case .settingsSection:
                if let section = PaneStackNavigator.settingsSection(pane) {
                    SettingsSectionPane(section: section, settings: settings)
                } else {
                    QuietEmptyState(text: "This section is not in Settings.")
                }
            }
        case .diff(let path):
            if let pr = model.selectedPullRequest {
                if fileListSplit != nil {
                    // The file list under it is the navigation, so it has no tree of its own.
                    FileListDiffPane(model: model, navigator: navigator, pullRequest: pr, path: path)
                } else {
                    // The tree's rail follows the diff's own width, which a thread over it
                    // does not change.
                    DiffPane(model: model, pullRequest: pr, path: path,
                             treeIsRail: WindowStackLayout.treeIsRail(diffWidth: drawnWidth, mode: model.diffMode),
                             change: { $0() }, openThread: { navigator.toggleThread($0) })
                }
            }
        case .thread(let id):
            if let pr = model.selectedPullRequest, let thread = pr.reviewThreads.first(where: { $0.id == id }) {
                ThreadPane(model: model, pullRequest: pr, thread: thread, now: model.now,
                           backTitle: FileGroups.fileName(of: thread.path))
                    .frame(width: WindowStackLayout.threadWidth, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Where each pane's top edge sits. Every pane sits `drop` below the one under it, except
    /// that a diff beside the file list starts below a fixed header, which no pane covers, and
    /// a thread over it sits `drop` below that.
    private func topEdges(_ placement: WindowStackLayout.Placement, fileList: Bool) -> [CGFloat] {
        var tops = placement.topEdges
        guard fileList, model.layout.headerIsFixed, let page = navigator.pageDepth, page < tops.count else { return tops }
        for depth in tops.indices where depth > page {
            tops[depth] = tops[page] + navigator.pageHeaderHeight + CGFloat(depth - page - 1) * WindowStackLayout.drop
        }
        return tops
    }

    // MARK: The edges

    /// A handle on the top list's trailing edge, which sets its width, and one on each edge
    /// where a pane lies on another, which sets how much of the lower one shows.
    private func handles(_ levels: [Level], kinds: [WindowStackLayout.Kind], placement: WindowStackLayout.Placement,
                         tops: [CGFloat], size: CGSize) -> some View {
        let top = levels.count - 1
        return ZStack(alignment: .topLeading) {
            if kinds[top].isList, placement.topTrailingEdge < size.width {
                let kind = kinds[top]
                StackEdgeHandle(label: "\(StackEdgeHandle.name(kind)) width", value: placement.drawnWidths[top],
                                set: { navigator.setWidth($0, for: kind) },
                                end: { navigator.rememberGeometry() },
                                reset: { navigator.resetWidth(kind) })
                    .frame(height: max(0, size.height - tops[top]))
                    .offset(x: placement.topTrailingEdge - StackEdgeHandle.width / 2, y: tops[top])
            }
            ForEach(Array(levels.dropFirst()), id: \.depth) { level in
                let depth = level.depth, under = kinds[depth - 1]
                let full = placement.drawnWidths[depth - 1]
                StackEdgeHandle(label: "How much of the \(StackEdgeHandle.name(under).lowercased()) shows",
                                value: placement.visibleWidths[depth - 1],
                                set: { navigator.setPeek($0, for: under, fullWidth: full) },
                                end: { navigator.rememberGeometry() },
                                reset: { navigator.resetPeek(under) })
                    .frame(height: max(0, size.height - tops[depth]))
                    .offset(x: placement.leadingEdges[depth] - StackEdgeHandle.width / 2, y: tops[depth])
            }
        }
    }

    /// The frontmost list has the keyboard: the top pane when it is a list, or else the
    /// nearest list under it, which stays live.
    private func focusFrontmostList() {
        let navigation = navigator.navigation
        var depth = navigation.depth
        while depth > 0, navigation.pane(at: depth)?.isList != true { depth -= 1 }
        // A page whose file list is the diff's navigation keeps the keyboard in the file list.
        if fileListSplit != nil, navigator.pageDepth != nil, !model.panePath.isAtBase { return }
        focusedDepth = depth
    }

    // MARK: Keys

    /// Escape releases the topmost selection, and Command-1 to Command-9 select the favorites
    /// in order.
    @ViewBuilder private var shortcuts: some View {
        ZStack {
            if navigator.depth > 0 {
                Button("Back") { navigator.releaseTop() }
                    .keyboardShortcut(.cancelAction)
            }
            let favorites = NavigationPane.favorites(model)
            ForEach(Array(favorites.prefix(9).enumerated()), id: \.offset) { offset, star in
                Button("Favorite \(offset + 1)") {
                    navigator.select(NavigationRow.favorite(star).pane, at: 0)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(offset + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

/// The stack's motion, chosen in one place from the stack before and after a change.
enum StackMotion {
    /// Going deeper or shallower: the spring the diff pane has always used.
    static let slideAnimation = Animation.spring(duration: 0.28, bounce: 0)
    /// A sibling swapped in place: short, with little travel.
    static let swapAnimation = Animation.easeOut(duration: 0.16)
    /// How far a swapped pane's new content travels as it fades in.
    static let swapTravel: CGFloat = 6
    /// With Reduce Motion, every change is this fade.
    static let fadeAnimation = Animation.easeInOut(duration: 0.2)

    static func animation(for motion: WindowStackMotion, reduceMotion: Bool) -> Animation? {
        switch motion {
        case .unchanged: nil
        case .deeper, .shallower: reduceMotion ? fadeAnimation : slideAnimation
        case .sibling: reduceMotion ? fadeAnimation : swapAnimation
        }
    }

    /// How a pane comes and goes when the stack goes deeper or shallower: in from past the
    /// window's trailing edge, and back out there, whatever the pane's own width.
    static func slide(reduceMotion: Bool, distance: CGFloat) -> AnyTransition {
        reduceMotion ? .opacity : .offset(x: max(distance, 1))
    }

    /// How a pane's content changes when a sibling takes its place.
    static func swap(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: swapTravel)), removal: .opacity)
    }
}

/// A covered pane is in the shadow of the sheet above: a little darker, the same however deep
/// it is, and nothing else. It still takes every click.
struct CoveredShade: ViewModifier {
    /// How much darker a covered pane is: slight, so text stays easy to read in light and dark.
    static let opacity: Double = 0.07

    let isCovered: Bool

    func body(content: Content) -> some View {
        content.overlay {
            Color.black
                .opacity(isCovered ? Self.opacity : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The line along a list's trailing edge, where the space beside it begins.
struct TrailingHairline: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1 / displayScale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// An edge of the stack the person drags: an invisible strip a few points wide with the resize
/// pointer. A double click puts its value back to the default.
struct StackEdgeHandle: View {
    static let width: CGFloat = 8

    let label: String
    /// The width the edge sets, as it is drawn now.
    let value: CGFloat
    let set: (CGFloat) -> Void
    let end: () -> Void
    let reset: () -> Void

    @State private var valueAtStart: CGFloat?

    static func name(_ kind: WindowStackLayout.Kind) -> String {
        switch kind {
        case .navigation: "Navigation list"
        case .collectionList, .pullRequestList: "List"
        case .overview: "Overview"
        case .page, .fileListPage: "Page"
        case .diff, .fileListDiff: "Diff"
        case .thread: "Thread"
        case .settingsList: "Settings list"
        case .settingsSection: "Settings section"
        }
    }

    var body: some View {
        Color.clear
            .frame(width: Self.width)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = valueAtStart ?? value
                        valueAtStart = start
                        set(start + drag.translation.width)
                    }
                    .onEnded { _ in
                        valueAtStart = nil
                        end()
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { reset() })
            .help("Drag to resize. Double-click to reset.")
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(value)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(value + 20)
                case .decrement: set(value - 20)
                @unknown default: break
                }
                end()
            }
    }
}

/// The quiet line beside a top list with nothing selected.
@MainActor
enum StackEmptySpace {
    /// Narrower than this, the line is left out.
    static let leastWidth: CGFloat = 160

    static func text(for content: PaneStackWindowView.Level.Content, model: AppModel) -> String {
        switch content {
        case .navigation: "Choose a list"
        case .pane(.collection(.savedFilters)): "Choose a saved filter"
        case .pane(.collection(.repositories)): "Choose a repository"
        case .pane(.collection(.people)): "Choose someone"
        case .pane(.settings): "Choose a section"
        default: "Choose a pull request"
        }
    }
}

/// A pull request's page in the stack: its header and its blocks. Its diff and thread are
/// panes of the window's stack, over it.
struct StackPullRequestPage: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pullRequestID: String

    var body: some View {
        if let pr = model.index.pullRequest(id: pullRequestID) {
            VStack(spacing: 0) {
                if model.isEditingLayout {
                    // Edit Layout: the page is its own editor, as with the experiment off.
                    LayoutEditorPage(model: model, pullRequest: pr)
                } else {
                    // A layout that places the header as blocks draws it among them.
                    if model.layout.headerIsFixed {
                        PageHeader(model: model, pullRequest: pr)
                            // A diff beside the file list starts below it.
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { navigator.pageHeaderHeight = $0 }
                    }
                    StackPageBlocks(model: model, navigator: navigator, pullRequest: pr)
                }
            }
            .background(Style.pageBackground)
            // The open file's row and the open thread's row are selections: a click on either
            // again releases it.
            .environment(\.pageActions, PageActions(
                openFilePath: model.panePath.openFilePath,
                openFile: { navigator.toggleFile($0) },
                showThread: { navigator.toggleThread($0, from: pr) }))
        } else {
            ContentUnavailableView("Not in the Index", systemImage: "arrow.triangle.pull",
                                   description: Text("This pull request is not in the index right now."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
