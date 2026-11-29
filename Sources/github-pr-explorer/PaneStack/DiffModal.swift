import GitHubPRExplorerCore
import SwiftUI

/// The diff as a modal over the window, with the flush columns (`planning/window-principles.md`,
/// "One window, with or without lifting": "A fourth level is a modal"). The owner chose it over
/// replacing the page column, and accepted its cost: it cuts the diff off from the list and the
/// page.
///
/// A panel centered in the window (`WindowModalLayout`) holds the diff the lifted sheets draw,
/// `DiffPane`: its own file list at the leading side, the inline and side by side switch, and a
/// Done button. A thread opens beside the diff in the same panel. The window behind is dimmed and
/// takes no clicks. Done, Escape and a click on the dimmed window close it; with a thread open,
/// Escape closes the thread first, as it releases one selection at a time everywhere. Up and down
/// in the file list change the file.
struct DiffModal: View {
    @Bindable var model: AppModel
    let navigator: PaneStackNavigator
    let pullRequest: PullRequest
    let path: String
    let threadID: String?
    let windowSize: CGSize

    /// How dark the window behind is: enough to say it is out of reach for now.
    static let dimming: Double = 0.22

    var body: some View {
        let frame = WindowModalLayout.frame(in: windowSize)
        let thread = threadID.flatMap { id in pullRequest.reviewThreads.first { $0.id == id } }
        let diffWidth = WindowModalLayout.diffWidth(panelWidth: frame.width, showsThread: thread != nil)
        ZStack(alignment: .topLeading) {
            Color.black
                .opacity(Self.dimming)
                .contentShape(Rectangle())
                .onTapGesture { navigator.closePagePanes() }
                .accessibilityElement()
                .accessibilityLabel("Close the diff")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { navigator.closePagePanes() }
            HStack(spacing: 0) {
                DiffPane(model: model, pullRequest: pullRequest, path: path,
                         treeIsRail: WindowStackLayout.treeIsRail(diffWidth: diffWidth, mode: model.diffMode),
                         change: { $0() }, openThread: { navigator.toggleThread($0) },
                         selectFile: { navigator.toggleFile($0) }, done: { navigator.closePagePanes() })
                    .frame(width: diffWidth)
                if let thread {
                    Divider()
                    ThreadPane(model: model, pullRequest: pullRequest, thread: thread, now: model.now)
                        .frame(width: WindowStackLayout.threadWidth)
                        .id(thread.id)
                }
            }
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .background(Style.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityLabel("Diff of \(FileGroups.fileName(of: path))")
        }
        .frame(width: windowSize.width, height: windowSize.height, alignment: .topLeading)
    }
}
