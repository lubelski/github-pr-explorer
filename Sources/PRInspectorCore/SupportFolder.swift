import Darwin
import Foundation

/// The app's own folder in Application Support, `~/Library/Application Support/pr-inspector/`.
/// It holds `config/`, the configuration folder, and `index/`, the synced index.
///
/// Until 2026-11-29 the folder was `github-pr-explorer/`. The app and `pr-inspector-ctl` each
/// call `prepareForLaunch()` once, before anything reads or writes either folder, and that
/// moves the earlier folder to the new name. Tests and renders never call it: they pass their
/// own temporary folders, and they can run `migrate(applicationSupport:)` against one.
public enum SupportFolder {
    /// The folder's name in Application Support.
    public static let name = "pr-inspector"
    /// The name it had until 2026-11-29.
    public static let earlierName = "github-pr-explorer"

    /// What `migrate(applicationSupport:)` found and did.
    public enum Migration: Sendable, Hashable {
        /// Neither folder is there. Nothing was done, and nothing was made.
        case nothingToMove
        /// Only the new folder is there: moved before, or never had the earlier one.
        case alreadyMoved
        /// Both are there. The new one is used, and the earlier one is left as it is.
        case bothExist
        /// The earlier folder was moved to the new name.
        case moved
        /// The earlier folder is there and could not be moved, for the reason given. It is left
        /// as it is and used where it is, so nothing is lost, and the next launch tries again.
        case failed(String)

        /// A sentence for a log or a warning, or nil when there is nothing worth saying.
        public var report: String? {
            switch self {
            case .nothingToMove, .alreadyMoved: nil
            case .moved: "Moved ~/Library/Application Support/\(SupportFolder.earlierName) to \(SupportFolder.name)."
            case .bothExist:
                "Both ~/Library/Application Support/\(SupportFolder.earlierName) and \(SupportFolder.name) exist. Using \(SupportFolder.name); the other is left as it is."
            case .failed(let reason):
                "Could not move ~/Library/Application Support/\(SupportFolder.earlierName) to \(SupportFolder.name): \(reason). Using it where it is."
            }
        }
    }

    /// Moves `<applicationSupport>/github-pr-explorer` to `<applicationSupport>/pr-inspector` when
    /// the earlier folder is there and the new one is not.
    ///
    /// The move is one `renamex_np` call with `RENAME_EXCL`: a rename inside one folder, so on one
    /// volume, which the file system does atomically. The folder is either all at the old name or
    /// all at the new one, never split, and it is never copied. `RENAME_EXCL` refuses to replace
    /// a new folder that appeared meanwhile, even an empty one. So when two processes start
    /// together, one rename wins, the other finds the earlier folder gone and the new one there,
    /// and reports `alreadyMoved`.
    public static func migrate(applicationSupport: URL) -> Migration {
        let earlier = applicationSupport.appending(path: earlierName, directoryHint: .isDirectory)
        let current = applicationSupport.appending(path: name, directoryHint: .isDirectory)
        if exists(current) { return exists(earlier) ? .bothExist : .alreadyMoved }
        // Another process may have moved it between the two looks, so look at the new one again.
        guard exists(earlier) else { return exists(current) ? .alreadyMoved : .nothingToMove }

        let failure: Int32? = earlier.withUnsafeFileSystemRepresentation { from in
            current.withUnsafeFileSystemRepresentation { to in
                guard let from, let to else { return EINVAL }
                return renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? nil : errno
            }
        }
        guard let failure else { return .moved }
        // Another process may have moved it first, or made the new folder meanwhile.
        if exists(current) { return exists(earlier) ? .bothExist : .alreadyMoved }
        return .failed(String(cString: strerror(failure)))
    }

    /// The folder to use after `migration`: the new one, unless the earlier one could not be
    /// moved, in which case it is used where it is.
    public static func folder(in applicationSupport: URL, after migration: Migration) -> URL {
        if case .failed = migration {
            return applicationSupport.appending(path: earlierName, directoryHint: .isDirectory)
        }
        return applicationSupport.appending(path: name, directoryHint: .isDirectory)
    }

    // MARK: The real folder, for the app and ctl

    nonisolated(unsafe) private static var preparedFolder: URL?
    nonisolated(unsafe) private static var preparedMigration: Migration?
    private static let lock = NSLock()

    /// Runs the migration on the real Application Support folder, once per process, and returns
    /// what it did. The app calls it first thing at launch and `pr-inspector-ctl` before it reads
    /// its arguments. A second call returns the first call's answer without looking again.
    @discardableResult
    public static func prepareForLaunch() -> Migration {
        lock.withLock {
            if let preparedMigration { return preparedMigration }
            let applicationSupport = URL.applicationSupportDirectory
            let migration = migrate(applicationSupport: applicationSupport)
            preparedMigration = migration
            preparedFolder = folder(in: applicationSupport, after: migration)
            return migration
        }
    }

    /// `~/Library/Application Support/pr-inspector`, or the earlier folder when
    /// `prepareForLaunch()` could not move it. Reading it never moves anything: before
    /// `prepareForLaunch()` it is the new folder's path, which is what tests see.
    public static var defaultFolder: URL {
        lock.withLock { preparedFolder }
            ?? URL.applicationSupportDirectory.appending(path: name, directoryHint: .isDirectory)
    }

    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        // lstat, so a link at either name counts as being there and is never followed or replaced.
        return url.withUnsafeFileSystemRepresentation { path in path.map { lstat($0, &info) == 0 } ?? false }
    }
}
