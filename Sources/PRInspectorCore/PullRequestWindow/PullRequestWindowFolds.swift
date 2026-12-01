import Foundation

/// Which files and folders of the Changes lens are folded (Figma row G.2). A folded file keeps
/// its card's header, which says how many lines are folded; a folded folder keeps its bar, which
/// says how many files are folded. The words are "folded", not "hidden": "hidden" is what the
/// toolbar's kind filter says of the files it leaves out, and a folder's bar can say both.
///
/// It is window state, like the tab chosen in each folder and the files whose whitespace shows
/// again: each window keeps its own while it is open, every file and folder opens unfolded, and
/// nothing is written to the configuration folder. A window shows one pull request, so the folds
/// are per pull request too.
public struct PullRequestWindowFolds: Sendable, Hashable {
    /// Folded files, by path.
    public var files: Set<String>
    /// Folded folders, by path with its trailing slash. The top level has no bar, so it never
    /// folds.
    public var folders: Set<String>

    public init(files: Set<String> = [], folders: Set<String> = []) {
        self.files = files
        self.folders = folders
    }

    public func isFolded(file path: String) -> Bool { files.contains(path) }
    public func isFolded(folder path: String) -> Bool { !path.isEmpty && folders.contains(path) }

    public mutating func toggle(file path: String) {
        if files.contains(path) { files.remove(path) } else { files.insert(path) }
    }

    public mutating func toggle(folder path: String) {
        guard !path.isEmpty else { return }
        if folders.contains(path) { folders.remove(path) } else { folders.insert(path) }
    }

    /// Unfolds a file and the folder it is in, so a jump to it from the list of files lands on its
    /// lines.
    public mutating func reveal(file path: String) {
        files.remove(path)
        folders.remove(PullRequestFileFolder.folder(of: path))
    }

    /// What a folded file's header says: "12 lines folded".
    public static func foldedLines(_ count: Int) -> String {
        count == 1 ? "1 line folded" : "\(count) lines folded"
    }

    /// What a folder's bar says of its files: "3 files", or folded "3 files folded", then, when
    /// the toolbar's kind filter leaves some out, ", 2 hidden".
    public static func folderFiles(shown: Int, hidden: Int, folded: Bool) -> String {
        (shown == 1 ? "1 file" : "\(shown) files") + (folded ? " folded" : "") + (hidden > 0 ? ", \(hidden) hidden" : "")
    }
}
