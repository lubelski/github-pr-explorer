import Foundation
import Testing
@testable import PRInspectorCore

/// Keeps the hand-written schemas in `schemas/` in step with the Swift types.
///
/// It is not a full JSON Schema validator. `MiniSchemaValidator` checks the keywords these
/// schemas use: type, properties, required, additionalProperties, items, $ref to $defs, enum,
/// pattern, minLength, maxLength, minItems, maxItems, exclusiveMinimum, minimum, maximum and propertyNames. The tests check
/// that the names and enums match the types, that the default settings pass, and that files the app refuses are refused by the schema too.
@Suite struct SchemaTests {
    static let schemasFolder = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appending(path: "schemas")

    static func schema(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: schemasFolder.appending(path: name))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func json(_ data: Data) throws -> Any { try JSONSerialization.jsonObject(with: data) }

    @Test func settingsSchemaNamesMatchTheType() throws {
        let schema = try Self.schema("settings.schema.json")
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        let retired = ConfigurationSettings.retiredKeys
        #expect(Set(properties.keys) == Set(ConfigurationSettings.keys + ["$schema"]).union(retired))
        guard case .object(let shape) = JSONKeyCheck.settingsShape else { Issue.record("not an object"); return }
        #expect(Set(shape.keys) == Set(ConfigurationSettings.keys).union(retired))
        // A retired key is described as such, and takes anything.
        for key in retired {
            #expect((properties[key]?["description"] as? String)?.hasPrefix("Retired.") == true, "\(key)")
            #expect(properties[key]?["type"] == nil, "\(key)")
        }
        #expect(properties["appearance"]?["enum"] as? [String] == Appearance.allCases.map(\.rawValue))
        let experimentNames = (properties["experiments"]?["propertyNames"] as? [String: Any])?["enum"] as? [String]
        #expect(experimentNames == Experiment.allCases.map(\.key))
        #expect(schema["required"] as? [String] == ["formatVersion"])
        #expect(properties["formatVersion"]?["enum"] as? [Int] == [ConfigurationSettings.currentFormatVersion])
        for (name, property) in properties {
            #expect((property["description"] as? String)?.isEmpty == false, "\(name) has no description")
        }
        // The defaults the schema states are the type's.
        let defaults = try #require(try Self.json(ConfigurationSettings.defaults.encoded()) as? [String: Any])
        #expect(properties["appearance"]?["default"] as? String == defaults["appearance"] as? String)
        #expect(properties["updatesAutomatically"]?["default"] as? Bool == defaults["updatesAutomatically"] as? Bool)
        #expect(properties["pullRequestSource"]?["enum"] as? [String] == PullRequestSource.allCases.map(\.rawValue))
        #expect(properties["pullRequestSource"]?["default"] as? String == defaults["pullRequestSource"] as? String)
        #expect(properties["syncIntervalSeconds"]?["default"] as? Int == defaults["syncIntervalSeconds"] as? Int)
        #expect(properties["syncIntervalSeconds"]?["minimum"] as? Int == ConfigurationSettings.syncIntervalRange.lowerBound)
        #expect(properties["syncIntervalSeconds"]?["maximum"] as? Int == ConfigurationSettings.syncIntervalRange.upperBound)
        #expect((properties["watchedRepositories"]?["default"] as? [String])?.isEmpty == true)
        #expect((properties["unwatchedRepositories"]?["default"] as? [String])?.isEmpty == true)
    }

    @Test func theDefaultSettingsPass() throws {
        let settingsSchema = try Self.schema("settings.schema.json")
        let problems = MiniSchemaValidator(root: settingsSchema).validate(try Self.json(ConfigurationSettings.defaults.encoded()))
        #expect(problems.isEmpty, "\(problems)")
    }

    static let badSettings = [
        #"{"appearance": "dark"}"#,
        #"{"formatVersion": 1, "appearance": "purple"}"#,
        #"{"formatVersion": 1, "defaultLayuot": "tabbed"}"#,
        #"{"formatVersion": 1, "experiments": {"warpDrive": true}}"#,
        #"{"formatVersion": 1, "pullRequestSource": "gitlab"}"#,
        #"{"formatVersion": 1, "syncIntervalSeconds": 10}"#,
        #"{"formatVersion": 1, "syncIntervalSeconds": 7200}"#,
        #"{"formatVersion": 1, "watchedRepositories": ["acme"]}"#,
        #"{"formatVersion": 1, "watchedRepositories": ["acme/api/extra"]}"#,
        #"{"formatVersion": 1, "watchedRepositories": "acme/api"}"#,
        #"{"formatVersion": 1, "unwatchedRepositories": ["acme"]}"#,
        #"{"formatVersion": 1, "unwatchedRepositories": "acme/api"}"#,
    ]

    @Test func filesTheAppRefusesTheSchemaRefuses() throws {
        let settingsSchema = MiniSchemaValidator(root: try Self.schema("settings.schema.json"))
        for text in Self.badSettings {
            #expect(throws: ConfigurationFileError.self, "the app accepted \(text)") { try ConfigurationSettings.decode(Data(text.utf8)) }
            #expect(!settingsSchema.validate(try Self.json(Data(text.utf8))).isEmpty, "the schema accepted \(text)")
        }
        // And a file with only some keys passes both.
        let partial = #"{"$schema": "../schemas/settings.schema.json", "formatVersion": 1, "appearance": "dark"}"#
        #expect(settingsSchema.validate(try Self.json(Data(partial.utf8))).isEmpty)
        #expect(try ConfigurationSettings.decode(Data(partial.utf8)).appearance == .dark)
        // A file with retired keys passes both, and the keys are ignored.
        for old in [#"{"formatVersion": 1, "hidesBotEventsInActivity": false}"#,
                    #"{"formatVersion": 1, "defaultLayout": "tabbed"}"#,
                    #"{"formatVersion": 1, "defaultLayout": ""}"#] {
            #expect(settingsSchema.validate(try Self.json(Data(old.utf8))).isEmpty, "\(old)")
            #expect(try ConfigurationSettings.decode(Data(old.utf8)) == .defaults, "\(old)")
        }
    }
}

extension SchemaTests {
    @Test func listsSchemaMatchesTheTypes() throws {
        let schema = try Self.schema("lists.schema.json")
        let definitions = try #require(schema["$defs"] as? [String: [String: Any]])
        func keys(_ object: [String: Any]) -> Set<String> {
            Set((object["properties"] as? [String: Any] ?? [:]).keys).subtracting(["$schema"])
        }
        // Every object allows exactly the keys the key check allows.
        guard case .object(let top) = ListsFile.shape,
              case .array(.object(let saved)) = top["lists"],
              case .object(let filter) = PullRequestFilter.shape,
              case .array(.object(let set)) = filter["sets"],
              case .array(.object(let condition)) = set["conditions"]
        else { Issue.record("unexpected shape"); return }
        #expect(keys(schema) == Set(top.keys))
        #expect(keys(definitions["list"] ?? [:]) == Set(saved.keys))
        #expect(keys(definitions["filter"] ?? [:]) == Set(filter.keys))
        #expect(keys(definitions["set"] ?? [:]) == Set(set.keys))
        #expect(keys(definitions["condition"] ?? [:]) == Set(condition.keys))
        // The sort and grouping, on a saved filter and in pullRequestsList, are one shape.
        guard case .object(let arrangement) = top["pullRequestsList"],
              case .array(.object(let level)) = arrangement["sortLevels"],
              case .object(let grouping) = arrangement["grouping"]
        else { Issue.record("unexpected arrangement shape"); return }
        #expect(keys(definitions["arrangement"] ?? [:]) == Set(arrangement.keys))
        #expect(Set(arrangement.keys).isSubset(of: Set(saved.keys)))
        #expect(keys(definitions["sortLevel"] ?? [:]) == Set(level.keys))
        #expect(keys(definitions["grouping"] ?? [:]) == Set(grouping.keys))
        let levelProperties = try #require(definitions["sortLevel"]?["properties"] as? [String: [String: Any]])
        #expect(levelProperties["by"]?["enum"] as? [String] == ListSortKey.allCases.map(\.rawValue))
        #expect(levelProperties["direction"]?["enum"] as? [String] == ListSortDirection.allCases.map(\.rawValue))
        #expect(levelProperties["direction"]?["default"] as? String == ListSortKey.defaultDirection.rawValue)
        let groupingProperties = try #require(definitions["grouping"]?["properties"] as? [String: [String: Any]])
        #expect(groupingProperties["by"]?["enum"] as? [String] == ListGroupKey.allCases.map(\.rawValue))
        // The former order status is still accepted, as the app reads it as natural.
        #expect(groupingProperties["order"]?["enum"] as? [String] == ListGroupOrder.allCases.map(\.rawValue) + ListGroupOrder.formerNames.keys.sorted())
        #expect(groupingProperties["startsOpen"]?["default"] as? Bool == ListGrouping.none.startsOpen)
        // The columns a list can turn off are the table's, less the Pull Request column, each
        // described by its title.
        #expect(definitions["column"]?["enum"] as? [String] == PullRequestTableColumn.canBeTurnedOff.map(\.rawValue))
        let columnDescription = try #require(definitions["column"]?["description"] as? String)
        for column in PullRequestTableColumn.allCases { #expect(columnDescription.contains("\(column.rawValue): \(column.title)") || !column.canBeTurnedOff) }
        #expect(columnDescription.contains("pullRequest, always shows"))
        // The states' values the sort keys describe are the app's, in their order.
        let byDescription = try #require(levelProperties["by"]?["description"] as? String)
        for names in [PullRequestStates.Status.allCases.map(\.name), PullRequestStates.Merge.allCases.map(\.name),
                      PullRequestStates.Review.allCases.map(\.name)] {
            let words = names.map { $0.lowercased() }.joined(separator: ", ")
            #expect(byDescription.contains(words), "\(words)")
        }
        // None of the new keys is a retired one, so an old value is never read as a new setting.
        #expect(Set(saved.keys).subtracting(SavedFilter.retiredKeys).isDisjoint(with: SavedFilter.retiredKeys))
        #expect(!SavedFilter.retiredKeys.contains("sortLevels") && !SavedFilter.retiredKeys.contains("grouping"))
        #expect(!ListsFile.retiredKeys.contains("pullRequestsList"))

        let conditionProperties = try #require(definitions["condition"]?["properties"] as? [String: [String: Any]])
        // The former fields are still accepted, as the app reads them as the fields they became.
        #expect(conditionProperties["field"]?["enum"] as? [String]
                == FilterField.allCases.map(\.rawValue) + ["reviewState", "draft"])
        #expect(Set(FilterField.formerNames.keys) == ["reviewState", "draft"])
        #expect(conditionProperties["operator"]?["enum"] as? [String] == FilterOperator.allCases.map(\.rawValue))
        // The values the schema describes are the ones the app takes.
        let valuesText = try #require(conditionProperties["values"]?["description"] as? String)
        for field in FilterField.allCases {
            for value in FilterValues.fixed(for: field) ?? [] {
                #expect(valuesText.contains(value), "\(field.rawValue) \(value) is not described")
            }
        }
        // A retired key is described as such, and takes anything.
        let savedProperties = try #require(definitions["list"]?["properties"] as? [String: [String: Any]])
        let topProperties = try #require(schema["properties"] as? [String: [String: Any]])
        for (key, property) in SavedFilter.retiredKeys.map({ ($0, savedProperties[$0]) })
            + ListsFile.retiredKeys.map({ ($0, topProperties[$0]) }) {
            #expect((property?["description"] as? String)?.hasPrefix("Retired.") == true, "\(key)")
            #expect(property?["type"] == nil && property?["$ref"] == nil, "\(key)")
        }
        #expect(schema["properties"].flatMap { ($0 as? [String: [String: Any]])?["formatVersion"]?["enum"] as? [Int] } == [ListsFile.currentFormatVersion])

        for (name, definition) in [("file", schema)] + definitions.map({ ($0.key, $0.value) }) {
            for (property, value) in definition["properties"] as? [String: [String: Any]] ?? [:] {
                #expect((value["description"] as? String)?.isEmpty == false, "\(name).\(property) has no description")
            }
        }
    }

    static let badSavedFilters = [
        #"{"lists": []}"#,
        #"{"formatVersion": 2, "lists": []}"#,
        #"{"formatVersion": 1, "lists": [{"id": "Not OK", "name": "A", "filter": {"sets": []}}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "", "filter": {"sets": []}}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A"}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "colour": "red"}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": [{"conditions": [{"field": "label", "values": ["x"]}]}]}}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": [{"conditions": [{"field": "status", "operator": "isn't", "values": ["blocked"]}]}]}}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": [{"conditions": [{"field": "status", "values": []}]}]}}]}"#,
        #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": [{"conditions": [{"field": "status"}]}]}}]}"#,
    ]

    @Test func theDefaultSavedFiltersPassAndBadOnesFailBoth() throws {
        let validator = MiniSchemaValidator(root: try Self.schema("lists.schema.json"))
        let defaults = validator.validate(try Self.json(ListsFile.defaults.encoded()))
        #expect(defaults.isEmpty, "\(defaults)")
        for text in Self.badSavedFilters {
            #expect(throws: ConfigurationFileError.self, "the app accepted \(text)") { try ListsFile.decode(Data(text.utf8)) }
            #expect(!validator.validate(try Self.json(Data(text.utf8))).isEmpty, "the schema accepted \(text)")
        }
        let minimal = #"{"$schema": "../schemas/lists.schema.json", "formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": [{"conditions": [{"field": "author", "values": ["@me"]}]}]}}]}"#
        #expect(validator.validate(try Self.json(Data(minimal.utf8))).isEmpty)
        #expect(try ListsFile.decode(Data(minimal.utf8)).lists[0].filter == SavedFilter.mine.filter)
        // A file with the retired keys passes both.
        let old = #"{"formatVersion": 1, "everything": {"starredOnTop": true}, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "groupBy": ["a", "b", "c"], "starredOnTop": true, "groupOrder": {"repository": ["acme/api"]}}]}"#
        #expect(validator.validate(try Self.json(Data(old.utf8))).isEmpty)
        #expect(try ListsFile.decode(Data(old.utf8)).lists.map(\.id) == ["a"])
        // A file written before the four states passes both, with its former fields, values and
        // group order.
        let former = #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": [{"conditions": [{"field": "status", "values": ["mergeConflicts", "ready"]}, {"field": "draft", "values": ["false"]}, {"field": "reviewState", "values": ["noDecision"]}]}]}, "grouping": {"by": "status", "order": "status"}}]}"#
        #expect(validator.validate(try Self.json(Data(former.utf8))).isEmpty)
        #expect(try ListsFile.decode(Data(former.utf8)).lists[0].arrangement.grouping == ListGrouping(by: .status, order: .natural))
        #expect(ListsFile.arrangementNotes(Data(former.utf8)).isEmpty)
        // A file with every new key passes both.
        let arranged = #"{"formatVersion": 1, "pullRequestsList": {"grouping": {"by": "status"}}, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "description": "One line", "sortLevels": [{"by": "status"}, {"by": "updated", "direction": "ascending"}], "grouping": {"by": "repository", "order": "count", "startsOpen": false}}]}"#
        #expect(validator.validate(try Self.json(Data(arranged.utf8))).isEmpty)
        #expect(try ListsFile.decode(Data(arranged.utf8)).lists[0].arrangement.sortLevels.count == 2)
        // The written form of a list with them passes the schema too.
        let written = ListsFile(lists: [SavedFilter(id: "a", name: "A", filter: .everything, description: "One line",
                                                               arrangement: ListArrangement(sortLevels: [ListSortLevel(.size, .ascending)],
                                                                                            grouping: ListGrouping(by: .author, order: .count)))],
                                      pullRequestsList: ListArrangement(sortLevels: [ListSortLevel(.created)]))
        #expect(validator.validate(try Self.json(written.encoded())).isEmpty)
        // A value the app does not have is not refused by the app, which leaves it out and
        // reports it, but the schema, for an editor, does refuse it.
        let unknown = #"{"formatVersion": 1, "lists": [{"id": "a", "name": "A", "filter": {"sets": []}, "sortLevels": [{"by": "priority"}]}]}"#
        #expect(!validator.validate(try Self.json(Data(unknown.utf8))).isEmpty)
        #expect(try ListsFile.decode(Data(unknown.utf8)).lists[0].arrangement.isStandard)
    }
}

/// The JSON Schema keywords the two schemas use, and no more.
struct MiniSchemaValidator {
    let root: [String: Any]

    func validate(_ value: Any) -> [String] { check(value, against: root, at: "$") }

    private func resolve(_ schema: [String: Any]) -> [String: Any] {
        guard let reference = schema["$ref"] as? String, reference.hasPrefix("#/$defs/") else { return schema }
        let name = String(reference.dropFirst("#/$defs/".count))
        return (root["$defs"] as? [String: [String: Any]])?[name] ?? [:]
    }

    private func typeMatches(_ value: Any, _ type: String) -> Bool {
        switch type {
        case "object": return value is [String: Any]
        case "array": return value is [Any]
        case "string": return value is String
        case "boolean": return (value as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
        case "integer":
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
            return number.doubleValue.rounded() == number.doubleValue
        case "number":
            guard let number = value as? NSNumber else { return false }
            return CFGetTypeID(number) != CFBooleanGetTypeID()
        default: return true
        }
    }

    private func check(_ value: Any, against unresolved: [String: Any], at path: String) -> [String] {
        let schema = resolve(unresolved)
        var problems: [String] = []
        if let type = schema["type"] as? String, !typeMatches(value, type) {
            return ["\(path): expected \(type)"]
        }
        if let options = schema["enum"] as? [Any] {
            let matches = options.contains { option in
                if let text = option as? String { return (value as? String) == text }
                if let number = option as? NSNumber, let other = value as? NSNumber { return number == other }
                return false
            }
            if !matches { problems.append("\(path): not one of \(options)") }
        }
        if let text = value as? String {
            if let minimum = schema["minLength"] as? Int, text.count < minimum { problems.append("\(path): shorter than \(minimum)") }
            if let maximum = schema["maxLength"] as? Int, text.count > maximum { problems.append("\(path): longer than \(maximum)") }
            if let pattern = schema["pattern"] as? String, text.range(of: pattern, options: .regularExpression) == nil {
                problems.append("\(path): does not match \(pattern)")
            }
        }
        if let number = value as? NSNumber, let minimum = schema["exclusiveMinimum"] as? NSNumber, number.doubleValue <= minimum.doubleValue {
            problems.append("\(path): not above \(minimum)")
        }
        if let number = value as? NSNumber, let minimum = schema["minimum"] as? NSNumber, number.doubleValue < minimum.doubleValue {
            problems.append("\(path): below \(minimum)")
        }
        if let number = value as? NSNumber, let maximum = schema["maximum"] as? NSNumber, number.doubleValue > maximum.doubleValue {
            problems.append("\(path): above \(maximum)")
        }
        if let items = value as? [Any] {
            if let minimum = schema["minItems"] as? Int, items.count < minimum { problems.append("\(path): fewer than \(minimum) items") }
            if let maximum = schema["maxItems"] as? Int, items.count > maximum { problems.append("\(path): more than \(maximum) items") }
            if let itemSchema = schema["items"] as? [String: Any] {
                for (index, item) in items.enumerated() { problems += check(item, against: itemSchema, at: "\(path)[\(index)]") }
            }
        }
        if let object = value as? [String: Any] {
            for required in schema["required"] as? [String] ?? [] where object[required] == nil {
                problems.append("\(path): \(required) is missing")
            }
            let properties = schema["properties"] as? [String: [String: Any]] ?? [:]
            let names = (schema["propertyNames"] as? [String: Any])?["enum"] as? [String]
            for (key, inner) in object {
                if let names, !names.contains(key) { problems.append("\(path).\(key): not an allowed name") }
                if let propertySchema = properties[key] {
                    problems += check(inner, against: propertySchema, at: "\(path).\(key)")
                } else if let additional = schema["additionalProperties"] as? [String: Any] {
                    problems += check(inner, against: additional, at: "\(path).\(key)")
                } else if (schema["additionalProperties"] as? Bool) == false {
                    problems.append("\(path).\(key): not allowed")
                }
            }
        }
        return problems
    }
}

extension SchemaTests {
    /// `file-kinds.json`'s schema allows exactly what the key check allows, describes every
    /// property, passes the shipped file, and refuses what the app refuses where a schema can.
    @Test func fileKindsSchemaMatchesTheTypes() throws {
        let schema = try Self.schema("file-kinds.schema.json")
        let definitions = try #require(schema["$defs"] as? [String: [String: Any]])
        func keys(_ object: [String: Any]) -> Set<String> {
            Set((object["properties"] as? [String: Any] ?? [:]).keys).subtracting(["$schema"])
        }
        guard case .object(let top) = FileKindsFile.shape,
              case .array(.object(let kind)) = top["kinds"],
              case .array(.object(let breakdown)) = top["breakdowns"]
        else { Issue.record("unexpected shape"); return }
        #expect(keys(schema) == Set(top.keys))
        #expect(keys(definitions["kind"] ?? [:]) == Set(kind.keys))
        #expect(keys(definitions["breakdown"] ?? [:]) == Set(breakdown.keys))
        #expect((schema["properties"] as? [String: [String: Any]])?["formatVersion"]?["enum"] as? [Int] == [FileKindsFile.currentFormatVersion])
        for (name, definition) in [("file", schema)] + definitions.map({ ($0.key, $0.value) }) {
            for (property, value) in definition["properties"] as? [String: [String: Any]] ?? [:] {
                #expect((value["description"] as? String)?.isEmpty == false || value["$ref"] != nil, "\(name).\(property) has no description")
            }
        }

        let validator = MiniSchemaValidator(root: schema)
        let shipped = validator.validate(try Self.json(FileKindsFile.defaults.encoded()))
        #expect(shipped.isEmpty, "\(shipped)")
        // Every bad file the app refuses whose fault a schema can see, the schema refuses too.
        let schemaCanSee: Set<String> = ["formatVersion", "kinds", "kinds[0].id", "kinds[0].name", "kinds[0].icon", "kinds[0].colour", "breakdowns", "displayOrder"]
        for bad in FileKindsTests.badFiles where schemaCanSee.contains(bad.path) {
            #expect(!validator.validate(try Self.json(Data(bad.text.utf8))).isEmpty, "the schema accepted \(bad.text)")
        }
    }

    @Test func theSizeBreakdownSettingsAreInTheSettingsSchema() throws {
        let schema = try Self.schema("settings.schema.json")
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(properties["sizeBreakdown"]?["default"] as? String == ConfigurationSettings.defaults.sizeBreakdown)
        #expect((properties["sizeBreakdownByRepository"]?["default"] as? [String: Any])?.isEmpty == true)
        let validator = MiniSchemaValidator(root: schema)
        let chosen = #"{"formatVersion": 1, "sizeBreakdown": "code-tests-docs", "sizeBreakdownByRepository": {"acme/docs": "total"}}"#
        #expect(validator.validate(try Self.json(Data(chosen.utf8))).isEmpty)
        #expect(try ConfigurationSettings.decode(Data(chosen.utf8)).sizeBreakdownByRepository == ["acme/docs": "total"])
        for text in [#"{"formatVersion": 1, "sizeBreakdown": "Code Tests"}"#,
                     #"{"formatVersion": 1, "sizeBreakdownByRepository": {"acme/api": "Total"}}"#,
                     #"{"formatVersion": 1, "sizeBreakdownByRepository": ["acme/api"]}"#] {
            #expect(throws: ConfigurationFileError.self, "the app accepted \(text)") { try ConfigurationSettings.decode(Data(text.utf8)) }
            #expect(!validator.validate(try Self.json(Data(text.utf8))).isEmpty, "the schema accepted \(text)")
        }
    }

    /// The diff's helpers, size and spacing: the schema's defaults, range and values are the
    /// type's, and what one refuses the other does.
    @Test func theDiffSettingsAreInTheSettingsSchema() throws {
        let schema = try Self.schema("settings.schema.json")
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        let defaults = try #require(try Self.json(ConfigurationSettings.defaults.encoded()) as? [String: Any])
        for key in ["diffHidesWhitespace", "diffMarksChangedWords", "diffGraysUnchangedLines", "diffShowsLineNumbers"] {
            #expect(properties[key]?["type"] as? String == "boolean", "\(key)")
            #expect(properties[key]?["default"] as? Bool == defaults[key] as? Bool, "\(key)")
        }
        #expect(properties["diffCodeSize"]?["default"] as? Int == DiffSettings.standard.codeSize)
        #expect(properties["diffCodeSize"]?["minimum"] as? Int == DiffSettings.codeSizeRange.lowerBound)
        #expect(properties["diffCodeSize"]?["maximum"] as? Int == DiffSettings.codeSizeRange.upperBound)
        #expect(properties["diffLineSpacing"]?["enum"] as? [String] == DiffLineSpacing.allCases.map(\.rawValue))
        #expect(properties["diffLineSpacing"]?["default"] as? String == DiffSettings.standard.lineSpacing.rawValue)
        let validator = MiniSchemaValidator(root: schema)
        let chosen = #"{"formatVersion": 1, "diffHidesWhitespace": true, "diffCodeSize": 9, "diffLineSpacing": "compact"}"#
        #expect(validator.validate(try Self.json(Data(chosen.utf8))).isEmpty)
        #expect(try ConfigurationSettings.decode(Data(chosen.utf8)).diff
                == DiffSettings(hidesWhitespace: true, codeSize: 9, lineSpacing: .compact))
        for text in [#"{"formatVersion": 1, "diffCodeSize": 17}"#,
                     #"{"formatVersion": 1, "diffCodeSize": 8}"#,
                     #"{"formatVersion": 1, "diffLineSpacing": "airy"}"#,
                     #"{"formatVersion": 1, "diffShowsLineNumbers": "yes"}"#] {
            #expect(throws: ConfigurationFileError.self, "the app accepted \(text)") { try ConfigurationSettings.decode(Data(text.utf8)) }
            #expect(!validator.validate(try Self.json(Data(text.utf8))).isEmpty, "the schema accepted \(text)")
        }
    }
}
