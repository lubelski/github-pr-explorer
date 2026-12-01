import Foundation
import Testing
@testable import pr_inspector_ctl
@testable import PRInspectorCore

/// The kinds of file and the size breakdowns: path patterns, `file-kinds.json`, the settings that
/// choose a breakdown, the Size column's lines, and the commands and tools that change them.
@Suite struct FileKindsTests {
    let config = TemporaryConfiguration()

    func file(_ path: String, _ additions: Int = 1, _ deletions: Int = 0) -> ChangedFile {
        ChangedFile(path: path, changeKind: .modified, additions: additions, deletions: deletions, patch: nil)
    }

    func run(_ arguments: [String]) -> ControlCommandResult {
        ControlCommand.run(arguments + ["--config", config.folder.path])
    }

    // MARK: Path patterns

    @Test(arguments: [
        // A pattern with no slash is the name, in any folder.
        ("*.md", "README.md", true), ("*.md", "docs/guide/setup.md", true), ("*.md", "docs/guide/setup.mdx", false),
        // With a slash, the whole path from the top.
        ("docs/*.md", "docs/a.md", true), ("docs/*.md", "docs/guide/a.md", false), ("docs/*.md", "x/docs/a.md", false),
        ("/Makefile", "Makefile", true), ("/Makefile", "src/Makefile", false),
        // ** is any number of folders; at the end, everything inside.
        ("**/tests/**", "tests/a.ts", true), ("**/tests/**", "a/b/tests/c/d.ts", true), ("**/tests/**", "tests", false),
        ("**/tests/**", "a/tests", false), ("docs/**", "docs/a/b.md", true), ("docs/**", "docs", false), ("docs/", "docs/a.md", true),
        ("src/**/*.ts", "src/a.ts", true), ("src/**/*.ts", "src/a/b/c.ts", true), ("src/**/*.ts", "lib/src/a.ts", false),
        // ? is one character, never a slash. * never crosses a folder.
        ("?.go", "a.go", true), ("?.go", "ab.go", false), ("a/*.go", "a/b/c.go", false),
        // Braces, nested.
        ("*.{md,mdx}", "a.mdx", true), ("*.{md,mdx}", "a.rst", false), ("*{.test,_spec}.{ts,rb}", "a_spec.rb", true),
        ("{a,b{c,d}}.txt", "bd.txt", true), ("{a,b{c,d}}.txt", "b.txt", false), ("x{,y}.go", "x.go", true),
        // Smart case: no capital matches any case; a capital makes case count.
        ("*.md", "README.MD", true), ("*Tests.swift", "FooTests.swift", true), ("*Tests.swift", "Contests.swift", false),
        ("*Tests.swift", "footests.swift", false), ("Docs/**", "docs/a.md", false), ("docs/**", "Docs/a.md", true),
        // A plain name, and every file.
        ("Makefile", "build/Makefile", true), ("**", "a/b/c", true), ("/**", "a", true),
    ])
    func patterns(_ pattern: String, _ path: String, _ matches: Bool) throws {
        #expect(try PathPattern(pattern).matches(path) == matches, "\(pattern) on \(path)")
    }

    @Test(arguments: ["", " ", "*.md ", "{a,b", "a}", "a//b", "/", "{" + Array(repeating: "a,b,c,d,e,f,g,h", count: 1).joined() + "}{a,b,c,d,e,f,g,h}{a,b,c,d,e,f,g,h}{a,b,c,d,e,f,g,h}{a,b,c,d,e,f,g,h}"])
    func patternsThatCannotBeRead(_ pattern: String) {
        #expect(throws: PathPatternError.self, "\(pattern)") { try PathPattern(pattern) }
    }

    // MARK: The file

    @Test func theShippedFileReadsBackAndIsValid() throws {
        let data = try FileKindsFile.defaults.encoded()
        #expect(try FileKindsFile.decode(data) == .defaults)
        #expect(FileKindsFile.defaults.problem() == nil)
        #expect(FileKindsFile.defaults.breakdowns.map(\.id) == [FileKindsFile.totalOnlyID, FileKindsFile.codeTestsDocsID])
        #expect(FileKindsFile.defaults.breakdowns[1].name == "Code, tests, docs")
        #expect(FileKindsFile.defaults.breakdowns[0].isTotalOnly)
        // The same bytes on every run.
        #expect(try FileKindsFile.defaults.encoded() == data)
    }

    static let badFiles: [(text: String, path: String)] = [
        (#"{"formatVersion": 2, "kinds": [], "breakdowns": []}"#, "formatVersion"),
        (#"{"formatVersion": 1, "kinds": [], "breakdowns": []}"#, "kinds"),
        (#"{"formatVersion": 1, "kinds": [{"id": "A", "name": "A", "icon": "doc", "paths": []}], "breakdowns": []}"#, "kinds[0].id"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}, {"id": "a", "name": "B", "icon": "doc", "paths": []}], "breakdowns": []}"#, "kinds[1].id"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": " ", "icon": "doc", "paths": []}], "breakdowns": []}"#, "kinds[0].name"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "", "paths": []}], "breakdowns": []}"#, "kinds[0].icon"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": ["{a,b"]}], "breakdowns": []}"#, "kinds[0].paths[0]"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": [], "colour": "red"}], "breakdowns": []}"#, "kinds[0].colour"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}], "breakdowns": [{"id": "b", "name": "B", "kinds": ["c"]}]}"#, "breakdowns[0].kinds[0]"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}], "breakdowns": [{"id": "b", "name": "B", "kinds": ["a", "a"]}]}"#, "breakdowns[0].kinds[1]"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}], "breakdowns": [{"id": "b", "name": "B", "kinds": []}, {"id": "b", "name": "C", "kinds": []}]}"#, "breakdowns[1].id"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}]}"#, "breakdowns"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}], "displayOrder": ["b"], "breakdowns": []}"#, "displayOrder[0]"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}], "displayOrder": ["a", "a"], "breakdowns": []}"#, "displayOrder[1]"),
        (#"{"formatVersion": 1, "kinds": [{"id": "a", "name": "A", "icon": "doc", "paths": []}], "displayOrder": "a", "breakdowns": []}"#, "displayOrder"),
    ]

    @Test func aFileThatIsWrongSaysWhere() {
        for bad in Self.badFiles {
            #expect(throws: ConfigurationFileError.self, "\(bad.text)") { try FileKindsFile.decode(Data(bad.text.utf8)) }
            do {
                _ = try FileKindsFile.decode(Data(bad.text.utf8))
            } catch {
                #expect(error.path == bad.path, "\(bad.text): \(error)")
            }
        }
    }

    // MARK: The display order

    @Test func theWindowShowsKindsInTheDisplayOrderWithoutChangingAnyFilesKind() throws {
        // Without displayOrder: the shipped order, skipping ids the file has no kind for, then
        // the kinds it leaves out, in the order they are tried.
        let without = #"{"formatVersion": 1, "kinds": [{"id": "generated", "name": "Generated", "icon": "gearshape.2", "paths": ["*.generated.*"]}, {"id": "tests", "name": "Tests", "icon": "checkmark", "paths": ["**/tests/**"]}, {"id": "code", "name": "Code", "icon": "curlybraces", "paths": ["*.ts"]}, {"id": "rest", "name": "Rest", "icon": "ellipsis", "paths": []}], "breakdowns": []}"#
        let file = try FileKindsFile.decode(Data(without.utf8))
        #expect(file.displayOrder == nil)
        #expect(file.displayKinds.map(\.id) == ["code", "tests", "generated", "rest"])
        // Written back, a file without it stays without it.
        #expect(!String(decoding: try file.encoded(), as: UTF8.self).contains("displayOrder"))

        var shown = file
        shown.displayOrder = ["rest", "generated"]
        #expect(shown.displayKinds.map(\.id) == ["rest", "generated", "tests", "code"])
        // Matching is the kinds' order, whatever the display order.
        #expect(shown.rule.kind(of: "tests/a.generated.ts").id == "generated")
        #expect(shown.rule.kind(of: "tests/a.ts").id == "tests")

        // The window's folders and totals follow it.
        let files = [self.file("app/a.ts", 3, 1), self.file("app/tests/b.ts"), self.file("app/c.generated.ts")]
        let folder = PullRequestFileFolder.group(files, kinds: FileKinds(shown)).first { $0.path == "app/" }
        #expect(folder?.kinds.map(\.id) == ["generated", "code"])
        #expect(folder?.firstKind?.id == "generated")
        #expect(PullRequestKindTotal.totals(files, kinds: FileKinds(shown)).map(\.kind.id) == ["generated", "tests", "code"])
    }

    @Test func theDisplayOrderIsSetFromTheStoreTheCommandLineAndMCP() throws {
        let store = config.store
        try store.setFileKindDisplayOrder(["docs", "code"], author: .settingsWindow)
        #expect(store.snapshot.fileKinds.displayKinds.map(\.id) == ["docs", "code", "tests", "other"])
        #expect(throws: ConfigurationError.self) { try store.setFileKindDisplayOrder(["nope"], author: .commandLine) }
        // Removing a kind takes it out of the display order too.
        try store.defineFileKind(FileKind(id: "generated", name: "Generated", icon: "gearshape.2", paths: ["*.generated.*"]), author: .commandLine)
        try store.setFileKindDisplayOrder(["generated", "code"], author: .commandLine)
        try store.removeFileKind(id: "generated", author: .commandLine)
        #expect(store.snapshot.fileKinds.file.displayOrder == ["code"])

        var result = run(["file-kinds", "display-order", "--shipped"])
        #expect(result.output.hasPrefix("The pull request window shows the kinds of file in the shipped order, Code, Tests, Docs, Other."), "\(result.errorOutput)")
        #expect(store.reload().fileKinds.file.displayOrder == nil)
        result = run(["file-kinds", "display-order", "tests,code"])
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        #expect(run(["file-kinds", "list"]).output.contains("display order\ttests,code,docs,other\n"))
        #expect(run(["file-kinds", "display-order"]).exitCode == 2)

        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        #expect(try server.call("file_kinds_display_order", ["order": ["other", "code"]]).get()
            == "The pull request window shows the kinds of file as Other, Code, Tests, Docs.")
        _ = try server.call("file_kinds_display_order", ["shipped": true]).get()
        #expect(store.reload().fileKinds.displayKinds.map(\.id) == FileKindsFile.shippedDisplayOrder)
        #expect(try config.versions().first?.author == "MCP")
    }

    // MARK: Sorting files by kind

    @Test func aBreakdownSortsFilesAmongItsOwnKinds() throws {
        var file = FileKindsFile.defaults
        // A team's own kinds, tried first.
        file.kinds.insert(FileKind(id: "generated", name: "Generated", icon: "gearshape.2", paths: ["**/__generated__/**"]), at: 0)
        file.kinds.insert(FileKind(id: "web", name: "Web", icon: "globe", paths: ["web/**"]), at: 1)
        file.breakdowns.append(SizeBreakdown(id: "web-generated", name: "Web, generated", kinds: ["web", "generated", "other"]))
        let kinds = file.rule
        let codeTestsDocs = try #require(kinds.breakdown(id: FileKindsFile.codeTestsDocsID))
        let mine = try #require(kinds.breakdown(id: "web-generated"))
        // The window's kinds are the first of all that match.
        #expect(kinds.kind(of: "web/app/Form.test.tsx").id == "web")
        // A kind "Code, tests, docs" does not list takes nothing from it.
        #expect(kinds.kind(of: "web/app/Form.test.tsx", in: codeTestsDocs)?.id == "tests")
        #expect(kinds.kind(of: "api/__generated__/schema.ts", in: codeTestsDocs)?.id == "code")
        #expect(kinds.kind(of: "web/README.md", in: codeTestsDocs)?.id == "docs")
        // Among its own kinds, the order of the kinds decides; a file none matches counts in its last.
        #expect(kinds.kind(of: "web/__generated__/a.ts", in: mine)?.id == "generated")
        #expect(kinds.kind(of: "api/__generated__/a.ts", in: mine)?.id == "generated")
        #expect(kinds.kind(of: "api/handler.go", in: mine)?.id == "other")
        #expect(kinds.kind(of: "a.go", in: .totalOnly) == nil)

        let lines = PullRequestSizeLine.lines([self.file("web/a.ts", 10, 2), self.file("api/__generated__/b.ts", 100, 90),
                                               self.file("api/c.go", 5, 5), self.file("README.md", 1, 1)],
                                              breakdown: mine, kinds: kinds)
        #expect(lines.map(\.id) == ["web", "generated", "other"])
        #expect(lines.map(\.files) == [1, 1, 2])
        #expect(lines.reduce(0) { $0 + $1.additions } == 116 && lines.reduce(0) { $0 + $1.deletions } == 98)
    }

    @Test func theNinetySevenFileCaseBreaksDownIntoTestsAndDocs() throws {
        let world = MockWorld.hardCases
        let pr = try #require(world.index.pullRequest(MockHardCase.repeatedEditsInTestsAndDocs.reference))
        let codeTestsDocs = try #require(FileKinds.standard.breakdown(id: FileKindsFile.codeTestsDocsID))
        let row = PullRequestTableRow(pullRequest: pr, states: pr.states(for: world.viewer), now: world.now,
                                      breakdown: codeTestsDocs, kinds: .standard)
        #expect(row.sizeLines.map(\.id) == ["tests", "docs"], "code and other have no files, so no line")
        #expect(row.sizeLines.reduce(0) { $0 + $1.files } == 97)
        #expect(row.sizeLines.reduce(0) { $0 + $1.additions } == pr.additions)
        #expect(row.sizeLines.reduce(0) { $0 + $1.deletions } == pr.deletions)
        #expect(row.sizeNote == nil)
        #expect(row.sizeLines[0].words.hasPrefix("Tests: \(row.sizeLines[0].files) files, "))
        // By default the size is one total.
        let plain = PullRequestTableRow(pullRequest: pr, states: pr.states(for: world.viewer), now: world.now)
        #expect(plain.sizeLines.isEmpty && plain.sizeNote == nil)

        typealias M = PullRequestTableMetrics
        #expect(M.sizeCell(lines: 0) == M.stateLine && M.sizeCell(lines: 1) == M.stateLine)
        #expect(M.sizeCell(lines: 2) == 2 * M.stateLine + 3 * M.lineGap + M.sizeRule + M.stateLine)
        #expect(M.rowHeight(row, titleLines: 2) >= M.sizeCell(lines: 2) + M.rowPadding * 2)
    }

    @Test func aBreakdownWaitsForEveryChangedFile() throws {
        let breakdown = try #require(FileKinds.standard.breakdown(id: FileKindsFile.codeTestsDocsID))
        var pr = try #require(MockWorld.standard.index.pullRequest(MockWorld.workedExample))
        func row() -> PullRequestTableRow {
            PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockWorld.standard.viewer), now: MockWorld.now,
                                breakdown: breakdown, kinds: .standard)
        }
        #expect(!row().sizeLines.isEmpty)
        pr.changedFileCount = pr.files.count + 3
        #expect(row().sizeLines.isEmpty)
        #expect(row().sizeNote?.contains("holds \(pr.files.count) of \(pr.files.count + 3)") == true)
        pr.changedFileCount = nil
        pr.additions += 1
        #expect(row().sizeLines.isEmpty, "files from an earlier push do not add up to the total")
        #expect(row().sizeNote?.contains("earlier push") == true)
        pr.provenance.files = .notFetched
        #expect(row().sizeLines.isEmpty && row().sizeNote?.contains("once the changed files are fetched") == true)
    }

    // MARK: The settings and the store

    @Test func theBreakdownIsChosenForEveryRepositoryOrForOne() throws {
        let store = config.store
        try store.prepare(author: .app)
        #expect(store.snapshot.settings.sizeBreakdown == FileKindsFile.totalOnlyID)
        #expect(store.snapshot.sizeBreakdown(for: Repository(fullName: "acme/api")!).isTotalOnly)
        #expect(!config.exists(FileKindsFile.fileName), "choosing never needs the kinds file")

        try store.chooseSizeBreakdown(FileKindsFile.codeTestsDocsID, author: .settingsWindow)
        try store.chooseSizeBreakdown(FileKindsFile.totalOnlyID, for: "acme/docs", author: .commandLine)
        try store.chooseSizeBreakdown(FileKindsFile.codeTestsDocsID, for: "Acme/Docs", author: .commandLine)
        try store.chooseSizeBreakdown(FileKindsFile.totalOnlyID, for: "Acme/Docs", author: .commandLine)
        let settings = store.snapshot.settings
        #expect(settings.sizeBreakdown == FileKindsFile.codeTestsDocsID)
        #expect(settings.sizeBreakdownByRepository == ["acme/docs": FileKindsFile.totalOnlyID], "keeps the spelling first written")
        #expect(store.snapshot.sizeBreakdown(for: Repository(fullName: "ACME/docs")!).isTotalOnly)
        #expect(store.snapshot.sizeBreakdown(for: Repository(fullName: "acme/api")!).id == FileKindsFile.codeTestsDocsID)
        #expect(try config.read("settings.json").contains(#""sizeBreakdownByRepository" : {"#))

        #expect(try store.clearSizeBreakdown(for: "acme/docs", author: .commandLine) == "acme/docs shows Code, tests, docs in the Size column, as every repository does")
        #expect(throws: ConfigurationError.self) { try store.clearSizeBreakdown(for: "acme/docs", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.chooseSizeBreakdown("nope", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.chooseSizeBreakdown("total", for: "acme", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.set(key: "sizeBreakdownByRepository", value: "acme/api", author: .commandLine) }
        try store.set(key: "sizeBreakdownByRepository", value: "acme/api=total, acme/web=code-tests-docs", author: .commandLine)
        #expect(store.snapshot.settings.sizeBreakdownByRepository == ["acme/api": "total", "acme/web": "code-tests-docs"])
        #expect(try config.versions().first?.author == "ctl")
    }

    @Test func settingsThatNameABreakdownTheFileLacksShowTheTotalAndSaySo() throws {
        try config.write(#"{"formatVersion": 1, "sizeBreakdown": "gone", "sizeBreakdownByRepository": {"acme/api": "also-gone"}}"#, to: "settings.json")
        let snapshot = config.store.reload()
        #expect(snapshot.settings.sizeBreakdown == "gone", "the settings are still used")
        #expect(snapshot.sizeBreakdown(for: Repository(fullName: "acme/api")!).isTotalOnly)
        let problems = snapshot.problems.filter { $0.file == "settings.json" }
        #expect(problems.map(\.path) == ["sizeBreakdown", "sizeBreakdownByRepository.acme/api"])
        #expect(problems.allSatisfy { !$0.refusesFile })
        // Total only, the default, is never missing, even from a file of a team's own without it.
        try config.write(#"{"formatVersion": 1, "kinds": [{"id": "all", "name": "All", "icon": "doc", "paths": []}], "breakdowns": []}"#, to: "file-kinds.json")
        try config.write(#"{"formatVersion": 1}"#, to: "settings.json")
        #expect(config.store.reload().problems.isEmpty)
    }

    @Test func badSettingsForTheBreakdownAreRefused() {
        for text in [#"{"formatVersion": 1, "sizeBreakdown": "Code Tests"}"#,
                     #"{"formatVersion": 1, "sizeBreakdownByRepository": {"acme": "total"}}"#,
                     #"{"formatVersion": 1, "sizeBreakdownByRepository": {"acme/api": "Total"}}"#,
                     #"{"formatVersion": 1, "sizeBreakdownByRepository": {"acme/api": "total", "ACME/api": "total"}}"#,
                     #"{"formatVersion": 1, "sizeBreakdownByRepository": ["acme/api"]}"#] {
            #expect(throws: ConfigurationFileError.self, "\(text)") { try ConfigurationSettings.decode(Data(text.utf8)) }
        }
    }

    @Test func kindsAndBreakdownsAreAddedChangedAndRemoved() throws {
        let store = config.store
        try store.defineFileKind(FileKind(id: "generated", name: "Generated", icon: "gearshape.2", paths: ["*.generated.*"]), author: .commandLine)
        #expect(store.snapshot.fileKinds.kinds.map(\.id) == ["generated", "tests", "docs", "code", "other"], "a new kind goes first")
        #expect(config.exists(FileKindsFile.fileName))
        try store.defineFileKind(FileKind(id: "generated", name: "Made", icon: "gearshape", paths: ["**/gen/**"]), position: 4, author: .commandLine)
        #expect(store.snapshot.fileKinds.kinds.map(\.id) == ["tests", "docs", "code", "generated", "other"])
        #expect(store.snapshot.fileKinds.kind(id: "generated")?.name == "Made")
        #expect(throws: ConfigurationError.self) {
            try store.defineFileKind(FileKind(id: "bad", name: "Bad", icon: "doc", paths: ["{a"]), author: .commandLine)
        }
        try store.defineSizeBreakdown(SizeBreakdown(id: "made", name: "Made or not", kinds: ["generated", "other"]), author: .commandLine)
        #expect(throws: ConfigurationError.self) {
            try store.defineSizeBreakdown(SizeBreakdown(id: "nothing", name: "N", kinds: ["missing"]), author: .commandLine)
        }
        // In use, or listed, it stays.
        try store.chooseSizeBreakdown("made", for: "acme/api", author: .commandLine)
        #expect(throws: ConfigurationError.self) { try store.removeSizeBreakdown(id: "made", author: .commandLine) }
        #expect(throws: ConfigurationError.self) { try store.removeFileKind(id: "generated", author: .commandLine) }
        try store.clearSizeBreakdown(for: "acme/api", author: .commandLine)
        try store.removeSizeBreakdown(id: "made", author: .commandLine)
        try store.removeFileKind(id: "generated", author: .commandLine)
        #expect(store.snapshot.fileKinds == FileKinds.standard)

        // A hand edit that is wrong is not written over, and the last version that worked is used.
        try config.write(#"{"formatVersion": 1, "kinds": []"#, to: "file-kinds.json")
        let snapshot = store.reload(committingAs: .editedOnDisk)
        #expect(snapshot.problems.contains { $0.file == "file-kinds.json" && $0.refusesFile && $0.lastGoodInUse })
        #expect(snapshot.fileKinds == FileKinds.standard)
        #expect(throws: ConfigurationError.self) { try store.removeSizeBreakdown(id: "total", author: .commandLine) }
    }

    // MARK: The command line and MCP

    @Test func theCommandLineChoosesAndMakesBreakdowns() throws {
        #expect(run(["size-breakdowns", "list"]).output == """
            breakdown\ttotal\tTotal only\t(the total alone)
            breakdown\tcode-tests-docs\tCode, tests, docs\tcode,tests,docs,other
            in use\tevery repository\ttotal

            """)
        #expect(!config.store.exists, "listing makes nothing")
        let shipped = run(["file-kinds", "list", "--json"])
        #expect(try PRInspectorJSON.decoder().decode(FileKindsFile.self, from: Data(shipped.output.utf8)) == .defaults,
                "the JSON is the file, to start a hand edit from")

        var result = run(["size-breakdowns", "use", "code-tests-docs"])
        #expect(result.output == "The Size column shows Code, tests, docs for every repository.\n", "\(result.errorOutput)")
        result = run(["size-breakdowns", "use", "total", "--repository", "acme/docs"])
        #expect(result.exitCode == 0, "\(result.errorOutput)")
        result = run(["file-kinds", "set", "generated", "--name", "Generated", "--icon", "gearshape.2", "--path", "**/__generated__/**", "--path", "*.generated.*"])
        #expect(result.output == "Added the kind of file Generated.\n", "\(result.errorOutput)")
        result = run(["size-breakdowns", "set", "made", "--name", "Made or not", "--kinds", "generated,other"])
        #expect(result.output == "Added the size breakdown Made or not.\n", "\(result.errorOutput)")
        result = run(["file-kinds", "match", "api/__generated__/schema.ts", "app/a.ts", "--breakdown", "made"])
        #expect(result.output == "api/__generated__/schema.ts\tgenerated\tGenerated\napp/a.ts\tother\tOther\n")
        #expect(run(["file-kinds", "match", "api/__generated__/schema.ts", "--breakdown", "code-tests-docs"]).output.contains("\tcode\tCode"))
        #expect(run(["file-kinds", "set", "new"]).exitCode == 1, "a new kind needs a name, an icon and a path")
        #expect(run(["size-breakdowns", "remove", "code-tests-docs"]).exitCode == 1, "in use")
        #expect(run(["size-breakdowns", "nonsense"]).exitCode == 2)
        #expect(run(["size-breakdowns", "clear", "acme/docs"]).exitCode == 0)
        #expect(run(["config", "validate"]).output == "ok\tsettings.json\nok\tlists.json\nok\tfile-kinds.json\n")
        #expect(run(["config", "show"]).output.contains("  sizeBreakdown             code-tests-docs\n"))
        #expect(try config.versions().prefix(6).allSatisfy { $0.author == "ctl" })
    }

    @Test func theGuideNamesTheFileTheSettingsAndTheShippedKinds() {
        let guide = ConfigurationGuide.make(folder: config.folder)
        let text = guide.text
        #expect(guide.files.contains { $0.name == FileKindsFile.fileName && !$0.changedWith.isEmpty })
        #expect(text.contains("Size breakdowns and kinds of file (file-kinds.json)"))
        #expect(guide.settings.contains { $0.key == "sizeBreakdown" } && guide.settings.contains { $0.key == "sizeBreakdownByRepository" })
        #expect(guide.shippedFileKinds == .defaults)
        for kind in FileKindsFile.defaults.kinds { #expect(text.contains("  \(kind.id) (\(kind.name), icon \(kind.icon)): ")) }
        for breakdown in FileKindsFile.defaults.breakdowns { #expect(text.contains("  \(breakdown.id) (\(breakdown.name)): ")) }
    }

    @Test func theMCPToolsDoTheSame() throws {
        let server = MCPServer(folder: config.folder) { .success(ControlCommand.IndexChoice(world: .standard)) }
        func call(_ tool: String, _ arguments: [String: Any]) -> Result<String, ControlCommand.ControlCommandResultError> {
            server.call(tool, arguments)
        }
        #expect(try call("size_breakdown_use", ["breakdown": "code-tests-docs", "repository": "acme/api"]).get()
            == "acme/api shows Code, tests, docs in the Size column.")
        _ = try call("file_kind_set", ["id": "generated", "name": "Generated", "icon": "gearshape.2", "paths": ["*.generated.*"], "position": 4]).get()
        _ = try call("size_breakdown_set", ["id": "made", "name": "Made", "kinds": ["generated", "other"]]).get()
        let list = try call("size_breakdowns_list", [:]).get()
        let report = try PRInspectorJSON.decoder().decode(ControlCommand.SizeBreakdownsReport.self, from: Data(list.utf8))
        #expect(report.repositories == ["acme/api": "code-tests-docs"] && report.everyRepository == "total")
        #expect(report.breakdowns.map(\.id) == ["total", "code-tests-docs", "made"])
        let matched = try call("file_kinds_match", ["paths": ["a.generated.ts", "a.ts"]]).get()
        #expect(matched.contains(#""kind" : "code""#) && !matched.contains(#""kind" : "generated""#),
                "Generated is tried after Code, so a .ts file is code")
        #expect(throws: ControlCommand.ControlCommandResultError.self) { try call("file_kind_remove", ["id": "generated"]).get() }
        _ = try call("size_breakdown_clear", ["repository": "acme/api"]).get()
        _ = try call("size_breakdown_remove", ["id": "made"]).get()
        _ = try call("file_kind_remove", ["id": "generated"]).get()
        let file = try PRInspectorJSON.decoder().decode(FileKindsFile.self, from: Data(try call("file_kinds_list", [:]).get().utf8))
        #expect(file == .defaults)
        #expect(try config.versions().prefix(6).allSatisfy { $0.author == "MCP" })
    }
}
