import Foundation
import Testing
@testable import PRInspectorCore

/// A stand-in for ~/Library/Application Support in the temporary directory, removed afterwards.
/// No test here touches the real one.
final class TemporaryApplicationSupport {
    let root: URL
    var earlier: URL { root.appending(path: SupportFolder.earlierName, directoryHint: .isDirectory) }
    var current: URL { root.appending(path: SupportFolder.name, directoryHint: .isDirectory) }

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "pr-inspector-support-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(!root.path.contains("/Library/Application Support"))
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ text: String, to path: String, in folder: URL) throws {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func read(_ path: String, in folder: URL) throws -> String {
        try String(contentsOf: folder.appending(path: path), encoding: .utf8)
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}

@Suite struct SupportFolderTests {
    @Test func theEarlierFolderAloneIsMovedWhole() throws {
        let support = try TemporaryApplicationSupport()
        try support.write(#"{"formatVersion": 1}"#, to: "config/settings.json", in: support.earlier)
        try support.write("{}", to: "index/github.json", in: support.earlier)

        #expect(SupportFolder.migrate(applicationSupport: support.root) == .moved)

        #expect(!support.exists(support.earlier))
        #expect(try support.read("config/settings.json", in: support.current) == #"{"formatVersion": 1}"#)
        #expect(try support.read("index/github.json", in: support.current) == "{}")
        #expect(SupportFolder.folder(in: support.root, after: .moved) == support.current)
    }

    @Test func theNewFolderAloneIsLeftAsItIs() throws {
        let support = try TemporaryApplicationSupport()
        try support.write("new", to: "config/settings.json", in: support.current)

        #expect(SupportFolder.migrate(applicationSupport: support.root) == .alreadyMoved)

        #expect(try support.read("config/settings.json", in: support.current) == "new")
        #expect(!support.exists(support.earlier))
    }

    @Test func withBothTheNewOneIsUsedAndTheEarlierOneIsLeftAlone() throws {
        let support = try TemporaryApplicationSupport()
        try support.write("earlier", to: "config/settings.json", in: support.earlier)
        try support.write("new", to: "config/settings.json", in: support.current)

        let migration = SupportFolder.migrate(applicationSupport: support.root)
        #expect(migration == .bothExist)

        #expect(try support.read("config/settings.json", in: support.earlier) == "earlier")
        #expect(try support.read("config/settings.json", in: support.current) == "new")
        #expect(SupportFolder.folder(in: support.root, after: migration) == support.current)
    }

    @Test func anEmptyNewFolderIsNeverReplaced() throws {
        // A plain rename would replace an empty folder. The move refuses to, and says both exist.
        let support = try TemporaryApplicationSupport()
        try support.write("earlier", to: "config/settings.json", in: support.earlier)
        try FileManager.default.createDirectory(at: support.current, withIntermediateDirectories: true)

        #expect(SupportFolder.migrate(applicationSupport: support.root) == .bothExist)
        #expect(try support.read("config/settings.json", in: support.earlier) == "earlier")
    }

    @Test func withNeitherNothingIsMade() throws {
        let support = try TemporaryApplicationSupport()

        let migration = SupportFolder.migrate(applicationSupport: support.root)
        #expect(migration == .nothingToMove)
        #expect(migration.report == nil)

        #expect(!support.exists(support.earlier))
        #expect(!support.exists(support.current))
        #expect(SupportFolder.folder(in: support.root, after: migration) == support.current)
    }

    @Test func aMoveThatFailsKeepsTheEarlierFolderInUse() throws {
        let support = try TemporaryApplicationSupport()
        try support.write("earlier", to: "config/settings.json", in: support.earlier)
        // A folder that cannot be written to: a rename inside it is refused.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: support.root.path)

        let migration = SupportFolder.migrate(applicationSupport: support.root)
        guard case .failed(let reason) = migration else {
            Issue.record("expected the move to fail, got \(migration)")
            return
        }
        #expect(!reason.isEmpty)
        #expect(migration.report?.contains("Using it where it is") == true)

        #expect(try support.read("config/settings.json", in: support.earlier) == "earlier")
        #expect(!support.exists(support.current))
        #expect(SupportFolder.folder(in: support.root, after: migration) == support.earlier)
    }

    @Test func processesStartingTogetherMoveItOnce() throws {
        let support = try TemporaryApplicationSupport()
        for n in 0..<50 { try support.write("\(n)", to: "config/file-\(n).json", in: support.earlier) }

        let outcomes = Outcomes()
        let root = support.root
        DispatchQueue.concurrentPerform(iterations: 16) { _ in
            outcomes.append(SupportFolder.migrate(applicationSupport: root))
        }

        let all = outcomes.all
        #expect(all.count == 16)
        #expect(all.filter { $0 == .moved }.count == 1)
        #expect(all.allSatisfy { $0 == .moved || $0 == .alreadyMoved }, "\(all)")
        #expect(!support.exists(support.earlier))
        for n in 0..<50 { #expect(try support.read("config/file-\(n).json", in: support.current) == "\(n)") }
    }

    @Test func theConfigurationHistoryStillWorksAfterTheMove() throws {
        // The configuration folder is a git repository. Nothing in it records where it is, so its
        // history reads and grows the same at the new name.
        let support = try TemporaryApplicationSupport()
        let before = ConfigurationStore(folder: support.earlier.appending(path: "config", directoryHint: .isDirectory))
        try before.prepare(author: .app)
        _ = try before.set(key: "appearance", value: "dark", author: .commandLine)
        let versionsBefore = try before.versions()
        #expect(versionsBefore.count == 2)

        #expect(SupportFolder.migrate(applicationSupport: support.root) == .moved)

        let after = ConfigurationStore(folder: support.current.appending(path: "config", directoryHint: .isDirectory))
        let snapshot = try after.prepare(author: .app)
        #expect(snapshot.settings.appearance == .dark)
        #expect(try after.versions() == versionsBefore, "opening the moved folder adds no version")
        _ = try after.set(key: "appearance", value: "light", author: .commandLine)
        #expect(try after.versions().count == 3)
        #expect(after.historyProblem == nil)
    }

    @Test func theDefaultFoldersAreUnderTheNewName() {
        // Reading the default paths moves nothing: only `prepareForLaunch()` does, and no test calls it.
        #expect(SupportFolder.defaultFolder.lastPathComponent == "pr-inspector")
        #expect(ConfigurationStore.defaultFolder.path.hasSuffix("/Application Support/pr-inspector/config"))
        #expect(JSONFileIndexStorage.defaultFolder.path.hasSuffix("/Application Support/pr-inspector/index"))
    }
}

/// Outcomes gathered from several threads.
private final class Outcomes: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SupportFolder.Migration] = []
    func append(_ value: SupportFolder.Migration) { lock.withLock { values.append(value) } }
    var all: [SupportFolder.Migration] { lock.withLock { values } }
}
