import PRInspectorCore
import Observation
import SwiftUI

/// The pull request window: one pull request, the diff on the left and the
/// whole description on the right, each scrolling by itself (Figma row D.7). Nothing appears or
/// hides on scroll.
///
/// It draws with views the rest of the app shares: the diff's rows (`InlineDiffRow`,
/// `SideBySideDiffRow`), the description (`PullRequestDescription`), the four states, tags and
/// counts, and `Style`.
///
/// Open on GitHub is in the title bar (Figma row F.16), and File, Open on GitHub (Command-Return)
/// opens the same. What the window names on GitHub opens with a plain click, as F.12 proposes:
/// the repository, the number, the author, the checks, and each file's ↗.
struct PullRequestWindowView: View {
    let model: AppModel
    let pullRequest: PullRequest
    @State private var diffs: PullRequestWindowDiffs
    @State private var mode: DiffMode
    /// The tab chosen in each folder, by the folder's path: a kind of file's id.
    @State private var chosenKinds: [String: String]
    /// Where the diff mode last chosen is kept for the next window (`DiffMode.remembered`). Nil
    /// in renders, which remember nothing.
    private let windowState: UserDefaults?

    /// `mode` is what a render draws. Without one, the window opens in the mode last chosen in
    /// any pull request window.
    init(model: AppModel, pullRequest: PullRequest, diffs: PullRequestWindowDiffs = PullRequestWindowDiffs(),
         mode: DiffMode? = nil, windowState: UserDefaults? = nil, chosenKinds: [String: String] = [:]) {
        self.model = model
        self.pullRequest = pullRequest
        self.windowState = windowState
        _diffs = State(initialValue: diffs)
        _mode = State(initialValue: mode ?? windowState.map(DiffMode.remembered(in:)) ?? DiffMode.firstChoice)
        _chosenKinds = State(initialValue: chosenKinds)
    }

    static let minimumSize = CGSize(width: 900, height: 520)
    /// The size a pull request's window first opens at.
    static let defaultSize = CGSize(width: 1360, height: 880)

    /// The description's width: about a third of the window, never so narrow that its lines are
    /// short, nor so wide that they are long.
    static func descriptionWidth(for width: CGFloat) -> CGFloat {
        min(max(width * 0.36, 340), 560)
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                PullRequestWindowDiffSide(pullRequest: pullRequest, kinds: model.fileKinds, diffs: diffs, mode: $mode,
                                          chosenKinds: $chosenKinds)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                PullRequestWindowDescriptionSide(model: model, pullRequest: pullRequest)
                    .frame(width: Self.descriptionWidth(for: proxy.size.width))
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .background(Style.surface)
        .environment(\.shorthands, model.shorthands)
        .pullRequestWindowTitleBar(title: PullRequestWindowTitle.text(for: pullRequest)) {
            HStack(spacing: 8) {
                PullRequestWindowOpenOnGitHubButton(address: GitHubAddress.pullRequest(pullRequest.reference))
                // Disabled, as the main window's action buttons are: the app reads pull requests
                // and does not write to GitHub yet, so the tooltip says so. The title bar has no
                // room for the main window's "Read-only for now" line. What the window does after
                // Approve is not decided.
                HStack(spacing: 8) {
                    Button("Comment") {}
                    Button("Approve") {}.buttonStyle(.borderedProminent)
                }
                .disabled(true)
                .help(ReadOnlyNote.help)
            }
            .controlSize(.small)
        }
        // What File, Open on GitHub opens while this window is in front.
        .focusedSceneValue(\.pullRequestWindowAddress, GitHubAddress.pullRequest(pullRequest.reference))
        .task(id: pullRequest.files) { await diffs.load(pullRequest) }
        .onChange(of: mode) { _, chosen in if let windowState { chosen.remember(in: windowState) } }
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

// MARK: - The diff

/// The left side: a bar with the totals, the mode and the Files button, then every folder's
/// files in one scrolling column. Each folder is a card with a tab for each kind of file it has,
/// and shows the files of the chosen kind.
struct PullRequestWindowDiffSide: View {
    let pullRequest: PullRequest
    /// The kinds of file from the configuration, which the tabs are.
    let kinds: FileKinds
    let diffs: PullRequestWindowDiffs
    @Binding var mode: DiffMode
    @Binding var chosenKinds: [String: String]
    @State private var showsFiles = false
    @State private var jump: String?

    static let margin: CGFloat = 16

    var body: some View {
        let folders = PullRequestFileFolder.group(pullRequest.files, kinds: kinds)
        VStack(spacing: 0) {
            bar(folders)
            Divider()
            GeometryReader { proxy in
                let width = max(proxy.size.width - Self.margin * 2, 200)
                ScrollViewReader { scroller in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(folders) { folder in
                                folderSection(folder, isFirst: folder.path == folders.first?.path, width: width)
                            }
                        }
                        .font(DiffRowMetrics.font)
                        .padding(.horizontal, Self.margin)
                        .padding(.top, 14)
                        .padding(.bottom, 24)
                    }
                    .onChange(of: jump) { _, path in
                        guard let path else { return }
                        // After the folder's tab has changed, so the file is in the column.
                        Task { @MainActor in
                            await Task.yield()
                            scroller.scrollTo(path, anchor: .top)
                            jump = nil
                        }
                    }
                }
            }
        }
        .background(Style.pageBackground)
    }

    private func bar(_ folders: [PullRequestFileFolder]) -> some View {
        HStack(spacing: 10) {
            Text("Diff").font(.system(size: 13, weight: .semibold))
            HStack(spacing: 6) {
                Text(pullRequest.files.count == 1 ? "1 file" : "\(pullRequest.files.count) files").foregroundStyle(.secondary)
                Text(verbatim: "+\(pullRequest.additions)").foregroundStyle(Style.added)
                Text(verbatim: "−\(pullRequest.deletions)").foregroundStyle(Style.removed)
            }
            .font(.system(size: 12).monospacedDigit())
            Spacer(minLength: 8)
            Picker("Diff mode", selection: $mode) {
                Text("Two-up").tag(DiffMode.sideBySide)
                Text("Inline").tag(DiffMode.inline)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Show the old and new file side by side, or in one column")
            Button {
                showsFiles.toggle()
            } label: {
                Label("Files", systemImage: "chevron.down").labelStyle(TrailingIconLabelStyle())
            }
            .help("Jump to a file")
            .popover(isPresented: $showsFiles, arrowEdge: .bottom) {
                PullRequestWindowFilesPopover(folders: folders) { file in
                    let folder = PullRequestFileFolder.folder(of: file.path)
                    chosenKinds[folder] = kinds.kind(of: file.path).id
                    showsFiles = false
                    jump = file.path
                }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, Self.margin)
        .frame(height: 40)
        .background(Style.surface)
    }

    private func kind(of folder: PullRequestFileFolder) -> FileKind? {
        if let chosen = chosenKinds[folder.path], let kind = folder.kinds.first(where: { $0.id == chosen }) { return kind }
        return folder.firstKind
    }

    @ViewBuilder
    private func folderSection(_ folder: PullRequestFileFolder, isFirst: Bool, width: CGFloat) -> some View {
        let kind = kind(of: folder)
        PullRequestWindowFolderHeader(folder: folder, kind: kind) { chosenKinds[folder.path] = $0.id }
            .padding(.top, isFirst ? 0 : 14)
        ForEach(kind.map { folder.files(of: $0) } ?? [], id: \.path) { file in
            PullRequestWindowFileHeader(file: file, address: GitHubAddress.file(file, in: pullRequest))
                .cardSides()
                .id(file.path)
            fileRows(file, width: width - 2)
        }
        PullRequestWindowCardFoot()
    }

    @ViewBuilder
    private func fileRows(_ file: ChangedFile, width: CGFloat) -> some View {
        let rowHeight = DiffRowMetrics.rowHeight
        if let document = diffs.document(for: file) {
            let language = SyntaxTint.Language(path: document.path)
            switch document.body {
            case .lines:
                switch mode {
                case .inline:
                    ForEach(document.rows) { row in
                        InlineDiffRow(row: row, language: language, shift: 0)
                            .frame(width: width, height: rowHeight, alignment: .leading)
                            .cardSides()
                    }
                case .sideBySide:
                    ForEach(document.sideBySideRows) { row in
                        SideBySideDiffRow(row: row, half: (width - 1) / 2, language: language, shift: 0)
                            .frame(width: width, height: rowHeight, alignment: .leading)
                            .cardSides()
                    }
                }
            case .binary:
                note("Binary file, not shown")
            case .renamedWithoutChanges:
                note("Renamed from \(document.previousPath ?? "another path") without changes")
            case .noPatch:
                note("No changes to show")
            case .unreadable(let problem):
                note("The patch for this file could not be read: \(problem)")
            }
        } else {
            note("Loading\u{2026}")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(Style.surface)
            .cardSides()
    }
}

/// "Files" with its arrow after the word, as a pop-up button reads.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

/// A folder's card top: its path, a tab for each kind of file in it with how many, and the
/// folder's line counts.
struct PullRequestWindowFolderHeader: View {
    let folder: PullRequestFileFolder
    let kind: FileKind?
    let choose: (FileKind) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(folder.title)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.head)
                .layoutPriority(1)
                .textSelection(.enabled)
            HStack(spacing: 4) {
                ForEach(folder.kinds) { tab in
                    PullRequestWindowKindTab(kind: tab, count: folder.count(of: tab), isChosen: tab == kind) { choose(tab) }
                }
            }
            .fixedSize()
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text(verbatim: "+\(folder.additions)").foregroundStyle(Style.added)
                Text(verbatim: "−\(folder.deletions)").foregroundStyle(Style.removed)
            }
            .font(.system(size: 12).monospacedDigit())
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: Style.cornerRadius, topTrailingRadius: Style.cornerRadius)
                .fill(Color.primary.opacity(0.04))
                .background(UnevenRoundedRectangle(topLeadingRadius: Style.cornerRadius, topTrailingRadius: Style.cornerRadius).fill(Style.surface))
        )
        .overlay(
            UnevenRoundedRectangle(topLeadingRadius: Style.cornerRadius, topTrailingRadius: Style.cornerRadius)
                .strokeBorder(Style.hairline, lineWidth: 1)
                .mask(Rectangle().padding(.bottom, -1))
        )
        .overlay(alignment: .bottom) { Rectangle().fill(Style.hairline).frame(height: 1) }
    }
}

/// One kind of file's tab in a folder's card: "Code 4".
struct PullRequestWindowKindTab: View {
    let kind: FileKind
    let count: Int
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(kind.name)
                Text(verbatim: "\(count)").foregroundStyle(isChosen ? AnyShapeStyle(Style.surface.opacity(0.75)) : AnyShapeStyle(.tertiary))
            }
            .font(.system(size: 11, weight: .medium))
            // The chosen tab is the text color filled in, with the page's color for its words, so it
            // reads the same in light and dark.
            .foregroundStyle(isChosen ? AnyShapeStyle(Style.surface) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(isChosen ? AnyShapeStyle(Color.primary.opacity(0.82)) : AnyShapeStyle(Color.primary.opacity(0.06))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Show the \(kind.name.lowercased()) files in this folder")
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }
}

/// A file's line inside its folder's card: its name, what happened to it, its counts, and a ↗
/// that opens it on GitHub at the pull request's last commit, or, removed, in its changes there.
struct PullRequestWindowFileHeader: View {
    let file: ChangedFile
    let address: URL

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let previous = file.previousPath, file.changeKind == .renamed {
                    Text("\(Text(previous).foregroundStyle(.secondary)) → \(Text(PullRequestFileFolder.name(of: file.path)))")
                } else {
                    Text(PullRequestFileFolder.name(of: file.path))
                }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .truncationMode(.head)
            .textSelection(.enabled)
            switch file.changeKind {
            case .added: Tag(text: "added", color: Style.added)
            case .removed: Tag(text: "deleted", color: Style.removed)
            case .renamed: Tag(text: "renamed", color: .blue)
            case .modified: EmptyView()
            }
            Spacer(minLength: 8)
            FileCounts(file: file).font(.system(size: 11.5))
            GitHubLink(address: address) {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .help(file.changeKind == .removed ? "Open this file in the pull request\u{2019}s changes on GitHub"
                  : "Open this file on GitHub as it is at the pull request\u{2019}s last commit")
            .accessibilityLabel("Open \(PullRequestFileFolder.name(of: file.path)) on GitHub")
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .frame(maxWidth: .infinity)
        .background(Style.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(Style.hairline.opacity(0.6)).frame(height: 1) }
        .help(file.path)
    }
}

/// The bottom of a folder's card.
struct PullRequestWindowCardFoot: View {
    var body: some View {
        UnevenRoundedRectangle(bottomLeadingRadius: Style.cornerRadius, bottomTrailingRadius: Style.cornerRadius)
            .fill(Style.surface)
            .overlay(
                UnevenRoundedRectangle(bottomLeadingRadius: Style.cornerRadius, bottomTrailingRadius: Style.cornerRadius)
                    .strokeBorder(Style.hairline, lineWidth: 1)
                    .mask(Rectangle().padding(.top, -1))
            )
            .frame(height: 8)
    }
}

extension View {
    /// The card's left and right edges, drawn on each line of it, so a folder's card can be a
    /// run of lazily drawn lines.
    fileprivate func cardSides() -> some View {
        self
            .padding(.horizontal, 1)
            .overlay(alignment: .leading) { Rectangle().fill(Style.hairline).frame(width: 1) }
            .overlay(alignment: .trailing) { Rectangle().fill(Style.hairline).frame(width: 1) }
    }
}

/// The Files popover: every file by folder, with its kind and counts. Choosing one shows its
/// folder's tab for that kind and scrolls the diff to it.
struct PullRequestWindowFilesPopover: View {
    let folders: [PullRequestFileFolder]
    let choose: (ChangedFile) -> Void

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(folders) { folder in
                    Text(folder.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 3)
                    ForEach(folder.files, id: \.path) { file in
                        Button { choose(file) } label: {
                            HStack(spacing: 8) {
                                Text(PullRequestFileFolder.name(of: file.path))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(folder.kind(of: file)?.name ?? "")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                                Spacer(minLength: 8)
                                FileCounts(file: file).font(.system(size: 11))
                            }
                            .font(.system(size: 12))
                            .padding(.horizontal, 12)
                            .frame(height: 24)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(file.path)
                    }
                }
            }
            .padding(.bottom, 8)
        }
        .frame(width: 380)
        .frame(maxHeight: 480)
    }
}

// MARK: - The description

/// The right side: the title, where it is and who wrote it, the four states, the line counts by
/// kind of file, then the whole description, never cut short.
struct PullRequestWindowDescriptionSide: View {
    let model: AppModel
    let pullRequest: PullRequest

    var body: some View {
        let shorthands = model.shorthands
        let addresses = PullRequestAddresses(pullRequest)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                Text(pullRequest.title)
                    .font(.system(size: 19, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                // "acme/api #4826 · ada-park": the repository, the number and the author each open
                // on GitHub.
                HStack(spacing: 0) {
                    GitHubLink(address: addresses.repository) { Text(verbatim: pullRequest.repository.fullName) }
                    Text(verbatim: " ")
                    GitHubLink(address: addresses.pullRequest) { Text(verbatim: "#\(pullRequest.number)") }
                    Text(verbatim: " · ").foregroundStyle(.tertiary)
                    GitHubLink(address: addresses.author) {
                        Text(model.index.viewer.isViewer(pullRequest.author) ? "you" : shorthands.name(for: pullRequest.author).text)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                // The four states, where the status badge was until 2026-11-30. The checks open
                // the checks on GitHub.
                PullRequestStatesLine(states: model.states(for: pullRequest), baseBranch: pullRequest.baseBranch,
                                      checksAddress: addresses.checks)
                PullRequestWindowWrappingRow(spacing: 6) {
                    ForEach(PullRequestKindTotal.totals(pullRequest.files, kinds: model.fileKinds)) { total in
                        PullRequestWindowKindTotal(total: total)
                    }
                }
                PullRequestDescription(pullRequest: pullRequest)
                    .font(Style.body)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Style.surface)
    }
}

/// "Code +210 −180".
struct PullRequestWindowKindTotal: View {
    let total: PullRequestKindTotal

    var body: some View {
        HStack(spacing: 4) {
            Text(total.kind.name).foregroundStyle(.secondary)
            Text(verbatim: "+\(total.additions)").foregroundStyle(Style.added)
            Text(verbatim: "−\(total.deletions)").foregroundStyle(Style.removed)
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 5).strokeBorder(Style.hairline, lineWidth: 1))
        .help(total.files == 1 ? "1 \(total.kind.name.lowercased()) file" : "\(total.files) \(total.kind.name.lowercased()) files")
    }
}

/// Lays its views out in a row, starting a new row when the next would not fit.
struct PullRequestWindowWrappingRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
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
            y += row.height + spacing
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
