import Foundation
import Testing
@testable import PRInspectorCore

/// Pins the shape of each case in the hard set, so a change to the generator cannot quietly
/// lose one. Each test checks the facts that make its case hard, not the status the app draws
/// from them.
@Suite struct HardCasesTests {
    let world = MockWorld.hardCases
    let day: TimeInterval = 86_400

    func pullRequest(_ hardCase: MockHardCase) throws -> PullRequest {
        try #require(world.index.pullRequest(hardCase.reference), "\(hardCase.rawValue) at \(hardCase.reference)")
    }

    func checks(_ pullRequest: PullRequest, _ state: CheckState) -> Int {
        pullRequest.checks.count { $0.state == state }
    }

    // MARK: The world

    @Test(arguments: MockHardCase.allCases)
    func everyCaseIsAnOpenPullRequest(hardCase: MockHardCase) throws {
        for reference in hardCase.references {
            let pullRequest = try #require(world.index.pullRequest(reference), "\(hardCase.rawValue) at \(reference)")
            #expect(pullRequest.state == .open, "\(reference)")
        }
    }

    @Test func casesHaveTheirOwnPullRequestsAndNames() {
        let references = MockHardCase.allCases.flatMap(\.references)
        #expect(Set(references).count == references.count)
        #expect(Set(MockHardCase.allCases.map(\.summary)).count == MockHardCase.allCases.count)
    }

    @Test func theHardCasesListHoldsEveryCaseAndNothingElse() {
        let context = FilterContext(viewer: world.viewer)
        let listed = Set(MockHardCases.list.filter.pullRequests(in: world.pullRequests, context: context).map(\.reference))
        #expect(listed == Set(MockHardCase.allCases.flatMap(\.references)))
    }

    @Test func aRepositoryWithThreeHundredOpenAndOneWithOne() {
        let open = world.pullRequests.filter { $0.state == .open }
        #expect(open.count { $0.repository == MockHardCases.crowdedRepository } == 300)
        #expect(open.filter { $0.repository == MockHardCases.lonelyRepository }.map(\.reference)
                == [MockHardCase.onlyOneInItsRepository.reference])
        #expect(world.repositories.contains(MockHardCases.crowdedRepository))
        #expect(world.repositories.contains(MockHardCases.lonelyRepository))
    }

    @Test func theCrowdedRepositoryHasFiveDigitNumbers() {
        let numbers = world.pullRequests.filter { $0.repository == MockHardCases.crowdedRepository }.map(\.number)
        #expect(numbers.allSatisfy { (10_000...99_999).contains($0) })
        #expect(Set(numbers).count == numbers.count)
    }

    @Test func twoBuildsEncodeToIdenticalJSON() throws {
        let encoder = PRInspectorJSON.encoder()
        let first = try encoder.encode(MockHardCases.build())
        #expect(first == (try encoder.encode(MockHardCases.build())))
        #expect(first == (try encoder.encode(MockWorld.hardCases)))
    }

    @Test func theStandardWorldHasNoneOfTheCases() {
        let standard = MockWorld.standard.index
        for hardCase in MockHardCase.allCases {
            #expect(standard.pullRequest(hardCase.reference)?.title != (try? pullRequest(hardCase))?.title, "\(hardCase.rawValue)")
        }
        #expect(!MockWorld.standard.repositories.contains(MockHardCases.crowdedRepository))
    }

    @Test func everyNameIsAPlaceholder() {
        let owners: Set<String> = ["acme", "globex"]
        #expect(Set(world.repositories.map(\.owner)) == owners)
        #expect(world.teams.allSatisfy { $0.organization == "acme" })
        let known = Set(world.people.map(\.login))
        for pr in world.pullRequests {
            var accounts = [pr.author] + pr.assignees + pr.reviews.map(\.reviewer) + pr.commits.map(\.author)
            accounts += pr.timeline.map(\.actor) + pr.comments.map(\.author) + pr.reviewThreads.flatMap { $0.comments.map(\.author) }
            for account in accounts {
                #expect(known.contains(account.login), "\(account.login) in \(pr.reference)")
            }
            let text = pr.body + pr.comments.map(\.body).joined() + pr.timeline.map(\.summary).joined()
            for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "(" || $0 == ")" }) where word.contains("https://") {
                #expect(word.contains(".acme.example"), "\(word) in \(pr.reference)")
            }
        }
    }

    @Test func everyPatchParsesAndMatchesItsCounts() throws {
        for pr in world.pullRequests where MockHardCase.allCases.contains(where: { $0.references.contains(pr.reference) }) {
            for file in pr.files {
                guard let text = file.patch else {
                    #expect(file.isBinary, "\(pr.reference) \(file.path) has no patch")
                    continue
                }
                let patch = try PatchParser.parse(text)
                #expect(patch.additions == file.additions, "\(pr.reference) \(file.path)")
                #expect(patch.deletions == file.deletions, "\(pr.reference) \(file.path)")
            }
            #expect(pr.additions == pr.files.reduce(0) { $0 + $1.additions }, "\(pr.reference)")
            #expect(pr.deletions == pr.files.reduce(0) { $0 + $1.deletions }, "\(pr.reference)")
        }
    }

    @Test func timesAreInOrder() {
        for pr in world.pullRequests {
            #expect(pr.createdAt <= pr.updatedAt, "\(pr.reference)")
            #expect(pr.updatedAt <= world.now, "\(pr.reference)")
            let times = pr.timeline.map(\.occurredAt)
            #expect(times == times.sorted(), "\(pr.reference)")
            #expect(pr.commits.allSatisfy { $0.authoredAt <= world.now }, "\(pr.reference)")
            for check in pr.checks {
                if let started = check.startedAt, let finished = check.finishedAt { #expect(started <= finished, "\(pr.reference) \(check.name)") }
                #expect((check.finishedAt ?? world.now) <= world.now, "\(pr.reference) \(check.name)")
            }
            #expect(pr.headCommitID == pr.commits.last?.id, "\(pr.reference)")
        }
    }

    @Test func currentThreadsQuoteTheLineTheyPointAt() throws {
        for pr in world.pullRequests {
            for thread in pr.reviewThreads where !thread.isOutdated {
                let file = try #require(pr.files.first { $0.path == thread.path }, "\(pr.reference) \(thread.path)")
                #expect(file.parsedPatch?.line(number: thread.line, side: thread.side)?.text == thread.quotedLine,
                        "\(pr.reference) \(thread.path):\(thread.line)")
            }
        }
    }

    // MARK: Each case

    @Test func manyReviewers() throws {
        let pr = try pullRequest(.manyReviewers)
        var people = Set<String>()
        var teams = Set<String>()
        for request in pr.reviewRequests {
            switch request.reviewer {
            case .person(let person): people.insert(person.login)
            case .team(let team): teams.insert(team.handle)
            }
        }
        #expect(people.count == 12)
        #expect(teams.count == 6)
        let reviewed = Set(pr.reviews.map(\.reviewer.login))
        #expect(reviewed.count == 1 && pr.reviews.allSatisfy { $0.state == .commented })
        #expect(people.union(reviewed).count == 13)
        #expect(pr.reviewDecision == .reviewRequired)
        let asked = try #require(pr.timeline.first { $0.kind == .reviewRequested })
        #expect(asked.summary.contains("Eli Brandt"))
    }

    @Test func draftWithConflictsAndFailedChecks() throws {
        let pr = try pullRequest(.draftWithConflictsAndFailedChecks)
        #expect(pr.isDraft)
        #expect(pr.mergeState.mergeability == .conflicting)
        #expect(checks(pr, .failed) == 3)
        #expect(pr.checks.allSatisfy { $0.state.isFinished })
        // All three show at once, none chosen over another.
        let states = pr.states(for: world.viewer)
        #expect(states.status == .draft && states.merge == .conflicts && states.checks.failed == 3)
    }

    @Test func approvedWithFailedCheck() throws {
        let pr = try pullRequest(.approvedWithFailedCheck)
        #expect(!pr.isDraft)
        #expect(pr.reviewDecision == .approved)
        #expect(pr.reviewRequests.isEmpty)
        #expect(pr.checks.contains { $0.isRequired && $0.state == .failed })
    }

    @Test func repeatedEditsInTestsAndDocs() throws {
        let pr = try pullRequest(.repeatedEditsInTestsAndDocs)
        #expect(pr.files.count == 97)
        let kinds = FileKinds.standard
        #expect(pr.files.allSatisfy { ["tests", "docs"].contains(kinds.kind(of: $0.path).id) })
        #expect(pr.files.contains { kinds.kind(of: $0.path).id == "tests" })
        #expect(pr.files.contains { kinds.kind(of: $0.path).id == "docs" })
        // Most files carry one of three identical patches.
        let sameEdits = Dictionary(grouping: pr.files.compactMap(\.patch), by: { $0 }).values.map(\.count).sorted(by: >)
        #expect(sameEdits.prefix(3) == [70, 14, 8])
    }

    @Test func lastPushedLongAgo() throws {
        let pr = try pullRequest(.lastPushedLongAgo)
        let pushed = try #require(pr.timeline.filter { $0.kind == .pushedCommits || $0.kind == .forcePushed }.map(\.occurredAt).max())
        #expect(pushed == world.now.addingTimeInterval(-26 * day))
        #expect(pr.commits.allSatisfy { $0.authoredAt <= pushed })
        #expect(pr.checks.contains { $0.isRequired && $0.state == .failed })
        #expect(pr.checks.allSatisfy { ($0.startedAt ?? pushed) >= pushed && ($0.finishedAt ?? .distantFuture) < pushed.addingTimeInterval(day) })
    }

    @Test func openTenMonths() throws {
        let pr = try pullRequest(.openTenMonths)
        let age = world.now.timeIntervalSince(pr.createdAt)
        #expect((295 * day...315 * day).contains(age))
        #expect(pr.comments.count == 136)
        #expect(Set(pr.comments.map(\.author.login)).count >= 10)
    }

    @Test func listWrappedInFunction() throws {
        let pr = try pullRequest(.listWrappedInFunction)
        let file = try #require(pr.files.first { $0.path == "api/routes/index.ts" })
        let patch = try #require(file.parsedPatch)
        let removed = patch.lines.filter { $0.kind == .removed }.map { $0.text.trimmingCharacters(in: .whitespaces) }
        var added = patch.lines.filter { $0.kind == .added }.map { $0.text.trimmingCharacters(in: .whitespaces) }
        var unmatched = 0
        for line in removed {
            if let index = added.firstIndex(of: line) { added.remove(at: index) } else { unmatched += 1 }
        }
        unmatched += added.count
        #expect(file.additions + file.deletions == 24)
        // 24 changed lines, 4 once whitespace is ignored: the wrapper's lines.
        #expect(unmatched == 4)
    }

    @Test func longBranchIntoOtherTarget() throws {
        let pr = try pullRequest(.longBranchIntoOtherTarget)
        #expect(pr.headBranch.count > 100)
        #expect(pr.baseBranch != "main")
    }

    @Test func veryLongTitle() throws {
        let pr = try pullRequest(.veryLongTitle)
        #expect(pr.title.count >= 240)
        #expect((pr.title.split(separator: " ").map(\.count).max() ?? 0) > 100)
    }

    @Test func manyLabels() throws {
        let pr = try pullRequest(.manyLabels)
        #expect(pr.labels.count == 16)
        #expect(pr.labels.contains { $0.name.count >= 25 })
        #expect(Set(pr.labels.map(\.color)).count >= 8)
    }

    @Test func dozensOfFailedChecks() throws {
        let pr = try pullRequest(.dozensOfFailedChecks)
        #expect(pr.checks.count == 52)
        #expect(checks(pr, .failed) == 31)
        #expect(checks(pr, .running) >= 10)
        #expect(checks(pr, .passed) >= 1)
    }

    @Test func hundredsOfFiles() throws {
        let pr = try pullRequest(.hundredsOfFiles)
        #expect(pr.files.count == 412)
        #expect(Set(pr.files.map(\.path)).count == 412)
    }

    @Test func emptyDescription() throws {
        #expect(try pullRequest(.emptyDescription).body.isEmpty)
    }

    @Test func descriptionIsOneTable() throws {
        let lines = try pullRequest(.descriptionIsOneTable).body.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 42)
        #expect(lines.allSatisfy { $0.hasPrefix("|") && $0.hasSuffix("|") })
        #expect(lines.allSatisfy { $0.count { $0 == "|" } == 9 })
    }

    @Test func botAuthor() throws {
        let pr = try pullRequest(.botAuthor)
        #expect(pr.author.isBot)
        #expect(!MockCast.everyone.contains(pr.author))
    }

    @Test func stacked() throws {
        let parts = try MockHardCase.stacked.references.map { try #require(world.index.pullRequest($0)) }
        #expect(parts.count == 3)
        #expect(parts[0].baseBranch == "main")
        for position in 1..<parts.count {
            #expect(parts[position].baseBranch == parts[position - 1].headBranch)
        }
        #expect(MockHardCase.stacked.reference == parts[2].reference)
    }

    @Test func onlyOneInItsRepository() throws {
        let pr = try pullRequest(.onlyOneInItsRepository)
        #expect(pr.repository == MockHardCases.lonelyRepository)
        #expect(world.pullRequests.count { $0.repository == pr.repository } == 1)
    }
}
