import PRInspectorCore
import Observation
import SwiftUI

/// The pull request window: one pull request as a set of lenses, each a tab (Figma rows F.8,
/// F.14, F.16, G.2 and G.4). The title bar names the pull request, centered. The header says where
/// and who in the list row's words, with what acts on the whole pull request at its right end:
/// Approve with a menu that holds View on GitHub and Comment, then the sidebar toggle. Under it the
/// body is a main area and a sidebar, side by side, with a handle between them that sets the
/// sidebar's width. Each has its own strip of tabs: by default Changes, Checks, Conversation and
/// Commits in the main area and Description in the sidebar. A tab dragged from one strip to the
/// other lives there. The sidebar toggle shows and hides the sidebar, and the main area takes the
/// room. There is no main lens. The Changes tab has a toolbar of its own (G.2): the Files toggle
/// at its far left, which shows the list of files as a column at the tab's leading side, the kinds
/// of file as filters, and Aa.
///
/// The arrangement, which tab is where and chosen, the sidebar's width and whether it and the
/// list of files show, is window state (`PullRequestWindowArrangement`), kept as the diff mode
/// is: each window keeps its own, and a new window opens as the last one was left.
///
/// View on GitHub is in Approve's menu, and File, Open on GitHub (Command-Return) opens the same.
/// What the window names on GitHub opens with a plain click, as F.12 proposes.
struct PullRequestWindowView: View {
    let model: AppModel
    let pullRequest: PullRequest
    @State private var diffs: PullRequestWindowDiffs
    @State private var mode: DiffMode
    /// The kinds of file the Changes lens shows, set in its toolbar. Window state that lasts while
    /// the window is open: every window opens with every kind on (`PullRequestKindFilter`).
    @State private var kindFilter: PullRequestKindFilter
    @State private var arrangement: PullRequestWindowArrangement
    /// The file last chosen in the list of files, by path, which the list marks.
    @State private var chosenFile: String?
    /// The file the Changes lens is to scroll to, set by the list of files and cleared once there.
    @State private var jump: String?
    /// The files and folders folded in the Changes lens. Window state, like the kind filter: it
    /// lasts while the window is open, and each window opens with everything unfolded.
    @State private var folds: PullRequestWindowFolds
    /// The tab being dragged, if one is.
    @State private var tabDrag: PullRequestWindowTabDrag?
    /// Where each tab is drawn, for a drag to say where it would land.
    @State private var tabFrames: [PullRequestWindowLens: CGRect] = [:]
    /// The sidebar's width while its handle is dragged, and the width it had when the drag
    /// began. The arrangement takes the width when the drag ends, so it is not written to
    /// `UserDefaults` on every move.
    @State private var sidebarDrag: (start: CGFloat, width: CGFloat)?
    /// Where the diff mode and the arrangement last chosen are kept for the next window. Nil in
    /// renders, which remember nothing.
    private let windowState: UserDefaults?

    /// `mode` and `arrangement` are what a render draws. Without them, the window opens as the
    /// last pull request window was left. `tabDrag` draws a drag in progress, for renders.
    init(model: AppModel, pullRequest: PullRequest, diffs: PullRequestWindowDiffs = PullRequestWindowDiffs(),
         mode: DiffMode? = nil, arrangement: PullRequestWindowArrangement? = nil, windowState: UserDefaults? = nil,
         kindFilter: PullRequestKindFilter = .everything, folds: PullRequestWindowFolds = PullRequestWindowFolds(),
         tabDrag: PullRequestWindowTabDrag? = nil) {
        self.model = model
        self.pullRequest = pullRequest
        self.windowState = windowState
        _diffs = State(initialValue: diffs)
        _mode = State(initialValue: mode ?? windowState.map(DiffMode.remembered(in:)) ?? DiffMode.firstChoice)
        _arrangement = State(initialValue: arrangement ?? windowState.map(PullRequestWindowArrangement.remembered(in:))
                             ?? PullRequestWindowArrangement.firstChoice)
        _kindFilter = State(initialValue: kindFilter)
        _folds = State(initialValue: folds)
        _tabDrag = State(initialValue: tabDrag)
    }

    static let minimumSize = CGSize(width: 900, height: 520)
    /// The size a pull request's window first opens at.
    static let defaultSize = CGSize(width: 1360, height: 880)

    /// The list of files' width at the Changes tab's leading side: 250 points, or less in a
    /// narrow area, so the diff keeps most of it.
    static func filesWidth(for areaWidth: CGFloat) -> CGFloat {
        min(250, max(areaWidth * 0.4, 160))
    }

    var body: some View {
        let row = PullRequestTableRow(pullRequest: pullRequest, states: model.states(for: pullRequest), now: model.now,
                                      shorthands: model.shorthands)
        let folders = PullRequestFileFolder.group(pullRequest.files, kinds: model.fileKinds)
        let hidden = kindFilter.hiddenSummary(PullRequestKindTotal.totals(pullRequest.files, kinds: model.fileKinds))
        VStack(spacing: 0) {
            PullRequestWindowHeader(row: row) { headerActions }
            Divider()
            GeometryReader { proxy in
                let widths = areaWidths(proxy.size.width)
                HStack(spacing: 0) {
                    area(.main, width: widths.main, mainWidth: widths.main, folders: folders, hidden: hidden)
                        .frame(width: widths.main)
                    if arrangement.showsSidebar {
                        PullRequestWindowResizeHandle(drag: { dragSidebar(by: $0, from: widths.sidebar, in: proxy.size.width) },
                                                      end: endSidebarDrag)
                        area(.sidebar, width: widths.sidebar, mainWidth: widths.main, folders: folders, hidden: hidden)
                            .frame(width: widths.sidebar)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .overlay {
                    if let tabDrag {
                        PullRequestWindowTabGhost(lens: tabDrag.lens, count: tabDrag.lens.count(for: pullRequest),
                                                  lands: tabDrag.target != nil)
                            .fixedSize()
                            .position(tabDrag.location)
                    }
                }
                .coordinateSpace(.named(PullRequestWindowBodySpace.name))
                .onPreferenceChange(PullRequestWindowTabFrames.self) { tabFrames = $0 }
            }
        }
        .background { PullRequestWindowTabKeys { arrangement = arrangement.choosing($0) } }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .background(Style.surface)
        .environment(\.shorthands, model.shorthands)
        .pullRequestWindowTitleBar(windowTitle: PullRequestWindowTitle.text(for: pullRequest),
                                   reference: [row.repository?.text, row.number].compactMap { $0 }.joined(separator: " "),
                                   title: pullRequest.title)
        // What File, Open on GitHub opens while this window is in front.
        .focusedSceneValue(\.pullRequestWindowAddress, GitHubAddress.pullRequest(pullRequest.reference))
        .task(id: pullRequest.files) { await diffs.load(pullRequest) }
        .onChange(of: mode) { _, chosen in if let windowState { chosen.remember(in: windowState) } }
        .onChange(of: arrangement) { _, arranged in if let windowState { arranged.remember(in: windowState) } }
    }

    // MARK: The areas

    /// The main area's and the sidebar's widths in a body this wide, the sidebar's as it is being
    /// dragged, as the person left it, or its first width. The main area takes the rest.
    private func areaWidths(_ width: CGFloat) -> (main: CGFloat, sidebar: CGFloat) {
        guard arrangement.showsSidebar else { return (width, 0) }
        let wanted = sidebarDrag.map { Double($0.width) } ?? arrangement.sidebarWidth
        let sidebar = CGFloat(PullRequestWindowAreaWidths.sidebar(wanted: wanted, in: Double(width),
                                                                  handle: Double(PullRequestWindowResizeHandle.width)))
        return (max(width - sidebar - PullRequestWindowResizeHandle.width, 0), sidebar)
    }

    private func dragSidebar(by distance: CGFloat, from shown: CGFloat, in width: CGFloat) {
        let start = sidebarDrag?.start ?? shown
        let wanted = Double(start - distance)
        let fitted = PullRequestWindowAreaWidths.sidebar(wanted: wanted, in: Double(width),
                                                         handle: Double(PullRequestWindowResizeHandle.width))
        sidebarDrag = (start, CGFloat(fitted))
    }

    private func endSidebarDrag() {
        guard let sidebarDrag else { return }
        arrangement = arrangement.withSidebarWidth(Double(sidebarDrag.width))
        self.sidebarDrag = nil
    }

    /// An area: its strip of tabs, then the chosen tab's lens. The Changes lens stays under the
    /// others in its area while they show, so going back to it finds the diff where it was left.
    private func area(_ area: PullRequestWindowArea, width: CGFloat, mainWidth: CGFloat, folders: [PullRequestFileFolder],
                      hidden: PullRequestKindFilter.Hidden?) -> some View {
        let chosen = arrangement.chosen(in: area)
        return VStack(spacing: 0) {
            PullRequestWindowTabStrip(
                area: area, pullRequest: pullRequest, arrangement: arrangement, dragged: tabDrag?.lens,
                dropPosition: tabDrag?.target?.area == area ? tabDrag?.target?.position : nil,
                choose: { arrangement = arrangement.choosing($0) },
                move: { lens, to in if let moved = arrangement.moving(lens, to: to) { arrangement = moved } },
                drag: { dragTab($0, to: $1, mainWidth: mainWidth) }, drop: { dropTab($0, at: $1, mainWidth: mainWidth) })
            ZStack {
                if arrangement.area(of: .changes) == area {
                    changesTab(width: width, folders: folders, hidden: hidden)
                        .opacity(chosen == .changes ? 1 : 0)
                        .allowsHitTesting(chosen == .changes)
                        .accessibilityHidden(chosen != .changes)
                }
                if let chosen, chosen != .changes {
                    lens(chosen)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Style.surface)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(area == .main ? "Main area" : "Sidebar")
    }

    @ViewBuilder
    private func lens(_ lens: PullRequestWindowLens) -> some View {
        switch lens {
        case .description:
            PullRequestWindowDescriptionLens(model: model, pullRequest: pullRequest)
        case .checks:
            PullRequestWindowChecksLens(pullRequest: pullRequest, now: model.now)
        case .conversation:
            PullRequestWindowConversationLens(model: model, pullRequest: pullRequest)
        case .commits:
            PullRequestWindowCommitsLens(model: model, pullRequest: pullRequest)
        case .changes:
            EmptyView()
        }
    }

    /// The Changes tab: its toolbar, then the list of files when the Files toggle shows it, and
    /// the diff.
    private func changesTab(width: CGFloat, folders: [PullRequestFileFolder], hidden: PullRequestKindFilter.Hidden?) -> some View {
        let showsFiles = Binding(get: { arrangement.showsFiles }, set: { arrangement = arrangement.showingFiles($0) })
        return VStack(spacing: 0) {
            PullRequestWindowChangesToolbar(pullRequest: pullRequest, kinds: model.fileKinds, showsFiles: showsFiles,
                                            filter: $kindFilter, mode: $mode, settings: model.diffSettings) {
                model.changeDiffSettings($0)
            }
            Divider()
            HStack(spacing: 0) {
                if arrangement.showsFiles {
                    filesColumn(folders)
                        .frame(width: Self.filesWidth(for: width))
                        .background(Style.surface)
                    Divider()
                }
                PullRequestWindowChangesLens(pullRequest: pullRequest, folders: folders, diffs: diffs, mode: mode,
                                             settings: model.diffSettings, filter: $kindFilter, hidden: hidden, jump: $jump,
                                             folds: $folds)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func filesColumn(_ folders: [PullRequestFileFolder]) -> some View {
        PullRequestWindowFilesColumn(folders: folders, chosen: chosenFile) { file in
            // A file of a kind the toolbar hides turns its kind back on, so it can be shown.
            kindFilter = kindFilter.showing(model.fileKinds.kind(of: file.path))
            chosenFile = file.path
            // A folded file, or a file in a folded folder, unfolds, so the jump lands on its lines.
            folds.reveal(file: file.path)
            jump = file.path
        }
    }

    // MARK: Dragging a tab

    private func dragTab(_ lens: PullRequestWindowLens, to location: CGPoint, mainWidth: CGFloat) {
        tabDrag = PullRequestWindowTabDrag(lens: lens, location: location, target: target(for: lens, at: location, mainWidth: mainWidth))
    }

    private func dropTab(_ lens: PullRequestWindowLens, at location: CGPoint, mainWidth: CGFloat) {
        if let target = target(for: lens, at: location, mainWidth: mainWidth), let moved = arrangement.moving(lens, to: target.area, at: target.position) {
            arrangement = moved
        }
        tabDrag = nil
    }

    /// Where a tab dragged to this point would land: the area under the pointer, and the position
    /// among its tabs by their middles. Nil above the body, or where it may not go.
    private func target(for lens: PullRequestWindowLens, at point: CGPoint, mainWidth: CGFloat) -> PullRequestWindowTabDrag.Target? {
        guard point.y >= 0 else { return nil }
        let area: PullRequestWindowArea = arrangement.showsSidebar && point.x >= mainWidth ? .sidebar : .main
        guard arrangement.canMove(lens, to: area) else { return nil }
        let tabs = arrangement.tabs(in: area)
        let middles = tabs.compactMap { tabFrames[$0].map { Double($0.midX) } }
        guard middles.count == tabs.count else { return .init(area: area, position: tabs.count) }
        return .init(area: area, position: PullRequestWindowTabDrop.position(atX: Double(point.x), middles: middles))
    }

    // MARK: The header's actions

    /// Approve with its menu, then the sidebar toggle (Figma row G.4).
    private var headerActions: some View {
        Group {
            PullRequestWindowApproveButton(address: GitHubAddress.pullRequest(pullRequest.reference))
            PullRequestWindowToggle(symbol: "sidebar.right", name: "the sidebar",
                                    isOn: Binding(get: { arrangement.showsSidebar },
                                                  set: { arrangement = arrangement.showingSidebar($0) }))
        }
    }
}

/// The diff documents of one window, built off the main thread in file order the first time the
/// window shows its pull request, and kept for as long as the window is open. A file whose patch
/// changes gets a new document, since a document is kept under the file it was built from.
@MainActor
@Observable
final class PullRequestWindowDiffs {
    private(set) var documents: [ChangedFile: DiffDocument] = [:]

    func document(for file: ChangedFile) -> DiffDocument? { documents[file] }

    func load(_ pullRequest: PullRequest) async {
        let threads = pullRequest.reviewThreads
        for file in pullRequest.files where documents[file] == nil {
            if Task.isCancelled { return }
            let document = await Task.detached(priority: .userInitiated) {
                DiffDocument(file: file, threads: threads)
            }.value
            documents[file] = document
        }
    }

    /// Builds every document now, for renders that cannot wait.
    func buildNow(_ pullRequest: PullRequest) {
        for file in pullRequest.files where documents[file] == nil {
            documents[file] = DiffDocument(file: file, threads: pullRequest.reviewThreads)
        }
    }
}

/// Lays its views out in a row, starting a new row when the next would not fit. `lineSpacing`
/// is between rows, and is `spacing` unless given.
struct PullRequestWindowWrappingRow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat?

    private var rowGap: CGFloat { lineSpacing ?? spacing }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + rowGap * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + rowGap
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
