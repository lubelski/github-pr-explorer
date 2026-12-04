# PR Inspector

<img src="docs/icon.png" width="128" alt="The PR Inspector app icon: a pair of white eyeglasses seen from the front, with a magnifying loupe flipped down on a hinged arm in front of the right lens, on a deep indigo background">

A native macOS app for finding, reading, and deciding on GitHub pull requests without the web page.

It was called GitHub PR Explorer until 2026-11-29. The code's names follow the new one: the Swift package `pr-inspector` and its modules, the executable `pr-inspector`, `pr-inspector-ctl`, the `PR_INSPECTOR_*` variables, and the folder `~/Library/Application Support/pr-inspector/`. On its first launch after the rename, the app or `pr-inspector-ctl`, whichever runs first, moves the earlier folder, `~/Library/Application Support/github-pr-explorer/`, to the new name, so settings, lists, their history and the index carry over. The repository is `lubelski/pr-inspector`, and releases and the update feed are published there. It was `lubelski/github-pr-explorer`, and GitHub redirects that address, so a copy installed before the rename still finds its updates. Two names stay as they were. The bundle identifier is still `dev.lubelski.github-pr-explorer`, so an installed copy keeps updating and keeps what macOS remembers for it. The self-signed certificate `scripts/bundle.sh` looks for keeps its name, `github-pr-explorer development`, because it names an item in the Keychain. The app's file name is `PR Inspector.app` from the release after the rename. A copy installed as `github-pr-explorer.app` keeps that file name when it updates, because Sparkle installs over the path the app runs from.

The core library, a large set of mock data, and two kinds of window are built. The main window is a navigation list, Pull Requests and then your saved lists, then the list of pull requests as a table of tall rows, and it never shows a diff. The details pane that sat beside the list went on 2026-11-30. The window is the system's split view, list and table: a double-click or Return opens what is selected, one pull request or several, each in its own window, the column edges drag, and the lists reorder by dragging and are renamed, edited, duplicated and deleted from their right-click menu. The button with the sliders at the right of the list's header opens the view editor, one large popover that holds everything a list is: its name and description, its filter's sets of conditions with a live count, its sort levels and its grouping. A change shows in the list at once and the header says Edited, or Filtered on Pull Requests, until Save keeps it or Revert drops it; Save as New List… and Delete List… are in its footer. On Pull Requests the sort and grouping are kept as soon as they change, and only the filter waits for Save List… or Clear. The table has seven columns under a header: Pull Request (the repository with its number, very light, the title on up to two lines, `branch → target` and the labels), Size (files, lines added and removed, as one total, or with a size breakdown switched on in Settings, Size Breakdowns, a line for each kind of file and the sum under a rule), Opened (the author's face and login, and how long ago), Reviewers (a stack of faces with the count of people and teams under it; resting the pointer on it lists everyone with their state in GitHub's words), Status over Merge, Review over the comment total, and Checks (running, failed, passed) over the last push. A click on a column's header that sorts changes the list's sort, as the view editor does. A selected row is a light tint with a bar at its leading edge, so it keeps its colors. When the columns need more room than the window has, the table scrolls sideways. Resting the pointer on a state shows all four with what each means and how long it has had its status. Until 2026-11-30 a row had one status badge, chosen from 14 values by an order of precedence; the states replaced it, so a draft with conflicts and failed checks says all three. A pull request opens in a window of its own, from Return, a double-click, Open in Window in its row's right-click menu, or File, Open in Window. It is a set of lenses, each a tab: a header says who and where in the row's words, with a name over each fact, and under it a main area and a sidebar side by side, with a handle between them that sets the sidebar's width. Each has its own strip of tabs: Changes, Checks, Conversation and Commits in the main area and Description in the sidebar, until a tab is dragged from one strip to the other, where it then lives. A click or Command-1 to Command-5 chooses a tab wherever it is, and the sidebar toggle at the header's right end shows and hides the sidebar. Changes is the diff, grouped by folder, under a toolbar whose Files toggle shows the list of files beside it and whose kinds of file filter it. A new window opens with its tabs, sidebar and list of files as the last one was left. Several can be open at once. Command-Return opens it on GitHub, as do Open on GitHub in its row's menu, in File and in the pull request window's title bar; the row's menu also copies its link, branch name or number, and opens its repository, its checks and its opener's profile on GitHub. In a row, a Command-click on something it names on GitHub opens that: the repository, the number, either branch, a label, a face, the checks or the comment total. In the pull request window a plain click does, and each file has a ↗ that opens it at the pull request's last commit. The app only hands these addresses to the browser. Both work from the mock data with no network and no sign-in, or read real pull requests through the `gh` login. Settings is a window of its own, PR Inspector Settings, opened by Settings… under the cog at the right of the title bar or Command-comma, and it stays open beside the main window. Its sidebar lists General, GitHub, Repositories, Size Breakdowns, Shorthands, Command Line Tool and Experiments, then Debugging, which opens to Sync, History and Rate Limits. Repositories is a table of the repositories you keep there, each with a switch that watches it in full, its open count, its last sync and its shorthand; a row opens the repository's own page, with its shorthand, its size breakdown and Open on GitHub. Until 2026-11-30 Settings was a sheet over the main window. Approve and Comment are shown and disabled: the app reads pull requests and does not write to GitHub yet. This repository also holds the vision, the plan, and the research.

## The idea

- **A local index.** The app keeps a copy of the pull requests you care about on this Mac. Every screen reads from that copy, so opening and searching never wait on the network.
- **A sync layer.** It fills the index from GitHub by whatever source is fastest for each fact, and records how fresh each fact is.
- **Pages people arrange.** The aim is a pull request page made of parts a person or a team arranges, and rules that pick an arrangement by repository, reviewer or files touched, using the same filters the lists use. The app does not do this today: the first version, a page drawn from a layout file with an editor for it, went with the old window on 2026-11-29, and Settings, Layouts and the layout files after it.

## Running it

Build and test the package. It needs the current Xcode and macOS.

```sh
swift build
swift test
```

`pr-inspector-ctl` reads the built-in mock world. List pull requests, show one, or export the world as JSON:

```sh
swift run pr-inspector-ctl pull-requests list --repo acme/api --state open
swift run pr-inspector-ctl pull-requests list --search "session refresh"
swift run pr-inspector-ctl pull-request show acme/api#4826
swift run pr-inspector-ctl pull-request show acme/api#4826 --json
swift run pr-inspector-ctl mock-data export /tmp/pr-inspector-mock
```

Each command takes `--help`.

### The app

`scripts/bundle.sh` builds and signs `build/PR Inspector.app`, with `pr-inspector-ctl` inside it at `Contents/Helpers/pr-inspector-ctl`. It does not install or launch it. Run the bundle rather than `swift run`, which draws in the old look.

```sh
scripts/bundle.sh
```

`scripts/render-previews.sh` draws states of the windows and of Settings to PNG files in `build/renders`, light and dark, without putting a window on screen. Use it for pull request evidence.

```sh
scripts/render-previews.sh                            # every state, about five minutes
scripts/render-previews.sh --list                     # the state names
scripts/render-previews.sh list-and-details-selected   # one state
scripts/render-previews.sh 'hard-*-main-least'         # every state a pattern matches; quote it
scripts/render-previews.sh --pr 3 list-and-details-selected  # attach to pull request 3
```

### The hard set

Beside the standard mock world, the core library has a second one, `MockWorld.hardCases`: pull requests shaped to break a layout, found in real pull requests and rebuilt with placeholder names. Each is a `MockHardCase`, such as 13 people and 6 teams asked to review, a draft with conflicts and failed checks, 97 files of repeated edits to tests and docs, a branch last pushed 26 days ago, ten months open with 136 comments, a list wrapped in a function, a title of about 250 characters, 52 checks with 31 failed, 412 files, a description that is one table, a bot author and a stack of three. It also has a repository of 300 open pull requests, `acme/platform`, beside one with a single one. It is a world of its own so the standard world, the tests built on it and the default window's references stay as they are. `HardCasesTests` pins each case's shape.

The renders draw both windows against it at each window's least, default and greatest widths: `hard-<case>-main-<width>` is the main window on the list "Hard cases" with the case selected, `hard-<case>-window-<width>` is the case's own window, and `hard-repositories-main-<width>` groups Pull Requests by repository. The widths are `least`, `default` and `greatest`; neither window has a greatest of its own, so it is 2,560 points, a window filling a 27-inch 5K display. A design pass is judged on these.

```sh
scripts/render-previews.sh 'hard-*'                    # all 105, light and dark
scripts/render-previews.sh 'hard-many-reviewers-*'     # one case, both windows, three widths
scripts/render-previews.sh --appearances light 'hard-*-window-least'
```

### Layout workflows

Beside the hard set are the layout workflows, `LayoutWorkflow.all`: named sequences of opening, selecting, grouping, narrowing, resizing and closing that have broken a layout or are likely to, such as the longest title as the main window narrows and loses its navigation list, Pull Requests grouped by repository with the last of 300 selected and then ungrouped, every case's own window at its least width, and every lens of the busiest cases. `scripts/check-layout-workflows.sh` plays each one in windows that are never put on screen and checks after every step:

- `clipped`: a marked view runs past the edge of its column, or of the window; or the content of a cell of the list's table is wider or taller than its cell, which cuts it.
- `title-lines`: a marked title takes more than three lines.
- `selection-hidden`: the selected row of the list of pull requests is not wholly in view.

A view is marked with `.layoutProbe("window.title")`, which puts a small AppKit view behind it so its frame can be read in the window. Only the workflow runner puts a probe in the environment; without one, in the app and in the renders, the modifier hands its view back untouched. The marks today are the list's header, the content of every cell of the list's table, and in the pull request window, its header's title and named facts, each area's strip of tabs (`window.tabs-main`, `window.tabs-sidebar`) and the Changes toolbar. The table's cells are SwiftUI views each in a hosting view of its own, which the window's environment does not reach, so `PullRequestTable` reads the probe from its own environment and hands it to each cell; without one it draws its cells as before. A piece that rebuilds a view moves its mark with it, or marks the new view.

Today's views fail some checks. Each such failure is listed in `docs/layout-workflows/known-failures.txt`, and the check fails only on one that is not listed, so the list is what later work has to clear. When a change fixes one, the check says it no longer fails; `--update` rewrites the list for the workflows played, and the diff shows what changed.

```sh
scripts/check-layout-workflows.sh                         # every workflow, about a minute
scripts/check-layout-workflows.sh crowded-repository-grouped
scripts/check-layout-workflows.sh --renders stack-step-through   # also draw each step into build/renders/workflows
scripts/check-layout-workflows.sh --update                # rewrite the known failures
scripts/check-layout-workflows.sh --list
```

`scripts/check-default-window-renders.sh` keeps the default window from changing by accident. It redraws a few states of the window, with every experiment off and in light only, and compares each with its reference image in `docs/reference-renders/default-window` byte for byte. The renders come out the same on every run, so any difference is a real change. Run it before merging anything that touches `Sources/`. It exits 1 and names each state that differs, and leaves the new image in `build/reference-render-check` to open beside the reference.

When the window is meant to change, run it with `--update` and commit the new references with the change, so the pull request shows them. The pinned states are the files in the folder: to pin another, add an empty file named after the state and run `--update`.

```sh
scripts/check-default-window-renders.sh             # compare
scripts/check-default-window-renders.sh --update    # rewrite the references on purpose
touch docs/reference-renders/default-window/list-widest.png   # pin another state, then --update
```

### Experiments stay in their folders

An experiment's code lives only in folders named for it, so that working on it cannot change the default window. `scripts/check-experiment-paths.sh` checks this. Give it the experiment's key. It looks at every file the branch changes from `origin/main`, committed or not, and fails on any file outside the experiment's `Experiments/<Name>/` folders, its record in `planning/experiments/`, and the paths listed under `## Seams` in that record. Run it before opening a pull request for an experiment.

```sh
scripts/check-experiment-paths.sh pullRequestWindow               # against origin/main
scripts/check-experiment-paths.sh pullRequestWindow --base main   # against another ref
scripts/tests/check-experiment-paths-test.sh                      # its test, with no network
```

### The app icon

The icon is `Resources/AppIcon.icon`, an Icon Composer file that `bundle.sh` compiles, which needs full Xcode. Its artwork is drawn by `Sources/PRInspectorCore/AppIconDrawing.swift`, which keeps four designs of inspection glasses, the eyeglass frames with a flip-down magnifying loupe that a quality control inspector wears. The shipped one, design 1, shows the glasses from the front with the loupe in front of the right lens. After changing the drawing, redraw the artwork and `docs/icon.png`:

```sh
scripts/render-icon.sh                        # the shipped design
scripts/render-icon.sh 2                      # design 2 instead
scripts/render-icon.sh --previews /tmp/icons  # every design at 1024, 256, 64 and 32 px, and a contact sheet
```

## Installing

There is no installer yet. Download the zip from the [latest release](https://github.com/lubelski/pr-inspector/releases/latest), unzip it, and move `PR Inspector.app` to `~/Applications` or `/Applications`. Releases are signed with a Developer ID and notarized, so macOS opens them without a warning.

## Updates and releases

A release build updates itself with [Sparkle](https://sparkle-project.org). It checks about once a day and downloads a newer release without asking. It does not relaunch while you work: a small "Restart to update" button appears at the right end of the title bar, beside the version. Click it to relaunch into the new version, or leave it and the update installs the next time the app quits. If automatic downloads are off, the button says "Update available" and opens Sparkle's window. **Check for Updates…** is in the app menu. A build from `bundle.sh` alone has no feed and never updates itself.

Releases are cut on the owner's Mac by `mac-app-release-poller`, which watches `main` and releases when files that ship change. By hand, when the owner asks:

```sh
scripts/release.sh --check          # say whether this Mac can release now, and change nothing
scripts/release.sh 1.2.0 --dry-run  # build the zip and appcast.xml into build/release, publish nothing
scripts/release.sh 1.2.0            # build, sign, notarize, and publish v1.2.0 from main
```

- A release is a GitHub Release with the zipped app and `appcast.xml`, the feed. Installed copies read the feed from the latest release, so the repository must stay public. The one-time setup is at the top of the script.
- The version is the release tag. The build number is the commit count, which Sparkle compares, so releases are built from `main` only.
- The update signing key is shared with the owner's other Mac apps. The public half is `scripts/sparkle-public-key.txt`.

## Configuration

Everything that can be configured is a plain file in one folder, so you, an editor, or a coding agent can change it. The app's Settings (Command-comma, or Settings… under the cog at the right of the title bar) writes the same files. The app watches the folder and applies a change as soon as a file is saved.

The folder is:

```
~/Library/Application Support/pr-inspector/config/
```

The app creates it on first run. It holds:

| File | What it holds |
|---|---|
| `settings.json` | `formatVersion` (always `1`), `appearance` (`system`, `light`, `dark`), `updatesAutomatically` (`true` or `false`), `pullRequestSource`, `syncIntervalSeconds`, `watchedRepositories` (repositories whose every open pull request is synced, switched on in Settings, Repositories), `unwatchedRepositories` (repositories kept in Settings, Repositories with their switch off; one in both lists is watched), `sizeBreakdown` (the size breakdown the list's Size column shows for every repository, by its id in `file-kinds.json`: `total`, the default, shows the total alone, and `code-tests-docs` a line each for code, tests, docs and other files, then the sum), `sizeBreakdownByRepository` (`owner/name` to a breakdown's id, for repositories with their own), the pull request window's diff, which its Changes lens's controls set: `diffHidesWhitespace` (`false` by default; lines that changed only in spaces and tabs show as unchanged, and each file says how many changed lines that leaves), `diffMarksChangedWords` (`true`; a line where a few words changed shows once with the words marked, and `false` shows the old line above the new), `diffGraysUnchangedLines` (`true`), `diffShowsLineNumbers` (`false`), `diffCodeSize` (points, 9 to 16, `11` by default) and `diffLineSpacing` (`compact`, `standard` or `roomy`), and `experiments` (names to `true`, each off by default; there are none right now, so it is `{}`. The names of experiments that have ended, `paneStackWindow`, `pullRequestWindow` and `listAndDetailsWindow`, are still read without a problem and dropped). Only `formatVersion` is required: a key left out takes its default. `hidesBotEventsInActivity` and `defaultLayout` are no longer settings: a file that still has either loads, and the key is ignored. |
| `shorthands.json` | Short names drawn in place of repositories, people and organizations, such as `Web` for `acme/web`: `formatVersion` (`1`) and `shorthands`, a list of `{"kind": "repository", "person" or "organization", "for": "owner/name", a login or an organization's name, "shorthand": "Web"}`. Display only. Missing means none. Settings, Shorthands sets them. |
| `lists.json` | The lists of the navigation list, below Pull Requests, in its order, under `lists`. Each has an `id`, a `name`, a `filter`, and optionally `showsAsTab` (kept from when the window had tabs; nothing reads it now). A filter is `sets` joined by OR, each holding `conditions` joined by AND; a condition is a `field`, an `operator` (`is` or `isNot`) and `values` that are alternatives. Pull Requests is built in, always first, and not among them; its id on the command line and over MCP is `pull-requests`. A list may also have a `description`, one line shown quietly in the list's header after the count; `sortLevels`, such as `[{"by": "checks"}, {"by": "updated", "direction": "ascending"}]`, where `by` is `updated`, `created`, `size` (lines added plus removed), or one of the four states, `status`, `merge`, `review` or `checks`, each in the order of its values (status: open, in merge queue, draft, merged, closed; merge: clean, conflicts, behind, unknown, then merged and closed ones; review: approved, changes requested, review required, no rule; checks: any running first, then any failed, then any passed, then none), and `direction` is `descending` (the default: newest, largest or the first value on top) or `ascending`, later levels breaking ties and the most recently updated first after the last; and `grouping`, such as `{"by": "repository", "order": "count", "startsOpen": false}`, where `by` is `none`, `repository`, `author`, `status`, `merge`, `review` or `checks`, and `order` is `name`, `count` (most pull requests first) or, for the four states only, `natural`, their values' own order. The order `status`, from when it was the urgency of the one badge, reads as `natural`. A list may also have `hiddenColumns`, the columns of the main window's table it turns off, such as `["size", "statusAndMerge"]`: `size`, `opened`, `reviewers`, `statusAndMerge`, `reviewAndComments` or `checksAndLastPush`. The others show and take the room. The Pull Request column always shows. `pullRequestsList` at the top holds Pull Requests' own `sortLevels`, `grouping` and `hiddenColumns`. A file without them shows each list most recently updated first, ungrouped, with every column, as before. A sort, grouping or column value the app does not have does not stop the file being used: that level, grouping, order or column is left out or takes its default, and the problem is shown. A folder with no file uses "Needs my review" and "Mine". `groupBy`, `starredOnTop` and `groupOrder` on a list, and `everything` at the top, are no longer read: a file that still has them loads, and they are ignored. A condition on `repositoryStarred` is left out when the file is read, and a set it leaves empty goes with it unless it was the only one. A filter's fields for where a pull request stands are its four states: `status` (`open`, `inMergeQueue`, `draft`, `merged`, `closed`), `merge` (`clean`, `conflicts`, `behind`, `unknown`), `review` (`approved`, `changesRequested`, `reviewRequired`, `noRule`, and `waitingOnMe` for a review requested from you) and `checks` (`running`, `failed`, `passed`, `none`). A filter written before 2026-11-30, when `status` was one badge of 14 values beside the fields `reviewState` and `draft`, still reads, translated each time the file is read and left in the file as written until the next change to it: `reviewState` as `review`, `draft` as `status`, and each former status value as the conditions closest to it, such as `mergeConflicts` as merge `conflicts`. `pr-inspector-ctl configuration-guide` lists every mapping. The status values `checking` and `threads` stand for nothing now: each is left out when the file is read, and a condition it leaves with no values goes the same way. A `stars.json` from before 2026-11-29 is left as it is and not read. Until 2026-11-29 this file was `saved-filters.json`, with the lists under `savedFilters`; see below. |
| `file-kinds.json` | The kinds of file and the size breakdowns made of them: `formatVersion` (`1`), `kinds`, in the order they are tried, each with an `id`, a `name`, an `icon` (an SF Symbol's name), an optional `description` and `paths`, `displayOrder`, the kinds' ids in the order the pull request window shows them (its tabs, the tab a folder opens on, and the totals in its Changes lens), with kinds it leaves out after it in the order they are tried, and `code`, `tests`, `docs`, `other` when it is missing, and `breakdowns`, each an `id`, a `name` and `kinds`, the kinds' ids in the order the Size column draws their lines. Each file is the first kind, from the top, with a path that matches it, and a file no kind matches is the last kind. A breakdown sorts files among its own kinds only, in that same order, and a file none of them matches counts in its last, so its lines add up to the sum and a kind another breakdown adds takes nothing from it. A path pattern reads as `.gitignore`'s do: `*` is any run of characters in one name, `?` one character, `**` any number of folders, `{a,b}` either; a pattern with no `/` matches a file's name in any folder, one with a `/` the whole path from the top; letters match whatever their case unless the pattern has a capital letter. Missing means the shipped kinds, `tests`, `docs`, `code` and `other`, which sort every path as the rule fixed in code until 2026-11-30 did (it called code App), and the shipped breakdowns, `total` and `code-tests-docs`. The display order changes no file's kind: tests are tried before code, and code is shown first. Settings, Size Breakdowns shows them and chooses a breakdown; a breakdown of your own is made in this file or with `pr-inspector-ctl file-kinds` and `size-breakdowns`. |
| `README.md` | What the folder is, where the tool is (`Contents/Helpers/pr-inspector-ctl` inside the app), and that `configuration-guide` prints the rest. Not configuration. |

A folder made by an earlier version may also hold `layouts/`, with layout files that once drew the pull request page. The app no longer reads them, so they do nothing and are never reported as a problem, even one that is broken. The app leaves them as they are.

The JSON Schemas are [schemas/settings.schema.json](schemas/settings.schema.json), [schemas/shorthands.schema.json](schemas/shorthands.schema.json), [schemas/lists.schema.json](schemas/lists.schema.json), and [schemas/file-kinds.schema.json](schemas/file-kinds.schema.json). Every property is described there.

A file that does not validate is never applied. The app keeps using the last version of it that worked and shows the problem, with the file, where in it, and what is wrong, in Settings and in `config validate`. A key the format does not have counts as a problem, so a misspelled setting is reported instead of ignored.

### From saved-filters.json to lists.json

Until 2026-11-29 the lists' file was `saved-filters.json`, with the lists under `savedFilters`, and Pull Requests' id was `everything`. The app at launch, or `pr-inspector-ctl` or its MCP tools before the first change they make to the folder, whichever comes first, moves such a file once, through `ConfigurationStore`. A command that only reads, such as `config path`, `config validate` or `lists list`, never moves it: until it is moved, `saved-filters.json` is read where it is.

- Only `saved-filters.json` is there: it is checked, rewritten as `lists.json` with `savedFilters` renamed `lists` and every other key kept, the retired ones too, and checked again against the original. `lists.json` is put in place with one rename that refuses to replace a file already there. Then `saved-filters.json` is removed and both changes are recorded as one version, "Moved saved-filters.json to lists.json…". The earlier file is removed only when History already holds it exactly as it is; without working history it is left beside `lists.json`. A `$schema` link that names `saved-filters.schema.json` is pointed at `lists.schema.json`. A list whose id was `pull-requests`, now Pull Requests' id, is given another, such as `pull-requests-2`, and the version says so.
- Both files are there: `lists.json` is used, and `saved-filters.json` is left as it is, not read, and shown as a problem that refuses nothing, until you delete it.
- `saved-filters.json` does not validate: nothing is moved or changed. It is still read, as any refused file is, with the last version that worked in use and the problem shown under its name. Once it is fixed, the next start moves it. Until then a change to the lists is refused, so nothing writes `lists.json` over it.
- The move fails part way: `saved-filters.json` is still there and still read, and the next start tries again.

Restoring a version from before the move brings its lists back as `lists.json`: the whole folder, `lists.json` alone, or `saved-filters.json` by that name. A window that remembered Pull Requests by `everything` opens on Pull Requests.

### The folder's README

The app writes `README.md` when the folder has none. A folder made by an earlier version keeps the text that version wrote, which may name files and commands that are gone. So the app at launch, or `pr-inspector-ctl` and its MCP tools before a change they make, replaces the README with the current text when its bytes are exactly a text an earlier version wrote, and records that as a version, "Updated README.md…". The app knows each of those texts by its SHA-256 digest. A README anyone has edited, even by one character, or one that is a link, is left as it is. A command that only reads never replaces it.

### History

The folder is a local git repository with no remote. Every valid change is committed, whoever made it, with a message saying what changed and a `Changed-By:` line saying who: `Settings window`, `main window` (such as saving, moving or renaming a list), `pull request window` (such as Hide Whitespace in the Changes lens), `edited on disk` (an agent, an editor, or you), `ctl`, `MCP`, or `app`. A file that does not validate is left out of the commit until it is fixed. Restoring a version adds a new version, so nothing is lost. History runs `/usr/bin/git` with its own identity and with your git configuration switched off, so it never reads or changes your git setup. If git is missing, the files are still saved and Settings, Debugging, History says why versions are not being kept.

### From the command line

The tool ships inside the app. In a copy installed in `/Applications`, it is:

```
/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl
```

The app's name has a space in it, so quote the path in a shell, or link the tool onto your PATH:

```sh
"/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl" --version
ln -s "/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl" ~/bin/pr-inspector-ctl   # any folder on your PATH
```

Settings, Command Line Tool shows the tool's path in the copy that is running, wherever it is installed, and an MCP server configuration that runs it, each with a button that copies it, to paste into a coding agent's configuration. A copy in `~/Applications` has it at the same place under that folder. `--version` prints the version, build and commit of the app it ships in, the same ones the app shows, and an update to the app updates the tool with it. The commands below are written as if the tool is on your PATH.

Every command takes `--config <folder>` to use another folder, which is how the tests run.

An agent setting the app up starts with `pr-inspector-ctl configuration-guide`. It prints where the folder is, each file and what it holds, every filter field with its operators and values (and for a repository, an organization or a person, what form a value takes), the sort and grouping keys, the general settings with their values and defaults, which command and MCP tool changes each thing, and a worked example of adding a list. `--json` prints the same as JSON. It is built from the definitions the app and the validator use, so it cannot fall behind them, and it reads and changes nothing.

```sh
pr-inspector-ctl configuration-guide              # start here (--json for JSON)
pr-inspector-ctl config path                      # where the folder is
pr-inspector-ctl config validate                  # every file; exits 1 when any has a problem
pr-inspector-ctl config show                      # settings, lists, shorthands, problems (--json for JSON)
pr-inspector-ctl config set appearance dark       # also updatesAutomatically, pullRequestSource, syncIntervalSeconds, watchedRepositories, unwatchedRepositories
pr-inspector-ctl config set diffHidesWhitespace true   # and the other diff settings, such as diffCodeSize 12 or diffLineSpacing roomy
pr-inspector-ctl config history --limit 10        # id, time (UTC), who, what (--json for JSON)
pr-inspector-ctl config diff 1a2b3c4              # what a version changed
pr-inspector-ctl config restore 1a2b3c4           # the whole folder as it was then
pr-inspector-ctl config restore 1a2b3c4 settings.json   # one file
pr-inspector-ctl shorthands list                  # every shorthand, and any two that share one
pr-inspector-ctl shorthands set repository acme/web Web
pr-inspector-ctl shorthands set person ada-park Ada
pr-inspector-ctl shorthands set organization globex Gx
pr-inspector-ctl shorthands remove person ada-park
pr-inspector-ctl repositories list                # Settings, Repositories: each one, watched or not (--json for JSON)
pr-inspector-ctl repositories watch acme/api      # watch it in full, adding it if it is not there
pr-inspector-ctl repositories unwatch acme/docs   # stop watching it in full, and keep it listed
pr-inspector-ctl repositories remove acme/docs    # take it out; its shorthand and size breakdown stay
pr-inspector-ctl size-breakdowns list                  # every breakdown, and which is in use where (--json for JSON)
pr-inspector-ctl size-breakdowns use code-tests-docs   # for every repository
pr-inspector-ctl size-breakdowns use total --repository acme/docs
pr-inspector-ctl size-breakdowns clear acme/docs        # back to the one for every repository
pr-inspector-ctl file-kinds list --json                # the whole file-kinds.json, or the shipped one, to start a hand edit from
pr-inspector-ctl file-kinds set generated --name Generated --icon gearshape.2 --path '**/__generated__/**' --path '*.generated.*'
pr-inspector-ctl size-breakdowns set generated-or-not --name "Generated or not" --kinds generated,other
pr-inspector-ctl file-kinds match api/__generated__/schema.ts --breakdown generated-or-not
pr-inspector-ctl file-kinds display-order code,tests,docs,other   # the pull request window's order; --shipped goes back to it
pr-inspector-ctl lists list                       # id, count, name, plain words
pr-inspector-ctl lists evaluate --filter '{"sets": [{"conditions": [{"field": "merge", "values": ["conflicts"]}, {"field": "review", "values": ["approved"]}]}]}'
pr-inspector-ctl lists add conflicts --name "Conflicts" --filter '{"sets": [{"conditions": [{"field": "merge", "values": ["conflicts"]}]}]}'
pr-inspector-ctl lists change conflicts --name "Needs a rebase"
pr-inspector-ctl lists change conflicts --description "Branches that conflict" --sort checks,updated:ascending
pr-inspector-ctl lists change conflicts --group-by repository --group-order count --groups-start closed
pr-inspector-ctl lists change conflicts --hidden-columns size,statusAndMerge   # none shows every column
pr-inspector-ctl lists change pull-requests --group-by status   # Pull Requests: only sort, grouping and columns
pr-inspector-ctl lists move conflicts 1           # 1 is first after Pull Requests
pr-inspector-ctl lists remove conflicts
pr-inspector-ctl sync check                       # the gh login and its account; two small requests, saves nothing
pr-inspector-ctl sync run                         # one sync from GitHub now; writes the index, never the configuration
pr-inspector-ctl sync status                      # how the last sync went, from the index; no network (--json for JSON)
```

The sync reads pull requests from GitHub through the `gh` login on this Mac, and the tool and the app never ask for a token or store one. `sync check` and `sync run` are the only commands that use the network, and every `sync` command takes `--index <folder>` to use another index folder. `sync run` is refused while the app is running with `pullRequestSource` set to `github`: the app then syncs on its own, keeps its index in memory and saves it after each run, so a sync from the tool would be written over at the app's next save and would spend the rate limit twice. `sync status` then shows how the app's last sync went.

### Over MCP

`pr-inspector-ctl mcp` is an MCP server over standard input and output. Its instructions tell an agent to call `configuration_guide` first, which gives the same guide as `configuration-guide` (`json: true` for JSON). Its other tools do what `config`, `lists`, `shorthands` and `sync` do, through the same code, and record a change in the history as made by `MCP`:

- The general settings and the history: `configuration_show` (as `config show --json`), `setting_set` (`key` and `value`; the value may be a string, `true` or `false`, a number, or for `watchedRepositories` and `unwatchedRepositories` a list), `configuration_validate`, `configuration_versions_list` (`limit`), `configuration_version_diff` (`version`) and `configuration_version_restore` (`version`, and optionally one `file`).
- The lists: `lists_list`, `list_show`, `filter_evaluate`, `list_add`, `list_change`, `list_move` and `list_remove`. `list_add` and `list_change` take `description`, `sortLevels`, `groupBy`, `groupOrder`, `groupsStartOpen` and `hiddenColumns`.
- The shorthands: `shorthands_list`, `shorthand_set` and `shorthand_remove`.
- The repositories in Settings, Repositories: `repositories_list`, `repository_watch` (`repository`, and `watch` false to keep it listed with watching off) and `repository_remove`, as `repositories` does.
- The size breakdowns and kinds of file: `size_breakdowns_list`, `size_breakdown_use` (`breakdown`, and optionally `repository`), `size_breakdown_clear`, `size_breakdown_set`, `size_breakdown_remove`, `file_kinds_list`, `file_kind_set`, `file_kind_remove`, `file_kinds_display_order` and `file_kinds_match`, as `size-breakdowns` and `file-kinds` do.
- The sync: `sync_status`, `sync_check` and `sync_run`, as `sync status`, `sync check` and `sync run`.
  - `sync_status` reads the index and the settings and uses no network. While a sync `sync_run` started is running, it says so and shows how far it has got. It also says whether `pullRequestSource` is `github` and whether the app is running.
  - `sync_check` asks `gh` for its token and GitHub whose it is, two small requests, and saves nothing. When `gh` is missing or signed out it is an error that says what the person has to do, such as run `gh auth login` in Terminal. Signing in is the one step an agent cannot take.
  - `sync_run` starts one sync in the background of the server and answers at once, since the server answers one request at a time and a first sync can take a few minutes. `waitSeconds` (up to 50) waits that long for it to finish first. Follow it with `sync_status`. Only one runs at a time. It is refused, with nothing started, when `gh` has no login, and when the app is running with `pullRequestSource` `github`, as on the command line. The sync stops if the server stops; what it saved stays.

To take a new copy from placeholder data to real pull requests over MCP: `sync_check`, then `setting_set` with `pullRequestSource` `github` (and `repository_watch` for each repository that should be read in full), then, when the app is not running, `sync_run` and `sync_status`. A running app starts syncing as soon as the source changes.

For an installed copy, give the MCP client the tool's full path. The path is one JSON string, space and all:

```json
{"mcpServers": {"pr-inspector": {"command": "/Applications/PR Inspector.app/Contents/Helpers/pr-inspector-ctl", "args": ["mcp"]}}}
```

With the tool linked onto your PATH, `"command": "pr-inspector-ctl"` is enough.

From a checkout, put `swift run` in front of each command. Built that way, outside the app, `--version` says `dev (0) · unbundled`.

## Working in this repo

What a session new to the repository needs first:

- Build in a worktree under `.wt/`, never in the main checkout: `git worktree add .wt/wt-NN -b <branch> origin/main`. A new worktree's first `swift build` takes well under a minute, and `swift test` runs every suite in a few seconds. `swift build --build-tests` lists compile errors in the tests without running them.
- The mock data is in `Sources/PRInspectorCore/Mock/`. A pull request there is a `MockPullRequestSpec`, and `MockPullRequestFactory` fills in everything a spec leaves out from a generator seeded by the pull request's reference. So a change to the factory can change every pull request after it: check that the standard world is the same with `swift run pr-inspector-ctl mock-data export <folder>` before and after, and `diff -r` the two folders. `swift run pr-inspector-ctl pull-requests list --source mock` prints every mock pull request with its four states, a quick way to see what the world holds.
- A file's kind is `FileKinds.kind(of:)` (`Configuration/FileKinds.swift`), read from `file-kinds.json`; `FileKinds.standard` is the shipped set, and a size breakdown sorts among its own kinds with `kind(of:in:)`. Kinds are tried in `kinds` order and shown in `displayKinds` order; the pull request window's folders and totals use the second. A folder named `test`, `tests`, `testing`, `spec`, `fixtures` and the like makes every file in it a test, a `.md` file in `docs/testing/` too. `FixedRuleUntil20261130` in `PullRequestFileGroupsTests` is the rule as it was fixed in code, and a test checks the shipped kinds still sort every mock path as it did. Patterns are `PathPattern`; `pr-inspector-ctl file-kinds match <path>...` shows what a path is.
- A row's Size cell is one line, or with a breakdown a line per kind, a rule and the sum: `PullRequestTableRow.sizeLines`, with `PullRequestTableMetrics.sizeCell(lines:)` for its height. Renders turn a breakdown on with `ListAndDetailsPreviews.window(..., sizeBreakdowns:)`; `hard-<case>-main-breakdown` draws the hard set with "Code, tests, docs" on.
- Changing `ConfigurationReadme.text` fails `ConfigurationReadmeTests` until the old text's digest is added to `earlierTextDigests` and the new one pinned; the failure message prints both.
- Render states are in `ListAndDetailsPreviews`, `PullRequestWindowPreviews`, `HardCasePreviews` and the Settings previews, each a name, a size and a view. `scripts/render-previews.sh <name>` draws one into `build/renders` (`--appearances light` for one appearance, `--list` for the names); look at the PNG before attaching it.
- The main window's list is AppKit's `NSTableView` (`PullRequestTable`) with a SwiftUI view per cell (`PullRequestTableCells`). What a row shows is `PullRequestTableRow` in the core library, and a row's height is worked out, not measured from the cells: `PullRequestTableMetrics` gives each line's height and `PullRequestTableTitleFit` counts the title's lines. A cell that draws a new line adds it to the metrics, or the row cuts it off.
- A render's window is never in front, so a selected row draws as it does behind the front window; `.environment(\.listSelectionLooksFocused, true)` draws it in front (`list-and-details-selected-front`). Clicks cannot be checked offscreen: a synthesized click does not reach a table in a window that is never in front, a stock `NSTableView` included. Keys sent with `NSWindow.sendEvent` do, and so do clicks on the table's header.
- A filter in Swift code (`FilterCondition(...)`) is never translated. Only a filter read from JSON goes through `PullRequestFilter.init(from:)`, which turns former fields and values into today's (`FormerFilterConditions`). A test of an old filter writes it as JSON.
- An address on GitHub is built in the core library (`GitHub/GitHubAddress.swift`, and `PullRequestAddresses` on a row), and the app opens one only through the `gitHubOpener` in the environment (`GitHubLinks.swift`), so a check can put a recording opener in its place. A part of a row's cell becomes a Command-click link with `.listRowLink(address)`; in the pull request window, `GitHubLink` is a plain-click link.
- A click on the table cannot be checked offscreen even by calling its `mouseDown` directly: `clickedRow` stays -1 in a window that is never in front. What happens before the table sees a click can be: `PullRequestTableView.opensLink(_:)` takes a synthesized event and says whether it is a link's. A right-click's menu can be built with `table.menu(for:)` and its delegate's `menuNeedsUpdate`; the header's menu of columns the same way with `table.headerView?.menu(for:)`, and choosing an item with `NSApp.sendAction` reaches the model, so a probe in `PreviewRenderer.draw` can read the columns' widths after.
- A list's columns are part of its `ListArrangement` (`hiddenColumns`), beside the sort and grouping, so whatever carries the sort carries them too: the trial, Revert and Save, Pull Requests' `pullRequestsList`, `lists change` and MCP. The table fits the columns in `PullRequestTableView.fitColumns`, which the scroll view calls when its width changes and after a column is turned on or off.
- In a render, `ListAndDetailsPreviews.window(_:replacing:...)` builds a model with no configuration store, so a change to Pull Requests' sort or columns is refused and put back, and Save is disabled. A render that needs them writes to a temporary store through `SavedFilterPreviews.app`.
- AppKit's main menu takes a key it matches even when the item is disabled (checked with a plain `NSMenu`), so a key with no Command, such as Return for File, Open in Window, is set on its item only while it applies, or it eats Return in every text field.
- Settings is a window (`SettingsWindow`, `SettingsWindowView`) with its sections in `SettingsSection`, in sidebar order; a group such as Debugging lists its sections as `children`, and choosing the group shows the first. `SettingsNavigation` holds the section and an open repository's page. A Settings render is the window itself: `SettingsPreviews.window(model, section, repository:)`, at `SettingsWindowView.size` or taller. An offscreen `List` draws no selection, so the sidebar draws the selected row itself while rendering (`settingsPreviewSelection`).
- A SwiftUI `Table` in a Settings section gives its last column the room left and runs it under the table's edge: a control at the end of the last column needs trailing padding, and a separate narrow last column was squeezed out of sight in the renders.
- The diff's lines are worked out in the core library, not in views: `DiffDocument` parses a file's patch once and holds a `DiffLayout` for each choice of whitespace hidden and changed words marked, and `WordDiff` compares two lines word by word. The lens only draws them (`DiffRows.swift`), from `DiffSettings`, which is six keys of `settings.json` that `AppModel.changeDiffSettings` writes through `ConfigurationModel`. A render passes settings to `PullRequestWindowPreviews.window(..., diff:)`; `pull-request-window-diff-helpers-*`, `-whitespace-*` and `-code-*` draw each helper, on a pull request made for them (`diffHelpers`) and on the hard set's list wrapped in a function.
- In the Changes lens each file is a card of its own, built of lazily drawn rows: the header (`PullRequestWindowFileHeader`) draws the card's top, each line draws its sides (`cardSides()`), and `PullRequestWindowCardFoot` its bottom; folded, the header is the whole card. What is folded is `PullRequestWindowFolds`, window state held by `PullRequestWindowView`; a render folds with `PullRequestWindowPreviews.window(..., folds:)` (`pull-request-window-cards-folded`, and `-filtered` with a kind hidden too). A fold says "folded" and the kind filter "hidden", so a folder's bar can say both. Syntax colors are a tone per kind of line in four steps of lightness: `SyntaxTint.Kind.step` in the core library, the hex values in `DiffColors.palette` (`pull-request-window-syntax-mixed-*` draws them).
- A description's tables are `NSTextTable`s in `MarkdownTextView`; `hard-bot-author-window-default` and `hard-description-one-table-window-*` draw one that fits and one that does not.
- A description's images are `MarkdownImage` in the core library, from `![alt](url)` or `<img>` on a line of their own, and keyed by GitHub's asset UUID where the address has one. What each image is (pending, failed or ready) is `DescriptionImageLibrary` on `AppModel`; a description asks it for the ones it lacks with `want`, and its source decides what to do. Mock mode draws placeholders (`MockDescriptionImages`); a render sets states with `PullRequestWindowPreviews.window(..., images:)`, and `pull-request-window-description-images*` draws them. A drawn image is an `NSTextAttachment`, sized by `MarkdownTextBuilder.displaySize`.
- In GitHub mode the source is `DescriptionImageFetcher` (`Sources/PRInspectorCore/Images/`), started by `SyncModel`. It asks `GitHubSync.bodyHTML(of:)` for the rendered description, which names each image by a signed address good for about five minutes or by GitHub's proxy, downloads with no token through `URLSessionDescriptionImageTransport` (only `DescriptionImageHosts`, redirects included), checks the bytes with ImageIO and keeps the file in `DescriptionImageStore`, `images/` beside the index. A sync run never fetches an image. `DescriptionImageFetcherTests` answers from `FakeImageTransport`, and from a stub `URLProtocol` for the real transport. Requests to GitHub go one at a time through `takeRequestTurn`, so a `bodyHTML` asked for during a run waits its turn.
- A click on a description image, or its alt text, opens `DescriptionImagePreview` as a sheet. Each image row carries a `pr-inspector-image://open?key=…` link, which `MarkdownNSTextView.clicked(onLink:at:)` catches. The steps it lists come from `DescriptionImageFetcher.reports` and the library's own notes. `description-image-preview-*` draws it loaded, failed and in a mode where nothing fetches images.
- After adding a type or changing an initializer's default arguments in the core library, an incremental `swift build` can fail to link the app with an undefined symbol from an old object. Touch the app file that calls it and build again.
- `scripts/check-default-window-renders.sh` can fail on every state after a system or SDK update with no change in the code. To tell that from a change, run it on `main` too and `cmp` the two `build/reference-render-check/` folders.
- `swift test` builds for debug, but the app ships built for release, and the two can behave differently around concurrency. When a test passes and the app still fails, run the suite with `swift test -c release -Xswiftc -enable-testing`. That is how the download loop that sometimes started no downloads was found.
- Under the Changes tab's strip is its toolbar (`PullRequestWindowChangesToolbar`, probe `window.changes-toolbar`), in whichever area Changes lives: the Files toggle, the kinds of file as filters and Aa, whose popover holds the diff's settings. The kind filter is window state, `PullRequestKindFilter` in the core library, passed to `PullRequestWindowView(..., kindFilter:)`; renders hide kinds with `PullRequestWindowPreviews.window(..., kindsHidden:)`. Its toggles fall back through `ViewThatFits`, losing their line counts, then scrolling. A control added there needs room at the least width, or `scripts/check-layout-workflows.sh` reports the bar clipped.
- The pull request window's main area and sidebar, which tab is where and chosen, the sidebar's width and whether it and the list of files show, are `PullRequestWindowArrangement` in the core library, kept in `UserDefaults` beside `DiffMode`; its changes (`moving`, `choosing`, `showingSidebar`) are tested there, and the window only draws them (`PullRequestWindowAreas.swift`). A render passes one to `PullRequestWindowPreviews.window(..., arrangement:)`, and a tab being dragged with `tabDrag:`, since a drag cannot be made offscreen: `pull-request-window-areas-<width>`, `-sidebar-hidden`, `-changes-in-sidebar`, `-files-shown` and `-tab-dragging` draw them. Command-1 to 5 are on faceless buttons (`PullRequestWindowTabKeys`), not the tabs, so a tab in a hidden sidebar is still reached. Layout workflows move tabs with `.moveTab`, `.showSidebar` and `.showFiles`. What the header and each lens read is in `PullRequestWindowLensContent.swift`, testable without SwiftUI.
- The pull request window's title bar is AppKit (`PullRequestWindowTitleBar.swift`): it holds only the centered label, repository and number then title, and the header's right end holds Approve and the sidebar toggle (`PullRequestWindowActions.swift`). Approve is an `NSSegmentedControl`, because SwiftUI's `Menu` and AppKit's `NSComboButton` enable or disable the whole split button and Approve must stay disabled while View on GitHub works. Its menu cannot be drawn offscreen.
- In a `LazyVStack`, two rows with the same identity draw once and the rest vanish: a `ForEach` by position inside another `ForEach` repeats its ids from one group to the next. Put a group's heading and rows in one view, as the Checks lens does.
- Before a pull request that touches `Sources/`: `swift build`, `swift test`, `scripts/bundle.sh`, `scripts/check-default-window-renders.sh`, and for a change to a window, `scripts/check-layout-workflows.sh`.
- The layout workflows are data in `Sources/PRInspectorCore/Mock/MockLayoutWorkflows.swift`; the runner and the probe are in `Sources/pr-inspector/LayoutWorkflows/`. To see what a failing step looks like, run the check with `--renders` and the workflow's name.

## Where things are

| File | What it holds |
|---|---|
| [VISION.md](VISION.md) | What the app is for and what a change is judged against. It changes rarely, and only with the owner. |
| [PLAN.md](PLAN.md) | What is being worked on now, what comes next, and the open questions. It changes freely. |
| [planning/decided.md](planning/decided.md) | What is settled, and how each settled part behaves. |
| [planning/ideas.md](planning/ideas.md) | Ideas the owner has raised. None is a plan. |
| [planning/research/](planning/research/) | What was learned about GitHub's data sources and about existing tools. |
| [AGENTS.md](AGENTS.md) | How to work in this repository. |
| [Sources/PRInspectorCore/](Sources/PRInspectorCore/) | The models, a pull request's four states (`Derived/PullRequestStates.swift`), what a row of the list shows (`ListAndDetailsWindow/PullRequestTableRow.swift`), the filter language and how a filter from before them reads (`Derived/FormerFilterConditions.swift`), the index protocol, and the mock worlds in `Mock/`: the standard one, and the hard set in `MockHardCases.swift`. |
| [Sources/PRInspectorCore/Configuration/](Sources/PRInspectorCore/Configuration/) | The configuration folder: settings, validation, the folder watcher, and history. |
| [schemas/](schemas/) | The JSON Schemas for the configuration files. |
| [Sources/PRInspectorCore/Markdown/](Sources/PRInspectorCore/Markdown/) | The description's markdown, parsed without SwiftUI. |
| [Sources/pr-inspector/](Sources/pr-inspector/) | The app: the main window in `ListAndDetailsWindow/`, with its navigation list, the list of pull requests as a table (`PullRequestTable`, `PullRequestTableCells`) and what it remembers is selected, the pull request window in `PullRequestWindow/`, the Settings window and its sections, and the offscreen renders. |
| [Sources/pr-inspector-ctl/](Sources/pr-inspector-ctl/) | The command line tool. |
| [scripts/](scripts/) | `bundle.sh`, `release.sh`, `render-previews.sh`, `check-default-window-renders.sh`, `check-layout-workflows.sh`, `prepare-render-binary.sh`, which builds the app for the scripts that run it windowless, `render-icon.sh`, and `check-experiment-paths.sh`, with its test in `tests/`. |
| [Tests/PRInspectorCoreTests/](Tests/PRInspectorCoreTests/) | Tests for both, with Swift Testing. |

The designs are in Figma: https://www.figma.com/design/XslUM40a0h5IXEs7tXtAqZ

The work is tracked in Linear: https://linear.app/interstellar-cafe/project/github-pr-explorer-b2c923a159c1
