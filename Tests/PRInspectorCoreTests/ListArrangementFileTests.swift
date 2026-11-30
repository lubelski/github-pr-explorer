import Foundation
import Testing
@testable import PRInspectorCore

/// A list's description, sort and grouping in `saved-filters.json`: reading and writing them,
/// files from before them, files that still have the retired keys, values the app does not
/// have, and Pull Requests' own arrangement in `pullRequestsList`.
@Suite struct ListArrangementFileTests {
    /// A file as the app wrote it before descriptions, sorting and grouping, with the retired
    /// keys an earlier version left, holding their old meanings.
    static let oldFile = """
        {
          "everything" : {"groupBy" : "repository", "starredOnTop" : true},
          "formatVersion" : 1,
          "savedFilters" : [
            {
              "filter" : {"sets" : [{"conditions" : [{"field" : "author", "operator" : "is", "values" : ["@me"]}]}]},
              "groupBy" : "status",
              "groupOrder" : {"status" : ["ready", "draft"]},
              "id" : "mine",
              "name" : "Mine",
              "showsAsTab" : true,
              "starredOnTop" : false
            }
          ]
        }

        """

    static func decode(_ text: String) throws -> SavedFilterFile {
        try SavedFilterFile.decode(Data(text.utf8))
    }

    static func keys(_ data: Data) throws -> (top: Set<String>, lists: [Set<String>]) {
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let lists = (object["savedFilters"] as? [[String: Any]] ?? []).map { Set($0.keys) }
        return (Set(object.keys), lists)
    }

    // MARK: Old files

    @Test func aFileFromBeforeLoadsAsBefore() throws {
        let file = try Self.decode(Self.oldFile)
        #expect(file.savedFilters.map(\.id) == ["mine"])
        #expect(file.savedFilters[0].arrangement.isStandard, "the retired groupBy is never read as a grouping")
        #expect(file.savedFilters[0].description == nil)
        #expect(file.pullRequestsList.isStandard, "the retired everything is never read as Pull Requests' grouping")
        #expect(SavedFilterFile.arrangementNotes(Data(Self.oldFile.utf8)).isEmpty)
        // Written again, it has exactly the keys it had before this change, less the retired ones.
        let keys = try Self.keys(file.encoded())
        #expect(keys.top == ["formatVersion", "savedFilters"])
        #expect(keys.lists == [["filter", "id", "name", "showsAsTab"]])
        // And the defaults are written as they always were.
        let defaults = try Self.keys(SavedFilterFile.defaults.encoded())
        #expect(defaults.top == ["formatVersion", "savedFilters"])
        #expect(defaults.lists.allSatisfy { $0 == ["filter", "id", "name", "showsAsTab"] })
    }

    @Test func anOldFileIsNotRewrittenUntilAListIsSaved() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write(Self.oldFile, to: SavedFilterFile.fileName)
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.isEmpty, "\(snapshot.problems)")
        #expect(snapshot.filters.allSatisfy { $0.arrangement.isStandard })
        try config.store.prepare(author: .app)
        #expect(try config.read(SavedFilterFile.fileName) == Self.oldFile, "reading never writes the file")
        // The next save writes it in today's form, without the retired keys.
        try config.store.changeSavedFilter(id: "mine", author: .commandLine) { $0.name = "My work" }
        let written = try config.read(SavedFilterFile.fileName)
        #expect(!written.contains("groupBy") && !written.contains("starredOnTop") && !written.contains("everything"))
    }

    @Test func retiredAndNewKeysTogether() throws {
        let text = """
            {"formatVersion": 1,
             "everything": {"groupBy": "repository"},
             "pullRequestsList": {"sortLevels": [{"by": "size"}], "grouping": {"by": "status", "startsOpen": false}},
             "savedFilters": [{"id": "mine", "name": "Mine", "filter": {"sets": []},
                               "groupBy": "status", "groupOrder": {"status": ["ready"]}, "starredOnTop": true,
                               "description": "What I opened",
                               "sortLevels": [{"by": "status"}, {"by": "updated", "direction": "ascending"}],
                               "grouping": {"by": "repository", "order": "count"}}]}
            """
        let file = try Self.decode(text)
        let mine = file.savedFilters[0]
        #expect(mine.description == "What I opened")
        #expect(mine.arrangement.sortLevels == [ListSortLevel(.status), ListSortLevel(.updated, .ascending)])
        #expect(mine.arrangement.grouping == ListGrouping(by: .repository, order: .count, startsOpen: true))
        #expect(file.pullRequestsList == ListArrangement(sortLevels: [ListSortLevel(.size)],
                                                         grouping: ListGrouping(by: .status, order: .status, startsOpen: false)))
        #expect(file.filters[0].arrangement == file.pullRequestsList)
        #expect(SavedFilterFile.arrangementNotes(Data(text.utf8)).isEmpty)
        // Written back: the new keys stay, the retired ones go.
        let keys = try Self.keys(file.encoded())
        #expect(keys.top == ["formatVersion", "pullRequestsList", "savedFilters"])
        #expect(keys.lists == [["description", "filter", "grouping", "id", "name", "showsAsTab", "sortLevels"]])
        #expect(try SavedFilterFile.decode(file.encoded()) == file)
    }

    @Test func writingRoundTrips() throws {
        let file = SavedFilterFile(savedFilters: [
            SavedFilter(id: "a", name: "A", filter: .everything, description: "  Two\nlines  ",
                        arrangement: ListArrangement(sortLevels: [ListSortLevel(.created, .ascending), ListSortLevel(.size)],
                                                     grouping: ListGrouping(by: .author, order: .count, startsOpen: false))),
            SavedFilter(id: "b", name: "B", filter: .everything),
        ], pullRequestsList: ListArrangement(grouping: ListGrouping(by: .repository)))
        let read = try SavedFilterFile.decode(file.encoded())
        #expect(read.savedFilters[0].arrangement == file.savedFilters[0].arrangement)
        #expect(read.savedFilters[0].description == "Two lines", "a description is one line, trimmed")
        #expect(read.savedFilters[1].arrangement.isStandard && read.savedFilters[1].description == nil)
        #expect(read.pullRequestsList == file.pullRequestsList)
        let text = String(decoding: try file.encoded(), as: UTF8.self)
        #expect(text.contains(#""direction" : "ascending""#), "every level says its direction")
        #expect(text.contains(#""startsOpen" : false"#))
    }

    // MARK: Values the app does not have

    static let badValues = """
        {"formatVersion": 1,
         "pullRequestsList": {"grouping": {"by": "label"}},
         "savedFilters": [
           {"id": "a", "name": "A", "filter": {"sets": []},
            "sortLevels": [{"by": "status"}, {"by": "priority"}, {"by": "size", "direction": "sideways"}, {"by": "created", "direction": "ascending"}],
            "grouping": {"by": "repository", "order": "status"}},
           {"id": "b", "name": "B", "filter": {"sets": []}, "grouping": {"by": "author", "order": "alphabetical"}},
           {"id": "c", "name": "C", "filter": {"sets": []}, "description": "Fine"}
         ]}
        """

    @Test func anUnknownValueLeavesOutThatPartAndTheFileIsUsed() throws {
        let file = try Self.decode(Self.badValues)
        #expect(file.savedFilters.map(\.id) == ["a", "b", "c"])
        #expect(file.savedFilters[0].arrangement.sortLevels == [ListSortLevel(.status), ListSortLevel(.created, .ascending)])
        #expect(file.savedFilters[0].arrangement.grouping == ListGrouping(by: .repository, order: .name))
        #expect(file.savedFilters[1].arrangement.grouping == ListGrouping(by: .author, order: .name))
        #expect(file.savedFilters[2].description == "Fine")
        #expect(file.pullRequestsList.isStandard)

        let notes = SavedFilterFile.arrangementNotes(Data(Self.badValues.utf8))
        #expect(notes.map(\.path) == [
            "savedFilters[0].sortLevels[1].by", "savedFilters[0].sortLevels[2].direction", "savedFilters[0].grouping.order",
            "savedFilters[1].grouping.order", "pullRequestsList.grouping.by",
        ])
        #expect(notes[0].message == "\"priority\" is not a sort key. Keys: updated, created, size, status. This sort level is left out until the file is fixed.")
        #expect(notes[2].message.contains("is not an order for groups by repository. Orders: name, count. The groups are in name order until the file is fixed."))
        #expect(notes[4].message.contains("The list is not grouped until the file is fixed."))
    }

    @Test func theStoreReportsThemWithoutRefusingTheFile() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        try config.write(Self.badValues, to: SavedFilterFile.fileName)
        let snapshot = config.store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.savedFilters.map(\.id) == ["a", "b", "c"], "the lists are used, not the defaults")
        let problems = snapshot.problems.filter { $0.file == SavedFilterFile.fileName }
        #expect(problems.count == 5)
        #expect(problems.allSatisfy { !$0.refusesFile })
        #expect(problems[0].description == "saved-filters.json, at savedFilters[0].sortLevels[1].by: \"priority\" is not a sort key. Keys: updated, created, size, status. This sort level is left out until the file is fixed.")
        // The file is kept in History, as any valid change is.
        #expect(try config.versions().first?.author == "edited on disk")
        // A change can still be made, and it writes the list as it is used.
        try config.store.changeSavedFilter(id: "c", author: .commandLine) { $0.name = "See" }
        #expect(config.store.problems.isEmpty)
    }

    @Test func aValueOfTheWrongTypeRefusesTheFileAsBefore() throws {
        for text in [
            #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "sortLevels": "status"}]}"#,
            #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "grouping": {"by": 3}}]}"#,
            #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "sortLevels": [{"by": "size", "colour": "red"}]}]}"#,
            #"{"formatVersion": 1, "savedFilters": [{"id": "a", "name": "A", "filter": {"sets": []}, "description": 4}]}"#,
            #"{"formatVersion": 1, "savedFilters": [], "pullRequestsList": {"sortLevels": [], "colour": "red"}}"#,
        ] {
            #expect(throws: ConfigurationFileError.self, "\(text)") { try Self.decode(text) }
        }
    }

    // MARK: Pull Requests' own arrangement

    @Test func pullRequestsKeepsItsOwnArrangementInTheFile() throws {
        let config = TemporaryConfiguration()
        let changed = try config.store.changeListArrangement(id: SavedFilter.everythingID, author: .commandLine) { arrangement in
            arrangement = ListArrangement(sortLevels: [ListSortLevel(.status)], grouping: ListGrouping(by: .repository))
        }
        #expect(changed.isEverything && changed.arrangement.grouping.by == .repository)
        #expect(config.store.snapshot.filters[0].arrangement == changed.arrangement)
        #expect(try config.read(SavedFilterFile.fileName).contains("\"pullRequestsList\""))
        #expect(try config.versions().first?.summary == "Pull Requests: sorted it by Status, most urgent first, grouped it by Repository, in name order, starting open")
        // A change to another list keeps it.
        try config.store.changeSavedFilter(id: "mine", author: .commandLine) { $0.description = "Mine" }
        try config.store.moveSavedFilter(id: "mine", to: 1, author: .commandLine)
        #expect(config.store.reload().pullRequestsArrangement == changed.arrangement)
        // An order that does not fit is refused and writes nothing.
        let before = try config.versions().count
        #expect(throws: ConfigurationError.self) {
            try config.store.changeListArrangement(id: SavedFilter.everythingID, author: .commandLine) { $0.grouping.order = .status }
        }
        #expect(try config.versions().count == before)
    }

    @Test func aListsArrangementIsChangedAndDescribed() throws {
        let config = TemporaryConfiguration()
        try config.store.changeListArrangement(id: "mine", author: .commandLine) { arrangement in
            arrangement.grouping = ListGrouping(by: .author, startsOpen: false)
        }
        #expect(try config.versions().first?.summary == "List Mine: grouped it by Author, in name order, starting closed")
        try config.store.changeSavedFilter(id: "mine", author: .commandLine) { saved in
            saved.description = "Opened by me"
            saved.arrangement.sortLevels = [ListSortLevel(.size, .ascending)]
            saved.arrangement.grouping = .none
        }
        #expect(try config.versions().first?.summary == "List Mine: gave it a description, sorted it by Size of Change, smallest first, stopped grouping it")
        try config.store.changeSavedFilter(id: "mine", author: .commandLine) { saved in
            saved.description = nil
            saved.arrangement.sortLevels = []
        }
        #expect(try config.versions().first?.summary == "List Mine: removed its description, sorted it most recently updated first again")
        #expect(throws: ConfigurationError.self) {
            try config.store.changeListArrangement(id: "nope", author: .commandLine) { _ in }
        }
    }
}
