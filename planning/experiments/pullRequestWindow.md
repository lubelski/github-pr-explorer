# pullRequestWindow: a pull request opens in a window of its own

State: planned, 2026-11-29.

Design: row D.7 in the Figma file, second and third drawings.

## What it tests

Reading one pull request closely and scanning a list of them are two jobs. The owner's words, 2026-11-29: the pull request alone "is getting towards a let me skim what I want to skim view. this is macOS maybe we just make this a full ass window. have as many open as you want."

The questions:

- Is a pull request in its own window, diff on the left and description on the right, each scrolling by itself, a better place to read one than a page inside the main window?
- Does the owner actually keep several open, or is one at a time the real use?
- Is a diff grouped by folder, with tabs for kind of file inside each folder, easier to move through than a file tree?

## What turns on

- A pull request can be opened in its own window from the list: double-click, Return, and a menu command. Several can be open at once.
- The window is an ordinary macOS window. Its title bar shows the pull request's title and number, with Comment and Approve.
- Left: the diff, two-up or inline, grouped by folder with tabs for kind of file, and a "Files" popover. Right: the whole description. Each side scrolls by itself, and nothing appears or hides on scroll.
- The main window does not change.

Not settled, and built as proposed until the owner says otherwise: what the window does after Approve.

## Seams

Expected before the build. The build corrects this list in its own pull request.

```
# The switch itself, and what lists every switch.
Sources/GitHubPRExplorerCore/Configuration/ConfigurationSettings.swift
schemas/settings.schema.json
# The new scene and its menu command.
Sources/github-pr-explorer/GitHubPRExplorerApp.swift
# Double-click and Return on a row.
Sources/github-pr-explorer/PullRequestList.swift
# Naming the new window's states for the offscreen renders.
Sources/github-pr-explorer/PreviewRenderer.swift
# Words about it.
README.md
PLAN.md
planning/decided.md
planning/experiments/README.md
```

Every edit at a seam is behind the switch: with it off, no row responds to a double-click differently and no menu command appears.

## How it is judged

The owner uses it for real review at work for two weeks, with the switch on. It works if he opens pull requests in windows without thinking about it and does not go back to the page in the main window to read a diff. It does not work if the windows pile up unused, or if he keeps wanting the list beside the diff.

## Who decides, and by when

The owner, two weeks after the first release that carries it. The date goes here when that release ships. The two weeks are the session's proposal, not the owner's.
