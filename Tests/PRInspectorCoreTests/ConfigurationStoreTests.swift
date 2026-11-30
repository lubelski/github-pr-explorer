import Foundation
import Testing
@testable import PRInspectorCore

/// A configuration folder in the temporary directory, removed afterwards. No test reads or
/// writes the real folder under ~/Library.
final class TemporaryConfiguration {
    let folder: URL
    let store: ConfigurationStore
    private var clock = Date(timeIntervalSince1970: 1_764_000_000)

    init(gitPath: String = ConfigurationHistory.defaultGitPath) {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "pr-inspector-config-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        // Each version a minute after the one before, so history reads in a fixed order.
        var dates = clock
        store = ConfigurationStore(folder: folder, gitPath: gitPath, commitDate: {
            dates = dates.addingTimeInterval(60)
            return dates
        })
        #expect(!folder.path.contains("/Library/Application Support"))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func write(_ text: String, to file: String) throws {
        let url = folder.appending(path: file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func read(_ file: String) throws -> String {
        try String(contentsOf: folder.appending(path: file), encoding: .utf8)
    }

    func exists(_ file: String) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: file).path) }

    func versions() throws -> [ConfigurationVersion] { try store.versions() }
}

/// A `stars.json` as the app wrote it until 2026-11-29. Nothing reads it now: it is a file like
/// any other to History.
let myStars = """
    {"formatVersion": 1, "stars": [{"kind": "repository", "for": "acme/api"}]}
    """

@Suite struct ConfigurationStoreTests {
    @Test func firstRunCreatesTheFolder() throws {
        let config = TemporaryConfiguration()
        #expect(!config.store.exists)
        let snapshot = try config.store.prepare(author: .app)
        #expect(config.exists("settings.json"))
        #expect(config.exists("README.md"))
        #expect(config.exists(".git"))
        #expect(!config.exists("layouts"), "a new folder has no layout files")
        #expect(try ConfigurationSettings.decode(Data(config.read("settings.json").utf8)) == .defaults)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        #expect(try config.read("README.md").contains("pr-inspector-ctl config validate"))

        let versions = try config.versions()
        #expect(versions.count == 1)
        #expect(versions[0].summary == "Created the configuration folder")
        #expect(versions[0].author == "app")
        #expect(Set(versions[0].files) == [".gitignore", "README.md", "saved-filters.json", "settings.json"])

        // A second start changes nothing and records nothing.
        try config.store.prepare(author: .app)
        #expect(try config.versions().count == 1)
    }

    @Test func aValidEditOnDiskIsPickedUpAndCommitted() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write(#"{"formatVersion": 1, "syncIntervalSeconds": 600, "appearance": "dark"}"#, to: "settings.json")
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.settings.syncIntervalSeconds == 600)
        #expect(snapshot.settings.appearance == .dark)
        #expect(snapshot.settings.updatesAutomatically, "a key left out takes its default")
        let latest = try #require(try config.versions().first)
        #expect(latest.summary == "Changed settings.json")
        #expect(latest.author == "edited on disk")
        #expect(latest.files == ["settings.json"])
        #expect(try config.versions().count == 2)
    }

    @Test func anInvalidEditIsRefusedAndTheLastGoodKept() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.store.set(key: "syncIntervalSeconds", value: "600", author: .commandLine)
        #expect(try config.versions().count == 2)

        // Half-written JSON.
        try config.write(#"{"formatVersion": 1, "syncIntervalSeconds": "#, to: "settings.json")
        var snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.settings.syncIntervalSeconds == 600)
        let problem = try #require(snapshot.problems.first { $0.file == "settings.json" })
        #expect(problem.refusesFile && problem.lastGoodInUse)
        #expect(problem.problem.contains("not valid JSON"))
        #expect(problem.description.contains("The last version that worked is still in use."))
        #expect(try config.versions().count == 2, "a refused file is not committed")

        // Keys that were settings once are read and ignored, so an old file still loads.
        try config.write(#"{"formatVersion": 1, "syncIntervalSeconds": 600, "hidesBotEventsInActivity": false, "defaultLayout": "tabbed"}"#, to: "settings.json")
        snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(!snapshot.problems.contains { $0.file == "settings.json" }, "\(snapshot.problems)")
        #expect(snapshot.settings == ConfigurationSettings(syncIntervalSeconds: 600))

        // A misspelled key is refused too, with where it is.
        try config.write(#"{"formatVersion": 1, "apperance": "dark"}"#, to: "settings.json")
        snapshot = config.store.reload(committingAs: .editedOnDisk)
        let misspelled = try #require(snapshot.problems.first { $0.file == "settings.json" })
        #expect(misspelled.path == "apperance")
        #expect(misspelled.problem.contains("unknown key"))
        #expect(snapshot.settings.syncIntervalSeconds == 600)

        // A file that is wrong from the start is left out and reported, while a valid change
        // beside it is still committed.
        try config.write(#"{"formatVersion": 1, "shorthands": [{"kind": "label", "for": "bug", "shorthand": "Bug"}]}"#, to: "shorthands.json")
        try config.write(#"{"formatVersion": 1, "appearance": "dark"}"#, to: "settings.json")
        snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.shorthands == .none)
        let shorthandsProblem = try #require(snapshot.problems.first { $0.file == "shorthands.json" })
        #expect(!shorthandsProblem.lastGoodInUse)
        let latest = try #require(try config.versions().first)
        #expect(latest.files == ["settings.json"])

        // A store started later, as ctl or the app after a relaunch, falls back on the last
        // recorded version of a file that is wrong now.
        try config.write(#"{"formatVersion": 1, "appearance": "purple"}"#, to: "settings.json")
        let fresh = ConfigurationStore(folder: config.folder)
        let freshSnapshot = fresh.reload()
        #expect(freshSnapshot.settings.appearance == .dark)
        #expect(freshSnapshot.problems.first { $0.file == "settings.json" }?.lastGoodInUse == true)
    }

    /// A folder written before Settings, Layouts went holds `defaultLayout` in settings.json and
    /// a folder of layout files, one of them broken. It loads with no problem shown, the layout
    /// files are left as they are, and the next write of settings.json leaves `defaultLayout` out.
    @Test func anOldFolderWithLayoutFilesLoadsCleanly() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        let layouts = [
            "layouts/decision-first.json": #"{"formatVersion": 1, "id": "decision-first", "name": "Decision first", "tabs": [{"name": "Pull request", "columns": [{"width": 1, "blocks": [{"kind": "checks", "size": "large"}]}]}]}"#,
            "layouts/review.json": #"{"formatVersion": 1, "id": "review", "name": "Review", "tabs": [{"name": "All", "columns": [{"width": 1, "blocks": [{"kind": "summary", "size": "huge"}]}]}]}"#,
            "layouts/broken.json": #"{"formatVersion": 1, "id": "#,
            "layouts/misnamed.json": #"{"formatVersion": 1, "id": "other", "name": "Other", "tabs": []}"#,
            "layouts/.default-layouts-written": "written\n",
        ]
        for (file, text) in layouts { try config.write(text, to: file) }
        try config.write(#"{"formatVersion": 1, "appearance": "dark", "defaultLayout": "review"}"#, to: "settings.json")

        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        #expect(snapshot.settings == ConfigurationSettings(appearance: .dark))
        // ctl reads with a store of its own, and sees no problem either.
        #expect(ConfigurationStore(folder: config.folder).reload().problems.isEmpty)

        // The next write of settings.json leaves the retired key out, and the layout files stay.
        try config.store.set(key: "appearance", value: "light", author: .commandLine)
        let written = try config.read("settings.json")
        #expect(written.contains("\"light\""))
        #expect(!written.contains("defaultLayout"))
        for (file, text) in layouts { #expect(try config.read(file) == text, "\(file) is left as it was") }
        #expect(config.store.snapshot.problems.isEmpty)
    }

    @Test func aStarsFileFromBeforeIsLeftAsItIsAndIgnored() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        #expect(ConfigurationStore.retiredFiles.contains("stars.json"))
        // A valid one, and one no version of the app could read: neither is a problem.
        for text in [myStars, #"{"formatVersion": 9, "stars": [{"kind": "label"}]"#] {
            try config.write(text, to: "stars.json")
            let snapshot = config.store.reload(committingAs: .editedOnDisk)
            #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
            #expect(try config.read("stars.json") == text, "the file is never rewritten or removed")
        }
        // Changing the lists leaves it alone.
        try config.store.addSavedFilter(SavedFilter(id: "api", name: "API", filter: PullRequestFilter([
            FilterCondition(field: .repository, values: ["acme/api"])])), author: .mainWindow)
        #expect(config.exists("stars.json"))
        #expect(try config.versions().first?.files == ["saved-filters.json"])
    }

    @Test func restoreBringsBackAnEarlierVersionAsANewOne() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.store.set(key: "syncIntervalSeconds", value: "600", author: .settingsWindow)
        try config.store.set(key: "appearance", value: "dark", author: .settingsWindow)
        try config.write(myStars, to: "stars.json")
        config.store.reload(committingAs: .editedOnDisk)
        let versions = try config.versions()
        #expect(versions.map(\.summary) == ["Added stars.json", "Set appearance to Dark",
                                            "Sync every 10 min", "Created the configuration folder"])
        let intervalVersion = versions[2]

        let restored = try #require(try config.store.restore(intervalVersion.shortID, author: .settingsWindow))
        #expect(restored.summary.hasPrefix("Restored the configuration to version \(intervalVersion.shortID)"))
        #expect(restored.author == "Settings window")
        #expect(config.store.snapshot.settings.appearance == .system)
        #expect(config.store.snapshot.settings.syncIntervalSeconds == 600)
        #expect(!config.exists("stars.json"), "a file added after that version is not in it")
        let after = try config.versions()
        #expect(after.count == 5)
        #expect(after.dropFirst().map(\.id) == versions.map(\.id), "nothing is lost")

        // One file: bring the stars back from the version that added them.
        let one = try #require(try config.store.restore(versions[0].id, file: "stars.json", author: .commandLine))
        #expect(one.files == ["stars.json"])
        #expect(config.exists("stars.json"))
        #expect(config.store.snapshot.settings.appearance == .system, "other files are left alone")

        // A version that does not exist.
        #expect(throws: ConfigurationError.self) { try config.store.restore("0000000", author: .commandLine) }
    }

    @Test func diffShowsWhatAVersionChanged() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.store.set(key: "appearance", value: "light", author: .commandLine)
        let latest = try #require(try config.versions().first)
        let diff = try config.store.diff(latest.shortID)
        #expect(diff.contains("-  \"appearance\" : \"system\","))
        #expect(diff.contains("+  \"appearance\" : \"light\","))
    }

    @Test func updatesAutomaticallyIsASettingLikeAnyOther() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        #expect(config.store.snapshot.settings.updatesAutomatically, "updates are automatic by default")
        #expect(ConfigurationStore.settableKeys.contains("updatesAutomatically"))
        let summary = try config.store.set(key: "updatesAutomatically", value: "false", author: .commandLine)
        #expect(summary == "Updates wait to be checked for by hand")
        #expect(!config.store.snapshot.settings.updatesAutomatically)
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "updatesAutomatically", value: "sometimes", author: .commandLine) }
        // Written by hand, it reads back the same.
        try config.write(#"{"formatVersion": 1, "updatesAutomatically": true}"#, to: "settings.json")
        #expect(config.store.reload(committingAs: .editedOnDisk).settings.updatesAutomatically)
    }

    @Test func twoRapidEditsBothEndUpInHistory() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        // Two changes through the store, one straight after the other: two versions.
        try config.store.set(key: "appearance", value: "dark", author: .settingsWindow)
        try config.store.set(key: "updatesAutomatically", value: "false", author: .settingsWindow)
        var versions = try config.versions()
        #expect(versions.count == 3)
        #expect(versions[0].summary == "Updates wait to be checked for by hand")
        #expect(versions[1].summary == "Set appearance to Dark")

        // Two files changed on disk before the app looks: both are in the next version.
        try config.write(myStars, to: "stars.json")
        try config.write(#"{"formatVersion": 1, "syncIntervalSeconds": 600}"#, to: "settings.json")
        config.store.reload(committingAs: .editedOnDisk)
        versions = try config.versions()
        #expect(versions.count == 4)
        #expect(Set(versions[0].files) == ["stars.json", "settings.json"])
        #expect(versions[0].summary == "Changed settings.json, added stars.json")
        #expect(config.store.snapshot.settings.syncIntervalSeconds == 600)
    }

    @MainActor @Test func theWatcherSeesAnEditAndTheStoreCommitsIt() async throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        var reloads = 0
        let watcher = FolderWatcher(folder: config.folder, delay: .milliseconds(50)) {
            reloads += 1
            config.store.reload(committingAs: .editedOnDisk)
        }
        #expect(watcher.isWatching)

        // Written in place, as a shell's `>` does.
        let handle = try FileHandle(forWritingTo: config.store.settingsURL)
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: Data(#"{"formatVersion": 1, "appearance": "light"}"#.utf8))
        try handle.close()
        try await waitUntil { config.store.snapshot.settings.appearance == .light }

        // Two files written one after the other, atomically, as an editor saves: both end up
        // in history.
        try Data(myStars.utf8).write(to: config.store.url(for: "stars.json"), options: .atomic)
        try Data(#"{"formatVersion": 1, "appearance": "light", "syncIntervalSeconds": 600}"#.utf8)
            .write(to: config.store.settingsURL, options: .atomic)
        try await waitUntil { config.store.snapshot.settings.syncIntervalSeconds == 600 }
        let files = Set(try config.versions().prefix(2).flatMap(\.files))
        #expect(files.isSuperset(of: ["stars.json", "settings.json"]))
        #expect(try config.store.history.pendingChanges().isEmpty)
        #expect(reloads >= 2)
        _ = watcher
    }

    @Test func historyFailingNeverBlocksASave() throws {
        let config = TemporaryConfiguration(gitPath: "/nonexistent/git")
        try config.store.prepare(author: .app)
        #expect(config.store.historyProblem?.contains("git was not found") == true)
        try config.store.set(key: "syncIntervalSeconds", value: "600", author: .settingsWindow)
        #expect(config.store.snapshot.settings.syncIntervalSeconds == 600)
        #expect(try config.read("settings.json").contains("600"))
        #expect(try config.versions().isEmpty)
    }

    @Test func historyUsesItsOwnIdentity() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        let author = try config.store.history.git(["log", "-1", "--format=%an <%ae>|%cn <%ce>"])
        #expect(author.trimmingCharacters(in: .newlines)
                == "pr-inspector <pr-inspector@localhost>|pr-inspector <pr-inspector@localhost>")
        let local = try config.read(".git/config")
        #expect(!local.contains("[user]"), "the identity is passed per command, not written to any config")
    }

    @Test func settingsAreNotChangedWhileTheFileIsWrong() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write("{ oops", to: "settings.json")
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "appearance", value: "dark", author: .settingsWindow) }
        #expect(try config.read("settings.json") == "{ oops", "a hand edit being fixed is never overwritten")
    }

    @Test func badSettingValuesAreRefused() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "appearance", value: "purple", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "updatesAutomatically", value: "maybe", author: .commandLine) }
        // Settings that have gone are not set any more.
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "hidesBotEventsInActivity", value: "false", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "defaultLayout", value: "tabbed", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "experiments.none", value: "true", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "colour", value: "red", author: .commandLine) }
        #expect(try config.versions().count == 1)
    }

    @Test func unknownExperimentsAreRefused() throws {
        #expect(throws: ConfigurationFileError.self) {
            try ConfigurationSettings.decode(Data(#"{"formatVersion": 1, "experiments": {"warpDrive": true}}"#.utf8))
        }
        #expect(try ConfigurationSettings.decode(Data(#"{"formatVersion": 1, "experiments": {}}"#.utf8)) == .defaults)
        #expect(throws: ConfigurationFileError.self) { try ConfigurationSettings.decode(Data(#"{"appearance": "dark"}"#.utf8)) }
        #expect(throws: ConfigurationFileError.self) { try ConfigurationSettings.decode(Data(#"{"formatVersion": 2}"#.utf8)) }
    }

    /// A settings file written while the three window experiments were switches still loads,
    /// with them on or off, and drops them, so the next write leaves them out.
    @Test func endedExperimentsInAnOldFileAreDropped() throws {
        let old = #"{"formatVersion": 1, "appearance": "dark", "experiments": {"listAndDetailsWindow": true, "paneStackWindow": false, "pullRequestWindow": true}}"#
        let settings = try ConfigurationSettings.decode(Data(old.utf8))
        #expect(settings.appearance == .dark)
        #expect(settings.experiments.isEmpty)
        #expect(Experiment.allCases.allSatisfy { !Experiment.retiredKeys.contains($0.key) })
        // A name that never was an experiment is still refused beside them.
        #expect(throws: ConfigurationFileError.self) {
            try ConfigurationSettings.decode(Data(#"{"formatVersion": 1, "experiments": {"pullRequestWindow": true, "warpDrive": true}}"#.utf8))
        }

        // Read from the folder, it applies with no problem, and the next write leaves them out.
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write(old, to: "settings.json")
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        #expect(snapshot.settings.appearance == .dark)
        try config.store.set(key: "appearance", value: "light", author: .commandLine)
        let written = try config.read("settings.json")
        #expect(written.contains("\"light\""))
        #expect(!written.contains("Window"), "the ended experiments are not written back")
    }
}

/// Waits up to five seconds for a condition the main actor's run loop brings about.
@MainActor
func waitUntil(_ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    let deadline = Date().addingTimeInterval(5)
    while !condition() {
        if Date() > deadline {
            Issue.record("timed out", sourceLocation: sourceLocation)
            return
        }
        try await Task.sleep(for: .milliseconds(20))
    }
}
