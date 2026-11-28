import Foundation

/// A tab whose Files block becomes the diff's navigation, behind the `paneStackWindow`
/// experiment.
///
/// The rule needs nothing new in the layout format: when the first block of a tab's first
/// column is a large Files block, the window with the experiment on draws that block as a file
/// list at the tab's leading edge, its full height and `WindowStackLayout.fileListWidth` wide,
/// and the rest of the tab beside it, as the tab would draw without the Files block. Choosing a
/// file slides the diff in from the file list's trailing edge, and the file list under it is
/// the diff's navigation. In "Tabbed" as it ships, the Files tab is Files then Commits in one
/// column, so it matches, and Commits is drawn beside the file list. In "Decision first" Files
/// is third in its column, so it does not match, and the diff keeps its own file tree.
///
/// With the experiment off nothing reads this, and every tab is drawn as it always was.
public struct FileListSplit: Sendable, Hashable {
    /// The tab without its Files block. A column left empty by taking it out is dropped, unless
    /// it was the only column, so the blocks beside the file list share the width as before.
    public var rest: LayoutTab

    /// Whether anything is left to draw beside the file list.
    public var hasBlocksBeside: Bool { !rest.placements.isEmpty }
}

extension LayoutTab {
    /// The tab split into its file list and the rest, or nil when its first column does not
    /// start with a large Files block. See `FileListSplit`.
    public var fileListSplit: FileListSplit? {
        guard let first = columns.first, let block = first.blocks.first,
              block.kind == .files, block.size == .large else { return nil }
        var rest = self
        rest.columns[0].blocks.removeFirst()
        if rest.columns[0].blocks.isEmpty, rest.columns.count > 1 {
            rest.columns.removeFirst()
        }
        return FileListSplit(rest: rest)
    }
}

extension ConfigurationSnapshot {
    /// The layout pages open with in the window. It is `defaultLayout`, except that with the
    /// `paneStackWindow` experiment on, a default layout that is still the one a new folder
    /// starts with, "Decision first", gives way to "Tabbed" when there is a layout with that
    /// id: the diff's navigation needs the file list at the page's edge, which "Tabbed" has.
    ///
    /// Nothing is written: `settings.json` keeps saying what it says, and any other default
    /// layout set there is used as it is. Turning the experiment off goes back to
    /// `defaultLayout`.
    public var pageDefaultLayout: PageLayout {
        guard settings.isOn(.paneStackWindow), settings.defaultLayout == LayoutLibrary.fallbackID,
              let tabbed = layouts.first(where: { $0.id == LayoutLibrary.paneStackDefaultID })?.layout
        else { return defaultLayout }
        return tabbed
    }
}

extension LayoutLibrary {
    /// The layout pages open with in the `paneStackWindow` experiment when the default layout
    /// is still "Decision first". See `ConfigurationSnapshot.pageDefaultLayout`.
    public static let paneStackDefaultID = "tabbed"
}
