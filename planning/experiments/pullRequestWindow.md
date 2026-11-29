# pullRequestWindow: a pull request opens in a window of its own

State: adopted, 2026-11-29. Released in 0.17.0, with its action buttons made read-only in 0.17.1, and decided by the owner on the first day of its trial (`planning/decided.md`, "The list and details window and the pull request window are the app"). The switch is gone, and the window is always on.

Its code moved out of the `Experiments/` folders to `Sources/github-pr-explorer/PullRequestWindow/`, `Sources/GitHubPRExplorerCore/PullRequestWindow/` and `Tests/GitHubPRExplorerCoreTests/PullRequestWindow/`.

Design: row D.7 in the Figma file, second and third drawings.

## What it tests

Reading one pull request closely and scanning a list of them are two jobs. The owner's words, 2026-11-29: the pull request alone "is getting towards a let me skim what I want to skim view. this is macOS maybe we just make this a full ass window. have as many open as you want."

The questions:

- Is a pull request in its own window, diff on the left and description on the right, each scrolling by itself, a better place to read one than a page inside the main window?
- Does the owner actually keep several open, or is one at a time the real use?
- Is a diff grouped by folder, with tabs for kind of file inside each folder, easier to move through than a file tree?

## What turns on

- A pull request can be opened in its own window from the list: double-click, Return, and a menu command. Several can be open at once.
- The window is an ordinary macOS window. Its title bar shows the pull request's title and number, with Comment and Approve. They are disabled, as the main window's action buttons are, and their tooltip says this version reads pull requests and does not write to GitHub yet.
- Left: the diff, two-up or inline, grouped by folder with tabs for kind of file, and a "Files" popover. Right: the whole description. Each side scrolls by itself, and nothing appears or hides on scroll.
- The main window does not change.

Not settled, and built as proposed until the owner says otherwise: what the window does after Approve.

## Seams

Corrected by the build.

```
# The switch itself, and what lists every switch.
Sources/GitHubPRExplorerCore/Configuration/ConfigurationSettings.swift
schemas/settings.schema.json
# The new scene and its menu command.
Sources/github-pr-explorer/GitHubPRExplorerApp.swift
# Double-click and Return on a row. The rows' clicks and keys live here, not in PullRequestList.swift.
Sources/github-pr-explorer/PaneStack/StackPullRequestTree.swift
# Naming the new window's states for the offscreen renders.
Sources/github-pr-explorer/PreviewRenderer.swift
# Words about it.
README.md
```

Every edit at a seam is behind the switch: with it off, no row responds to a double-click differently and no menu command appears.

## What the build learned

- The rows' clicks and keys are in `PaneStack/StackPullRequestTree.swift`, not `PullRequestList.swift`, so that is the seam. It reads one environment value, nil while the switch is off, and checks it first in the row's click and in Return.
- A double-click is the second click of the row's own click, read from the click count of the event. No second gesture is added, so a single click is not held back while the system waits to see whether a second follows. Return opens the window only on the selected row; on a row the keys are on that is not selected, it selects it as before.
- Opening a pull request whose window is open brings that window forward. `WindowGroup(for:)` does this by itself.
- The windows add no menu commands, so there is no New Window item, and they are not restored at launch, so with the switch off none can appear. Whether they should come back after a relaunch is for the trial.
- The title bar is the main window's kind, with the pull request's title and number centered in place of the app's name. It is a copy in the experiment's folder, not a change to the main window's.
- Kinds of file are four, worked out from the path: App, Tests, Docs and Other. The drawing has Snapshots and Generated; those fall under Tests and Other.
- The diff is one lazily drawn column of every folder's lines, so a pull request with 120 files scrolls as a small one does. Long lines are cut at the column's edge: the main window's diff scrolls a file sideways, and one column of many files has no single file to scroll.
- Thread markers show on their lines and do nothing when clicked. Threads are not part of this window yet.
- The mock world has no pull request with both many files and a long description with images, and adding one would change the main window's pinned renders. The large render puts one together in the experiment's own render code instead.

## How it is judged

The owner uses it for real review at work for two weeks, with the switch on. It works if he opens pull requests in windows without thinking about it and does not go back to the page in the main window to read a diff. It does not work if the windows pile up unused, or if he keeps wanting the list beside the diff.

## Who decides, and by when

The owner, by 2026-12-13, two weeks after 0.17.0, the first release that carries it. The two weeks are the session's proposal, not the owner's.
