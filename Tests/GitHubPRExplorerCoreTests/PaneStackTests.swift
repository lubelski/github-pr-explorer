import CoreGraphics
import Foundation
import Testing
@testable import GitHubPRExplorerCore

// The first two suites follow `mac-os-agent`'s `PaneStackTests`, from which the pane stack was
// ported, with ids from this app.

@Suite struct PaneStackPathTests {
    @Test func opensAnyNumberOfLevelsAndGoesBackOneAtATime() {
        var path = PaneStackPath()
        #expect(path.isAtBase)
        for (index, id) in ["a", "b", "c", "d", "e", "f"].enumerated() {
            path.open(id)
            #expect(path.depth == index + 1)
            #expect(path.entry(at: path.depth) == id)
        }
        #expect(path.entries == ["a", "b", "c", "d", "e", "f"])
        #expect(path.opened(from: 0) == "a")
        #expect(path.opened(from: 5) == "f")
        #expect(path.opened(from: 6) == nil)
        #expect(path.entry(at: 0) == nil)

        var steps = 0
        while path.goBack() { steps += 1 }
        #expect(steps == 6)
        #expect(path.isAtBase)
        // Nothing is open, so going back does nothing and says so, and Escape keeps its old meaning.
        let wentBack = path.goBack()
        #expect(!wentBack)
        #expect(path == PaneStackPath())
    }

    @Test func goingBackToADepthClosesEveryPaneAboveIt() {
        var path = PaneStackPath(["a", "b", "c", "d"])
        path.goBack(to: 2)
        #expect(path.entries == ["a", "b"])
        path.goBack(to: 2)
        path.goBack(to: 7)
        #expect(path.entries == ["a", "b"])
        path.goBack(to: 0)
        #expect(path.isAtBase)
        path.goBack(to: -1)
        #expect(path.isAtBase)
    }

    @Test func openingFromACoveredPaneReplacesEverythingAboveIt() {
        var path = PaneStackPath(["file:auth/middleware.ts", "thread:t1"])
        path.open("file:auth/session.ts", from: 0)
        #expect(path.entries == ["file:auth/session.ts"])
        path.open("thread:t2")
        path.open("thread:t3", from: 1)
        #expect(path.entries == ["file:auth/session.ts", "thread:t3"])
    }

    @Test func prefixDescriptionAndReplace() {
        var path = PaneStackPath(["file:a.ts", "thread:t1"])
        #expect(path.prefix(1).entries == ["file:a.ts"])
        #expect(path.prefix(-3).isAtBase)
        #expect(path.description == "file:a.ts/thread:t1")
        path.replace(with: ["file:b.ts"])
        #expect(path.entries == ["file:b.ts"])
    }
}

@Suite struct PullRequestPaneTests {
    let world = MockWorld.standard
    var pr: PullRequest { world.index.pullRequest(MockWorld.workedExample)! }

    @Test func entriesRoundTrip() {
        for pane in [PullRequestPane.files(path: "auth/middleware.ts"), .thread(id: "PR_1_thread_1"), .files(path: "a:b/c.ts")] {
            #expect(PullRequestPane(entry: pane.entry) == pane)
        }
        #expect(PullRequestPane(entry: "something") == nil)
        let path = PaneStackPath(["file:auth/session.ts", "thread:t2"])
        #expect(path.openFilePath == "auth/session.ts")
        #expect(path.openThreadID == "t2")
        #expect(PaneStackPath().openFilePath == nil)
        #expect(PaneStackPath(["file:x"]).openThreadID == nil)
    }

    @Test func aThreadOpensOverItsFile() throws {
        let thread = try #require(pr.reviewThreads.first { $0.path == "auth/middleware.ts" })
        let path = try #require(pr.paneStack(showingThread: thread.id))
        #expect(path.openFilePath == "auth/middleware.ts")
        #expect(path.openThreadID == thread.id)
        #expect(pr.paneStack(showingThread: "no-such-thread") == nil)
    }

    @Test func aPathThatNamesWhatIsGoneFallsBackToWhatIsThere() throws {
        let thread = try #require(pr.reviewThreads.first { $0.path == "auth/middleware.ts" })
        #expect(pr.validPrefix(of: PaneStackPath(["file:gone.ts", "thread:\(thread.id)"])).isAtBase)
        #expect(pr.validPrefix(of: PaneStackPath(["thread:\(thread.id)"])).isAtBase)
        #expect(pr.validPrefix(of: PaneStackPath(["file:auth/session.ts", "thread:\(thread.id)"]))
                == PaneStackPath(["file:auth/session.ts"]))
        let full = PaneStackPath(["file:auth/middleware.ts", "thread:\(thread.id)", "more"])
        #expect(pr.validPrefix(of: full) == full.prefix(2))
    }

    @Test func arrowKeysMoveThroughTheTreeInItsOrder() {
        let groups = FileGroups(files: pr.files, codeOwners: pr.codeOwners)
        let paths = groups.orderedPaths
        #expect(paths.count == 9)
        #expect(Array(paths.prefix(3)) == ["auth/session.ts", "auth/middleware.ts", "auth/middleware.test.ts"])
        #expect(groups.path(movingFrom: "auth/session.ts", by: 1) == "auth/middleware.ts")
        #expect(groups.path(movingFrom: "auth/middleware.test.ts", by: 1) == paths[3])
        #expect(groups.path(movingFrom: paths[0], by: -1) == paths[0])
        #expect(groups.path(movingFrom: paths.last, by: 1) == paths.last)
        #expect(groups.path(movingFrom: nil, by: 1) == paths.first)
        #expect(groups.path(movingFrom: nil, by: -1) == paths.last)
        #expect(FileGroups(files: [], codeOwners: []).path(movingFrom: nil, by: 1) == nil)
    }
}

