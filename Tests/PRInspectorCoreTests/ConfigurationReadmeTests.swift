import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// The configuration folder's README: what it says, and when an earlier version's text is
/// replaced. Always against a temporary folder.
@Suite struct ConfigurationReadmeTests {
    static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/ConfigurationReadme")

    /// The first text the app wrote, and the last before this one, byte for byte as they wrote it.
    static func earlier(_ name: String) throws -> Data {
        try Data(contentsOf: fixtures.appending(path: name))
    }
    static let first = "first-text-2026-11-25.md"
    static let last = "last-text-before-the-guide.md"

    /// A folder as an earlier version left it: its README, its settings, and its history.
    static func earlierFolder(readme: Data) throws -> TemporaryConfiguration {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try readme.write(to: config.store.readmeURL)
        try config.store.history.commitPending(summary: "An earlier version's README", author: .app)
        return config
    }

    @Test func theTextPointsAtTheToolAndTheGuide() {
        let text = ConfigurationReadme.text
        #expect(text.contains(CommandLineTool.pathInApp), "where the tool is inside the app")
        #expect(!text.contains("/Applications"), "the app can be anywhere")
        #expect(text.contains("pr-inspector-ctl \(CommandLineTool.guideArgument)"))
        #expect(text.contains("configuration_guide"))
        #expect(text.contains("pr-inspector-ctl config validate"))
        #expect(!text.contains("filters evaluate") && !text.contains("saved-filters.json"))
    }

    /// Fails when the text changes without the earlier text's digest being kept, so folders that
    /// hold it still get the new one. When it fails: add the pinned digest below to
    /// `ConfigurationReadme.earlierTextDigests`, then pin the new one here.
    @Test func everyTextTheAppWroteIsKnown() throws {
        let current = ConfigurationReadme.digest(Data(ConfigurationReadme.text.utf8))
        #expect(current == Self.pinnedDigest, "README text changed: add \(Self.pinnedDigest) to earlierTextDigests, then pin \(current)")
        #expect(!ConfigurationReadme.earlierTextDigests.contains(current), "the current text is never replaced by itself")
        #expect(ConfigurationReadme.earlierTextDigests.count == 19)
        for name in [Self.first, Self.last] {
            #expect(ConfigurationReadme.earlierTextDigests.contains(ConfigurationReadme.digest(try Self.earlier(name))), "\(name)")
        }
    }

    static let pinnedDigest = "ac07c0e18f9e1a128f9d8e316647b5152df2145e680ffdabfd8720d1b680cf46"

    @Test(arguments: [first, last])
    func anEarlierTextIsReplacedAsOneVersion(_ name: String) throws {
        let config = try Self.earlierFolder(readme: try Self.earlier(name))
        let before = try config.versions().count
        try config.store.prepare(author: .app)
        #expect(config.store.readmeUpdated)
        #expect(try config.read("README.md") == ConfigurationReadme.text)
        let versions = try config.versions()
        #expect(versions.count == before + 1)
        #expect(versions[0].author == "app")
        #expect(versions[0].files == ["README.md"])
        #expect(versions[0].summary.hasPrefix("Updated README.md"))

        // The next start finds the current text and does nothing.
        try config.store.prepare(author: .app)
        #expect(!config.store.readmeUpdated)
        #expect(try config.versions().count == before + 1)
    }

    @Test func anEditedReadmeIsLeftAlone() throws {
        var edited = try Self.earlier(Self.last)
        edited.append(Data("\nNotes from Ada Park: the api lists are ours.\n".utf8))
        let config = try Self.earlierFolder(readme: edited)
        let before = try config.versions().count
        try config.store.prepare(author: .app)
        #expect(!config.store.readmeUpdated)
        #expect(try Data(contentsOf: config.store.readmeURL) == edited)
        #expect(try config.versions().count == before)

        // One written by someone else entirely, too.
        try Data("# Our team's notes\n".utf8).write(to: config.store.readmeURL)
        try config.store.prepare(author: .app)
        #expect(!config.store.readmeUpdated)
        #expect(try config.read("README.md") == "# Our team's notes\n")
    }

    @Test func aLinkIsNeverFollowedOrReplaced() throws {
        let config = try Self.earlierFolder(readme: try Self.earlier(Self.last))
        let target = config.folder.deletingLastPathComponent().appending(path: "pr-inspector-readme-target-\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: target) }
        try Self.earlier(Self.last).write(to: target)
        try FileManager.default.removeItem(at: config.store.readmeURL)
        try FileManager.default.createSymbolicLink(at: config.store.readmeURL, withDestinationURL: target)
        try config.store.prepare(author: .app)
        #expect(!config.store.readmeUpdated)
        #expect(try Data(contentsOf: target) == Self.earlier(Self.last))
    }

    /// A command that only reads never replaces it: only `prepare`, at launch or before a change.
    @Test func readingCommandsNeverReplaceIt() throws {
        let config = try Self.earlierFolder(readme: try Self.earlier(Self.last))
        let folder = ["--config", config.folder.path]
        for arguments in [["config", "show"], ["config", "validate"], ["config", "history"], ["lists", "list"],
                          ["shorthands", "list"], ["configuration-guide"]] {
            _ = ControlCommand.run(arguments + folder)
        }
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        for tool in ["configuration_show", "configuration_validate", "lists_list", "configuration_versions_list"] {
            _ = server.call(tool, [:])
        }
        #expect(try Data(contentsOf: config.store.readmeURL) == Self.earlier(Self.last))

        // A change through the tool replaces it first, as a version of its own.
        let result = ControlCommand.run(["config", "set", "appearance", "dark"] + folder)
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(try config.read("README.md") == ConfigurationReadme.text)
        let versions = try config.versions()
        #expect(versions[0].files == ["settings.json"] && versions[1].files == ["README.md"])
        #expect(versions[1].author == "ctl")
    }
}
