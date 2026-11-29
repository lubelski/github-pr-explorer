import Foundation

/// The files written into a new configuration folder besides the settings.
enum ConfigurationReadme {
    /// `README.md`, for a person or an agent who opens the folder.
    static let text = """
        # github-pr-explorer configuration

        Everything you can configure in github-pr-explorer is a file in this folder. The app's
        Settings writes these same files, so you, an editor, or a coding agent can change
        them directly. The app watches the folder and applies a change as soon as it is saved.

        ## Files

        - `settings.json`: the general settings.
          - `formatVersion`: always `1`. Required.
          - `appearance`: `"system"`, `"light"` or `"dark"`.
          - `defaultLayout`: the id of the layout pull request pages open with, such as
            `"decision-first"` or `"tabbed"`.
          - `hidesBotEventsInActivity`: `true` to start Activity with bot events folded into one row.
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
        - `shorthands.json`: short names drawn in place of repositories, people and
          organizations, so lists are quicker to scan. `formatVersion` (`1`) and `shorthands`,
          a list such as `{"kind": "repository", "for": "acme/web", "shorthand": "Web"}`,
          `{"kind": "person", "for": "ada-park", "shorthand": "Ada"}` or
          `{"kind": "organization", "for": "acme", "shorthand": "Acme"}`. Display only: titles,
          comments, links and anything sent to GitHub are unchanged. Missing means none.
          `github-pr-explorer-ctl shorthands set`, its MCP tools, Settings, Shorthands and Set
          Shorthand on a row of the pull request list write it.
        - `saved-filters.json`: the saved filters, in the order Saved Filters lists them. "Everything" is
          always first and is not among them. Each saved filter has `id` (lowercase letters,
          digits and hyphens), `name`, `filter`, and optionally `groupBy` (one or two
          groupings, outer first, such as `["organization", "repository"]`), `showsAsTab`
          (kept from when the window had tabs; nothing reads it now), `starredOnTop` (`true` puts starred repositories,
          or pull requests from them, first) and `groupOrder` (the order title rows were
          dragged into, one list per kind of group, such as
          `{"repository": ["acme/web", "acme/api"]}`). Everything's own `groupBy`,
          `starredOnTop` and `groupOrder` go under `everything`, and nothing else about it can
          be set. A filter is `sets` of `conditions`: a pull request
          matches when any set matches, and a set matches when all its conditions do. A
          condition is `field` (`status`, `organization`, `repository`, `author`,
          `reviewState`, `draft`, `repositoryStarred`), `operator` (`is` or `isNot`, default `is`) and `values`,
          which are alternatives. For example:
          `{"field": "author", "operator": "isNot", "values": ["dependabot[bot]"]}`.
          `@me` as an author is you, and `waitingOnMe` as a review state is a review asked of
          you or your team. A folder with no file uses the defaults, "Needs my review" and
          "Mine". To check a filter before saving it, run
          `github-pr-explorer-ctl filters evaluate --filter '<json>'`.
        - `stars.json`: what is starred, in the favorites' order. `formatVersion` (`1`) and
          `stars`, a list such as `{"kind": "repository", "for": "acme/api"}` or
          `{"kind": "savedFilter", "for": "needs-my-review"}` (`everything` for Everything).
          A star is the same everywhere in the app. Starring a repository does not change what
          is synced: `watchedRepositories` does. A star on a saved filter that is gone is kept.
          Missing means none. `github-pr-explorer-ctl stars`, its MCP tools, the star on a title
          row of the list and Settings, Saved Filters write it.
        - `layouts/<id>.json`: the page layouts, one per file, named after the layout's id.
          A layout has `formatVersion` (`1`), `id` (lowercase letters, digits and hyphens),
          `name`, and `tabs`. A tab has `name` and `columns`. A column has `width` (a number
          above zero, relative to the other columns) and `blocks`. A block has `kind`
          (`description`, `checks`, `reviewers`, `ownersTouched`, `files`, `threads`, `activity`,
          `commits`, `labelsAndMetadata`, `titleAndStatus`, `actions`) and `size` (`small` or
          `large`). `titleAndStatus` and `actions` are the page's header: a layout that places
          neither has the header fixed above its tabs, and one that places either has the
          header only where it puts them. Edit This Layout… in the app's View menu, or under
          the cog, changes a layout by moving its blocks on a pull request's page, and writes
          this same file when you save.
          The folder starts with the layouts that ship with the app, `decision-first` and
          `tabbed`. They are ordinary layouts: change, rename or delete them as you like.
          `layouts/.default-layouts-written` records that they were written, so one you delete
          stays deleted. Restore Default Layouts in Settings, Layouts, or
          `github-pr-explorer-ctl layouts restore-defaults`, adds them back without
          overwriting anything: a changed one is kept under a new id and name. To start a new
          layout from one, run `github-pr-explorer-ctl layouts duplicate tabbed my-layout`.

        The JSON Schemas for each are in the app's repository, under `schemas/`.

        Pull request data fetched from GitHub is never kept here. It is a cache in the `index`
        folder next to this one, and deleting that folder is always safe.

        ## When a file is wrong

        A file that does not validate is not applied. The app keeps using the last version that
        worked and shows the problem in Settings, with the file, where in it, and what is wrong.
        Check your work with:

            github-pr-explorer-ctl config validate

        ## History

        This folder is a git repository. Every valid change is committed, whoever made it, with
        a message that says what changed and who made it: "Settings window", "edited on disk",
        or "ctl". To see and bring back versions:

            github-pr-explorer-ctl config history
            github-pr-explorer-ctl config diff <version>
            github-pr-explorer-ctl config restore <version> [file]

        Restoring adds a new version, so nothing is lost. Settings, History does the same.
        """

    /// `.gitignore`: files that are never configuration.
    static let gitignore = """
        .DS_Store
        *.swp
        *~

        """
}
