# listAndDetailsWindow: the main window as a list and a details pane

State: building, 2026-11-29. It is built after `pullRequestWindow`, which it relies on to show a diff.

Design: row D.7 in the Figma file, first drawing. Rows D.1 and D.2 hold the earlier rounds and the owner's comments on the rows of the list.

## What it tests

The owner's first use of the app at work is "I have some spare cycles, what should I scan?": go down a narrowed list and approve the routine pull requests fast, without becoming a blind rubber stamp. His words, 2026-11-29: the main window "supports the other thing, which is skim and power-review. there we can have the list and a details view that tries to get the good stuff as compactly as possible above the fold."

The questions:

- Can most routine pull requests be approved from the list and the details pane alone, without opening the diff?
- Do lines changed by kind of file, and time in the current status, tell a routine pull request from one that is not?
- Is the first screen of details the right selection: the opening of the description, Code Change, Status, the description's images, and the folders that change?

## What turns on

- The main window becomes a navigation list, the list, and a details pane. It never shows a diff.
- Every row of the list has the same three lines: the title cut at one line with a status badge that carries the time in that status, then who and where, then lines changed by kind of file as one segmented pill. Hovering the badge shows the status over time.
- The list's header shows a line a person writes about what the filter holds. The conditions are behind "Filter…".
- Details shows the title and the opening of the description on the left, and a rail on the right: Code Change, Status, the description's images as small copies, and the folders that change.
- Which files count as which kind is configuration with shipped defaults, reachable from the command line tool.
- "Open in Window" in details opens the pull request window when that experiment is on.

## Seams

Expected before the build. The build corrects this list in its own pull request.

```
# The switch itself, and what lists every switch.
Sources/GitHubPRExplorerCore/Configuration/ConfigurationSettings.swift
schemas/settings.schema.json
# The one place that chooses which root view the main window shows, and its smallest size.
Sources/github-pr-explorer/GitHubPRExplorerApp.swift
# Naming the new window's states for the offscreen renders.
Sources/github-pr-explorer/PreviewRenderer.swift
# Words about it.
README.md
planning/experiments/README.md
```

With the switch off, the main window's root is the view it is today, built the same way. With it on, the root is the experiment's own view, and none of the old window's views are edited to serve it.

It calls two things it does not own, and edits neither:

- **The rule for kind of file,** which the `pullRequestWindow` experiment keeps in its core folder. Both experiments must count a file the same way, so this one reads that rule and does not copy it. If either experiment is removed while the other stays, the rule moves with the one that stays.
- **The pull request window's opener,** for "Open in Window". With that switch off, the button is not shown.

## Left out of the first build

- **Kinds of file as configuration.** The first build uses the fixed rule above. Making the kinds configurable, with shipped defaults and a command in the command line tool, touches the settings file and that tool, and is its own change after the layout has been tried.
- **A line a person writes about the filter.** If saved filters have nowhere to keep such a line today, the header shows the filter's name, and the written line waits for the same reason.

Both are the session's choices, 2026-11-29, to keep the first build inside the seams above.

## How it is judged

The owner uses it as his main window at work for two weeks. It works if he can clear a list of routine pull requests faster than on the GitHub web page and still catches the ones that need a closer look. It is also judged on the offscreen renders of the hard cases: long titles, many kinds of file, empty and very long descriptions.

## Who decides, and by when

The owner, two weeks after the first release that carries it. The date goes here when that release ships. The two weeks are the session's proposal, not the owner's.

## If it is adopted

It replaces the current default window. The old window and the code of "Panes over a navigation list" are removed in that same change, under their own ticket.
