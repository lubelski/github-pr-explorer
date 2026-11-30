# Vision

> Draft, written on 2026-11-25 from the owner's first description of the idea.
> The owner has not approved it yet.
> There is no history to mine, so each line traces to something the owner said, not to merged work.
> "Teams add their own facts and actions" and "An agent can set it up" were added the same day, from the owner's second note.
> Revised in draft on 2026-11-29, after the owner removed the page drawn from a layout and adopted two kinds of window. The sections "Scanning and reading are two jobs", "The mechanism is general, and the defaults are ours" and "A glance tells a routine change from a risky one" are new, and replace "A page is an arrangement of blocks", "Rules choose the layout, and a rule is a filter" and "The page shows what was asked for". Each new line traces to something the owner said that day. He has not approved this revision either.
> Revised again in draft later on 2026-11-29, after the owner's notes from a day of use. "The Mac's answer comes first" and "A list is how a person keeps what they found" are new. "A glance tells a routine change from a risky one" is reordered, so the title and the status lead and the rest is quieter. Each change traces to something he said in those notes, recorded in `planning/decided.md`. He has not approved these either.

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

## The Mac's answer comes first

Where macOS already has an answer, the app takes it: its lists, its split views, its controls, and what a click and a key do.
A person who knows the Mac already knows most of the app.
Where the app goes outside that, it does so on purpose, in a shape made for the job, and what is inside the shape is still made of Mac things.
Taking the Mac's answer does not mean taking the smallest one.
Where a person configures something, it gets room.

## A list is how a person keeps what they found

A person starts from every pull request and narrows.
What is worth coming back to is saved as a list, with a name.
A list is more than a filter: it is also how its pull requests are sorted and grouped.
Everything in the navigation list is a list of pull requests, and nothing else lives there.
A change to a list is a trial until it is saved, and one click undoes it.

## A glance tells a routine change from a risky one

Most pull requests on a healthy team are routine, and are skimmed and approved.
The app exists to make that fast without making it blind.
On a row, the title and where the pull request stands lead, and nothing else on the row is louder than they are.
What kind of change it is comes next, and quietly: lines changed by kind of file, so 800 lines of docs do not look like 120 lines of payments code.
A person can see how a kind of file is decided, and a team can change it.
How long a pull request has stood where it is, is one step away, so one that has stalled can still be found.
Once a pull request is chosen, its description comes first, as high on the screen as it can be.
The diff is one step away, and never in the way.

## The mechanism is general, and the defaults are ours

The app's first job is to be expressive enough for a team's own way of working.
Its second job is to ship defaults that show what that expressiveness is for and make it easy to use.
No team's workflow is built into the mechanism, including the owner's.
What a default does, a team can change in configuration.
There is one filter language, and search and saved lists both use it.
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

A change should be resisted when it makes a screen wait on the network, makes scanning and reading share one cramped window, shows or hides a control on scroll, invents a control where the Mac has one, makes anything on a row louder than its title and its status, puts something other than a list of pull requests in the navigation list, writes a change to a list before the person saves it, adds a second way to write a filter, hides how old or how certain a fact is, keeps review state that GitHub does not have, builds in one team's automation where a team could have configured it, or adds a setting that an agent cannot reach.
