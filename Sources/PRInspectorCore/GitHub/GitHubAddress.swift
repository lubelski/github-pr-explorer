import CryptoKit
import Foundation

// The ways out to GitHub (Figma row F.12): the address on github.com of each thing the app
// names, built from what the index already holds. Nothing here calls the network. The app hands
// an address to the system to open (`GitHubOpener` in the app), which is not a network call of
// its own.
//
// What the index does not hold, and so what these addresses cannot know:
// - A host. The sync reads github.com only (`GitHubAPIClient`), and the index records no host,
//   so every address is on github.com. GitHub Enterprise would need the host in the index.
// - The repository a pull request's branch was pushed to. The index keeps the branch's name and
//   not its repository, so a branch's address is in the pull request's own repository. For a
//   branch pushed to a fork, that page does not exist.

/// Addresses on github.com.
public enum GitHubAddress {
    /// The only host the sync reads.
    public static let host = "github.com"

    /// The pull request's page, where its conversation is: `https://github.com/acme/api/pull/4826`.
    public static func pullRequest(_ reference: PullRequestReference) -> URL {
        url(reference.repository, ["pull", String(reference.number)])
    }

    /// Its checks: `https://github.com/acme/api/pull/4826/checks`.
    public static func checks(_ reference: PullRequestReference) -> URL {
        url(reference.repository, ["pull", String(reference.number), "checks"])
    }

    /// Its commits: `https://github.com/acme/api/pull/4826/commits`.
    public static func commits(_ reference: PullRequestReference) -> URL {
        url(reference.repository, ["pull", String(reference.number), "commits"])
    }

    /// One of its commits, with that commit's changes:
    /// `https://github.com/acme/api/pull/4826/commits/<full hash>`.
    public static func commit(_ id: String, in reference: PullRequestReference) -> URL {
        url(reference.repository, ["pull", String(reference.number), "commits", id])
    }

    /// An issue: `https://github.com/acme/api/issues/4790`. GitHub sends an issue's address on to
    /// the pull request when the number is one.
    public static func issue(_ number: Int, in repository: Repository) -> URL {
        url(repository, ["issues", String(number)])
    }

    /// The repository's page: `https://github.com/acme/api`.
    public static func repository(_ repository: Repository) -> URL {
        url(repository, [])
    }

    /// A branch's files: `https://github.com/acme/api/tree/ada/address-form`. The slashes in a
    /// branch's name stay slashes, as GitHub writes them.
    public static func branch(_ name: String, in repository: Repository) -> URL {
        url(repository, ["tree"] + name.split(separator: "/", omittingEmptySubsequences: false).map(String.init))
    }

    /// A person's profile, `https://github.com/ada-park`. A bot has no profile of its own: its
    /// address is its app's page, `https://github.com/apps/deploy-preview-bot`, with the
    /// `[bot]` that GitHub's REST answers add to its login left off.
    public static func person(_ person: Person) -> URL {
        guard person.isBot else { return url([person.login]) }
        let suffix = "[bot]"
        let name = person.login.hasSuffix(suffix) ? String(person.login.dropLast(suffix.count)) : person.login
        return url(["apps", name])
    }

    /// A team's page: `https://github.com/orgs/acme/teams/security`.
    public static func team(_ team: Team) -> URL {
        url(["orgs", team.organization, "teams", team.slug])
    }

    /// The repository's open pull requests with the label, as GitHub's own link from a label
    /// searches: `https://github.com/acme/api/pulls?q=is:pr is:open label:"needs review"`.
    public static func label(_ name: String, in repository: Repository) -> URL {
        url(repository, ["pulls"], query: "is:pr is:open label:\"\(name)\"")
    }

    /// A file as it is at the pull request's head commit:
    /// `https://github.com/acme/api/blob/<commit>/src/auth/session.ts`. A file the pull request
    /// removes is not there at that commit, so its address is its place in the pull request's
    /// changes: `https://github.com/acme/api/pull/4826/files#diff-<SHA-256 of its path>`, the
    /// anchor GitHub gives each file there.
    public static func file(_ file: ChangedFile, in pullRequest: PullRequest) -> URL {
        if file.changeKind == .removed || pullRequest.headCommitID.isEmpty {
            return url(pullRequest.repository, ["pull", String(pullRequest.number), "files"], fragment: diffAnchor(file.path))
        }
        return url(pullRequest.repository, ["blob", pullRequest.headCommitID] + file.path.split(separator: "/").map(String.init))
    }

    /// `diff-` and the SHA-256 of the path in lowercase hex: GitHub's anchor for a file in a pull
    /// request's changes.
    public static func diffAnchor(_ path: String) -> String {
        "diff-" + SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Building

    /// What a path's part may hold as it is: what a path allows, less the slash between parts.
    private static let segmentAllowed: CharacterSet = {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        return allowed
    }()

    /// What a query's value may hold as it is: what a query allows, less the characters that
    /// part it or that a server reads as a space.
    private static let queryValueAllowed: CharacterSet = {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        return allowed
    }()

    private static func url(_ repository: Repository, _ rest: [String], query: String? = nil, fragment: String? = nil) -> URL {
        url([repository.owner, repository.name] + rest, query: query, fragment: fragment)
    }

    private static func url(_ segments: [String], query: String? = nil, fragment: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = "/" + segments
            .map { $0.addingPercentEncoding(withAllowedCharacters: segmentAllowed) ?? $0 }
            .joined(separator: "/")
        if let query {
            components.percentEncodedQuery = "q=" + (query.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? query)
        }
        components.fragment = fragment
        // Every part is encoded above, so the address always forms.
        return components.url ?? URL(string: "https://\(host)")!
    }
}

/// Where on GitHub each thing a pull request's row or window names leads (Figma row F.12).
public struct PullRequestAddresses: Sendable, Hashable {
    /// The number, Copy Link and Open on GitHub.
    public var pullRequest: URL
    /// The repository's name.
    public var repository: URL
    /// The branch's name. In the pull request's repository, since the index does not say which
    /// repository the branch was pushed to.
    public var headBranch: URL
    /// The target branch's name.
    public var baseBranch: URL
    /// The author's face and login.
    public var author: URL
    /// The checks' counts.
    public var checks: URL
    /// The comment count: the conversation, which is the pull request's own page.
    public var conversation: URL
    /// Its commits, for the Commits lens.
    public var commits: URL
    /// The pull request, for a commit's address.
    public var reference: PullRequestReference
    /// For a label's address.
    public var repositoryName: Repository

    public init(_ pr: PullRequest) {
        let reference = pr.reference
        pullRequest = GitHubAddress.pullRequest(reference)
        repository = GitHubAddress.repository(pr.repository)
        headBranch = GitHubAddress.branch(pr.headBranch, in: pr.repository)
        baseBranch = GitHubAddress.branch(pr.baseBranch, in: pr.repository)
        author = GitHubAddress.person(pr.author)
        checks = GitHubAddress.checks(reference)
        conversation = GitHubAddress.pullRequest(reference)
        commits = GitHubAddress.commits(reference)
        self.reference = reference
        repositoryName = pr.repository
    }

    /// The repository's open pull requests with the label.
    public func label(_ name: String) -> URL {
        GitHubAddress.label(name, in: repositoryName)
    }

    /// One of its commits, by its full hash.
    public func commit(_ id: String) -> URL {
        GitHubAddress.commit(id, in: reference)
    }
}
