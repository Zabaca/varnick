---
title: Every tab shares one window, and the screens can't be set up per piece of work
description: Varnick is one floating panel, so every tab, split, page and app the user has open in it shares one window on one display. The user has three displays and wants Varnick on all of them, as several windows, each with its own tabs and panes. They also want named sets of windows (they called them desktops) to switch between by the work at hand, the way tabs and panes are switched today. Nothing in Varnick reads, lists or switches macOS Spaces. Other apps' windows are reached only by a session with Screen access, one window per call.
impact: Two of the user's three displays hold no Varnick work. Seeing two sessions at once means splitting the one panel, and a page or app pane beside a session takes its room. Moving to another piece of work means finding its tabs in one strip and arranging other apps' windows by hand, every time. Nothing brings an arrangement back after a switch, a restart or an unplugged display.
severity: mid
evidence: The user's words of 2026-12-03, relayed by the lead (below). Code read at 997799f. The macOS 26.5 SDK's AppKit, CoreGraphics, Accessibility and ColorSync headers, Apple's page on notarizing, AeroSpace's README and guide, and yabai's wiki and changelog, all read on 2026-12-03. Nothing was built or run.
status: open
---

## What the user said (2026-12-03)

First:

> what is our ability to manage osx windows, screens, desktops?

Then:

> not what is built, but through our app/swift and what osx allows, are we able to build a window/desktop manager? currently it's bound to a single window, and I have 3 monitors, it would be awesome if i can utilize all, and just like tab/panes, i can setup something like desktop/windows/tab/panes - and based on what i want to work on, i can switfch to desktops for the task at hand

The lead laid out two stages: first Varnick's own windows across the displays, grouped into named sets, and then other apps' windows joining a set. The user said to go ahead with the planner and options. They have accepted no option and decided nothing yet.

## Working names

The glossary already avoids **Window** (it means the panel, or another app's window, which Screen access reaches) and **Workspace** (it means a tab). "Desktop" is what Mission Control calls a macOS Space ("Desktop 1", "Desktop 2"), and it is also Finder's desktop. So the options used two working names, "tab window" and "desk". The user settled them on 2026-12-08, with one level and no "desk": the set is a **Space**, and what the options wrote as desk now reads Space (Left to decide, 1). The file names still say desks.

- **Tab window**: a window of Varnick's other than the panel, which holds tabs.
- **Space**: a set of Varnick windows with their tabs that are shown together, which the user will switch between by task. Exactly one exists today (the panel and every tab window, floating, shown and hidden together); several, switched as a whole, are what this problem asks for (slice 2 of option 01, not built). This is what the user first called a desktop. It is not a macOS Space.

## Done when

With three displays, the user keeps Varnick tabs open on all three at once, each display's window with its own strip. One key switches the whole arrangement to another named Space and back, and every session keeps running through the switch. After a restart, every window is back on its display with its tabs, and so is a window whose display was unplugged and plugged back. If the user takes the second stage, the other apps' windows of each Space come and go with it too.

## Today

Verified in the code at 997799f unless marked.

**Varnick's one window**
- **One panel, made once at launch.** It is borderless and floats above other apps. It joins every macOS Space and shows over full-screen apps. It hides when it loses the keyboard, unless it is pinned, and a pinned panel drops to the normal level so other apps can cover it.
- **Two global keys act on it:** show or hide (⌃Space) and pin (⌃⇧Space).
- **Varnick is an accessory app:** no Dock icon and no menu bar. Apple's definition of that mode says it is activated in code or by a click on one of its windows. That ⌘Tab doesn't list it is inferred.
- **The panel shows one view at a time:** the search, one tab, the board, the outline or Resources, with Settings over any of them.
- **Where it sits:** two UserDefaults keys hold the search's top-left corner and the tab view's frame. A saved frame on no display falls back to the main display, at the default place.
- **What is saved:** `sessions.json` holds the open tabs and their order, but not which tab was on screen, so after a restart the panel opens on the search.

**How deep the one window runs** (counted in the source)
- **The model holds one tab on screen** (`activeTab`: 56 lines in 13 files, 37 of them in the model). It also holds one set of flags for what covers that tab (Settings, the board, the outline, Resources), one tab strip, one project choice and one pin. "The panel shows a tab" (`showsTerminal`) is read on 31 lines in 11 files. Every tab shortcut acts on that one tab.
- **Three event monitors** (keys, a click in a pane, a split's divider) take only the panel's events.
- **Nine places find "the" panel** as the first panel among the app's windows. Fifteen more ask whether it is visible or key: the board's and Resources' tickers, the strip's marks, notices, `pane_open`, `tab_done`, `find_open` and the follower of another machine's tab.
- **A notice is not raised for the pane the user is looking at,** which means the panel is key and that pane is focused in the tab on screen. Presence reports the same panes as on screen.
- **Another machine's tab is asked about every 5 seconds only while it is the panel's tab on screen.**
- **`tab_open` adds its tab to the one strip without showing it.** `pane_open` starts its pane a second late when its tab is on screen in a visible panel.
- **Panel access's `panel` and `show`** describe and act on the one panel.
- **Together,** about 100 lines in 20 files read the tab on screen or whether the panel is visible or key, or take only the panel's events.
- **A pane's view lives in one container at a time,** and the newest claimant takes it, so a tab can show in one place at a time.
- **Every way of showing a tab ends in one function, `activate`** (where-it-breaks.md, Focus and keys). It is the one seam a second window would route through.

**Other apps' windows**
- **Screen access's `window` tool moves or resizes one window per call,** through Accessibility. It reaches the app's focused window, else its main one. It refuses a window in full screen or minimized, and a frame whose title bar would be on no display.
- **The other screen tools:** `click` finds the app whose window is in front at a point from the window list (which needs no permission), raises a window and brings its app forward.
- **Nothing lists an app's windows,** minimizes a window, hides an app or remembers a window.
- **All of this runs for a Claude session the user gave Screen access.** Nothing acts on windows at the user's own key.

**macOS Spaces:** the panel and the Arrow join every macOS Space. Nothing reads, lists or switches macOS Spaces.

## Facts the options rely on

### Confirmed in the macOS 26.5 SDK's headers

- **What Accessibility offers:**
  - an app's list of its windows (`AXWindows`);
  - whether a window is minimized (`AXMinimized`, marked writable);
  - whether an app is hidden (`AXHidden`);
  - the raise action (`AXRaise`);
  - a window's document (`AXDocument`) and a developer's identifier (`AXIdentifier`).

  Position and size are what `window` already sets.
- **`NSRunningApplication`'s `hide` and `unhide`** "attempt" it, and answer yes when the request was sent.
- **A window's number (`CGWindowID`) is unique "within the user session".** A window an app opens again is a new window with a new number. The Accessibility headers have no public way to get a window's number from its Accessibility element.
- **What the public headers say about macOS Spaces:**
  - a notification that the active macOS Space changed (not which one);
  - whether a window is on the active macOS Space;
  - whether displays have separate macOS Spaces;
  - the collection behaviours: join all macOS Spaces, move to the active macOS Space, and the rest.

  No public call reads which macOS Space is active, lists macOS Spaces, switches macOS Space or moves a window to one. AppKit, CoreGraphics and the Accessibility headers were searched.
- **A display has a UUID** (`CGDisplayCreateUUIDFromDisplayID`).
- **The accessory mode:** no Dock icon and no menu bar; activated in code or by a click on a window.

### Notarization, from Apple's documentation and Varnick's code

- **"Notarization of macOS software is not App Review."** The notary service scans for malicious content and checks code signing. So the use of private calls is not what notarization reviews.
- **Varnick's published builds already make private calls,** each looked up at run time and failing soft: Security's original path of a translocated app (moving itself to Applications), and, for Resources, macOS's responsible process and WebKit's page process. They are in the code of the latest release tag, and a published build is notarized (CONTEXT.md, Published build). Whether private window-server calls would pass too is unverified, though nothing Apple says notarization checks would look at them.

### From other window managers' own documents (not tried here)

- **AeroSpace's guide:**
  - Apple provides no public API for macOS Spaces.
  - AeroSpace emulates workspaces inside one macOS Space, by moving the windows of the workspaces not shown to a bottom corner of the display.
  - macOS won't place a window wholly off screen, so a sliver about a point wide stays visible. Each display needs a free bottom corner, or the sliver shows on its neighbour.
  - Mission Control shows such windows small.
  - None of it needs System Integrity Protection (SIP) changed.
- **yabai's wiki and changelog:**
  - Moving, making and destroying macOS Spaces need SIP partly turned off, to inject a scripting addition into the Dock, "which owns the sole connection to the macOS window server".
  - Moving a window to another macOS Space needs SIP disabled on macOS 15 (changelog, August 2024). Before that, macOS 14.5 had broken it and yabai restored it (changelog, May 2024).

### Unverified

- **Behaviour on macOS 26, untried:** that `hide` on another app, setting `AXMinimized` and parking a window off screen behave as described.
- **Windows on other macOS Spaces:** whether `AXWindows` lists them. Believed not, since window managers use private calls for that.
- **Moving a tab between windows:** that a pane's terminal (SwiftTerm) and a Chromium page (zebkit) keep working when their view moves from one window to another. A tab switch already moves them between containers in one window, and Chromium's survival of that is itself unverified (where-it-breaks.md, Sessions and tabs).
- **Display identity:** that a display's UUID stays the same through an unplug and replug, and differs between two identical monitors.
- **Where a Varnick window lands when shown again:** believed to be the active macOS Space.
- **⌘Tab:** that it doesn't list an accessory app.
- **Stage Manager:** how it treats any of this.

## Left to decide

These are the user's to answer. Each option says what it does with them, and its recommendation.

1. **What are the two nouns?**
   - For the windows: "tab window", "frame" (Emacs's word, but it is everywhere in code as a rectangle) or plain "window" (taking it back from the glossary's Avoid).
   - For the sets: "desk", "setup", "scene", or "desktop" (the user's word, but Mission Control uses it for macOS Spaces).
   - Recommended: tab window and desk. Settled 2026-12-08: tab window and Space, one level, "desk" retired.
2. **How far?**
   - Varnick's own windows only: option 01, or option 02.
   - Other apps' windows too: option 03, 04 or 05.
   - In what order?

   Recommended: option 01's first slice, then its second, and other apps once Spaces have been lived with.
3. **The panel's place.**
   - It stays the one launcher beside the windows (option 01).
   - Or every window becomes a whole panel with its own search (option 02).

   Recommended: option 01.
4. **How a Space hides other apps' windows:**
   - hide the apps not on it (option 03);
   - park their windows off screen (option 04);
   - or use macOS Spaces (option 05).

   Recommended: option 03 first.
5. **A tab on another Space, shown from search, the board or a notice:** switch to its Space, or bring the tab to the Space on screen? Recommended: switch.
6. **What counts as "on screen" for notices:** the key window's focused pane (today's rule), or every pane in a visible window? Recommended: keep today's rule.
7. **Where `tab_open` puts its tab:** in the caller's window, or in the panel? Recommended: the caller's window.
8. **Keys** (all rebindable), proposed:
   - ⌘⇧N to move the tab on screen to a window;
   - ⌃⌥W to bring Varnick's windows forward;
   - ⌃⌥1 to ⌃⌥9 for the Spaces.
9. **Does the panel belong to a Space?** For instance, each Space could remember its own panel tab. Recommended when this was written: no; the panel and its tabs show over every Space. Open since 2026-12-08: today's one Space includes the panel, and the user's direction for slice 2 is that each Space has its own tabs and no main window (option 01).

## Overlap with other problems

- **`tabs-past-the-strip-are-hidden`** (options 01 and 02 shipped). Each window's strip would fit its tabs by that rule. The projects column and its choice stay the panel's in option 01.
- **`sessions-cant-see-or-act-on-the-screen`** (option 06 shipped: `window`). Its Out of Scope left out windows other than an app's focused or main one, and raising, minimizing and moving a window to another macOS Space. Options 03 and 04 add that reach, at the user's key, not a session's.
- **`panes-share-launchys-permissions`** (open). Options 03 and 04 use Varnick's Accessibility grant for the user's own keys. Every pane's process already inherits that grant.
