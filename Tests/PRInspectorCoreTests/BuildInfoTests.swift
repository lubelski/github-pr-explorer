import Foundation
import Testing
@testable import PRInspectorCore
@testable import pr_inspector_ctl

/// `pr-inspector-ctl --version` reads the Info.plist of the app it ships in. Each test builds a
/// stand-in app in a temporary folder, removed afterwards.
struct BuildInfoTests {
    final class TemporaryApp {
        let root: URL
        var app: URL { root.appending(path: "PR Inspector.app", directoryHint: .isDirectory) }
        var contents: URL { app.appending(path: "Contents", directoryHint: .isDirectory) }
        var tool: URL { contents.appending(path: "Helpers/pr-inspector-ctl") }

        init(info: [String: String]?) throws {
            root = FileManager.default.temporaryDirectory
                .appending(path: "pr-inspector-build-info-test-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: tool)
            if let info {
                let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                try data.write(to: contents.appending(path: "Info.plist"))
            }
        }

        deinit { try? FileManager.default.removeItem(at: root) }
    }

    static let stamped = [
        "CFBundleShortVersionString": "1.2.0",
        "CFBundleVersion": "431",
        "PRInspectorGitCommit": "b41c422",
    ]

    @Test func readsTheEnclosingAppsInfoPlist() throws {
        let app = try TemporaryApp(info: Self.stamped)
        #expect(BuildInfo.enclosingApp(ofExecutable: app.tool) == BuildInfo(version: "1.2.0", build: "431", commit: "b41c422"))
    }

    @Test func followsASymbolicLinkToTheTool() throws {
        let app = try TemporaryApp(info: Self.stamped)
        let link = app.root.appending(path: "bin/pr-inspector-ctl")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app.tool)
        #expect(BuildInfo.enclosingApp(ofExecutable: link).version == "1.2.0")
    }

    @Test func outsideAnAppItSaysSo() throws {
        let app = try TemporaryApp(info: nil)
        let unbundled = BuildInfo(version: "dev", build: "0", commit: "unbundled")
        #expect(BuildInfo.enclosingApp(ofExecutable: app.tool) == unbundled)
        #expect(BuildInfo.enclosingApp(ofExecutable: app.root.appending(path: "pr-inspector-ctl")) == unbundled)
    }

    @Test func versionPrintsOneLine() {
        let result = ControlCommand.version(["--version"], build: BuildInfo(version: "1.2.0", build: "431", commit: "b41c422"))
        #expect(result == .success("pr-inspector-ctl 1.2.0 (431) · b41c422\n"))
    }

    @Test func versionTakesNoOtherArguments() {
        let result = ControlCommand.version(["--version", "config"], build: .preview)
        #expect(result.exitCode == 2)
    }
}
