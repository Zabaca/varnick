---
problem: panes-cant-leave-their-tab
title: Move a pane to any tab of the machine it runs on, by key and then by drag, and into a tab of its own anywhere
summary: Recommended. A pane moves to another tab without ending, and the tab it leaves closes if the pane was its last. Three slices. First Move pane (⌘⌥⇧N), a picker of this Mac's other tabs, new tabs and new windows. Then a drag by the grip into a tab in any window, onto a strip as a tab of its own, or onto the desktop as a new window, with the zones the drag within a tab already shows. Then paired machines, through one new request, so a machine's tabs give and take panes among themselves. A pane never joins a tab of another machine; that drop is refused with the reason. Any pane can still become a tab of its own in any window here, since windows are this Mac's.
status: in-progress
---

Accepted by the user on 2026-12-08 ("so possible to do it in the same machine, and refuse on another. right?" … "ok lets go"), with the plan's recommendations on the open questions taken as offered and not objected to: an emptied tab's history joins the target tab's; ↩ lands the pane beside the target tab's focused pane and ⇧↩ below it; the grip shows on a tab's only pane; a drop on the centre of a pane in another tab swaps the two; the default key for Move pane is ⌘⌥⇧N.

## Solution

**What a move is.** The pane leaves its tab and joins another, in one step.
- It carries on as it was: Claude mid-turn with its background work, a shell's running command, a page with a form half filled, an app's server, a file at its place.
- Nothing is started, ended or resumed.
- The keyboard follows it: the target tab comes up in its window with the pane focused.
- The tab it left keeps its other panes, the one that grows into the space taking focus, as when a pane closes.
- **The tab it left closes if the pane was its last** (the user's decision 1).
  - Nothing ended, so the tab goes into no Recent, no ended card and no Completed.
  - Its history joins the target tab's.
  - A tab of one pane moved to a new tab or a new window is simply the tab moving, with its name and history, as a tab dragged out of its strip moves today.

**Move pane (⌘⌥⇧N), the first slice.** A picker over the focused pane, like the move picker's card, lists in order:
1. every other tab in a strip of the Space, the key window's first, each with its window and its pane count;
2. a new tab in each window, the panel's strip included;
3. a new window on each display.

The keys:
- ↑ and ↓ move, and 1 to 9 pick a row.
- ↩ puts the pane beside the target tab's focused pane, side by side at half; ⇧↩ puts it below that pane, stacked.
- esc cancels.
- A tab that can't take the pane (another machine controls it) is listed with that reason as its detail, and choosing it beeps.

**The drag, the second slice.** The grip shows on every pane, a one-pane tab's included. Within the tab, the drag is what it is today. Once the pointer leaves the tab's panes, what is under it decides:

| Under the pointer | What shows | What the drop does |
|---|---|---|
| **Another window's tab** | That tab's bands and the zones of the pane under the pointer, drawn there exactly as within a tab | The edge splits that pane on that side, half each. The centre swaps the two panes, each into the other's tab. A band runs the pane along that whole side of that tab, at half. |
| **A tab in a strip** (any strip, its own included) | The tab outlined, as the tab drag outlines a strip | The pane joins that tab beside its focused pane, as ↩ in the picker does |
| **A strip, between or after its tabs** | The accent bar where a tab would land | A new tab holding the pane, there |
| **Outside every window of the Space** | Nothing over the windows | A new window on that display, with a new tab holding the pane |
| **The source window outside its panes and strip** (the file tree, the header; the projects column was removed on 2026-12-08) | Nothing | Nothing |

- **A ghost** follows the pointer: the pane's name and what a drop would do ("Into ‹tab› in the window on ‹display›", "New tab in the panel", "New window on ‹display›"). It also gives the reason when a target is locked or on another machine.
- **Esc cancels**, and so does a drop on the dragged pane or where nothing is highlighted.
- **The source tab stays on screen for the whole drag.** A strip's tab is a target, never a tab shown on hover: hiding the source would cancel the gesture.

**Paired machines, the third slice.**
- **A pane of another machine's tab moves to another of that machine's tabs,** or to a tab of its own there, from the picker or the drag. That machine makes the move, so every Mac, the phone and the board see it.
- **A tab of its own can be put in any window here.** Windows are this Mac's alone, so a paired machine's pane can sit in a window beside this Mac's tabs.
- **A pane never joins a tab of another machine.** The picker doesn't list such tabs. The drag's ghost says "‹pane› runs on ‹Mac›: it can join only ‹Mac›'s tabs. Drop it on a strip to give it a tab of its own."

## Trade-offs

- **Decision 2 holds where a pane can really move.** A paired machine's tabs give and take panes among themselves, and its panes can be put in any window here. It doesn't hold across machines: no local pane goes into a paired machine's tab, and none of its panes into a tab here. Options 02 and 03 are the two honest ways across, each with a cost.
- **Nothing ends,** which is the point of a move. Nothing is copied or resumed either.
- **The keyboard path ships first and alone.** It needs no geometry, and the drag builds on the same move.
- **No new rule for the board, notices, search or the phone.** Each already finds a pane's tab when it looks.
- **The grip on every pane** covers a little more: a lone Claude pane now shows it on hover too.
- **A drop on a tab in a strip** places the pane by a rule, beside the focused pane. To choose the place, drop on the tab where it shows in another window, or move the pane again within the tab.
- **A paired Mac viewing a tab needs a fix** to follow a move made on the tab's host, even for the first slice's local moves.
- **One new request, and the headless relay reinstalled,** for the third slice. No protocol bump.

## User Stories

1. As the user, I want to drag a pane from a tab in one window into a tab in another window, beside or below a pane I choose.
2. As the user, I want to move the focused pane to another tab from the keyboard.
3. As the user, I want to pull a pane out into a tab of its own, in this window, another window or a new window.
4. As the user, I want the pane to carry on as it was: Claude mid-turn, a shell's command, a page's state.
5. As the user, I want the tab I emptied to close, with nothing left behind in Recent or the board.
6. As the user, I want the keyboard to land in the moved pane.
7. As the user, I want the new arrangement back after a restart.
8. As the user, I want a paired machine's tabs to give and take panes, made on that machine so every device sees it.
9. As the user, I want a paired machine's pane in a window here, as a tab of its own.
10. As the user, I want to be told why a drop or a pick is refused: a tab another machine controls, or a pane that runs on another machine.
11. As the user viewing a paired machine's tab, I want a move made there to show here without a stale or doubled pane.

## Implementation Decisions

**Three slices, each shippable.**
1. **Move pane by key between this Mac's tabs.** It brings the move, the tab bookkeeping, the picker and the viewer fix. Until slice 3, a pane of another machine's tab is refused with a sentence, and that machine's tabs aren't listed.
2. **The drag** across tabs, windows, strips and the desktop.
3. **Paired machines:** the new request on a Mac host and a headless host, and both the picker and the drag offering the same machine's tabs.

**One move in the model.** It is the only way a pane changes tab. The picker, the drop and a host answering the request all call it.
- **Its input:** the pane and a target. The target is one of:
  - a pane of a tab and a side;
  - a band of a tab;
  - a swap with a pane of another tab;
  - beside or below a tab's focused pane;
  - a new tab in a window;
  - a new window on a display.
- **The checks, before anything changes:**
  - the layout lock of both tabs;
  - neither tab closing (a Done or a × under way);
  - neither tab a run nobody opened, nor the voice session's.
- **Then, in one main-actor step:**
  - maximize lets go in both tabs;
  - the source is laid out without the pane, and the target with it;
  - each terminal gets at most one resize;
  - the target is shown through `activate` in its window, with the pane focused;
  - the model saves once.
- **The source's focus** goes to the pane that grows into the space, without the keyboard, since the keyboard goes with the moved pane.

**One pure rule for the two layouts**, beside the layout rules the drag within a tab uses:
- the target with the pane added beside a pane on a side, or along a band;
- a swap across two layouts;
- the source with the pane removed.
- Within a tab, the existing rules stay as they are.
- The zone reading in another tab is the same pure function, given that tab's frames and no dragged pane, so what is drawn and what takes the drop can't disagree there either.
- No check covers the layout rules today. These new ones get cases in a check target, since there is no test target.

**The tab it leaves**
- **Emptied, it is removed from the tab list** with the exit handler's invariants:
  - nothing points at it (the key window's tab, the selection, the tab being renamed);
  - its window shows the neighbour the tab move picks, or stays empty, or the panel shows its search.
  - It goes into no Recent, ended card or Completed.
  - Its history joins the target's, newest first, at most 50.
  - Its name goes.
- **A one-pane tab** moved to a new tab or a new window is the tab move (`move(_:to:)`), keeping its id, name, history and saved window.
- **Search's tab entries** for the conversations that moved are written at once, as a rename or a close writes them.

**What moves with the pane** (the problem's "What a move changes")
- **Tab history:** the moved Claude pane's conversation is claimed by the target at the save, by the history rules. Earlier conversations stay where they were left, unless the source closes and its history joins the target.
- **Opened-by marks:** a move is the user's act.
  - The moved pane becomes the user's, as a focus makes it.
  - Every mark naming it is cleared, in both tabs.
  - So a move never gives a session the right to end a tab or close a pane.
- **Origin:** the moved pane takes the target tab's origin, in its record and its zmx label, as `pane_open`'s pane does in a tab another machine controls. A tab made for another machine then still ends whole when that machine closes it. This matters only for a tab made for another machine. The label is written with zmx's `set`, which `take` uses for the control label; setting the origin label that way is inferred, not done today.
- **The projects row:** the existing rules. The source keeps its row unless its anchor pane left. A Claude pane moved into a tab with none takes the target's row over, and showing the target moves the column's choice to it.
- **The board, notices, app messages, Scratch areas, watches:** nothing to do. Each is kept by the pane's id, or finds the pane's tab when it looks (verified).

**A Mac viewing another machine's tab follows the move.** This lands in slice 1, since a local move here changes what a paired Mac sees.
- When it takes in a host's listing, a Claude or terminal pane that the host now lists in another of its tabs leaves this tab:
  - it moves to that tab's view when that tab is open here, as the same session, keeping its card's live screen;
  - otherwise it closes silently, as a card closing ends nothing.
- Removals come before additions, so no pane is in two tabs here.
- A Mac can only see a move on the host while it views without control: the host's own lock refuses a move into or out of a tab another machine controls.

**The picker is the move picker with what it moves.** Its state holds a tab or a pane. So every guard that holds back keys, dividers, drags, Panel access, the window-focus keys and the overlay while the move picker is up holds for it, with no new flag.

**The drag reuses the tab drag-out's machinery.**
- **Within the source tab,** the drag is the tab's own, as today.
- **Once the pointer leaves the source's panes,** the model reads it in screen space each move, as the tab drag does. It checks the visible windows of the Space front to back: their strips, then their panes areas. It sets the reading on the target tab's own drag, so that tab's overlay draws its bands, zones and preview, and clears it on leaving.
- **Each panes area reports its screen rectangle** through a probe asked of AppKit, as each strip does.
- **The ghost is the tab drag's ghost window.**
- **Esc** goes through the key monitor to the source tab's drag, and hides the ghost.
- **The drop happens a turn after the gesture ends,** as the tab drag's does, so no view is torn down inside the gesture.
- **No drag starts** while a picker, the Restart card or the Quit card is up.

**Shortcut.** Move pane to another tab, in Settings › Shortcuts › Splits. Default ⌘⌥⇧N, which yields to a key the user already gave another action, as the window keys do.

**Paired machines (slice 3)**
- **A new request, for a listed Mac only, as `arrange` is.** It names the source tab, the pane, and the target tab, or none for a new tab, with the target's layout holding the pane.
- **The host checks:**
  - control of both tabs, as `arrange` does, a new tab counting as the asker's;
  - that the target's layout holds the target's panes plus this one, each once.
- **Then it moves the pane.**
  - A Mac host uses the same move.
  - A headless host, under its state lock, rewrites the pane's record to name the new tab and both tabs' layouts.
  - Either answers with the new tab's id when it made one.
- **On this Mac:** the move is applied to the views at once, and listings of both tabs are held back until the host answers, as for a split. A refusal shows on the pane, and the next listing puts the host's layout back.
- **No protocol bump.** An older host answers "Unknown request", read as "upgrade that host". The headless relay is reinstalled with its Upgrade button.
- **The phone and Panel access get no way to move a pane.**

**State and persistence**
- **No new saved field.** A pane's record moves from one saved tab's layout to another's, and an emptied tab is dropped, so an older build reads the file as it is.
- **A pane of a paired machine in a tab of its own** is saved as another machine's tab, with its window. An older build ignores the window, as for any tab.
- **The shortcut** is one more saved binding, as Move tab's was.
- **A headless host's files keep their shape.**

**Several Spaces, with no main window** (option 01 of `tabs-tied-to-one-window`, slice 2, a direction)
- **The targets are tabs and windows of the Space on screen.** The panel is one window among them, with its strip, and only its own row ("a new tab in the panel") names it. A Space with no main window drops that row and changes nothing else.
- **Nothing about windows is saved per pane.** A pane joins whatever Space its target tab is in.
- **A pane can't go to a tab on a Space not showing.** It goes with its tab, or moves to a tab of this Space first. That matches slice 2's move picker, which lists only the current Space's windows.

## Testing Decisions

- **No test target.** The new layout rule gets a check target's cases:
  - into each side of a pane, and each band;
  - a swap across two layouts;
  - the source losing its last pane;
  - a nested source;
  - fractions untouched elsewhere.
- **Build:** `make build`, then the `make check-*` targets (`check-windows` for the drop choice).
- **By hand, after the user restarts Varnick:**
  - **Panes alive.** Move each of these by the picker and by a drop into a tab in another window on another display:
    - a Claude pane mid-turn with a background shell;
    - a terminal running `top`;
    - a page with a form half filled;
    - an app;
    - a file;
    - the Transcript.

    Each carries on, typing goes to it, and a terminal is resized once (`VARNICK_LOG_RESIZE=1`).
  - **The emptied tab** closes. It is not in Recent or on the board, its window shows its neighbour, and its history is in the target's.
  - **A one-pane tab** dropped on another window's strip moves whole, keeping its name.
  - **Zones in another window:** each side, the centre (a swap across tabs) and each band preview what they do.
  - **Strips:** a drop on a tab joins it beside its focused pane, and a drop between tabs makes a new tab there. The desktop makes a new window on the display dropped on.
  - **Esc mid-drag,** and a drop where nothing is highlighted, change nothing.
  - **Locked:** a tab another machine controls refuses in the picker, in the ghost and on the pane.
  - **Restart:** both tabs come back as moved.
  - **A paired Mac viewing** the source and the target sees the pane move within about 5 s, never doubled.
  - **Slice 3:**
    - a pane moved between two tabs of a paired Mac, and of a headless host, in control of both; the phone's switcher follows;
    - a paired Mac's pane dropped on a strip here becomes its own tab in that window, still on its host;
    - a cross-machine drop is refused with the sentence.

## Out of Scope

- Moving a pane across machines (options 02 and 03).
- A session moving panes (Panel access), the phone moving panes, and undo.
- Moving several panes at once, or merging a whole tab into another.
- Showing a strip's tab on hover mid-drag.
- Moving a pane to a tab on another Space (not built).

## Further Notes

- **The user's decisions of 2026-12-08, relayed by the lead:**
  1. a tab whose last pane is moved away closes;
  2. a paired machine's tabs take part, "let them give or take panes", over the lead's suggestion to leave them out.
- **ADR:** once accepted, ADR 0034 gets an amendment for slice 3. A pane moves between tabs of its host through the new request, and a tab is still one machine's.
- **CONTEXT.md:** the Pane and Tab entries say a pane can move to another tab of its host, and that the tab it leaves closes when it was the last.
- **where-it-breaks to update:**
  - **Sessions and tabs:** the one move; the emptied tab that goes into no closed list; the marks and the origin a move clears or sets.
  - **Windows:** the pane drag across windows reads the pointer as the tab drag does, and the source tab stays shown.
  - **Peers:** the new request, and a viewer moving a pane a listing places in another tab.
- **Verified in the code at 7592938:**
  - the drag and its rules are per tab, and the drop refuses a pane not in the tab;
  - the grip shows only in a tab of several panes;
  - the tab drag reads the pointer in screen space and makes windows at the drop;
  - a pane's process, folder and environment name no tab;
  - the history, board and notice rules find the tab when they run;
  - a tab never holds panes of two machines;
  - `arrange` takes only the same panes;
  - a headless record names its tab;
  - `pane_open` gives the tab's origin in a controlled tab;
  - ⌘⌥⇧N is not a Varnick default.
- **Inferred, not tried:**
  - the grip's gesture keeps reporting over another window;
  - a Chromium page survives the move into another window;
  - a paired Mac viewing would show a stale or doubled pane without the fix;
  - the origin label can be set with zmx's `set`.

## Built differently from this text

Where the build of slice 1 on branch `move-pane` went past or away from what is written above, and why:

- **An arrival check.** A second after a move, a pane that should be drawn in a window that is up and has no window of its own says so on the pane and in the log, so a Chromium page that didn't survive the move into another window shows as a refusal, not a blank pane.
- **A zmx label note.** When `zmx set` won't write the new origin, the pane says so for 20 seconds and the log does, since a tab made for another machine then wouldn't end whole when that machine closes it.
- **A refusal for a layout that can't take the pane.** The target's tree is built before anything is touched; when it can't be, nothing moves and the pane says so.
- **No "new tab" row in the window of a one-pane tab.** The pane is already a tab of its own there; the row would move nothing.
- **Closing, run and voice tabs are left out of the list,** not listed as refused: a tab being closed, a run nobody opened and the voice session's are not tabs the user moves a pane into.
- **A tab of its own keeps the pane's origin.** The spec says a moved pane takes the target tab's origin; a tab of its own has no pane to take one from, and the tab that moves whole (a one-pane tab) keeps its own, so the pane in a tab of its own does the same.
- **A one-pane tab's lock refuses the move too.** The spec leaves a locked tab's own pane unsaid; Move tab, which the refusal points to, moves the whole tab.
- **A paired Mac follows a pane only when the host lists it running in another tab,** and never for a tab still waiting for its host id: a session resumed there is listed idle first, and the tab made for it has no listing yet.
- **The emptied tab's history goes after the target's own,** not merged newest first: the moved conversation first, then the target's, then the source's, up to the cap of 50. What the cap drops is in no tab's history, since the source tab is dropped, and search's `session_tabs` keeps naming that tab.

## As built, slice 2

The drag, on branch `pane-drag`: a pane dragged by its grip past its tab's panes goes into a tab of the Space, as a tab of its own or into a window of its own, through the same move as the picker. What was built against the spec, and where it went past or away from it.

**Built as written**
- The grip is on every pane, a tab's only pane included.
- Within the source tab the drag is what it was. Past the tab's panes the pointer is read on the screen each move, against the Space's visible windows front to back: a tab in a strip, else a strip's gaps, else a window's panes area, else nothing. The part of a window that is neither (its header, its file tree) takes nothing, the source window's included.
- Over another window's panes the zones are that tab's own: its bands, the sides and the centre of the pane under the pointer, drawn by its overlay and previewing where the dragged pane would sit. An edge splits that pane at half each, a band runs the pane along that side of the tab, and the centre swaps the two panes across the tabs: each takes the other's tab and place, and neither tab closes.
- Over a tab in a strip (any strip's, the source's own included) the tab is outlined and the pane joins it beside its focused pane. Between or after a strip's tabs an accent bar shows and the pane becomes a tab of its own there. Over no window a window of its own opens where the pane was let go.
- A ghost follows the pointer and says what a drop does, or why a target refuses. Esc cancels, and so does a drop on the dragged pane, on a part of a window that takes nothing or where no zone is highlighted.
- The drop is `movePane` a turn after the gesture ends, so the checks, the marks, the origin, the history and the emptied tab are the picker's. Across machines it refuses as slice 1 does.

**Built differently from this text**
- **A new window made by a drop is sized as a tab's drop makes it,** 900 by 640 (or four fifths of the display) with the pointer over the middle of its top edge, and not filling the display. The spec says "a new window on that display"; this is the nearest existing drop, and Move pane's own "new window" row still fills a display.
- **A target that refuses draws no zones.** The ghost says why, and a drop says it on the pane. The cases are a tab of another machine, a tab another machine controls, a tab being closed, a run nobody opened and the voice session's (the picker leaves the last three out of its list; the drag, which can't hide a tab under the pointer, refuses them).
- **The ghost is two lines and a little larger,** which the tab drag's ghost shares: a refusal is a sentence.
- **The centre swap's focus.** In the tab the moved pane left, the pane that came in takes the focus when the moved one had it, without the keyboard, which goes with the moved pane.
- **No drag past the tab's panes while the launcher's overlay is up,** since the strips report the overlay's list then; the within-tab drag goes on. No drag starts under the Restart or Quit card, as under a picker.
- **Esc cancels the active drag of any tab,** not only the key window's, since the pointer may be over another window.
- **A one-pane tab dropped on a gap in its own strip reorders itself,** the one case of a drop that moves no pane. The ghost says "Reorder tabs", and at the two gaps beside the tab, where it would stay, the bar and the ghost are hidden and a drop does nothing (`PaneMove.GapDrop`).
- **The drop choice is checked by `make check-move`,** not `check-windows` as the testing section says: `PaneMove.DropSpot`, `PaneMove.GapDrop` and `PaneMove.refusal` with a target.
- **The cross-machine sentence** for this Mac's pane over a paired Mac's tab ends "Drop it on a strip to give it a tab of its own", which works from this slice. A pane of another machine's tab is refused outright until slice 3, whose sentence the spec gives.
- **A pane of another machine's tab can be dragged within its tab as before, but not out of it:** every target past the panes refuses with slice 1's sentence until slice 3.

## As built, slice 3

Paired machines, on branch `pane-peer`: a Mac in control of two tabs of a paired Mac (or of a headless host) moves a pane between them, or into a tab of its own, from the picker or the drag. What was built against the spec, and where it went past or away from it.

**Built as written**
- One new request, a listed Mac's alone (a device is refused it, in the relay and in the app), answered by a Mac host and by a headless host. The host makes the move with the same code and rules as its own user's move, and every Mac, the phone and the board see it in the host's next listing.
- The picker lists the same machine's tabs, a new tab in each window and a new window on each display for a pane of a paired Mac's tab, and the drag's zones, strip and gaps work for it. A pane never joins a tab of another machine; the ghost and the pane say "‹pane› runs on ‹Mac›: it can join only ‹Mac›'s tabs. Drop it on a strip to give it a tab of its own."
- A tab of a paired Mac's pane of its own can be put in any window here, at a gap of a strip or in a new window: the host makes the tab, and this Mac shows it in the window asked for, with the same pane. A tab holding only the pane is moved to the window by this Mac alone, with no request, since windows never go to a host.
- A tab the viewing Mac doesn't control, or a pane whose tab is closing, a run nobody opened or the voice session's, refuses with the reason on the pane, in the picker's row and in the ghost, as it does for this Mac's own tabs. The host checks again and its reason is what the pane shows.
- No protocol bump. A host on an older build answers "Unknown request"; the pane says "‹Mac› runs an older Varnick that can't move panes. Update it from its row in Settings › Peers." and both tabs are as they were. A Mac on an older build never sends the request.
- The phone and Panel access get no way to move a pane.

**Built differently from this text**
- **The request names a place, not a layout.** The spec has the asker send the target's layout; this sends the target tab and where in it (beside a pane, along a side, in place of a pane), and the host works both layouts out from its own tabs. A listing a few seconds old can't make the host lay a tab out wrongly, a swap across two tabs is expressible, and a place that names a pane the tab no longer has is refused with nothing moved.
- **Nothing changes on the viewing Mac until the host has answered,** where the spec says the move is applied to the views at once. Both tabs are held while it is away: no divider, split, close or second move (the pane says a move is on its way), and no listing is believed. When the host says yes, the viewing Mac makes the same move on its views, as the same sessions, only if both tabs and the pane are still as they were; otherwise its next listing places the pane. When it says no, or doesn't answer, nothing is applied, the reason shows on the pane, and the host's listing is asked for at once, since a request that timed out may still have been made there. This is so a refusal never has to be taken back, which is how a viewing Mac could end up closing a pane it still has.
- **A host's own user is not interrupted by a move a controlling Mac asks for.** The target tab is not brought up or given the keyboard, the target's focus is left as it was, a split picker or strip list that user has open stays, and a tab of its own lands by the landing rule: in a window of the Space on screen, shown only if that window had nothing to show, and never in front of another app. A tab that loses its last pane still closes, and its window shows its neighbour.
- **A request met twice answers as the first did.** A pane already in the tab it was to join, or already alone when it was to be a tab of its own, is a success, so a retry after a lost answer shows no refusal (a pane that was alone for another reason answers the same).
- **An answer that comes late changes nothing on screen:** if the key window or the Space is not what it was when the move was asked, the move is applied without showing the tab or bringing a window forward.
- **A paired Mac's tabs keep no conversation history here,** so the move writes none for them (the host's own move does).
- **A host that is slow** to answer is told as no answer in time, with the tabs left to its next listing, not as its Varnick being off.
- **The headless host's move is written but has not been run on Linux.** It writes both tabs' layouts and the records' tabs in one step under its state lock and relabels the pane's session; the package builds on the Mac, nothing but the installer builds it on Linux. A tab whose last open pane left has its closed panes' records handed to the tab the pane joined, as a Mac's tab hands over its history, so Recent lists no tab that ended nothing and Reopen starts no pane the user closed; a pane given a tab of its own leaves them in the tab it left. A run nobody has opened and a test's receiver refuse the move, as on a Mac.
- **An ADR amendment** (0034, dated 2026-12-09) records that a pane moves between tabs of its host through this request and that a tab is still one machine's.
- **Not covered by a check:** what the app does with the answer (the moves on its views, the lock, the window the tab lands in) has no pure part beyond the ask, the refusals and the retry rule, which `make check-move` covers.
