import Foundation

/// The files written into a new configuration folder besides the settings.
enum ConfigurationReadme {
    /// `README.md`, for a person or an agent who opens the folder.
    static let text = """
        # PR Inspector configuration

        Everything you can configure in PR Inspector is a file in this folder. The app's
        Settings writes these same files, so you, an editor, or a coding agent can change
        them directly. The app watches the folder and applies a change as soon as it is saved.

        ## Files

        - `settings.json`: the general settings.
          - `formatVersion`: always `1`. Required.
          - `appearance`: `"system"`, `"light"` or `"dark"`.
          - `updatesAutomatically`: `true` for a release build to check for, download and install
            updates on its own. `false` to check only with Check for Updates.
          - `experiments`: features being tried, by name, such as `{"someExperiment": true}`.
            One left out is off.
          - `pullRequestSource`: `"mock"` for the built-in placeholder pull requests, or
            `"github"` to read real ones through the `gh` login on this Mac.
          - `syncIntervalSeconds`: how often the list of pull requests is checked while the
            source is GitHub, from 60 to 3600. Default 300.
          - `watchedRepositories`: repositories, as `"owner/name"`, whose every open pull
            request is fetched, besides the ones that involve you.
          A key left out takes its default. A key the app does not know makes the file invalid.
          `hidesBotEventsInActivity` and `defaultLayout` are no longer settings: a file that
          still has either loads, and the key is ignored.
        - `shorthands.json`: short names drawn in place of repositories, people and
          organizations, so lists are quicker to scan. `formatVersion` (`1`) and `shorthands`,
          a list such as `{"kind": "repository", "for": "acme/web", "shorthand": "Web"}`,
          `{"kind": "person", "for": "ada-park", "shorthand": "Ada"}` or
          `{"kind": "organization", "for": "acme", "shorthand": "Acme"}`. Display only: titles,
          comments, links and anything sent to GitHub are unchanged. Missing means none.
          `pr-inspector-ctl shorthands set`, its MCP tools and Settings, Shorthands write
          it.
        - `lists.json`: the lists in the main window's navigation list, in its order, under
          `lists`, below Pull Requests. Pull Requests is built in, always first and not among
          them; only its sort and grouping can change, and its id on the command line is
          `pull-requests`. Each list has `id` (lowercase letters, digits and hyphens), `name`,
          `filter`, and optionally `showsAsTab` (kept from when the window had tabs; nothing
          reads it now). `groupBy`, `starredOnTop` and `groupOrder` on a list, and
          `everything`, are no longer read: a file that still has them loads, and they are
          ignored. Until 2026-11-29 this file was `saved-filters.json`, with the lists under
          `savedFilters`; the app moves such a file to `lists.json` once. A list's filter is `sets` of `conditions`: a pull request
          matches when any set matches, and a set matches when all its conditions do. A
          condition is `field` (`status`, `organization`, `repository`, `author`,
          `reviewState`, `draft`), `operator` (`is` or `isNot`, default `is`) and `values`,
          which are alternatives. For example:
          `{"field": "author", "operator": "isNot", "values": ["dependabot[bot]"]}`.
          `@me` as an author is you, and `waitingOnMe` as a review state, which the app shows
          as "Review requested from me", is a review requested from you or one of your teams. A folder with no file uses the defaults, "Needs my review" and
          "Mine". To check a filter before saving it, run
          `pr-inspector-ctl lists evaluate --filter '<json>'`.
          A list may also have:
          - `description`: one line shown quietly in the list's header, after its count.
          - `sortLevels`: how the list is sorted, such as
            `[{"by": "status"}, {"by": "updated", "direction": "ascending"}]`. `by` is
            `updated`, `created`, `size` (lines added plus removed) or `status` (most urgent
            first: merge conflicts, check failed, changes requested, threads unresolved,
            optional check failed, behind base, no reviewer, waiting on review, checks running,
            ready, in merge queue, draft, merged, closed). `direction` is `descending`, the default, which puts the
            newest, largest or most urgent on top, or `ascending`. Later levels break ties, and
            after the last one the list is most recently updated first. With none, it is most
            recently updated first.
          - `grouping`: such as `{"by": "repository", "order": "count", "startsOpen": false}`.
            `by` is `none`, `repository`, `author` or `status`. `order` is `name`, `count` (the
            most pull requests first) or, for `status` only, `status`, which is its default;
            `name` is the default otherwise. `startsOpen` is `true` by default.
          `pullRequestsList`, at the top of the file, holds the `sortLevels` and `grouping` of
          Pull Requests. A sort or grouping value the app does not have does not stop the file
          being used: that sort level is left out, or the list is not grouped, or its groups
          take the default order, and the problem is shown in Settings and by
          `pr-inspector-ctl config validate`. `pr-inspector-ctl lists change` sets all of
          these too.

        A folder made by an earlier version may also hold `layouts/`, with layout files that
        once drew the pull request page, and `stars.json`, which held stars and favorites. The
        app no longer reads them, so they do nothing and are never reported as a problem. A
        condition on `repositoryStarred` in a list is left out when the file is read,
        and so is the status value `checking`, which is no longer a status.
        Keep them or delete them as you like.

        The JSON Schemas for each are in the app's repository, under `schemas/`.

        Pull request data fetched from GitHub is never kept here. It is a cache in the `index`
        folder next to this one, and deleting that folder is always safe.

        ## When a file is wrong

        A file that does not validate is not applied. The app keeps using the last version that
        worked and shows the problem in Settings, with the file, where in it, and what is wrong.
        Check your work with:

            pr-inspector-ctl config validate

        ## History

        This folder is a git repository. Every valid change is committed, whoever made it, with
        a message that says what changed and who made it: "Settings window", "edited on disk",
        or "ctl". To see and bring back versions:

            pr-inspector-ctl config history
            pr-inspector-ctl config diff <version>
            pr-inspector-ctl config restore <version> [file]

        Restoring adds a new version, so nothing is lost. Settings, History does the same.
        """

    /// `.gitignore`: files that are never configuration.
    static let gitignore = """
        .DS_Store
        *.swp
        *~

        """
}
