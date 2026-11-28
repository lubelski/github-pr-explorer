import GitHubPRExplorerCore
import SwiftUI

/// The main window as one stack of panes over a navigation list, behind the `paneStackWindow`
/// experiment (Figma row 21). With the experiment off the app draws `MainWindowView`, as it
/// always has.
///
/// The base is the navigation list, 200 points at the leading edge, beside a dashboard of
/// everything in the index. Choosing a row slides its list in from the list's trailing edge, a
/// list 300 points wide with its empty state beside it, and every drill-in after that is one
/// more pane over the one before: another list, a pull request's page, its diff, a thread.
///
/// Nothing changes shape when it is covered. Each pane is drawn as it is on top and the pane
/// over it only hides part of it. A covered pane always peeks out by at least 48 points
/// (`WindowStackLayout`). A list whose whole width shows stays live: a click or the arrow keys
/// in it choose another row, which replaces what is above it. A click on a peek, or on a
/// covered page or diff, goes back to that pane. Escape closes one pane at a time.
struct PaneStackWindowView: View {
    @Bindable var model: AppModel
    @Bindable var navigator: PaneStackNavigator
    var updater: AppUpdater

    @State private var windowWidth: CGFloat = 0
    @Environment(\.openSettings) private var openSettings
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
            TitleBarStatus(model: model, updater: updater, compact: windowWidth < MainWindowView.compactTitleBarWidth,
                           openSettings: { openSettings() })
        }
        .background { shortcuts }
        .environment(\.shorthands, model.shorthands)
        .onAppear {
            navigator.reduceMotion = reduceMotion
            navigator.validate()
            focusFrontmostList()
        }
        .onChange(of: reduceMotion) { _, on in navigator.reduceMotion = on }
        .onChange(of: model.savedFilters.map(\.id)) { _, _ in navigator.validate() }
        .onChange(of: navigator.navigation.entries) { _, _ in focusFrontmostList() }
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
        let id: String

        /// How the stack's layout treats it. With `fileList`, the page shows a tab whose file
        /// list is the diff's navigation, so the page and the diff take their file list widths.
        func layoutPane(fileList: Bool) -> WindowStackLayout.Pane {
            switch content {
            case .navigation: .navigation
            case .pane(let pane): fileList && pane.layoutKind == .page ? .fileListPage : pane.layoutKind
            case .diff: fileList ? .fileListDiff : .diff
            case .thread: .thread
            }
        }

        /// A list's strip stays live while its whole list shows. So does a page whose file list
        /// is the diff's navigation, so a click in the file list swaps the diff.
        func isList(fileList: Bool) -> Bool {
            switch content {
            case .navigation: true
            case .pane(let pane): pane.layoutKind == .list || (fileList && pane.layoutKind == .page)
            case .diff, .thread: false
            }
        }
    }

    /// The navigation list, the panes over it, and over the page its own panes.
    private var levels: [Level] {
        var levels = [Level(depth: 0, content: .navigation, id: "0|navigation")]
        let navigation = navigator.navigation
        for depth in stride(from: 1, through: navigation.depth, by: 1) {
            guard let pane = navigation.pane(at: depth) else { continue }
            levels.append(Level(depth: depth, content: .pane(pane), id: "\(depth)|\(pane.entry)"))
        }
        if navigation.pageDepth != nil {
            let path = model.panePath
            for offset in stride(from: 1, through: path.depth, by: 1) {
                let depth = levels.count
                switch path.pane(at: offset) {
                case .files(let file)?: levels.append(Level(depth: depth, content: .diff(path: file), id: "\(depth)|diff"))
                case .thread(let id)?: levels.append(Level(depth: depth, content: .thread(id: id), id: "\(depth)|thread:\(id)"))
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
        let widths = WindowStackLayout.widths(levels.map { $0.layoutPane(fileList: fileList) }, available: size.width,
                                              diffMode: model.diffMode)
        let edges = widths.leadingEdges
        let tops = topEdges(widths, fileList: fileList)
        let topDepth = levels.count - 1
        return ZStack(alignment: .topLeading) {
            ForEach(levels) { level in
                let depth = level.depth
                let covered = depth < topDepth
                let peeking = covered && (widths.peeking.indices.contains(depth) ? widths.peeking[depth] : false)
                // A list whose whole list shows stays live under the pane over it. A peek, a
                // covered page and a covered diff go back to their pane when clicked.
                let goesBack = covered && (peeking || !level.isList(fileList: fileList))
                paneContent(level, widths: widths)
                    .environment(\.paneStackActions, PaneStackActions(goBack: { navigator.goBack(to: depth - 1) }))
                    .environment(\.paneIsCovered, goesBack)
                    .modifier(PeekPane(goesBack: goesBack, backLabel: backLabel(level), click: { navigator.goBack(to: depth) }))
                    .modifier(PaneCard(level: depth))
                    .padding(.leading, edges.indices.contains(depth) ? edges[depth] : 0)
                    .padding(.top, tops.indices.contains(depth) ? tops[depth] : 0)
                    .transition(depth == 0 ? .identity : PaneMotion.transition(reduceMotion: reduceMotion))
                    .zIndex(Double(depth))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder
    private func paneContent(_ level: Level, widths: WindowStackLayout.Widths) -> some View {
        switch level.content {
        case .navigation:
            NavigationPane(model: model, navigator: navigator, focusedDepth: $focusedDepth, openSettings: { openSettings() })
        case .pane(let pane):
            switch pane {
            case .collection(let collection):
                CollectionPane(model: model, navigator: navigator, collection: collection, depth: level.depth,
                               focusedDepth: $focusedDepth)
            case .savedFilter(let id):
                SavedFilterPane(model: model, navigator: navigator, filterID: id, depth: level.depth)
            case .repository, .author:
                PullRequestListPane(model: model, navigator: navigator, pane: pane, depth: level.depth,
                                    focusedDepth: $focusedDepth)
            case .pullRequest(let id):
                StackPullRequestPage(model: model, navigator: navigator, pullRequestID: id)
            }
        case .diff(let path):
            if let pr = model.selectedPullRequest {
                if fileListSplit != nil {
                    // The file list under it is the navigation, so it has no tree of its own.
                    FileListDiffPane(model: model, pullRequest: pr, path: path, change: animate)
                } else {
                    DiffPane(model: model, pullRequest: pr, path: path, treeIsRail: widths.treeIsRail, change: animate)
                }
            }
        case .thread(let id):
            if let pr = model.selectedPullRequest, let thread = pr.reviewThreads.first(where: { $0.id == id }) {
                ThreadPane(model: model, pullRequest: pr, thread: thread, now: model.now)
                    .frame(width: WindowStackLayout.threadWidth, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Where each pane's top edge sits. Every pane sits `drop` below the one under it, except
    /// that a diff beside the file list starts below a fixed header, which no pane covers, and
    /// a thread over it sits `drop` below that.
    private func topEdges(_ widths: WindowStackLayout.Widths, fileList: Bool) -> [CGFloat] {
        var tops = widths.topEdges
        guard fileList, model.layout.headerIsFixed, let page = navigator.pageDepth, page < tops.count else { return tops }
        for depth in tops.indices where depth > page {
            tops[depth] = tops[page] + navigator.pageHeaderHeight + CGFloat(depth - page - 1) * WindowStackLayout.drop
        }
        return tops
    }

    private func backLabel(_ level: Level) -> String {
        switch level.content {
        case .navigation: "Back to the navigation list"
        case .pane(let pane):
            switch pane {
            case .collection(let collection): "Back to \(collection.title)"
            case .savedFilter(let id): "Back to \(navigator.savedFilter(id)?.name ?? "the list")"
            case .repository(let name): "Back to \(name)"
            case .author(let login): "Back to \(model.shorthands.name(forLogin: login).text)"
            case .pullRequest: "Back to the pull request"
            }
        case .diff: "Back to the files"
        case .thread: "Back to the thread"
        }
    }

    private func animate(_ body: @escaping () -> Void) {
        withAnimation(PaneMotion.animation(reduceMotion: reduceMotion), body)
    }

    /// The frontmost list has the keyboard: the top pane when it is a list, or else the list
    /// under the page, which stays live.
    private func focusFrontmostList() {
        let navigation = navigator.navigation
        var depth = navigation.depth
        while depth > 0, navigation.pane(at: depth)?.layoutKind != .list { depth -= 1 }
        focusedDepth = depth
    }

    // MARK: Keys

    /// Escape closes one pane, and Command-1 to Command-9 choose the favorites in order.
    @ViewBuilder private var shortcuts: some View {
        ZStack {
            if navigator.depth > 0 {
                Button("Back") { navigator.goBack() }
                    .keyboardShortcut(.cancelAction)
            }
            let favorites = NavigationPane.favorites(model)
            ForEach(Array(favorites.prefix(9).enumerated()), id: \.offset) { offset, star in
                Button("Favorite \(offset + 1)") { navigator.choose(.favorite(star), openSettings: {}) }
                    .keyboardShortcut(KeyEquivalent(Character("\(offset + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

/// A covered pane that a click takes back to: a peek, or a page or diff under another pane.
/// It is not dimmed or restyled, since nothing changes because a pane is covered. It is still
/// and hidden from accessibility apart from a "Back to" button.
struct PeekPane: ViewModifier {
    let goesBack: Bool
    let backLabel: String
    let click: () -> Void

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!goesBack)
            .accessibilityHidden(goesBack)
            .overlay {
                if goesBack {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture(perform: click)
                        .accessibilityElement()
                        .accessibilityLabel(Text(backLabel))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { click() }
                        .help(backLabel)
                }
            }
    }
}

/// A pull request's page in the stack: its header and its blocks. Its diff and thread are
/// panes of the window's stack, over it.
struct StackPullRequestPage: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pullRequestID: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                    StackPageBlocks(model: model, pullRequest: pr)
                }
            }
            .id(pr.id)
            .background(Style.pageBackground)
            .environment(\.pageActions, PageActions(
                openFilePath: model.panePath.openFilePath,
                openFile: { path in change { model.openFile(path) } },
                showThread: { id in change { model.showThread(id, in: pr) } }))
        } else {
            ContentUnavailableView("Not in the Index", systemImage: "arrow.triangle.pull",
                                   description: Text("This pull request is not in the index right now."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func change(_ body: @escaping () -> Void) {
        withAnimation(PaneMotion.animation(reduceMotion: reduceMotion), body)
    }
}
