import Foundation
import Testing
@testable import PRInspectorCore

/// The layout workflows are played by the app (`--run-layout-workflows`), which checks the
/// layout. These tests check that each workflow can be played: what it names exists in the hard
/// set, and every step has the window it acts on.
@Suite struct LayoutWorkflowTests {
    let world = MockWorld.hardCases

    @Test func namesAreUniqueAndPlain() {
        let names = LayoutWorkflow.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.wholeMatch(of: /[a-z0-9]+(-[a-z0-9]+)*/) != nil })
        #expect(LayoutWorkflow.all.allSatisfy { !$0.summary.isEmpty && !$0.steps.isEmpty })
    }

    @Test(arguments: LayoutWorkflow.all)
    func everyStepHasWhatItActsOn(workflow: LayoutWorkflow) {
        let lists: Set<String> = Set([SavedFilter.pullRequestsID, MockHardCases.list.id] + ListsFile.defaults.lists.map(\.id))
        var mainIsOpen = false
        var pullRequestWindows = 0
        for (offset, step) in workflow.steps.enumerated() {
            let at = "\(workflow.name) step \(offset + 1)"
            switch step {
            case .openMainWindow(let list, let selecting, _):
                #expect(!mainIsOpen, "\(at) opens a second main window")
                #expect(lists.contains(list), "\(at): no list \(list)")
                if let selecting { #expect(world.index.pullRequest(selecting) != nil, "\(at): no \(selecting)") }
                mainIsOpen = true
            case .resizeMainWindow, .showNavigationList, .selectLast, .group, .openGroup, .narrow:
                #expect(mainIsOpen, "\(at) needs the main window")
            case .chooseList(let list):
                #expect(mainIsOpen, "\(at) needs the main window")
                #expect(lists.contains(list), "\(at): no list \(list)")
            case .select(let reference):
                #expect(mainIsOpen, "\(at) needs the main window")
                #expect(world.index.pullRequest(reference) != nil, "\(at): no \(reference)")
            case .openPullRequestWindow(let reference, _):
                #expect(world.index.pullRequest(reference) != nil, "\(at): no \(reference)")
                pullRequestWindows += 1
            case .resizePullRequestWindow, .setDiffMode, .chooseLens, .moveTab, .showSidebar, .showFiles:
                #expect(pullRequestWindows > 0, "\(at) needs a pull request window")
            case .chooseFileKind(let kind):
                #expect(pullRequestWindows > 0, "\(at) needs a pull request window")
                #expect(FileKinds.standard.kind(id: kind) != nil, "\(at): no kind of file \(kind)")
            case .closePullRequestWindow:
                #expect(pullRequestWindows > 0, "\(at) needs a pull request window")
                pullRequestWindows -= 1
            }
        }
    }

    @Test func everyHardCaseIsPlayedInBothWindows() {
        let steps = LayoutWorkflow.all.flatMap(\.steps)
        for hardCase in MockHardCase.allCases {
            #expect(steps.contains(.select(hardCase.reference)), "\(hardCase.rawValue) in the main window")
            #expect(steps.contains { step in
                if case .openPullRequestWindow(hardCase.reference, _) = step { return true }
                return false
            }, "\(hardCase.rawValue) in its own window")
        }
    }

    @Test func everyWidthIsPlayed() {
        var mainWidths = Set<MockWindowWidth>()
        var windowWidths = Set<MockWindowWidth>()
        for step in LayoutWorkflow.all.flatMap(\.steps) {
            switch step {
            case .openMainWindow(_, _, let width), .resizeMainWindow(let width): mainWidths.insert(width)
            case .openPullRequestWindow(_, let width), .resizePullRequestWindow(let width): windowWidths.insert(width)
            default: break
            }
        }
        #expect(mainWidths == Set(MockWindowWidth.allCases))
        #expect(windowWidths == Set(MockWindowWidth.allCases))
    }

    @Test func groupsNamedAreGroupsOfTheHardSet() {
        let repositories = Set(world.pullRequests.map(\.repository.fullName))
        for step in LayoutWorkflow.all.flatMap(\.steps) {
            if case .openGroup(let title) = step { #expect(repositories.contains(title), "\(title)") }
        }
    }

    @Test func stepsSayWhatTheyDo() {
        #expect(LayoutWorkflowStep.select(MockHardCase.manyReviewers.reference).words == "select many-reviewers")
        #expect(LayoutWorkflowStep.resizeMainWindow(.least).words == "resize the main window to its least width")
        #expect(LayoutWorkflowStep.openMainWindow(list: "hard-cases", selecting: nil, width: .default).words
                == "open the main window on hard-cases at its default width")
    }
}
