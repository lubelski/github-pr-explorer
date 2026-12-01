import Foundation
import Testing
@testable import PRInspectorCore

/// The Changes toolbar's filter by kind of file: which files it lets through, folder by folder,
/// and what it says it hides.
@Suite struct PullRequestKindFilterTests {
    func file(_ path: String, _ additions: Int = 1, _ deletions: Int = 0) -> ChangedFile {
        ChangedFile(path: path, changeKind: .modified, additions: additions, deletions: deletions, patch: nil)
    }

    var files: [ChangedFile] {
        [file("README.md", 3, 1), file("a/x.ts", 10, 2), file("a/x.test.ts", 4, 0), file("a/y.ts", 1, 1), file("b/notes.md", 2, 2)]
    }

    func kind(_ id: String) -> FileKind { FileKinds.standard.kind(id: id)! }

    @Test func everythingShowsEveryFileAndSaysNothing() {
        let filter = PullRequestKindFilter.everything
        let folders = PullRequestFileFolder.group(files)
        #expect(folders.flatMap { $0.files(shownBy: filter) }.count == files.count)
        #expect(filter.hiddenSummary(PullRequestKindTotal.totals(files)) == nil)
        #expect(!filter.hidesAny)
    }

    @Test func togglingAKindHidesItsFilesInEveryFolderAndBringsThemBack() {
        let filter = PullRequestKindFilter.everything.toggling(kind("tests"))
        #expect(!filter.shows(kind("tests")))
        #expect(filter.shows(kind("code")))
        let folders = PullRequestFileFolder.group(files)
        let a = folders.first { $0.path == "a/" }!
        #expect(a.files(shownBy: filter).map(\.path) == ["a/x.ts", "a/y.ts"])
        #expect(a.hiddenCount(by: filter) == 1)
        #expect(filter.toggling(kind("tests")) == .everything)
    }

    @Test func showingOnlyOneKindHidesTheOthersPresent() {
        let totals = PullRequestKindTotal.totals(files)
        let filter = PullRequestKindFilter.everything.showingOnly(kind("code"), of: totals)
        #expect(filter.hidden == ["tests", "docs"])
        let shown = PullRequestFileFolder.group(files).flatMap { $0.files(shownBy: filter) }
        #expect(shown.map(\.path) == ["a/x.ts", "a/y.ts"])
        // Showing one kind again, as choosing a hidden file in the list of files does, keeps the rest hidden.
        #expect(filter.showing(kind("docs")).hidden == ["tests"])
    }

    @Test func whatItHidesSaysSoWithHowMuch() throws {
        let totals = PullRequestKindTotal.totals(files)
        let one = try #require(PullRequestKindFilter(hiding: ["tests"]).hiddenSummary(totals))
        #expect(one.files == 1)
        #expect(one.additions == 4)
        #expect(one.text == "Tests hidden: 1 file")

        let two = try #require(PullRequestKindFilter(hiding: ["tests", "docs"]).hiddenSummary(totals))
        #expect(two.kinds.map(\.id) == ["tests", "docs"])
        #expect(two.files == 3)
        #expect(two.deletions == 3)
        #expect(two.text == "Tests and Docs hidden: 3 files")

        let all = try #require(PullRequestKindFilter(hiding: ["tests", "docs", "code"]).hiddenSummary(totals))
        #expect(all.text == "Every kind of file hidden: 5 files")
    }

    @Test func aHiddenKindThePullRequestDoesNotHaveSaysNothing() {
        let totals = PullRequestKindTotal.totals(files)
        #expect(PullRequestKindFilter(hiding: ["other"]).hiddenSummary(totals) == nil)
    }

    @Test func namesAreListedAsASentenceDoes() {
        #expect(PullRequestKindFilter.list(["Tests"]) == "Tests")
        #expect(PullRequestKindFilter.list(["Tests", "Docs"]) == "Tests and Docs")
        #expect(PullRequestKindFilter.list(["Tests", "Docs", "Other"]) == "Tests, Docs and Other")
    }
}
