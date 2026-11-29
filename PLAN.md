# Plan

The current plan for github-pr-explorer. It changes as we learn. [VISION.md](VISION.md) holds what does not change, and [planning/decided.md](planning/decided.md) holds what is settled.

Last updated 2026-11-29, when the owner tried the one window built on 2026-11-28, found the default window worse for it, and chose to try a different shape as two experiments.

## Now: two experiments, built so they cannot change the default

The owner's use at work is two jobs: go down a narrowed list and approve the routine pull requests fast, and read one pull request closely. Rows D.1 to D.7 on page D of the Figma file work through one window that does both, and end at two kinds of window (row D.7).

- **`pullRequestWindow`** comes first: a pull request opens in a macOS window of its own, diff on the left and description on the right.
- **`listAndDetailsWindow`** follows: the main window becomes a navigation list, the list, and a details pane, and never shows a diff.

Each has a record in [planning/experiments/](planning/experiments/README.md). The rules that keep an experiment from changing the default are in `AGENTS.md` under "Experiments". A path check script and reference renders of the default window are being added to hold them.

The sections below describe the window as it stood on 2026-11-28 and are not yet rewritten for this.

## Where we are

Phase 0, with the first code in. The vision is drafted and waiting for the owner, the design rows in Figma are waiting for the owner, and two research files are in `planning/research/`. The core library, a large deterministic mock world of 298 placeholder pull requests, and `github-pr-explorer-ctl` are built and tested, so views can be built with no network and no sign-in.

The first window is built on the mock world (MAC-46): the open pull requests in a searchable list, and the page drawn as blocks from a layout document, with "Decision first" and "Tabbed" built in. It is for the owner to judge rows 1 and 2 as a running app. The actions do nothing yet, the header is fixed above the tabs, and there is no sync, Edit Layout, or layout rules.

Design row 8 is built for trial (MAC-53): selecting a file in the Files block slides the diff in as a pane over the page's blocks, with a file tree, inline and side by side modes, and a review thread as a second pane over the diff. It is the first answer to open question 4 to try in the app. Reply and Resolve do nothing yet.

The app ships the way the owner's other Mac apps do (MAC-47): Sparkle updates signed with the shared key, `scripts/release.sh`, notarization, and an icon drawn in Swift. The repository is public. Until the app has real users, `main` is test-in-production: once `mac-app-release-poller` is configured for this repo, a merge that touches shipping files reaches the owner's Macs within minutes. Adding the repo to the poller is the owner's step.

The owner's first look at the window brought small changes (MAC-55): the app's name shows once, centered; freshness, the version and commit, and the layout menu sit at the right end of the title bar; the footer is gone; the list's width can be dragged; and a row above the list picks one of three fixed views, "Needs my review", "Mine" and "Everything open". Saved filters replaced them (MAC-113, below).

Configuration has started (MAC-56, the first step of MAC-40). Settings live as JSON files in a configuration folder that the app watches and keeps in git, the Settings window writes those files, and `github-pr-explorer-ctl config` and `layouts` read and change them. Answers 11 and 12 below were built as defaults. Still to come for MAC-40: layout rules, and teams' facts and actions as files, MCP, and the command line's filter, rule and action commands.

Real pull requests can be read (MAC-59), behind a setting that is off by default. `pullRequestSource` in `settings.json` is `mock` or `github`. With `github`, `GitHubSync` in the core library, the only part that uses the network, reads open pull requests that involve the signed-in person, and every open one in the watched repositories, through the `gh` login. It fetches in tiers: a light list pass on a timer, then detail, computed fields in small batches, and per-file patches from REST for pull requests that are new, changed, or opened. It is read-only and keeps to half of each hourly rate limit. The index is saved as one JSON file beside the configuration folder, the window opens on it before the first fetch returns, and the title bar says plainly when `gh` is missing, signed out, offline or rate limited. Settings has a GitHub section, and `ctl sync run`, `sync check` and `sync status` do the same from the command line. One real sync of 32 pull requests took 67 requests and about 39 seconds, and a sync with nothing changed took 10 requests. Still to come: the probes below, a database in place of the JSON file, push, and actions.

The owner's first run on real pull requests brought four changes to the main window (MAC-69). The sidebar button sits in the title bar just after the window buttons. A filter menu at the end of the views row narrowed the list by status, repository, author, review state and drafts, whose conditions became the filter language's (below). The Filter popover replaced it (MAC-113). Each list row has three lines, the title, the repository and number with the author, and the status's detail, beside a short colored badge for the state. The layout menu became a cog menu with Layout, Sync Now, Settings and Check for Updates.

The list can be grouped (MAC-100). A group by button beside the filter button draws the list in sections by repository, author, status or review state, each headed by its name in bold and its count, so pull requests from several repositories can be read one repository at a time without filtering down to one. A section collapses and expands in place with the system's own disclosure control or a click on its header, and Option-click does every section. Grouping arranges the rows and keeps none out, so it is not a filter and has no syntax. The choice and which sections are collapsed are remembered as window state, like the view.

After using it, the owner asked for a tree (MAC-111, Figma row 9). Grouping now takes up to two levels, such as organization and then repository, with Organization new, and the list draws like a file tree: a disclosure triangle at each title row's leading edge, children indented, and a faint guide line down past what a row holds. Group By is a nested menu whose second level depends on the first. A click on a title row selects it, and the triangle, the arrow keys and a double-click open and close it. A title row counts every pull request inside it, and a row inside a repository does not repeat the repository's name. The mock world gained a second organization, `globex`, for it.

A selected title row now shows an overview of what it holds (MAC-114, Figma row 10), in place of the placeholder. The owner asked for "an overview of the set of PRs" as "a grid of cards that preview them", and chose cards for now over a table. At the top, the row's name, kind and count, a tile for how many ask the viewer's review and how many of the viewer's own wait on them, and a tile per status. Below, the pull requests as cards, under a heading for each row one level down, such as each repository of an organization, or by status at the last level. A card shows the title and badge, the number, author and age, the status's detail, whose move it is ("Waits on you", "Waits on Sam Rivera, @acme/security +1", "Waits on CI") and the size of the change. A click opens the pull request and selects its row in the list. It follows the chosen tab, a filter applied on it and the search exactly as the list does, and says when the search or the applied filter narrows it. It is a layout of two blocks, summary and pull requests, in an `OverviewLayout` of its own, because the page's blocks each draw one pull request. One layout is built in. It is not a file in the configuration folder yet: that comes with Edit Layout.

Shorthands are built (MAC-73): short names the person sets for repositories and people, such as Web for `acme/web`, drawn in place of the full name everywhere the app labels one, with the full name on hover. They live in `shorthands.json`, Settings has a Shorthands section, and `ctl shorthands` lists, sets and removes them. In the grouped list a repository's or an author's title row is named by its shorthand, still in the order of the full names, with the full name on hover. With none set the app looks as it did. The choices made on the owner's behalf are in `planning/decided.md` for him to overrule.

Every row of the list has a right-click menu (MAC-115, Figma row 12), with the operations on the thing the row is about. The first is Set Shorthand, a small popover on the row that writes `shorthands.json` as Settings does. The others are what the app can already do without GitHub: Open on GitHub in the browser, copying a name, link or reference, and opening or closing title rows. Organizations became a third kind of shorthand, drawn on the organization's title row and as the owner of a repository that has no shorthand of its own ("Gx/billing"). Shorthands are now tools over MCP too. "Show Only This …" in the drawing waited for the saved filters window, which is now here, and is still to come.

Saved filters exist as data, with no window yet (MAC-112). The owner called filtering "a hidden gem of the app" and asked for filters he can make, name, order and edit, shown as tabs, after Figma rows 11 and 13. This step built the filter language's first form and everything about a saved filter except the window: `saved-filters.json` in the configuration folder with a schema, `ConfigurationStore` to read and change it, `github-pr-explorer-ctl filters` to list, show, evaluate, add, change, move and remove, and the first MCP server, `github-pr-explorer-ctl mcp`, with the same operations as tools. Evaluation gives the matches and a count by status ("7 of 218 match, 3 blocked · 2 waiting · 2 ready"), and every filter can be said in plain words. "Everything" is built in and always first, and a new folder starts with "Needs my review" and "Mine", equal to today's fixed views. The other settings over MCP, and more fields (label, path, checks), are still to come.

Saved filters are in the window (MAC-113, Figma rows 11 and 13). The row of tabs above the list is Everything, then the saved filters shown as tabs, each with its count; the rest, and the tabs that do not fit, are in a » menu that ends with Manage Saved Filters…. The three fixed views are gone, and nothing is lost, since the default saved filters equal two of them and Everything the third. The filter menu became the Filter popover: sets of conditions as cards joined by OR, a live count by status, Apply and Cancel, and Save as Filter…. A filter applied and not saved puts a dot on its tab and a line under the tabs with Save… and Clear. A right-click on a tab edits, renames, duplicates, takes off the tab bar or deletes it, and editing is a sibling popover on the tab with the name, Group By and "Show in the tab bar". Settings has a Saved Filters section that only manages the list. Every change goes through `ConfigurationStore` into `saved-filters.json`, recorded as made by the main window or the Settings window. The Figma cards still marked "Needs decision" were built as they propose; the pull request lists them and what was changed from the drawing, for the owner to overrule.

No layout is special any more (MAC-130, Figma row 17). "Decision first" and "Tabbed" are the layouts a configuration folder starts with, as ordinary files that can be renamed, changed, duplicated and deleted, and Restore Default Layouts… adds them back without overwriting a changed one. Settings, Layouts is a plain list of names, the layout menu under the cog gained Manage Layouts…, and `ctl layouts` and MCP do everything Settings does. A folder made before this shows the defaults without writing them until a layout first changes. Editing a layout on the page is next, and builds on `ConfigurationStore.saveLayout`.

A layout is edited on the page (Figma row 17, "Edit Layout, on the page", with the gestures of row 4). Edit This Layout… and New Layout… are in the layout menu under the cog and in the View menu, and Settings, Layouts has Edit on a Pull Request…. In edit mode every block has a dashed outline, a handle, a size toggle and a remove button, and is dragged to another place, column or tab; columns are resized by their edge; tabs are added, renamed, reordered and removed; and a tray holds the blocks not on the page. A bar at the bottom names the layout and has Revert and Save, and Save writes one version. The header is now two blocks, "Title and status" and "Actions", and a layout that places neither looks as before. The drag gestures are confirmed only in the running app. Probe 6 is answered by building it rather than by a throwaway window.

There is one window (Figma row C.3). After using the `paneStackWindow` experiment on real pull requests, the owner asked for its layout to be the window for everyone, with the experiment reduced to letting panes lie on one another. The window with a row of tabs and the separate Settings window are gone. With the experiment off, the navigation list, a list and the page are flush columns, as in Mail, the list column names the path of the lists it came through, and a file's diff opens as a modal over the window. What the old window remembered is carried over once. `planning/window-principles.md` says why, and `planning/decided.md` what each part of the old window became. Whether the modal holds up in use, and when lifting stops being an experiment, are open there.

The name is "saved filter". Earlier notes and `VISION.md` say "saved view": it is the same thing, renamed after the Figma rows. `VISION.md` is the owner's, so its wording is left for him.

## What the research says

Both files were written by research agents on 2026-11-25. Each keeps what it checked apart from what it only read. Nobody has re-checked them yet.

From [planning/research/prior-art.md](planning/research/prior-art.md):

- **Reviewing outside the browser is a crowded field.** It lists at least eight apps that do it, most new in 2026, including Linear Diffs and Pulldog, a native Mac app with rule-based queries and local data. Finishing a review without a browser does not set this app apart.
- **Nobody found lets a team rearrange the pull request page or pick a layout by rule.** Blocks and rules are the gap. The nearest model is outside code review: Salesforce record pages, assigned by record type and profile.
- **A local index is rare, and nobody publishes how they sync GitHub data.** Linear's sync engine is the design to read first.
- **GitHub is fixing the same pains.** A virtualized diff view, a dashboard with saved views, and a new Overview page all shipped or previewed in 2026.

From [planning/research/github-data-sources.md](planning/research/github-data-sources.md):

- **A conditional REST request that returns 304 is free.** It left the rate limit unchanged on every endpoint tried. Whether it counts toward the 900-a-minute secondary limit is not known.
- **For GraphQL the limit is server time, not points.** One query over 174 pull requests cost 1 or 2 points but took 7 to 8 seconds for check state, and failed when computed fields were combined. Computed fields have to be fetched in small batches.
- **Polling cannot keep checks fresh to 30 seconds for 200 pull requests.** Noticing that something changed is cheap. Check state is the gap, because a check finishing did not move the pull request's `updatedAt` in the one case observed. Fast checks need webhooks, which means a GitHub App and a small hosted relay, and an org owner has to install the app.
- **The `gh` login reads everything and is the easiest start.**
- **A local partial clone is fast.** It fetched 238 pull request heads in about 1 second and computed a diff in under half a second. GraphQL has no per-file patch at all.

## The shape we expect

This is a proposal, not a decision. It names the parts so the phases below have something to point at.

```
GitHub ──▶ sources ──▶ sync ──▶ index ──▶ filter ──▶ layout ──▶ window
           (APIs, gh,           (on this   (one       (blocks,
            clone, push,         Mac)       language)  rules)
            web page)              ▲
                                   └── actions (applied here first, then sent)
```

- **Sources.** Each way of getting data from GitHub sits behind one interface. A source says what facts it can supply and what each costs.
- **Sync.** Decides what to fetch, from which source, and when. It is the only part that uses the network.
- **Index.** A local database with full-text search. Each fact records its source and fetch time.
- **Filter.** One language for conditions over the index. Search, saved filters, and layout rules compile to it. Its first form is built (MAC-112): sets of conditions joined by OR, each a field, "is" or "is not", and alternative values.
- **Layout.** A layout is a document that places blocks on a page and its tabs. Rules map a filter to a layout.
- **Actions.** Approve, comment, and merge apply to the index at once, are sent to GitHub in the background, and are put back if GitHub refuses.

## Teams' own facts and actions, and agent support

Added 2026-11-25 from the owner's note. The vision now has both as principles. This is the proposed shape, not a decision.

The owner's example: a bot posts a comment with a checkbox, and ticking it starts an expensive CI run. The app should let a team turn that into a "Run expensive CI" button without the app knowing anything about that bot.

That example is three parts, and each is something a team writes in a file:

- **A fact.** A rule that reads what the index already holds and produces a named value on the pull request. Here: "the comment by `ci-bot` that contains this text has its checkbox unticked" becomes `expensive_ci.requested = false`. Because it is a fact in the index, search, saved filters, and layout rules can all filter on it.
- **An action.** A name, a label, a filter that says when it is offered, and an effect on GitHub. Here: "tick that checkbox." Effects come from a short list: edit a comment, post a comment, add or remove a label, re-run a check, start a workflow. It goes through the same queue as Approve, so it shows at once and is put back if GitHub refuses.
- **A place.** The action is a button in the Actions block or in a block of the team's own, and the fact can be shown in any block. The layout decides where.

Most cases should need no code, only a pattern and an effect from the list. For the rest, a fact or an action can be a script: a program that gets the pull request as JSON and answers with facts or with an effect to carry out.

Agent support is the same idea seen from outside:

- **Files.** Views, layouts, rules, facts, and actions each live as plain files in one configuration folder, in a format with a published schema. The app watches the folder and reloads. A file that does not validate is not applied: the app keeps the last good version and shows the problem.
- **A command line.** `github-pr-explorer` can validate the configuration, run a filter against the index, show a pull request with its facts, say which layout rule matched and why, and run an action. An agent uses it to check its own work.
- **MCP.** The same operations as tools, so an agent in a chat can do them without a shell.
- **History.** Every change to the folder is kept, whoever made it. The command line lists versions, shows what changed, and restores one.

## Phases

Estimates are agent build time. The calendar is set by how fast the owner can react to designs and probes.

| Phase | What | Status |
|---|---|---|
| 0 | Write the idea down and try layouts in Figma | In progress. Judgment call, budget, 2 review rounds, known by the owner's first pass over the Figma rows. |
| 1 | Probes (below) | Not started. Field-checked, finish line, 1 to 2 days of build time, known by the end of the sync cost probe. |
| 2 | Index and sync core as a library with tests and a command-line tool, no window | Started in MAC-59: a read-only sync over GraphQL and REST into a JSON snapshot, behind a setting. The probes still decide push and the index's database. |
| 3 | A window that lists and opens pull requests from the index, with a fixed default layout | Started on mock data: the list and the page from two built-in layouts. Needs the index from phase 2. |
| 4 | Blocks, layouts as documents, and Edit Layout | Not estimated. |
| 5 | Layout rules, on the shared filter language | Not estimated. |
| 6 | Actions: comment, approve, merge | Not estimated. |

Phases 2 to 6 get ranges after the probes, because the probes decide how hard sync and Edit Layout are.

- **Build time vs. wait time.** Phase 0 and 1 are a few hours of build time each. The wait is the owner's review of designs and probe results.
- **Long-lead items.** None known yet. If push needs a GitHub App or a hosted relay, registering it is one.
- **Review load.** About an hour of the owner's time for the Figma rows and the open questions below, and about an hour for the vision.

## Probes

Each probe is timeboxed and its only output is a narrower range or an answer. Results go in `planning/research/`.

1. **Sync cost.** The research answered the first half: polling everything to 30 seconds does not fit the budget. What is left is probes 1, 2, 3, and 5 in the data sources file: whether 304s count toward the secondary limit, how fast ETags change, what moves `updatedAt`, and the batch size for computed fields. Field-checked, about 6 hours, needs a test repo the owner controls.
2. **Push through a relay.** A GitHub App on a test repo with a small hosted relay. Measure the time from event to app, and what happens across a laptop sleep. Field-checked, about a day, needs the owner's yes to a hosted piece (question 3).
3. **Index speed.** Load 10,000 pull requests with bodies and comments into a local database. Search and filter must answer in under 10 ms. Self-checking.
4. **Diff from a local clone.** Compute and draw a 5,000-line diff natively from a partial clone, and compare the time and the result with the API's patches. Field-checked.
5. **Description without a web view.** Draw a real pull request body natively: tables, images, task lists, collapsed sections. Judgment call.
6. **Edit Layout feel.** A throwaway window where blocks drag between positions and tabs. Judgment call, budget of 2 review rounds.
7. **The checkbox bot, end to end from files.** With the index in place, write the owner's example as a fact and an action in configuration files, have an agent do it from a one-sentence request using only the command line, and see what it could not do. Field-checked, half a day, after phase 2.

## Open questions for the owner

Each has a recommendation. An answer moves to `planning/decided.md`.

The numbers stay fixed so other notes can point at them. Question 8, whether the repository is public, was answered on 2026-11-25: the owner made it public.

1. **Who is it for first?** You alone, a team you are on, or the public. This decides sign-in, how layouts are shared, and how much setup is tolerable.
   Recommendation: you and one team, signing in with the `gh` login.
2. **Does the first usable version write to GitHub?** The vision says a review finishes here.
   Recommendation: yes for comment and approve, merge later. Read-only first would test the index but not the idea.
3. **Is a hosted piece acceptable for push?** Webhooks need a reachable endpoint.
   Recommendation: yes, as an option. The research says checks cannot be fresh to 30 seconds without it. The app still has to work by polling alone, for orgs that will not install a GitHub App.
4. **Does the diff belong in the first version?** You said "the diff (if we still care)".
   Recommendation: it is a block like any other, built after the page works without it.
5. **May the description be drawn by a web view?** GitHub's bodies are HTML in practice.
   Recommendation: try native first in probe 5. A web view for one block's content is different from embedding github.com, but it should be your call.
6. **Where do a team's layouts and rules live?** In the app with export and import, or as files in the team's repo.
   Recommendation: a plain file format from the start, and decide the location later.
7. **How far does scraping go?** It can break without notice and GitHub's terms limit it.
   Recommendation: use it only for facts no API supplies, and behind the same source interface so it can be turned off.
9. **What happens to `github-pr-watch-menubar`?** It is set aside for now.
   Recommendation: leave it running as it is, and revisit once this app has an index, since notifying could then come from here.

10. **Does the research change the vision's emphasis?** If reviewing outside the browser is common and team-arranged pages are not, the blocks and rules are what this app is for, and the index is what makes them fast.
    Recommendation: keep all six principles, and say in the identity lines that the page a team arranges for itself is the point. Worth an hour with Pulldog and Linear Diffs first.

11. **What format are the configuration files?** It has to be easy for a person to read, easy for an agent to write correctly, and checkable against a schema.
    Recommendation: JSON with a published JSON Schema, one file per thing. Agents write it reliably and the schema catches mistakes. TOML reads better by eye, so this is a taste call.
    Built as the default in MAC-56 while this waits for your answer: `settings.json` and `layouts/*.json`, with schemas in `schemas/`. Changing format later means a reader for the old one.
12. **How is configuration history kept?** You asked for something minimal, built in from the start.
    Recommendation: the configuration folder is a local git repository and the app commits every valid change. That gives history, diffs, and restore for free, agents already know git, and a team can later share the folder by adding a remote.
    Built as the default in MAC-56 while this waits for your answer. Settings, History and `config history`, `diff` and `restore` sit on it.
13. **May a shared configuration run scripts?** A script from a teammate's configuration is code running on your Mac.
    Recommendation: patterns and listed effects run without asking. A script runs only after the person has approved that exact file, and is asked again when it changes.
14. **How much is "90%"?** Sign-in and macOS permission prompts cannot be done by an agent.
    Recommendation: the rule is that everything except sign-in and permission grants can be done from files, the command line, or MCP.

## Design rows in Figma

File: https://www.figma.com/design/XslUM40a0h5IXEs7tXtAqZ

| Row | What it tests | Owner's call |
|---|---|---|
| 1 | The pull request page, decision first | Not reviewed |
| 2 | The pull request page, three panes with tabs | Not reviewed |
| 3 | Finding a pull request from the local index | Not reviewed |
| 4 | Edit Layout | Not reviewed |
| 5 | Layout rules | Not reviewed |
| 6 | Freshness, pending actions, and offline | Not reviewed |
| 7 | Block catalogue | Not reviewed |
| 8 | The diff as a pane that slides in over the pull request, after the pane stack in `mac-os-agent`'s Settings. A second answer to row 2. | Not reviewed. Built for trial in the app (MAC-53). |
| 9 | The list as a tree: two levels of grouping, a leading triangle and a guide line, selectable title rows, and a nested Group By menu | Asked for by the owner. Built (MAC-111), with each "Needs decision" card's proposal except where the pull request says otherwise. |
| 12 | A right-click menu on every row, and Set Shorthand as a popover on the row | The owner: "this whole thing is great. no notes." Built (MAC-115), with each "Needs decision" card's proposal except Show Only, which waited for the saved filters window and is still to come. |
| 10 | Selecting a title row: an overview of what it holds, as cards (a table held for later) | Cards chosen by the owner. Built (MAC-114), with each "Needs decision" card's proposal, and additions listed in its pull request. |
