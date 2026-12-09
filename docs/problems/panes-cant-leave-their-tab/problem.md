---
title: A pane can't be moved to another tab
description: A pane moves only within its own tab. With tabs now in windows on several displays, the user wants to drag a pane out of one tab into a tab in another window, and wants a paired machine's tabs to give and take panes too. Today the only way to get a pane's work into another tab is to close it and open it again there.
impact: Closing a pane to reopen it elsewhere ends a terminal's shell and whatever it runs, loses a page's state, and stops a Claude turn and its background work (the conversation resumes, nothing else does). So a pane that belongs with other work stays where it was opened, and tab windows on three displays can't be rearranged pane by pane.
severity: low
evidence: The user's question of 2026-12-08, after tab windows merged, and their two decisions that day, relayed by the lead. Code read at 7592938 (main). Nothing was run.
status: open
---

## What the user said (2026-12-08)

> possible to drag a pane to another tab in a different window?

The user's decisions that day:

1. **A tab whose last pane is moved away closes.**
2. **Tabs of a paired machine take part:** "let them give or take panes". The lead had suggested leaving them out at first, because those panes run on another machine. The user overruled that.

No option is accepted.

## Done when

The user drags a pane by its grip from a tab in one window and drops it beside or below a pane of a tab in another window, or onto a strip, or onto the desktop. The pane carries on as it was: Claude mid-turn, a shell's running command, a page's state. The tab it left closes if that was its last pane, and nothing ends. The same move can be made from the keyboard. The new arrangement comes back after a restart. A paired machine's tabs give and take panes as the chosen option says.

## Today

Verified in the code at 7592938 unless marked.

**Moving a pane within its tab** (option 02 of `panes-cant-be-moved`, shipped)
- **Each tab has its own drag** (`ClaudeTab.paneDrag`). The panes report their frames in the tab's own coordinate space, and one pure rule (`PaneDropZones.read`) decides both what the overlay draws and what takes the drop: a pane's four sides, its centre (a swap) and the tab's four bands.
- **The drop refuses a pane that isn't in the tab** (`ClaudeTab.drop`, which checks `contains`). The layout rules it uses (`PeerLayout.docking`, `swapping`) take a pane already in the layout.
- **Every move goes through `LauncherModel.movePane`:** the layout lock, then the change, then a save, then `arrange` on another machine's tab.
- **The grip shows only in a tab of several panes.** A tab's only pane has none.
- **The grip must stay on screen for the whole of its drag,** or SwiftUI cancels the gesture without an end (where-it-breaks, Sessions and tabs). So nothing may hide the source tab mid-drag.
- **Esc** goes through the key monitor to the key window's tab's drag (`cancelPaneDrag`).

**Moving a tab between windows** (option 01 of `tabs-tied-to-one-window`, slice 1, ADR 0055)
- **A tab dragged out of its strip reads the pointer in screen space** (`NSEvent.mouseLocation`), since the gesture goes on outside the window. It reads the pointer against each strip's screen rectangle, which a view behind the strip reports (`StripFrameProbe`).
  - Over another strip, the tab moves there.
  - Over no strip and outside its own window, it gets a new window at the drop point.
  - The pure choice is `TabDrop.at`, checked by `make check-windows`.
- **A ghost** (`TabDragGhost`, a window of its own that takes no events) follows the pointer and says what a drop would do. Esc cancels (`cancelTabDrag`).
- **The move picker (⌘⌥N)** lists a new window on each display, each other window and the panel. Its state (`pendingMove`) holds back keys, the dividers, pane drags, tab drags, Panel access and the window-focus keys while it is up.
- **`move(_:to:)` moves the panes' views with the tab, and nothing restarts.** The surface the tab left shows its neighbour, or stays empty (a window) or shows its search (the panel).
- **The window a tab is in is this Mac's alone** (`ClaudeTab.windowID`). It never goes to a host, so another machine's tab can be put in any window here.

**Does a pane survive a move to another tab?**

The state survives (verified).
- **The pane is its session object.** Its id is the record's, and its zmx session's name and its pane folder (`VARNICK_PANE_ID`, `VARNICK_SESSION_FILE`) come from that id. No environment variable or label names its tab.
- **What the model wires to a session finds its tab when it runs**, by asking which tab contains the pane (`makeSession`'s closures).
- **Other pieces don't depend on the tab either:**
  - a notice belongs to the pane, and the notifier looks the tab up;
  - an app's message finds the pane it was split from in any tab;
  - a Scratch area belongs to the Claude pane.
- **The view is keyed by `session.id`** (`PaneView`). The newest container claims the content (terminal, Chromium page, file viewer), and a tab moved between windows already relies on this.

What a move changes (verified):
- **Tab history:** at every save, `noteHistories` puts each Claude pane's conversation in its tab's history and claims it from every other tab's (`claim`). A moved Claude pane's conversation follows it. The conversations a `/clear` left in that pane stay in the tab they were left in.
- **Search's tab of a conversation** (`session_tabs`) is written from the saved tabs at each sync, and at once when a tab is named or closes (`HistorySync.keepTabs`).
- **The board** groups by tab id and looks the panes up each time. Nothing to change.
- **The projects row** (removed with the projects column on 2026-12-08: nothing to change) followed a tab's anchor pane (`TabProjects`). The anchor pane leaving, or a Claude pane joining a tab with none, changes the row, as a close or an add does today.
- **Opened-by marks** (`SessionRecord.openedBy`):
  - a mark naming a pane of the same tab is `pane_open`'s;
  - a mark naming a pane outside the tab reads as `tab_open`'s, which lets that session end the tab (`tab_done`).
  - A pane leaving a tab can turn the first kind into the second.
- **Origin:** in a tab another machine controls, `pane_open` gives its new pane the tab's origin, "so the controller's End still ends a tab made for it". A pane moved in from a tab of another origin would break that.

**A tab's last pane**
- **The one path that removes a tab** whose last pane went is the exit handler (`sessionExited`). It also puts the tab in Recent, and in an ended card or Completed. A move ends nothing, so none of those fits.
- **`ClaudeTab.remove` returns false for the last pane,** and a tab with no pane must not stay (where-it-breaks, Sessions and tabs).
- **The tab's history is lost if the tab just goes.** A Recent entry wouldn't keep it either: Recent drops a tab whose Claude conversations are all open (`rebuildRecent`).

**Tabs of other machines** (ADR 0034)
- **A tab never holds panes of two machines.**
  - `ClaudeTab.host` is its first pane's host.
  - A saved tab with panes on two machines is split into one tab per machine when the file is read (`SavedTab.splitByMachine`, through `State.openTabs`).
  - A split of another machine's tab starts the new pane on that machine (`splitOnHost`).
  - `pane_open` in a tab of this Mac that another machine controls starts the pane here, on the tab's host. It labels the pane for the machine in control and gives it the tab's origin. So "a pane for that machine" means labelled for it, not running on it.
- **ADR 0034 put "a tab spanning machines, or a pane moving between machines" out of scope.** CONTEXT.md: "A session's host never changes."
- **`arrange` takes only the same panes, re-placed or resized** (`PeerLayout.accepts`), on a Mac host (`hostArrange`) and a headless one. The host checks that every running pane of the tab is labelled for the asker (`refusalUnlessControlled`). No request moves a pane from one tab to another.
- **The headless host's records name their tab** (`HeadlessSession.tabID`), and each tab's layout is in its tab file.
- **A Mac viewing another machine's tab follows its listing** (`applyHostTab`).
  - A page, file, app or Transcript pane missing from the listing closes there.
  - A Claude or terminal pane missing from the listing stays until its own session ends.
  - **Inferred from the code, not run:** a pane moved between two tabs on its host would leave a stale card in the old tab on a Mac viewing it. If that Mac also shows the new tab, the pane would be there twice, two session objects with one id.
  - This matters for the first slice too: a move between two of this Mac's own tabs changes what a paired Mac viewing them sees.
- **A new request doesn't bump the protocol** (ADR 0007's amendment of 2026-11-07). A build that doesn't know it answers "Unknown request", which the asker reads as "upgrade that host".
- **A session's transcript stays on the machine it ran on.** Resuming is worked out from the folder path (where-it-breaks, Sessions and tabs). Nothing in Varnick copies a conversation to another machine. Listening's transcripts are copied, but they are a different thing.

## Facts the options rely on

**Unverified**
- **Whether the grip's drag gesture keeps reporting over another window.** The tab strip's drag is the same kind of gesture and does (shipped). Inferred: the grip's does too.
- **A Chromium page moved into a tab in another window.** This is the path a tab moved between windows takes, which ADR 0055 lists as unproven by running.
- **The stale card on a viewing Mac,** above.
- **Claude Code's `--fork-session`**, which with `--resume` gives the resumed conversation a new id. Read in Claude Code's CLI reference, not tried here.
- **Whether a transcript copied from another machine resumes in a different folder** (option 02's spike).

## Left to decide

These are the user's to answer. Each option says what it does with them.

1. **What "give or take panes" means across machines.** A pane's process can't move to another machine.
   - **Option 01:** a pane joins only tabs of the machine it runs on. A paired machine's tabs give and take panes among themselves, and any pane can become a tab of its own in any window here. A cross-machine drop is refused, with the reason.
   - **Option 02:** across machines, the pane is carried. Its conversation continues on the other machine under a new id; a terminal or an outside page opens fresh there. What was running ends.
   - **Option 03:** across machines, the pane keeps running where it is, and the tab here holds a part of another machine's.
   - **Recommended:** option 01 now, then option 02 after its spike if cross-machine moves are still wanted.
2. **The emptied tab's history.** Recommended: it joins the target tab's history, by the history rules (newest first, 50). Nothing else keeps it, since nothing ended.
3. **Where a keyboard move, or a drop on a tab in a strip, puts the pane.** Recommended:
   - ↩ beside the target tab's focused pane, half each, as `pane_open` places a pane;
   - ⇧↩ below it.
4. **The grip on every pane, a one-pane tab's included,** so a tab's only pane can be dragged out (decision 1). Recommended: yes.
5. **The centre zone of a pane in another tab.** Recommended: a swap, both panes changing tab, so the zones read the same everywhere.
6. **The key for Move pane.** Recommended: ⌘⌥⇧N, beside Move tab's ⌘⌥N. Free among Varnick's defaults (verified). Unverified whether macOS or a page takes it.

## Overlap with other problems

- **`panes-cant-be-moved`** (closed; options 01 and 02 shipped): the grip, the zones, the swap and `movePane`. It put moving to another tab out of scope, since a tab could be another machine's.
- **`tabs-tied-to-one-window`** (open; option 01's slice 1 shipped as ADR 0055, slice 2 a direction).
  - The tab drag-out and the move picker are what the pane's drag and picker copy.
  - Slice 2's several Spaces, each with its own tabs and maybe no main window, must not be blocked. Each option says how it keeps out of the way.
- **`sessions-tied-to-one-mac`** (closed; option 01 shipped): sessions run on their host. "A session's host never changes" is why option 02 carries a conversation under a new id.
- **`work-is-tracked-by-session-not-tab`** (ADR 0034): a tab is one host's, kept whole. Option 03 reverses that on the viewing Mac.
