import GitHubPRExplorerCore
import SwiftUI

// The Files tab as the diff's navigation, behind the `paneStackWindow` experiment (Figma row
// 19, "The Files tab" and "A file selected: the diff slides in beside the file list").
//
// When the shown tab's first column starts with a large Files block (`LayoutTab.fileListSplit`),
// the Files block is drawn as a file list at the tab's leading edge, its full height and
// `WindowStackLayout.fileListWidth` wide, with the rest of the tab beside it. Choosing a file
// slides the diff in from the file list's trailing edge, and the diff has no file tree of its
// own: the file list under it is the navigation. These views are used only in that mode, so
// the Files block, the page and the diff pane are as they were everywhere else.

/// The page's blocks in the pane stack: the tab strip and the shown tab, with the file list at
/// the tab's leading edge when the tab has one, and otherwise exactly as `PageBlocks` draws them.
struct StackPageBlocks: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pullRequest: PullRequest

    var body: some View {
        let layout = model.layout
        let tabIndex = model.currentTabIndex
        if layout.tabs.indices.contains(tabIndex), let split = layout.tabs[tabIndex].fileListSplit {
            VStack(spacing: 0) {
                if layout.tabs.count > 1 {
                    TabStrip(layout: layout, pullRequest: pullRequest, selection: $model.selectedTab)
                }
                Divider()
                HStack(spacing: 0) {
                    FileListColumn(navigator: navigator, pullRequest: pullRequest)
                        .frame(width: WindowStackLayout.fileListWidth)
                    Divider()
                    beside(split)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // Each tab keeps its own scroll position and block state, as `PageBlocks` does.
                .id("\(layout.id)/\(tabIndex)/fileList")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Style.pageBackground)
        } else {
            PageBlocks(model: model, pullRequest: pullRequest)
        }
    }

    @ViewBuilder private func beside(_ split: FileListSplit) -> some View {
        if split.hasBlocksBeside {
            BlockGrid(tab: split.rest, pullRequest: pullRequest,
                      context: BlockContext(viewer: model.index.viewer, now: model.now))
        } else {
            Text("Choose a file to see its diff.")
                .font(.system(size: 13))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Every file the pull request changes, as a tree: each folder a heading, with its code owner
/// when one team or person owns it, and each file with a mark for its kind of change and its
/// lines added and removed. The file whose diff is open is the list's selection. A click opens
/// a file's diff or swaps the open one, a click on the open file or on empty space in the list
/// releases it, and up and down move through the files while the list has the keyboard, the
/// diff following. Return opens the file the keys are on, or releases it when it is open.
struct FileListColumn: View {
    let navigator: PaneStackNavigator
    let pullRequest: PullRequest

    @Environment(\.pageActions) private var actions
    @Environment(\.isRenderingPreview) private var rendering
    @FocusState private var focused: Bool
    /// The file released last, so Return opens it again.
    @State private var lastReleased: String?

    private var pageDepth: Int { navigator.pageDepth ?? 0 }

    private func release() {
        if let open = actions.openFilePath { lastReleased = open }
        navigator.release(at: pageDepth)
    }

    private func toggle(_ path: String) {
        if path == actions.openFilePath { lastReleased = path }
        navigator.toggleFile(path)
    }

    var body: some View {
        let groups = FileGroups(files: pullRequest.files, codeOwners: pullRequest.codeOwners)
        let selected = actions.openFilePath
        VStack(alignment: .leading, spacing: 0) {
            heading
            Divider()
            if pullRequest.files.isEmpty {
                Text("No files changed.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(14)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    StackScrollList(release: release) {
                        ForEach(groups.groups) { group in
                            folderRow(group)
                            ForEach(group.files, id: \.path) { file in
                                fileRow(file, isSelected: file.path == selected)
                                    .id(file.path)
                            }
                        }
                    }
                    .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
                    .onChange(of: selected) { _, path in if let path { proxy.scrollTo(path) } }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Style.surface)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) { move(groups, by: 1, from: selected) }
        .onKeyPress(.upArrow) { move(groups, by: -1, from: selected) }
        .onKeyPress(.return) {
            guard let path = selected ?? lastReleased else { return .ignored }
            toggle(path)
            return .handled
        }
        .onAppear { if selected != nil && !rendering { focused = true } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Changed files")
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Text(pullRequest.files.count == 1 ? "1 file" : "\(pullRequest.files.count) files")
                .font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Text(verbatim: "+\(pullRequest.additions)").foregroundStyle(Style.added)
                Text(verbatim: "−\(pullRequest.deletions)").foregroundStyle(Style.removed)
            }
            .font(.system(size: 12).monospacedDigit())
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    /// Down from no file opens the first, up the last, as in the diff's own tree.
    private func move(_ groups: FileGroups, by offset: Int, from current: String?) -> KeyPress.Result {
        let next: String?
        if let current = current ?? lastReleased {
            next = groups.path(movingFrom: current, by: offset)
        } else {
            let paths = groups.groups.flatMap(\.files).map(\.path)
            next = offset >= 0 ? paths.first : paths.last
        }
        if let next, next != current { navigator.openFile(next) }
        return .handled
    }

    private func folderRow(_ group: FileGroups.Group) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(group.folder.isEmpty ? "/" : group.folder)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
            if !group.owners.isEmpty {
                Tag(text: "owned by \(group.owners.joined(separator: ", "))", color: .orange)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 3)
        .help(group.owners.isEmpty ? group.folder : "\(group.folder), owned by \(group.owners.joined(separator: ", "))")
        .accessibilityAddTraits(.isHeader)
    }

    private func fileRow(_ file: ChangedFile, isSelected: Bool) -> some View {
        let mark = FileMark(file: file)
        return HStack(spacing: 6) {
            Image(systemName: mark.systemName)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(mark.color)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(FileGroups.fileName(of: file.path))
                .fontWeight(isSelected ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            FileCounts(file: file)
        }
        .font(.system(size: 12))
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(height: 26)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.18)).padding(.horizontal, 6)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            focused = true
            toggle(file.path)
        }
        .help(file.treeTooltip)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The diff beside the file list: a header with the way back, where the file sits in the list
/// and the mode switch, then the open file's diff. It has no file tree of its own, since the
/// file list under it is the navigation.
struct FileListDiffPane: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pullRequest: PullRequest
    let path: String

    var body: some View {
        let paths = FileGroups(files: pullRequest.files, codeOwners: pullRequest.codeOwners).groups.flatMap(\.files).map(\.path)
        let position = paths.firstIndex(of: path).map { $0 + 1 }
        VStack(spacing: 0) {
            PaneHeader(backTitle: "Files",
                       title: Text(position.map { "File \($0) of \(paths.count)" } ?? "Files · \(paths.count)")) {
                Picker("Diff mode", selection: Binding(
                    get: { model.diffMode },
                    set: { mode in withAnimation(StackMotion.slideAnimation) { model.diffMode = mode } })) {
                    ForEach(DiffMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Show the diff inline, or the old and new files side by side")
            }
            Divider()
            fileDiff
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var fileDiff: some View {
        // Renders build the document before drawing (`PreviewRenderer`), so they never wait here.
        if let document = model.cachedDocument(for: pullRequest, path: path) {
            DiffFileView(document: document, mode: model.diffMode, openThreadID: model.panePath.openThreadID,
                         openThread: { navigator.toggleThread($0) })
                .id(path)
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: path) { await model.loadDocument(for: pullRequest, path: path) }
        }
    }
}
