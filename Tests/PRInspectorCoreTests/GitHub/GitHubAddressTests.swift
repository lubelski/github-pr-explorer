import Foundation
import Testing
@testable import PRInspectorCore

/// The ways out to GitHub (Figma row F.12): each thing the app names has its address on
/// github.com, built from what the index holds, and a row's menu offers the opens and the copies
/// in F.12's order.
@Suite struct GitHubAddressTests {
    let now = MockWorld.now
    let ada = Person(login: "ada-park", displayName: "Ada Park")
    let sam = Person(login: "sam-rivera", displayName: "Sam Rivera")
    let api = Repository(fullName: "acme/api")!
    let security = Team(organization: "acme", slug: "security", members: [])

    func pullRequest(headBranch: String = "ada/address-form", files: [ChangedFile] = []) -> PullRequest {
        PullRequest(id: "PR_1", repository: api, number: 4826, title: "Move session refresh into the auth middleware",
                    author: ada, baseBranch: "main", headBranch: headBranch,
                    headCommitID: "0123456789abcdef0123456789abcdef01234567",
                    createdAt: now.addingTimeInterval(-3600), updatedAt: now, files: files,
                    provenance: .uniform(.mock, fetchedAt: now))
    }

    func row(_ pr: PullRequest) -> PullRequestTableRow {
        PullRequestTableRow(pullRequest: pr, states: pr.states(for: MockCast.viewer), now: now)
    }

    // MARK: Addresses

    @Test func aPullRequestItsChecksAndItsRepository() {
        let reference = PullRequestReference(repository: api, number: 4826)
        #expect(GitHubAddress.pullRequest(reference).absoluteString == "https://github.com/acme/api/pull/4826")
        #expect(GitHubAddress.checks(reference).absoluteString == "https://github.com/acme/api/pull/4826/checks")
        #expect(GitHubAddress.repository(api).absoluteString == "https://github.com/acme/api")
    }

    @Test func aBranchKeepsItsSlashesAndEncodesTheRest() {
        #expect(GitHubAddress.branch("main", in: api).absoluteString == "https://github.com/acme/api/tree/main")
        #expect(GitHubAddress.branch("ada/address-form", in: api).absoluteString
                == "https://github.com/acme/api/tree/ada/address-form")
        #expect(GitHubAddress.branch("fix #12 ?now", in: api).absoluteString
                == "https://github.com/acme/api/tree/fix%20%2312%20%3Fnow")
        #expect(GitHubAddress.branch("ünïcode", in: api).absoluteString == "https://github.com/acme/api/tree/%C3%BCn%C3%AFcode")
    }

    @Test func aPersonATeamAndABot() {
        #expect(GitHubAddress.person(ada).absoluteString == "https://github.com/ada-park")
        #expect(GitHubAddress.team(security).absoluteString == "https://github.com/orgs/acme/teams/security")
        #expect(GitHubAddress.person(MockCast.deployPreviewBot).absoluteString == "https://github.com/apps/deploy-preview-bot")
        let restBot = Person(login: "coverage-bot[bot]", displayName: "coverage-bot", isBot: true)
        #expect(GitHubAddress.person(restBot).absoluteString == "https://github.com/apps/coverage-bot",
                "GitHub's REST answers add [bot] to a bot's login, which its app's page leaves off")
        #expect(GitHubAddress.person(MockCast.agentOne).absoluteString == "https://github.com/example-agent-one",
                "an agent that writes pull requests is an account with a profile")
    }

    @Test func aLabelSearchesTheRepositorysOpenPullRequests() throws {
        let address = GitHubAddress.label("needs review", in: api)
        #expect(address.absoluteString == "https://github.com/acme/api/pulls?q=is:pr%20is:open%20label:%22needs%20review%22")
        let plus = try #require(URLComponents(url: GitHubAddress.label("c++ & more", in: api), resolvingAgainstBaseURL: false))
        #expect(plus.queryItems?.first { $0.name == "q" }?.value == "is:pr is:open label:\"c++ & more\"",
                "a plus or an ampersand in a label stays part of the label")
    }

    @Test func aFileAtTheHeadCommitOrItsPlaceInTheChanges() {
        let modified = ChangedFile(path: "src/auth/session refresh.ts", changeKind: .modified, additions: 3, deletions: 1, patch: nil)
        let removed = ChangedFile(path: "src/auth/legacy.ts", changeKind: .removed, additions: 0, deletions: 40, patch: nil)
        let pr = pullRequest(files: [modified, removed])
        #expect(GitHubAddress.file(modified, in: pr).absoluteString
                == "https://github.com/acme/api/blob/0123456789abcdef0123456789abcdef01234567/src/auth/session%20refresh.ts")
        #expect(GitHubAddress.file(removed, in: pr).absoluteString
                == "https://github.com/acme/api/pull/4826/files#" + GitHubAddress.diffAnchor("src/auth/legacy.ts"),
                "a removed file is not at the head commit")
    }

    @Test func aFilesAnchorIsTheSHA256OfItsPath() {
        // The SHA-256 of "README.md", worked out apart from the app: `printf README.md | shasum -a 256`.
        #expect(GitHubAddress.diffAnchor("README.md") == "diff-b335630551682c19a781afebcf4d07bf978fb1f8ac04c6bf87428ed5106870f5")
    }

    @Test func aRowCarriesEveryAddressItNames() {
        let pr = pullRequest()
        let addresses = row(pr).addresses
        #expect(addresses.pullRequest.absoluteString == "https://github.com/acme/api/pull/4826")
        #expect(addresses.repository.absoluteString == "https://github.com/acme/api")
        #expect(addresses.headBranch.absoluteString == "https://github.com/acme/api/tree/ada/address-form")
        #expect(addresses.baseBranch.absoluteString == "https://github.com/acme/api/tree/main")
        #expect(addresses.author.absoluteString == "https://github.com/ada-park")
        #expect(addresses.checks.absoluteString == "https://github.com/acme/api/pull/4826/checks")
        #expect(addresses.conversation.absoluteString == "https://github.com/acme/api/pull/4826")
        #expect(addresses.label("bug").absoluteString == "https://github.com/acme/api/pulls?q=is:pr%20is:open%20label:%22bug%22")
    }

    @Test func aReviewerLeadsToTheirProfileOrTheTeamsPage() {
        var pr = pullRequest()
        pr.reviewRequests = [ReviewRequest(reviewer: .person(sam), requestedAt: now), ReviewRequest(reviewer: .team(security), requestedAt: now)]
        let reviewers = PullRequestReviewer.of(pr)
        #expect(reviewers.map(\.address.absoluteString) == ["https://github.com/sam-rivera", "https://github.com/orgs/acme/teams/security"])
    }

    @Test func everyMockPullRequestHasAddressesThatForm() {
        for pr in MockWorld.standard.pullRequests + MockWorld.hardCases.pullRequests {
            let addresses = PullRequestAddresses(pr)
            for address in [addresses.pullRequest, addresses.repository, addresses.headBranch, addresses.baseBranch,
                            addresses.author, addresses.checks] {
                #expect(address.host == "github.com")
                #expect(address.scheme == "https")
            }
            for file in pr.files {
                #expect(GitHubAddress.file(file, in: pr).host == "github.com", "\(pr.reference) \(file.path)")
            }
        }
    }

    // MARK: The row's menu

    @Test func theMenuIsF12sOrder() {
        let sections = PullRequestRowMenuItem.sections(count: 1)
        #expect(sections.map { $0.map { $0.title(count: 1) } } == [
            ["Open in Window", "Open on GitHub"],
            ["Copy Link", "Copy Branch Name", "Copy Number"],
            ["Open Repository on GitHub", "Open Checks on GitHub", "Open Opener\u{2019}s Profile on GitHub"],
        ])
        #expect(PullRequestRowMenuItem.openInWindow.key == .return)
        #expect(PullRequestRowMenuItem.openOnGitHub.key == .commandReturn)
        #expect(PullRequestRowMenuItem.copy(.link).key == nil)
    }

    @Test func withSeveralTheMenuCountsThemAndLeavesOutWhatIsAboutOne() {
        let sections = PullRequestRowMenuItem.sections(count: 3)
        #expect(sections.map { $0.map { $0.title(count: 3) } } == [
            ["Open 3 in Windows", "Open 3 on GitHub"],
            ["Copy 3 Links", "Copy 3 Branch Names", "Copy 3 Numbers"],
        ])
        #expect(PullRequestRowMenuItem.sections(count: 0).isEmpty)
    }

    @Test func eachOpenOnGitHubOpensItsAddress() {
        let first = row(pullRequest())
        var other = pullRequest(headBranch: "sam/retry")
        other.id = "PR_2"
        other.number = 4830
        other.author = sam
        let second = row(other)
        #expect(PullRequestRowMenuItem.openOnGitHub.addresses([first, second])?.map(\.absoluteString)
                == ["https://github.com/acme/api/pull/4826", "https://github.com/acme/api/pull/4830"])
        #expect(PullRequestRowMenuItem.openRepository.addresses([first])?.map(\.absoluteString) == ["https://github.com/acme/api"])
        #expect(PullRequestRowMenuItem.openChecks.addresses([first])?.map(\.absoluteString)
                == ["https://github.com/acme/api/pull/4826/checks"])
        #expect(PullRequestRowMenuItem.openOpenersProfile.addresses([second])?.map(\.absoluteString) == ["https://github.com/sam-rivera"])
        #expect(PullRequestRowMenuItem.openInWindow.addresses([first]) == nil)
        #expect(PullRequestRowMenuItem.copy(.link).addresses([first]) == nil)
    }

    @Test func copiesAreOneToALine() {
        let first = row(pullRequest())
        var other = pullRequest(headBranch: "sam/retry")
        other.id = "PR_2"
        other.number = 4830
        let second = row(other)
        #expect(PullRequestCopyItem.link.text([first]) == "https://github.com/acme/api/pull/4826")
        #expect(PullRequestCopyItem.branchName.text([first, second]) == "ada/address-form\nsam/retry")
        #expect(PullRequestCopyItem.number.text([first, second]) == "4826\n4830")
    }
}
