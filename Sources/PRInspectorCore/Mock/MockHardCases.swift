import Foundation

/// One case of the hard set, `MockWorld.hardCases`: a shape of pull request that has broken a
/// layout, or is likely to. Most come from real pull requests that the inspector round's
/// designs were drawn against, rebuilt with placeholder names. No name in them is real.
///
/// The raw value names the case in render states, such as `hard-many-reviewers-main-least`.
public enum MockHardCase: String, CaseIterable, Sendable, Identifiable {
    /// 13 people and 6 teams asked to review: 12 people still waiting, and one who has
    /// commented.
    case manyReviewers = "many-reviewers"
    /// A draft with merge conflicts and three failed checks at once.
    case draftWithConflictsAndFailedChecks = "draft-conflicts-failed-checks"
    /// Approved, with a required check failed.
    case approvedWithFailedCheck = "approved-check-failed"
    /// 97 changed files, every one a test or a doc, most of them one of three identical edits.
    case repeatedEditsInTestsAndDocs = "repeated-edits-tests-and-docs"
    /// A branch last pushed 26 days ago, its checks still failing.
    case lastPushedLongAgo = "last-pushed-long-ago"
    /// Open for ten months, with 136 comments.
    case openTenMonths = "open-ten-months"
    /// A list wrapped in a function, so most of each removed and added pair differs only by
    /// indent: 24 changed lines, 4 once whitespace is ignored.
    case listWrappedInFunction = "list-wrapped-in-function"
    /// A branch name over 100 characters, into a target branch that is not the default.
    case longBranchIntoOtherTarget = "long-branch-other-target"
    /// A title of about 250 characters, with a name in it over 100 characters long.
    case veryLongTitle = "very-long-title"
    /// 16 labels, some of them long.
    case manyLabels = "many-labels"
    /// 52 checks: 31 failed, 17 still running and 4 passed.
    case dozensOfFailedChecks = "dozens-of-failed-checks"
    /// 412 changed files.
    case hundredsOfFiles = "hundreds-of-files"
    /// No description at all.
    case emptyDescription = "empty-description"
    /// A description that is one table, 8 columns by 40 rows.
    case descriptionIsOneTable = "description-one-table"
    /// Written by a bot.
    case botAuthor = "bot-author"
    /// The top of a stack of three, each based on the branch of the one below it.
    case stacked = "stacked"
    /// The only open pull request in its repository, in a world where another repository has
    /// 300.
    case onlyOneInItsRepository = "only-one-in-repository"

    public var id: String { rawValue }

    /// The pull request that shows the case.
    public var reference: PullRequestReference {
        references[references.count - 1]
    }

    /// Every pull request the case is made of: one, or for `stacked` the stack from the bottom.
    public var references: [PullRequestReference] {
        let api = MockCast.api, web = MockCast.web, infra = MockCast.infra, docs = MockCast.docs
        func at(_ repository: Repository, _ number: Int) -> [PullRequestReference] {
            [PullRequestReference(repository: repository, number: number)]
        }
        return switch self {
        case .manyReviewers: at(web, 2210)
        case .draftWithConflictsAndFailedChecks: at(api, 5120)
        case .approvedWithFailedCheck: at(api, 5133)
        case .repeatedEditsInTestsAndDocs: at(api, 5141)
        case .lastPushedLongAgo: at(infra, 702)
        case .openTenMonths: at(api, 4402)
        case .listWrappedInFunction: at(api, 5150)
        case .longBranchIntoOtherTarget: at(web, 2224)
        case .veryLongTitle: at(web, 2231)
        case .manyLabels: at(infra, 710)
        case .dozensOfFailedChecks: at(web, 2238)
        case .hundredsOfFiles: at(web, 2240)
        case .emptyDescription: at(docs, 301)
        case .descriptionIsOneTable: at(infra, 715)
        case .botAuthor: at(web, 2245)
        case .stacked: [88, 89, 90].map { PullRequestReference(repository: MockCast.globexBilling, number: $0) }
        case .onlyOneInItsRepository: at(MockHardCases.lonelyRepository, 14)
        }
    }

    /// One line on what makes the case hard.
    public var summary: String {
        switch self {
        case .manyReviewers: "13 people and 6 teams asked to review"
        case .draftWithConflictsAndFailedChecks: "A draft with merge conflicts and failed checks"
        case .approvedWithFailedCheck: "Approved, with a failed check"
        case .repeatedEditsInTestsAndDocs: "97 files, all tests and docs, mostly the same few edits"
        case .lastPushedLongAgo: "Last pushed 26 days ago, checks still failing"
        case .openTenMonths: "Open for ten months, with 136 comments"
        case .listWrappedInFunction: "A list wrapped in a function: changed lines that differ only by indent"
        case .longBranchIntoOtherTarget: "A long branch name into a target that is not the default"
        case .veryLongTitle: "A very long title with a name too long to break"
        case .manyLabels: "16 labels"
        case .dozensOfFailedChecks: "52 checks: 31 failed, 17 running, 4 passed"
        case .hundredsOfFiles: "412 changed files"
        case .emptyDescription: "An empty description"
        case .descriptionIsOneTable: "A description that is one huge table"
        case .botAuthor: "Written by a bot"
        case .stacked: "A stack of three dependent pull requests"
        case .onlyOneInItsRepository: "The only open pull request in its repository"
        }
    }
}

/// Builds the hard set's world. Its people, bots and teams are the standard world's, with a
/// dependency bot and four more teams; its repositories are the standard world's, with one of
/// 300 open pull requests and one of a single one.
public enum MockHardCases {
    /// A repository with 300 open pull requests, none of them a hard case.
    public static let crowdedRepository = Repository(owner: "acme", name: "platform")
    public static let crowdedOpenCount = 300
    /// A repository with one open pull request, `MockHardCase.onlyOneInItsRepository`.
    public static let lonelyRepository = Repository(owner: "acme", name: "status-page")

    /// "Hard cases": every pull request of the hard set but the crowded repository's, so a
    /// window can show the cases together.
    public static let list = SavedFilter(
        id: "hard-cases", name: "Hard cases",
        filter: PullRequestFilter([FilterCondition(field: .repository, .isNot, values: [crowdedRepository.fullName])]),
        description: "Pull requests shaped to break a layout")

    /// A bot that opens dependency updates.
    public static let dependencyBot = Person(login: "deps-update-bot", displayName: "deps-update-bot", isBot: true)

    /// The standard world's two teams and four more, so a pull request can ask six.
    public static let teams: [Team] = {
        func members(_ logins: [String]) -> [Person] { logins.compactMap(MockCast.person(login:)) }
        return MockCast.teams + [
            Team(organization: "acme", slug: "design-systems", members: members(["hana-ito", "ivo-petrov", "june-calder"])),
            Team(organization: "acme", slug: "accessibility", members: members(["kit-ramsey", "lior-segal"])),
            Team(organization: "acme", slug: "frontend-infrastructure", members: members(["nell-okoro", "omar-haddad", "pia-sorensen"])),
            Team(organization: "acme", slug: "localization", members: members(["quinn-abara", "rio-tanaka"])),
        ]
    }()

    /// Every repository in the hard set's world.
    public static let repositories = MockCast.allRepositories + [crowdedRepository, lonelyRepository]

    /// The world: the hard cases, then the crowded repository's 300, most recently updated first.
    static func build() -> MockWorld {
        let now = MockWorld.now
        let viewer = MockCast.viewer
        let factory = MockPullRequestFactory(now: now, viewer: viewer)
        let cases = specs(now: now)
        var usedTitles = Set(cases.map(\.title))
        let crowd = crowdSpecs(now: now, usedTitles: &usedTitles)
        let pullRequests = (cases + crowd).map(factory.make)
        let index = InMemoryPullRequestIndex(pullRequests: pullRequests, viewer: viewer)
        return MockWorld(
            now: now,
            viewer: viewer,
            people: MockCast.everyone + [dependencyBot],
            teams: teams,
            repositories: repositories,
            codeOwners: repositories.map { MockWorld.RepositoryCodeOwners(repository: $0, rules: MockCast.codeOwnerRules(for: $0)) },
            pullRequests: index.allPullRequests
        )
    }

    // MARK: The cases

    static func specs(now: Date) -> [MockPullRequestSpec] {
        let ada = MockCast.adaPark, sam = MockCast.samRivera, jo = MockCast.joLindqvist, max = MockCast.maxChen
        let lena = MockCast.lenaOkafor, tomas = MockCast.tomasReyes, mira = MockCast.miraHolm, kai = MockCast.kaiDuarte
        func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        func occasional(_ login: String) -> Person { MockCast.person(login: login)! }
        func spec(_ hardCase: MockHardCase, _ title: String, by author: Person, _ scenario: MockScenario) -> MockPullRequestSpec {
            MockPullRequestSpec(repository: hardCase.reference.repository, number: hardCase.reference.number,
                                title: title, author: author, scenario: scenario)
        }
        var specs: [MockPullRequestSpec] = []

        // 13 people and 6 teams asked to review: 12 people waiting, one who has commented.
        var manyReviewers = spec(.manyReviewers, "Move the settings pages to the shared form components", by: sam, .waitingOnReviewers)
        manyReviewers.body = """
            Every settings page builds its own inputs. This moves them to the shared form components, so labels, errors and focus rings match everywhere.

            Each team owns some of these pages, so everyone who owns one is asked. Look at your own pages and approve when they look right.
            """
        manyReviewers.createdAt = daysAgo(6)
        manyReviewers.area = MockVocabulary.web.areas[5]
        manyReviewers.reviewPlan = MockReviewPlan(
            commentedBy: [occasional("eli-brandt")],
            pendingPeople: [ada, jo, max, lena, tomas, mira, kai, MockCast.robinQuill]
                + ["avery-stone", "bea-lund", "cal-mercer", "dana-voss"].map(occasional),
            pendingTeams: teams,
            commentersWereAsked: true)
        specs.append(manyReviewers)

        // A draft with merge conflicts and failed checks at once.
        var draft = spec(.draftWithConflictsAndFailedChecks, "Split the session store by region", by: kai, .draft)
        draft.body = "Not ready. The store is split, but the migration that moves existing sessions is still missing, and main has moved on under it."
        draft.createdAt = daysAgo(12)
        draft.area = MockVocabulary.api.areas[0]
        draft.hasMergeConflicts = true
        draft.failedCheckCount = 3
        specs.append(draft)

        // Approved, with a required check failed.
        var approved = spec(.approvedWithFailedCheck, "Add idempotency keys to the invoice endpoint", by: lena, .requiredCheckFailed)
        approved.body = "A retried request creates a second invoice today. With an `Idempotency-Key` header the second request returns the first invoice."
        approved.createdAt = daysAgo(2.5)
        approved.files = [
            MockFileSpec(path: "billing/invoices.ts", additions: 64, deletions: 9),
            MockFileSpec(path: "billing/idempotency.ts", changeKind: .added, additions: 48),
            MockFileSpec(path: "billing/invoices.test.ts", additions: 71, deletions: 0),
        ]
        approved.reviewPlan = MockReviewPlan(approvedBy: [tomas, ada])
        approved.threads = [.resolved]
        specs.append(approved)

        // 97 files, all tests and docs, most of them the same few edits.
        var repeated = spec(.repeatedEditsInTestsAndDocs, "Rename createTestUser to makeTestAccount in every test and guide", by: jo, .waitingOnReviewers)
        repeated.body = "A test account is not always a user, so the helper's name was wrong. This renames it everywhere it is used: in the tests, in the fixtures, and in the testing guides.\n\nNo behavior changes."
        repeated.createdAt = daysAgo(1.4)
        repeated.files = repeatedEditFiles()
        repeated.commitCount = 2
        repeated.labels = ["refactor"]
        specs.append(repeated)

        // A branch last pushed 26 days ago, its checks still failing.
        var stale = spec(.lastPushedLongAgo, "Move the backup job to the new scheduler", by: tomas, .requiredCheckFailed)
        stale.body = "The backup job still runs from the old cron host. This moves it to the scheduler, with the same 02:00 start."
        stale.createdAt = daysAgo(31)
        stale.lastPushedAt = daysAgo(26)
        stale.area = MockVocabulary.infra.areas[5]
        stale.commitCount = 5
        stale.pushCount = 3
        specs.append(stale)

        // Open for ten months, with 136 comments.
        var long = spec(.openTenMonths, "Replace the job queue with a durable workflow engine", by: max, .changesRequested)
        long.body = """
            The job queue loses work when a worker dies between taking a job and finishing it. A workflow engine keeps each step's result, so a step that fails is retried from where it stopped.

            This is a large change and it has been open a long time. The discussion below covers the choice of engine, the migration order, and what happens to jobs in flight on the day it ships.

            - [x] Engine running beside the queue
            - [x] Invoices and exports moved
            - [ ] Webhooks moved
            - [ ] Old queue removed
            """
        long.createdAt = daysAgo(304)
        long.area = MockVocabulary.api.areas[5]
        long.commitCount = 38
        long.pushCount = 21
        long.labels = ["refactor", "performance"]
        long.conversationCommentCount = 136
        specs.append(long)

        // A list wrapped in a function.
        var wrapped = spec(.listWrappedInFunction, "Build the route table from a function so tests can pass their own handlers", by: ada, .waitingOnReviewers)
        wrapped.body = "The route table was a constant, so a test could not swap a handler. It is a function now. Hide whitespace to see how little changed."
        wrapped.createdAt = daysAgo(0.9)
        wrapped.files = [
            handWritten("api/routes/index.ts", hunks: [PatchWriter.Hunk(oldStart: 1, text: routeTableBefore)]),
            handWritten("api/server.ts", hunks: [
                PatchWriter.Hunk(oldStart: 3, lines: [
                    " import { router } from \"./router\";",
                    "-import { routes } from \"./routes\";",
                    "+import { buildRoutes } from \"./routes\";",
                    "+import * as handlers from \"./routes/handlers\";",
                ]),
                PatchWriter.Hunk(oldStart: 14, section: "const app = createApp();", lines: [
                    " app.use(json());",
                    "-app.use(router(routes));",
                    "+app.use(router(buildRoutes(handlers)));",
                    " ",
                ]),
            ]),
            MockFileSpec(path: "api/routes/index.test.ts", changeKind: .added, additions: 34),
        ]
        wrapped.labels = ["refactor"]
        specs.append(wrapped)

        // A long branch name, into a target branch that is not the default.
        var branch = spec(.longBranchIntoOtherTarget, "Keep the plan picker's annual price visible on narrow screens", by: mira, .readyToMerge)
        branch.body = "On a narrow window the plan picker cut off the annual price. It now wraps under the monthly one. For the December release branch; main has the same fix."
        branch.createdAt = daysAgo(3)
        branch.headBranch = "mira-holm/billing-2291-keep-the-plan-pickers-annual-price-visible-on-narrow-screens-and-in-the-compact-layout"
        branch.baseBranch = "release/2026.12"
        branch.area = MockVocabulary.web.areas[1]
        specs.append(branch)

        // A very long title, with a name in it too long to break.
        var title = spec(.veryLongTitle,
                         "Stop InvoiceLineItemTaxAdjustmentReconciliationScheduler.reconcilePendingAdjustmentsForClosedBillingPeriods from timing out when an account has more than ten thousand open line items, by paging through them and committing each page on its own",
                         by: lena, .checksRunning(minutes: 8))
        title.createdAt = daysAgo(4)
        title.area = MockVocabulary.web.areas[1]
        specs.append(title)

        // Many labels.
        var labels = spec(.manyLabels, "Put the internal load balancers behind the new network policy", by: kai, .waitingOnReviewers)
        labels.body = "The internal load balancers still accept traffic from every subnet. This puts them behind the network policy the rest of production uses."
        labels.createdAt = daysAgo(5)
        labels.area = MockVocabulary.infra.areas[1]
        labels.labels = [
            "infra", "security", "performance", "area/networking", "area/load-balancing", "area/observability",
            "kind/cleanup", "priority/important-soon", "needs-qa", "backport", "size/XL", "team/platform-reliability",
            "do-not-merge/hold", "release-note-required", "triage/accepted", "dependencies",
        ]
        specs.append(labels)

        // Dozens of failed checks.
        var failing = spec(.dozensOfFailedChecks, "Upgrade the test runner to the next major version", by: jo, .checksRunning(minutes: 6))
        failing.body = "The new runner changes how fake timers work, which most of the failures below come from. Pushed to see the whole list; fixes follow."
        failing.createdAt = daysAgo(1.1)
        failing.files = [
            MockFileSpec(path: "package.json", additions: 2, deletions: 2),
            MockFileSpec(path: "package-lock.json", additions: 214, deletions: 188),
            MockFileSpec(path: "vitest.config.ts", additions: 6, deletions: 3),
        ]
        failing.checks = manyChecks()
        failing.failedCheckCount = 31
        failing.labels = ["dependencies"]
        specs.append(failing)

        // Hundreds of changed files.
        var hundreds = spec(.hundredsOfFiles, "Import every component from the shared UI package", by: mira, .waitingOnReviewers)
        hundreds.body = "Components moved to `@acme/ui` last month. This changes every import that still points at the old folder. Nothing else changes."
        hundreds.createdAt = daysAgo(2)
        hundreds.files = hundredsOfFiles()
        hundreds.commitCount = 1
        hundreds.labels = ["refactor", "ui"]
        specs.append(hundreds)

        // An empty description.
        var empty = spec(.emptyDescription, "Fix the anchor links in the API reference", by: sam, .readyToMerge)
        empty.body = ""
        empty.createdAt = daysAgo(0.6)
        empty.files = [
            MockFileSpec(path: "docs/api/sessions.md", additions: 4, deletions: 4),
            MockFileSpec(path: "docs/api/webhooks.md", additions: 3, deletions: 3),
        ]
        specs.append(empty)

        // A description that is one huge table.
        var table = spec(.descriptionIsOneTable, "Raise the connection limits for every service in production", by: tomas, .waitingOnReviewers)
        table.body = oneHugeTable()
        table.createdAt = daysAgo(2.2)
        table.area = MockVocabulary.infra.areas[0]
        specs.append(table)

        // Written by a bot.
        var bot = spec(.botAuthor, "Bump the test-tooling group with 7 updates", by: dependencyBot, .readyToMerge)
        bot.body = """
            Bumps the test-tooling group with 7 updates:

            | Package | From | To |
            |---|---|---|
            | @acme/test-utils | 3.4.1 | 3.6.0 |
            | @acme/fixture-loader | 1.9.0 | 2.0.2 |
            | @acme/snapshot-diff | 0.12.3 | 0.13.0 |
            | @acme/mock-clock | 2.1.0 | 2.1.4 |
            | @acme/render-harness | 5.0.0 | 5.2.1 |
            | @acme/a11y-checks | 1.3.2 | 1.4.0 |
            | @acme/coverage-report | 4.8.0 | 4.8.3 |

            This pull request was opened by deps-update-bot. It will rebase itself while no one else pushes to it.
            """
        bot.createdAt = daysAgo(0.7)
        bot.files = [
            MockFileSpec(path: "package.json", additions: 7, deletions: 7),
            MockFileSpec(path: "package-lock.json", additions: 96, deletions: 81),
        ]
        bot.labels = ["dependencies"]
        specs.append(bot)

        // A stack of three, each based on the branch below it.
        let stack = MockHardCase.stacked.references
        let stackBranches = ["ada-park/ledger-1-entry-schema", "ada-park/ledger-2-charger-writes", "ada-park/ledger-3-export-by-currency"]
        let stackTitles = ["Ledger, part 1 of 3: the entry schema", "Ledger, part 2 of 3: write an entry for every charge",
                           "Ledger, part 3 of 3: export entries by currency"]
        let stackScenarios: [MockScenario] = [.waitingOnReviewers, .draft, .draft]
        for (position, reference) in stack.enumerated() {
            var part = MockPullRequestSpec(repository: reference.repository, number: reference.number, title: stackTitles[position],
                                           author: ada, scenario: stackScenarios[position])
            part.body = position == 0
                ? "The first of three. Each builds on the one before; review from the bottom."
                : "Based on #\(stack[position - 1].number). Review that one first; this shows only its own change."
            part.createdAt = daysAgo(4 - Double(position) * 0.5)
            part.headBranch = stackBranches[position]
            part.baseBranch = position == 0 ? "main" : stackBranches[position - 1]
            part.area = MockVocabulary.globexBilling.areas[2]
            specs.append(part)
        }

        // The only open pull request in its repository.
        var only = spec(.onlyOneInItsRepository, "Show planned maintenance on the status page", by: lena, .waitingOnReviewers)
        only.body = "Planned maintenance shows as a banner from a day before it starts until it ends."
        only.createdAt = daysAgo(1.8)
        only.files = [
            MockFileSpec(path: "src/components/MaintenanceBanner.tsx", changeKind: .added, additions: 52),
            MockFileSpec(path: "src/pages/StatusPage.tsx", additions: 6, deletions: 1),
        ]
        only.checks = [MockCheckDefinition(name: "build", isRequired: true, seconds: 60...120, failures: ["Module not found: ./MaintenanceBanner"])]
        only.labels = []
        specs.append(only)

        return specs
    }

    // MARK: The crowded repository

    /// 300 ordinary open pull requests in one repository, numbered up from 28,401.
    static func crowdSpecs(now: Date, usedTitles: inout Set<String>) -> [MockPullRequestSpec] {
        var rng = SeededGenerator(seed: "mock hard cases crowded repository")
        let profile = MockVocabulary.profile(for: crowdedRepository)
        let authors = MockCast.corePeople + [MockCast.robinQuill] + MockCast.occasionalPeople
        var specs: [MockPullRequestSpec] = (0..<crowdedOpenCount).map { _ in
            let area = rng.pick(profile.areas)
            var scenario: MockScenario = rng.pick(weighted: [
                (.readyToMerge, 11), (.waitingOnReviewers, 18), (.checksRunning(minutes: 0), 8),
                (.requiredCheckFailed, 10), (.changesRequested, 8), (.unresolvedThreads(count: 0), 6),
                (.draft, 12), (.mergeConflicts, 5), (.behindBase, 5), (.needsReview, 3),
            ])
            switch scenario {
            case .checksRunning: scenario = .checksRunning(minutes: rng.int(1...40))
            case .unresolvedThreads: scenario = .unresolvedThreads(count: rng.int(1...3))
            default: break
            }
            return MockPullRequestSpec(
                repository: crowdedRepository, number: 0,
                title: MockGenerated.makeTitle(profile: profile, area: area, rng: &rng, used: &usedTitles),
                author: rng.pick(authors), scenario: scenario,
                createdAt: now.addingTimeInterval(-Double(rng.int(7200...(90 * 86_400)))), area: area)
        }
        let order = specs.indices.sorted { (specs[$0].createdAt!, $0) < (specs[$1].createdAt!, $1) }
        for (position, index) in order.enumerated() { specs[index].number = profile.firstNumber + 1 + position }
        return specs
    }

    // MARK: Files and text

    /// A file whose patch is written by hand, with its counts taken from the patch.
    static func handWritten(_ path: String, hunks: [PatchWriter.Hunk]) -> MockFileSpec {
        let lines = hunks.flatMap(\.lines)
        return MockFileSpec(path: path, additions: lines.count { $0.hasPrefix("+") }, deletions: lines.count { $0.hasPrefix("-") },
                            patch: PatchWriter.write(hunks))
    }

    /// The route table becomes a function: the nine routes and the closing bracket move in by
    /// two spaces and are otherwise the same.
    static let routeTableBefore: String = {
        let routes = [
            "{ method: \"GET\", path: \"/accounts\", handler: handlers.listAccounts },",
            "{ method: \"POST\", path: \"/accounts\", handler: handlers.createAccount },",
            "{ method: \"GET\", path: \"/accounts/:id\", handler: handlers.getAccount },",
            "{ method: \"PATCH\", path: \"/accounts/:id\", handler: handlers.updateAccount },",
            "{ method: \"GET\", path: \"/invoices\", handler: handlers.listInvoices },",
            "{ method: \"GET\", path: \"/invoices/:id\", handler: handlers.getInvoice },",
            "{ method: \"POST\", path: \"/webhooks\", handler: handlers.createWebhook },",
            "{ method: \"DELETE\", path: \"/webhooks/:id\", handler: handlers.deleteWebhook },",
            "{ method: \"GET\", path: \"/search\", handler: handlers.search },",
        ]
        let lines = [" import type { Handlers } from \"./handlers\";", " import * as handlers from \"./handlers\";", " ",
                     "-export const routes = ["]
            + routes.map { "-  " + $0 }
            + ["-];", "+export function buildRoutes(handlers: Handlers) {", "+  return ["]
            + routes.map { "+    " + $0 }
            + ["+  ];", "+}", " ", " export type Route = ReturnType<typeof buildRoutes>[number];"]
        return lines.joined(separator: "\n")
    }()

    /// 70 tests with one identical edit, 8 fixtures with another and 14 guides with a third,
    /// then 5 files each changed in its own way.
    static func repeatedEditFiles() -> [MockFileSpec] {
        let testEdit = [
            PatchWriter.Hunk(oldStart: 1, lines: [
                "-import { createTestUser } from \"../helpers/users\";",
                "+import { makeTestAccount } from \"../helpers/accounts\";",
                " import { request } from \"../helpers/request\";",
                " import { describe, expect, it } from \"vitest\";",
            ]),
            PatchWriter.Hunk(oldStart: 12, lines: [
                "   it(\"answers for a team account\", async () => {",
                "-    const user = await createTestUser({ plan: \"team\" });",
                "+    const user = await makeTestAccount({ plan: \"team\" });",
                "     const response = await request(app).get(path).set(authHeader(user));",
            ]),
        ]
        let fixtureEdit = [PatchWriter.Hunk(oldStart: 1, lines: [
            " {",
            "-  \"factory\": \"createTestUser\",",
            "+  \"factory\": \"makeTestAccount\",",
            "   \"plan\": \"team\",",
        ])]
        let guideEdit = [PatchWriter.Hunk(oldStart: 18, section: "Every test starts with an account.", lines: [
            " ```ts",
            "-const user = await createTestUser({ plan: \"team\" });",
            "+const user = await makeTestAccount({ plan: \"team\" });",
            " ```",
        ])]
        let folders = ["auth", "billing", "routes", "webhooks", "db", "platform", "search"]
        let stems = ["create", "update", "delete", "list", "permissions", "limits", "errors", "pagination", "audit", "retries"]
        let tests = folders.flatMap { folder in stems.map { "tests/\(folder)/\($0).test.ts" } }
        let fixtures = ["admin", "member", "viewer", "suspended", "trial", "enterprise", "team", "owner"].map { "tests/fixtures/accounts/\($0).json" }
        let guides = ["writing-checks", "fixtures", "accounts", "permissions", "billing", "webhooks", "search", "end-to-end",
                      "flaky-checks", "snapshots", "time", "network", "databases", "ci"].map { "docs/handbook/\($0).md" }
        return tests.map { handWritten($0, hunks: testEdit) }
            + fixtures.map { handWritten($0, hunks: fixtureEdit) }
            + guides.map { handWritten($0, hunks: guideEdit) }
            + [
                MockFileSpec(path: "tests/helpers/accounts.ts", changeKind: .added, additions: 24),
                MockFileSpec(path: "tests/helpers/users.ts", changeKind: .removed, deletions: 21),
                MockFileSpec(path: "tests/setup.ts", additions: 3, deletions: 3),
                MockFileSpec(path: "docs/handbook/README.md", additions: 9, deletions: 4),
                MockFileSpec(path: "docs/handbook/sample-accounts.md", changeKind: .added, additions: 40),
            ]
    }

    /// 52 checks: two browsers in 12 shards each, unit tests in 16, and the usual dozen.
    static func manyChecks() -> [MockCheckDefinition] {
        var checks: [MockCheckDefinition] = []
        for shard in 1...16 {
            checks.append(MockCheckDefinition(name: "unit-tests (shard \(shard)/16)", isRequired: true, seconds: 90...200,
                                              failures: ["Fake timers did not advance", "2 tests failed"]))
        }
        for browser in ["chrome", "safari"] {
            for shard in 1...12 {
                checks.append(MockCheckDefinition(name: "e2e-\(browser) (shard \(shard)/12)", isRequired: browser == "chrome",
                                                  seconds: 200...420, failures: ["1 test failed", "Timed out waiting for the dialog"]))
            }
        }
        checks += MockVocabulary.web.checks.filter { !$0.name.hasPrefix("e2e") && $0.name != "unit-tests" }
        let extra = ["storybook", "i18n-keys", "dead-code", "css-lint"]
        checks += extra.map { MockCheckDefinition(name: $0, isRequired: false, seconds: 30...90, failures: ["1 problem"]) }
        return checks
    }

    /// 412 components, each with its import changed.
    static func hundredsOfFiles() -> [MockFileSpec] {
        let folders = ["src/pages/account", "src/pages/billing", "src/pages/reports", "src/pages/settings", "src/pages/onboarding",
                       "src/pages/admin", "src/components/forms", "src/components/tables", "src/components/charts", "src/components/layout"]
        let nouns = ["Invoice", "Plan", "Seat", "Member", "Role", "Report", "Export", "Filter", "Chart", "Legend", "Address", "Card",
                     "Payment", "Refund", "Coupon", "Usage", "Limit", "Alert", "Banner", "Token", "Session", "Webhook", "Delivery",
                     "Audit", "Team", "Invite", "Profile", "Avatar", "Search", "Result", "Notice", "Schedule", "Region", "Domain",
                     "Key", "Quota", "Tax", "Currency", "Receipt", "Ledger", "Budget", "Forecast"]
        let suffixes = ["", "List", "Row", "Card", "Form", "Dialog", "Header", "Empty", "Skeleton", "Menu"]
        var files: [MockFileSpec] = []
        var position = 0
        outer: for suffix in suffixes {
            for noun in nouns {
                if files.count == 412 { break outer }
                files.append(MockFileSpec(path: "\(folders[position % folders.count])/\(noun)\(suffix).tsx", additions: 2, deletions: 2))
                position += 1
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    /// A description that is one table of 8 columns and 40 rows, with nothing before or after it.
    static func oneHugeTable() -> String {
        let services = ["api", "api-internal", "worker", "worker-priority", "scheduler", "search-indexer", "search-query",
                        "webhook-sender", "webhook-retry", "invoice-renderer", "invoice-export", "billing-sync", "ledger-writer",
                        "ledger-export", "auth", "session-store", "token-signer", "audit-log", "audit-export", "notifications",
                        "email-sender", "sms-sender", "reports", "reports-export", "admin", "status-page", "metrics-gateway",
                        "log-shipper", "feature-flags", "rate-limiter", "uploads", "thumbnails", "pdf-renderer", "csv-export",
                        "backup-runner", "migrations", "cache-warmer", "geo-lookup", "currency-rates", "health-checker"]
        let owners = ["@acme/security", "@acme/web-platform", "@acme/frontend-infrastructure", "@tomas-reyes", "@kai-duarte", "@max-chen"]
        var rows = ["| Service | Owner | Pool now | Pool after | Memory now | Memory after | Rollout | Notes |",
                    "|---|---|---|---|---|---|---|---|"]
        for (index, service) in services.enumerated() {
            let pool = 10 + (index * 7) % 40
            let memory = 256 * (1 + index % 4)
            let notes = switch index % 5 {
            case 0: "Watch the p99 latency on the dashboard for an hour after the change"
            case 1: "No change to the replica count"
            case 2: "Needs the read replica in eu-west first, see the database runbook"
            case 3: ""
            default: "Restart in the quiet window only"
            }
            rows.append("| \(service) | \(owners[index % owners.count]) | \(pool) | \(pool * 2) | \(memory) MB | \(memory * 2) MB | day \(1 + index / 10) | \(notes) |")
        }
        return rows.joined(separator: "\n")
    }
}
