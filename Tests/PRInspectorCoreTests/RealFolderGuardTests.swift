import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// The guard that keeps tests away from a person's real folders under
/// `~/Library/Application Support`, even when a test forgets `--config` or `--index`.
@Suite struct RealFolderGuardTests {
    /// The real `~/Library/Application Support/pr-inspector` and its earlier name, as paths only.
    static var realFolders: [String] {
        [SupportFolder.name, SupportFolder.earlierName].map {
            SupportFolder.realApplicationSupport.appending(path: $0).standardizedFileURL.resolvingSymlinksInPath().path
        }
    }

    static func isReal(_ path: String) -> Bool {
        let path = URL(filePath: path).standardizedFileURL.resolvingSymlinksInPath().path
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path
        return path.hasPrefix(home + "/Library/") || realFolders.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    @Test func aTestProcessNeverUsesTheRealFolder() {
        #expect(!SupportFolder.usesTheRealFolder)
        #expect(!Self.isReal(SupportFolder.applicationSupport.path))
        #expect(!Self.isReal(SupportFolder.defaultFolder.path))
        #expect(!Self.isReal(ConfigurationStore.defaultFolder.path))
        #expect(!Self.isReal(JSONFileIndexStorage.defaultFolder.path))
        #expect(!Self.isReal(JSONFileIndexStorage().location.path))
        // The real path is still known, as a path, for saying where the app keeps things.
        #expect(SupportFolder.realDefaultFolder.path.hasSuffix("/Library/Application Support/pr-inspector"))
    }

    @Test func commandsWithNoFolderGivenResolveToTheStandIn() throws {
        let path = ControlCommand.run(["config", "path"])
        #expect(path.exitCode == 0)
        #expect(!Self.isReal(path.output.trimmingCharacters(in: .newlines)), "\(path.output)")
        #expect(path.output.hasPrefix(SupportFolder.applicationSupport.standardizedFileURL.path))

        // sync status names the index folder it reads, with no --index.
        let status = ControlCommand.run(["sync", "status", "--json"])
        #expect(!status.output.contains(SupportFolder.realDefaultFolder.path))
        #expect(!status.errorOutput.contains(SupportFolder.realDefaultFolder.path))
    }

    @Test func onlyTheAppAndTheToolMayUseIt() {
        #expect(SupportFolder.executablesThatUseTheRealFolder == ["pr-inspector", "pr-inspector-ctl"])
    }

    /// A test that names the real folder by hand stops, before anything is read or written. It runs
    /// in a child process, which is a test runner too, so the guard holds there as well.
    @Test func namingTheRealFolderByHandStopsTheProcess() async {
        await #expect(processExitsWith: .failure) {
            _ = ConfigurationStore(folder: SupportFolder.realDefaultFolder.appending(path: "config"))
        }
        await #expect(processExitsWith: .failure) {
            _ = JSONFileIndexStorage(folder: SupportFolder.realDefaultFolder.appending(path: "index"))
        }
        await #expect(processExitsWith: .failure) {
            _ = SupportFolder.migrate(applicationSupport: SupportFolder.realApplicationSupport)
        }
    }
}
