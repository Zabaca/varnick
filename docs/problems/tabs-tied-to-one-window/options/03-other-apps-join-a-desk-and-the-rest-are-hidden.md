---
problem: tabs-tied-to-one-window
title: Other apps' windows join a desk; switching places them and hides the apps that are on other desks
summary: Recommended as the second stage, after option 01's desks. A desk also holds other apps' windows, each remembered by its app, title, display and frame. The user adds the window in front with a key, or keeps every window on the displays as the desk with one menu item. Switching desk unhides the apps the new desk holds, puts their windows back where the desk keeps them and raises them, and hides the apps whose windows are only on other desks. Apps on no desk are left alone. Every call is public, and nothing is left off screen if Varnick quits or crashes, since a hidden app comes back from the Dock or ⌘Tab. The cost is that hiding goes by app. An app with windows on two desks, such as Chrome or a terminal, shows its windows on both. Option 04 is per window.
status: proposed
---

Working names as in option 01: **desk** and **tab window**. Builds on option 01's slice 2.

## Solution

**What a desk holds.** Option 01's tab windows, plus any number of other apps' windows. Each is remembered by:
- its app;
- its title;
- its display and its frame on that display;
- while it exists, the window itself (its Accessibility element), so a renamed window is still found within a run.

**Adding and removing.**
- **Add window to desk** (a key, proposed ⌃⌥=) adds the window in front, at its place now. Pressed on a window already on the desk, it updates the place.
- **Keep the screens as this desk** (the menu bar menu) adds every window of an ordinary app on the displays now, at its place, and drops the desk's other app windows. Varnick's own windows are the desk's anyway.
- **Settings › Desks** lists each desk's app windows (app, title, display) with a remove button, and marks one that couldn't be found at the last switch.

**Switching to a desk:**
1. Varnick's windows switch as in option 01.
2. Every app with a window on the new desk is unhidden. Each of those windows is placed (size, then position, then size again, the `window` tool's order), then raised, in the desk's order.
3. Every app whose windows are all on other desks is hidden.
4. An app on no desk is left as it is.
5. An app with windows on both desks stays shown. Its windows on the new desk are placed and raised, and its others stay where they are.
6. The keyboard goes back to the window that had it when the user left the desk: one of Varnick's, or another app's.

**What it leaves alone:**
- windows in full screen, and minimized ones;
- windows on other Spaces;
- apps that aren't running, which are not launched;
- windows it can't find, which are skipped and marked in Settings › Desks.

**Finding a window again** after Varnick or its app restarted: by app and title, then by its place among that app's windows. A title that changed (a browser's tab title) falls back to that place.

**Without Accessibility** (the grant Screen access uses), a desk holds Varnick's windows only. Settings › Desks says so and links to the grant.

**The rest of Varnick** is as option 01: the show/hide shortcut and pin, notices, `pane_open` and `tab_open`, other machines' tabs, the phone and restart.

## Trade-offs

- **Public calls only, and nothing stranded.** Hiding an app, placing and raising a window are calls Varnick already makes or that the SDK offers (the problem's Facts). If Varnick quits, crashes or is restarted mid-switch, every app is still in the Dock and ⌘Tab, and a click brings it back.
- **Hiding goes by app.** Chrome, a terminal or an editor with windows on two desks can't be hidden on one; its windows show on both, only placed and raised for the desk on screen. Option 04 hides per window and could be added for those apps.
- **⌘Tab to a hidden app unhides it over the desk on screen.** Varnick doesn't switch to that app's desk: the user went to the app by hand.
- **Window titles are private** (an email's subject, a document's name). They are kept in a file of this Mac's own, never logged, and never sent to a paired Mac, the phone or a session.
- **A new use of the Accessibility grant:** Varnick acting on other apps at the user's own key, not a session's. The privacy doc says so. Every pane's process already inherits the grant (`panes-share-launchys-permissions`).
- **Apps decide.** An app may refuse a size or a place, or not hide (some accessory and menu bar apps). The window is read back, and a refusal is skipped, never retried in a loop.
- **A switch takes time:** a call per window, each with a timeout. A desk of many windows may take a noticeable moment (not measured).

## User Stories

1. As the user, I want my editor and browser windows to come back where they were when I switch to a piece of work's desk.
2. As the user, I want the apps of the other pieces of work out of the way while I'm on this one.
3. As the user, I want to add the window in front to the desk I'm on with one key.
4. As the user, I want to keep everything on my displays now as this desk, in one step.
5. As the user, I want Varnick quitting never to leave an app where I can't get it back.
6. As the user, I want window titles to stay on this Mac.

## Implementation Decisions

- **Reads and writes go through the screen code's Accessibility helpers,** with their timeouts and off the main actor: the app's windows (`AXWindows`, read here for the first time), size and position, raise. Hiding goes through `NSRunningApplication`.
- **A desk's app windows are kept in a file of their own** beside `sessions.json`. That file is read by no relay, peer or phone code, saved on every change, and absent until the first window is added.
- **The switch is planned by a pure function** (desks, the apps running, the windows found → what to unhide, place, raise and hide), so it can be checked without a screen.
- **Docs:** the privacy doc's Accessibility section, CONTEXT.md's desk entry, and where-it-breaks' desks entry (the file, the rule that titles never reach a log, a peer or a session).

## Testing Decisions

- **`make check-desks`** for the switch's plan and for finding a window again.
- **The user runs the hand checks.** A builder never hides, moves or raises the user's windows without the user's go-ahead (agents don't drive the user's screen).
- **By hand, after the user restarts Varnick:**
  - two desks, each with a Chrome window and an editor window; switching hides the editor of the other desk and places this desk's windows;
  - Chrome with windows on both desks shows both, with this desk's in front;
  - quitting Varnick mid-desk leaves every app reachable from the Dock;
  - turning off Accessibility leaves desks with Varnick's windows alone, and Settings says so.

## Out of Scope

- Launching an app that isn't running, or opening a window's document again.
- Following ⌘Tab to another desk.
- Hiding per window (option 04).
- Spaces (option 05).
- Sessions adding windows to desks.

## Further Notes

- **Verified in the code at 997799f:** the `window` tool's size, position, size order and its refusals (full screen, minimized, title bar on no display); `click`'s raise and bringing an app forward; and that the screen code reads no window list through Accessibility today.
- **Verified in the SDK's headers:** `AXWindows`, `AXHidden` and `NSRunningApplication`'s `hide` and `unhide` (problem, Facts).
- **Unverified, for the builder to check first:**
  - `hide` on another app on macOS 26;
  - whether `AXWindows` lists windows on other Spaces;
  - that a window's Accessibility element stays valid while its app is hidden and unhidden.
- **Why it comes before option 04:** it is safe by construction (a hidden app is always one click away), and hiding by app is exact for every app whose windows are all on one desk. Option 04's parking can be added for the apps that span desks once that is seen to matter.
- **Effort, a rough guess (agent time, not measured):** about 10 to 14 hours after option 01's slice 2.
