# github-pr-explorer

<img src="docs/icon.png" width="128" alt="The github-pr-explorer app icon: a white pull request branch whose head is a magnifier's lens, on a deep indigo background">

A native macOS app for finding, reading, and deciding on GitHub pull requests without the web page.

The core library, a large set of mock data, and two kinds of window are built. The main window is a navigation list of favorites and built-in lists, then a list of pull requests, then the selected pull request's details, and it never shows a diff. Each row of the list shows the status with how long it has had it, and the lines changed by kind of file. A pull request opens in a window of its own, from Open in Window in its details or File, Open in New Window (Command-O): the diff on the left, grouped by folder, and the whole description on the right. Several can be open at once. Both work from the mock data with no network and no sign-in, or read real pull requests through the `gh` login. Settings is part of the main window. Approve and Comment are shown and disabled: the app reads pull requests and does not write to GitHub yet. The older window, with a pull request's page drawn as blocks from a layout, is no longer shown; its code is still in the repository until it is removed. This repository also holds the vision, the plan, and the research.

## The idea

- **A local index.** The app keeps a copy of the pull requests you care about on this Mac. Every screen reads from that copy, so opening and searching never wait on the network.
- **A sync layer.** It fills the index from GitHub by whatever source is fastest for each fact, and records how fresh each fact is.
- **A page made of blocks.** The description, checks, reviewers, files, diff, and threads are each a block. Press Edit Layout and every block can be dragged to a new place or a new tab.
- **Rules that pick the layout.** A team can give one repo one page and another repo a different one, down to who is reviewing or which file tree was touched. A rule is a filter, the same kind search uses.

## Running it

Build and test the package. It needs the current Xcode and macOS.

```sh
swift build
swift test
```

`github-pr-explorer-ctl` reads the built-in mock world. List pull requests, show one, or export the world as JSON:

```sh
swift run github-pr-explorer-ctl pull-requests list --repo acme/api --state open
swift run github-pr-explorer-ctl pull-requests list --search "session refresh"
swift run github-pr-explorer-ctl pull-request show acme/api#4826
swift run github-pr-explorer-ctl pull-request show acme/api#4826 --json
swift run github-pr-explorer-ctl mock-data export /tmp/github-pr-explorer-mock
```

Each command takes `--help`.

### The app

`scripts/bundle.sh` builds and signs `build/github-pr-explorer.app`. It does not install or launch it. Run the bundle rather than `swift run`, which draws in the old look.

```sh
scripts/bundle.sh
```

`scripts/render-previews.sh` draws states of the window to PNG files in `build/renders`, light and dark, without putting a window on screen. Use it for pull request evidence.

```sh
scripts/render-previews.sh                            # every state
scripts/render-previews.sh --list                     # the state names
scripts/render-previews.sh list-and-details-selected   # one state
scripts/render-previews.sh --pr 3 list-and-details-selected  # attach to pull request 3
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

The icon is `Resources/AppIcon.icon`, an Icon Composer file that `bundle.sh` compiles, which needs full Xcode. Its artwork is drawn by `Sources/GitHubPRExplorerCore/AppIconDrawing.swift`, which keeps four designs. After changing the drawing, redraw the artwork and `docs/icon.png`:

```sh
scripts/render-icon.sh                        # the shipped design
scripts/render-icon.sh 2                      # design 2 instead
scripts/render-icon.sh --previews /tmp/icons  # every design at 1024, 256, 64 and 32 px, and a contact sheet
```

## Installing

There is no installer yet. Download the zip from the [latest release](https://github.com/lubelski/github-pr-explorer/releases/latest), unzip it, and move `github-pr-explorer.app` to `~/Applications` or `/Applications`. Releases are signed with a Developer ID and notarized, so macOS opens them without a warning.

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

Everything that can be configured is a plain file in one folder, so you, an editor, or a coding agent can change it. The app's Settings (Command-comma, or Settings in the window's navigation list) writes the same files. The app watches the folder and applies a change as soon as a file is saved.

The folder is:

```
~/Library/Application Support/github-pr-explorer/config/
```

The app creates it on first run. It holds:

| File | What it holds |
|---|---|
| `settings.json` | `formatVersion` (always `1`), `appearance` (`system`, `light`, `dark`), `defaultLayout` (a layout id), `hidesBotEventsInActivity` (`true` or `false`), `updatesAutomatically` (`true` or `false`), and `experiments` (names to `true`, each off by default; there are none right now, so it is `{}`. The names of experiments that have ended, `paneStackWindow`, `pullRequestWindow` and `listAndDetailsWindow`, are still read without a problem and dropped). Only `formatVersion` is required: a key left out takes its default. |
| `shorthands.json` | Short names drawn in place of repositories, people and organizations, such as `Web` for `acme/web`: `formatVersion` (`1`) and `shorthands`, a list of `{"kind": "repository", "person" or "organization", "for": "owner/name", a login or an organization's name, "shorthand": "Web"}`. Display only. Missing means none. Right-click a row of the pull request list and choose Set Shorthand to set one from there. |
| `stars.json` | What is starred, repositories and saved filters in one list, in the favorites' order: `formatVersion` (`1`) and `stars`, a list of `{"kind": "repository" or "savedFilter", "for": "acme/api" or a saved filter's id}`. Everything's id is `everything`. Starring never changes what is synced. Missing means none. Click the star on a repository's title row in the list, on a row of Repositories or Saved Filters in the window, or in Settings, Saved Filters. |
| `layouts/<id>.json` | One page layout per file, named after its id. A new folder starts with the two that ship, `decision-first.json` and `tabbed.json`, as ordinary files: rename, change or delete them like any other. Restore Default Layouts (Settings, Layouts, or `layouts restore-defaults`) adds them back without overwriting: a changed one is kept under a new id and name. `layouts/.default-layouts-written` records that the defaults were written, so a deleted one stays deleted. A folder from before then shows the defaults it lacks without writing them, until a layout is first renamed, changed or deleted. |
| `saved-filters.json` | The saved filters, in the order Saved Filters lists them. Each has an `id`, a `name`, a `filter`, and optionally `groupBy` (one or two groupings), `showsAsTab` (kept from when the window had tabs; nothing reads it now), `starredOnTop` (starred repositories, or pull requests from them, first) and `groupOrder` (the order title rows were dragged into, one list per kind of group, such as `{"repository": ["acme/web", "acme/api"]}`). A filter is `sets` joined by OR, each holding `conditions` joined by AND; a condition is a `field`, an `operator` (`is` or `isNot`) and `values` that are alternatives. "Everything" is built in, always first, and not among them; only its view can be set, under `everything`: `{"groupBy": [...], "starredOnTop": true, "groupOrder": {...}}`. A folder with no file uses "Needs my review" and "Mine". |
| `README.md` | The same explanation, for whoever opens the folder. |

The JSON Schemas are [schemas/settings.schema.json](schemas/settings.schema.json), [schemas/shorthands.schema.json](schemas/shorthands.schema.json), [schemas/saved-filters.schema.json](schemas/saved-filters.schema.json), [schemas/stars.schema.json](schemas/stars.schema.json) and [schemas/page-layout.schema.json](schemas/page-layout.schema.json). Every property is described there.

A file that does not validate is never applied. The app keeps using the last version of it that worked and shows the problem, with the file, where in it, and what is wrong, in Settings and in `config validate`. A key the format does not have counts as a problem, so a misspelled setting is reported instead of ignored.

### History

The folder is a local git repository with no remote. Every valid change is committed, whoever made it, with a message saying what changed and a `Changed-By:` line saying who: `Settings window`, `main window` (such as Set Shorthand on a row of the list, or saving a filter), `edited on disk` (an agent, an editor, or you), `ctl`, `MCP`, or `app`. A file that does not validate is left out of the commit until it is fixed. Restoring a version adds a new version, so nothing is lost. History runs `/usr/bin/git` with its own identity and with your git configuration switched off, so it never reads or changes your git setup. If git is missing, the files are still saved and Settings, History says why versions are not being kept.

### From the command line

Every command takes `--config <folder>` to use another folder, which is how the tests run.

```sh
github-pr-explorer-ctl config path                      # where the folder is
github-pr-explorer-ctl config validate                  # every file; exits 1 when any has a problem
github-pr-explorer-ctl config show                      # settings, layouts, problems (--json for JSON)
github-pr-explorer-ctl config set defaultLayout tabbed  # also appearance, hidesBotEventsInActivity, updatesAutomatically
github-pr-explorer-ctl config history --limit 10        # id, time (UTC), who, what (--json for JSON)
github-pr-explorer-ctl config diff 1a2b3c4              # what a version changed
github-pr-explorer-ctl config restore 1a2b3c4           # the whole folder as it was then
github-pr-explorer-ctl config restore 1a2b3c4 settings.json   # one file
github-pr-explorer-ctl shorthands list                  # every shorthand, and any two that share one
github-pr-explorer-ctl shorthands set repository acme/web Web
github-pr-explorer-ctl shorthands set person ada-park Ada
github-pr-explorer-ctl shorthands set organization globex Gx
github-pr-explorer-ctl shorthands remove person ada-park
github-pr-explorer-ctl layouts list                     # by name: id, name, file, default
github-pr-explorer-ctl layouts show tabbed --json
github-pr-explorer-ctl layouts duplicate tabbed my-layout --name "My layout"
github-pr-explorer-ctl layouts rename tabbed "Review"
github-pr-explorer-ctl layouts set-default tabbed
github-pr-explorer-ctl layouts delete tabbed            # History keeps it
github-pr-explorer-ctl layouts restore-defaults --dry-run
github-pr-explorer-ctl filters list                     # id, tab or hidden, count, name, plain words
github-pr-explorer-ctl filters evaluate --filter '{"sets": [{"conditions": [{"field": "status", "values": ["mergeConflicts", "checkFailed"]}]}]}'
github-pr-explorer-ctl filters add blocked --name "Blocked" --filter '{"sets": [{"conditions": [{"field": "status", "values": ["mergeConflicts", "checkFailed"]}]}]}'
github-pr-explorer-ctl filters change blocked --group-by repository --tab false
github-pr-explorer-ctl filters change blocked --starred-on-top true
github-pr-explorer-ctl filters change everything --group-order repository=acme/web,acme/api
github-pr-explorer-ctl filters move blocked 1           # 1 is first after Everything
github-pr-explorer-ctl filters remove blocked
github-pr-explorer-ctl stars list                       # position, kind, what is starred
github-pr-explorer-ctl stars add repository acme/api
github-pr-explorer-ctl stars add savedFilter needs-my-review
github-pr-explorer-ctl stars move repository acme/api 1 # 1 is first
github-pr-explorer-ctl stars remove repository acme/api
```

### Over MCP

`github-pr-explorer-ctl mcp` is an MCP server over standard input and output. Its tools do what `filters`, `shorthands`, `layouts` and `stars` do: `saved_filters_list`, `saved_filter_show`, `filter_evaluate`, `saved_filter_add`, `saved_filter_change`, `saved_filter_move`, `saved_filter_remove`, `shorthands_list`, `shorthand_set` and `shorthand_remove`, for layouts `layouts_list`, `layout_show`, `layout_rename`, `layout_duplicate`, `layout_delete`, `layout_set_default` and `layouts_restore_defaults`, and for stars `stars_list`, `star_add`, `star_remove` and `star_move`. The general settings are not tools yet.

```json
{"mcpServers": {"github-pr-explorer": {"command": "github-pr-explorer-ctl", "args": ["mcp"]}}}
```

To make a new layout, duplicate one, edit `layouts/my-layout.json`, run `config validate`, then `config set defaultLayout my-layout`. From a checkout, put `swift run` in front of each command.

## Where things are

| File | What it holds |
|---|---|
| [VISION.md](VISION.md) | What the app is for and what a change is judged against. It changes rarely, and only with the owner. |
| [PLAN.md](PLAN.md) | What is being worked on now, what comes next, and the open questions. It changes freely. |
| [planning/decided.md](planning/decided.md) | What is settled, and how each settled part behaves. |
| [planning/ideas.md](planning/ideas.md) | Ideas the owner has raised. None is a plan. |
| [planning/research/](planning/research/) | What was learned about GitHub's data sources and about existing tools. |
| [AGENTS.md](AGENTS.md) | How to work in this repository. |
| [Sources/GitHubPRExplorerCore/](Sources/GitHubPRExplorerCore/) | The models, the status sentence, the index protocol, and the mock world in `Mock/`. |
| [Sources/GitHubPRExplorerCore/Layout/](Sources/GitHubPRExplorerCore/Layout/) | Page layouts as JSON documents, and the two that ship as defaults. |
| [Sources/GitHubPRExplorerCore/Configuration/](Sources/GitHubPRExplorerCore/Configuration/) | The configuration folder: settings, validation, the folder watcher, and history. |
| [schemas/](schemas/) | The JSON Schemas for `settings.json`, `saved-filters.json` and layout files. |
| [Sources/GitHubPRExplorerCore/Blocks/](Sources/GitHubPRExplorerCore/Blocks/) | What each block shows, worked out without SwiftUI. |
| [Sources/github-pr-explorer/](Sources/github-pr-explorer/) | The app: the main window in `ListAndDetailsWindow/`, the pull request window in `PullRequestWindow/`, Settings, the offscreen renders, and the older window's views, which nothing shows now. |
| [Sources/github-pr-explorer-ctl/](Sources/github-pr-explorer-ctl/) | The command line tool. |
| [scripts/](scripts/) | `bundle.sh`, `release.sh`, `render-previews.sh`, `check-default-window-renders.sh`, `render-icon.sh`, and `check-experiment-paths.sh`, with its test in `tests/`. |
| [Tests/GitHubPRExplorerCoreTests/](Tests/GitHubPRExplorerCoreTests/) | Tests for both, with Swift Testing. |

The designs are in Figma: https://www.figma.com/design/XslUM40a0h5IXEs7tXtAqZ

The work is tracked in Linear: https://linear.app/interstellar-cafe/project/github-pr-explorer-b2c923a159c1
