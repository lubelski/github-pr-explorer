# Vision

> Draft, written on 2026-11-25 from the owner's first description of the idea.
> The owner has not approved it yet.
> There is no history to mine, so each line traces to something the owner said, not to merged work.
> "Teams add their own facts and actions" and "An agent can set it up" were added the same day, from the owner's second note.
> Revised in draft on 2026-11-29, after the owner removed the page drawn from a layout and adopted two kinds of window. The sections "Scanning and reading are two jobs", "The mechanism is general, and the defaults are ours" and "A glance tells a routine change from a risky one" are new, and replace "A page is an arrangement of blocks", "Rules choose the layout, and a rule is a filter" and "The page shows what was asked for". Each new line traces to something the owner said that day. He has not approved this revision either.

PR Inspector exists so that finding, reading, and deciding on a pull request never waits on a web page.
It serves people and teams who spend their day in GitHub pull requests.
It owns exactly one thing: a copy of the pull requests you care about, kept current on this Mac, and native windows for scanning them and reading them that a team can shape to how it works.

## The local index is what you look at

Every screen reads from the index on this Mac.
Opening, searching, filtering, and moving between pull requests do not touch the network.
The network belongs to the sync layer and to nothing else.
GitHub is the truth, and the index is a copy that can be deleted and rebuilt.

## Sync takes the fastest honest source

Any source is fair: GitHub's APIs, `gh`, a local clone, push, or the web page itself.
A fact comes from wherever it arrives soonest and cheapest.
Every fact carries where it came from and how old it is, and the page shows its age when the age matters.
The app may show what it expects to be true before GitHub confirms it.
When it does, it says so.
When GitHub disagrees, GitHub wins and the person is told.
Nothing a person did is dropped silently.

## Scanning and reading are two jobs

Going down a list to decide what needs you is one job.
Reading one pull request closely is another.
Each gets its own kind of window, and neither is squeezed to make room for the other.
The list window never shows a diff.
A pull request opens in an ordinary window of its own, and a person can have as many open as they want.
Nothing appears or hides as a person scrolls.

## A glance tells a routine change from a risky one

Most pull requests on a healthy team are routine, and are skimmed and approved.
The app exists to make that fast without making it blind.
The title and the description come first, as high on the screen as they can be.
Next comes what kind of change it is: lines changed by kind of file, so 800 lines of docs do not look like 120 lines of payments code.
Then where it stands and for how long, so a pull request that has stalled shows itself.
The diff is one step away, and never in the way.

## The mechanism is general, and the defaults are ours

The app's first job is to be expressive enough for a team's own way of working.
Its second job is to ship defaults that show what that expressiveness is for and make it easy to use.
No team's workflow is built into the mechanism, including the owner's.
What a default does, a team can change in configuration.
There is one filter language, and search and saved filters both use it.
Anything the index knows can be filtered on, down to the reviewer, the file tree touched, and the code owner.

## Teams add their own facts and actions

A team can teach the index new facts, drawn from what a pull request already holds, such as a bot's comment.
A fact a team adds is a fact like any other: it can be filtered on and shown on the screen.
A team can add its own actions, and its own parts of the screen for a pull request, written as code the team owns.
A team's action reaches GitHub the way a built-in one does: applied here first, then sent, and put back if GitHub refuses.
The app does not need to know what a team's automation is for.

## An agent can set it up

The window and Settings are a read surface first, and an agent is the write surface.
Everything a person can configure is a plain file, and the app's own Settings writes those same files.
The same things can be read and changed from a command line and over MCP.
Every change to configuration is kept, and any earlier version can be brought back.
A person can tell their agent what they want and get nearly all of the way there without opening Settings.

## The review finishes here

A person can read, comment, approve, and merge without opening a browser.
Everything a person decides is written to GitHub, so teammates on the web page see the same pull request.

## What it is not

It is not a notifier: being told about a change follows from the index, and is not the product.
It is not a git client or an editor, and it does not make commits.
It is not a replacement for GitHub, and it keeps no review state that GitHub does not have.
It is not a CI system or a merge queue.
It is not a wrapper around GitHub's web page.

## The tests

A change aligns when it makes a pull request faster to find, read, or decide on from the index, or gives a team more say over what its windows show.

A change should be resisted when it makes a screen wait on the network, makes scanning and reading share one cramped window, shows or hides a control on scroll, adds a second way to write a filter, hides how old or how certain a fact is, keeps review state that GitHub does not have, builds in one team's automation where a team could have configured it, or adds a setting that an agent cannot reach.
