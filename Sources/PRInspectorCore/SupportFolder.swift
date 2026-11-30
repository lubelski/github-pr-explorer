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

    /// The executables that may use the real `~/Library/Application Support`: the app and the
    /// tool. Any other process, a test runner above all, gets a stand-in (`applicationSupport`).
    public static let executablesThatUseTheRealFolder: Set<String> = ["pr-inspector", "pr-inspector-ctl"]

    /// True only in the app or `pr-inspector-ctl`, and never under a test runner, even one that
    /// names its executable after them, nor in the app drawing renders. Decided once per process.
    ///
    /// This is the guard that keeps tests away from a person's real folders. It is a whitelist,
    /// so a new way of running tests is kept out without anyone remembering to add it.
    public static let usesTheRealFolder: Bool = {
        let process = ProcessInfo.processInfo
        let executable = Bundle.main.executableURL?.lastPathComponent
            ?? URL(fileURLWithPath: CommandLine.arguments.first ?? "").lastPathComponent
        guard executablesThatUseTheRealFolder.contains(executable) else { return false }
        let underTests = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"]
            .contains { process.environment[$0] != nil }
            || CommandLine.arguments.contains { $0.hasSuffix(".xctest") || $0.contains(".xctest/") }
        // The app drawing windowless renders is the app's executable, and still gets the stand-in.
        let rendering = CommandLine.arguments.contains(renderPreviewsArgument)
        return !underTests && !rendering
    }()

    /// The app's argument for windowless renders, `PreviewRenderer.argument`. A process given it
    /// never uses the real folder.
    public static let renderPreviewsArgument = "--render-previews"

    /// `~/Library/Application Support` as the system names it. A path only: nothing here reads or
    /// writes it. `applicationSupport` is what the app and the tool use.
    public static var realApplicationSupport: URL { URL.applicationSupportDirectory }

    /// The real folder's path, `~/Library/Application Support/pr-inspector`, for saying where it
    /// is. A path only, never for reading or writing: use `defaultFolder` for that.
    public static var realDefaultFolder: URL {
        realApplicationSupport.appending(path: name, directoryHint: .isDirectory)
    }

    /// The Application Support folder this process uses: the real one in the app and the tool,
    /// and otherwise a stand-in in the temporary folder, one per process, named
    /// `pr-inspector-stand-in-<pid>/Application Support`. So a test that forgets `--config`, or
    /// any default, reads and writes the stand-in, never a person's folder.
    public static var applicationSupport: URL {
        usesTheRealFolder ? realApplicationSupport : standIn
    }

    private static let standIn: URL = FileManager.default.temporaryDirectory
        .appending(path: "pr-inspector-stand-in-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
        .appending(path: "Application Support", directoryHint: .isDirectory)

    /// Stops the process when it is not the app or the tool and `url` is inside the real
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
