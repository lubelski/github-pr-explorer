import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// `saved-filters.json` through `ConfigurationStore`, always in a temporary folder.
@Suite struct SavedFilterStoreTests {
    let config = TemporaryConfiguration()

    var blockedInAPI: SavedFilter {
        SavedFilter(id: "blocked-in-api", name: "Blocked in api",
                    filter: PullRequestFilter([FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed"]),
                                               FilterCondition(field: .repository, values: ["acme/api"])]))
    }

    @Test func aNewFolderStartsWithEverythingAndTodaysViews() throws {
        let snapshot = try config.store.prepare(author: .app)
        #expect(config.exists("saved-filters.json"))
        #expect(try SavedFilterFile.decode(Data(config.read("saved-filters.json").utf8)) == .defaults)
        #expect(snapshot.filters.map(\.id) == ["everything", "needs-my-review", "mine"])
        #expect(snapshot.filters.map(\.name) == ["Everything", "Needs my review", "Mine"])
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
    }

    @Test func aFolderWithNoFileUsesTheDefaultsAndDoesNotWriteOne() throws {
        try config.store.prepare(author: .app)
        try FileManager.default.removeItem(at: config.store.savedFiltersURL)
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.savedFilters == SavedFilterFile.defaults.savedFilters)
        #expect(snapshot.problems.isEmpty)
        // A second prepare, as at the next launch, does not write it back.
        try config.store.prepare(author: .app)
        #expect(!config.exists("saved-filters.json"))
        // The first change writes it, with the defaults kept.
        try config.store.addSavedFilter(blockedInAPI, author: .commandLine)
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
    }

    @Test func addChangeMoveRemoveAreEachAVersion() throws {
        let store = config.store
        try store.addSavedFilter(blockedInAPI, author: .commandLine)
        #expect(store.snapshot.filters.map(\.id) == ["everything", "needs-my-review", "mine", "blocked-in-api"])

        try store.moveSavedFilter(id: "blocked-in-api", to: 1, author: .commandLine)
        #expect(store.snapshot.savedFilters.map(\.id) == ["blocked-in-api", "needs-my-review", "mine"])

        try store.changeSavedFilter(id: "mine", author: .settingsWindow) {
            $0.name = "My pull requests"
            $0.showsAsTab = false
        }
        let mine = try #require(store.snapshot.filter(id: "mine"))
        #expect(mine.name == "My pull requests" && !mine.showsAsTab)

        try store.removeSavedFilter(id: "needs-my-review", author: .mcp)
        #expect(store.snapshot.savedFilters.map(\.id) == ["blocked-in-api", "mine"])

        let versions = try config.versions()
        #expect(versions.map(\.summary).prefix(4) == [
            "Removed the saved filter Needs my review",
            "Saved filter Mine: renamed it My pull requests, took it off the tab bar",
            "Moved the saved filter Blocked in api to position 1",
            "Added the saved filter Blocked in api",
        ])
        #expect(versions[0].author == "MCP")
        #expect(versions[1].author == "Settings window")
        #expect(versions[0].files == ["saved-filters.json"])
    }

    @Test func everythingCannotBeTouched() throws {
        let store = config.store
        #expect(throws: ConfigurationError.self) { try store.removeSavedFilter(id: "everything", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.moveSavedFilter(id: "everything", to: 2, author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "everything", author: .commandLine) { $0.name = "All" } }
        var copy = blockedInAPI
        copy.id = "everything"
        #expect(throws: ConfigurationError.self) { try store.addSavedFilter(copy, author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "mine", author: .commandLine) { $0.id = "everything" } }
        #expect(store.snapshot.filters.first == .everything)
    }

    @Test func refusesWhatTheFileCannotHold() throws {
        let store = config.store
        try store.addSavedFilter(blockedInAPI, author: .commandLine)
        #expect(throws: ConfigurationError.self) { try store.addSavedFilter(blockedInAPI, author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "mine", author: .commandLine) { $0.id = "blocked-in-api" } }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "mine", author: .commandLine) { $0.name = " " } }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "mine", author: .commandLine) { $0.id = "Not OK" } }
        #expect(throws: ConfigurationError.self) { try store.moveSavedFilter(id: "mine", to: 9, author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.removeSavedFilter(id: "nope", author: .commandLine) }
        #expect(throws: ConfigurationError.self) {
            try store.changeSavedFilter(id: "mine", author: .commandLine) {
                $0.filter = PullRequestFilter([FilterCondition(field: .status, values: ["purple"])])
            }
        }
        #expect(store.snapshot.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
    }

    /// A file saved before "blocked" and "waiting" were each split in two still loads, with no
    /// problem, and each means either status it was split into.
    @Test func aFileWithFormerStatusValuesStillLoads() throws {
        let store = config.store
        try store.prepare(author: .app)
        try config.write(#"{"formatVersion": 1, "savedFilters": [{"id": "stuck", "name": "Stuck", "filter": {"sets": [{"conditions": [{"field": "status", "values": ["blocked", "waiting"]}]}]}}]}"#,
                         to: "saved-filters.json")
        let snapshot = store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        let stuck = try #require(snapshot.savedFilters.first { $0.id == "stuck" })
        #expect(stuck.filter == PullRequestFilter([FilterCondition(field: .status, values: ["mergeConflicts", "checkFailed", "waitingOnReview", "needsReviewer"])]))
    }

    @Test func aBrokenFileKeepsTheLastGoodVersionAndRefusesChanges() throws {
        let store = config.store
        try store.addSavedFilter(blockedInAPI, author: .commandLine)
        try config.write(#"{"formatVersion": 1, "savedFilters": [{"id": "x", "name": "X", "filter": {"sets": [{"conditions": [{"field": "colour", "values": ["red"]}]}]}}]}"#,
                         to: "saved-filters.json")
        let snapshot = store.reload(committingAs: .editedOnDisk)
        let problem = try #require(snapshot.problems.first { $0.file == "saved-filters.json" })
        #expect(problem.path == "savedFilters[0].filter.sets[0].conditions[0].field")
        #expect(problem.lastGoodInUse)
        #expect(snapshot.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
        #expect(throws: ConfigurationError.self) { try store.removeSavedFilter(id: "mine", author: .commandLine) }

        // A fresh store, as at the next launch, falls back to the recorded version too.
        let fresh = ConfigurationStore(folder: config.folder).reload()
        #expect(fresh.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
    }

    @Test(arguments: [
        (#"{"savedFilters": []}"#, "formatVersion"),
        (#"{"formatVersion": 2, "savedFilters": []}"#, "formatVersion"),
        (#"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "colour": "red"}]}"#, "savedFilters[0].colour"),
        (#"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}}, {"id": "a", "name": "B", "filter": {"sets": []}}]}"#, "savedFilters[1].id"),
        (#"{"formatVersion": 1, "savedFilters": [{"id": "everything", "name": "A", "filter": {"sets": []}}]}"#, "savedFilters[0].id"),
        (#"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A"}]}"#, "savedFilters[0].filter"),
    ])
    func badFilesNameWhere(text: String, path: String) {
        #expect {
            try SavedFilterFile.decode(Data(text.utf8))
        } throws: { error in
            (error as? LayoutFileError)?.path == path
        }
    }

    @Test func showsAsTabMayBeLeftOut() throws {
        let text = #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}}]}"#
        let file = try SavedFilterFile.decode(Data(text.utf8))
        #expect(file.savedFilters[0].showsAsTab)
    }

    /// A file from when the list had a grouping and an order of its own still loads, with no
    /// problem: `groupBy`, `starredOnTop` and `groupOrder` on a filter, and `everything`, are
    /// read and ignored, whatever they hold, and the next write leaves them out.
    @Test func aFileWithTheOldGroupingKeysStillLoads() throws {
        let old = #"""
            {"formatVersion": 1,
             "everything": {"groupBy": ["organization", "repository"], "starredOnTop": true, "groupOrder": {"organization": ["globex", "acme"]}},
             "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupBy": ["author", "nonsense", "third"],
                               "showsAsTab": false, "starredOnTop": true, "groupOrder": {"repository": ["acme/web"]}}]}
            """#
        let file = try SavedFilterFile.decode(Data(old.utf8))
        #expect(file.savedFilters == [SavedFilter(id: "a", name: "A", filter: PullRequestFilter(sets: []), showsAsTab: false)])
        let written = try #require(String(data: try file.encoded(), encoding: .utf8))
        for key in SavedFilter.retiredKeys.union(SavedFilterFile.retiredKeys) { #expect(!written.contains(key)) }

        try config.write(old, to: "saved-filters.json")
        let snapshot = config.store.reload()
        #expect(snapshot.problems.isEmpty)
        #expect(snapshot.savedFilters.map(\.id) == ["a"])
        // A key that never was one is still refused.
        badFilesNameWhere(text: #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "grupBy": []}]}"#,
                          path: "savedFilters[0].grupBy")
    }
}
