import Foundation

/// A layout in the configuration folder.
///
/// No layout is special. The layouts that ship with the app, "Decision first" and "Tabbed", are
/// the defaults a folder starts with, and can be renamed, changed, duplicated and deleted like
/// any other. Restore Default Layouts adds them back.
public struct LayoutEntry: Sendable, Hashable, Identifiable {
    public var layout: PageLayout
    /// Where it lives, relative to the folder: `layouts/<id>.json`.
    public var file: String
    /// False only for a default layout that a folder made before the defaults were files has
    /// not written yet. It shows and acts like any other, and the first change to the folder's
    /// layouts writes it. See `ConfigurationStore.defaultsWrittenMarker`.
    public var isWritten: Bool

    public init(layout: PageLayout, file: String, isWritten: Bool = true) {
        self.layout = layout
        self.file = file
        self.isWritten = isWritten
    }

    public var id: String { layout.id }

    /// "1 tab, 7 blocks".
    public var shape: String {
        let tabs = layout.tabs.count
        let blocks = layout.placements.count
        return "\(tabs) \(tabs == 1 ? "tab" : "tabs"), \(blocks) \(blocks == 1 ? "block" : "blocks")"
    }
}

/// What Restore Default Layouts does, or would do, to each default layout.
public struct DefaultLayoutsRestore: Sendable, Hashable {
    public enum Action: Sendable, Hashable {
        /// Not in the folder, so it is added.
        case added
        /// In the folder and unchanged, so it is left alone.
        case unchanged
        /// Changed, so the changed one moves to a new id and name, and the default is added
        /// under its own.
        case editedKeptAs(id: String, name: String)
    }

    public struct Item: Sendable, Hashable {
        /// The default layout, as it ships.
        public var layout: PageLayout
        public var action: Action
    }

    public var items: [Item]
    /// The new default layout setting, when it pointed at an edited default that moves.
    public var newDefaultLayout: String?

    /// True when a restore would change nothing anyone can see.
    public var changesNothing: Bool { items.allSatisfy { $0.action == .unchanged } }

    /// One sentence per default, such as "Tabbed is added back."
    public var lines: [String] {
        items.map { item in
            switch item.action {
            case .added: "\(item.layout.name) is added back."
            case .unchanged: "\(item.layout.name) is here and unchanged, so it is left alone."
            case .editedKeptAs(_, let name): "\(item.layout.name) was changed. The changed one is kept as \u{201C}\(name)\u{201D}, and the default is added under its own name."
            }
        }
    }

    /// The version's summary.
    public var summary: String {
        var parts: [String] = []
        let added = items.filter { $0.action == .added }.map(\.layout.name)
        if !added.isEmpty { parts.append("added \(added.joined(separator: " and "))") }
        for item in items {
            if case .editedKeptAs(_, let name) = item.action {
                parts.append("kept the changed \(item.layout.name) as \(name)")
            }
        }
        return parts.isEmpty ? "The default layouts are all here, unchanged" : "Restored the default layouts: " + parts.joined(separator: "; ")
    }
}

extension ConfigurationStore {
    /// `layouts/.default-layouts-written`: present once the default layouts have been written
    /// into the folder as files. From then on only files count, so a default that is missing
    /// was deleted and stays deleted until Restore Default Layouts.
    ///
    /// A folder made before the defaults were files does not have it. There a default with no
    /// file is shown as if it had one, so starting the app changes nothing and records nothing.
    /// The first rename, change or delete of a layout, or a restore of the defaults, writes the
    /// defaults it lacks and this file, in the same version.
    public static let defaultsWrittenMarker = "\(layoutsFolderName)/.default-layouts-written"

    static let defaultsWrittenText = """
        The layouts that ship with github-pr-explorer were written into this folder as ordinary files.
        Each can be renamed, changed or deleted. While this file is here, a missing one stays deleted.
        Restore Default Layouts in Settings, or `github-pr-explorer-ctl layouts restore-defaults`, adds them back.

        """

    var defaultsAreWritten: Bool { FileManager.default.fileExists(atPath: url(for: Self.defaultsWrittenMarker).path) }

    /// Layouts ordered by name, ignoring case, then by id.
    public static func sortedByName(_ entries: [LayoutEntry]) -> [LayoutEntry] {
        entries.sorted { ($0.layout.name.localizedLowercase, $0.id) < ($1.layout.name.localizedLowercase, $1.id) }
    }

    /// The snapshot's layouts from the files read, keyed by file. In a folder without the
    /// marker, a default with no file at all is added, not yet written.
    func layoutEntries(_ fileLayouts: [String: PageLayout]) -> [LayoutEntry] {
        var entries = fileLayouts.map { LayoutEntry(layout: $0.value, file: $0.key) }
        if !defaultsAreWritten {
            for layout in builtIn.layouts {
                let file = Self.layoutFile(id: layout.id)
                guard !entries.contains(where: { $0.id == layout.id }),
                      !FileManager.default.fileExists(atPath: url(for: file).path) else { continue }
                entries.append(LayoutEntry(layout: layout, file: file, isWritten: false))
            }
        }
        return Self.sortedByName(entries)
    }

    /// The default layout's file, as it ships: the package's own bytes.
    private func defaultLayoutData(_ layout: PageLayout) throws(ConfigurationError) -> Data {
        if let file = LayoutLibrary.builtInFiles().first(where: { $0.name == "\(layout.id).json" }), !file.data.isEmpty,
           (try? PageLayout.decode(file.data, fileName: file.name)) == layout {
            return file.data
        }
        do { return try layout.encoded() + Data([0x0A]) } catch { throw ConfigurationError("Could not encode the layout: \(error)") }
    }

    /// For a new folder: every default layout and the marker.
    func writeDefaultLayoutFiles() throws {
        for layout in builtIn.layouts {
            try defaultLayoutData(layout).write(to: url(for: Self.layoutFile(id: layout.id)), options: .atomic)
        }
        try Data(Self.defaultsWrittenText.utf8).write(to: url(for: Self.defaultsWrittenMarker), options: .atomic)
    }

    /// In a folder without the marker, writes the defaults it shows but has no file for, and
    /// the marker, so that the change about to be made is the only thing that differs from
    /// what the person sees. Recorded with that change.
    private func writeUnwrittenDefaults() throws(ConfigurationError) {
        guard !defaultsAreWritten else { return }
        for entry in snapshot.layouts where !entry.isWritten {
            try write(defaultLayoutData(entry.layout), to: entry.file)
        }
        try write(Data(Self.defaultsWrittenText.utf8), to: Self.defaultsWrittenMarker)
    }

    private func existingLayout(_ id: String) throws(ConfigurationError) -> LayoutEntry {
        guard let entry = snapshot.entry(id: id) else {
            let ids = snapshot.layouts.map(\.id)
            throw ConfigurationError("No layout has the id \"\(id)\". Layouts: \(ids.isEmpty ? "none" : ids.joined(separator: ", ")).")
        }
        return entry
    }

    private func refuseIfBroken(_ file: String) throws(ConfigurationError) {
        if let problem = snapshot.problems.first(where: { $0.file == file && $0.refusesFile }) {
            throw ConfigurationError("\(file) has a problem, so it was not changed: \(problem). Fix the file, or restore an earlier version from History.")
        }
    }

    private func encodedLayout(_ layout: PageLayout) throws(ConfigurationError) -> Data {
        let data: Data
        do { data = try layout.encoded() + Data([0x0A]) } catch { throw ConfigurationError("Could not encode the layout: \(error)") }
        do throws(LayoutFileError) {
            _ = try PageLayout.decode(data, fileName: Self.layoutFile(id: layout.id))
        } catch {
            throw ConfigurationError(error.description)
        }
        return data
    }

    // MARK: Changing a layout

    /// Writes a layout over the one with its id, in place, and records it. Rename uses it, and
    /// so will editing a layout on the page.
    @discardableResult
    public func saveLayout(_ layout: PageLayout, summary: String? = nil, author: ChangeAuthor) throws(ConfigurationError) -> LayoutEntry {
        try prepare(author: author)
        let entry = try existingLayout(layout.id)
        try refuseIfBroken(entry.file)
        let data = try encodedLayout(layout)
        try writeUnwrittenDefaults()
        try write(data, to: entry.file)
        reload(committingAs: author, summary: summary ?? "Changed the layout \(layout.name)")
        return snapshot.entry(id: layout.id) ?? LayoutEntry(layout: layout, file: entry.file)
    }

    /// Gives a layout a new name. Its id, and so its file, stay.
    @discardableResult
    public func renameLayout(id: String, to name: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let entry = try existingLayout(id)
        let newName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else { throw ConfigurationError("A layout's name cannot be empty.") }
        guard newName != entry.layout.name else { return "\(entry.layout.name) already has that name" }
        var layout = entry.layout
        layout.name = newName
        let summary = "Renamed the layout \(entry.layout.name) to \(newName)"
        try saveLayout(layout, summary: summary, author: author)
        return summary
    }

    /// Writes a copy of a layout to `layouts/<newID>.json`. The copy is named after the
    /// original with " copy", unless a name is given, and its id is made from the original's.
    @discardableResult
    public func duplicateLayout(id: String, as newID: String? = nil, name: String? = nil, author: ChangeAuthor) throws(ConfigurationError) -> LayoutEntry {
        try prepare(author: author)
        let original = try existingLayout(id)
        let chosen = newID ?? freeLayoutID(for: "\(id)-copy")
        guard PageLayout.isValidID(chosen) else {
            throw ConfigurationError("\"\(chosen)\" cannot be a layout id. Use lowercase letters, digits and hyphens, such as \"my-layout\".")
        }
        let file = Self.layoutFile(id: chosen)
        if snapshot.layouts.contains(where: { $0.id == chosen }) || FileManager.default.fileExists(atPath: url(for: file).path) {
            throw ConfigurationError("A layout with the id \"\(chosen)\" already exists. Pick another id.")
        }
        var copy = original.layout
        copy.id = chosen
        copy.name = name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "\(original.layout.name) copy"
        try write(encodedLayout(copy), to: file)
        reload(committingAs: author, summary: "Duplicated \(original.layout.name) as \(copy.name)")
        return snapshot.entry(id: chosen) ?? LayoutEntry(layout: copy, file: file)
    }

    /// Writes a new layout to `layouts/<id>.json`, as Save does for a layout made with New
    /// Layout… on the page. Refused when a layout or a file already has its id.
    @discardableResult
    public func addLayout(_ layout: PageLayout, summary: String? = nil, author: ChangeAuthor) throws(ConfigurationError) -> LayoutEntry {
        try prepare(author: author)
        guard PageLayout.isValidID(layout.id) else {
            throw ConfigurationError("\"\(layout.id)\" cannot be a layout id. Use lowercase letters, digits and hyphens, such as \"my-layout\".")
        }
        let file = Self.layoutFile(id: layout.id)
        if snapshot.layouts.contains(where: { $0.id == layout.id }) || FileManager.default.fileExists(atPath: url(for: file).path) {
            throw ConfigurationError("A layout with the id \"\(layout.id)\" already exists. Pick another id.")
        }
        try write(encodedLayout(layout), to: file)
        reload(committingAs: author, summary: summary ?? "Added the layout \(layout.name)")
        return snapshot.entry(id: layout.id) ?? LayoutEntry(layout: layout, file: file)
    }

    /// Every id a new layout must not take: the layouts listed and any file in `layouts/`.
    public var takenLayoutIDs: Set<String> {
        var ids = Set(snapshot.layouts.map(\.id))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: layoutsURL.path)) ?? [] where name.hasSuffix(".json") {
            ids.insert(String(name.dropLast(5)))
        }
        return ids
    }

    func freeLayoutID(for base: String) -> String {
        var candidate = base
        var number = 2
        while snapshot.layouts.contains(where: { $0.id == candidate })
            || FileManager.default.fileExists(atPath: url(for: Self.layoutFile(id: candidate)).path) {
            candidate = "\(base)-\(number)"
            number += 1
        }
        return candidate
    }

    /// Deletes a layout, a default as readily as any other. History keeps it. When it was the
    /// default layout, the first layout left by name becomes the default, in the same version.
    /// With none left, pages use the copy of Decision first compiled into the app.
    @discardableResult
    public func deleteLayout(id: String, author: ChangeAuthor) throws(ConfigurationError) -> String {
        try prepare(author: author)
        let entry = try existingLayout(id)
        let remaining = snapshot.layouts.filter { $0.id != id }
        var newDefault: LayoutEntry?
        if snapshot.settings.defaultLayout == id, let next = remaining.first {
            try refuseIfBroken(ConfigurationSettings.fileName)
            newDefault = next
        }
        try writeUnwrittenDefaults()
        let target = url(for: entry.file)
        if FileManager.default.fileExists(atPath: target.path) {
            do {
                try FileManager.default.removeItem(at: target)
            } catch {
                throw ConfigurationError("Could not delete \(entry.file): \(error.localizedDescription)")
            }
        }
        var summary = "Deleted the layout \(entry.layout.name)"
        if let newDefault {
            var settings = snapshot.settings
            settings.defaultLayout = newDefault.id
            try writeSettings(settings)
            summary += "; the default is now \(newDefault.layout.name)"
        }
        reload(committingAs: author, summary: summary)
        return summary
    }

    /// Kept for callers that name a layout by its file.
    public func deleteLayout(file: String, author: ChangeAuthor) throws(ConfigurationError) {
        try prepare(author: author)
        guard file.hasPrefix(Self.layoutsFolderName + "/"), file.hasSuffix(".json"), !file.contains(".."),
              let entry = snapshot.layouts.first(where: { $0.file == file }) else {
            throw ConfigurationError("\(file) is not a layout file.")
        }
        try deleteLayout(id: entry.id, author: author)
    }

    private func writeSettings(_ settings: ConfigurationSettings) throws(ConfigurationError) {
        let data: Data
        do { data = try settings.encoded() } catch { throw ConfigurationError("Could not encode the settings: \(error)") }
        try write(data, to: ConfigurationSettings.fileName)
    }

    // MARK: Restore Default Layouts

    /// What Restore Default Layouts would do, without doing it.
    public func defaultLayoutsRestorePlan() -> DefaultLayoutsRestore {
        var items: [DefaultLayoutsRestore.Item] = []
        var takenIDs = Set(snapshot.layouts.map(\.id))
        var takenNames = Set(snapshot.layouts.map { $0.layout.name.localizedLowercase })
        var newDefault: String?
        for shipped in builtIn.layouts {
            guard let entry = snapshot.entry(id: shipped.id) else {
                items.append(.init(layout: shipped, action: .added))
                continue
            }
            if entry.layout == shipped {
                items.append(.init(layout: shipped, action: .unchanged))
                continue
            }
            var id = "\(shipped.id)-edited"
            var number = 2
            while takenIDs.contains(id) || FileManager.default.fileExists(atPath: url(for: Self.layoutFile(id: id)).path) {
                id = "\(shipped.id)-edited-\(number)"
                number += 1
            }
            takenIDs.insert(id)
            // A default the person renamed keeps the name they gave it. One still under the
            // default's name is told apart by ", edited".
            var name = entry.layout.name
            if name.localizedLowercase == shipped.name.localizedLowercase {
                name = "\(shipped.name), edited"
                var count = 2
                while takenNames.contains(name.localizedLowercase) {
                    name = "\(shipped.name), edited \(count)"
                    count += 1
                }
            }
            takenNames.insert(name.localizedLowercase)
            if snapshot.settings.defaultLayout == shipped.id { newDefault = id }
            items.append(.init(layout: shipped, action: .editedKeptAs(id: id, name: name)))
        }
        return DefaultLayoutsRestore(items: items, newDefaultLayout: newDefault)
    }

    /// Adds the default layouts back, overwriting nothing. A default that is missing is added.
    /// One that is unchanged is left alone. One that was changed moves to a new id, named
    /// "Decision first, edited" unless it was renamed, and the default is added under its own
    /// id and name. When the default layout setting named a changed default, it follows the
    /// changed one to its new id, so pages look as they did. The whole restore is one version.
    @discardableResult
    public func restoreDefaultLayouts(author: ChangeAuthor) throws(ConfigurationError) -> DefaultLayoutsRestore {
        try prepare(author: author)
        for shipped in builtIn.layouts {
            try refuseIfBroken(Self.layoutFile(id: shipped.id))
        }
        let plan = defaultLayoutsRestorePlan()
        if plan.newDefaultLayout != nil { try refuseIfBroken(ConfigurationSettings.fileName) }
        // Nothing to add: the folder is left as it is, and no version is recorded.
        guard !plan.changesNothing else { return plan }
        try writeUnwrittenDefaults()
        for item in plan.items {
            let file = Self.layoutFile(id: item.layout.id)
            switch item.action {
            case .unchanged:
                break
            case .added:
                try write(defaultLayoutData(item.layout), to: file)
            case .editedKeptAs(let id, let name):
                guard var edited = snapshot.entry(id: item.layout.id)?.layout else { continue }
                edited.id = id
                edited.name = name
                try write(encodedLayout(edited), to: Self.layoutFile(id: id))
                try write(defaultLayoutData(item.layout), to: file)
            }
        }
        if let newDefault = plan.newDefaultLayout {
            var settings = snapshot.settings
            settings.defaultLayout = newDefault
            try writeSettings(settings)
        }
        reload(committingAs: author, summary: plan.summary)
        return plan
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
