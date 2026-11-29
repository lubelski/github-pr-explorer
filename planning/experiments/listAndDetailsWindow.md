# listAndDetailsWindow: the main window as a list and a details pane

State: adopted, 2026-11-29. Released in 0.17.0, with its action buttons made read-only in 0.17.1, and decided by the owner on the first day of its trial (`planning/decided.md`, "The list and details window and the pull request window are the app"). The switch is gone, and this is the main window.

Its code moved out of the `Experiments/` folders to `Sources/github-pr-explorer/ListAndDetailsWindow/`, `Sources/GitHubPRExplorerCore/ListAndDetailsWindow/` and `Tests/GitHubPRExplorerCoreTests/ListAndDetailsWindow/`.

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

Corrected by the build.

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
```

With the switch off, the main window's root is the view it is today, built the same way. With it on, the root is the experiment's own view, and none of the old window's views are edited to serve it.

It calls two things it does not own, and edits neither:

- **The rule for kind of file,** which the `pullRequestWindow` experiment keeps in its core folder. Both experiments must count a file the same way, so this one reads that rule and does not copy it. If either experiment is removed while the other stays, the rule moves with the one that stays.
- **The pull request window's opener,** for "Open in Window". With that switch off, the button is not shown.

## Left out of the first build

- **Kinds of file as configuration.** The first build uses the fixed rule above. Making the kinds configurable, with shipped defaults and a command in the command line tool, touches the settings file and that tool, and is its own change after the layout has been tried.
- **A line a person writes about the filter.** If saved filters have nowhere to keep such a line today, the header shows the filter's name, and the written line waits for the same reason.

Both are the session's choices, 2026-11-29, to keep the first build inside the seams above.

## What the build learned

- The root seam is one `if` in `GitHubPRExplorerApp.mainWindow` and one choice of least width. With the switch off it builds `MainWindowView` with the same arguments, and every modifier after it is the one it had, in the same order.
- The window moves through the default window's chain of selections, `PaneStackNavigator`, and draws it as three columns. So the navigation list, the lists of saved filters, repositories and people, Settings, and its sections are the default window's own views, called and not changed. Settings… and Command-comma work as they do now: Settings is a row of the navigation list, its sections take the middle column, and a section takes the details pane. What was open carries over between the two windows when the switch is turned. An overview the default window had open counts as nothing selected here.
- A list chosen from Saved Filters, Repositories or People takes the middle column in place of that list, with a back button in its header, as the default window's flush columns do.
- "Filter…" opens the default window's Filter popover on the list's saved filter. A repository's or a person's list has no Filter…, since the popover edits a saved filter. The default window's search does not narrow this list, since this window has no search field.
- The index keeps no history of statuses, so the badge's time in status is worked out from the facts that make the status: the failed check's finish, the oldest pending review request, the latest approval, and so on. Merge conflicts, behind the base and checking for conflicts have no such fact, so they count from the last push, and the popover says so. Hovering the badge shows the status now, how long, and what it counts from, not a history.
- The badge uses short names ("Ready", "Checks failed", "Waiting") so it fits beside a one-line title. The popover and the Status card use the full names.
- The pill takes the fullest form that fits the column: lines in full, then numbers of a thousand or more in thousands ("+1.4k"), then each label cut to its first letter. In the renders the full form always fitted at 420 points; the shorter forms are not seen in them.
- Images in the description are listed on the rail as small placeholders named by their alt text. A view never calls the network, so they show no picture yet. They are taken out of the description's text, which shows them on the rail instead.
- Approve is disabled, as the main window's action buttons are, since the app does not write to GitHub yet. A line under it says "Read-only for now", and its tooltip says this version reads pull requests and does not write to GitHub yet.
- Kinds of file are the `pullRequestWindow` experiment's four: App, Tests, Docs and Other. The drawing's Snapshots, Generated and Config fall under Tests and Other.
- The mock world has no pull request with a file of every kind, nor the worked example with a long description and images. The renders put those together in their own index, so the mock world and the default window's pinned renders do not change.

## How it is judged

The owner uses it as his main window at work for two weeks. It works if he can clear a list of routine pull requests faster than on the GitHub web page and still catches the ones that need a closer look. It is also judged on the offscreen renders of the hard cases: long titles, many kinds of file, empty and very long descriptions.

## Who decides, and by when

The owner, by 2026-12-13, two weeks after 0.17.0, the first release that carries it. The two weeks are the session's proposal, not the owner's.

## If it is adopted

It replaces the current default window. The old window and the code of "Panes over a navigation list" are removed in that same change, under their own ticket.
