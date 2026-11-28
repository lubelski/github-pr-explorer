# Window principles

What the main window's stack of panes is judged against. [decided.md](decided.md) records what was built. This file says why, so that a change to the window can be checked against a principle before a symptom is patched.

The owner asked for this on 2026-11-28, after using the first build of the `paneStackWindow` experiment: "lets discuss a bunch of features but then try to back out some axioms rather than make tactical fixes." The metaphor and the quoted lines are his. The five principles are the session's wording of what he described, and he agreed to them the same day. The numbers are defaults, and he expects to change them.

These apply to the window while the `paneStackWindow` experiment is on. They are the direction for the window, not yet the only way it draws.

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

### 4. Geometry belongs to the person

One edge drives: the leading edge of the top pane. The owner, after dragging the first handles: "the stacked pane widths are tricky. what I want to do is have the left edge of the currently top pane be the 'driving' drag handle."

What a drag there does depends on what kind of pane is on top.

- **A pane that fills**, such as a page, a diff or a Settings section, runs from its leading edge to the window's trailing edge. Dragging its leading edge resizes it. The panes under it share what is left, and their peeks "try to keep their relative proportions (pursuant to min widths)".
- **A pane with a fixed width**, such as a list, keeps its width. Dragging its leading edge moves it over the panes under it, whose peeks keep their proportions the same way. What is left on its trailing side is dead space. It is emptier than an empty state: nothing is drawn there but the quiet line of the first empty selection.

A fixed-width pane's own width is set at its trailing edge, with a least width and no greatest. That part is the session's wording: the owner named only the driving edge.

The same proportions hold when nobody is dragging. When a pane is added or the window narrows, the peeks under the top pane shrink together, in proportion, each no further than the floor. The floor is 48 points today. The owner: "48 is a current min but we'll probably massage that behavior over time."

The app supplies defaults and floors. What the person sets is window state, remembered for each kind of pane. The rule is one function in one place, with its numbers named.

### 5. Nothing appears that was not chosen

Empty space is allowed to be empty, with one quiet line that says what would go there.

A dashboard or an overview is content, so it is something to select, and it gets its pane by the first principle. A title row's overview is the model: select the row, and the overview is its pane. An overview of a whole list, if it earns its place, is the first row of that list. The owner: "the 'empty state is a dashboard' thing is kind of a bust … the dashboards may still be interesting, but as a 'first item' of a list maybe."

## The title bar

Every pane that slides has a title bar. The base does not, since it does not slide. The owner: "each sliding pane should have some kind of title bar. this should be muted … the title is left justified as we want it to have a good chance of being visible when the pane is covered."

- **Muted.** It names the pane and stays out of the way of the content under it.
- **Title at the leading end.** A covered pane shows its leading edge, so that is where its name goes.
- **A very faint grab handle** at the leading end, before the title. It marks the driving edge of the fourth principle. On the top pane a drag that starts on it is a drag on that edge. On a covered pane it is only drawn.
- **Nothing in it closes the pane.** The owner first asked for "a subtle [x] for closing", then the same day: "I don't think we need the close [x] at all. but let's put a very faint grab handle visual there instead." A pane closes when its selection is released, by the first principle: a second click on the selected row, a click on empty space in its list, or Escape.

## Defaults

Starting values, not rules. Each one lives in one named place in the code.

| What | Default |
|---|---|
| Least peek of a covered pane | 48 points |
| Dimming of a covered pane | slight, and no stronger for being deeper in the stack |
| Navigation list width | 200 points |
| List width | wider than the first build's 300, and set by dragging |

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

## Still open

- Whether the overview of a whole list stays as a first row. The owner said "maybe".
- Folders in favorites, one level deep, in manual order.
- The numbers in the function that makes lower panes give way, and whether proportion is the right rule once it is felt.
- What, if anything, dead space is for.
- Whether these principles replace the window as it draws with the experiment off.
