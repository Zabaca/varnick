---
problem: tabs-tied-to-one-window
title: A Space is a macOS Space, named and switched by Varnick
summary: Recommended against. Each Space would be one of macOS's own Spaces (what Mission Control calls Desktop 1, Desktop 2), so the trackpad swipe, ⌃← and ⌃→ and Mission Control would all switch Spaces the macOS way. But macOS has no public way to read which macOS Space is active, to switch macOS Space, or to put a window in a macOS Space. Reading needs private window-server calls. Switching means posting Mission Control's keyboard shortcuts, which the user must turn on first. Moving another app's window into a macOS Space has needed System Integrity Protection partly turned off since macOS 15, by yabai's account, which Varnick should never ask of anyone. Varnick's own windows can only be on the active macOS Space or on all of them. The switch animates and can't be made instant. The reason to reject it, should the user agree, is ready in Further Notes.
status: proposed
---

Names as in option 01: **Space** (Varnick's set of windows, one level, "desk" retired on 2026-12-08), which is what this option would make one of macOS's own Spaces.

## Solution

- **One Space of Varnick's per macOS Space,** in Mission Control's order. Varnick names them and remembers which of its windows, and which other apps' windows, belong to each.
- **Switching** posts Mission Control's "Switch to Desktop N" keys. The user turns these on in System Settings › Keyboard › Keyboard Shortcuts › Mission Control.
- **Which Space is showing** is read through private window-server calls, as window managers such as yabai read it (not read here). It is also caught from AppKit's public notification that the active macOS Space changed, which doesn't say which macOS Space.
- **Varnick's own windows** are ordered in on the active macOS Space when it is their Space's, and out when it isn't. That is the only placing the public collection behaviours allow.
- **Putting another app's window in a macOS Space** is left to the user (drag it in Mission Control). Doing it from Varnick needs SIP partly off.

## Trade-offs

- **The macOS way.** Swipes, Mission Control and ⌃← and ⌃→ switch Spaces, and per-display macOS Spaces come for free.
- **No public API.** Reading the active macOS Space and its windows rests on private calls that can change in any macOS update. Switching rests on posted keystrokes, which work only while the user keeps those shortcuts on and bound as Varnick expects.
- **Moving windows between macOS Spaces needs SIP partly off on macOS 15 and later,** per yabai's changelog and wiki. Varnick should never ask a user to turn off a protection of their Mac. Without it, Spaces can't be made from Varnick, only named.
- **Animated, and not instant.** AeroSpace's guide: the switch's animation can't be turned off (Reduce motion only shortens it), and there are at most 16 macOS Spaces with one display.
- **Notarization is likely not the blocker.** Apple says notarization is not App Review: it scans for malicious content and checks signing. Varnick's published builds already make private calls, looked up at run time. Whether private window-server calls pass too is unverified (problem, Facts).
- **A new kind of private call to keep working by hand.** The ones Varnick makes today are single lookups that fail soft. Reading and following macOS Spaces would be a feature that rests on the window server's private calls, which any macOS update can change.

## User Stories

1. As the user, I want to switch Spaces with the trackpad as I switch macOS Spaces today.

## Implementation Decisions

Not designed further while the option is recommended against.

## Testing Decisions

Not designed further.

## Out of Scope

Asking the user to change SIP; injecting anything into the Dock.

## Further Notes

- **Confirmed in the macOS 26.5 SDK's headers:** the only public macOS Space calls are the notification that the active macOS Space changed, whether a window is on the active macOS Space, whether displays have separate macOS Spaces, and the collection behaviours. None reads, lists, switches or assigns a macOS Space.
- **From yabai's wiki and changelog (not tried here):**
  - creating, moving and destroying macOS Spaces need a scripting addition injected into the Dock, which needs SIP partly off;
  - moving windows to other macOS Spaces broke on macOS 14.5, was restored, and needs SIP disabled on macOS 15.
- **From AeroSpace's guide:** no public macOS Spaces API, the animation can't be turned off, and at most 16 macOS Spaces with one display.
- **Unverified:**
  - the names of the private calls that read the active macOS Space;
  - that posted "Switch to Desktop N" keys switch reliably;
  - that Mission Control's keys for Desktop 1 to 9 are off by default.
- **Reason, if rejected:** macOS has no public API for macOS Spaces. Reading them needs private calls, switching needs posted keystrokes, and moving a window into one needs SIP partly off on macOS 15 and later. Option 01's Spaces, with option 03 or 04 for other apps, do the same inside one macOS Space with public calls.
