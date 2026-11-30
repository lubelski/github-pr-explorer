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
        ("app/checkout/address/AddressForm.tsx", PullRequestFileKind.application),
        ("Sources/Core/Session.swift", .application),
        ("internal/auth/middleware.go", .application),
        ("db/migrations/0042_add_index.sql", .application),
        ("infra/main.tf", .application),
        ("styles/form.css", .application),
        ("app/checkout/address/AddressForm.test.tsx", .tests),
        ("app/checkout/address/AddressForm.spec.ts", .tests),
        ("internal/auth/middleware_test.go", .tests),
        ("tools/test_session.py", .tests),
        ("Tests/CoreTests/SessionTests.swift", .tests),
        ("Sources/Core/SessionTest.swift", .tests),
        ("tests/fixtures/payload.json", .tests),
        ("app/__tests__/form.ts", .tests),
        ("app/__snapshots__/form.tsx.snap", .tests),
        ("e2e/checkout.ts", .tests),
        ("README.md", .docs),
        ("docs/guide/setup.markdown", .docs),
        ("docs/api.rst", .docs),
        ("package.json", .other),
        ("config/deploy.yaml", .other),
        ("assets/logo.png", .other),
        ("Makefile", .other),
        ("yarn.lock", .other),
    ])
    func kindOfPath(_ path: String, _ kind: PullRequestFileKind) {
        #expect(PullRequestFileKind(path: path) == kind)
    }

    /// The sentence shown on hovering the counts is written from the rules, in their order.
    @Test func theKindsAreExplainedFromTheRules() {
        #expect(PullRequestFileKind.explanation == "Each file counts under the first kind that fits: "
            + "Tests if it is in a test folder or named as a test, Docs if it is prose (.md and the like), "
            + "App if it is code (.swift, .ts and the like), and Other for anything else.")
        #expect(PullRequestFileKind.precedence == [.tests, .docs, .application, .other])
        #expect(Set(PullRequestFileKind.precedence) == Set(PullRequestFileKind.allCases))
        // Its examples are what the rules say they are.
        #expect(PullRequestFileKind(path: "notes." + PullRequestFileKind.docExample) == .docs)
        for code in PullRequestFileKind.codeExamples {
            #expect(PullRequestFileKind(path: "app/session." + code) == .application)
            #expect(PullRequestFileKind(path: "tests/session." + code) == .tests)
        }
        // Two sentences at most.
        #expect(PullRequestFileKind.explanation.components(separatedBy: ". ").count <= 2)
    }

    @Test func aNameEndingInTestOnlyCountsWithTheCase() {
        // "Contest" ends in "test" but is not a test.
        #expect(PullRequestFileKind(path: "Sources/Contest.swift") == .application)
        #expect(PullRequestFileKind(path: "Sources/ContestTests.swift") == .tests)
    }

    @Test func groupsByTheFolderAFileIsDirectlyIn() {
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
        #expect(address.kinds == [.application, .tests])
        #expect(address.firstKind == .application)
        #expect(address.count(of: .application) == 2)
        #expect(address.files(of: .tests).map(\.path) == ["app/checkout/address/AddressForm.test.tsx"])
    }

    @Test func foldersSortAsPeopleRead() {
        let folders = PullRequestFileFolder.group([file("a/v10/x.ts"), file("a/v2/x.ts"), file("a/V3/x.ts")])
        #expect(folders.map(\.path) == ["a/v2/", "a/V3/", "a/v10/"])
    }

    @Test func aFolderOfOnlyTestsOpensOnTests() {
        let folders = PullRequestFileFolder.group([file("tests/a.ts"), file("tests/b.ts")])
        #expect(folders.count == 1)
        #expect(folders[0].kinds == [.tests])
        #expect(folders[0].firstKind == .tests)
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
        #expect(totals.map(\.kind) == [.application, .tests, .docs])
        #expect(totals[0] == PullRequestKindTotal(kind: .application, files: 2, additions: 11, deletions: 3))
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
