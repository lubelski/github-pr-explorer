# Experiments

An experiment is a feature being tried. It sits behind a switch in Settings, Experiments that is off by default, and it has a record in this folder. The rules for building one are in [AGENTS.md](../../AGENTS.md) under "Experiments". This page says what a record holds and how an experiment ends.

## Why records exist

The first experiment, "Panes over a navigation list", had no record. It grew over one day until the default window was rebuilt on its code, and then editing the experiment broke the default window. Nothing said what the experiment was testing, what it was allowed to touch, or when it would be decided. A record answers those three before any code is written.

## What a record holds

One file per experiment, named for its key: `<key>.md`. Copy the headings from an existing record.

- **What it tests.** The uncertainty, as a question the owner can answer after using it. An experiment that tests nothing uncertain is not an experiment.
- **What turns on.** What a person sees with the switch on. With it off, the app is as it was.
- **Seams.** The files outside the experiment's own folders that it may edit, in one fenced block, one path per line. `scripts/check-experiment-paths.sh <key>` reads this block. A line ending in `/` allows a whole folder. An experiment with no seams still has the heading and an empty block. Keep it short: every line is a place where the experiment can hurt the default. The check reads the record on the branch it is checking, so a branch can add its own seam, and the check is only as strict as the review of that line.
- **How it is judged.** What the owner will do with it, for how long, and what would count as it working or not.
- **Who decides, and by when.** A date, not "later".
- **State.** One of: planned, building, on trial, adopted, removed. With the date it last changed.

## How an experiment ends

It ends one of two ways, and the record is updated either way and kept.

- **Adopted.** A separate ticket makes it the default on purpose: the code moves out of its `Experiments/` folders, the switch and its key go, and the reference renders of the default window are updated in that same pull request.
- **Removed.** One pull request deletes its folders, undoes each seam, and removes the switch and its key from the settings schema.

An experiment that passes its decide-by date without a decision is raised with the owner, not left on.

## Records

- [pullRequestWindow](pullRequestWindow.md): a pull request opens in a window of its own. Adopted, 2026-11-29.
- [listAndDetailsWindow](listAndDetailsWindow.md): the main window as a list and a details pane. Adopted, 2026-11-29.

There are no experiments on trial right now.

"Panes over a navigation list" (`paneStackWindow`) predates this folder and has no record. Its switch was removed on 2026-11-29, when `listAndDetailsWindow` was adopted, and the app no longer shows the window it changed. That window's code, lifting included, is still in the repository and nothing reaches it; it is deleted with the old window in a later change.
