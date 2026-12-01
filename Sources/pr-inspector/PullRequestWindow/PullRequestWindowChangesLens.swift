import PRInspectorCore
import SwiftUI

/// The Changes lens: every folder's files in one scrolling column. Each folder is a card with a
/// tab for each kind of file it has, and shows the files of the chosen kind. Its controls, the
/// line counts, the diff's helpers, the size of its code and the diff mode, sit at the end of the
/// lens bar (`PullRequestWindowChangesControls`), and the Files panel jumps to a file (`jump`).
///
/// The diff is drawn as `settings` says (`DiffSettings`, from `settings.json`): whitespace hidden
/// or not, changed words marked inside one line, unchanged lines gray, line numbers, and the
/// code's size and spacing. What a helper hides says so (lean 6 of the inspector round): with
/// whitespace hidden, a file that had lines changed only in whitespace says how many changed
/// lines that left, with a button that shows its whitespace again.
struct PullRequestWindowChangesLens: View {
    let pullRequest: PullRequest
    let folders: [PullRequestFileFolder]
    let diffs: PullRequestWindowDiffs
    let mode: DiffMode
    let settings: DiffSettings
    @Binding var chosenKinds: [String: String]
    /// A file to scroll to, by path. Cleared once there.
    @Binding var jump: String?
    /// Files whose whitespace shows again while whitespace is hidden, by path. Window state, not
    /// a setting: it lasts while the window is open.
    @State private var whitespaceShownIn: Set<String> = []

    static let margin: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width - Self.margin * 2, 200)
            ScrollViewReader { scroller in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(folders) { folder in
                            folderSection(folder, isFirst: folder.path == folders.first?.path, width: width)
                        }
                    }
                    .font(DiffRowMetrics(settings: settings).font)
                    .environment(\.diffSettings, settings)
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
        .background(Style.pageBackground)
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
        let rowHeight = DiffRowMetrics(settings: settings).rowHeight
        if let document = diffs.document(for: file) {
            let language = SyntaxTint.Language(path: document.path)
            let showsWhitespace = whitespaceShownIn.contains(file.path)
            let options = DiffLayout.Options(hidesWhitespace: settings.hidesWhitespace && !showsWhitespace,
                                             marksChangedWords: settings.marksChangedWords)
            if settings.hidesWhitespace, let whitespace = PullRequestWindowWhitespaceNote.Kind(document: document, options: options,
                                                                                               isShownAgain: showsWhitespace) {
                PullRequestWindowWhitespaceNote(kind: whitespace) {
                    if showsWhitespace { whitespaceShownIn.remove(file.path) } else { whitespaceShownIn.insert(file.path) }
                }
                .cardSides()
            }
            switch document.body {
            case .lines:
                if let layout = document.layout(options) {
                    switch mode {
                    case .inline:
                        ForEach(layout.lines) { line in
                            InlineDiffRow(line: line, language: language, shift: 0)
                                .frame(width: width, height: rowHeight, alignment: .leading)
                                .cardSides()
                        }
                    case .sideBySide:
                        ForEach(layout.sideBySideRows) { row in
                            SideBySideDiffRow(row: row, half: (width - 1) / 2, language: language, shift: 0)
                                .frame(width: width, height: rowHeight, alignment: .leading)
                                .cardSides()
                        }
                    }
                }
            case .binary:
                note("Binary file, not shown")
            case .renamedWithoutChanges:
                note("Renamed from \(document.previousPath ?? "another path") without changes")
            case .noPatch:
                note(document.patchIsMissing ? "GitHub sent no patch for this file, as it does for a very large one, so its lines cannot be shown"
                     : "No changes to show")
            case .unreadable(let problem):
                note(document.patchEndsInsideAHunk ? "GitHub cut this file\u{2019}s patch short in the middle of a change, so it could not be read"
                     : "The patch for this file could not be read: \(problem)")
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

/// The Changes lens's controls at the end of the lens bar: the lines added and removed by kind
/// of file where they fit, or else in all, then Hide Whitespace and Line Numbers, the Aa button
/// for the code's size and spacing and the other two helpers, and the diff mode (Figma row
/// F.14). The helpers and the size are settings: they write `settings.json`, through `change`.
struct PullRequestWindowChangesControls: View {
    let pullRequest: PullRequest
    let kinds: FileKinds
    @Binding var mode: DiffMode
    let settings: DiffSettings
    let change: ((inout DiffSettings) -> Void) -> Void

    var body: some View {
        // The widest that fits: the totals by kind of file, then the one total, then the helper
        // buttons as symbols, then without the total.
        ViewThatFits(in: .horizontal) {
            row(compact: false) { kindTotals }
            row(compact: false) { total }
            row(compact: true) { total }
            row(compact: true) { EmptyView() }
        }
        .controlSize(.small)
    }

    private func row(compact: Bool, @ViewBuilder _ totals: () -> some View) -> some View {
        HStack(spacing: 10) {
            totals()
            PullRequestWindowDiffHelpers(settings: settings, change: change, compact: compact)
            Picker("Diff mode", selection: $mode) {
                Text("Two-up").tag(DiffMode.sideBySide)
                Text("Inline").tag(DiffMode.inline)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Show the old and new file side by side, or in one column")
        }
        .fixedSize()
    }

    private var kindTotals: some View {
        HStack(spacing: 6) {
            ForEach(PullRequestKindTotal.totals(pullRequest.files, kinds: kinds)) { total in
                PullRequestWindowKindTotal(total: total)
            }
        }
    }

    private var total: some View {
        HStack(spacing: 5) {
            Text(verbatim: "+\(pullRequest.additions)").foregroundStyle(Style.added)
            Text(verbatim: "\u{2212}\(pullRequest.deletions)").foregroundStyle(Style.removed)
        }
        .font(.system(size: 12).monospacedDigit())
        .fixedSize()
        .help("\(pullRequest.additions) lines added and \(pullRequest.deletions) removed")
    }
}

/// "Code +128 −80": one kind of file's lines added and removed.
struct PullRequestWindowKindTotal: View {
    let total: PullRequestKindTotal

    var body: some View {
        HStack(spacing: 4) {
            Text(total.kind.name).foregroundStyle(.secondary)
            Text(verbatim: "+\(total.additions)").foregroundStyle(Style.added)
            Text(verbatim: "\u{2212}\(total.deletions)").foregroundStyle(Style.removed)
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 5).strokeBorder(Style.hairline, lineWidth: 1))
        .fixedSize()
        .help(total.files == 1 ? "1 \(total.kind.name.lowercased()) file" : "\(total.files) \(total.kind.name.lowercased()) files")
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
