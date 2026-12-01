import Foundation
import Testing
@testable import PRInspectorCore

@Suite struct PullRequestWindowFoldsTests {
    @Test func filesAndFoldersFoldAndUnfold() {
        var folds = PullRequestWindowFolds()
        #expect(!folds.isFolded(file: "api/server.ts"))
        folds.toggle(file: "api/server.ts")
        folds.toggle(folder: "api/routes/")
        #expect(folds.isFolded(file: "api/server.ts"))
        #expect(folds.isFolded(folder: "api/routes/"))
        folds.toggle(file: "api/server.ts")
        #expect(!folds.isFolded(file: "api/server.ts"))
    }

    @Test func theTopLevelHasNoBarSoItNeverFolds() {
        var folds = PullRequestWindowFolds()
        folds.toggle(folder: "")
        #expect(folds.folders.isEmpty)
        #expect(!PullRequestWindowFolds(folders: [""]).isFolded(folder: ""))
    }

    @Test func revealingAFileUnfoldsItAndItsFolder() {
        var folds = PullRequestWindowFolds(files: ["api/routes/account.ts", "api/server.ts"], folders: ["api/routes/", "docs/"])
        folds.reveal(file: "api/routes/account.ts")
        #expect(folds.files == ["api/server.ts"])
        #expect(folds.folders == ["docs/"])
    }

    @Test func whatAFoldSaysItHides() {
        #expect(PullRequestWindowFolds.foldedLines(1) == "1 line folded")
        #expect(PullRequestWindowFolds.foldedLines(24) == "24 lines folded")
    }

    /// A folder's bar tells what is folded from what the kind filter hides.
    @Test func aFolderBarSaysWhatIsFoldedApartFromWhatTheFilterHides() {
        #expect(PullRequestWindowFolds.folderFiles(shown: 1, hidden: 0, folded: false) == "1 file")
        #expect(PullRequestWindowFolds.folderFiles(shown: 3, hidden: 2, folded: false) == "3 files, 2 hidden")
        #expect(PullRequestWindowFolds.folderFiles(shown: 3, hidden: 0, folded: true) == "3 files folded")
        #expect(PullRequestWindowFolds.folderFiles(shown: 3, hidden: 2, folded: true) == "3 files folded, 2 hidden")
    }

    @Test func aFoldedFileCountsItsLinesWithoutHunkHeaders() {
        let file = DiffDocumentTests.file([
            PatchWriter.Hunk(oldStart: 1, lines: [" a", "-b", "+c"]),
            PatchWriter.Hunk(oldStart: 20, lines: [" d", "+e"]),
        ])
        let document = DiffDocument(file: file)
        #expect(document.rows.count == 7)
        #expect(document.lineCount == 5)
    }
}
