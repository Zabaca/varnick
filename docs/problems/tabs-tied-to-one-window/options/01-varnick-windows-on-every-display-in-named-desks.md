---
problem: tabs-tied-to-one-window
title: Tab windows on every display beside the panel, then named Spaces of them switched as a whole
summary: Recommended. Two slices. The first is useful alone on three displays, and is built and shipped (2026-12-08). A tab moves out of the panel into a tab window, a floating window on a display that holds tabs with a strip of its own, shown and hidden with the panel as one Space. The panel stays the one launcher, with its search, board, outline, Settings and show/hide shortcut; the launcher and the board come up as overlays over a window with tabs. Windows come back on their displays after a restart, and a window whose display is gone waits on the main display until it returns. The second slice makes several Spaces of the windows, each a set shown together. Switching Space hides one set of windows and shows another, and every session runs on through the switch. Only Varnick's own windows are touched; other apps are options 03 to 05. The cost is internal. "The tab on screen", "the panel is visible or key" and "an event of the panel" are read on about 100 lines in 20 files, and each is sorted into the panel's, the key window's, or any visible window's.
status: in-progress
---

Accepted by the user on 2026-12-07 as an experiment, built on a branch and tried there; on 2026-12-08 they said it works ("let's merge in") and slice 1 became the standard behaviour. Slice 1 (tab windows) ships with that merge; slice 2 (Spaces) is not built, so the option is in-progress, with slice 2 what is left. There is no Settings › Experimental switch: the user accepted it as the behaviour.

Names: **tab window** and **Space**, both settled and in `CONTEXT.md`. The user chose them on 2026-12-08 with one level: "desk", this option's working name for the set, is retired, and the design below says Space where it said desk (this file's name still says desks). A Space is a set of Varnick windows with their tabs that are shown together, not a macOS Space. Today there is exactly one, the panel and every tab window; several, switched between by task, are slice 2, not built.

## Solution

### Slice 1: tab windows

**The panel stays as it is.** It is the floating launcher, with its show/hide shortcut, the search, the board, the outline, Resources and Settings. It keeps tabs of its own. Someone with one display never needs to know windows exist.

**A tab window holds tabs and nothing else.**
- It is on one display and floats like the panel; it floats with the panel and is shown and hidden with it, as one Space (changed 2026-12-08, below).
- It looks like the panel's tab view: the header with its strip and pills, the tab on screen with its panes, and the file tree.
- It has no search, board, outline or Settings of its own.
- A new one fills its display's visible area. It can be moved and resized by its edges, or by a tool such as Rectangle.

**Moving a tab.**
- A key (⌘⌥N, "Move tab to a window") opens a small picker over the tab, built like the split picker. It offers:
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
- ⌘N in a window with a tab brings up the launcher as an overlay over that window, and the panel's own search where the panel has no tab. What is started there opens its tab in that window. ⌘⇧N opens a new window with the launcher over it.
- The panel brought up with its own shortcut opens new tabs in the panel, as today.

**Panel views open in the panel.** ⌘⇧Y, ⌘⇧M and ⌘, pressed in a tab window bring up the panel, with the keyboard, showing the outline, Resources or Settings. The board is an overlay over a window with tabs (the tenth ask).

**Showing a tab from anywhere shows it where it is.**
- This covers search, the board, Recent, a notice in the menu and Panel access's `show`.
- The tab's window comes forward with the keyboard in the pane. Panel access's `show` never moves the keyboard, as now.

**Closing a window ends nothing.**
- A button in the window's header closes it, and its tabs go into the panel. A Close window action is in Settings › Shortcuts, unbound.
- A window whose last tab closes stays open and empty, with one line saying how to fill it.

**Bringing the windows forward.** The show/hide shortcut brings the whole Space forward, so the global key proposed here (⌃⌥W) was built and then removed on 2026-12-08: it did what the shortcut does.

**As built: what the user's trial changed (2026-12-08).** The slice was tried on a branch, and these asks changed what is written above; each is the behaviour now. Where one differs from the text above, the ask is right.
- **2026-12-08:** after trying it, the user asked for tab windows to float and to show, hide and pin with the panel as one Space ("so everything shows up together"). This replaces what was here: an ordinary window at the normal level that stayed up when the keyboard left it and that other apps could cover. Now the show/hide shortcut, the menu icon and every other way of showing or hiding act on the panel and every tab window together, each window back where it was on its display. Pinned, the whole Space stays up when another app takes the keyboard (and sits at the normal level); unpinned, the whole Space hides when the keyboard leaves Varnick, and does not when it moves between Varnick's own windows. The keyboard returns to the window that had it at the last hide. ⌃⌥W is dropped (below).
- **2026-12-08, a second ask from the same trial:** "i also use my mouse on a tab and drag it out". Dragging a tab out of a strip (the panel's or a tab window's) and letting go outside every strip makes a window of its own for that tab where it was let go, on the display it was dropped on; letting go over another window's strip (or over an empty window, or the panel when it shows no strip) moves the tab there; both are the move picker's move, keyboard included. A ghost follows the pointer and says which tab and what a drop does, Esc cancels, and a drag that stays over its own strip is the reorder it always was. This replaces the Out of Scope line below.
- **2026-12-08, a third ask from the same trial:** "remove the pin toggle and default to it just being a pinned float". There is no pin. The Space floats (the panel one level above the tab windows) and stays up whatever the keyboard does: it is shown and hidden only by the show/hide shortcut, esc in the search, or a result opened in the browser, not by clicking into another app. This replaces the pinned and unpinned wording above ("Pinned, the whole Space ... unpinned ..."), the pin shortcut and the pin button, and the options below that name them.
- **2026-12-08, a fourth ask from the same trial:** with a tab window selected, ⌘N showed the search in the panel, Start opened the new tab in the tab window, but the launcher stayed open with no shortcut to get the keyboard back to it, and the panel's tabs were hidden behind it. The launcher is now an overlay while the panel shows a tab: ⌘N or a strip's + brings it up in a window of its own, centred on the window it was asked in (the panel or a tab window), above the panel, the tab windows and their Chromium pages, and no window's tabs are hidden by it. It closes on Start, on opening a tab from it, and on esc, which gives the keyboard back to the pane that had it; a click in the window beneath closes it too. The new tab opens in the window it was asked in, as before. A result that opens in the browser still hides the Space, and the show/hide shortcut keeps its meaning (the whole Space, the overlay going with it). When the panel has no tab on screen the launcher is the panel's own search, as it was: an empty panel has nothing to hide. This replaces the "panel's search" wording below where it says ⌘N takes a tab window to the panel's search.
- **2026-12-08, a fifth ask from the same trial:** switching between Varnick's windows from the keyboard (macOS's own ⌘` does nothing for these non-activating panels). ⌘` moves the keyboard to the next window of the Space and ⌘⇧` to the previous, each a rebindable shortcut (Tabs group), in the order panel first, then the tab windows in the order they were made (not by position, so moving a window changes nothing); the target comes forward with the keyboard in the pane that had it there. With one window up it does nothing and swallows the key; with a move or split picker, a Restart or Quit card or the launcher's overlay up anywhere in the Space it does nothing. And ⌘⇧H/J/K/L, with no pane further that way in the window, move the keyboard to the nearest window of the Space wholly that way by the frames on screen (across displays; a window overlapping this one along that axis is in no direction from it, and ⌘` is the way between those), onto the pane at its facing edge nearest the one left; with no window that way they do nothing, as before.
- **2026-12-08, a sixth ask from the same trial:** "i wish the active window and tab is more apparent". The window with the keyboard is marked and the others are quiet. The key window's edge (the window that is key, whether or not Varnick is the active app) is the accent, 2 pt (the others keep the faint grey hairline); its strip's selected tab is a tint of the accent with a 1 pt accent edge and bold text (it was a faint grey fill and bold text), and its other tabs' text is secondary; in the other windows the selected tab is the grey fill with secondary text, the other tabs' text is a step fainter, and the pane focus ring of a split is a light grey where it was the accent. Pages and terminals are not dimmed. Clicking into another app takes the keyboard from the Space, so every window is then drawn quiet. ⌘` and the crossing pane-focus keys also flash a wider band of the accent along the new key window's edge for half a second (none with Reduce Motion). The launcher's overlay, the pickers and the cards are as they were; the window under the overlay is the marked one. Also: the Space's windows opt out of the system's window cycling (`.ignoresCycle`) and have titles (the shown tab's, else "Varnick"), because macOS listed four "(Untitled)" windows in a HUD when ⌘` was pressed.
- **2026-12-08, a seventh ask from the same trial:** "cmd shift n should launch a new window instead of moving the current tab to a new window". ⌘⇧N (New window, in Settings › Shortcuts under Tabs) opens a new tab window and the launcher's overlay over it, so what is started or opened lands there. The window opens on the display the move picker preselects for "New window on" (`TabWindowPlacement.displayForNewWindow`, checked): the first display other than the one the key window is on, else the only one, filling its visible area as every new window does. Until a tab is in it the window is not saved and no restart brings it back; esc, a click on another window or any other close of the launcher without a tab put there closes it (`settleNewWindow`), and the keyboard goes back to the window and pane ⌘⇧N was pressed in. It is always the overlay, also when the panel shows no tab. The move picker is its own action, `moveTabToWindow` (same name, so a saved binding stays with it), now ⌘⌥N: the Option variant, the one that takes the tab along. Dragging a tab out of its strip is as it was.
- **2026-12-08, an eighth ask from the same trial:** "there is no way to close an empty window with key? cmd w?". A tab window with no tab (its last tab closed, ended or moved out) is closed by the End session key (⌘W as bound; the action `endPane`), as its close button does: its tabs are none, so nothing moves, and the keyboard goes where closing a keyed window sends it (the panel). In the panel with no tab the key is as it was. The empty window's hint lines list the key beside "Close this window". The separate Close tab window action (`closeTabWindow`) is as it was, unbound by default, and still closes the key tab window whatever it shows.
- **2026-12-08, a ninth ask from the same trial:** from an empty tab window ⌘⇧H/J/K/L did nothing, and from another window they could not move into it. A window with no tab on screen is now a window like another for the crossing: as a target the keyboard just goes to it (nothing to land on), as a source the whole window is the pane left, so the landing in the target is chosen against the window's own frame (`WindowFocus.along`). The panel is the same when it shows no tab (its search, or Settings, the board, the outline or Resources over it): it is left by its whole frame and entered by being made key (its search or view takes the keys), and the key goes on to the field when no window lies that way. ⌘` and ⌘⇧` already cycled every window that is up, empty ones included.
- **2026-12-08, a tenth ask from the same trial:** the session board's key (⌘⇧B as shipped), pressed from a tab window, showed the board in the panel but the keyboard stayed in the window. The user's fix: "treat cmd + b like cmd + n where it doesn't switch the main window but it just pops up and is focused". The board is now an overlay like the launcher's (`openBoardOverlay`, in the same window): 760 pt wide and 600 high as the panel's board is, centred on the window it was pressed in and cut down to that window's display (`BoardOverlay.frame`, checked), above the Space, with the keyboard, and no window's tabs replaced. It closes on the key again, esc, a click on a window beneath, the Space hiding, or opening anything: a tab open on the board comes forward where it lives (`activate`, the window brought forward and keyed), and a tab the board starts or reopens opens in the window the key was pressed in. The launcher's overlay and the board's replace each other (⌘N over the board, the board's key over the launcher, `!kanban` typed in the launcher's overlay); over a window ⌘⇧N just made, the key and `!kanban` both close it and open the board over the window ⌘⇧N came from. In the panel with no tab (or under Settings, the outline or Resources) the board stays in the panel as it was, since there is nothing to hide there; pressed from a tab window while the panel's own board is up it gives that board the keyboard. `show view=board` and `board_read` are as they were (the panel's own view, and a read); a session's `show` and `keys` refuse while the overlay is up. Also: Settings, the outline and Resources pressed from a tab window now give the keyboard to the panel they bring up (they left it in the window, the same fault).
- **2026-12-08, on a prototype of slice 2:** looking at it, the user said each Space has its own tabs and "the concept around a main window disappears". That is a direction for slice 2, not yet specified or accepted: it would change "the panel and its tabs belong to no Space" below, so the panel's role in slice 2 is open.

### Slice 2: Spaces

**2026-12-08:** the user's direction from the prototype (each Space with its own windows and tabs, no main window, a `:` list in the launcher) is written up as [option 06](06-spaces-each-with-their-own-windows-and-no-main-window.md), proposed. If accepted, it replaces this slice; what follows is the first design, kept on record.

**A Space, in slice 2 as first designed, is a named set of tab windows,** each on its display with its tabs (the panel left out: see the note two paragraphs down). There is always a current Space. The first is made from the windows open when slice 2 arrives.

**Switching Space** hides the current Space's windows and shows the new Space's on their displays. The keyboard goes to the window last used there.
- Nothing ends. The hidden Spaces' sessions run on, raise their notices and stay in the board, search, Recent and the phone.
- A Space is switched to by:
  - its global key (proposed ⌃⌥1 to ⌃⌥9, in the Spaces' order);
  - the menu bar menu, which lists the Spaces with the current one checked;
  - a row per Space under `!` in the panel.
- The current Space's key, pressed again, brings its windows forward (the show/hide shortcut brings every window forward since 2026-12-08, so with several Spaces this would cover the current Space's windows only).

**The panel and its tabs belong to no Space.** They show over every Space. (This is slice 2 as first designed. Today's one Space includes the panel, and the panel's role in slice 2 is open: see the entry of 2026-12-08 on the prototype, above.)

**Making and changing Spaces.**
- New Space, in the menu bar menu, makes an empty Space and switches to it.
- The move picker lists only the current Space's windows, a new window on each display, and the panel. A tab goes to another Space by way of the panel.
- Settings › Spaces renames, reorders and deletes Spaces. Deleting a Space moves its windows' tabs into the panel.

**A tab on another Space** (from search, the board or a notice) is shown by switching to its Space first (Left to decide, 5). Panel access's `show` never switches Space: it refuses with "That tab is on the Space ‹name›, which isn't showing: ask the user", as it refuses under a hidden panel today.

### What it does to the rest of Varnick

**Show/hide shortcut.** It shows and hides the panel and every tab window as one Space (the first and third asks). There is no pin: the Space always floats.

**Notices.**
- Choosing a notice in the menu shows its pane where its tab is: its window comes forward, after a switch of Space in slice 2.
- "The pane the user is looking at" is the key window's focused pane, as today's rule is the key panel's (Left to decide, 6). A pane on another display that the user can see, in a window that isn't key, still raises its notice.

**`pane_open`, `tab_open` and `find_open`.**
- `pane_open` opens beside the caller in the caller's tab, wherever that tab is. Its reply says "there when the user opens the tab" whenever that tab isn't on screen in a visible window.
- `tab_open` adds its tab, not shown, to the strip of the caller's window, or the panel's when the caller is in the panel (Left to decide, 7).
- `find_open` with no place does what Return in the panel does: it shows a tab where it is, or resumes a conversation in a new tab in the panel, which it still refuses while the panel is hidden. With a place, it opens beside the caller, as `pane_open` does.

**Tabs of another machine.**
- A view of another machine's tab moves into a window like any tab. The host knows nothing of windows or Spaces.
- Every such tab on screen in a visible window is followed every 5 seconds, not only the panel's tab. That is one ask per host, whatever the number of its tabs on screen.
- Moving one into a bigger window resizes its panes. While this Mac is in control, they are resized on the host too, as a resize of the panel does today.
- Done or a close on the host, on the phone or on another Mac takes the tab out of its window's strip.

**The phone page** doesn't change. It lists tabs as now, and windows and Spaces are this Mac's arrangement alone.

**After a restart,** every window comes back on its display, in its Space, showing the tab it showed. So its panes start at launch, where today the panel opens on the search and starts a tab's panes only when the tab is shown. Every Claude and terminal pane runs in zmx, so this is attaching again, not starting over.

**A display unplugged:**
- A window whose display goes, while Varnick runs, moves to the main display, cut down to fit if it must and stepped down from the others there.
- It keeps its display, and goes back when that display returns, unless the user moved it in the meantime.
- At launch, a window whose display is missing does the same.

## Trade-offs

- **The panel stays the one launcher.**
  - The show/hide shortcut, the panel's size rules and everything Panel access says about "the panel" keep their meaning.
  - The cost: a tab window has no search, board or outline in it. ⌘N and the board's key there bring them up as overlays over the window (the fourth and tenth asks), but the outline, Resources and Settings still open in the panel. Option 02 gives every window everything, at much more cost.
- **A tab is in one window at a time.** A pane's view has one place, so two displays can't show the same tab.
- **Only Varnick's windows switch.** Chrome, an editor and the rest stay where they are when the Space changes. Options 03 and 04 take them along.
- **No Dock icon and no ⌘Tab.** A covered window comes forward by a click or by Varnick's keys. Space keys are global, so they take ⌃⌥ and a digit from every app (rebindable).
- **Screen access has less room.** A session's `click` is refused wherever a visible Varnick window covers the point, and windows that fill three displays cover a lot.
- **Hey Varnick's "what's this?"** reads Varnick when the panel is key. In a tab window it reads the app behind, as if Varnick weren't there.
- **More panes start at launch:** those of every restored window's tab on screen.
- **Going back to an earlier build puts every tab in the panel** and loses the windows and Spaces. Nothing ends.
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
9. As the user, I want sessions in a Space I'm not looking at to keep running and still tell me when they need me.
10. As the user, I want showing a tab of another Space from search or the board to take me to that Space.
11. As the user, I want the panel's show/hide shortcut to work as it does now, and to bring my windows with it.
12. As the user, I want closing a window or deleting a Space never to end a session.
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
- `activate` stays the one way to show a tab. It routes to the tab's surface, brings the tab's window forward with the keyboard (unless the caller says otherwise, as Panel access's `show` and a tab under the board already do), and in slice 2 switches Space first.
- Nothing may set a surface's shown tab any other way. That is the same invariant the projects column relies on.

**The window**
- A window class of its own, not the panel's. It is borderless with the panel's chrome (the header drags it, and the corners are rounded), resizable, floating one level below the panel (superseded by the first and third asks: it was built at the normal level), and never hidden on losing the keyboard.
- It presents itself to Accessibility as a standard window, as the panel does, so Rectangle and the like move and resize it.
- It joins every macOS Space, as the panel does, and opts out of the system's window cycling (superseded: it was first planned to live in one Space).
- Code that means the panel keeps finding it as it does now. Code that means "a window of Varnick's" (whether one is key, whether one covers a point) reads every window, as Screen access's checks already do.

**Event monitors.** The key, pane-click and divider monitors take events from any Varnick window and act on the window the event came in.

**Strips.** One strip per surface, each with the strip's fit and its +N list. The projects column and its choice stay the panel's; a tab window's strip lists all its tabs.

**The move picker** is a second picker built like the split picker: keyboard-driven, an overlay on the tab and never a window, refused by Panel access's `keys` and `show` while it is open.

**Spaces (slice 2).** A Space is an id, a name and its windows. The current Space is saved. Switching orders the old Space's windows out and the new Space's in, then makes the last-used one key. Hidden windows keep their panes' sizes (where-it-breaks.md, Sessions and tabs: a container out of a window fits nothing).

**Global keys.** The Space keys are global `ShortcutAction`s with hot keys of their own. Each default yields to a key the user already bound (`yieldsDefaultToUserKeys`). The move key and Close window are local.

**Panel access** gets no new tool.
- `panel` adds a line per tab window: its display, its Space, the tab it shows, and whether it is key.
- `show` of a pane in a window shows it there without the keyboard. It refuses when that window is hidden: another Space, as above.

**State and persistence**
- **`sessions.json`** gains three optional parts:
  - `SavedTab.window`: none means the panel;
  - `State.windows`: each window's id, Space, display UUID and macOS name, its frame relative to that display's visible area, and the tab it shows;
  - `State.spaces` and `State.currentSpace`, in slice 2.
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
- **An ADR on acceptance:** Varnick has windows beside the panel, a tab is in one at a time, Spaces hide only Varnick's windows, and why not macOS Spaces (option 05). Written for slice 1 at the merge, [ADR 0055](../../../adr/0055-tabs-live-in-windows-beside-the-panel-the-space-always-floats-together-and-the-launcher-and-the-board-are-overlays.md); the Space part waits for slice 2.
- **where-it-breaks.md:** a new "Windows and Spaces" entry with the three meanings and the invariant on showing a tab. Panel size, Focus and keys, and Sessions and tabs gain pointers.
- **The guide:** windows and Spaces. The privacy doc doesn't change, since nothing new leaves the Mac.

## Testing Decisions

- **No test target yet.** The pure parts get a `make check-windows`, as other areas have their checks:
  - where a window goes when its display is missing, and back;
  - which tabs each strip lists;
  - where each way of opening a tab puts it;
  - what a Space switch hides and shows.
- **Build:** `make build`.
- **The user runs every hand check.** A builder doesn't open windows, move tabs or switch Spaces on the user's screen, and doesn't restart Varnick unless asked.
- **By hand after the user restarts Varnick, with three displays:**
  - **Move:** ⌘⌥N on a tab and choosing display 2 opens a window filling it, showing the tab. Its terminal answers, its Chromium page draws and its split's dividers move. This is the first thing to check, since moving a pane's view between windows has never been tried.
  - **Keys:** in that window, ⌘⇧E splits, ⌘⇧] steps through that window's tabs only, ⌘W ends the focused pane there, and ⌘N brings up the launcher over the window (an overlay, or the panel's search where the panel has no tab); a prompt there opens in the window.
  - **The panel:** ⌃Space shows and hides the panel and the tab windows together.
  - **A notice:** a session in the window on display 3 asks a question while the user types in another app. Its notice is raised, and choosing it brings that window forward on that pane.
  - **`tab_open`** from a session in a window adds the tab to that window's strip.
  - **Another machine's tab** moved into a window keeps updating while it shows.
  - **Restart:** after Restart Varnick, each window is back on its display with its tab.
  - **Unplug:** with display 3 unplugged its window moves to the main display, and goes back when it is plugged in again.
  - **Slice 2:** two Spaces; ⌃⌥2 hides Space 1's windows and shows Space 2's; a session on Space 1 still notifies; choosing that notice switches back; deleting Space 2 puts its tabs in the panel.

## Out of Scope

- The board, the outline, Resources or Settings in a window of their own (Further Notes).
- Tearing a tab off by dragging it out of a strip (asked for and built on 2026-12-08, in Slice 1 above).
- Other apps' windows (options 03 and 04) and macOS Spaces (option 05).
- Switching Spaces from the phone, or from a session.
- Full screen for a tab window.
- A panel per display, or the panel following the pointer's display.
- Grouping the board or search by Space.

## Further Notes

**Why recommended.** The user's first ask, "I have 3 monitors, it would be awesome if i can utilize all", is met by slice 1 alone, with no macOS risk: every call it makes is public AppKit on Varnick's own windows. Slice 2 gives "switch to desktops for the task at hand" for Varnick's own work. It also leaves Spaces in place for option 03 or 04 to add other apps to. Keeping the panel as the one launcher is what keeps the show/hide shortcut, pinning and Panel access's meaning of "the panel" as they are.

**Verified in the code at 997799f (before slice 1 was built; the panel's state below is as it was then):**
- The panel is one `LauncherPanel`, made once at launch. It is floating, nonactivating and on every macOS Space; it hid on losing the keyboard unless pinned, until the pin was removed (the third ask).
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
- That a window ordered out and back in shows on the active macOS Space.

**Unverified, for the builder to check first:**
- SwiftTerm's terminal view moved between windows.
- A Chromium page moved between windows.
- That a display's UUID survives an unplug and tells two identical monitors apart.

**Picked while planning:**
- a new window fills its display;
- an empty window stays open (replaced by the seventh ask for a window ⌘⇧N made: it closes with the launcher while nothing is in it);
- Close window and deleting a Space move tabs to the panel;
- the panel's strip lists the panel's tabs only;
- the projects column stays the panel's;
- the move picker lists only the current Space's windows.

**Effort, a rough guess (agent time, not measured):** slice 1 about 15 to 20 hours, slice 2 about 8 to 12, each with a review and a fix round.

**A later slice, if wanted:** a tab window that shows the board, the outline or Resources in place of tabs, so one display can hold the board for good. It is the cheapest way to most of what option 02 offers.

**Open questions** are the problem's Left to decide. This option is written to each one's recommendation, and changes where the user answers otherwise.
