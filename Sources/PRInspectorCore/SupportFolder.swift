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
        refuseTheRealFolderOutsideTheApp(applicationSupport.appending(path: name, directoryHint: .isDirectory))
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

    // MARK: Which Application Support this process may use

    /// Chooses the real `~/Library/Application Support` for this process. Only the two real entry
    /// points call it, once, before anything resolves a folder: the app's `main.swift`, after it
    /// has ruled out `--render-previews`, and `pr-inspector-ctl`'s `Main.swift`, first thing. A
    /// process that never calls it, which is every test and every render, uses a stand-in in the
    /// temporary folder (`applicationSupport`), and stops if it names the real folder by hand
    /// (`refuseTheRealFolderOutsideTheApp`).
    ///
    /// It stops the process, and chooses nothing, when it is called under a test runner, so a test
    /// cannot opt in by accident. That check can only refuse the real folder to a test; it can
    /// never take it away from the app or the tool. It also stops the process when a default
    /// folder was already resolved before it, since that resolution would have been the stand-in.
    public static func useTheRealFolder() {
        if isUnderTestRunner {
            preconditionFailure("SupportFolder.useTheRealFolder() is for the app's and pr-inspector-ctl's main only. Tests and renders use the stand-in and pass their own folders.")
        }
        choiceLock.withLock {
            if standInWasResolved {
                preconditionFailure("SupportFolder.useTheRealFolder() was called after a default folder had been resolved. Call it first.")
            }
            realFolderChosen = true
        }
    }

    /// True once `useTheRealFolder()` has been called in this process.
    public static var usesTheRealFolder: Bool { choiceLock.withLock { realFolderChosen } }

    /// Its own lock, apart from `prepareForLaunch`'s, which resolves `applicationSupport` while it holds that one.
    private static let choiceLock = NSLock()
    nonisolated(unsafe) private static var realFolderChosen = false
    nonisolated(unsafe) private static var standInWasResolved = false

    /// Whether a test runner hosts this process: XCTest's environment, or an `.xctest` bundle in
    /// the arguments, as `swift test`'s `swiftpm-testing-helper` has. Used only to refuse
    /// `useTheRealFolder()`.
    static var isUnderTestRunner: Bool {
        let environment = ProcessInfo.processInfo.environment
        return ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"].contains { environment[$0] != nil }
            || CommandLine.arguments.contains { $0.hasSuffix(".xctest") || $0.contains(".xctest/") }
    }

    /// The app's argument for windowless renders, `PreviewRenderer.argument`.
    public static let renderPreviewsArgument = "--render-previews"

    /// `~/Library/Application Support` as the system names it. A path only: nothing here reads or
    /// writes it. `applicationSupport` is what the app and the tool use.
    public static var realApplicationSupport: URL { URL.applicationSupportDirectory }

    /// The real folder's path, `~/Library/Application Support/pr-inspector`, for saying where it
    /// is. A path only, never for reading or writing: use `defaultFolder` for that.
    public static var realDefaultFolder: URL {
        realApplicationSupport.appending(path: name, directoryHint: .isDirectory)
    }

    /// The Application Support folder this process uses: the real one once `useTheRealFolder()`
    /// has been called, and otherwise a stand-in in the temporary folder, one per process, named
    /// `pr-inspector-stand-in-<pid>/Application Support`. So a test that forgets `--config`, or
    /// any default, reads and writes the stand-in, never a person's folder.
    public static var applicationSupport: URL {
        choiceLock.withLock {
            if !realFolderChosen { standInWasResolved = true }
            return applicationSupport(realFolderChosen: realFolderChosen)
        }
    }

    /// The same, as a function of the choice, with no state: for tests of both answers.
    static func applicationSupport(realFolderChosen: Bool) -> URL {
        realFolderChosen ? realApplicationSupport : standIn
    }

    private static let standIn: URL = FileManager.default.temporaryDirectory
        .appending(path: "pr-inspector-stand-in-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
        .appending(path: "Application Support", directoryHint: .isDirectory)

    /// Stops the process when it has not called `useTheRealFolder()` and `url` is inside the real
    /// `~/Library/Application Support/pr-inspector` or the folder's earlier name: a test that
    /// names the real folder by hand. `ConfigurationStore`, `JSONFileIndexStorage` and `migrate`
    /// call it before they touch a folder.
    public static func refuseTheRealFolderOutsideTheApp(_ url: URL) {
        guard !usesTheRealFolder else { return }
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        for folder in [name, earlierName] {
            let real = realApplicationSupport.appending(path: folder, directoryHint: .isDirectory).standardizedFileURL.resolvingSymlinksInPath().path
            if path == real || path.hasPrefix(real + "/") {
                preconditionFailure("\(path) is the real support folder. Only the app and pr-inspector-ctl may use it; tests and renders pass a temporary folder.")
            }
        }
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
            let applicationSupport = Self.applicationSupport
            let migration = migrate(applicationSupport: applicationSupport)
            preparedMigration = migration
            preparedFolder = folder(in: applicationSupport, after: migration)
            return migration
        }
    }

    /// `~/Library/Application Support/pr-inspector`, or the earlier folder when
    /// `prepareForLaunch()` could not move it. Reading it never moves anything. Outside the app
    /// and the tool, in tests above all, it is inside the stand-in (`applicationSupport`), never
    /// the real folder.
    public static var defaultFolder: URL {
        lock.withLock { preparedFolder }
            ?? applicationSupport.appending(path: name, directoryHint: .isDirectory)
    }

    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        // lstat, so a link at either name counts as being there and is never followed or replaced.
        return url.withUnsafeFileSystemRepresentation { path in path.map { lstat($0, &info) == 0 } ?? false }
    }
}
