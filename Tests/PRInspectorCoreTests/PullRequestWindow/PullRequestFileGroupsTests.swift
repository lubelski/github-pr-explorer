import Foundation
import Testing
@testable import PRInspectorCore

/// The pull request window's diff: what kind of file each path is, files grouped by
/// folder, totals by kind, and the window's title.
@Suite struct PullRequestFileGroupsTests {
    func file(_ path: String, _ additions: Int = 1, _ deletions: Int = 0) -> ChangedFile {
        ChangedFile(path: path, changeKind: .modified, additions: additions, deletions: deletions, patch: nil)
    }

    @Test(arguments: [
        ("app/checkout/address/AddressForm.tsx", "code"),
        ("Sources/Core/Session.swift", "code"),
        ("internal/auth/middleware.go", "code"),
        ("db/migrations/0042_add_index.sql", "code"),
        ("infra/main.tf", "code"),
        ("styles/form.css", "code"),
        ("app/checkout/address/AddressForm.test.tsx", "tests"),
        ("app/checkout/address/AddressForm.spec.ts", "tests"),
        ("internal/auth/middleware_test.go", "tests"),
        ("tools/test_session.py", "tests"),
        ("Tests/CoreTests/SessionTests.swift", "tests"),
        ("Sources/Core/SessionTest.swift", "tests"),
        ("tests/fixtures/payload.json", "tests"),
        ("app/__tests__/form.ts", "tests"),
        ("app/__snapshots__/form.tsx.snap", "tests"),
        ("e2e/checkout.ts", "tests"),
        ("README.md", "docs"),
        ("docs/guide/setup.markdown", "docs"),
        ("docs/api.rst", "docs"),
        ("package.json", "other"),
        ("config/deploy.yaml", "other"),
        ("assets/logo.png", "other"),
        ("Makefile", "other"),
        ("yarn.lock", "other"),
    ])
    func kindOfPath(_ path: String, _ kind: String) {
        #expect(FileKinds.standard.kind(of: path).id == kind)
    }

    @Test func aNameEndingInTestOnlyCountsWithTheCase() {
        // "Contest" ends in "test" but is not a test.
        #expect(FileKinds.standard.kind(of: "Sources/Contest.swift").id == "code")
        #expect(FileKinds.standard.kind(of: "Sources/ContestTests.swift").id == "tests")
        // A folder's name counts whatever its case.
        #expect(FileKinds.standard.kind(of: "Tests/Fixtures/a.json").id == "tests")
    }

    /// The shipped kinds sort every path as the rule fixed in code until 2026-11-30 did, under
    /// the names App, Tests, Docs and Other: every file of both mock worlds, and paths made to
    /// sit on the rule's edges.
    @Test func theShippedKindsSortAsTheFixedRuleDid() {
        var paths = Set(MockWorld.standard.pullRequests.flatMap { $0.files.map(\.path) })
        paths.formUnion(MockWorld.hardCases.pullRequests.flatMap { $0.files.map(\.path) })
        let names = ["Form.tsx", "Form.test.tsx", "form.SPEC.ts", "form_spec.rb", "test_form.py", "Test_Form.PY", "FormTests.swift",
                     "FormTest.kt", "FormSpec.scala", "Contest.swift", "ContestTests.swift", "FormTests.json", "ProductSpec.md",
                     "feature.spec.md", "notes.txt", "README", "README.MD", ".md", "x.test.d.ts", "Makefile", "schema.graphql",
                     "logo.png", "Dockerfile", "a.b.c", "Tests", "spec", ".gitignore", "test_.py", "Test.swift", "app.SWIFT"]
        let folders = ["", "app/", "Tests/", "src/test/", "src/TESTING/", "docs/testing/", "a/fixtures/b/", "spec/", "e2e/x/",
                       "__mocks__/", "lib/specs/", "contest/", "testdata/", "docs/"]
        for folder in folders { for name in names { paths.insert(folder + name) } }
        #expect(paths.count > 400)
        for path in paths {
            #expect(FileKinds.standard.kind(of: path).id == FixedRuleUntil20261130.kind(of: path), "\(path)")
        }
    }

    @Test func theKindsAreExplainedFromTheRule() {
        #expect(FileKinds.standard.kinds.map(\.id) == ["tests", "docs", "code", "other"])
        // Tried tests first, shown code first, as the window showed App, Tests, Docs, Other.
        #expect(FileKinds.standard.displayKinds.map(\.id) == ["code", "tests", "docs", "other"])
        #expect(FileKinds.standard.explanation
            == "Each file is the first kind, from the top, with a path that matches it. A file no kind matches is Other.")
    }

    @Test func groupsByTheFolderAFileIsDirectlyIn() throws {
        let folders = PullRequestFileFolder.group([
            file("app/checkout/summary/AddressSummary.tsx"),
            file("app/checkout/address/useAddressFields.ts"),
            file("README.md"),
            file("app/checkout/address/AddressForm.tsx"),
            file("app/checkout/address/AddressForm.test.tsx"),
        ])
        #expect(folders.map(\.path) == ["", "app/checkout/address/", "app/checkout/summary/"])
        #expect(folders.map(\.title) == ["Top level", "app/checkout/address/", "app/checkout/summary/"])
        let address = folders[1]
        #expect(address.files.map(\.path) == [
            "app/checkout/address/AddressForm.test.tsx",
            "app/checkout/address/AddressForm.tsx",
            "app/checkout/address/useAddressFields.ts",
        ])
        // In the order the kinds are shown, so a folder of code and tests opens on code.
        #expect(address.kinds.map(\.id) == ["code", "tests"])
        #expect(address.firstKind?.id == "code")
        let code = try #require(FileKinds.standard.kind(id: "code"))
        let tests = try #require(FileKinds.standard.kind(id: "tests"))
        #expect(address.count(of: code) == 2)
        #expect(address.files(of: tests).map(\.path) == ["app/checkout/address/AddressForm.test.tsx"])
        #expect(address.kind(of: address.files[0])?.id == "tests")
    }

    @Test func foldersSortAsPeopleRead() {
        let folders = PullRequestFileFolder.group([file("a/v10/x.ts"), file("a/v2/x.ts"), file("a/V3/x.ts")])
        #expect(folders.map(\.path) == ["a/v2/", "a/V3/", "a/v10/"])
    }

    @Test func aFolderOfOnlyTestsOpensOnTests() {
        let folders = PullRequestFileFolder.group([file("tests/a.ts"), file("tests/b.ts")])
        #expect(folders.count == 1)
        #expect(folders[0].kinds.map(\.id) == ["tests"])
        #expect(folders[0].firstKind?.id == "tests")
    }

    @Test func folderTotalsAddUp() {
        let folder = PullRequestFileFolder.group([file("a/x.ts", 10, 2), file("a/y.ts", 5, 7)])[0]
        #expect(folder.additions == 15)
        #expect(folder.deletions == 9)
    }

    @Test func nameAndFolderOfAPath() {
        #expect(PullRequestFileFolder.name(of: "a/b/c.ts") == "c.ts")
        #expect(PullRequestFileFolder.folder(of: "a/b/c.ts") == "a/b/")
        #expect(PullRequestFileFolder.name(of: "c.ts") == "c.ts")
        #expect(PullRequestFileFolder.folder(of: "c.ts") == "")
    }

    @Test func totalsByKindInOrder() {
        let totals = PullRequestKindTotal.totals([
            file("README.md", 3, 1), file("a/x.ts", 10, 2), file("a/x.test.ts", 4, 0), file("a/y.ts", 1, 1),
        ])
        #expect(totals.map(\.kind.id) == ["code", "tests", "docs"])
        #expect(totals[0] == PullRequestKindTotal(kind: FileKinds.standard.kind(id: "code")!, files: 2, additions: 11, deletions: 3))
        #expect(totals[2].files == 1)
    }

    @Test func titleNamesThePullRequestAndWhereItIs() throws {
        let pullRequest = try #require(MockWorld.standard.pullRequests.first { $0.reference == MockWorld.workedExample })
        #expect(PullRequestWindowTitle.text(for: pullRequest)
            == "\(pullRequest.title) · \(pullRequest.repository.fullName) #\(pullRequest.number)")
        #expect(PullRequestWindowTitle.reference(for: pullRequest) == "acme/api #4826")
    }

    @Test func everyMockFileHasOneFolderAndKind() {
        // The window draws every file once: each lands in exactly one folder and one tab.
        for pullRequest in MockWorld.standard.pullRequests {
            let folders = PullRequestFileFolder.group(pullRequest.files)
            let drawn = folders.flatMap { folder in folder.kinds.flatMap { folder.files(of: $0) } }
            #expect(drawn.count == pullRequest.files.count)
            #expect(Set(drawn.map(\.path)) == Set(pullRequest.files.map(\.path)))
        }
    }
}

/// The rule for kinds of file as it was fixed in code until 2026-11-30, kept here so the shipped
/// kinds can be checked against it. `code` was called App.
enum FixedRuleUntil20261130 {
    static let docExtensions: Set<String> = ["md", "markdown", "mdx", "rst", "txt", "adoc", "asciidoc", "org"]
    static let codeExtensions: Set<String> = [
        "swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "cxx", "cs", "java", "kt", "kts", "scala", "go", "rs",
        "py", "rb", "php", "pl", "lua", "dart", "ex", "exs", "erl", "hs", "clj", "elm", "zig",
        "js", "jsx", "mjs", "cjs", "ts", "tsx", "mts", "cts", "vue", "svelte",
        "css", "scss", "sass", "less", "html", "htm", "sql", "graphql", "gql", "sh", "bash", "zsh", "tf",
    ]
    static let testFolders: Set<String> = ["test", "tests", "__tests__", "spec", "specs", "e2e", "testing", "__mocks__", "__snapshots__", "fixtures"]

    static func kind(of path: String) -> String {
        let components = path.split(separator: "/").map(String.init)
        let name = components.last ?? path
        let lowerName = name.lowercased()
        let folders = components.dropLast().map { $0.lowercased() }
        let ext = lowerName.contains(".") ? String(lowerName.split(separator: ".").last ?? "") : ""
        if folders.contains(where: testFolders.contains) || isTestName(name, lowerName: lowerName, ext: ext) { return "tests" }
        if docExtensions.contains(ext) { return "docs" }
        if codeExtensions.contains(ext) { return "code" }
        return "other"
    }

    static func isTestName(_ name: String, lowerName: String, ext: String) -> Bool {
        guard !ext.isEmpty, codeExtensions.contains(ext) else { return false }
        let stem = String(lowerName.dropLast(ext.count + 1))
        if stem.hasSuffix(".test") || stem.hasSuffix(".spec") || stem.hasSuffix("_test") || stem.hasSuffix("_spec")
            || stem.hasPrefix("test_") { return true }
        let originalStem = String(name.dropLast(ext.count + 1))
        return originalStem.hasSuffix("Tests") || originalStem.hasSuffix("Test") || originalStem.hasSuffix("Spec")
    }
}
