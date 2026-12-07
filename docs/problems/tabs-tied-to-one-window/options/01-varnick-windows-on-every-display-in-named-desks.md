---
problem: tabs-tied-to-one-window
title: Tab windows on every display beside the panel, then named desks of them switched as a whole
summary: Recommended. Two slices. The first is useful alone on three displays. A tab moves out of the panel into a tab window (working name), an ordinary window on a display that holds tabs with a strip of its own. The panel stays the one launcher, with its search, board, outline, Settings, show/hide shortcut and pin. Windows come back on their displays after a restart, and a window whose display is gone waits on the main display until it returns. The second slice groups the windows into desks (working name). Switching desk hides one set of windows and shows another, and every session runs on through the switch. Only Varnick's own windows are touched; other apps are options 03 to 05. The cost is internal. "The tab on screen", "the panel is visible or key" and "an event of the panel" are read on about 100 lines in 20 files, and each is sorted into the panel's, the key window's, or any visible window's.
status: accepted
---

Accepted by the user on 2026-12-07 as an experiment: built on a branch and kept there, unmerged, until they have tried it.

Working names: **tab window** and **desk** (the problem's Left to decide, 1).

## Solution

### Slice 1: tab windows

**The panel stays as it is.** It is the floating launcher, with its show/hide shortcut, its pin, the search, the board, the outline, Resources and Settings. It keeps tabs of its own. Someone with one display never needs to know windows exist.

**A tab window holds tabs and nothing else.**
- It is an ordinary window at the normal level, on one display. Other apps can cover it, and it never floats over them.
- It stays up when the keyboard leaves it, as a pinned panel does.
- It looks like the panel's tab view: the header with its strip and pills, the tab on screen with its panes, and the file tree.
- It has no search, board, outline or Settings of its own.
- A new one fills its display's visible area. It can be moved and resized by its edges, or by a tool such as Rectangle.

**Moving a tab.**
- A key (proposed ⌘⇧N, "Move tab to a window") opens a small picker over the tab, built like the split picker. It offers:
  - a new window on each display, named as macOS names the display;
  - each window open now, by its display and the tab it shows;
  - the panel.
- Choosing one moves the whole tab there and shows it, with the keyboard in its focused pane.

**Each window has its own strip, the panel's included.**
- The panel's strip lists only the tabs that are in the panel.
- ⌘⇧[ and ⌘⇧] step through the strip of the window the keyboard is in.
- Every other tab key acts on the tab of the key window, as it acts on the panel's tab today: split, focus, swap, maximize, rename, the file tree, End, Done, Restart, the web keys and paste.
- Search, the board, Recent, the phone and Panel access's reads still cover every tab.

**Starting a session from a window.**
- ⌘N in a tab window brings up the panel's search for that window. A prompt typed there opens its tab in that window.
- The panel brought up with its own shortcut opens new tabs in the panel, as today.

**Panel views open in the panel.** ⌘⇧B, ⌘⇧Y, ⌘⇧M and ⌘, pressed in a tab window bring up the panel showing the board, the outline, Resources or Settings.

**Showing a tab from anywhere shows it where it is.**
- This covers search, the board, Recent, a notice in the menu and Panel access's `show`.
- The tab's window comes forward with the keyboard in the pane. Panel access's `show` never moves the keyboard, as now.

**Closing a window ends nothing.**
- A button in the window's header closes it, and its tabs go into the panel. A Close window action is in Settings › Shortcuts, unbound.
- A window whose last tab closes stays open and empty, with one line saying how to fill it.

**Bringing the windows forward.** Varnick has no Dock icon, so a covered window comes forward only by a click on it, or by a global key (proposed ⌃⌥W) that raises every tab window and gives the keyboard to the one used last.

### Slice 2: desks

**A desk is a named set of tab windows,** each on its display with its tabs. There is always a current desk. The first is made from the windows open when slice 2 arrives.

**Switching desk** hides the current desk's windows and shows the new desk's on their displays. The keyboard goes to the window last used there.
- Nothing ends. The hidden desks' sessions run on, raise their notices and stay in the board, search, Recent and the phone.
- A desk is switched to by:
  - its global key (proposed ⌃⌥1 to ⌃⌥9, in the desks' order);
  - the menu bar menu, which lists the desks with the current one checked;
  - a row per desk under `!` in the panel.
- The current desk's key, pressed again, brings its windows forward. That is what ⌃⌥W does from slice 2 on.

**The panel and its tabs belong to no desk.** They show over every desk.

**Making and changing desks.**
- New desk, in the menu bar menu, makes an empty desk and switches to it.
- The move picker lists only the current desk's windows, a new window on each display, and the panel. A tab goes to another desk by way of the panel.
- Settings › Desks renames, reorders and deletes desks. Deleting a desk moves its windows' tabs into the panel.

**A tab on another desk** (from search, the board or a notice) is shown by switching to its desk first (Left to decide, 5). Panel access's `show` never switches desk: it refuses with "That tab is on the desk ‹name›, which isn't showing: ask the user", as it refuses under a hidden panel today.

### What it does to the rest of Varnick

**Show/hide shortcut and pin.** Both act on the panel alone, as today. Tab windows are not hidden by the shortcut and are not pinned or unpinned. They behave like a pinned panel all the time.

**Notices.**
- Choosing a notice in the menu shows its pane where its tab is: its window comes forward, after a switch of desk in slice 2.
- "The pane the user is looking at" is the key window's focused pane, as today's rule is the key panel's (Left to decide, 6). A pane on another display that the user can see, in a window that isn't key, still raises its notice.

**`pane_open`, `tab_open` and `find_open`.**
- `pane_open` opens beside the caller in the caller's tab, wherever that tab is. Its reply says "there when the user opens the tab" whenever that tab isn't on screen in a visible window.
- `tab_open` adds its tab, not shown, to the strip of the caller's window, or the panel's when the caller is in the panel (Left to decide, 7).
- `find_open` with no place does what Return in the panel does: it shows a tab where it is, or resumes a conversation in a new tab in the panel, which it still refuses while the panel is hidden. With a place, it opens beside the caller, as `pane_open` does.

**Tabs of another machine.**
- A view of another machine's tab moves into a window like any tab. The host knows nothing of windows or desks.
- Every such tab on screen in a visible window is followed every 5 seconds, not only the panel's tab. That is one ask per host, whatever the number of its tabs on screen.
- Moving one into a bigger window resizes its panes. While this Mac is in control, they are resized on the host too, as a resize of the panel does today.
- Done or a close on the host, on the phone or on another Mac takes the tab out of its window's strip.

**The phone page** doesn't change. It lists tabs as now, and windows and desks are this Mac's arrangement alone.

**After a restart,** every window comes back on its display, in its desk, showing the tab it showed. So its panes start at launch, where today the panel opens on the search and starts a tab's panes only when the tab is shown. Every Claude and terminal pane runs in zmx, so this is attaching again, not starting over.

**A display unplugged:**
- A window whose display goes, while Varnick runs, moves to the main display, cut down to fit if it must and stepped down from the others there.
- It keeps its display, and goes back when that display returns, unless the user moved it in the meantime.
- At launch, a window whose display is missing does the same.

## Trade-offs

- **The panel stays the one launcher.**
  - The show/hide shortcut, pinning, the panel's size rules and everything Panel access says about "the panel" keep their meaning.
  - The cost: a tab window has no search, board or outline in it. ⌘N there brings up the panel, and the board can't sit on a display of its own. Option 02 gives every window everything, at much more cost; a later slice could let a window show the board (Further Notes).
- **A tab is in one window at a time.** A pane's view has one place, so two displays can't show the same tab.
- **Only Varnick's windows switch.** Chrome, an editor and the rest stay where they are when the desk changes. Options 03 and 04 take them along.
- **No Dock icon and no ⌘Tab.** A covered window comes forward by a click or by Varnick's keys. Desk keys are global, so they take ⌃⌥ and a digit from every app (rebindable).
- **Screen access has less room.** A session's `click` is refused wherever a visible Varnick window covers the point, and windows that fill three displays cover a lot.
- **Hey Varnick's "what's this?"** reads Varnick when the panel is key. In a tab window it reads the app behind, as if Varnick weren't there.
- **More panes start at launch:** those of every restored window's tab on screen.
- **Going back to an earlier build puts every tab in the panel** and loses the windows and desks. Nothing ends.
- **The internal change is large.** Every reader of the tab on screen, the panel's visibility or the panel's key state is sorted into one of three meanings (Implementation Decisions). The count is in Further Notes.

## User Stories

1. As the user, I want to move a tab onto my second or third display, so I can see it beside the panel.
2. As the user, I want each window to have its own strip of tabs, so I can keep one project's tabs on one display.
3. As the user, I want my tab keys to act on the window I'm typing in.
4. As the user, I want ⌘N in a window to start a session in that window.
5. As the user, I want a session's notice to bring up its pane in its own window.
6. As the user, I want my windows back on their displays after a restart.
7. As the user, I want a window whose display I unplugged to wait on the main display, and go back when I plug that display in again.
8. As the user, I want to name a set of windows for a piece of work, and switch to another set with one key.
9. As the user, I want sessions in a desk I'm not looking at to keep running and still tell me when they need me.
10. As the user, I want showing a tab of another desk from search or the board to take me to that desk.
11. As the user, I want the panel's show/hide shortcut and pin to work as they do now.
12. As the user, I want closing a window or deleting a desk never to end a session.
13. As a Claude session, I want `tab_open` to put my new tab in the window I'm in.

## Implementation Decisions

**Surfaces**
- **The panel and each tab window are surfaces.** A surface holds its tabs (within the one order of all tabs), the tab it shows and its strip.
- **A tab knows its window.** None means the panel.
- **The model keeps one list of tabs** (`LauncherModel.tabs`), the one the board, search, saving, the notifier and the host's listing already read.

**What the user acts on**
- The tab of the key surface. Only one Varnick window is key at a time, so the state of what the user is doing stays single and belongs to the key window: the split picker, the move picker, the rename field, the strip's lists and a pane drag.
- Every reader of today's "tab on screen" (`activeTab`), "the panel shows a tab" (`showsTerminal`) and "the panel is visible or key" is sorted into one of three meanings:
  - **the panel's own:** the panel's size, its views, Panel access's `panel` line, the board's and Resources' tickers;
  - **the key window's:** every shortcut, focus, the key and mouse monitors;
  - **any visible window's:** a notice's on-screen rule, Presence, following another machine's tab, `pane_open`'s start and reply, `tab_done` and `find_open`, and the strip's marks.
- That sorting is the work of slice 1, and the builder lists the result in where-it-breaks.

**Showing a tab**
- `activate` stays the one way to show a tab. It routes to the tab's surface, brings the tab's window forward with the keyboard (unless the caller says otherwise, as Panel access's `show` and a tab under the board already do), and in slice 2 switches desk first.
- Nothing may set a surface's shown tab any other way. That is the same invariant the projects column relies on.

**The window**
- A window class of its own, not the panel's. It is borderless with the panel's chrome (the header drags it, and the corners are rounded), resizable, at the normal level, and never hidden on losing the keyboard.
- It presents itself to Accessibility as a standard window, as the panel does, so Rectangle and the like move and resize it.
- It uses the default collection behaviour, so it lives in the Space where it is shown. It is not on every Space, unlike the panel.
- Code that means the panel keeps finding it as it does now. Code that means "a window of Varnick's" (whether one is key, whether one covers a point) reads every window, as Screen access's checks already do.

**Event monitors.** The key, pane-click and divider monitors take events from any Varnick window and act on the window the event came in.

**Strips.** One strip per surface, each with the strip's fit and its +N list. The projects column and its choice stay the panel's; a tab window's strip lists all its tabs.

**The move picker** is a second picker built like the split picker: keyboard-driven, an overlay on the tab and never a window, refused by Panel access's `keys` and `show` while it is open.

**Desks (slice 2).** A desk is an id, a name and its windows. The current desk is saved. Switching orders the old desk's windows out and the new desk's in, then makes the last-used one key. Hidden windows keep their panes' sizes (where-it-breaks.md, Sessions and tabs: a container out of a window fits nothing).

**Global keys.** "Bring windows forward" and the desk keys are global `ShortcutAction`s with hot keys of their own. Each default yields to a key the user already bound (`yieldsDefaultToUserKeys`). The move key and Close window are local.

**Panel access** gets no new tool.
- `panel` adds a line per tab window: its display, its desk, the tab it shows, and whether it is key.
- `show` of a pane in a window shows it there without the keyboard. It refuses when that window is hidden: another desk, as above.

**State and persistence**
- **`sessions.json`** gains three optional parts:
  - `SavedTab.window`: none means the panel;
  - `State.windows`: each window's id, desk, display UUID and macOS name, its frame relative to that display's visible area, and the tab it shows;
  - `State.desks` and `State.currentDesk`, in slice 2.
- **Older files load** with every tab in the panel.
- **An earlier build** ignores the new keys when decoding, and its first save drops them: going back a version puts every tab in the panel and loses the arrangement, and ends nothing. Keeping the arrangement in a file of its own would survive that, but `SavedTab` is where the coding standard puts a tab's saved fields.
- **No new UserDefaults key.** The panel's two frame keys stay as they are.
- **Saved on every change,** as now.

**Displays**
- A window remembers its display by the display's UUID, with macOS's name for it as the fallback, and its frame as a share of that display's visible area.
- Screen changes are read from AppKit's notification that the screens changed.
- The fallback rule (main display, cut to fit, stepped) is one pure function, so it can be checked without a screen.

**Docs the builder updates with the code**
- **CONTEXT.md:** **Panel** stops being "Varnick's one floating window". The two new terms are added under the words the user picks. **Tab** says a tab is in one window.
- **An ADR on acceptance:** Varnick has windows beside the panel, a tab is in one at a time, desks hide only Varnick's windows, and why not Spaces (option 05).
- **where-it-breaks.md:** a new "Windows and desks" entry with the three meanings and the invariant on showing a tab. Panel size, Focus and keys, and Sessions and tabs gain pointers.
- **The guide:** windows and desks. The privacy doc doesn't change, since nothing new leaves the Mac.

## Testing Decisions

- **No test target yet.** The pure parts get a `make check-windows`, as other areas have their checks:
  - where a window goes when its display is missing, and back;
  - which tabs each strip lists;
  - where each way of opening a tab puts it;
  - what a desk switch hides and shows.
- **Build:** `make build`.
- **The user runs every hand check.** A builder doesn't open windows, move tabs or switch desks on the user's screen, and doesn't restart Varnick unless asked.
- **By hand after the user restarts Varnick, with three displays:**
  - **Move:** ⌘⇧N on a tab and choosing display 2 opens a window filling it, showing the tab. Its terminal answers, its Chromium page draws and its split's dividers move. This is the first thing to check, since moving a pane's view between windows has never been tried.
  - **Keys:** in that window, ⌘⇧E splits, ⌘⇧] steps through that window's tabs only, ⌘W ends the focused pane there, and ⌘N brings up the panel; a prompt there opens in the window.
  - **The panel:** ⌃Space still shows and hides the panel alone, and ⌃⇧Space pins it alone.
  - **A notice:** a session in the window on display 3 asks a question while the user types in another app. Its notice is raised, and choosing it brings that window forward on that pane.
  - **`tab_open`** from a session in a window adds the tab to that window's strip.
  - **Another machine's tab** moved into a window keeps updating while it shows.
  - **Restart:** after Restart Varnick, each window is back on its display with its tab.
  - **Unplug:** with display 3 unplugged its window moves to the main display, and goes back when it is plugged in again.
  - **Slice 2:** two desks; ⌃⌥2 hides desk 1's windows and shows desk 2's; a session on desk 1 still notifies; choosing that notice switches back; deleting desk 2 puts its tabs in the panel.

## Out of Scope

- The board, the outline, Resources or Settings in a window of their own (Further Notes).
- Tearing a tab off by dragging it out of a strip.
- Other apps' windows (options 03 and 04) and macOS Spaces (option 05).
- Switching desks from the phone, or from a session.
- Full screen for a tab window.
- A panel per display, or the panel following the pointer's display.
- Grouping the board or search by desk.

## Further Notes

**Why recommended.** The user's first ask, "I have 3 monitors, it would be awesome if i can utilize all", is met by slice 1 alone, with no macOS risk: every call it makes is public AppKit on Varnick's own windows. Slice 2 gives "switch to desktops for the task at hand" for Varnick's own work. It also leaves desks in place for option 03 or 04 to add other apps to. Keeping the panel as the one launcher is what keeps the show/hide shortcut, pinning and Panel access's meaning of "the panel" as they are.

**Verified in the code at 997799f:**
- The panel is one `LauncherPanel`, made once at launch. It is floating, nonactivating, on every Space, and hides on losing the keyboard unless pinned.
- Varnick runs as an accessory app.
- The panel's frame is two UserDefaults keys, with a main-display fallback when the saved frame is on no display.
- `sessions.json`'s `State` holds tabs, the tabs of other machines and one order, and nothing about which tab was on screen.
- Every way of showing a tab ends in `activate`.
- The key, pane-click and divider monitors filter to the panel.
- `followShownHostTab` follows only the panel's tab on screen.
- `pane_open`'s start and reply, `tab_done` and `find_open` read "the panel is visible and this tab is on screen".
- `tab_open` adds its tab with `show: false`.
- `isOnScreen` (notices and Presence) needs the panel key.
- Screen access's check that Varnick covers a point, and `type`'s check for a key window of Varnick's, already read every window of the app.
- `ScreenReader.panel()` reads Varnick only when the panel is key.
- A pane's view is held by one container at a time, and a container out of a window fits nothing.

**Counted at 997799f:**
- `activeTab` on 56 lines in 13 files, 37 of them in the model;
- `showsTerminal` on 31 lines in 11 files;
- the panel found by its class in 9 places;
- its visible or key state read in 15 places in 8 files;
- 3 event monitors;
- together, about 100 lines in 20 files.

**Inferred:**
- That the claim rule of a pane's container carries a view from one window's host view to another's as it does within one. Its code reads that way, but it has not been tried.
- That a window ordered out and back in shows on the active Space.

**Unverified, for the builder to check first:**
- SwiftTerm's terminal view moved between windows.
- A Chromium page moved between windows.
- That a display's UUID survives an unplug and tells two identical monitors apart.

**Picked while planning:**
- a new window fills its display;
- an empty window stays open;
- Close window and deleting a desk move tabs to the panel;
- the panel's strip lists the panel's tabs only;
- the projects column stays the panel's;
- the move picker lists only the current desk's windows.

**Effort, a rough guess (agent time, not measured):** slice 1 about 15 to 20 hours, slice 2 about 8 to 12, each with a review and a fix round.

**A later slice, if wanted:** a tab window that shows the board, the outline or Resources in place of tabs, so one display can hold the board for good. It is the cheapest way to most of what option 02 offers.

**Open questions** are the problem's Left to decide. This option is written to each one's recommendation, and changes where the user answers otherwise.
