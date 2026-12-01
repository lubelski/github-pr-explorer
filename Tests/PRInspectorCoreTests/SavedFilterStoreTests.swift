import Foundation
import Testing
@testable import PRInspectorCore

/// `lists.json` through `ConfigurationStore`, always in a temporary folder.
@Suite struct SavedFilterStoreTests {
    let config = TemporaryConfiguration()

    var blockedInAPI: SavedFilter {
        SavedFilter(id: "blocked-in-api", name: "Blocked in api",
                    filter: PullRequestFilter([FilterCondition(field: .merge, values: ["conflicts"]),
                                               FilterCondition(field: .repository, values: ["acme/api"])]))
    }

    @Test func aNewFolderStartsWithEverythingAndTodaysViews() throws {
        let snapshot = try config.store.prepare(author: .app)
        #expect(config.exists("lists.json"))
        #expect(try ListsFile.decode(Data(config.read("lists.json").utf8)) == .defaults)
        #expect(snapshot.filters.map(\.id) == ["pull-requests", "needs-my-review", "mine"])
        #expect(snapshot.filters.map(\.name) == ["Pull Requests", "Needs my review", "Mine"])
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
    }

    @Test func aFolderWithNoFileUsesTheDefaultsAndDoesNotWriteOne() throws {
        try config.store.prepare(author: .app)
        try FileManager.default.removeItem(at: config.store.listsURL)
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.savedFilters == ListsFile.defaults.lists)
        #expect(snapshot.problems.isEmpty)
        // A second prepare, as at the next launch, does not write it back.
        try config.store.prepare(author: .app)
        #expect(!config.exists("lists.json"))
        // The first change writes it, with the defaults kept.
        try config.store.addSavedFilter(blockedInAPI, author: .commandLine)
        #expect(config.store.snapshot.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
    }

    /// "Starred repository" went with stars on 2026-11-29. A saved filter that used it still
    /// loads, without the condition.
    @Test func aConditionOnTheRetiredStarredRepositoryIsLeftOutWhenRead() throws {
        try config.store.prepare(author: .app)
        let starred = #"{"field": "repositoryStarred", "values": ["true"]}"#
        let api = #"{"field": "repository", "values": ["acme/api"]}"#
        let draft = #"{"field": "draft", "values": ["false"]}"#
        func list(_ id: String, _ sets: [[String]]) -> String {
            let sets = sets.map { #"{"conditions": [\#($0.joined(separator: ", "))]}"# }.joined(separator: ", ")
            return #"{"id": "\#(id)", "name": "\#(id)", "filter": {"sets": [\#(sets)]}}"#
        }
        let lists = [
            list("beside-another", [[api, starred]]),
            list("a-set-of-its-own", [[api], [starred]]),
            list("only-starred", [[starred]]),
            list("not-starred", [[#"{"field": "repositoryStarred", "operator": "isNot", "values": ["true"]}"#, draft]]),
        ]
        try config.write(#"{"formatVersion": 1, "lists": [\#(lists.joined(separator: ", "))]}"#, to: "lists.json")
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        let filters = Dictionary(uniqueKeysWithValues: snapshot.savedFilters.map { ($0.id, $0.filter) })
        let apiCondition = FilterCondition(field: .repository, values: ["acme/api"])
        // Beside another condition it no longer narrows.
        #expect(filters["beside-another"] == PullRequestFilter([apiCondition]))
        // A set left empty by it goes, so it does not turn the filter into every pull request.
        #expect(filters["a-set-of-its-own"] == PullRequestFilter([apiCondition]))
        // Alone, the list keeps every open pull request.
        #expect(filters["only-starred"] == PullRequestFilter.everything)
        #expect(filters["only-starred"]?.matchesEverything == true)
        #expect(filters["not-starred"] == PullRequestFilter([FilterCondition(field: .status, .isNot, values: ["draft"])]))
        // The file is left as it was until the list is next saved.
        #expect(try config.read("lists.json").contains("repositoryStarred"))
        try config.store.changeSavedFilter(id: "beside-another", author: .mainWindow) { $0.name = "API" }
        let written = try config.read("lists.json")
        #expect(!written.contains("repositoryStarred"))
        // A filter given to ctl or MCP reads the same way.
        #expect(try PullRequestFilter.decode(Data(#"{"sets": [{"conditions": [\#(starred)]}]}"#.utf8)) == .everything)
    }

    @Test func addChangeMoveRemoveAreEachAVersion() throws {
        let store = config.store
        try store.addSavedFilter(blockedInAPI, author: .commandLine)
        #expect(store.snapshot.filters.map(\.id) == ["pull-requests", "needs-my-review", "mine", "blocked-in-api"])

        try store.moveSavedFilter(id: "blocked-in-api", to: 1, author: .commandLine)
        #expect(store.snapshot.savedFilters.map(\.id) == ["blocked-in-api", "needs-my-review", "mine"])

        try store.changeSavedFilter(id: "mine", author: .settingsWindow) {
            $0.name = "My pull requests"
        }
        let mine = try #require(store.snapshot.filter(id: "mine"))
        #expect(mine.name == "My pull requests")

        try store.removeSavedFilter(id: "needs-my-review", author: .mcp)
        #expect(store.snapshot.savedFilters.map(\.id) == ["blocked-in-api", "mine"])

        let versions = try config.versions()
        #expect(versions.map(\.summary).prefix(4) == [
            "Removed the list Needs my review",
            "List Mine: renamed it My pull requests",
            "Moved the list Blocked in api to position 1",
            "Added the list Blocked in api",
        ])
        #expect(versions[0].author == "MCP")
        #expect(versions[1].author == "Settings window")
        #expect(versions[0].files == ["lists.json"])
    }

    @Test func everythingCannotBeTouched() throws {
        let store = config.store
        #expect(throws: ConfigurationError.self) { try store.removeSavedFilter(id: "pull-requests", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.moveSavedFilter(id: "pull-requests", to: 2, author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "pull-requests", author: .commandLine) { $0.name = "All" } }
        var copy = blockedInAPI
        copy.id = "pull-requests"
        #expect(throws: ConfigurationError.self) { try store.addSavedFilter(copy, author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.changeSavedFilter(id: "mine", author: .commandLine) { $0.id = "pull-requests" } }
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

    /// A file saved before the four states still loads, with no problem: each former status
    /// value, and the fields reviewState and draft, read as the conditions closest to them. The
    /// file is not rewritten when it is read, only when a change is made to it.
    @Test func aFileWithFormerStatusValuesStillLoadsAndIsLeftAsItIs() throws {
        let store = config.store
        try store.prepare(author: .app)
        let old = #"{"formatVersion": 1, "lists": [{"id": "stuck", "name": "Stuck", "filter": {"sets": [{"conditions": [{"field": "status", "values": ["blocked", "waiting"]}, {"field": "draft", "values": ["false"]}]}]}}, {"id": "mine-to-review", "name": "Mine to review", "filter": {"sets": [{"conditions": [{"field": "reviewState", "values": ["waitingOnMe", "noDecision"]}]}]}}]}"#
        try config.write(old, to: "lists.json")
        let snapshot = store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        let stuck = try #require(snapshot.savedFilters.first { $0.id == "stuck" })
        let notDraft = FilterCondition(field: .status, .isNot, values: ["draft"])
        #expect(stuck.filter == PullRequestFilter(sets: [
            FilterConditionSet([FilterCondition(field: .merge, values: ["conflicts"]), notDraft]),
            FilterConditionSet([FilterCondition(field: .checks, values: ["failed"]), notDraft]),
            FilterConditionSet([FilterCondition(field: .review, values: ["reviewRequired"]), notDraft]),
        ]))
        let review = try #require(snapshot.savedFilters.first { $0.id == "mine-to-review" })
        #expect(review.filter == PullRequestFilter([FilterCondition(field: .review, values: ["waitingOnMe", "noRule"])]))
        // Reading it left the file as the person wrote it.
        #expect(try config.read("lists.json") == old)
        // A change to it writes the conditions it reads as.
        try store.changeSavedFilter(id: "stuck", author: .mainWindow) { $0.name = "Stuck work" }
        let written = try config.read("lists.json")
        #expect(!written.contains("blocked") && !written.contains("reviewState") && !written.contains("noDecision"))
        #expect(written.contains("conflicts") && written.contains("noRule"))
        #expect(store.reload().savedFilters.first { $0.id == "stuck" }?.filter == stuck.filter)
    }

    @Test func aBrokenFileKeepsTheLastGoodVersionAndRefusesChanges() throws {
        let store = config.store
        try store.addSavedFilter(blockedInAPI, author: .commandLine)
        try config.write(#"{"formatVersion": 1, "lists": [{"id": "x", "name": "X", "filter": {"sets": [{"conditions": [{"field": "colour", "values": ["red"]}]}]}}]}"#,
                         to: "lists.json")
        let snapshot = store.reload(committingAs: .editedOnDisk)
        let problem = try #require(snapshot.problems.first { $0.file == "lists.json" })
        #expect(problem.path == "lists[0].filter.sets[0].conditions[0].field")
        #expect(problem.lastGoodInUse)
        #expect(snapshot.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
        #expect(throws: ConfigurationError.self) { try store.removeSavedFilter(id: "mine", author: .commandLine) }

        // A fresh store, as at the next launch, falls back to the recorded version too.
        let fresh = ConfigurationStore(folder: config.folder).reload()
        #expect(fresh.savedFilters.map(\.id) == ["needs-my-review", "mine", "blocked-in-api"])
    }

    @Test(arguments: [
        (#"{"lists": []}"#, "formatVersion"),
        (#"{"formatVersion": 2, "lists": []}"#, "formatVersion"),
        (#"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "colour": "red"}]}"#, "lists[0].colour"),
        (#"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}}, {"id": "a", "name": "B", "filter": {"sets": []}}]}"#, "lists[1].id"),
        (#"{"formatVersion": 1, "lists": [{"id": "pull-requests", "name": "A", "filter": {"sets": []}}]}"#, "lists[0].id"),
        (#"{"formatVersion": 1, "lists": [{"id": "a", "name": "A"}]}"#, "lists[0].filter"),
    ])
    func badFilesNameWhere(text: String, path: String) {
        #expect {
            try ListsFile.decode(Data(text.utf8))
        } throws: { error in
            (error as? ConfigurationFileError)?.path == path
        }
    }

    @Test func showsAsTabMayBeLeftOut() throws {
        let text = #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}}]}"#
        let file = try ListsFile.decode(Data(text.utf8))
        #expect(file.lists[0].showsAsTab)
    }

    /// `showsAsTab` is kept from when the window had tabs. Nothing reads or sets it now, and a
    /// change to a list leaves what the file holds as it was.
    @Test func aChangeLeavesShowsAsTabAsTheFileHadIt() throws {
        try config.store.prepare(author: .app)
        try config.write(#"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "showsAsTab": false}]}"#,
                         to: "lists.json")
        let store = config.store
        #expect(store.reload().problems.isEmpty)
        try store.changeSavedFilter(id: "a", author: .mainWindow) { $0.name = "B" }
        #expect(try config.versions().first?.summary == "List A: renamed it B")
        let written = try config.read("lists.json")
        #expect(written.contains(#""showsAsTab" : false"#))
    }

    /// A file from when the list had a grouping and an order of its own still loads, with no
    /// problem: `groupBy`, `starredOnTop` and `groupOrder` on a filter, and `everything`, are
    /// read and ignored, whatever they hold, and the next write leaves them out.
    @Test func aFileWithTheOldGroupingKeysStillLoads() throws {
        let old = #"""
            {"formatVersion": 1,
             "everything": {"groupBy": ["organization", "repository"], "starredOnTop": true, "groupOrder": {"organization": ["globex", "acme"]}},
             "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupBy": ["author", "nonsense", "third"],
                               "showsAsTab": false, "starredOnTop": true, "groupOrder": {"repository": ["acme/web"]}}]}
            """#
        let file = try ListsFile.decode(Data(old.utf8))
        #expect(file.lists == [SavedFilter(id: "a", name: "A", filter: PullRequestFilter(sets: []), showsAsTab: false)])
        let written = try #require(String(data: try file.encoded(), encoding: .utf8))
        for key in SavedFilter.retiredKeys.union(ListsFile.retiredKeys) { #expect(!written.contains(key)) }

        try config.write(old, to: "lists.json")
        let snapshot = config.store.reload()
        #expect(snapshot.problems.isEmpty)
        #expect(snapshot.savedFilters.map(\.id) == ["a"])
        // A key that never was one is still refused.
        badFilesNameWhere(text: #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "grupBy": []}]}"#,
                          path: "lists[0].grupBy")
    }
}
