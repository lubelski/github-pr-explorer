# The inspector round

The plan for the round of work that follows the owner's first real use of PR Inspector, on his work computer, on 2026-11-30. It was written by the session that ran the discussion and the design rounds with him that day, for the session that will coordinate the building.

It says what the round is for, what is settled, what is drawn, what to build and in what order, and what is left for later. [decided.md](decided.md) has the short record. This file has the reasoning and the pointers.

- The discussion is on a FigJam board: https://www.figma.com/board/Y9JtnyowgN2XKt8d6cjFR3 . Rows 7 and 8 are the working draft.
- The designs are page "F: The inspector" of the Figma file, rows F.1 to F.18: https://www.figma.com/design/XslUM40a0h5IXEs7tXtAqZ?node-id=173-2
- The owner reviews in Figma comments. Read the unresolved comments on a row before building from it. Each later row answers the comments on the ones before, so where two rows disagree the later one holds.

## What the round is for

The owner's words, after using the app on real pull requests: "it's an inspector. it should have all the deets", and "help me think, don't think for me". The model he named is the browser's developer tools: "very high information density without losing legibility".

The working vision statement from the board:

> PR Inspector lifts up the facts about a pull request, densely and legibly, through whichever lens the reader needs right now. The conclusions are the reader's.

And for this round:

> Build the powerful truck: tall rows that say who and where, a pull request window of lenses with no fixed main thing, and GitHub close at hand. Trim packages come later.

"Truck" and "trim packages" are his: "we start by building a powerful truck that can get the job done. later we offer trim packages." A strong general tool first, built on what GitHub itself declares. A team's own patterns, colors and annotations later.

## The leans

Nine leans came out of the discussion. They are defaults to start from, not rules. The owner commented "don't get dogmatic" four times on the first draft, and asked for this note to close them:

> These are an attempt to chart a path through a jungle. They are not guaranteed to be right when they meet the real terrain, and not even guaranteed to agree with each other. Use them to stay focused and aligned. When they show their rough edges, do not get bogged down in them.

1. **Lift up facts, leave the conclusions.** The app's opinion is in which facts it lifts up. What they add up to, such as risk or readiness, is the reader's. His words: "risk is in the eye of the beholder".
2. **The list is mostly who and where. The window is mostly what.** The list answers, in his words, "what even is this? who's asking for it. who owns the space? who's current on the hook?" The pull request window answers "wtf is this thing even doing?"
3. **No main thing, only lenses.** "what is the 'main thing' in the chrome inspector? ... 'for whatever lens you need right now, we'll try to lift that content up for you'."
4. **Dense, as far as it stays legible.**
5. **In a diff, signal first.**
6. **What is hidden says so.** When the app trims or folds something, it shows that it did and how much, and the reader can bring it back. This one is the session's addition, to square trimming a diff with "don't think for me".
7. **GitHub is close at hand.** "open in GitHub is just as important as open in window."
8. **Real pull requests are the test.**
9. **Truck first, trim packages later.**

These replace nothing in `VISION.md` by themselves. See "The vision" at the end.

## What changes, in one table

| Part | Today | This round | Drawn on |
|---|---|---|---|
| Main window | Navigation list, list, details pane | Navigation list and one list. No details pane. | F.4, F.7 |
| List row | Three lines: title and one badge, repository and author, lines by kind of file | A table with a header and a tall row: pull request, size, opened, reviewers, status and merge, review and comments, checks and last push | F.7, F.13 |
| Status | One badge, 14 values, first match wins | Separate states, all shown: status, merge, review, checks | F.3, F.7 |
| Size | App, Tests and Docs, always, set in code | A total by default. A breakdown a reader switches on, with a sum under a rule. The rule for kinds of file is a file. | F.13, F.15 |
| Pull request window | Diff on the left, description on the right | Lenses along the top. Files and Description panels that are hidden, docked or floating. A header with named facts. | F.8, F.14, F.16 |
| Diff | Old and new lines in full, both line numbers | Four basic helpers: hide whitespace, changed words marked inside one line, unchanged lines gray, line numbers off behind a switch. Smaller code, colored by language. | F.14, F.16, F.17, F.18 |
| GitHub | Nothing in the app opens GitHub | Open on GitHub in the title bar and the row menu, with a key. The things on screen that name something on GitHub are links to it. | F.12, F.16 |
| Settings | A sheet over the main window | A window. A Repositories table with a page for each. Debugging with sections of its own. | F.10, F.15 |
| Selected row | The system's solid selection | A tint and a bar at the leading edge, so the row keeps its colors | F.11 |

## What is settled

Each line is the owner's, from a Figma comment on 2026-11-30 unless it says otherwise.

The list:

- The details pane goes. "nix details pane altogether. just lean in on big PR rows in the main list." On the proposed window: "the space to breath is very nice".
- The list is plain columns with a header. "we should try basic columns ... it's not the final form I want, but it's a reasonable baseline." Turning columns off and bundling values that live together "become options".
- A taller row is fine. "fat rows but native scrolling and not web data-loading means scrolling to skill should be fine for a while".
- The first line is the repository, then the number, very light: "`org/repo #num`, but where the number is very light. it's mostly an easy click target and there in case someone says it out loud to you".
- Under the title, the branch and its target, every time: "`bob/add-blah-blah → main`". Showing it always avoids a special case for an unusual target.
- Column headers are "Opened" and "Status", not "Opened By" and "Life".
- Reviewers are a stack of overlapping faces, with everyone shown in a popover. No marks on the faces and no sentence. The count of people and teams sits under the faces. The sentence the session first drew, "1 commented · 12 waiting", he called "the narrativization" and "mixing types".
- Checks read "running first, then failed, then green. that's 'order of how likely they are to change soon'".
- No review threads on the row. "thread resolution is just noise these days. total comments ... is probably fine to tell you whether this place is boppin or not". He floated a setting for the raw total against those still open.
- The time of the last push sits with the checks. GitHub's "updated at", which moves on any activity, is not on the row. This follows his "if it's last push, then maybe even with what is currently called checks", and is the session's reading of it.
- Size is a total by default, with an icon. A breakdown is opted into: a line per kind of file with an icon, the file count, added and removed, right-aligned, then a rule and the sum with no icon. He drew this himself beside F.7. "the user decides their own level of fanciness. we just provide some easy to opt into defaults".
- The selected row is the tint and bar of F.11: "much nicer. ty".

The pull request window:

- Lenses, with no fixed main thing. See lean 3.
- Panels have three states, shown by buttons and not words: "we'd have a little [x] a [pin] icon or some such. I've seen 'detach' as verb for going from docked to floating".
- Open on GitHub goes in the title bar.
- The calmer diff of F.14, with changed words marked inside one line: he was emphatic that this "struck" a "vein".
- Line numbers are off by default, behind a switch: "I concur".
- A block removed or added whole has an unbroken rail at its left and a soft flat ground. Text on added lines is green `#1f5a37` and on removed lines red `#a32a22`. Numbers elsewhere use green `#1e6b3a` and red `#a32a22`, the pair he called "goldilocks".
- Folding repeated edits (F.9) is not in this round. "a super fertile vein, but also a way to bike shed to the moon and back. so let's get some real basic helpers like whitespace in on this round and come back to this super-duper-code-folding idea in later work."

Settings and the rest:

- Settings is a window. On the Repositories table: "love it."
- A page for one repository, and a Size Breakdowns section: "both are totally reasonable for this round".
- The ways out to GitHub in F.12: "definitely".
- Designs for this round may show real public pull requests. This is an exemption he gave for this project and this exercise. It does not change the rule for fixtures, tests and renders in this repository, which stay on placeholder names.

## What is proposed and not yet answered

The owner left these without a clear answer. Each has a "Needs decision" card on its row. Build to the proposal, and say so in the pull request, so he can overturn it there.

- **Which columns, and in what bundles.** Proposed as drawn in F.7: seven columns, with status beside merge, review beside comments, and checks beside the last push. The bundles are the session's first guess.
- **Columns can be turned off** from a menu on the header, and the choice is kept with the saved list, beside its filter and sort (F.6 B). He agreed to the idea and called the control a place to "carve out a more powerful version than the mac instincts would say", made "mac like to use". Keeping the choice with the list is the session's proposal.
- **GitHub's "Blocked" is left out** of the merge state, since review and checks already say why (F.3).
- **The lenses** are Description, Changes, Checks, Conversation, Commits (F.8).
- **The basic diff helpers are four.** He named only hiding whitespace. Changed words inside a line and line numbers off he then approved. Gray for unchanged lines is the session's.
- **Keys.** Return opens the pull request window, Command-Return opens GitHub. Inside a list row a link needs a Command-click, and in the pull request window a plain click (F.12).
- **Making your own size breakdown** in Settings. Proposed: this round ships the total and one breakdown, "Code, tests, docs", chosen for everything or for one repository. Making your own is in if it is cheap once the rule is a file, and is the first thing cut.
- **Under Debugging:** Sync, History, Rate Limits (F.10). "Sync" is the session's name for what the Debugging section shows today.

## Left open on purpose

- **The four states in the pull request window's header.** "there is still something off bout these 4 statuses but I don't want to block forward progress on it." Build them as drawn in F.14 and expect them to change.
- **The final form of the list.** Columns are the baseline, not the destination.

## Known only by trying

The owner asked that these be named and not settled on paper: "name the areas where we won't know until we test it", and "must find limit by touching terrain".

- How dense a row can get before it is hard to read, and whether a five-line size cell is too tall.
- Where a stock Mac control gives way to a tighter one.
- Sideways scrolling in the list, if the columns outgrow the window.
- How much of the pull request window a reader can rearrange before it is too much. His warning: "slippery slope here if we go *too* far on configurability. but clearly we are currently not enough."
- When a changed line has too many changed words to read on one line, and should fall back to old above new.
- The tint of the selected row, and every color here in dark mode, which was not drawn.
- How small code can go. 11 points is drawn.

## What to build, in order

Nine pieces. Each is a ticket under the round's ticket, MAC-181, and each can ship by itself. The order puts the model change first, because the list and the window both read from it, then the list, which the owner uses most, then the rest.

1. **Separate states in the model and the filter language (MAC-182).** Status, merge, review and checks each become their own fact with their own filter values. The single badge and its order of precedence go. Saved lists that use today's status values are carried over. The model already holds the parts: `isDraft`, `state`, `mergeState`, `reviewDecision`, `checks`. Rows F.3 and F.7.
2. **The list as a table with tall rows, and no details pane (MAC-183).** The seven columns of F.7 with F.13's size cell and reviewers. The stack of faces and its popover. The selected row of F.11. The model already holds the head branch, labels, review requests, reviews, files and commits. Whether the real sync fills every one of them, and team review requests in particular, needs checking first.
3. **Size: a total, one shipped breakdown, and kinds of file as a file (MAC-184, with MAC-150).** The rule for which paths are code, tests or docs moves out of the code into configuration, reachable from the command line tool and MCP as the product rules require. This takes in the existing ticket for kinds of file. Rows F.13 and F.15.
4. **Columns that can be turned off, kept with the list (MAC-185).** Row F.6 B.
5. **Open on GitHub (MAC-186).** The title bar, the row menu with its keys, the File menu, and the links of F.12. Small, and wanted early: it could ship before piece 2.
6. **Settings as a window (MAC-187).** The sheet becomes a window. Repositories becomes a table with a page for each. Debugging gets Sync, History and Rate Limits. Size Breakdowns is a section. Rows F.10 and F.15.
7. **The pull request window as lenses (MAC-188).** The header with named facts, the lens bar, and Files and Description as panels that hide, dock and float. Rows F.8, F.14 and F.16.
8. **The diff's basic helpers and its color (MAC-189).** Hide whitespace, changed words inside one line, gray for unchanged lines, line numbers behind a switch, the rail and ground of F.17 and F.18, code at a smaller size with its color by language, and a control for type size and spacing. The research in [research/github-data-sources.md](research/github-data-sources.md) found that a local partial clone computes a diff fast and that GraphQL has no per-file patch, which bears on where a whitespace-free diff comes from.
9. **Hard cases as fixtures (MAC-145).** The real pull requests the designs used had shapes the placeholder data lacks: 13 people and 6 teams asked to review, a draft with conflicts and failed checks, 97 files that are all tests, a branch last pushed 26 days ago. Add those shapes to the mock world under placeholder names. This takes in the existing ticket for hard cases. It is listed last and should be started first, alongside piece 1, since every other piece is drawn against it.

Each piece that changes a window updates the reference renders in the same pull request, as `AGENTS.md` describes.

## Not in this round

- **Folding repeated edits, and the other deep trims** of F.9: grouping by kind, folding generated files, moved code and import-only changes. The idea is kept in F.9 and in the "for later" strip of F.14, with the count leading the line at the left, which answers his "burying the lede". On one real pull request, 14 repeated lines were 512 of 790 changed lines.
- **A reader making their own bundles of columns.**
- **A team's own annotations on a row,** such as patterns and colors that mark who owns an area. His words: "a future settings screen and configure regexes and colors and what not and the list would start to self annotate".
- **Bots that review.** The drawings left them out. They need a look of their own.
- **Writing to GitHub.** The app stays read-only. "The review finishes here" stays an aim in the vision, and GitHub is a partner meanwhile: his word on that proposal was "close enough".

## What the real data showed

Found while drawing against 160 open pull requests from four public projects:

- GitHub hides a team's name in a review request from people outside the organization. The drawings could only count teams. At the owner's work the names are visible, so a team should show by name there.
- Projects such as kubernetes and rust say who owns an area in labels (`sig/network`, `T-compiler`). Labels are on the row for that reason. This is the session's reading of "who owns the space", and fits "truck first".
- Dropping the details pane cost one row at the same window size in the first drawing.
- Hiding whitespace turned 23 changed lines into 4 in one real file, where a list had been wrapped in a function.

## The vision

`VISION.md` is the owner's file and this round does not change it. Three of its sections now sit against what he decided on 2026-11-30, and wait on his revision:

- "A glance tells a routine change from a risky one". He now holds that risk is the reader's conclusion, and that the row leads with the repository, not with one status.
- "Scanning and reading are two jobs" still holds. Its line that the description "comes first, as high on the screen as it can be" does not: the pull request window has no main thing.
- The tests at the end resist making "anything on a row louder than its title and its status". He expects the opener and the reviewers to reach "a similar loudness level".

Until he revises it, where the vision and this file differ, this file and [decided.md](decided.md) say what the app is to be.

The same goes for two lines under "The windows" in `AGENTS.md`, which only the owner changes. "The row is for a glance. The title and the status badge lead it" describes the row this round replaces. "Two jobs, two windows" still holds, and the main window still never shows a diff.
