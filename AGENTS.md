# pr-inspector

Read `README.md` first for what the product is, then `VISION.md` for what a change is judged against, then `PLAN.md` for what is being worked on now.

## Vision and plan are separate on purpose

- `VISION.md` holds the invariants. It has no roadmap and no feature list. Do not change it without the owner. When a change seems to go against it, say so in the pull request and hold it.
- One part of `VISION.md` is not what the app is today. It was written around a page of blocks that a team arranges, drawn from a layout that rules choose. That page, its blocks and its layouts were removed on 2026-11-29, by the owner's decision, and the vision waits on his revision. Until then, where the two differ, `planning/decided.md` says what the app is, starting at "The list and details window and the pull request window are the app" and, since 2026-11-30, "The inspector round". That round moved three more places away from the vision, listed under "The vision" in `planning/inspector-round.md`. So do not hold a change only because it gives something a fixed place in a window, and do not build toward blocks or layouts. The rest of the vision stands.
- `PLAN.md` holds the current plan: the phase we are in, the probes, and the open questions. Change it whenever the plan changes, in the same pull request as the work.
- `planning/decided.md` records what is settled. When an open question in `PLAN.md` gets an answer, move it there in the same pull request.
- `planning/ideas.md` holds ideas. An idea is not a plan until the owner says so.
- `planning/experiments/` holds one record per experiment: what it tests, what it may touch, and when it is decided.
- `planning/window-principles.md` is a record. It holds the principles for the stack of panes that the main window was until 2026-11-29. That window is gone. What the windows are judged against now is under "The windows" below.
- `planning/research/` holds findings. Each file keeps what was verified apart from what was only read or believed.

Apply the two tests at the end of `VISION.md` to every proposal before writing it up.

## Product rules

These follow from the vision. They are here so a session does not have to derive them.

- A view never calls the network. It reads the index. Only the sync layer talks to GitHub.
- The index is a cache. Deleting it must always be safe.
- Every fact in the index records its source and when it was fetched.
- There is one filter language. Do not add a second way to express a condition for a new feature.
- Every setting is a plain file in the configuration folder. Settings in the app writes those files. Nothing configurable lives only in the window or in preferences.
- Whatever can be configured can also be read and changed from the command line and over MCP. Add those in the same pull request as the setting.
- Configuration lives in `~/Library/Application Support/pr-inspector/config/`, read and written only through `ConfigurationStore`. Tests and renders always pass a temporary folder and never touch the real one.
- Tests and renders cannot reach the real support folder, and that is enforced, not left to each test. The real folder is used only after `SupportFolder.useTheRealFolder()`, which only the app's `main.swift` and `pr-inspector-ctl`'s `Main.swift` call, first thing. Any other process gets a stand-in in the temporary folder for every default folder and stops if it names the real folder by hand. Never call it from a test, a render, or the core library, and never add another way to choose the real folder. A new executable that is meant for a person's real data calls it first in its own `main`. The case behind it: on 2026-11-29 a test that forgot `--config` moved the owner's real lists file, when a change added a write to a command that had only printed a path.
- Code that changes a person's files on its own, such as a one-time move, runs at app launch or just before a change the person asked for. A command that only reads never writes.
- The folder was `~/Library/Application Support/github-pr-explorer/` until 2026-11-29. `SupportFolder.prepareForLaunch()` moves it, and the app and `pr-inspector-ctl` call it first, before anything reads or makes `config` or `index`. A new way to start either must call it first too, after `SupportFolder.useTheRealFolder()`. Tests run `SupportFolder.migrate(applicationSupport:)` against a temporary folder and never call `prepareForLaunch()`.
- Do not build one team's automation into the app. Give teams the parts: a fact drawn from the pull request, an action, a saved list.
- Native Swift for the current macOS only. Prefer SwiftUI, and use AppKit where SwiftUI cannot do the job. No embedded web page of github.com.
- Name things in full: `pr-inspector`, not an abbreviation.

## The windows

Check a change to a window against these before fixing a symptom. They come from `planning/decided.md`, mostly from "The main window goes back toward the Mac". The wording is the session's except where the owner is quoted. The owner has read the first, third, fourth, fifth and sixth as they stand in that entry, and amended the first. The second was written for this file from his corrections. The last two come from his comments on the inspector round's designs (2026-11-30), quoted in them, and replaced "the row is for a glance", under which the title and one status badge led the row. Change them only with the owner.

- **Mac by default.** Where macOS already has an answer, take it: the system's list and split view, its pop-up buttons, tokens, checkboxes and push buttons, and the clicks and keys of a Mac list. Where the app goes outside that, the shape is carved out on purpose, and what is inside the shape is still made of Mac things. The owner: "by default we use the mac solution, but there may be places we want to go outside of it. when we do this (in this case a shape like a big ass power popover) then we carve out the shape, and then still very mac things inside of it" (2026-11-29). The view editor is the example: one large popover that holds everything a list is, built of system controls.
- **Mac by default does not mean the smallest control.** A session read it that way and drew a list's settings as a small menu. The owner: "I wanted the controls for a saved serach popover to get larger and more robust and you keep doing this minimal thing." Where a person configures something, give it room.
- **Two jobs, two windows.** The main window is for scanning a list, and it never shows a diff. A pull request is read in a window of its own.
- **Everything in the navigation list is a list of pull requests.** "Pull Requests" first, then the lists a person saved. No other kind of row goes there.
- **Narrow, then keep.** A person starts from every pull request, filters, and saves what earns a row.
- **A change to a list is a trial until it is saved.** The header says Edited, and Revert undoes it. This holds for the filter, the sort and the grouping.
- **A row says who, where and every state, and leaves the conclusion to the reader.** The list is mostly who and where, and the pull request window is mostly what. Each state is a fact of its own, with no order of precedence among them, and the row lifts up facts, such as who opened it, who is asked to review and how big it is, without adding them up into risk or readiness. The owner: "it's not 'the most relevant status' by some ad hoc measure of importance, it's an inspector. it should have all the deets", and "risk is in the eye of the beholder".
- **The pull request window has no main thing, only lenses.** The lens the reader chooses gets the room, and the panels beside it can be put away. The owner: "what is the 'main thing' in the chrome inspector? ... 'for whatever lens you need right now, we'll try to lift that content up for you'".

## Main is test-in-production

Until the app has real users, `main` is test-in-production (owner's direction, 2026-11-25). A merge to `main` that touches a file that ships (`Sources/`, `Resources/`, `Package.swift`, `Package.resolved`, `scripts/bundle.sh`, `scripts/release.sh`) is built, notarized, and released to the owner's Macs within minutes by `mac-app-release-poller`, with no review step between the merge and the release.

- So `main` must always build, pass its tests, and launch. Run `swift build`, `swift test`, `scripts/bundle.sh`, and the renders the change touches before you merge.
- A change you are not sure of goes behind a switch that is off by default, or waits in its pull request.
- This posture ends when the app has real users, meaning anyone other than the owner running a release. Revisit this rule then, before the first such user gets a release: a review gate, a beta channel, or both.

## Experiments

An experiment is a feature being tried, behind a switch in Settings, Experiments that is off by default. With every switch off, the app is exactly as it was. That is the promise an experiment keeps, and these rules exist because the first one broke it (owner's direction, 2026-11-29, after the default window was rebuilt on an experiment's code and then broken by edits to the experiment).

- **Write the record first.** Before any code, the experiment has a record in `planning/experiments/<key>.md`: what it tests, what turns on, its seams, how it is judged, and who decides by when. [planning/experiments/README.md](planning/experiments/README.md) says what each part holds.
- **An experiment is a separate root, not a branch inside shared views.** Its code lives only in its own folders: `Sources/pr-inspector/Experiments/<Name>/`, `Sources/PRInspectorCore/Experiments/<Name>/` and `Tests/PRInspectorCoreTests/Experiments/<Name>/`. It may call the app's existing views and types. It does not edit them.
- **It meets the rest of the app only at its seams.** A seam is a file outside those folders that the experiment has to edit, such as the file that holds the `Experiment` enum. Each one is listed in the record. An edit at a seam is behind the switch, so with the switch off nothing behaves differently.
- **Run the path check before every push.** `scripts/check-experiment-paths.sh <key>` fails if the branch touches a file outside the experiment's folders and its listed seams. If it fails, move the change into the experiment's folder. Add a seam to the record only when the experiment truly cannot work without it, and say why in the pull request.
- **Run the render check before a merge.** `scripts/check-default-window-renders.sh` redraws the pinned states of the default window, with every experiment off, and fails if any differs from its reference image in `docs/reference-renders/default-window/`. Run it before merging anything that touches `Sources/`, experiment or not. In an experiment's pull request it must pass with no reference changed. A change to the default made on purpose updates the references with `--update` in that same pull request, so the change shows in review as changed images. The references are tied to this Mac's system and SDK, so after an update of either they are redrawn on purpose, in a pull request that changes nothing else.
- **Do not make the default depend on an experiment.** Default code never imports, calls or shares state with code in an `Experiments/` folder, apart from the listed seams. If the default needs something an experiment built, that is adoption, and it gets its own ticket.
- **One experiment, one pull request at a time, and nothing else in it.** A fix to the default window found along the way goes in its own pull request.
- **An experiment ends.** It is adopted or removed by its decide-by date, as the record's README describes. Raise one that has passed its date with the owner.

That an experiment cannot change the default is a default kept by these rules and the path check. Nothing in the compiler enforces it.

## Working here

- Work in a numbered worktree under `.wt/` (for example `.wt/wt-01`), on a branch. Keep the primary checkout on `main`.
- Commit and push as you work, and open a pull request early.
- Merge your own pull requests as you work, squashed, once the checks you can run pass. This goes for subagents too. The app has no users until the owner installs it on his Mac (owner's direction, 2026-11-25).
- Still hold a pull request for the owner when it changes what `VISION.md` says, or when it sets up anything on his Mac.
- Build against mock data. The core library carries a large, fixed set of placeholder pull requests, and every view must work from it with no network and no sign-in. When a feature needs a case the mock data lacks, add the case in the same pull request (owner's direction, 2026-11-25).
- The app follows the scheme the owner's other Mac apps share: a Swift package with a core library, an app target, and tests, `scripts/bundle.sh`, Sparkle updates, `scripts/release.sh`, and an icon drawn in Swift. `mac-os-agent` is the reference to copy from. Only `AppUpdater.swift` imports Sparkle.
- Never cut a release by hand, push a tag, or publish a GitHub Release unless the owner asks. `scripts/release.sh --check` and `--dry-run` publish nothing.
- Use placeholder names in designs, fixtures, screenshots, and test data: the org `acme`, people such as Ada Park and Sam Rivera. Never real people, repos, or pull requests.

## Designs

The Figma file is https://www.figma.com/design/XslUM40a0h5IXEs7tXtAqZ

- A design page reads top to bottom as rows. Each row is one comparison, left to right: Current, Proposed, and an optional Reference.
- A new option is a new row below, not a new column.
- Pages are lettered and each page numbers its own rows from 1, so a row is named by both, such as `C.1` (owner, 2026-11-28). A new discussion gets a new page. Pages A and B were made before this and keep one run of numbers, rows 1 to 21, which tickets and `planning/decided.md` already cite.
- States of one option sit side by side inside its cell.
- Link the Figma row from the ticket and the pull request it belongs to.

## Tickets

Work is ticketed in Linear, in the `pr-inspector` project on the Mac Apps team: https://linear.app/interstellar-cafe/project/pr-inspector-b2c923a159c1

- An issue states the problem and what done looks like, for someone with none of today's context.
- Find the issue before starting, or file it. The issue links to the pull request. The pull request's title and body do not name or link the issue (owner's direction, 2026-11-27), and the branch name may carry its id.
- Linear tracks the work. `PLAN.md` and `planning/` record what is decided and what is open.
