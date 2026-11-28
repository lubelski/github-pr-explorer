import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// Edit Layout's operations: pure changes to a layout value, which the page in edit mode only
/// calls, and Save, which writes one version.
@Suite struct LayoutEditingTests {
    let decisionFirst = PageLayout.decisionFirst
    let tabbed = LayoutLibrary.builtIn().layout(id: "tabbed")

    func kinds(_ layout: PageLayout, tab: Int = 0, column: Int) -> [BlockKind] {
        layout.tabs[tab].columns[column].blocks.map(\.kind)
    }

    // MARK: The header

    @Test func theHeaderKindsAreNew() {
        #expect(BlockKind.titleAndStatus.rawValue == "titleAndStatus")
        #expect(BlockKind.actions.rawValue == "actions")
        #expect(BlockKind.titleAndStatus.title == "Title and status")
        #expect(BlockKind.actions.title == "Actions")
        #expect(BlockKind.allCases.filter(\.isHeader) == [.titleAndStatus, .actions])
    }

    @Test func aLayoutThatPlacesNeitherHasAFixedHeader() throws {
        #expect(decisionFirst.headerIsFixed)
        #expect(tabbed.headerIsFixed)
        for file in LayoutLibrary.builtInFiles() {
            #expect(try PageLayout.decode(file.data, fileName: file.name).headerIsFixed, "\(file.name)")
        }
        var one = decisionFirst
        one.tabs[0].columns[1].blocks.append(BlockPlacement(.actions, .small))
        #expect(!one.headerIsFixed, "placing either one places the header")
    }

    @Test func headerBlocksRoundTripThroughAFile() throws {
        let text = #"{"formatVersion": 1, "id": "header-left", "name": "Header left", "tabs": [{"name": "Main", "columns": [{"width": 1, "blocks": [{"kind": "titleAndStatus", "size": "small"}, {"kind": "actions", "size": "large"}]}, {"width": 2, "blocks": [{"kind": "description", "size": "large"}]}]}]}"#
        let layout = try PageLayout.decode(Data(text.utf8), fileName: "header-left.json")
        #expect(layout.placements.map(\.kind) == [.titleAndStatus, .actions, .description])
        #expect(try PageLayout.decode(layout.encoded(), fileName: "header-left.json") == layout)
    }

    @Test func placingTheHeaderPutsItWhereItWas() {
        var layout = decisionFirst
        let added = layout.placeHeaderBlocks()
        #expect(added == [0, 1])
        #expect(kinds(layout, column: 0) == [.titleAndStatus, .description, .threads, .files])
        #expect(kinds(layout, column: 1) == [.actions, .checks, .reviewers, .ownersTouched, .activity])
        // Once placed, again changes nothing.
        let before = layout
        let again = layout.placeHeaderBlocks()
        #expect(again.isEmpty)
        #expect(layout == before)
    }

    @Test func placingTheHeaderInOneColumnStacksIt() {
        var layout = tabbed
        layout.tabs[0].columns = [LayoutColumn(width: 1, blocks: [BlockPlacement(.description)])]
        let added = layout.placeHeaderBlocks()
        #expect(added == [0, 0])
        #expect(kinds(layout, column: 0) == [.titleAndStatus, .actions, .description])
    }

    @Test func theTrayLeavesOutAFixedHeader() {
        #expect(decisionFirst.kindsNotPlaced == [.commits, .labelsAndMetadata])
        var layout = decisionFirst
        layout.placeHeaderBlocks()
        layout.removeBlock(at: layout.location(of: .actions)!)
        #expect(layout.kindsNotPlaced == [.commits, .labelsAndMetadata, .actions])
    }

    @Test func draggingHalfAFixedHeaderPlacesBoth() {
        var editor = LayoutEditor(editing: decisionFirst)
        // Between Description and Threads, as read before the header was placed.
        editor.drop(.fixedHeader(.actions), on: .slot(BlockSlot(tab: 0, column: 0, index: 1)))
        #expect(kinds(editor.draft, column: 0) == [.titleAndStatus, .description, .actions, .threads, .files])
        #expect(kinds(editor.draft, column: 1) == [.checks, .reviewers, .ownersTouched, .activity])
        #expect(editor.hasUnsavedChanges)
    }

    @Test func removingHalfAFixedHeaderKeepsTheOther() {
        var editor = LayoutEditor(editing: decisionFirst)
        editor.remove(.fixedHeader(.actions))
        #expect(kinds(editor.draft, column: 0).first == .titleAndStatus)
        #expect(!editor.draft.contains(.actions))
        #expect(editor.trayKinds.contains(.actions))
    }

    @Test func makingHalfAFixedHeaderSmallPlacesBoth() {
        var editor = LayoutEditor(editing: decisionFirst)
        editor.setSize(.large, of: .fixedHeader(.titleAndStatus))
        #expect(editor.draft == decisionFirst, "large is how it is drawn already")
        editor.setSize(.small, of: .fixedHeader(.titleAndStatus))
        #expect(editor.draft.placement(at: BlockLocation(tab: 0, column: 0, index: 0)) == BlockPlacement(.titleAndStatus, .small))
        #expect(editor.draft.contains(.actions))
    }

    // MARK: Blocks

    @Test func moveWithinAColumn() {
        var layout = decisionFirst
        // Files, last, to the top.
        layout.moveBlock(from: BlockLocation(tab: 0, column: 0, index: 2), to: BlockSlot(tab: 0, column: 0, index: 0))
        #expect(kinds(layout, column: 0) == [.files, .description, .threads])
        // Description down past Threads: the slot after Threads, read before the move.
        layout.moveBlock(from: BlockLocation(tab: 0, column: 0, index: 1), to: BlockSlot(tab: 0, column: 0, index: 3))
        #expect(kinds(layout, column: 0) == [.files, .threads, .description])
    }

    @Test func aSlotNextToTheBlockChangesNothing() {
        var editor = LayoutEditor(editing: decisionFirst)
        let before = editor.drop(.block(BlockLocation(tab: 0, column: 0, index: 1)), on: .slot(BlockSlot(tab: 0, column: 0, index: 1)))
        let after = editor.drop(.block(BlockLocation(tab: 0, column: 0, index: 1)), on: .slot(BlockSlot(tab: 0, column: 0, index: 2)))
        #expect(!before && !after)
        #expect(!editor.hasUnsavedChanges)
    }

    @Test func moveToAnotherColumn() {
        var layout = decisionFirst
        layout.moveBlock(from: BlockLocation(tab: 0, column: 1, index: 0), to: BlockSlot(tab: 0, column: 0, index: 1))
        #expect(kinds(layout, column: 0) == [.description, .checks, .threads, .files])
        #expect(kinds(layout, column: 1) == [.reviewers, .ownersTouched, .activity])
    }

    @Test func moveOntoATabGoesToTheEndOfItsFirstColumn() {
        var layout = tabbed
        let files = layout.location(of: .files)!
        layout.moveBlock(from: files, toTab: 0)
        #expect(layout.tabs[0].columns[0].blocks.last?.kind == .files)
        #expect(!layout.tabs[1].placements.contains { $0.kind == .files })
        // A tab with no columns gets one.
        layout.tabs[3].columns = []
        layout.moveBlock(from: layout.location(of: .files)!, toTab: 3)
        #expect(layout.tabs[3].columns.count == 1)
        #expect(kinds(layout, tab: 3, column: 0) == [.files])
    }

    @Test func aMoveOntoItsOwnTabOrABadPlaceChangesNothing() {
        var layout = tabbed
        let before = layout
        layout.moveBlock(from: BlockLocation(tab: 0, column: 0, index: 0), toTab: 0)
        layout.moveBlock(from: BlockLocation(tab: 0, column: 0, index: 0), to: BlockSlot(tab: 9, column: 0, index: 0))
        layout.moveBlock(from: BlockLocation(tab: 0, column: 0, index: 40), to: BlockSlot(tab: 0, column: 0, index: 0))
        #expect(layout == before)
    }

    @Test func removeSendsABlockToTheTrayAndAddingBringsItBack() {
        var editor = LayoutEditor(editing: decisionFirst)
        editor.remove(.placed(BlockLocation(tab: 0, column: 1, index: 0)))
        #expect(editor.trayKinds == [.checks, .commits, .labelsAndMetadata])
        editor.drop(.tray(.checks), on: .slot(BlockSlot(tab: 0, column: 0, index: 0)))
        #expect(kinds(editor.draft, column: 0) == [.checks, .description, .threads, .files])
        // Dropping a block on the tray takes it off the page.
        editor.drop(.block(BlockLocation(tab: 0, column: 0, index: 0)), on: .tray)
        #expect(!editor.draft.contains(.checks))
        // The tray's + adds to the end of the tab's first column.
        editor.drop(.tray(.commits), on: .tab(0))
        #expect(kinds(editor.draft, column: 0).last == .commits)
    }

    @Test func aKindIsNeverPlacedTwice() {
        var layout = decisionFirst
        layout.insertBlock(BlockPlacement(.checks, .small), at: BlockSlot(tab: 0, column: 0, index: 0))
        #expect(layout.placements.filter { $0.kind == .checks }.count == 1)
        #expect(kinds(layout, column: 0).first == .checks)
    }

    @Test func sizeToggles() {
        var editor = LayoutEditor(editing: decisionFirst)
        let location = BlockLocation(tab: 0, column: 1, index: 2)
        editor.setSize(.small, of: .placed(location))
        #expect(editor.size(of: .placed(location)) == .small)
        #expect(editor.draft.placement(at: location) == BlockPlacement(.ownersTouched, .small))
    }

    // MARK: Tabs

    @Test func addRenameMoveAndRemoveTabs() {
        var layout = decisionFirst
        let added = layout.addTab()
        #expect(added == 1)
        #expect(layout.tabs[1].name == "Tab 2")
        #expect(layout.tabs[1].columns == [LayoutColumn(width: 1, blocks: [])])
        layout.renameTab(1, to: "  Files  ")
        #expect(layout.tabs[1].name == "Files")
        layout.renameTab(1, to: "   ")
        #expect(layout.tabs[1].name == "Files", "a tab needs a name")
        layout.moveTab(from: 1, to: 0)
        #expect(layout.tabs.map(\.name) == ["Files", "Pull request"])
        layout.removeTab(0)
        #expect(layout.tabs.map(\.name) == ["Pull request"])
        layout.removeTab(0)
        #expect(layout.tabs.count == 1, "the last tab stays")
        // Names are not repeated.
        layout.tabs[0].name = "Tab 2"
        layout.addTab()
        #expect(layout.tabs[1].name == "Tab 3")
    }

    @Test func draggingATabOntoAnotherTakesItsPlace() {
        var editor = LayoutEditor(editing: tabbed)
        editor.drop(.tab(3), on: .tab(1))
        #expect(editor.draft.tabs.map(\.name) == ["Overview", "Threads", "Files", "Checks"])
        // A tab dropped in a column does nothing.
        let changed = editor.drop(.tab(0), on: .slot(BlockSlot(tab: 0, column: 0, index: 0)))
        #expect(!changed)
    }

    @Test func removingATabSendsItsBlocksToTheTray() {
        var editor = LayoutEditor(editing: tabbed)
        editor.draft.removeTab(2)
        #expect(editor.trayKinds.contains(.checks))
    }

    // MARK: Columns

    @Test func columnWidthsFollowTheEdge() {
        var layout = decisionFirst
        layout.resizeColumns(inTab: 0, edge: 0, leadingShare: 0.5)
        #expect(layout.tabs[0].columns.map(\.width) == [1.43, 1.42])
        layout.resizeColumns(inTab: 0, edge: 0, leadingShare: 0.01)
        let widths = layout.tabs[0].columns.map(\.width)
        #expect(abs(widths[0] / (widths[0] + widths[1]) - PageLayout.minimumColumnShare) < 0.01)
        layout.resizeColumns(inTab: 0, edge: 1, leadingShare: 0.5)
        #expect(layout.tabs[0].columns.map(\.width) == widths, "no edge after the last column")
        layout.resizeColumns(inTab: 0, edge: 0, leadingShare: .nan)
        #expect(layout.tabs[0].columns.map(\.width) == widths)
    }

    @Test func addAndRemoveColumns() {
        var layout = decisionFirst
        layout.addColumn(toTab: 0)
        #expect(layout.tabs[0].columns.map(\.width) == [1.85, 1, 1])
        layout.removeColumn(2, inTab: 0)
        layout.removeColumn(1, inTab: 0)
        #expect(layout.tabs[0].columns.count == 1)
        layout.removeColumn(0, inTab: 0)
        #expect(layout.tabs[0].columns.count == 1, "a tab keeps one column")
    }

    @Test func everyEditStillValidates() throws {
        var editor = LayoutEditor(editing: tabbed)
        editor.drop(.fixedHeader(.titleAndStatus), on: .tab(2))
        editor.draft.addTab()
        editor.draft.addColumn(toTab: 4)
        editor.drop(.tray(.labelsAndMetadata), on: .slot(BlockSlot(tab: 4, column: 1, index: 0)))
        editor.draft.resizeColumns(inTab: 4, edge: 0, leadingShare: 0.3)
        let data = try editor.draft.encoded()
        #expect(try PageLayout.decode(data, fileName: "tabbed.json") == editor.draft)
    }

    // MARK: The edit and saving

    @Test func anEditKnowsWhenItHasChanges() {
        var editor = LayoutEditor(editing: decisionFirst)
        #expect(!editor.hasUnsavedChanges)
        editor.draft.name = "Decision first, mine"
        #expect(editor.hasUnsavedChanges)
        editor.draft.name = "Decision first"
        #expect(!editor.hasUnsavedChanges)
        editor.draft.name = "  "
        #expect(!editor.canSave)
    }

    @Test func aNewLayoutIsACopyWithANewNameAndID() {
        let editor = LayoutEditor(newFrom: decisionFirst, takenIDs: ["decision-first", "decision-first-copy", "tabbed"],
                                  takenNames: ["Decision first", "Tabbed", "decision first copy"])
        #expect(editor.isNew)
        #expect(editor.hasUnsavedChanges, "nothing is written until Save")
        #expect(editor.draft.name == "Decision first copy 2")
        #expect(editor.draft.tabs == decisionFirst.tabs)
        var renamed = editor
        renamed.draft.name = " Review first "
        let saved = renamed.layoutToSave(takenIDs: ["decision-first", "tabbed"])
        #expect(saved.id == "review-first")
        #expect(saved.name == "Review first")
        #expect(renamed.versionSummary(saving: saved) == "Made the layout Review first on a pull request's page")
    }

    @Test func anExistingLayoutKeepsItsIDWhenRenamed() {
        var editor = LayoutEditor(editing: tabbed)
        editor.draft.name = "Review"
        let saved = editor.layoutToSave(takenIDs: ["tabbed"])
        #expect(saved.id == "tabbed")
        #expect(editor.versionSummary(saving: saved) == "Renamed the layout Tabbed to Review on a pull request's page")
        editor.draft.removeTab(3)
        #expect(editor.versionSummary(saving: editor.layoutToSave(takenIDs: [])) == "Renamed the layout Tabbed to Review and changed it on a pull request's page")
    }

    @Test func layoutIDsFromNames() {
        #expect(PageLayout.id(forName: "Review first", taken: []) == "review-first")
        #expect(PageLayout.id(forName: "Révision · très vite!", taken: []) == "revision-tres-vite")
        #expect(PageLayout.id(forName: "***", taken: []) == "layout")
        #expect(PageLayout.id(forName: "Tabbed", taken: ["tabbed", "tabbed-2"]) == "tabbed-3")
        #expect(PageLayout.isValidID(PageLayout.id(forName: String(repeating: "Long name ", count: 20), taken: [])))
    }

    @Test func aChangeOnDiskIsNotedAndTheEditKept() {
        var editor = LayoutEditor(editing: decisionFirst)
        editor.draft.removeTab(0)
        editor.draft.moveBlock(from: BlockLocation(tab: 0, column: 0, index: 0), to: BlockSlot(tab: 0, column: 1, index: 0))
        let draft = editor.draft
        var changed = decisionFirst
        changed.name = "Changed by an agent"
        editor.observe(onDisk: changed)
        #expect(editor.diskState == .changed)
        #expect(editor.draft == draft)
        editor.observe(onDisk: decisionFirst)
        #expect(editor.diskState == .unchanged)
        editor.observe(onDisk: nil)
        #expect(editor.diskState == .deleted)
        #expect(editor.draft == draft)
        // A new layout has no file to watch.
        var new = LayoutEditor(newFrom: decisionFirst, takenIDs: [], takenNames: [])
        new.observe(onDisk: nil)
        #expect(new.diskState == .unchanged)
    }

    @Test func saveIsOneVersionAndTheFileIsUntouchedUntilThen() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        let before = try config.read("layouts/decision-first.json")
        let versionsBefore = try config.versions().count

        var editor = LayoutEditor(editing: config.store.snapshot.entry(id: "decision-first")!.layout)
        editor.drop(.block(BlockLocation(tab: 0, column: 0, index: 2)), on: .slot(BlockSlot(tab: 0, column: 0, index: 0)))
        editor.drop(.fixedHeader(.actions), on: .tab(0))
        editor.setSize(.small, of: .placed(BlockLocation(tab: 0, column: 1, index: 0)))
        editor.draft.addTab()
        #expect(try config.read("layouts/decision-first.json") == before)

        let layout = editor.layoutToSave(takenIDs: config.store.takenLayoutIDs)
        try config.store.saveLayout(layout, summary: editor.versionSummary(saving: layout), author: .mainWindow)
        let versions = try config.versions()
        #expect(versions.count == versionsBefore + 1)
        #expect(versions.first?.author == ChangeAuthor.mainWindow.rawValue)
        #expect(versions.first?.summary == "Changed the layout Decision first on a pull request's page")
        #expect(try PageLayout.decode(Data(config.read("layouts/decision-first.json").utf8), fileName: "decision-first.json") == layout)
        #expect(config.store.snapshot.problems.isEmpty)
    }

    @Test func savingANewLayoutAddsAFile() throws {
        let config = TemporaryConfiguration()
        try config.store.prepare(author: .app)
        var editor = LayoutEditor(newFrom: decisionFirst, takenIDs: config.store.takenLayoutIDs,
                                  takenNames: config.store.snapshot.layouts.map(\.layout.name))
        editor.draft.name = "Review"
        let layout = editor.layoutToSave(takenIDs: config.store.takenLayoutIDs)
        try config.store.addLayout(layout, summary: editor.versionSummary(saving: layout), author: .mainWindow)
        #expect(config.exists("layouts/review.json"))
        #expect(config.store.snapshot.entry(id: "review")?.layout == layout)
        #expect(try config.versions().first?.author == ChangeAuthor.mainWindow.rawValue)
        // A second with the same id is refused.
        #expect(throws: ConfigurationError.self) { try config.store.addLayout(layout, author: .mainWindow) }
        #expect(config.store.takenLayoutIDs.contains("review"))
    }
}
