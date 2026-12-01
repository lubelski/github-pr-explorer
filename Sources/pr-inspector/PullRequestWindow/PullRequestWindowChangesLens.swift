import PRInspectorCore
import SwiftUI

/// The Changes lens: every folder's files in one scrolling column, each folder a card. The
/// Changes toolbar above it (`PullRequestWindowLensToolbar`) filters the files by kind and opens
/// the diff's settings, and the Files panel jumps to a file (`jump`). What the filter hides says
/// so on a line above the folders, with a button that shows every kind again (lean 6).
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
    @Binding var filter: PullRequestKindFilter
    /// What the filter hides, worked out by the window from the pull request's totals by kind.
    let hidden: PullRequestKindFilter.Hidden?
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
                        if let hidden {
                            PullRequestWindowFilterNote(hidden: hidden) { filter = .everything }
                        }
                        let shown = folders.filter { !$0.files(shownBy: filter).isEmpty }
                        ForEach(shown) { folder in
                            folderSection(folder, isFirst: folder.path == shown.first?.path, width: width)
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
                    // After the filter has shown the file's kind, so the file is in the column.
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

    @ViewBuilder
    private func folderSection(_ folder: PullRequestFileFolder, isFirst: Bool, width: CGFloat) -> some View {
        let files = folder.files(shownBy: filter)
        PullRequestWindowFolderHeader(folder: folder, shown: files, hidden: folder.files.count - files.count)
            .padding(.top, isFirst ? 0 : 14)
        ForEach(files, id: \.path) { file in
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

/// A folder's card top: its path, how many of its files show, and how many the filter hides,
/// and the lines added and removed in the files that show.
struct PullRequestWindowFolderHeader: View {
    let folder: PullRequestFileFolder
    let shown: [ChangedFile]
    let hidden: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(folder.title)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.head)
                .layoutPriority(1)
                .textSelection(.enabled)
            Text(verbatim: (shown.count == 1 ? "1 file" : "\(shown.count) files") + (hidden > 0 ? ", \(hidden) hidden" : ""))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize()
                .help(hidden > 0 ? "\(hidden) of this folder\u{2019}s files are of kinds the toolbar hides" : "Files in this folder")
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text(verbatim: "+\(shown.reduce(0) { $0 + $1.additions })").foregroundStyle(Style.added)
                Text(verbatim: "\u{2212}\(shown.reduce(0) { $0 + $1.deletions })").foregroundStyle(Style.removed)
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

/// The line above the folders while the toolbar hides a kind of file: which kinds, how many
/// files and lines, and a button that shows every kind again (lean 6: what is hidden says so).
struct PullRequestWindowFilterNote: View {
    let hidden: PullRequestKindFilter.Hidden
    let showEverything: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "eye.slash")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Text(hidden.text)
            Text(verbatim: "+\(hidden.additions) \u{2212}\(hidden.deletions)")
                .monospacedDigit()
                .foregroundStyle(.tertiary)
            Button("Show Every Kind", action: showEverything)
                .buttonStyle(.link)
                .foregroundStyle(Color.accentColor)
                .help("Turn every kind of file back on in the toolbar")
            Spacer(minLength: 0)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .frame(height: 22)
        .padding(.bottom, 10)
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
