# Plan

The current plan for PR Inspector. It changes as we learn. [VISION.md](VISION.md) holds what does not change, and [planning/decided.md](planning/decided.md) holds what is settled.

Last updated 2026-11-30, after the owner used the app on real pull requests at work and a round of discussion and design followed.

## Now: the inspector round

The owner's first real use produced a round of its own. [planning/inspector-round.md](planning/inspector-round.md) is its plan: what the round is for, what he settled, what is drawn on page F of the Figma file, nine pieces to build in order, and what waits for later. Read it before starting any of the work below.

In short: the main window loses its details pane and its list becomes a table of tall rows. One status badge becomes separate states, all shown. The pull request window becomes lenses with panels that hide, dock and float, and its diff gets four basic helpers. Opening on GitHub is possible from everywhere. Settings becomes a window.

The section below describes the app as it stands. Pieces 1 to 6 have landed: the four states, the list as a table, size breakdowns, columns that turn off, the ways out to GitHub, and Settings as a window.

## Where we are

The app is two kinds of window (Figma row D.7), built on 2026-11-29 as two experiments and adopted the same day.

- **The main window** is a navigation list and the list of pull requests, as a table of tall rows (the inspector round's piece 2, Figma rows F.7, F.11 and F.13). It is for going down a narrowed list and seeing who and where: who opened it, who reviews, the four states, the size as a total, the checks and the last push. The details pane went on 2026-11-30. It never shows a diff. A right-click on the table's header turns columns off and on, the Pull Request column excepted, and the view editor has the same as checkboxes. The choice is kept with the list beside its sort and grouping, a trial until saved; keeping it with the list is proposed and not yet answered by the owner (MAC-185). The size has no breakdown yet (MAC-184). Return opens what is selected in windows and Command-Return opens it on GitHub, both also in File. A row's right-click menu opens it, copies its link, branch name or number, and opens its repository, checks and opener on GitHub. A Command-click on what a row names on GitHub opens that (F.12). The keys and the Command-click are proposed and not yet answered by the owner.
  - Round E (Figma page E, `planning/decided.md`'s last entry) takes it back toward the Mac in three steps. Step A is done: the navigation list holds only lists, Pull Requests and then each saved list, and the window is the system's split view and lists, so clicks, keys, focus, column widths and reordering are the system's. Stars, Favorites, Repositories and People, and Settings' Saved Filters section are gone. Step B, the list header's Clear, Save List…, Edited, Revert and Save, is done. The view editor (row E.8) is built: the header's sliders button opens one large popover with a list's name, description, filter, sort levels, grouping and columns, every change shows in the list at once as a trial, and Save, Revert, Save as New List… and Delete List… sit in its footer. It replaced the Filter popover and the popover that edited a list from its row. Step C clears out what earlier designs left: words such as "tab", controls that did nothing, and names from the stack of panes in the code.
- **Settings** is an ordinary window of its own beside the main window (piece 6, Figma rows F.10 and F.15). Repositories is a table with a switch to watch each one, and a page for each. Debugging opens to Sync, History and Rate Limits. Three parts are proposed and not yet answered by the owner: those three sections under Debugging, the two kinds of second level (the app's own sections nest in the sidebar, a thing a person added opens a page from its table), and Size Breakdowns as a section of its own.
- **A pull request window** is an ordinary macOS window for reading one pull request, as lenses with no main one (the inspector round's piece 7, Figma rows F.8, F.14 and F.16). A header says who and where in the list row's words, each fact with the list's column name over it. Under it a bar of lenses, Description, Changes, Checks, Conversation and Commits, each with its count, and the chosen one gets the room. Changes is the diff, grouped by folder with tabs for kind of file. Since the tweaks round after real use (Figma row G.4) the body is a main area and a sidebar, each with its own strip of tabs and a handle between them; a tab dragged to the other strip lives there, and the header's sidebar toggle shows and hides the sidebar. The Files and Description panels went with it: Description is a tab, by default in the sidebar, and the list of files is a column beside the diff, shown by the Files toggle in the Changes toolbar. Which tab is where, the sidebar's width and whether it shows are window state, and a new window opens as the last was left. Several can be open at once. Open on GitHub is in its title bar (F.16). What the header and the lenses name on GitHub opens with a plain click, and each file's ↗ opens it at the last commit. The five lenses, Command-1 to Command-5 for them, and where each panel docks and floats are proposed and not yet answered by the owner; the four states in the header are left open by him. The diff has four basic helpers (piece 8, Figma rows F.14 and F.16 to F.18): Hide Whitespace, made from the patch already in the index; changed words marked inside one line, falling back to the old line above the new where more than three places or more than half of it changed; unchanged lines gray; and line numbers, off by default. A rail at a changed line's left runs unbroken down a run of lines, and a block removed or added whole has a soft flat ground with its text in green `#1f5a37` or red `#a32a22`. Code is 11 points, colored by language, with its size and spacing under Aa. Each is a setting in `settings.json`. Gray unchanged lines, where a line falls back, whole blocks without the language's colors, and every color in dark are proposed and not yet answered by the owner.

What went with the old window, by the owner's decision: the page drawn as blocks from a layout file, the layout editor and Settings, Layouts, the search field, grouping the list, the row's menu, the thread pane, the old diff pane, and panes that lie on one another. The owner expects some of these ideas back in a different form. [planning/decided.md](planning/decided.md) has the decision in its last entry, and its earlier entries describe the old window as it was.

What carries over unchanged:

- **The core library and the mock world.** Models, the filter language, and a fixed set of placeholder pull requests, so every view works with no network and no sign-in.
- **Real pull requests, read-only,** through the `gh` login, behind the `pullRequestSource` setting (MAC-59).
- **Lists and shorthands,** with their command line commands. Shorthands keeps its Settings section.
- **Configuration as files** in a folder the app watches and keeps in git, with schemas, `pr-inspector-ctl`, and MCP. Keys that used to be valid are read and ignored.
- **Shipping.** Sparkle updates, `scripts/release.sh`, and the release poller. `main` is test-in-production while the owner is the only user.
- **Action buttons are disabled and say the app is read-only.** Nothing writes to GitHub yet.

Experiments now have rules, in `AGENTS.md` under "Experiments" and [planning/experiments/](planning/experiments/README.md). An experiment's code lives in its own folders, a path check holds it there, and reference renders pin the default window so a change to it shows as a changed image. Both new windows were built under those rules, and none is running now.

## Next

The inspector round comes first, in the order its plan gives. Two items were taken into it: hard cases (MAC-145), below, and kinds of file as configuration (MAC-150), now built with the round's size breakdowns: the kinds are `file-kinds.json`. The rest are not ordered by the owner yet. Each is a ticket.

- **Hard cases.** A set of awkward pull requests and workflows to draw both windows against, from real ones where possible (MAC-145).
- **What a team needs per pull request.** The owner's team needs a check's status read in a particular way, and sometimes a bot's comment. He wants custom code that runs on each pull request and defines parts of the screen, set up by an agent through the command line (MAC-39, MAC-40). His principle: settings and the window are a read surface first, and an agent is the write surface.
- **Full cards.** The second design exercise the owner named: the card metaphor without a container (MAC-144).
- **The vision.** `VISION.md` is written around a page drawn from a layout. It is the owner's file and has not been revised since layouts were removed.

The name is "list" wherever a person or an agent reads it: the window, the command line tool, the MCP tools and the file `lists.json`. Until 2026-11-29 the tool and the file said "saved filter", and the Swift types still do. Earlier notes and `VISION.md` say "saved view": it is the same thing, renamed after the Figma rows.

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

Written before 2026-11-29. The layout step, blocks and rules, was removed from the app that day and waits on the owner's revision of the vision. The other parts still stand.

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
- **A command line.** `pr-inspector-ctl` can validate the configuration, run a filter against the index, show a pull request with its facts, say which layout rule matched and why, and run an action. An agent uses it to check its own work.
- **MCP.** The same operations as tools, so an agent in a chat can do them without a shell.
- **History.** Every change to the folder is kept, whoever made it. The command line lists versions, shows what changed, and restores one.

## Phases

Estimates are agent build time. The calendar is set by how fast the owner can react to designs and probes.

This table was written before 2026-11-29. Phase 3 is now the two windows described under "Where we are", with no layout. Phases 4 and 5, and probe 6 below, are about layouts and wait on the vision.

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

Rows 1 to 17 and page C draw the old window and its page. Page D, rows D.1 to D.7, is where the two windows were worked out through the owner's comments. Row D.7 is what was built.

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
