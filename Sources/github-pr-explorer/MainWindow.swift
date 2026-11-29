import GitHubPRExplorerCore
import SwiftUI

/// The main window: one stack of panes over a navigation list (Figma rows 21 and C.3), judged
/// against `planning/window-principles.md`.
///
/// The base is the navigation list. Selecting a row opens its pane, and every selection after
/// that opens one more: another list, an overview, a pull request's page, its diff, a thread.
/// Releasing a selection (a click on the selected row, a click on empty space in its list, or
/// Escape) closes its pane and every pane above. That chain is the same whatever the
/// `paneStackWindow` experiment says; the experiment decides only how it is laid out, which is
/// the rule's business (`WindowStackRule`), so this view draws what the rule says:
///
/// - With the experiment off (`FlushColumns`), three flush columns as in Mail: the navigation
///   list, the deepest list in the chain, and the page, an overview or a Settings section. A
///   list a deeper list took the column from is kept, unseen, so it comes back as it was. The
///   diff and a thread on it are a modal over the window (`DiffModal`). The line between the
///   list and the page is dragged to resize the list, and the button after the window buttons
///   hides the navigation list.
/// - With it on (`LiftedSheets`), sheets lie on one another. A covered pane is dimmed a little
///   and shows less of itself, and is otherwise exactly as it was. A sheet beside the one under
///   it is hooked; one that covers part of it is unhooked: one step lower, round at its top
///   leading corner, with a shadow. Every sheet is moved by its own leading edge and its grip.
///
/// Either way going deeper or shallower slides a pane and selecting a sibling swaps it in place
/// (`StackMotion`), every pane above the navigation list has a title bar (`PaneTitleBar`), every
/// sheet owns one hairline on its trailing edge, and beside the sheets is dead space.
struct MainWindowView: View {
    @Bindable var model: AppModel
    @Bindable var navigator: PaneStackNavigator
    var updater: AppUpdater
    /// What Settings' panes draw: Settings is a row of the navigation list, and each of its
    /// sections a pane.
    let settings: SettingsPaneContext

    /// Below this window width the title bar's update indicator shows only its symbol, so the
    /// status at the right end does not run into the centered name.
    static let compactTitleBarWidth: CGFloat = 1200

    @State private var windowWidth: CGFloat = 0
    /// The stack as last drawn, so the motion can be chosen from it and the stack now.
    @State private var drawnStack: [String] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedDepth: Int?

    private var rule: any WindowStackRule { model.layoutStyle.rule }

    var body: some View {
        GeometryReader { proxy in
            stack(size: proxy.size)
        }
        .background(Style.pageBackground)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        // With the flush columns, the button that hides the navigation list sits just after the
        // window buttons. Lifting has none: the navigation list is the table the sheets lie on.
        .standardTitleBar(leading: rule.canHideNavigationList ? AnyView(NavigationListButton(navigator: navigator)) : nil) {
            // Settings… and Manage Layouts… under the cog open Settings' panes in this window.
            TitleBarStatus(model: model, updater: updater, compact: windowWidth < Self.compactTitleBarWidth,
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
        // A saved filter the list chose by itself, such as one just saved, takes the list's pane.
        .onChange(of: model.selectedFilterID) { _, id in navigator.followChosenFilter(id) }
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
        let rule = rule
        let arrangement = rule.arrange(WindowStackInput(kinds: kinds, windowWidth: size.width, mode: model.diffMode,
                                                        geometry: navigator.geometry,
                                                        showsNavigationList: navigator.showsNavigationList))
        let sheets = arrangement.sheets
        let tops = topEdges(arrangement, fileList: fileList)
        let topDepth = levels.count - 1
        let current = navigator.stack
        let motion = WindowStackMotion.between(drawnStack, current)
        // A pane hooking or unhooking because a pane opened or closed moves with that pane, in
        // the same animation, so a sheet swings back home as the pane over it slides out. Only
        // during a drag does hooking take its own short ease.
        let hookAnimation = motion == .unchanged ? StackMotion.hookAnimation(reduceMotion: reduceMotion)
            : StackMotion.animation(for: motion, reduceMotion: reduceMotion)
        // A pane drawn in the modal is not drawn in the stack too.
        let stacked = levels.filter { !arrangement.modal.contains($0.depth) }
        return ZStack(alignment: .topLeading) {
            ForEach(stacked) { level in
                let depth = level.depth
                let sheet = sheets[depth]
                let drawn = sheet.width
                let height = max(0, size.height - tops[depth])
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        if depth > 0 {
                            titleBar(level, path: arrangement.titlePath(of: depth), levels: levels,
                                     drive: arrangement.placement.map { placement in
                                         StackDrive(
                                             drag: { navigator.dragEdge(kinds, pane: depth, placement: placement, windowWidth: size.width, by: $0) },
                                             end: { navigator.endDrag() },
                                             reset: { navigator.resetPlacement(kinds, pane: depth) })
                                     })
                        }
                        paneContent(level, drawnWidth: drawn)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(width: drawn, height: height, alignment: .topLeading)
                    // A sibling swaps in place: the frame, corner and shadow stay.
                    .id(level.entry)
                    .transition(StackMotion.swap(reduceMotion: reduceMotion))
                }
                .frame(width: drawn, height: height, alignment: .topLeading)
                .environment(\.paneIsCovered, depth < topDepth)
                // Only a pane that something lies on is in its shadow.
                .modifier(CoveredShade(isCovered: sheet.isCovered))
                .modifier(StackSheet(isLifted: depth > 0 && !sheet.isHooked, roundsLeading: sheet.roundsLeading,
                                     roundsTrailing: sheet.roundsTrailing))
                .frame(width: drawn, height: height, alignment: .topLeading)
                .offset(x: sheet.leading, y: tops[depth])
                // A list a deeper list took the column from, or the navigation list while it is
                // hidden, is kept as it was and not seen, so it comes back as it was.
                .modifier(UnseenSheet(isShown: sheet.isShown))
                // Hooking and unhooking change only the frame, the corners and the shadow, together.
                .animation(hookAnimation, value: sheet.isHooked)
                .transition(StackMotion.slide(reduceMotion: reduceMotion, distance: size.width))
                .zIndex(Double(depth))
            }
            handles(arrangement, kinds: kinds, tops: tops, size: size)
                .zIndex(Double(levels.count + 1))
            if !arrangement.modal.isEmpty, let pr = model.selectedPullRequest,
               case .diff(let path)? = arrangement.modal.first.map({ levels[$0].content }) {
                let thread: String? = if arrangement.modal.count > 1, case .thread(let id) = levels[arrangement.modal[1]].content { id } else { nil }
                DiffModal(model: model, navigator: navigator, pullRequest: pr, path: path, threadID: thread, windowSize: size)
                    .transition(.opacity)
                    .zIndex(Double(levels.count + 2))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .animation(StackMotion.animation(for: motion, reduceMotion: reduceMotion), value: current)
    }

    // MARK: Title bars

    /// A sliding pane's title bar: its title, the grip where sheets can be moved, and the
    /// controls that used to sit on the pane's own title line. A list column that shows a list
    /// opened from another names the path, and a click on an earlier part releases back to it.
    private func titleBar(_ level: Level, path: [Int], levels: [Level], drive: StackDrive?) -> some View {
        let depth = level.depth
        let steps = path.dropLast().map { step in
            PaneTitleStep(title: StackTitles.title(for: levels[step].content, model: model, navigator: navigator)) {
                navigator.release(at: step)
            }
        }
        return PaneTitleBar(title: StackTitles.title(for: level.content, model: model, navigator: navigator),
                            path: Array(steps), drive: drive, showsGrip: rule.showsGrips,
                            marksUnsavedFilter: isSavedFilter(level.content) && model.hasUnsavedFilter,
                            close: { navigator.release(at: depth - 1) }) {
            titleBarBackground(level.content)
        } trailing: {
            titleBarTrailing(level.content)
        }
    }

    private func isSavedFilter(_ content: Level.Content) -> Bool {
        if case .pane(.savedFilter) = content { true } else { false }
    }
    /// The pane's own background, so the bar reads as part of it.
    @ViewBuilder
    private func titleBarBackground(_ content: Level.Content) -> some View {
        switch content {
        case .pane(.pullRequest), .pane(.listOverview), .pane(.groupOverview): Style.pageBackground
        case .pane(.settingsSection): Color(nsColor: .windowBackgroundColor)
        default: Style.surface
        }
    }

    /// What a list's title line held beside its title: a saved filter's group by and filter
    /// buttons, and a repository's star.
    @ViewBuilder
    private func titleBarTrailing(_ content: Level.Content) -> some View {
        switch content {
        case .pane(.savedFilter):
            ListGroupingMenu(model: model)
            FilterButton(model: model)
        case .pane(.repository(let fullName)):
            if let repository = Repository(fullName: fullName) {
                if model.isStarredButNotWatched(repository) {
                    UnwatchedStarMark(model: model, repository: repository)
                }
                StarToggle(isStarred: model.isStarred(repository), showsOutline: true, isEnabled: model.canChangeStars) {
                    model.toggleStar(repository)
                }
            }
        default:
            EmptyView()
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
                             change: { $0() }, openThread: { navigator.toggleThread($0) },
                             selectFile: { navigator.toggleFile($0) })
                }
            }
        case .thread(let id):
            if let pr = model.selectedPullRequest, let thread = pr.reviewThreads.first(where: { $0.id == id }) {
                ThreadPane(model: model, pullRequest: pr, thread: thread, now: model.now)
            }
        }
    }

    /// Where each pane's top edge sits: as the rule says, an unhooked pane `drop` below the
    /// pane it covers and a hooked one level with it. A diff beside the file list starts below
    /// the page's title bar and fixed header, which no pane covers, and a pane over it steps
    /// from there in the same way.
    private func topEdges(_ arrangement: WindowArrangement, fileList: Bool) -> [CGFloat] {
        var tops = arrangement.sheets.map(\.top)
        guard fileList, model.layout.headerIsFixed, let page = navigator.pageDepth, page + 1 < tops.count else { return tops }
        let hooked = arrangement.sheets.map(\.isHooked)
        tops[page + 1] = tops[page] + PaneTitleBar<EmptyView, EmptyView>.height + navigator.pageHeaderHeight
        for depth in tops.indices where depth > page + 1 {
            tops[depth] = tops[depth - 1] + (hooked[depth] ? 0 : WindowStackLayout.drop)
        }
        return tops
    }

    // MARK: The edges

    /// The edges the rule says the person can drag: a list's trailing edge, which sets its
    /// width, and with lifting every sliding sheet's leading edge, which moves that sheet. A
    /// covered sheet's leading edge always shows: the sheet over it begins at least the floor
    /// further on.
    private func handles(_ arrangement: WindowArrangement, kinds: [WindowStackLayout.Kind], tops: [CGFloat],
                         size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(arrangement.edges.enumerated()), id: \.offset) { _, edge in
                switch edge {
                case .listWidth(let depth, let kind, let x, let width):
                    StackEdgeHandle(label: "\(StackEdgeHandle.name(kind)) width", value: width,
                                    set: { navigator.setWidth($0, for: kind) },
                                    end: { navigator.rememberGeometry() },
                                    reset: { navigator.resetWidth(kind) })
                        .frame(height: max(0, size.height - tops[depth]))
                        .offset(x: x - StackEdgeHandle.width / 2, y: tops[depth])
                case .sheetLeading(let depth, let x):
                    if let placement = arrangement.placement {
                        StackDrivingEdge(
                            label: "\(StackEdgeHandle.name(kinds[depth])) leading edge",
                            value: x,
                            drag: { translation in
                                navigator.dragEdge(kinds, pane: depth, placement: placement, windowWidth: size.width, by: translation)
                            },
                            end: { navigator.endDrag() },
                            reset: { navigator.resetPlacement(kinds, pane: depth) })
                            .frame(height: max(0, size.height - tops[depth]))
                            .offset(x: x - StackEdgeHandle.width / 2, y: tops[depth])
                    }
                }
            }
        }
    }

    /// The frontmost list has the keyboard: the top pane when it is a list, or else the
    /// nearest list under it, which stays live. While the diff is a modal, the modal has it.
    private func focusFrontmostList() {
        let navigation = navigator.navigation
        if rule.drawsPagePanesInModal, navigator.pageDepth != nil, !model.panePath.isAtBase {
            focusedDepth = nil
            return
        }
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

/// A pane of the stack that is not shown: a list whose column a deeper list took, or the
/// navigation list while it is hidden. It keeps its layout, scroll position and selection, takes
/// no clicks, and is hidden from VoiceOver.
struct UnseenSheet: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content
        } else {
            content
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The button that hides and shows the navigation list, in the title bar just after the window
/// buttons, with the flush columns only. The View menu has the same, with Control-Command-S.
struct NavigationListButton: View {
    @Bindable var navigator: PaneStackNavigator

    var body: some View {
        Button {
            navigator.toggleNavigationList()
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13))
                .frame(width: 24, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(navigator.showsNavigationList ? "Hide the navigation list (Control-Command-S)" : "Show the navigation list (Control-Command-S)")
        .accessibilityLabel(NavigationListButton.title(showing: navigator.showsNavigationList))
    }

    /// The View menu's item and the button's name.
    static func title(showing: Bool) -> String { showing ? "Hide Navigation List" : "Show Navigation List" }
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

    /// A pane hooking or unhooking: its drop, corners and shadow change together, briefly.
    static func hookAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? fadeAnimation : .easeOut(duration: 0.16)
    }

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

/// A pane as a sheet of paper, as wide as its view (`planning/window-principles.md`, "Hooked
/// and unhooked" and "Lines between panes"). The navigation list is one too, the table.
///
/// - Hooked, beside the sheet under it: square corners and no shadow.
/// - Lifted (unhooked), lying on the sheet under it: a round top leading corner, a round top
///   trailing corner when its trailing edge shows inside the window (`roundsTrailing`), and
///   its shadow.
/// - Every sheet owns one hairline, on its trailing edge, following the trailing corner, and
///   none on its leading edge or its top. Two sheets side by side share the one line.
struct StackSheet: ViewModifier {
    static let cornerRadius: CGFloat = 12

    let isLifted: Bool
    let roundsLeading: Bool
    let roundsTrailing: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let leading = roundsLeading ? Self.cornerRadius : 0
        let trailing = roundsTrailing ? Self.cornerRadius : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: leading, topTrailingRadius: trailing, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Style.surface)
            .clipShape(shape)
            .overlay {
                SheetTrailingEdge(radius: trailing, inset: 0.5 / displayScale)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1 / displayScale)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .shadow(color: .black.opacity(isLifted ? (colorScheme == .dark ? 0.4 : 0.12) : 0), radius: 10, x: -4, y: 0)
    }
}

/// The hairline down a sheet's trailing edge, round at the top when its corner is.
struct SheetTrailingEdge: Shape {
    var radius: CGFloat
    /// Half a pixel, so the line sits inside the sheet on its edge.
    var inset: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let x = rect.maxX - inset
        path.move(to: CGPoint(x: x, y: rect.maxY))
        if radius > 0.01 {
            path.addLine(to: CGPoint(x: x, y: rect.minY + radius))
            path.addArc(tangent1End: CGPoint(x: x, y: rect.minY + inset),
                        tangent2End: CGPoint(x: x - radius, y: rect.minY + inset), radius: radius)
        } else {
            path.addLine(to: CGPoint(x: x, y: rect.minY))
        }
        return path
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

/// A sheet's leading edge, an invisible strip with the resize pointer. A drag reports how far the
/// pointer is from where it went down, so every step starts from the stack as it was then. A
/// double click puts that sheet back where the layout puts it.
struct StackDrivingEdge: View {
    let label: String
    /// Where the edge is now, from the window's leading edge.
    let value: CGFloat
    let drag: (CGFloat) -> Void
    let end: () -> Void
    let reset: () -> Void

    var body: some View {
        Color.clear
            .frame(width: StackEdgeHandle.width)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag($0.translation.width) }
                    .onEnded { _ in end() }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { reset() })
            .help("Drag to resize or move this pane. Double-click to reset.")
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(value)) points from the leading edge")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: drag(20)
                case .decrement: drag(-20)
                @unknown default: break
                }
                end()
            }
    }
}

/// Each sliding pane's title, left justified in its title bar so it has a good chance of showing
/// while the pane is covered.
@MainActor
enum StackTitles {
    static func title(for content: MainWindowView.Level.Content, model: AppModel, navigator: PaneStackNavigator) -> String {
        switch content {
        case .navigation: return ""
        case .pane(let pane):
            switch pane {
            case .collection(let collection): return collection.title
            case .savedFilter(let id):
                let saved = navigator.savedFilter(id) ?? .everything
                return saved.isEverything ? "All Pull Requests" : saved.name
            case .repository(let fullName):
                return Repository(fullName: fullName).map { model.shorthands.name(for: $0).text } ?? fullName
            case .author(let login): return model.shorthands.name(forLogin: login).text
            case .pullRequest(let id):
                guard let pr = model.index.pullRequest(id: id) else { return "Pull request" }
                return "\(pr.repository.fullName) #\(pr.number)"
            case .listOverview: return "Overview"
            case .groupOverview(let id): return model.listTree.group(id: id)?.title ?? "Overview"
            case .settings: return "Settings"
            case .settingsSection: return PaneStackNavigator.settingsSection(pane)?.title ?? "Settings"
            }
        case .diff(let path): return FileGroups.fileName(of: path)
        case .thread(let id):
            guard let thread = model.selectedPullRequest?.reviewThreads.first(where: { $0.id == id }) else { return "Thread" }
            return "\(FileGroups.fileName(of: thread.path)) · line \(thread.line)"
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
                        // The pane's title bar names the pull request, so the header does not again.
                        PageHeader(model: model, pullRequest: pr, showsReference: false)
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
