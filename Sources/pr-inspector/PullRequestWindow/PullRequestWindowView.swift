import PRInspectorCore
import Observation
import SwiftUI

/// The pull request window: one pull request as a set of lenses (Figma rows F.8, F.14, F.16,
/// G.2 and G.4). The title bar names the pull request, centered. The header says where and who in
/// the list row's words, with what acts on the whole pull request at its right end: Approve with a
/// menu that holds View on GitHub and Comment, then the sidebar toggle. Under it a bar of
/// lenses, Description, Changes, Checks, Conversation and Commits, and the chosen one gets the
/// room. There is no main one. Under the lens bar, a toolbar for the open lens: the Files toggle
/// at its far left, and for Changes the kinds of file as filters and Aa (G.2). Two panels, Files
/// and Description, are each hidden, docked beside the lens, or floating over it: a docked panel
/// has buttons to detach and to close it, a floating one to pin it and to close it. The header's
/// sidebar toggle brings Description back, and the toolbar's Files toggle brings Files back.
///
/// The arrangement, the lens and where the panels are, is window state
/// (`PullRequestWindowArrangement`), kept as the diff mode is: each window keeps its own, and a
/// new window opens as the last one was left.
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
    /// The file last chosen in the Files panel, by path, which the panel marks.
    @State private var chosenFile: String?
    /// The file the Changes lens is to scroll to, set by the Files panel and cleared once there.
    @State private var jump: String?
    /// The files and folders folded in the Changes lens. Window state, like the kind filter: it
    /// lasts while the window is open, and each window opens with everything unfolded.
    @State private var folds: PullRequestWindowFolds
    /// Where the diff mode and the arrangement last chosen are kept for the next window. Nil in
    /// renders, which remember nothing.
    private let windowState: UserDefaults?

    /// `mode` and `arrangement` are what a render draws. Without them, the window opens as the
    /// last pull request window was left.
    init(model: AppModel, pullRequest: PullRequest, diffs: PullRequestWindowDiffs = PullRequestWindowDiffs(),
         mode: DiffMode? = nil, arrangement: PullRequestWindowArrangement? = nil, windowState: UserDefaults? = nil,
         kindFilter: PullRequestKindFilter = .everything, folds: PullRequestWindowFolds = PullRequestWindowFolds()) {
        self.model = model
        self.pullRequest = pullRequest
        self.windowState = windowState
        _diffs = State(initialValue: diffs)
        _mode = State(initialValue: mode ?? windowState.map(DiffMode.remembered(in:)) ?? DiffMode.firstChoice)
        _arrangement = State(initialValue: arrangement ?? windowState.map(PullRequestWindowArrangement.remembered(in:))
                             ?? PullRequestWindowArrangement.firstChoice)
        _kindFilter = State(initialValue: kindFilter)
        _folds = State(initialValue: folds)
    }

    static let minimumSize = CGSize(width: 900, height: 520)
    /// The size a pull request's window first opens at.
    static let defaultSize = CGSize(width: 1360, height: 880)

    /// The docked description's width: about a third of the window, never so narrow that its
    /// lines are short, nor so wide that they are long.
    static func descriptionWidth(for width: CGFloat) -> CGFloat {
        min(max(width * 0.36, 340), 560)
    }

    /// The docked Files panel's width.
    static let filesWidth: CGFloat = 250

    var body: some View {
        let row = PullRequestTableRow(pullRequest: pullRequest, states: model.states(for: pullRequest), now: model.now,
                                      shorthands: model.shorthands)
        let folders = PullRequestFileFolder.group(pullRequest.files, kinds: model.fileKinds)
        let hidden = kindFilter.hiddenSummary(PullRequestKindTotal.totals(pullRequest.files, kinds: model.fileKinds))
        GeometryReader { proxy in
            VStack(spacing: 0) {
                PullRequestWindowHeader(row: row) { headerActions }
                Divider()
                PullRequestWindowLensBar(pullRequest: pullRequest, lens: arrangement.lens,
                                         choose: { arrangement = arrangement.choosing($0) }) { EmptyView() }
                Divider()
                PullRequestWindowLensToolbar(pullRequest: pullRequest, lens: arrangement.lens, kinds: model.fileKinds,
                                             arrangement: $arrangement, filter: $kindFilter, mode: $mode,
                                             settings: model.diffSettings) { model.changeDiffSettings($0) }
                Divider()
                HStack(spacing: 0) {
                    if arrangement.draws(.files), arrangement.place(of: .files) == .docked {
                        filesPanel(folders)
                            .frame(width: Self.filesWidth)
                            .background(Style.surface)
                        Divider()
                    }
                    lenses(folders, hidden: hidden)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .topLeading) {
                            if arrangement.draws(.files), arrangement.place(of: .files) == .floating {
                                GeometryReader { space in
                                    filesPanel(folders)
                                        .frame(width: Self.filesWidth,
                                               height: min(PullRequestWindowFilesPanel.height(folders), space.size.height - 28))
                                        .pullRequestWindowFloatingCard()
                                        .padding(14)
                                }
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if arrangement.draws(.description), arrangement.place(of: .description) == .floating {
                                descriptionPanel(scrollsOnlyWhenNeeded: true)
                                    .frame(width: 360)
                                    .pullRequestWindowFloatingCard()
                                    .padding(14)
                            }
                        }
                        .clipped()
                    if arrangement.draws(.description), arrangement.place(of: .description) == .docked {
                        Divider()
                        descriptionPanel(scrollsOnlyWhenNeeded: false)
                            .frame(width: Self.descriptionWidth(for: proxy.size.width))
                            .frame(maxHeight: .infinity)
                            .background(Style.surface)
                    }
                }
            }
        }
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

    // MARK: The lenses

    /// The chosen lens. The Changes lens stays under the others while they show, so going back
    /// to it finds the diff where it was left.
    @ViewBuilder
    private func lenses(_ folders: [PullRequestFileFolder], hidden: PullRequestKindFilter.Hidden?) -> some View {
        let lens = arrangement.lens
        ZStack {
            PullRequestWindowChangesLens(pullRequest: pullRequest, folders: folders, diffs: diffs, mode: mode,
                                         settings: model.diffSettings, filter: $kindFilter, hidden: hidden, jump: $jump,
                                         folds: $folds)
                .opacity(lens == .changes ? 1 : 0)
                .allowsHitTesting(lens == .changes)
                .accessibilityHidden(lens != .changes)
            if lens != .changes {
                Group {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Style.surface)
            }
        }
    }

    // MARK: The panels

    private func filesPanel(_ folders: [PullRequestFileFolder]) -> some View {
        PullRequestWindowPanelFrame(panel: .files, count: pullRequest.fileCount, arrangement: $arrangement) {
            PullRequestWindowFilesPanel(folders: folders, chosen: chosenFile) { file in
                // A file of a kind the toolbar hides turns its kind back on, so it can be shown.
                kindFilter = kindFilter.showing(model.fileKinds.kind(of: file.path))
                chosenFile = file.path
                // A folded file, or a file in a folded folder, unfolds, so the jump lands on its lines.
                folds.reveal(file: file.path)
                arrangement = arrangement.choosing(.changes)
                jump = file.path
            }
        }
    }

    private func descriptionPanel(scrollsOnlyWhenNeeded: Bool) -> some View {
        PullRequestWindowPanelFrame(panel: .description, count: nil, arrangement: $arrangement) {
            PullRequestWindowDescriptionPanel(model: model, pullRequest: pullRequest, scrollsOnlyWhenNeeded: scrollsOnlyWhenNeeded)
        }
    }

    // MARK: The header's actions

    /// Approve with its menu, then the sidebar toggle, which shows and hides the Description
    /// panel until the sidebar holds more (Figma row G.4).
    private var headerActions: some View {
        Group {
            PullRequestWindowApproveButton(address: GitHubAddress.pullRequest(pullRequest.reference))
            PullRequestWindowRegionToggle(panel: .description, symbol: "sidebar.right", arrangement: $arrangement)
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
