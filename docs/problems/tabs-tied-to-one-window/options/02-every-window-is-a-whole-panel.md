---
problem: tabs-tied-to-one-window
title: Every Varnick window is a whole panel, with its own search, strip, board and Settings
summary: Recommended against for now. In place of option 01's tab windows beside one launcher, Varnick opens as many panels as the user wants, one or more per display. Each has its own search and prompt, its own strip and tab on screen, and its own board, outline, Resources and Settings over them. Desks are option 01's slice 2, over these windows. It is the most uniform answer, since any window does anything. But it splits the model in two (what every window shares, and what each window shows), and it makes "the panel" ambiguous for the show/hide shortcut, pinning and Panel access. It costs about twice option 01's first slice, and most of its gain is reachable later from option 01. The reason to reject it, should the user agree, is ready in Further Notes.
status: proposed
---

Working names as in option 01: **desk**. The windows here are all panels, so no second noun is needed.

## Solution

- **A new window is a copy of the panel's views,** and New window (proposed ⌘⇧N) opens one on the display the user picks. Each window shows the search, one tab, the board, the outline or Resources, with Settings over any of them, as the panel does today. Each has its own strip of its own tabs, and its own typed search and prompt, selection and results.
- **One window stays the launcher:** the one the show/hide shortcut toggles, which floats and hides when it loses the keyboard unless pinned. The others sit at the normal level, stay up, and are brought forward by a click or a key (proposed ⌃⌥W).
- **Pinning** stays the launcher's.
- **Desks** are option 01's slice 2, over these windows.
- **Notices, `pane_open`, `tab_open`, other machines' tabs, the phone, restart and an unplugged display** go as in option 01. A notice whose tab is in a window brings that window forward.

## Trade-offs

- **Any window does anything.** The board can stay up on display 3, a search can run on display 2, and ⌘N works in place everywhere.
- **The model splits in two.** Today one model holds the search (its text, results, selections, the prompt's words, the session list) together with the views over it (the four covering flags, the split picker, the strip, the project choice) and the shared state (tabs, Recent, peers, notices). Every window needs its own copy of the first two. The search's own state (its text, results and selections) is read on about 190 lines of the model and the launcher view, counted by name. Option 01 leaves it single, adding only which window a prompt's new tab opens in.
- **The panel's fixed-size rule is per window.** The panel's height is worked out for every view it shows (where-it-breaks.md, Panel size). Each window needs its own working-out, and each new row of the search must add to every one.
- **Singletons become per window,** each with its own reading rules: the board's once-a-second ticker and its asks of the paired Macs, Resources' process read, and the outline's one caret and selection.
- **"The panel" stops meaning one thing.** Panel access's `panel`, `show`, `keys` and the outline's reads would each need a window named or chosen. A session's `show` today never moves the keyboard and refuses under a hidden panel; with several panels that rule must say which one.
- **The cost is roughly twice option 01's first slice,** for a gain that option 01 can mostly reach later: a tab window that shows the board, the outline or Resources (option 01's Further Notes).

## User Stories

1. As the user, I want to search, start a session or open the board in whichever window I'm in.
2. As the user, I want to keep the board up on one display while I work on the others.
3. As the user, I want the show/hide shortcut to keep bringing up one launcher.

## Implementation Decisions

- **The model is split** into what every window shares (tabs, Recent, Completed, the ended cards, peers, notices, projects, agents, the store) and a view model per window (the search and its results, the tab on screen, the covering views, the pickers, the strip, the project choice).
- **One window is the launcher,** the one the show/hide shortcut and pin act on.
- **Saved state** is option 01's, with each window's view kept in memory only.

## Testing Decisions

As option 01, with every search, board, outline and Resources check run in two windows at once.

## Out of Scope

As option 01.

## Further Notes

- **Inferred:** the size of the split, from counts by name at 997799f: about 100 lines in 20 files for the tab on screen and the panel (option 01's Further Notes), and about 190 lines of the model and the launcher view for the search's text, results and selections. Not designed further.
- **Effort, a rough guess (agent time, not measured):** about 30 to 45 hours before desks.
- **Reason, if rejected:** it splits the model in two for a gain that option 01 reaches more cheaply: windows that hold tabs, then a window that shows the board or the outline. It also makes "the panel" ambiguous for the show/hide shortcut, pinning and Panel access.
