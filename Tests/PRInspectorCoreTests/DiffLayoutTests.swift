import Foundation
import Testing
@testable import PRInspectorCore

/// The diff's basic helpers (Figma rows F.14, F.16, F.17 and F.18): changed words inside one
/// line, whitespace hidden, and the rail's runs.
@Suite struct DiffLayoutTests {
    static func file(_ hunks: [PatchWriter.Hunk], path: String = "a.ts") -> ChangedFile {
        DiffDocumentTests.file(hunks, path: path)
    }

    static func layout(_ lines: [String], hidesWhitespace: Bool = false, marksChangedWords: Bool = true) throws -> DiffLayout {
        let document = DiffDocument(file: file([PatchWriter.Hunk(oldStart: 1, lines: lines)]))
        return try #require(document.layout(DiffLayout.Options(hidesWhitespace: hidesWhitespace, marksChangedWords: marksChangedWords)))
    }

    static func describe(_ runs: [WordDiff.Run]?) -> String {
        (runs ?? []).map { run in
            switch run.kind {
            case .same: run.text
            case .removed: "[-\(run.text)-]"
            case .added: "{+\(run.text)+}"
            }
        }.joined()
    }

    // MARK: Words

    @Test func aRenamedWordIsOneChange() throws {
        let diff = try #require(WordDiff.compare("import { oldName } from \"./deps\";", "import { newName } from \"./deps\";"))
        #expect(Self.describe(diff.runs) == "import { [-oldName-]{+newName+} } from \"./deps\";")
        #expect(diff.changeCount == 1)
        #expect(diff.readsAsOneLine)
        #expect(Self.describe(diff.oldRuns) == "import { [-oldName-] } from \"./deps\";")
        #expect(Self.describe(diff.newRuns) == "import { {+newName+} } from \"./deps\";")
    }

    /// An added `)` beside a kept one is moved left, so the change reads as one run.
    @Test func anAddedCallReadsAsOneRun() throws {
        let diff = try #require(WordDiff.compare("const set = new Set(deps);", "const set = new Set(depsFor(arch));"))
        #expect(Self.describe(diff.runs) == "const set = new Set([-deps-]{+depsFor(arch)+});")
        #expect(diff.changeCount == 1)
        #expect(diff.readsAsOneLine)
    }

    /// A lone insertion stays at the word boundary the comparison found, when moving it would
    /// meet no other change.
    @Test func aLoneInsertionStaysAtItsWordBoundary() throws {
        let diff = try #require(WordDiff.compare("  items: 500,", "  items: plan.large ? 5000 : 500,"))
        #expect(Self.describe(diff.runs) == "  items: {+plan.large ? 5000 : +}500,")
    }

    @Test func anAddedArgumentIsOneInsertion() throws {
        let diff = try #require(WordDiff.compare("export function build(files: string[]): string[] {",
                                                 "export function build(files: string[], arch: Arch): string[] {"))
        #expect(Self.describe(diff.runs) == "export function build(files: string[]{+, arch: Arch+}): string[] {")
        #expect(diff.readsAsOneLine)
    }

    @Test func linesThatDifferOnlyInSpacesAreNotOneChangedLine() throws {
        let diff = try #require(WordDiff.compare("  return [", "    return ["))
        #expect(!diff.changesMoreThanWhitespace)
        #expect(!diff.readsAsOneLine)
    }

    /// Where little is kept, marks are noise, and the old line shows above the new.
    @Test func aLineWithMostOfItChangedFallsBack() throws {
        let rewritten = try #require(WordDiff.compare("export const routes = [", "export function buildRoutes(handlers: Handlers) {"))
        #expect(rewritten.changedShare > WordDiff.mostChangedShareOnOneLine)
        #expect(!rewritten.readsAsOneLine)
        let scattered = try #require(WordDiff.compare("move(a, b, c, d, e, f, g)", "move(v, b, w, d, x, f, y)"))
        #expect(scattered.changeCount > WordDiff.mostChangesOnOneLine)
        #expect(!scattered.readsAsOneLine)
    }

    @Test func tokensJoinToTheLine() {
        let line = "  let x_1 = f(a, \"b c\");  // done"
        #expect(WordDiff.tokens(line).joined() == line)
        #expect(WordDiff.tokens("a.b").count == 3)
    }

    // MARK: Changed words inside one line

    @Test func aPairThatReadsAsOneLineIsOneChangedLine() throws {
        let layout = try Self.layout([" keep", "-let total = sum(items);", "+let total = sum(lineItems);", " tail"])
        #expect(layout.lines.map(\.kind) == [.hunkHeader, .unchanged, .changed, .unchanged])
        let changed = layout.lines[2]
        #expect(changed.oldLineNumber == 2 && changed.newLineNumber == 2)
        #expect(Self.describe(changed.words) == "let total = sum([-items-]{+lineItems+});")
        #expect(changed.rail == .changed && changed.startsRail && changed.endsRail)
        // Side by side, each side has its own words.
        let row = layout.sideBySideRows[2]
        #expect(Self.describe(row.left?.words) == "let total = sum([-items-]);")
        #expect(Self.describe(row.right?.words) == "let total = sum({+lineItems+});")
        #expect(row.left?.kind == .changed && row.right?.kind == .changed)
    }

    /// Lines are paired by how alike they are, not by their place: a line removed whole before
    /// a changed one stays removed.
    @Test func pairsFollowLikenessNotPosition() throws {
        let layout = try Self.layout([
            "-import { legacy } from \"./legacy\";",
            "-const limit = readLimit(config);",
            "+const limit = readLimit(settings);",
            "+audit(limit);",
        ])
        #expect(layout.lines.dropFirst().map(\.kind) == [.removed, .changed, .added])
        #expect(layout.lines[2].text == "const limit = readLimit(settings);")
        // The rail runs unbroken down the three, rounded only at its ends.
        #expect(layout.lines.dropFirst().map(\.startsRail) == [true, false, false])
        #expect(layout.lines.dropFirst().map(\.endsRail) == [false, false, true])
        #expect(layout.sideBySideRows.dropFirst().map { "\($0.left?.kind == nil ? "_" : "\($0.left!.kind)")|\($0.right?.kind == nil ? "_" : "\($0.right!.kind)")" }
                == ["removed|_", "changed|changed", "_|added"])
    }

    @Test func withChangedWordsOffTheOldLineShowsAboveTheNew() throws {
        let layout = try Self.layout(["-let total = sum(items);", "+let total = sum(lineItems);"], marksChangedWords: false)
        #expect(layout.lines.dropFirst().map(\.kind) == [.removed, .added])
        #expect(layout.lines.allSatisfy { $0.words == nil })
    }

    /// A block removed whole and a block added whole are not paired, even where lines match
    /// once the indentation is set aside: with whitespace shown, there is nothing to mark.
    @Test func reindentedLinesStayWholeBlocksWhileWhitespaceShows() throws {
        let file = try #require(MockWorld.hardCases.index.pullRequest(MockHardCase.listWrappedInFunction.reference)?
            .files.first { $0.path == "api/routes/index.ts" })
        let layout = try #require(DiffDocument(file: file).layout(.init()))
        #expect(!layout.lines.contains { $0.kind == .changed || $0.kind == .whitespaceOnly })
        #expect(layout.changedLinesShown == 24)
        #expect(layout.linesFoldedAsWhitespace == 0)
    }

    /// A block moved in by indentation with one line changed inside it stays two whole blocks
    /// while whitespace shows, rather than being cut in pieces around the one pair. Hiding
    /// whitespace folds the rest and leaves that line changed.
    @Test func anIndentedBlockWithOneChangeStaysWholeUntilWhitespaceIsHidden() throws {
        let lines = ["-export const limits = {", "-  items: 500,", "-  notes: 2000,", "-};",
                     "+export function limitsFor(plan: Plan) {", "+  return {", "+    items: plan.large ? 5000 : 500,",
                     "+    notes: 2000,", "+  };", "+}"]
        let shown = try Self.layout(lines)
        #expect(shown.lines.dropFirst().map(\.kind) == Array(repeating: .removed, count: 4) + Array(repeating: .added, count: 6))
        let hidden = try Self.layout(lines, hidesWhitespace: true)
        #expect(hidden.lines.filter { $0.kind == .changed }.map(\.text) == ["    items: plan.large ? 5000 : 500,"])
        #expect(hidden.lines.filter { $0.kind == .whitespaceOnly }.map(\.text) == ["    notes: 2000,", "  };"])
        // The changed indent is not one of the changes counted.
        let words = try #require(WordDiff.compare("  items: 500,", "    items: plan.large ? 5000 : 500,"))
        #expect(words.changeCount == 1)
    }

    // MARK: Whitespace hidden

    /// The hard set's list wrapped in a function: 24 changed lines, and 4 once whitespace is
    /// set aside.
    @Test func hidingWhitespaceFoldsTheWrappedList() throws {
        let file = try #require(MockWorld.hardCases.index.pullRequest(MockHardCase.listWrappedInFunction.reference)?
            .files.first { $0.path == "api/routes/index.ts" })
        let document = DiffDocument(file: file)
        let layout = try #require(document.layout(.init(hidesWhitespace: true)))
        #expect(layout.changedLinesInPatch == 24)
        #expect(layout.changedLinesShown == 4)
        #expect(layout.linesFoldedAsWhitespace == 20)
        let folded = layout.lines.filter { $0.kind == .whitespaceOnly }
        #expect(folded.count == 10)
        // A folded line reads as the new line, with both its numbers.
        #expect(folded.allSatisfy { $0.oldLineNumber != nil && $0.newLineNumber != nil })
        #expect(folded.first?.text.hasPrefix("    {") == true)
        let changed = layout.lines.filter { $0.rail != nil }.map(\.text)
        #expect(changed == ["export const routes = [", "export function buildRoutes(handlers: Handlers) {", "  return [", "}"])
        // Side by side, the folded lines keep their own text on each side.
        let row = try #require(layout.sideBySideRows.first { $0.left?.kind == .whitespaceOnly })
        #expect(row.left?.text.hasPrefix("  {") == true && row.right?.text.hasPrefix("    {") == true)
    }

    @Test func hidingWhitespaceLeavesRealChangesAlone() throws {
        let layout = try Self.layout(["-if (ready) {", "-  start();", "+if (ready) {", "+    start(now);"], hidesWhitespace: true)
        #expect(layout.lines.dropFirst().map(\.kind) == [.whitespaceOnly, .changed])
        #expect(layout.changedLinesShown == 2)
        #expect(Self.describe(layout.lines[2].words) == "[-  -]{+    +}start({+now+});")
    }

    @Test func aLineThatOnlyGainedTrailingSpaceFolds() throws {
        let layout = try Self.layout(["-done();", "+done();  "], hidesWhitespace: true)
        #expect(layout.lines.dropFirst().map(\.kind) == [.whitespaceOnly])
        #expect(layout.changedLinesShown == 0)
    }

    // MARK: Patches GitHub cut short or left out

    @Test func aMissingPatchAndOneCutShortAreKnown() {
        let missing = DiffDocument(file: ChangedFile(path: "big.json", changeKind: .modified, additions: 4_000, deletions: 3_000, patch: nil))
        #expect(missing.patchIsMissing)
        #expect(!missing.patchIsCutShort)
        let empty = DiffDocument(file: ChangedFile(path: "empty.txt", changeKind: .added, additions: 0, deletions: 0, patch: nil))
        #expect(!empty.patchIsMissing)

        var short = Self.file([PatchWriter.Hunk(oldStart: 1, lines: ["-a", "+b"])])
        short.additions = 40
        let cut = DiffDocument(file: short)
        #expect(cut.patchIsCutShort)
        #expect(!DiffDocument(file: Self.file([PatchWriter.Hunk(oldStart: 1, lines: ["-a", "+b"])])).patchIsCutShort)
    }

    // MARK: Settings

    @Test func theDiffSettingsAreSettingsLikeAnyOther() throws {
        let config = TemporaryConfiguration()
        #expect(config.store.reload().settings.diff == .standard)
        #expect(DiffSettings.standard.showsLineNumbers == false)
        #expect(DiffSettings.standard.hidesWhitespace == false)
        #expect(DiffSettings.standard.codeSize == 11)
        try config.store.set(key: "diffHidesWhitespace", value: "true", author: .commandLine)
        try config.store.set(key: "diffCodeSize", value: "13", author: .commandLine)
        try config.store.set(key: "diffLineSpacing", value: "roomy", author: .commandLine)
        try config.store.set(key: "diffShowsLineNumbers", value: "on", author: .commandLine)
        let diff = config.store.reload().settings.diff
        #expect(diff == DiffSettings(hidesWhitespace: true, showsLineNumbers: true, codeSize: 13, lineSpacing: .roomy))
        #expect(diff.lineHeight == 26)
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "diffCodeSize", value: "40", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try config.store.set(key: "diffLineSpacing", value: "airy", author: .commandLine) }
    }

    @Test func aCodeSizeOutOfRangeRefusesTheFile() {
        let text = #"{"formatVersion": 1, "diffCodeSize": 4}"#
        #expect(throws: ConfigurationFileError.self) { try ConfigurationSettings.decode(Data(text.utf8)) }
        let spacing = #"{"formatVersion": 1, "diffLineSpacing": "airy"}"#
        #expect(throws: ConfigurationFileError.self) { try ConfigurationSettings.decode(Data(spacing.utf8)) }
    }

    @Test func standardSpacingAtElevenPointsIsTheDrawnLine() {
        #expect(DiffSettings.standard.lineHeight == 19)
    }
}
