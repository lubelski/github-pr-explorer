import Foundation

// The main window's lists and what its list shows, worked out without SwiftUI: which list is
// chosen in the navigation list, the changes tried on it in the view editor and not saved, what
// the list's header says about them, and the buttons the header and the editor's footer offer
// (Figma rows E.2, E.4 and E.8).
//
// A change is a trial until it is saved. On a saved list the trial can be its filter, its sort,
// grouping and columns (its arrangement), its name and its description; the header says
// "Edited" and offers Revert and Save, which writes all of them into the list. On Pull Requests
// only the filter is a trial; the header says "Filtered" and offers Clear and Save List…, which
// keeps the filter, sort, grouping and columns as a new list. Pull Requests' sort, grouping and
// columns are kept as soon as they change, so they are never a trial. Choosing another list
// drops the trial.

/// The lists, the one chosen, and the changes tried on it and not saved.
///
/// The window's model holds one and writes what a save returns to `lists.json`. A
/// change made anywhere else, such as a hand edit or `ctl`, comes back through `takeIn`.
public struct ListFilterState: Sendable, Hashable {
    /// Everything first, which the navigation list calls Pull Requests, then the saved filters
    /// in their order.
    public private(set) var lists: [SavedFilter]
    /// The id of the list the window shows.
    public private(set) var chosenID: String
    /// A filter tried in the view editor and not saved. Never one equivalent to the chosen
    /// list's own filter: trying that drops it instead.
    public private(set) var applied: PullRequestFilter?
    /// A sort, grouping and columns tried on a saved list and not saved. Never the list's own,
    /// and never set on Pull Requests, whose arrangement is kept at once (`setArrangement`).
    public private(set) var appliedArrangement: ListArrangement?
    /// The name as typed in the view editor, kept as typed so the field shows what was typed.
    /// Only on a saved list. Nil, or a name that trims to the saved one, is no change.
    public private(set) var appliedName: String?
    /// The description as typed in the view editor. Only on a saved list. Nil, or a text that
    /// cleans to the saved one (`SavedFilter.cleanDescription`), is no change.
    public private(set) var appliedDescription: String?

    public init(lists: [SavedFilter] = [.everything] + ListsFile.defaults.lists,
                chosenID: String = SavedFilter.pullRequestsID, applied: PullRequestFilter? = nil) {
        self.lists = lists
        self.chosenID = lists.contains { $0.id == chosenID } ? chosenID : SavedFilter.pullRequestsID
        self.applied = nil
        if let applied { apply(applied) }
    }

    /// The list chosen, as it is saved, or Everything when its id is gone.
    public var chosen: SavedFilter {
        lists.first { $0.id == chosenID } ?? .everything
    }

    /// The filter the list shows: the one tried on it, or else the list's own.
    public var shown: PullRequestFilter {
        applied ?? chosen.filter
    }

    /// How the list is sorted and grouped, and the columns it shows: the arrangement tried on
    /// it, or else its own.
    public var arrangement: ListArrangement {
        appliedArrangement ?? chosen.arrangement
    }

    /// The name the list's header shows: the name tried, trimmed, or the saved one when the
    /// name tried is blank.
    public var name: String {
        guard !chosen.isPullRequests, let appliedName else { return chosen.name }
        let trimmed = appliedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? chosen.name : trimmed
    }

    /// What the view editor's name field holds: the name as typed, or the saved one.
    public var nameAsTyped: String {
        appliedName ?? chosen.name
    }

    /// What the view editor's description field holds: the description as typed, or the saved
    /// one, or empty.
    public var descriptionAsTyped: String {
        appliedDescription ?? chosen.description ?? ""
    }

    /// The list's description as shown, one line, or nil: the one tried, or else the saved one.
    /// Pull Requests has none.
    public var description: String? {
        guard !chosen.isPullRequests else { return nil }
        return SavedFilter.cleanDescription(appliedDescription ?? chosen.description)
    }

    /// The line under the list's title: the count, then the description where the list has
    /// one, "7 pull requests · What stops a merge in the API".
    public func headerLine(matching: Int, open: Int) -> String {
        let count = countText(matching: matching, open: open)
        guard let description else { return count }
        return "\(count) \u{00B7} \(description)"
    }

    // MARK: What is changed

    /// True when a filter is tried that the chosen list does not have.
    public var filterIsChanged: Bool {
        applied.map { !$0.isEquivalent(to: chosen.filter) } ?? false
    }

    /// True when a sort, grouping or choice of columns is tried that the chosen list does not
    /// have.
    public var arrangementIsChanged: Bool {
        appliedArrangement.map { $0 != chosen.arrangement } ?? false
    }

    /// True when a name is tried that, trimmed, differs from the saved one, blank included.
    public var nameIsChanged: Bool {
        guard !chosen.isPullRequests, let appliedName else { return false }
        return appliedName.trimmingCharacters(in: .whitespacesAndNewlines) != chosen.name
    }

    /// True when a description is tried that, cleaned, differs from the saved one.
    public var descriptionIsChanged: Bool {
        guard !chosen.isPullRequests, let appliedDescription else { return false }
        return SavedFilter.cleanDescription(appliedDescription) != SavedFilter.cleanDescription(chosen.description)
    }

    /// True when anything is tried that the chosen list does not have: its filter, its sort
    /// and grouping, its name or its description.
    public var hasChange: Bool {
        filterIsChanged || arrangementIsChanged || nameIsChanged || descriptionIsChanged
    }

    /// True when the name tried can be saved: a list needs a name.
    public var nameCanBeSaved: Bool {
        Self.canSave(name: nameAsTyped)
    }

    // MARK: What the header shows

    /// The word after the list's title when the list is changed and not saved.
    public enum Mark: String, Sendable, Hashable {
        /// On Pull Requests: a filter is applied.
        case filtered
        /// On a saved list: something about it is changed.
        case edited

        public var title: String {
            switch self {
            case .filtered: "Filtered"
            case .edited: "Edited"
            }
        }

        public var help: String {
            switch self {
            case .filtered: "A filter is applied and not saved. Clear shows every pull request again."
            case .edited: "This list is changed and not saved. Revert goes back to the list as it is saved."
            }
        }
    }

    /// "Filtered" on Pull Requests and "Edited" on a saved list, when it is changed; otherwise
    /// nil.
    public var mark: Mark? {
        guard hasChange else { return nil }
        return chosen.isPullRequests ? .filtered : .edited
    }

    /// The buttons before the view editor's button in the list's header, left to right: Clear
    /// and Save List… on a filtered Pull Requests, Revert and Save on an edited list, and none
    /// otherwise. `canChangeLists` is false where the window cannot write saved filters; the
    /// buttons that save are then disabled, and Clear and Revert still work.
    public func headerButtons(canChangeLists: Bool) -> [ListHeaderButton] {
        guard mark != nil else { return [] }
        return editorButtons(canChangeLists: canChangeLists).trailing.filter { $0.kind != .saveAsNewList }
    }

    /// The view editor's footer: at the left Delete List… on a saved list, and at the right
    /// Revert, Save as New List… and Save on a saved list, or Clear and Save List… on Pull
    /// Requests. Revert, Save, Clear and Save List… are enabled exactly when the header shows
    /// them, so the two places always agree. Save also needs a name.
    public func editorButtons(canChangeLists: Bool) -> (leading: [ListHeaderButton], trailing: [ListHeaderButton]) {
        let changed = hasChange
        if chosen.isPullRequests {
            return ([], [ListHeaderButton(.clear, isEnabled: changed),
                         ListHeaderButton(.saveList, isEnabled: changed && canChangeLists,
                                          disabledHelp: canChangeLists ? nil : ListHeaderButton.cannotChangeListsHelp)])
        }
        let cannot = canChangeLists ? nil : ListHeaderButton.cannotChangeListsHelp
        return ([ListHeaderButton(.deleteList, isEnabled: canChangeLists, disabledHelp: cannot)],
                [ListHeaderButton(.revert, isEnabled: changed),
                 ListHeaderButton(.saveAsNewList, isEnabled: canChangeLists, disabledHelp: cannot),
                 ListHeaderButton(.save, isEnabled: changed && canChangeLists && nameCanBeSaved,
                                  disabledHelp: cannot ?? (nameCanBeSaved ? nil : ListHeaderButton.needsANameHelp))])
    }

    /// The line under the list's title: "9 of 35 pull requests" on a filtered Pull Requests,
    /// matches then every open pull request, and otherwise "35 pull requests".
    public func countText(matching: Int, open: Int) -> String {
        mark == .filtered ? ListAndDetailsHeader.count(matching, of: open) : ListAndDetailsHeader.count(matching)
    }

    // MARK: Naming a new list

    /// The name a new list is offered, drawn from its filter: the filter's plain words without
    /// the closing full stop, cut to 40 characters. When a list already has that name, a number
    /// is added, "… 2", so no two rows of the navigation list read the same. Empty for a filter
    /// that keeps every pull request, which has nothing to be named after.
    public func suggestedName(for filter: PullRequestFilter) -> String {
        guard !filter.matchesEverything else { return "" }
        let words = filter.summary.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let base = words.count > 40 ? String(words.prefix(39)).trimmingCharacters(in: .whitespaces) + "\u{2026}" : words
        let taken = Set(lists.map { NavigationListRow.title(of: $0).lowercased() } + lists.map { $0.name.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var number = 2
        while taken.contains("\(base) \(number)".lowercased()) { number += 1 }
        return "\(base) \(number)"
    }

    /// The name Save List… and Save as New List… fill in: on Pull Requests, the filter's words
    /// (`suggestedName(for:)`); on a saved list, its name as shown with "copy" after it, as
    /// Duplicate names a copy.
    public var suggestedNewListName: String {
        guard !chosen.isPullRequests else { return suggestedName(for: shown) }
        return Self.copyName(name, taken: Set(lists.map(\.name)))
    }

    /// "Mine copy", or "Mine copy 2" when that is taken.
    public static func copyName(_ name: String, taken: Set<String>) -> String {
        var candidate = "\(name) copy"
        var number = 2
        while taken.contains(candidate) {
            candidate = "\(name) copy \(number)"
            number += 1
        }
        return candidate
    }

    /// True when a name can be saved: anything but empty or blank.
    public static func canSave(name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Changes

    /// Chooses the list the window shows. Whatever was tried on the list chosen before is
    /// dropped.
    public mutating func choose(_ id: String) {
        let next = lists.contains { $0.id == id } ? id : SavedFilter.pullRequestsID
        guard next != chosenID else { return }
        chosenID = next
        dropTrial()
    }

    /// A filter tried in the view editor. A filter equivalent to the list's own is no change,
    /// so nothing is tried and the header stays plain.
    public mutating func apply(_ filter: PullRequestFilter) {
        applied = filter.isEquivalent(to: chosen.filter) ? nil : filter
    }

    /// A sort, grouping or choice of columns, from the view editor or the table's header. On a
    /// saved list it is tried, and the list says Edited until it is saved or reverted; one
    /// equal to the list's own is no change. On Pull Requests it is kept at once: it becomes
    /// Pull Requests' own here, and is returned for the window to write (`pullRequestsList` in
    /// the file). Returns nil when there is nothing to write.
    public mutating func setArrangement(_ arrangement: ListArrangement) -> ListArrangement? {
        guard chosen.isPullRequests else {
            appliedArrangement = arrangement == chosen.arrangement ? nil : arrangement
            return nil
        }
        guard let position = lists.firstIndex(where: { $0.isPullRequests }) else { return nil }
        guard lists[position].arrangement != arrangement else { return nil }
        lists[position].arrangement = arrangement
        return arrangement
    }

    /// A name typed in the view editor, kept as typed. Pull Requests cannot be renamed, so
    /// there it is ignored.
    public mutating func applyName(_ name: String) {
        guard !chosen.isPullRequests else { return }
        appliedName = name == chosen.name ? nil : name
    }

    /// A description typed in the view editor, kept as typed. Pull Requests has none, so there
    /// it is ignored.
    public mutating func applyDescription(_ text: String) {
        guard !chosen.isPullRequests else { return }
        appliedDescription = text == (chosen.description ?? "") ? nil : text
    }

    /// Clear on Pull Requests and Revert on a saved list: the list shows as it is saved. On
    /// Pull Requests that is its filter; its sort and grouping were kept as they changed.
    public mutating func discardChange() {
        dropTrial()
    }

    /// Takes in the saved filters after a change from anywhere: the window, a hand edit, `ctl`
    /// or MCP. A chosen list that is gone gives way to Pull Requests. What was tried stays,
    /// except a filter or an arrangement that now equals the list's own.
    public mutating func takeIn(_ filters: [SavedFilter]) {
        lists = filters
        if !filters.contains(where: { $0.id == chosenID }) {
            choose(SavedFilter.pullRequestsID)
        }
        if let applied { apply(applied) }
        if let appliedArrangement, appliedArrangement == chosen.arrangement { self.appliedArrangement = nil }
    }

    /// Save List… on Pull Requests and Save as New List… on a saved list: what the list shows,
    /// its filter, sort and grouping, and on a saved list its description, becomes a new list
    /// named `name`, last in the navigation list, and is chosen. The list it was made from is
    /// left as it is saved. Returns the list to write, or nil, changing nothing, when the name
    /// is blank.
    public mutating func saveAsNewList(named name: String) -> SavedFilter? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let id = SavedFilter.id(forName: trimmed, taken: lists.map(\.id))
        let saved = SavedFilter(id: id, name: trimmed, filter: shown, description: description, arrangement: arrangement)
        lists.append(saved)
        chosenID = id
        dropTrial()
        return saved
    }

    /// Save on an edited list: everything tried, its name, description, filter, sort and
    /// grouping, becomes the list's own, and the header goes back to plain. Returns the list to
    /// write, or nil, changing nothing, on Pull Requests, with no change, or with a blank name.
    public mutating func saveChangeToChosenList() -> SavedFilter? {
        guard hasChange, nameCanBeSaved, !chosen.isPullRequests,
              let position = lists.firstIndex(where: { $0.id == chosenID }) else { return nil }
        var saved = lists[position]
        saved.name = name
        saved.description = description
        saved.filter = shown
        saved.arrangement = arrangement
        lists[position] = saved
        dropTrial()
        return saved
    }

    private mutating func dropTrial() {
        applied = nil
        appliedArrangement = nil
        appliedName = nil
        appliedDescription = nil
    }
}

/// A button in the list's header, before the view editor's button, or in the view editor's
/// footer.
public struct ListHeaderButton: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        case clear, saveList, revert, save, saveAsNewList, deleteList
    }

    public var kind: Kind
    public var isEnabled: Bool
    /// Why it is disabled, when that is not plain from the list: lists cannot be changed here,
    /// or the name is blank.
    public var disabledHelp: String?

    public var id: Kind { kind }

    public init(_ kind: Kind, isEnabled: Bool, disabledHelp: String? = nil) {
        self.kind = kind
        self.isEnabled = isEnabled
        self.disabledHelp = isEnabled ? nil : disabledHelp
    }

    /// The header's form: enabled unless it saves where lists cannot be changed.
    public init(_ kind: Kind, canChangeLists: Bool) {
        self.init(kind, isEnabled: canChangeLists || !kind.saves, disabledHelp: Self.cannotChangeListsHelp)
    }

    /// What the explanation is where lists cannot be changed.
    public static let cannotChangeListsHelp = "Lists cannot be changed here"
    /// What Save says while the name is blank.
    public static let needsANameHelp = "A list needs a name"

    public var title: String {
        switch kind {
        case .clear: "Clear"
        case .saveList: "Save List\u{2026}"
        case .revert: "Revert"
        case .save: "Save"
        case .saveAsNewList: "Save as New List\u{2026}"
        case .deleteList: "Delete List\u{2026}"
        }
    }

    /// The tooltip: one short sentence, or the reason it is disabled.
    public var help: String {
        if let disabledHelp { return disabledHelp }
        return switch kind {
        case .clear: "Show every open pull request again"
        case .saveList: "Keep this filter, sort and grouping as a new list in the navigation list"
        case .revert: "Go back to this list as it is saved"
        case .save: "Keep these changes in this list"
        case .saveAsNewList: "Keep this list as it is now as a new list, and leave this one as it is saved"
        case .deleteList: "Delete this list. History in Settings keeps it."
        }
    }
}

extension ListHeaderButton.Kind {
    /// True for the buttons that write a list.
    public var saves: Bool { self != .clear && self != .revert }
}

extension ListAndDetailsHeader {
    /// "9 of 35 pull requests": the matches, then every open pull request.
    public static func count(_ matching: Int, of total: Int) -> String {
        "\(matching) of \(total) pull \(total == 1 ? "request" : "requests")"
    }
}

extension PullRequestFilter {
    /// True when both keep the same pull requests by their make-up: the same sets of the same
    /// conditions, in any order, each with the same values in any order. A filter changed and
    /// then changed back is equivalent to what it was, though its values may have moved.
    public func isEquivalent(to other: PullRequestFilter) -> Bool {
        if matchesEverything || other.matchesEverything { return matchesEverything == other.matchesEverything }
        return Self.shape(of: self) == Self.shape(of: other)
    }

    private struct ConditionShape: Hashable {
        var field: FilterField
        var `operator`: FilterOperator
        var values: Set<String>
    }

    private static func shape(of filter: PullRequestFilter) -> Set<Set<ConditionShape>> {
        Set(filter.sets.map { set in
            Set(set.conditions.map { ConditionShape(field: $0.field, operator: $0.operator, values: Set($0.values)) })
        })
    }
}
