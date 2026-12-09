---
problem: panes-cant-leave-their-tab
title: Option 01, and a tab here may hold another machine's panes, which keep running there
summary: Everything option 01 does. In addition, a pane dropped into a tab of another machine keeps running where it is. Its host moves it into a tab of its own, and the tab it was dropped into shows that tab as one of its parts, on this Mac only. Every host still keeps and lists its own tabs whole, so other Macs and the phone see the parts as separate tabs. The most seamless move across machines, and the most costly. It reverses ADR 0034's "a tab is one machine's" on the viewing Mac, so control, Done, Take over, the board, saving and every reader of a tab's host need a rule for a tab of several parts.
status: proposed
---

## Solution

**Option 01 first, whole.** This option changes what a cross-machine target does.

**A tab here can hold parts of several machines.** A part is a whole tab of one machine, its panes placed in this tab's tree. Every part is one machine's, kept by that machine as today.

**A cross-machine drop keeps the pane where it runs:**
1. Its host moves it into a new tab of its own, option 01's move to a new tab.
2. This Mac puts that tab into the target as a part, the pane placed where it was dropped.

It works both ways:
- **This Mac's pane dropped into a paired Mac's tab:** the pane gets a tab of its own here, and the paired Mac's tab, as shown here, holds it as a part.
- **A paired Mac's pane dropped into a tab here:** the pane gets a tab of its own on its host, and the tab here holds it as a part.

**What the user sees.** One tab here with every pane live, each pane's card or terminal as today.
- Other Macs and the phone see each part as its own tab.
- The host shows the lent pane as a tab of its own, with a card saying this Mac controls it.

**Rules a tab of parts needs:**
- **Control** is each part's. A card's Take over takes its part.
- **Done** closes every part, each on its host (ADR 0045's `done`).
- **The board** shows one card here, with each part's sessions. Other machines show one card per part.
- **A divider between parts** changes only this Mac's tree. A change inside one part is that part's `arrange`.
- **Saving** keeps the tab with its parts' ids and hosts. The rule that splits a saved tab by machine gives way for a tab of parts.
- **Taking a pane back out** to a tab of its own just ends the part.

## Trade-offs

- **Seamless:** the pane keeps running, mid-turn, with its background work.
- **Only this Mac sees the combination.** On the phone or another Mac the work is in two tabs, so "a tab is the user's unit of work" holds here and not there.
- **Large and cross-cutting.** Every reader of a tab's single host has to say what it means for a tab of parts: the lock, saving, the board, search's tab, Done, Take over, Resources, Panel access and the following of listings. Each part's host is still asked separately every 5 s.
- **Two layouts again,** this Mac's tree and each part's own. ADR 0034 rejected each viewer keeping its own layout of a host's tab for the ping-pong it brings. Here it is kept to one-pane parts by default, but a part that gains panes on its host brings it back.
- **The several-Spaces direction may be the better seam.** A Space's window could show two machines' tabs side by side, which composes at the window rather than inside a tab, with nothing of ADR 0034 changed. That is slice 2's design to decide, not this problem's.

## User Stories

1. As the user, I want to drop a paired Mac's Claude pane into a tab here and have it keep working.
2. As the user, I want one tab here to show this Mac's terminal beside the always-on host's session.
3. As the user, I want Done on that tab to close every part on its own machine.
4. As the user, I want a pane taken out again to be a tab of its own, still running.

## Implementation Decisions

- **Order:** option 01's three slices first, then this.
- **An ADR first.** It amends ADR 0034: a tab on a viewing Mac may hold parts of several machines, each part a host's whole tab, with the rules above. It also decides whether a part may have more than one pane.
- **A part is a host's tab.** No host learns of the combination. A host-side field that says "shown inside a tab of ‹Mac›" is optional, for the host's own strip.
- **Saved state:** a tab of parts is saved as this Mac's tab, with each part as another machine's tab naming the tab it is shown in. This is an optional field, so an older build restores each part as a tab of its own and loses only the combination.
- **Every reader of a tab's host** is sorted, as tab windows sorted "the tab on screen" into three meanings (ADR 0055).
- **No protocol bump.** The host side is option 01's new request.
- **Several Spaces:** this composes inside a tab. If slice 2 composes machines at the window instead, this option should be dropped in its favour.

## Testing Decisions

- **Option 01's checks and hand tests.**
- **By hand, once built:**
  - a paired Mac's working Claude pane dropped into a tab here keeps working;
  - the phone shows it as its own tab;
  - Done on the tab closes it on its host;
  - Take over on its card takes only it;
  - a restart brings the combination back;
  - an older build shows the parts apart.

## Out of Scope

- A part of more than one pane, unless the ADR allows it.
- Any other machine or the phone seeing the combination.

## Further Notes

- **The user's decisions of 2026-12-08:** as option 01's.
- **Verified in the code at 7592938:**
  - a saved tab with panes on two machines is split by machine when read;
  - a tab's host is its first pane's;
  - `arrange` refuses a layout that adds or removes a pane.
- **Not costed line by line:** the readers of a tab's single host were not counted.
