import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The Files tab as the diff's navigation, behind the `paneStackWindow` experiment: which tabs
/// draw their Files block as the file list, and the layout pages open with in that mode.
@Suite struct FileListNavigationTests {
    let library = LayoutLibrary.builtIn()

    func layout(_ id: String) throws -> PageLayout {
        try #require(library.layouts.first { $0.id == id })
    }

    @Test func tabbedFilesTabIsTheFileListWithCommitsBeside() throws {
        let tabbed = try layout("tabbed")
        let files = try #require(tabbed.tabs.first { $0.name == "Files" })
        let split = try #require(files.fileListSplit)
        #expect(split.rest.placements.map(\.kind) == [.commits])
        #expect(split.hasBlocksBeside)
        // The other tabs do not start with Files.
        #expect(tabbed.tabs.filter { $0.fileListSplit != nil }.map(\.name) == ["Files"])
    }

    @Test func decisionFirstKeepsTheDiffsOwnTree() throws {
        let decisionFirst = try layout("decision-first")
        #expect(decisionFirst.tabs.allSatisfy { $0.fileListSplit == nil }, "Files is third in its column")
    }

    @Test func theRuleNeedsALargeFilesBlockFirstInTheFirstColumn() {
        let small = LayoutTab(name: "T", columns: [LayoutColumn(width: 1, blocks: [BlockPlacement(.files, .small)])])
        #expect(small.fileListSplit == nil)
        let second = LayoutTab(name: "T", columns: [LayoutColumn(width: 1, blocks: [BlockPlacement(.commits), BlockPlacement(.files)])])
        #expect(second.fileListSplit == nil)
        let otherColumn = LayoutTab(name: "T", columns: [
            LayoutColumn(width: 1, blocks: [BlockPlacement(.checks)]), LayoutColumn(width: 1, blocks: [BlockPlacement(.files)]),
        ])
        #expect(otherColumn.fileListSplit == nil)
        #expect(LayoutTab(name: "Empty", columns: []).fileListSplit == nil)
    }

    @Test func aColumnLeftEmptyIsDroppedSoTheRestShareTheWidth() throws {
        let tab = LayoutTab(name: "T", columns: [
            LayoutColumn(width: 1, blocks: [BlockPlacement(.files)]),
            LayoutColumn(width: 2, blocks: [BlockPlacement(.checks), BlockPlacement(.threads)]),
        ])
        let split = try #require(tab.fileListSplit)
        #expect(split.rest.columns.count == 1)
        #expect(split.rest.columns[0].width == 2)
        #expect(split.rest.placements.map(\.kind) == [.checks, .threads])

        let alone = LayoutTab(name: "T", columns: [LayoutColumn(width: 1, blocks: [BlockPlacement(.files)])])
        let nothingBeside = try #require(alone.fileListSplit)
        #expect(!nothingBeside.hasBlocksBeside)
        #expect(nothingBeside.rest.columns.count == 1, "the only column stays, empty")
    }

    func snapshot(defaultLayout: String = LayoutLibrary.fallbackID,
                  layouts: [String] = ["decision-first", "tabbed"]) -> ConfigurationSnapshot {
        let settings = ConfigurationSettings(defaultLayout: defaultLayout)
        let entries = library.layouts.filter { layouts.contains($0.id) }.map {
            LayoutEntry(layout: $0, file: ConfigurationStore.layoutFile(id: $0.id), isWritten: true)
        }
        return ConfigurationSnapshot(settings: settings, layouts: entries)
    }

    /// With the `paneStackWindow` switch gone, pages open with the default layout as it is.
    @Test func pagesOpenWithTheDefaultLayout() {
        #expect(snapshot().pageDefaultLayout.id == "decision-first")
        #expect(snapshot(defaultLayout: "tabbed").pageDefaultLayout.id == "tabbed")
        // A default with no layout falls back as `defaultLayout` does.
        #expect(snapshot(defaultLayout: "review").pageDefaultLayout.id == "decision-first")
    }
}
