# PR Inspector

<img src="docs/icon.png" width="128" alt="The PR Inspector app icon: a pair of white eyeglasses seen from the front, with a magnifying loupe flipped down on a hinged arm in front of the right lens, on a deep indigo background">

A native macOS app for finding, reading, and deciding on GitHub pull requests without the web page.

It was called GitHub PR Explorer until 2026-11-29. The code's names follow the new one: the Swift package `pr-inspector` and its modules, the executable `pr-inspector`, `pr-inspector-ctl`, the `PR_INSPECTOR_*` variables, and the folder `~/Library/Application Support/pr-inspector/`. On its first launch after the rename, the app or `pr-inspector-ctl`, whichever runs first, moves the earlier folder, `~/Library/Application Support/github-pr-explorer/`, to the new name, so settings, saved filters, their history and the index carry over. The repository is `lubelski/pr-inspector`, and releases and the update feed are published there. It was `lubelski/github-pr-explorer`, and GitHub redirects that address, so a copy installed before the rename still finds its updates. Two names stay as they were. The bundle identifier is still `dev.lubelski.github-pr-explorer`, so an installed copy keeps updating and keeps what macOS remembers for it. The self-signed certificate `scripts/bundle.sh` looks for keeps its name, `github-pr-explorer development`, because it names an item in the Keychain. The app's file name is `PR Inspector.app` from the release after the rename. A copy installed as `github-pr-explorer.app` keeps that file name when it updates, because Sparkle installs over the path the app runs from.

The core library, a large set of mock data, and two kinds of window are built. The main window is a navigation list of built-in lists with your favorites below them, then a list of pull requests, then the selected pull request's details, and it never shows a diff. Each row of the list shows the status with how long it has had it, and the lines changed by kind of file. A pull request opens in a window of its own, from Open in Window in its details or File, Open in New Window (Command-O): the diff on the left, grouped by folder, and the whole description on the right. Several can be open at once. Both work from the mock data with no network and no sign-in, or read real pull requests through the `gh` login. Settings opens as a sheet over the main window, from Settings… under the cog at the right of the title bar or Command-comma. Approve and Comment are shown and disabled: the app reads pull requests and does not write to GitHub yet. This repository also holds the vision, the plan, and the research.

## The idea

- **A local index.** The app keeps a copy of the pull requests you care about on this Mac. Every screen reads from that copy, so opening and searching never wait on the network.
- **A sync layer.** It fills the index from GitHub by whatever source is fastest for each fact, and records how fresh each fact is.
- **Pages people arrange.** The aim is a pull request page made of parts a person or a team arranges, and rules that pick an arrangement by repository, reviewer or files touched, using the same filters the saved filters use. The app does not do this today: the first version, a page drawn from a layout file with an editor for it, went with the old window on 2026-11-29, and Settings, Layouts and the layout files after it.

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

`scripts/bundle.sh` builds and signs `build/PR Inspector.app`. It does not install or launch it. Run the bundle rather than `swift run`, which draws in the old look.

```sh
scripts/bundle.sh
```

`scripts/render-previews.sh` draws states of the windows and of Settings to PNG files in `build/renders`, light and dark, without putting a window on screen. Use it for pull request evidence.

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
| `settings.json` | `formatVersion` (always `1`), `appearance` (`system`, `light`, `dark`), `updatesAutomatically` (`true` or `false`), `pullRequestSource`, `syncIntervalSeconds`, `watchedRepositories`, and `experiments` (names to `true`, each off by default; there are none right now, so it is `{}`. The names of experiments that have ended, `paneStackWindow`, `pullRequestWindow` and `listAndDetailsWindow`, are still read without a problem and dropped). Only `formatVersion` is required: a key left out takes its default. `hidesBotEventsInActivity` and `defaultLayout` are no longer settings: a file that still has either loads, and the key is ignored. |
| `shorthands.json` | Short names drawn in place of repositories, people and organizations, such as `Web` for `acme/web`: `formatVersion` (`1`) and `shorthands`, a list of `{"kind": "repository", "person" or "organization", "for": "owner/name", a login or an organization's name, "shorthand": "Web"}`. Display only. Missing means none. Settings, Shorthands sets them. |
| `stars.json` | What is starred, repositories and saved filters in one list, in the favorites' order: `formatVersion` (`1`) and `stars`, a list of `{"kind": "repository" or "savedFilter", "for": "acme/api" or a saved filter's id}`. Everything's id is `everything`. Starring never changes what is synced. Missing means none. Click the star on a row of Repositories or Saved Filters in the window, or in Settings, Saved Filters. |
| `saved-filters.json` | The saved filters, in the order Saved Filters lists them. Each has an `id`, a `name`, a `filter`, and optionally `showsAsTab` (kept from when the window had tabs; nothing reads it now). A filter is `sets` joined by OR, each holding `conditions` joined by AND; a condition is a `field`, an `operator` (`is` or `isNot`) and `values` that are alternatives. "Everything" is built in, always first, and not among them. A folder with no file uses "Needs my review" and "Mine". `groupBy`, `starredOnTop` and `groupOrder` on a saved filter, and `everything`, are no longer read: a file that still has them loads, and they are ignored. |
| `README.md` | The same explanation, for whoever opens the folder. |

A folder made by an earlier version may also hold `layouts/`, with layout files that once drew the pull request page. The app no longer reads them, so they do nothing and are never reported as a problem, even one that is broken. The app leaves them as they are.

The JSON Schemas are [schemas/settings.schema.json](schemas/settings.schema.json), [schemas/shorthands.schema.json](schemas/shorthands.schema.json), [schemas/saved-filters.schema.json](schemas/saved-filters.schema.json), and [schemas/stars.schema.json](schemas/stars.schema.json). Every property is described there.

A file that does not validate is never applied. The app keeps using the last version of it that worked and shows the problem, with the file, where in it, and what is wrong, in Settings and in `config validate`. A key the format does not have counts as a problem, so a misspelled setting is reported instead of ignored.

### History

The folder is a local git repository with no remote. Every valid change is committed, whoever made it, with a message saying what changed and a `Changed-By:` line saying who: `Settings window`, `main window` (such as saving a filter, or a star), `edited on disk` (an agent, an editor, or you), `ctl`, `MCP`, or `app`. A file that does not validate is left out of the commit until it is fixed. Restoring a version adds a new version, so nothing is lost. History runs `/usr/bin/git` with its own identity and with your git configuration switched off, so it never reads or changes your git setup. If git is missing, the files are still saved and Settings, History says why versions are not being kept.

### From the command line

Every command takes `--config <folder>` to use another folder, which is how the tests run.

```sh
pr-inspector-ctl config path                      # where the folder is
pr-inspector-ctl config validate                  # every file; exits 1 when any has a problem
pr-inspector-ctl config show                      # settings, saved filters, shorthands, stars, problems (--json for JSON)
pr-inspector-ctl config set appearance dark       # also updatesAutomatically, pullRequestSource, syncIntervalSeconds, watchedRepositories
pr-inspector-ctl config history --limit 10        # id, time (UTC), who, what (--json for JSON)
pr-inspector-ctl config diff 1a2b3c4              # what a version changed
pr-inspector-ctl config restore 1a2b3c4           # the whole folder as it was then
pr-inspector-ctl config restore 1a2b3c4 settings.json   # one file
pr-inspector-ctl shorthands list                  # every shorthand, and any two that share one
pr-inspector-ctl shorthands set repository acme/web Web
pr-inspector-ctl shorthands set person ada-park Ada
pr-inspector-ctl shorthands set organization globex Gx
pr-inspector-ctl shorthands remove person ada-park
pr-inspector-ctl filters list                     # id, tab or hidden, count, name, plain words
pr-inspector-ctl filters evaluate --filter '{"sets": [{"conditions": [{"field": "status", "values": ["mergeConflicts", "checkFailed"]}]}]}'
pr-inspector-ctl filters add blocked --name "Blocked" --filter '{"sets": [{"conditions": [{"field": "status", "values": ["mergeConflicts", "checkFailed"]}]}]}'
pr-inspector-ctl filters change blocked --name "Blocked work" --tab false
pr-inspector-ctl filters move blocked 1           # 1 is first after Everything
pr-inspector-ctl filters remove blocked
pr-inspector-ctl stars list                       # position, kind, what is starred
pr-inspector-ctl stars add repository acme/api
pr-inspector-ctl stars add savedFilter needs-my-review
pr-inspector-ctl stars move repository acme/api 1 # 1 is first
pr-inspector-ctl stars remove repository acme/api
```

### Over MCP

`pr-inspector-ctl mcp` is an MCP server over standard input and output. Its tools do what `filters`, `shorthands` and `stars` do: `saved_filters_list`, `saved_filter_show`, `filter_evaluate`, `saved_filter_add`, `saved_filter_change`, `saved_filter_move`, `saved_filter_remove`, `shorthands_list`, `shorthand_set` and `shorthand_remove`, and for stars `stars_list`, `star_add`, `star_remove` and `star_move`. The general settings are not tools yet.

```json
{"mcpServers": {"pr-inspector": {"command": "pr-inspector-ctl", "args": ["mcp"]}}}
```

From a checkout, put `swift run` in front of each command.

## Where things are

| File | What it holds |
|---|---|
| [VISION.md](VISION.md) | What the app is for and what a change is judged against. It changes rarely, and only with the owner. |
| [PLAN.md](PLAN.md) | What is being worked on now, what comes next, and the open questions. It changes freely. |
| [planning/decided.md](planning/decided.md) | What is settled, and how each settled part behaves. |
| [planning/ideas.md](planning/ideas.md) | Ideas the owner has raised. None is a plan. |
| [planning/research/](planning/research/) | What was learned about GitHub's data sources and about existing tools. |
| [AGENTS.md](AGENTS.md) | How to work in this repository. |
| [Sources/PRInspectorCore/](Sources/PRInspectorCore/) | The models, the status sentence, the index protocol, and the mock world in `Mock/`. |
| [Sources/PRInspectorCore/Configuration/](Sources/PRInspectorCore/Configuration/) | The configuration folder: settings, validation, the folder watcher, and history. |
| [schemas/](schemas/) | The JSON Schemas for the configuration files. |
| [Sources/PRInspectorCore/Blocks/](Sources/PRInspectorCore/Blocks/) | The description's markdown, parsed without SwiftUI. |
| [Sources/pr-inspector/](Sources/pr-inspector/) | The app: the main window in `ListAndDetailsWindow/`, the navigation list, lists and chain of selections it moves through in `PaneStack/`, the pull request window in `PullRequestWindow/`, Settings and its sheet, and the offscreen renders. |
| [Sources/pr-inspector-ctl/](Sources/pr-inspector-ctl/) | The command line tool. |
| [scripts/](scripts/) | `bundle.sh`, `release.sh`, `render-previews.sh`, `check-default-window-renders.sh`, `render-icon.sh`, and `check-experiment-paths.sh`, with its test in `tests/`. |
| [Tests/PRInspectorCoreTests/](Tests/PRInspectorCoreTests/) | Tests for both, with Swift Testing. |

The designs are in Figma: https://www.figma.com/design/XslUM40a0h5IXEs7tXtAqZ

The work is tracked in Linear: https://linear.app/interstellar-cafe/project/github-pr-explorer-b2c923a159c1
