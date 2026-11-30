import Foundation

// The main window's lists and the filter its list shows, worked out without SwiftUI: which list
// is chosen in the navigation list, a filter applied on it from Filter… and not saved, what the
// list's header says about that, and the buttons it offers (Figma rows E.2 and E.4).
//
// A change to a filter is a trial until it is saved. On Pull Requests the header says
// "Filtered" and offers Clear and Save List…, which keeps the filter as a new list. On a saved
// list it says "Edited" and offers Revert and Save, which writes the filter into that list.
// Choosing another list drops the change.

/// The lists, the one chosen, and a filter applied on it and not saved.
///
/// The window's model holds one and writes what a save returns to `saved-filters.json`. A
/// change made anywhere else, such as a hand edit or `ctl`, comes back through `takeIn`.
public struct ListFilterState: Sendable, Hashable {
    /// Everything first, which the navigation list calls Pull Requests, then the saved filters
    /// in their order.
    public private(set) var lists: [SavedFilter]
    /// The id of the list the window shows.
    public private(set) var chosenID: String
    /// A filter applied from the Filter popover and not saved. Never one equivalent to the
    /// chosen list's own filter: applying that drops it instead.
    public private(set) var applied: PullRequestFilter?

    public init(lists: [SavedFilter] = [.everything] + SavedFilterFile.defaults.savedFilters,
                chosenID: String = SavedFilter.everythingID, applied: PullRequestFilter? = nil) {
        self.lists = lists
        self.chosenID = lists.contains { $0.id == chosenID } ? chosenID : SavedFilter.everythingID
        self.applied = nil
        if let applied { apply(applied) }
    }

    /// The list chosen, or Everything when its id is gone.
    public var chosen: SavedFilter {
        lists.first { $0.id == chosenID } ?? .everything
    }

    /// The filter the list shows: the one applied on it, or else the list's own.
    public var shown: PullRequestFilter {
        applied ?? chosen.filter
    }

    /// How the list is sorted and grouped: the chosen list's own arrangement. Nothing changes
    /// it here yet. The view editor is to let a person try a sort or grouping before saving it,
    /// as a filter is tried today, and will add an arrangement applied beside `applied`.
    public var arrangement: ListArrangement {
        chosen.arrangement
    }

    /// The chosen list's description, one line, or nil. Pull Requests has none.
    public var description: String? {
        SavedFilter.cleanDescription(chosen.description)
    }

    /// The line under the list's title: the count, then the description where the list has
    /// one, "7 pull requests · What stops a merge in the API".
    public func headerLine(matching: Int, open: Int) -> String {
        let count = countText(matching: matching, open: open)
        guard let description else { return count }
        return "\(count) \u{00B7} \(description)"
    }

    /// True when a filter is applied that the chosen list does not have.
    public var hasChange: Bool {
        applied.map { !$0.isEquivalent(to: chosen.filter) } ?? false
    }

    // MARK: What the header shows

    /// The word after the list's title when its filter is changed and not saved.
    public enum Mark: String, Sendable, Hashable {
        /// On Pull Requests: a filter is applied.
        case filtered
        /// On a saved list: its filter is changed.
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
            case .edited: "This list\u{2019}s filter is changed and not saved. Revert goes back to the saved one."
            }
        }
    }

    /// "Filtered" on Pull Requests and "Edited" on a saved list, when the filter is changed;
    /// otherwise nil.
    public var mark: Mark? {
        guard hasChange else { return nil }
        return chosen.isEverything ? .filtered : .edited
    }

    /// The buttons before Filter… in the list's header, left to right: Clear and Save List… on
    /// a filtered Pull Requests, Revert and Save on an edited list, and none otherwise.
    /// `canChangeLists` is false where the window cannot write saved filters; the buttons that
    /// save are then disabled, and Clear and Revert still work.
    public func headerButtons(canChangeLists: Bool) -> [ListHeaderButton] {
        switch mark {
        case nil: []
        case .filtered?: [ListHeaderButton(.clear, canChangeLists: canChangeLists),
                          ListHeaderButton(.saveList, canChangeLists: canChangeLists)]
        case .edited?: [ListHeaderButton(.revert, canChangeLists: canChangeLists),
                        ListHeaderButton(.save, canChangeLists: canChangeLists)]
        }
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

    /// True when a name can be saved: anything but empty or blank.
    public static func canSave(name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Changes

    /// Chooses the list the window shows. A filter applied on the list chosen before is dropped.
    public mutating func choose(_ id: String) {
        let next = lists.contains { $0.id == id } ? id : SavedFilter.everythingID
        guard next != chosenID else { return }
        chosenID = next
        applied = nil
    }

    /// Apply in the Filter popover. A filter equivalent to the list's own is no change, so
    /// nothing is applied and the header stays plain.
    public mutating func apply(_ filter: PullRequestFilter) {
        applied = filter.isEquivalent(to: chosen.filter) ? nil : filter
    }

    /// Clear on Pull Requests and Revert on a saved list: the list shows as it is saved.
    public mutating func discardChange() {
        applied = nil
    }

    /// Takes in the saved filters after a change from anywhere: the window, a hand edit, `ctl`
    /// or MCP. A chosen list that is gone gives way to Pull Requests. A filter applied stays
    /// unless it now equals the list's own.
    public mutating func takeIn(_ filters: [SavedFilter]) {
        lists = filters
        if !filters.contains(where: { $0.id == chosenID }) {
            choose(SavedFilter.everythingID)
        }
        if let applied { apply(applied) }
    }

    /// Save List… and the Filter popover's save form: `filter` becomes a new list named `name`,
    /// last in the navigation list, and is chosen, so whatever was applied on the list before is
    /// gone. Returns the list to write, or nil, changing nothing, when the name is blank.
    public mutating func saveAsNewList(_ filter: PullRequestFilter, named name: String) -> SavedFilter? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let id = SavedFilter.id(forName: trimmed, taken: lists.map(\.id))
        let saved = SavedFilter(id: id, name: trimmed, filter: filter)
        lists.append(saved)
        chosenID = id
        applied = nil
        return saved
    }

    /// Save on an edited list: the filter applied becomes the list's own, and the header goes
    /// back to plain. Returns the list to write, or nil, changing nothing, on Pull Requests or
    /// with no change.
    public mutating func saveChangeToChosenList() -> SavedFilter? {
        guard hasChange, let applied, !chosen.isEverything,
              let position = lists.firstIndex(where: { $0.id == chosenID }) else { return nil }
        lists[position].filter = applied
        self.applied = nil
        return lists[position]
    }
}

/// A button in the list's header, before Filter….
public struct ListHeaderButton: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        case clear, saveList, revert, save
    }

    public var kind: Kind
    public var isEnabled: Bool

    public var id: Kind { kind }

    public init(_ kind: Kind, canChangeLists: Bool) {
        self.kind = kind
        isEnabled = canChangeLists || !kind.saves
    }

    /// What the explanation is where lists cannot be changed, as the Filter popover's save
    /// button has it.
    public static let cannotChangeListsHelp = "Lists cannot be changed here"

    public var title: String {
        switch kind {
        case .clear: "Clear"
        case .saveList: "Save List\u{2026}"
        case .revert: "Revert"
        case .save: "Save"
        }
    }

    /// The tooltip: one short sentence, or the reason it is disabled.
    public var help: String {
        guard isEnabled else { return Self.cannotChangeListsHelp }
        return switch kind {
        case .clear: "Show every open pull request again"
        case .saveList: "Keep this filter as a new list in the navigation list"
        case .revert: "Go back to this list as it is saved"
        case .save: "Keep this filter as this list\u{2019}s own"
        }
    }
}

extension ListHeaderButton.Kind {
    /// True for the buttons that write a list.
    public var saves: Bool { self == .saveList || self == .save }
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
