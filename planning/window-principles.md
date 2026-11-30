# Window principles

> A record, not current guidance. This file describes the stack of panes that the main window was until 2026-11-29. That window was removed the same day, and the `paneStackWindow` experiment with it. See "The list and details window and the pull request window are the app" in [decided.md](decided.md). What the windows are judged against now is under "The windows" in [AGENTS.md](../AGENTS.md).

What the main window's stack of panes is judged against. [decided.md](decided.md) records what was built. This file says why, so that a change to the window can be checked against a principle before a symptom is patched.

The owner asked for this on 2026-11-28, after using the first build of the `paneStackWindow` experiment: "lets discuss a bunch of features but then try to back out some axioms rather than make tactical fixes." The metaphor and the quoted lines are his. The principles are the session's wording of what he described, and he agreed to them the same day. The numbers are defaults, and he expects to change them.

There is one window. The `paneStackWindow` experiment only decides whether its sheets may lie on one another. See "One window, with or without lifting" below.

## The metaphor: sheets of paper

The owner's words: "the 'physically consistent' thing is the metaphor of pieces of paper sliding on top of the other. literal paper doesn't reshape itself when covered. but it does get darkened by the shadow of the sheet above."

A pane is a sheet. Three things follow from taking that literally.

- **A sheet has its own size.** Sliding another sheet over it does not change the size or what is drawn on it.
- **A sheet under another is in its shadow.** It is a little darker, and less of it shows.
- **Widths are not zero sum.** In a classic list and detail view the widths have to add up to the window, so each one needs a limit. Sheets overlap, so they do not. His words: "since we allow sliding over, it's (quite literally, lol) not zero sum."

When a question about the window comes up, ask first what a sheet of paper would do.

## The principles

### 1. A pane is a selection made visible

Every pane above the base exists because something is selected in the pane below it. The stack is the chain of selections and nothing else.

- Selecting a row opens its pane.
- Clearing the selection closes that pane and every pane above it. There are three ways to clear it: click the selected row again, click empty space in its list, or press Escape.
- Selecting a sibling replaces the pane, and closes any above it.

This holds for Settings too. The owner, the same day: "settings should just be in another pane, not its own modal/window." Settings is a row in the navigation list, its sections are a list, and each section is a pane.

This rules out a pane with no selection behind it, and a selection with no pane. It also rules out a second meaning for a second click. A double click on a title row used to open and close it. In the stack the disclosure triangle is the only way to do that, with the Left and Right keys.

### 2. Motion says what changed in the hierarchy

- Going deeper or shallower slides a pane in or out.
- Moving sideways, to a sibling, swaps the pane in place with little motion. Two things at the same level changed places, so little should move. Arrowing down a list with a page open is a run of swaps.
- Nothing else moves.

With Reduce Motion, both are a fade.

### 3. Covering changes emphasis and extent, never content

A covered pane is dimmed a little and shows less of itself. Its layout, its scroll position and its selection stay exactly as they were. It does not reflow, collapse, or turn into a button.

Every part of a covered pane that still shows is live, as the visible part of a sheet of paper is. A click on a row there selects it, and a click on empty space there clears the selection. So a navigation list that is covered down to its icons is still a list of things to click.

The owner's earlier words for this were "UI shouldn't change just because a pane has slid over top of it." The first build took that to forbid dimming. Dimming is emphasis, not content, and the shadow is part of the metaphor.

**Hooked and unhooked.** How a pane is drawn says whether it lies on another. The owner, on 2026-11-28: "in the more unfurled version I'd like the pane to be fully pushed up and aligned to the top in a fairly classic configuration. it does not have a round rect upper left corner in this case. if space is limited or I drag a divider, then the pane will 'unhook' from that position and move down to let a little content peek over the top. it will also develop a round rect in that corner."

- A pane is **hooked** when the pane under it shows whole. It sits flush at the top with square corners, beside its neighbor, as in a classic window of columns. Nothing is dimmed.
- A pane is **unhooked** the moment it covers any part of the pane under it, by a drag or for lack of room. Four things change together, since they say one thing: it drops one step, its top leading corner rounds, it casts its shadow, and the pane under it dims.
- Dragged back to within a few points of flush, it snaps and hooks again.
- The steps count only the overlaps. An unhooked pane sits one step below the pane it covers, and a hooked pane takes the height of the pane it is hooked to.
- A step is as tall as it takes to show most of the title of the pane under it. The owner, on 2026-11-28: "in the 'unhooked' mode, we should make the default height to be whatever reveals about 80% of the height of the title text." It was 10 points before, which showed a sliver of the bar and none of its title.
- Nothing inside the pane moves when it hooks or unhooks. Only its frame changes.
- The navigation list is the table the sheets lie on, and is never unhooked.

**Lines between panes.** Every pane, the navigation list included, owns one hairline on its trailing edge, and no pane draws one on its leading edge. Side by side, two panes share that single line, so there is never a double border. When a pane unhooks, the pane under it keeps its own line, which shows above and beside the lifted pane, and the lifted pane has its shadow and no line. The owner asked for the navigation list's border "when the detachment occurs" and no double border otherwise. The one rule for every pane is the session's wording.

### 4. Geometry belongs to the person

Every sheet is moved by its own leading edge, where its grab handle is. The owner first asked for one driving edge, "the left edge of the currently top pane", after the earliest handles proved tricky. Then, with hooked panes in front of him, he pointed at the handle of a sheet in the middle of the stack: "from this configuration I'd like to be able to move that specific grab handle." The seventh principle says what the other sheets do when one is moved.

The rules below are written for the top pane. They hold for any sheet, with the sheets over it staying where they are.

Every view has a least and a greatest width (see the sixth principle), so one rule covers every pane.

- A tug on the driving edge first **resizes** the top pane, within its range.
- For a list, "its range" on this edge runs from its least width up to the width the person set at its trailing edge, not up to the greatest a list may be. Otherwise the edge would behave differently depending on how the list was last dragged.
- Once the pane is at its greatest width, the same tug **moves** it, and what is left on its trailing side is dead space.
- A view with no greatest width, such as a diff, only resizes. A view with a single width, such as a thread, only moves.
- During a drag the other sheets stay where they are, by the seventh principle. Only the dragged sheet moves, until a limit catches.

Proportion is for when the layout makes room by itself. When a pane is added or the window narrows, the peeks under the top pane shrink together and "try to keep their relative proportions (pursuant to min widths)", each no further than the floor. The owner first asked for the same proportions under a drag, and least disruption replaced that. The floor is 48 points today. The owner: "48 is a current min but we'll probably massage that behavior over time."

A list's own width is set at its trailing edge, within its range. That part is the session's wording: the owner named only the driving edge.

Under a thread, the diff runs on to the window's edge, so a thread moved to the leading side shows the diff on its trailing side, as a sheet of paper would.

The app supplies defaults and floors. What the person sets is window state, remembered for each kind of pane. The rule is one function in one place, with its numbers named.

### 5. Nothing appears that was not chosen

Empty space is allowed to be empty. It is dead space, as the sixth principle has it: nothing is drawn there, not even a line saying what would go there. An earlier version of this principle kept one quiet line, and the build of 2026-11-28 removed it.

A dashboard or an overview is content, so it is something to select, and it gets its pane by the first principle. A title row's overview is the model: select the row, and the overview is its pane. An overview of a whole list, if it earns its place, is the first row of that list. The owner: "the 'empty state is a dashboard' thing is kind of a bust … the dashboards may still be interesting, but as a 'first item' of a list maybe."

### 6. The layout responds, the views do not

The owner, on 2026-11-28: "the overall motif here seems to [be] experimenting with making the layout do the responsive handling, but the individual data views are more rigidly specific widths or width ranges."

- Every view has a width, or a range of widths, of its own. It is drawn at a width in that range and never has to cope with any other.
- The layout does the responding. Sheets slide, cover one another down to the floor, and leave dead space. A view is never stretched to fill a window, and never drawn narrower than its least width.
- Where the two collide, the view's least width wins and the sheet is clipped by the window's edge. Four panes deep in the smallest window, the page is drawn at its least width and runs 4 points past the edge.
- A sheet is as wide as its view, so it has a trailing edge too. A lower sheet ends where its view ends and does not run on to the window's edge, which is what left stray lines above the sheets over it.
- When there is room to spare, a pane sits hooked to the pane under it, at the leading side. The dead space is all on the trailing side.
- **Dead space** is the table the sheets lie on: the window's plain background, with nothing drawn and nothing to click.
- A corner is round when the sheet is lifted and that corner shows. Leading: when the sheet lies on another. Trailing: when the sheet's own trailing edge shows inside the window.

This replaces an earlier line in the fourth principle, that a list has a least width and no greatest. That came from the owner's "it's (quite literally, lol) not zero sum", which still holds: the widths do not have to add up to the window. A greatest width is about the view, not about the room.

### 7. Least disruption

The owner, on 2026-11-28: "I want to maybe call this the 'principle of least disruption'? … it's also the idea that these are 'sheets of paper', and if I have 3 sheets of paper fanned out like playing cards, I can wiggle #2 without disrupting #1 or #3."

- **Moving one sheet moves that sheet.** A drag on a sheet's grab handle moves its leading edge. The sheets over it and under it stay where they are. Only their height may change, when a sheet hooks or unhooks.
- **Until something catches.** A sheet cannot leave a gap between itself and its neighbors, show less of a covered sheet than the floor, or go outside its own range of widths. When a drag reaches one of those limits, it "should try to tug the other views along, up to the constraints", and only as far as it must, nearest sheet first.
- **Closing puts back what opening displaced.** The owner: "say I have [A, B] panes and that fits. then [A, B, C] and now B is partially on top of A. if I close C, then in the same animation I'd like B to try to swing back to its old hooked home." What a sheet gave up to make room is given back when the room returns, in the one animation that closes the pane. Making room is never remembered as if the person had chosen it.
- **What the person placed stays placed.** A sheet moved by hand keeps its place until it is moved again or reset.

## One window, with or without lifting

The owner, on 2026-11-28: "what I'd like to do is have the main view use basically the same layout and then the experiment is really just the 'unhook' behavior. so in the default view, the same panes and titlebar and whatnot, just lay themselves out like apple mail or whatever … a lot of this can get promoted beyond experiment." Asked whether the new default window should sit behind a second switch: "reuse the current experiment."

So the navigation list, the lists, the page, the title bars, Settings as panes, releasing by a second click, the swap between siblings, the single line between panes, and each view's range of widths belong to the window itself. The experiment switch turns on one thing, lifting.

**With the experiment off, nothing is lifted.**

- The navigation list, a list and a page are three flush columns, as in Mail. Every pane is hooked, always.
- A column shows the deepest sheet of its kind. Two lists deep, such as Repositories and then a repository, the list column shows the deeper one and its title bar is the path, where a click on an earlier part goes back to it. That part is the session's choice: the owner settled the diff, and a modal list makes no sense.
- A fourth level is a modal. The owner chose it over replacing the page column: the diff, and a thread on it, open over the window. The cost was put to him and accepted: a modal cuts the diff off from the list and the page.
- Title bars have no grab handle, and the title sits at the leading end. The line between two columns is dragged to resize them, each inside its range.
- A button in the title bar hides and shows the navigation list. The owner: "we can keep/bring-back the left nav toggle trigger". The window cannot be made narrower than its columns need, and hiding the navigation list lets it go narrower.
- This is the one place a view has to respond to the room it gets, since the layout cannot overlap. The page gives first, down to 600 points.

**With the experiment on, sheets may lie on one another,** and principles 3, 4, 6 and 7 govern how. Nothing else differs.

Principles 1, 2 and 5 hold either way.

## The title bar

Every pane that slides has a title bar. The base does not, since it does not slide. The owner: "each sliding pane should have some kind of title bar. this should be muted … the title is left justified as we want it to have a good chance of being visible when the pane is covered."

- **Muted.** It names the pane and stays out of the way of the content under it.
- **Title at the leading end.** A covered pane shows its leading edge, so that is where its name goes.
- **A very faint grab handle** at the leading end, before the title, where sheets can lie on one another. Where they cannot, there is no handle and the title sits at the leading end by itself. The owner: "in non-experimental mode we can just get rid of the grab handle and let the title be left aligned." It is the handle of the fourth and seventh principles: a drag that starts on it moves that sheet's leading edge, whether the sheet is on top or covered. It is always the same six dots. Leaving out the corner dot under a round corner was tried and the owner called it "too cute by half".
- **As wide as its sheet.** The bar is part of the sheet and ends where the sheet ends.
- **Nothing in it closes the pane.** The owner first asked for "a subtle [x] for closing", then the same day: "I don't think we need the close [x] at all. but let's put a very faint grab handle visual there instead." A pane closes when its selection is released, by the first principle: a second click on the selected row, a click on empty space in its list, or Escape.

## Defaults

Starting values, not rules. Each one lives in one named place in the code.

| What | Default |
|---|---|
| Least peek of a covered pane | 48 points |
| Dimming of a covered pane | slight, and no stronger for being deeper in the stack |
| Navigation list width | 200 points |
| List width | 380 points, in a range of 260 to 520, set by dragging |
| Pull request page width | 760 to 1,040 points |
| Settings section width | 560 to 720 points |
| Thread width | 420 points |
| Diff width | at least 720 points of code, and no greatest |
| Drop of an unhooked pane | whatever shows 80% of the height of the title text under it, about 18 points |
| Snap back to hooked | within 8 points of flush |

## What these replaced

The first build of the experiment, on the same day, did these. Each is superseded.

- A dashboard beside a list and at the base, as an empty state.
- A list fixed at 300 points.
- Covered panes that folded straight to a 48 point peek.
- Covered panes that were not dimmed.
- A click on a peek, or on a covered page, that went back to that pane.
- A click on the selected row that did nothing.
- A handle on every edge where one pane lay on another, each setting one pane's peek. One edge drives now.
- Lower panes giving way oldest first. They give way together, in proportion.
- A back button in a pane's own header. Releasing the selection closes the pane.
- Settings as a separate window, opened from its row.
- Every pane drawn lifted, stepped down with a round corner and a shadow, whether or not it covered anything.
- Sheets that ran to the window's trailing edge whatever their view's width.
- A list with no greatest width.
- Two rules for the driving edge, one for a pane that fills and one for a pane with a fixed width.
- One driving edge, on the top pane only. Every sheet's own handle moves it.
- Every sheet moving when one edge was dragged. Now the others move only when a limit catches.
- A drag that saved the place of every covered sheet, including room the layout had made. Only the dragged sheet's place is saved.
- A navigation list with no border.
- A separate default window, with tabs for saved filters, a list and a page with a fixed header, and no navigation list.

## Still open

- Whether the overview of a whole list stays as a first row. The owner said "maybe".
- Folders in favorites, one level deep, in manual order.
- The numbers in the function that makes lower panes give way, and whether proportion is the right rule once it is felt.
- What, if anything, dead space is for.
- The numbers in each view's range.
- Whether the modal for a diff holds up in use. It cuts the diff off from the list, which is why lifting exists.
- When lifting stops being an experiment.
