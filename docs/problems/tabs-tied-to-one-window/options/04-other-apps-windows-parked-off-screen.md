---
problem: tabs-tied-to-one-window
title: Other apps' windows that aren't on the desk are parked off screen, one window at a time
summary: The way AeroSpace emulates workspaces inside one Space. A desk holds other apps' windows as in option 03, but a switch hides them per window, by moving each window that isn't on the new desk to a bottom corner of its display and bringing each one that is back to its place. Chrome or a terminal with windows on two desks is split properly, every call is public, and nothing animates. The costs are what AeroSpace documents. A sliver of each parked window stays at the corner, and each display needs a free bottom corner. Mission Control shows parked windows small. ⌘Tab to a parked window shows nothing unless Varnick follows it to its desk. And while Varnick isn't running (a crash, a force quit, or the seconds of a restart) parked windows stay off screen until it starts again or the user drags them back. Recommended only if option 03's per-app hiding turns out to bite, and then for the apps that span desks.
status: proposed
---

Working names as in option 01: **desk** and **tab window**. Builds on option 01's slice 2, and shares option 03's way of adding windows to a desk and finding them again.

## Solution

**What a desk holds, and how windows are added,** as option 03.

**Switching to a desk:**
1. Varnick's windows switch as in option 01. They are ordered out, never parked.
2. Every window on the old desk and not on the new one is parked. Its place is saved first, then it moves to a bottom corner of its display, as far off screen as macOS allows.
3. Every window on the new desk goes back to its place and is raised, in the desk's order.
4. Windows on no desk are left alone.
5. The keyboard goes back as in option 03.

**Following the focus.** When another app comes forward with a parked window focused (⌘Tab, a click in the Dock, a link that opens in a parked browser window), Varnick switches to that window's desk. Without that, the user would ⌘Tab to a window they can't see.

**Never stranded for good.**
- The list of parked windows and their places is saved before any is moved.
- Quit (the Quit card) puts every parked window back before Varnick ends.
- At launch, Varnick puts back whatever the saved list says is still parked, then shows the current desk. This covers a crash, a force quit and a restart: Varnick's signal handler for a restart runs nothing but closing saved audio and exiting.

**The rest of Varnick** is as option 01.

## Trade-offs

- **Per window.** A browser's work window and its personal window can be on different desks, which option 03 can't do.
- **Public calls, no animation.** It is the same size and position setting `window` already does, which is quick.
- **A sliver stays.** macOS won't place a window wholly off screen, so a point-wide edge of each parked window shows at the corner (AeroSpace's guide). Each display needs a free bottom corner in the display arrangement, or the edge shows on the neighbouring display.
- **Mission Control** shows parked windows small, per AeroSpace's guide.
- **Stranded while Varnick isn't running.** After a crash or a force quit, and for the seconds of a restart, parked windows stay at the corner until Varnick starts or the user drags the sliver back.
- **Apps that remember their windows' places** may save the parked place, and open there next time, off screen.
- **Following the focus is new and must be right,** or a window comes forward invisibly. It needs an observer of the app in front and its focused window, which Varnick doesn't have today.
- **Screen access sees parked windows.** A session's `look` at an app whose focused window is parked reads that window though none of it is on screen, and the session's `window` could move it back out over the desk.
- **Why not minimize:** minimizing per window is public too, but each one animates into the Dock and back, fills the Dock, and is slow for a desk of many windows (inferred, not tried).
- **The most to build** of the other-apps options.

## User Stories

1. As the user, I want a browser window of one piece of work hidden while another window of the same browser stays on screen.
2. As the user, I want ⌘Tab to a window on another desk to take me to that desk.
3. As the user, I want every window back on screen when Varnick quits, and after it crashes and starts again.

## Implementation Decisions

- **The corner** is the display's bottom right, or bottom left when the right has a neighbouring display. A display with neither free gets a warning in Settings › Desks.
- **Parked places are saved** in option 03's file of its own, before each move.
- **Following the focus:** an Accessibility observer of the focused window and AppKit's notification of the app in front. When a parked window takes focus, Varnick switches to its desk.
- **The switch's plan** is a pure function, as in option 03, with parking and the put-back at launch in it.

## Testing Decisions

- **`make check-desks`,** as in option 03, plus the put-back at launch from a saved list.
- **The user runs every hand check;** a builder never moves the user's windows.
- **By hand, after the user restarts Varnick:**
  - two Chrome windows on two desks, switched;
  - ⌘Tab to the parked one switches desk;
  - a force quit with windows parked, then a launch, puts them back;
  - a display arrangement with no free corner shows the warning.

## Out of Scope

As option 03, and Spaces (option 05).

## Further Notes

- **From AeroSpace's guide (not tried here):** the corner, the sliver, the free corner each display needs, Mission Control's small windows, and AeroSpace putting windows back when it quits or is about to crash.
- **Verified in the code at 997799f:** the restart's signal handler does nothing but close saved audio and exit, and Varnick has no observer of the app in front or of another app's focused window.
- **Unverified:**
  - how close to wholly off screen macOS 26 lets a window go;
  - whether apps that save their window frames save a parked one;
  - how Stage Manager treats parked windows.
- **When to choose it:** on top of option 03, for the apps the user does split across desks, once that is seen to matter. Alone, it is the most work and the only option that can leave windows out of reach.
- **Effort, a rough guess (agent time, not measured):** about 12 to 16 hours after option 01's slice 2, or about 6 to 8 more on top of option 03.
