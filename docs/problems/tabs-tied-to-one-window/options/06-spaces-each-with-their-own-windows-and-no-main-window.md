---
problem: tabs-tied-to-one-window
title: Spaces, each with its own windows and tabs, and no main window
summary: Option 01's slice 2, rewritten from the user's prototype of 2026-12-08. A Space is a named set of Varnick windows. Every window is in exactly one Space and holds its own tabs. Switching Space orders one set of windows out and another in, and every session runs on. ⌃⌥1 to ⌃⌥9, the menu bar menu and a new `:` list in the launcher switch Spaces and make new ones. A new Space opens with one blank window. In the end there is no main window. The panel becomes a window like the others, and what only the panel shows today (Settings, the outline, Resources, the cards) comes up as overlays over the window that has the keyboard. Four slices, each shippable. (a) Spaces of tab windows, with the panel still over every Space. (b) The `:` list's keys to rename, delete and move a window. (c) The panel's views become overlays. (d) The panel becomes a window. Only Varnick's windows switch.
status: shipped
---

Accepted by the user on 2026-12-08, all four slices, to be built in order without a check-in between them ("just do all slices i will review when all done"). The panel staying over every Space until the last slice is therefore taken as acceptable.

**What the user said (2026-12-08).** They looked at the Scratch prototype of slice 2 and said these things. Each Space "has its own tabs, i think the concept around a main window disappears". A new Space should "show a blank window to create new windows in". Spaces hold only Varnick's windows, no other apps. A new `:` prefix in the launcher searches and selects Spaces. Then: "ok i'm good with this. let's start building the space now".

This option is the spec for that direction. If accepted, it replaces option 01's slice 2, which stays on record as the first design. Option 01's slice 1 and its "As built" asks are the base this builds on, and they are not repeated here. ADR 0055 records slice 1.

**Marks used below:**
- **(prototype default):** the prototype's behaviour on a point its Open questions card left open. The user approved the prototype as a whole, not each of these points. The list is in Further Notes.
- **(picked):** chosen while planning to match what Varnick already does. The reason is given.

## Solution

### The model

**Space → window → tab → pane.**
- A Space has an id, a name and its windows.
  - A name is at most 20 characters, and no two names may be equal ignoring case.
  - The Spaces are kept in creation order. ⌃⌥n goes to the nth.
- Every window is in exactly one Space. A tab is in one window, as now.
- There is always at least one Space, and always a current one.
- Windows are named by their display, as now. If windows ever get numbers, there is one count across all Spaces (prototype default).

**The panel's place, slice by slice.**
- In (a) to (c) the panel is in no Space. It shows over every Space with its own tabs, exactly as today's one Space has it, and it is still the launcher's fallback and the home of Settings, the outline, Resources and the cards.
- In (d) the panel is gone. Its tabs move into a window of the current Space, and every window is equal.

### Showing, hiding and switching

**Show and hide.**
- The show/hide shortcut shows the current Space: the Space last used, every window where it was, and the keyboard back where it was in that Space (prototype default).
- Hiding hides every window, as now. Nothing ends.

**Switching Space.**
- A switch first closes the launcher's overlay, the board's overlay, any picker and any tab drag, as hiding does. Closing the overlay discards a window ⌘⇧N made with nothing in it, as any close does (option 01, the seventh ask).
- It orders out the current Space's windows and orders in the new Space's windows on their displays.
- The keyboard goes to the window last keyed in the new Space. Failing that, it goes to that Space's first window in creation order. Failing that, it goes to the panel in (a) to (c), and to no window in (d), which leaves a blank stage.
- Nothing ends. The hidden Spaces' sessions run on, raise their notices, and stay in the board, search, Recent and the phone.

**What switches Space:**
- **⌃⌥1 to ⌃⌥9,** the Spaces in their order, all rebindable.
  - Each key is registered only while its Space exists, so a key with no Space behind it stays with the app that has it.
  - Pressed while Varnick is hidden, the key shows Varnick on that Space.
  - The current Space's key brings its windows forward (picked: option 01's slice 2 said so).
- **The menu bar menu** lists the Spaces with the current one checked, and has a New Space item.
- **The launcher's `:` list** (below).
- **Showing a tab that lives in another Space:** search, the board, Recent and a notice switch Space first, then show the tab where it is (prototype default, and the problem's Left to decide 5).
- **Moving a tab to a window of another Space:** the user follows the tab there (prototype default).

**A new Space.**
- It is made and switched to at once, and starts with one blank window (prototype default). The window:
  - fills the display of the window the launcher was asked from, else the key window's display, else the main display;
  - has the keyboard and the empty window's hint lines;
  - is saved like any window.
- Its name is what was typed after `:`. From the menu it is "Space n", with the lowest n not taken (picked).

**A Space with no window.**
- Closing its last empty window is allowed. The Space then shows a blank stage and is not deleted (prototype default).
- In (a) to (c) the panel is still there. In (d), ⌘N and ⌘⇧N open the launcher over the main display, and Start makes a window filling that display (prototype default).

**Closing a window ends nothing.**
- Its tabs go to the previous window of its Space in ⌘` order, or to the next one if it was the first (prototype default). The first moved tab is shown there, and the keyboard follows if the closed window had it.
- When the last window of a Space holds tabs:
  - in (a) to (c) its tabs go into the panel, as today;
  - in (d) closing it is refused, and a line says why (prototype default).
- This replaces today's rule that a closed window's tabs always go into the panel. Close tab window's title in Settings › Shortcuts changes with it.

### The launcher's `:` list

**What it lists.**
- A query that starts with `:` lists Spaces, as `?` searches and `!` lists commands. This works in the panel's own search and in the launcher's overlay alike.
- Each row shows a Space's name, how many windows and tabs it holds, and on which displays. The current Space is marked.
- The empty launcher's prefix hints gain ": Spaces".

**How rows match the text after `:`.** The order is:
1. the exact name, ignoring case;
2. names that start with the text;
3. names that contain it;
4. a last row, "New Space ‘text’", whenever no name matches the text exactly, ignoring case. The name is cut to 20 characters.

The prototype ranks by starts-with, then contains. Putting the exact name first copies the `!` list's ranking, so the two lists rank alike. It changes the order only when one name is the start of another (picked).

**Its keys in (a):**
- **↩** switches to the selected Space and closes the launcher. On the current Space it only closes the launcher. On the New row it makes that Space and switches to it.
- **⇥** completes the text to `:` and the selected Space's name.
- **Esc:** the first press clears back to the plain prompt and the second closes (prototype default). Today Esc closes `?` and `!` at once.

**Its keys in (b), all prototype defaults:**
- **⌃R** renames the selected Space inline. ↩ saves and Esc cancels. An empty name, or one another Space already has (ignoring case), is refused with a line.
- **⌘⌫** deletes the selected Space.
  - It is allowed only when the Space holds no tab. Its blank windows close with it.
  - The last Space stays.
  - Deleting the current Space switches to the previous one, else the next.
  - When deleting is refused, the row says why.
- **⇧↩** moves the window the launcher was asked from, with all its tabs, into the selected Space, and the user follows it there.
  - It is refused for a window ⌘⇧N just made that holds no tab yet, and for a window already in that Space.
  - The Space left keeps its keyboard on its frontmost remaining window.

The prototype's own Spaces implementation shows how the match and the New row are decided:

```js
const q = (text || "").slice(1).trim().toLowerCase();
const hit = q ? [...all.filter((d) => d.name.toLowerCase().startsWith(q)),
                 ...all.filter((d) => !d.name.toLowerCase().startsWith(q) && d.name.toLowerCase().includes(q))] : all.slice();
if (raw && !all.some((d) => d.name.toLowerCase() === q)) rows.push({ type: "new", name: raw.slice(0, 20) });
```

### Interactions

**Moving between windows.** ⌘`, ⌘⇧` and ⌘⇧H/J/K/L reach only the current Space's windows, plus the panel until (d).
- The order is creation order within the Space (prototype default).
- In (a) to (c) the panel comes first, as today.

**Dragging a tab** reaches only the current Space's strips and displays. Another Space is reached with the move picker.

**The move picker (⌘⌥N)** offers, in this order:
1. a new window on each display (in the current Space);
2. this Space's other windows;
3. the panel (until (d));
4. every other Space's windows, each labelled "Space ‹name› · Window on ‹display› · showing ‹tab›".

Choosing a window in another Space moves the tab and switches Space to follow it (prototype default).

**⌘⇧N** opens a new window in the current Space, as now.

**Move pane (⌘⌥⇧N),** from `panes-cant-leave-their-tab`. Its targets are the current Space's tabs and windows, plus the panel until (d). Its accepted option already says so.

**Tabs opened by something other than the user:**
- **`tab_open`** adds its tab to the opener's window, not shown (prototype default). If that window is in a hidden Space, the tab waits there; the code already does this.
- **`pane_open`** is unchanged. Its reply "there when the user opens the tab" already holds for a window that isn't visible.
- **A paired Mac's tab opened from the launcher** lands in the window the launcher was asked from and is shown. In (d), with no window, a window is made on the main display for it (prototype default).
- **Tabs nobody aimed:** a session this Mac starts for another Mac, an automation's run, the voice session's tab, Messages' check tab, and a transcript. In (a) to (c) they land in the panel, as today. In (d) they land in the current Space's key window, else its first window, else a new window on the main display. Each is shown only where it is shown today (picked).

**Notices.**
- The rule is unchanged: a pane is "on screen" when it is the key window's focused pane. A window that is ordered out is never key, so a hidden Space's sessions always raise their notices.
- Choosing a notice switches to the Space of its pane's window.

**Panel access.**
- `panel` names the current Space, and lists each window with its Space.
- `show` of a tab in another Space refuses: "That tab is on the Space ‹name›, which isn't showing: ask the user".
- `find_open` with no place refuses the same way for a tab in another Space (picked: it is Return in the launcher on a session's behalf, and a session never switches Space).
- No tool switches Space.

**Displays.** A hidden Space's windows follow the same display rule while hidden. When a display goes, they move to the main display. When their Space is switched in, they show where the rule puts them now, and they go back when their display returns.

**The phone page** doesn't change. Windows and Spaces are this Mac's arrangement alone.

### The main window going away

Everything that lives in the panel or assumes it, what it becomes, and in which slice.

| Today, in or about the panel | Becomes | Slice |
|---|---|---|
| The panel's own search, with the first-run hint under a bare search | The launcher's overlay over the key window, or over the main display when the Space has no window. The first-run hint goes under it there. | d |
| The show shortcut with no window | The launcher's overlay over the main display. Closing it with no window hides Varnick. | d |
| The board in the panel (when the panel shows no tab) | Always the board's overlay, as it already is from a tab window | d |
| Settings (⌘,, the menu's Settings, a notice that opens a Settings section, the folder picker giving the keyboard back) | An overlay over the key window, or over the main display. It keeps its size today and is cut to the display. | c |
| The outline (⌘⇧Y) and Resources (⌘⇧M), and the tickers that run while the panel is visible | Overlays, one at a time. The tickers run while their overlay is up. | c |
| The Restart, Quit and update cards, which raise the panel | A card overlay centred on the key window, or on the main display. A card answered No hides Varnick again if Varnick was hidden before, as now. | c |
| The quick-exit retry: only in the panel, with the prompt back in the panel's search. A tab window's quick exit leaves it empty. | The launcher's overlay over the window the pane was in, with the prompt and the error. Tab windows gain the retry. | c |
| Panel access: `panel`'s "Panel: visible, key" line, `show`'s view names, `keys` needing the panel key, `find_open` needing the panel visible, the busy checks | (a): the Space lines and refusals above. (c): the views are named as overlays. (d): "Varnick: shown or hidden, Space ‹name›, key window …". `keys` types into the key window or the overlay. `show` and `find_open` check that Varnick is shown. | a, c, d |
| `ScreenReader.panel()`, used by Hey Varnick's "what's this?" and the look tool | No change. It already counts any key Varnick window. | — |
| Voice mode and Hey Varnick: the voice session's tab, and Settings' Show button | The tab follows the landing rule for tabs nobody aimed. The button opens the tab where it is. | d |
| The phone page | No change | — |
| Tabs this Mac hosts for a paired Mac, which land in the panel | The landing rule for tabs nobody aimed | d |
| A notice's pane in the panel, and the menu's fallback to the panel | Shown where its window is | d |
| The menu bar icon | (a): the Spaces items. (c): Settings, Restart, Quit and the update line open overlays. "Show Varnick" is unchanged. | a, c |
| "The panel is visible exactly while the Space is up": the board's and Resources' visibility checks, and the show/hide toggle reading the panel | One "Varnick is shown" state, kept by the app, which every such reader reads | d |
| The panel's frame keys and Reset position | No longer read. The panel's tabs move into a window on the panel's display, at the panel's tab frame. The keys stay in place for an older build. | d |
| Code that finds the panel by its class: a window's title, the search field's focus, a pane's window, Chromium's keep-the-keyboard, drag-out's panel frame, the phone section's visibility | The key window, the overlay, or nothing, as each reads | d |
| ⌘` going to the panel first; a closed window's tabs going to the panel | Creation order within the Space; closing is refused for a Space's last window that holds tabs | d |
| First run | The first launch makes one Space, "Space 1", with no window. The show brings up the launcher over the main display with the first-run hint. | d |

### Slices

Each slice leaves the app shippable.

- **(a) Spaces of tab windows.** Includes:
  - several Spaces, each window in one;
  - switching, and show and hide per Space;
  - ⌃⌥1 to ⌃⌥9;
  - the menu's Spaces and New Space;
  - the `:` list, with ↩, ⇥, the New row and Esc;
  - a new Space's blank window;
  - the new close-window rule;
  - the move picker reaching other Spaces;
  - Move pane limited to the current Space;
  - Panel access's lines and refusals;
  - saved state.

  The panel stays over every Space, unchanged.
- **(b) The `:` list's editing keys:** rename (⌃R), delete when empty (⌘⌫), and move the window here (⇧↩). These are the keys the prototype marked unsettled (Further Notes, item 12), so the user tries (a) before they are fixed.
- **(c) The panel's views become overlays:** Settings, the outline, Resources, the cards and the quick-exit retry, one at a time, over the key window or the main display. The panel still exists, so this ships alone.
- **(d) The panel becomes a window.** Its tabs move into a window of the current Space, and the panel class goes. The (d) rows of the table above are this slice. Also: the no-window state, the landing rule for tabs nobody aimed, the "Varnick is shown" state, and Panel access saying "Varnick" where it said "the panel".

**Order: a → b → c → d.** (a) gives the user Spaces first, which is what they asked to start on. (c) must come before (d), because (d) removes the place Settings and the cards live.

**Is a step where the panel follows you needed, or throwaway?**
- **Keeping the panel over every Space in (a) to (c) is needed, and costs nothing.** It is today's panel left alone. Today, "the panel is visible" stands for "Varnick is up" in the show/hide toggle, the window cycle and the tickers, and Settings, the cards and the launcher's fallback all live in the panel. If (a) made the panel a member of one Space, every one of those would break in the other Spaces. Fixing them is slices (c) and (d).
- **Giving each Space its own panel tabs is throwaway, so it is left out.** It would filter the panel's strip by Space, then be deleted when (d) moves the panel's tabs into a window.
- **The cost:** until (d), the panel and its tabs show in every Space. A user who wants a tab to belong to one Space keeps it in a tab window.

**The first slice, sized for one builder pass,** is (a). It is roughly as large as slice 1 was (Further Notes). Build it on a branch from `main` after `no-projects-column` and `move-pane` have merged. Both change the window code, the app delegate and the model, and `move-pane` adds the Move pane picker that (a) limits to the current Space.

## Trade-offs

- **The user's direction is met at (d), not at (a).** Until then the panel floats over every Space with tabs shared by all of them. Doing (c) and (d) first would delay Spaces by about twice the work.
- **Closing a window no longer sends its tabs to the panel.** From (a), they stay in the window's Space. Someone used to finding them in the panel finds them in the previous window instead.
- **Global keys.** ⌃⌥ with a digit is taken from every app, but only for Spaces that exist. Each key is rebindable, and its default yields to a key the user already bound.
- **`:` takes over prompts that start with ":".** A prompt that really begins with a colon needs a leading space.
- **Only Varnick's windows switch.** Other apps are options 03 to 05.
- **Going back to an earlier build ends nothing:**
  - A slice-1 build ignores the Spaces. Its launch shows every window of every Space at once, and its first save drops the Spaces.
  - After (d), the panel's former tabs are in a window, which a slice-1 build shows as a tab window.
  - A build before slice 1 puts every tab in the panel.
- **More windows exist at launch.** Hidden Spaces' windows are made at launch and kept ordered out, as every restored window is made today.

## User Stories

1. As the user, I want named Spaces of Varnick windows, so each piece of work has its own windows and tabs.
2. As the user, I want ⌃⌥1 to ⌃⌥9 to switch Space from anywhere, with every session running on.
3. As the user, I want to type `:` in the launcher to find, switch to and make Spaces.
4. As the user, I want a new Space to open with a blank window I can start sessions in.
5. As the user, I want a tab found by search, the board or a notice to take me to its Space.
6. As the user, I want the move picker to send a tab to a window of another Space and take me with it.
7. As the user, I want to close a window without its tabs leaving the Space.
8. As the user, I want to rename a Space, delete an empty one, and move a window to another Space from the `:` list.
9. As the user, I want Settings, the outline, Resources and the cards to come up over the window I'm in.
10. As the user, I want no main window: every window is equal, and Varnick works with none open.
11. As the user, I want my Spaces, their windows and the current Space back after a restart.
12. As a Claude session, I want `tab_open` to put my tab in my window, whichever Space it is in, and `show` to tell me when a tab is on a Space the user isn't on.

## Implementation Decisions

**The rules are pure and checked.** The Spaces rules live in the peer package beside the tab-window rules (`TabWindowPlacement`, `WindowFocus`, `WindowTabs`), over ids and made-up displays, with no AppKit. They decide:
- what a switch orders out and in, and who gets the keyboard;
- a closed window's heir, and whether closing is refused;
- whether a delete, a rename or a move-here is allowed, and why not;
- the `:` rows;
- the display for a new Space's window;
- which Space each ⌃⌥ index goes to;
- the fallbacks when decoding saved state.

The app only orders windows, keys them and draws.

**The model.**
- Each `TabSurface` of a tab window carries its Space. The panel's carries none through (c).
- The model keeps the Spaces, the current Space, and the window last keyed per Space. The last of these replaces the single `lastKeyed` the show and hide use today.

**Switching and showing.**
- `bringToFront` orders the current Space's windows in. Today it orders every tab window front.
- `orderOutSpace` still orders every window out.
- A new switch path orders out the old Space's windows, orders in the new Space's, and keys the right window.

**Showing a tab.**
- `activate` and `bringForward` switch Space first when the tab's window is in another Space. Nothing else switches Space.
- `activate` stays the one way to show a tab (where-it-breaks, Windows).

**What is already per Space.** The code needs no change for these, because a window that is ordered out is neither visible nor key, and each of them reads windows that are visible or key: the ⌘` cycle, the crossing focus keys, drag-out's targets, the notice rule, Presence, and the following of another machine's tab.

**Close window** uses the heir rule. The empty window's ⌘W closes it as now, and the keyboard goes to the heir.

**The move picker.**
- It labels another Space's window by the display it is meant for. A window that is ordered out may report no screen.
- Move pane's picker drops tabs and windows that are not in the current Space.

**The Space keys.**
- They are nine global `ShortcutAction`s, "Go to Space 1" to "Go to Space 9", in a Spaces group in Settings › Shortcuts.
- Each yields its default to a key the user already bound.
- Their hot-key ids come after the four in use.
- They are registered only for Spaces that exist, and registered again when a Space is made or deleted.

**The menu.** The Spaces items are tagged and rebuilt as the menu opens, as the notice items are.

**The launcher.**
- `:` is a new launcher mode beside `?` and `!`. Its rows, selection and ↩ copy the `!` list's.
- The compiler lists every exhaustive switch over the mode that must handle it, Panel access's description of the mode included.

**State and persistence.**
- **`sessions.json` gains three optional parts:**
  - a window's Space (`SavedWindow.space`);
  - the Spaces, as id and name, in order (`State.spaces`);
  - the current Space (`State.currentSpace`).

  The list of Spaces is saved apart from the windows, so a Space with no window is kept.
- **Decoding fallbacks:**
  - no Spaces saved: one Space, "Space 1", holds every window and is current;
  - a window with no Space, or one naming an unknown Space: the current Space, so nothing is hidden by surprise;
  - no current Space, or an unknown one: the first.
- **What is not saved:** the window last keyed per Space (picked: today's last-keyed window isn't saved either). After a restart, each Space's keyboard goes to its first window.
- **Saved on every change**, a switch included.
- **UserDefaults:** no new key. (d) stops reading the panel's two frame keys and leaves them in place.

**Docs updated with each slice's code:**
- CONTEXT.md: Space becomes several, each window in one. At (d), Panel is retired.
- where-it-breaks.md, Windows: "any visible window" now means the current Space's, and `activate` switches Space.
- The guide's Windows section. Its last line says Spaces aren't built.
- An ADR at (a)'s merge: Spaces hold only Varnick's windows, a window is in one Space, and a switch orders windows out. Amended at (d)'s merge for the end of the main window.

## Testing Decisions

- **`make check-windows` gains the Spaces rules.** There is no test target, so the pure rules are checked there, as slice 1's are. The cases:
  - a switch's out, in and keyboard, with a last-keyed window, without one, and with an empty Space;
  - a closed window's heir: previous, next, the panel through (c), refused in (d), and an empty last window allowed;
  - delete refused with tabs, and refused for the last Space; deleting the current Space goes to the previous Space, else the next;
  - rename refused when empty, and refused for a duplicate in another case;
  - move-here refused for a new unsaved window, and refused for one already there;
  - the `:` rows: exact first, starts-with, contains, the New row only without an exact match in any case, and the 20-character cut;
  - the new Space's display: the asking window's, then the key window's, then the main display;
  - the ⌃⌥ index past the last Space;
  - the decoding fallbacks.
- **Build:** `make build`, and every `make check-*` target.
- **The user runs every hand check.** A builder doesn't switch Spaces, open windows or press keys on the user's screen, and doesn't restart Varnick unless asked.
- **By hand after a restart, for (a), with two or three displays:**
  - Make a Space from `:`. A blank window fills the display, with the keyboard.
  - Start a session in it.
  - ⌃⌥1 and back. Each Space's windows come and go, the keyboard returns where it was, and the panel stays over both. Hide and show come back on the same Space.
  - A Chromium page and a terminal in a hidden Space's window draw at their size and answer after the switch back. Hide and show already order these windows out and in, so this is the same path held longer.
  - A session in a hidden Space asks a question. Its notice is raised, and choosing it switches back to that pane.
  - Search and the board open a tab of the other Space and switch to it.
  - ⌘⌥N moves a tab to the other Space's window and follows it. A drag can't reach that window.
  - Close a window that holds tabs. They go to the previous window of the Space.
  - Restart Varnick. The Spaces, their windows and the current Space come back.
  - Unplug a display that holds a hidden Space's window, switch to that Space, then plug the display back in.
  - ⌃⌥5 with two Spaces reaches the app behind.
- **Spike: none needed before (a).** Hide and show already order every tab window out and back in, so the one new risk is a window staying ordered out while others show, which the hand checks above cover.

## Out of Scope

- Other apps' windows (options 03 and 04, rejected) and macOS Spaces (option 05).
- `:name` inside a new-session prompt (prototype card item 16, open).
- A Space pill on search and board results, and ranking the current Space first (prototype card item 17, open).
- Reordering Spaces: their order is creation order.
- Fuzzy matching of Space names.
- A Space picker when Varnick is shown.
- Switching Space from the phone, or from a session.
- Each Space keeping its own panel tabs (the throwaway step above).
- More than nine Space keys.

## Further Notes

**Why a new option and not option 01's slice 2 rewritten in place.**
- Option 01 is in-progress, with slice 1 shipped and recorded in ADR 0055 and in its "As built" asks.
- Its trade-offs, user stories and Further Notes argue for the panel staying the one launcher. The problem's Left to decide 3 and option 02 compare against that.
- The user's direction removes the panel, so rewriting slice 2 in place would leave option 01 arguing against its own second half.
- Option 01 now points here from its slice 2. Its status is the user's.

**Prototype defaults, not individually confirmed.** These are the prototype's Open questions card, in its order, with where each stands here:
1. ⌘` order: creation order within the Space (Interactions).
2. A closed window's tabs go to the previous window in ⌘` order (Closing a window).
3. Closing a Space's last window is refused while it holds tabs, in (d) (Closing a window).
4. A new Space starts with one blank window. Closing the last empty window leaves a blank stage and doesn't delete the Space (A new Space; A Space with no window). Open: whether closing it should delete the Space.
5. ⌘N and ⌘⇧N with no window: the launcher over the main display (A Space with no window).
6. `tab_open` joins the opener's window. A paired Mac's tab goes where the launcher was asked from. A result in another Space switches. Open: where the opener's tab goes when its window is in a hidden Space (here: it waits there).
7. Show after a hide: the Space last used (Show and hide).
8. Moving a tab to another Space: the move picker lists other Spaces' windows and follows the tab (The move picker).
9. Settings, the outline, Resources and the board as overlays, one at a time (slice (c)). Open: their size, whether they close on Start, and whether Hey Varnick reads the key window (it already does).
10. Window numbers: one count across Spaces (The model).
11. A new Space's window: the key window's display, else the main display (A new Space).
12. The `:` list's keys: ⌃R, ⌘⌫, ⇧↩, ⇥, ↩ (slices (a) and (b)). Unsettled on the card itself.
13. Delete only when empty; the last Space stays (slice (b)).
14. Esc in two steps (The launcher's `:` list).
15. Matching: starts-with, then contains, plus the New row (here with the exact name first). Open: fuzzy matching (out of scope), and names that differ only by case (refused here).
16. `:name` in a prompt (out of scope).
17. Search results in another Space switch on open (Interactions). The pill and ranking are out of scope.

**Verified in the code** at `main` 1bfc000, and on the `move-pane` branch at 13d5190 for Move pane:
- `bringToFront` orders every tab window front.
- `orderOutSpace` orders every window out.
- `toggle` decides show or hide by the panel's visibility.
- `askMove` lists every window. `askMovePane` (move-pane branch) lists every tab and every window.
- `closeWindow` moves a closed window's tabs into the panel.
- The ⌘` cycle and drag-out's targets keep windows that are visible.
- `ScreenReader.panel()` counts any key Varnick window.
- `tab_open` adds to the opener's window, not shown.
- These all append to the panel: the host-side tabs started for a peer, automations without a target, the voice session's tab and Messages' check tab.
- The quick-exit retry runs only for a pane in the panel.
- `savedWindows` keeps empty windows except one ⌘⇧N just made.
- A restored window is made at launch and shown by the launch's show.
- The menu's notice items are rebuilt as it opens.
- The global hot keys are four, registered in one place.
- The `!` list ranks exact, then starts-with, then contains.
- Nothing in the phone page's code reads the panel.

**Inferred, not tried:**
- An ordered-out window is never key, so the notice rule and Presence need no change.
- An ordered-out window may report no screen.
- AppKit doesn't move an ordered-out window when displays change.
- Setting the frame of an ordered-out window takes effect when it is ordered in.

**Unverified:** whether ⌃⌥ with a digit is taken by apps the user runs. Each key is rebindable, and is registered only while its Space exists.

**Effort, a rough guess (agent time, not measured), each slice with a review and a fix round:**
- (a): 10 to 14 hours;
- (b): 3 to 5;
- (c): 8 to 12;
- (d): 10 to 15.

**Open questions, with recommendations:**
- **Blocks (a): the panel over every Space until (d).** It is shared by all Spaces, with its tabs. Recommended: accept it, since (a) then ships Spaces without touching the panel. The alternative is (c) and (d) first.
- **Blocks nothing yet:**
  - The keys for (b): try (a) first.
  - The size of the Settings overlay, in (c): recommended to keep today's size, cut to the display.
  - Whether closing a Space's last empty window should delete the Space: recommended no, as the prototype does.

**As built, slice (a) (2026-12-08; ADR 0058).** Where the build differs from the spec above:
- **The keys are registered only while there are two or more Spaces,** not while each one exists. The first build registered the first key at launch, taking it from every other app for a user with one Space. Decided on 2026-12-08 by the session coordinating the work, on the user's behalf, not in their words.
- **`:` is the Spaces list only when what follows could be a name:** one line of at most 20 characters, not beginning with whitespace, punctuation or a symbol; anything else is a prompt. The spec took every query that starts with a colon. Decided by the same session on the same day, on the user's behalf.
- **After a restart the keyboard goes to the panel,** as it did before Spaces. The spec says each Space's keyboard goes to its first window on the first switch; that is what a switch does, but the launch itself does not follow it.
- **The keyboard follows a closed window's tabs whenever any moved,** not only when the closed window had it. Closing a window already behaved so before Spaces (the keyboard followed the moved tab); a narrower rule is a small change if wanted.
- The keys wait while the Restart or Quit card is up, and a switch cancels a pane drag as it does a tab drag.

Where the spec was silent:
- The panel counts as a place the keyboard was last in a Space, so a switch back to a Space whose last-keyed place was the panel returns it there.
- A closed window's first moved tab (in the one order of all tabs) is shown in the heir, whether or not the heir already showed one.
- The New Space row is not offered when the name, cut to 20 characters, equals a Space's, ignoring case, so no two names can be equal through the cut.
- ↩ on the current Space in the panel's own search closes it as esc does (hides Varnick); over an overlay it closes the overlay.
- A hidden Space's window is labelled in the move picker, and in what a session sees of the panel, by the display it wants, since an ordered-out window may report none.
- A saved list of Spaces is read lossily: a Space that does not decode is skipped and never fails the saved state.

**As built, slice (b) (2026-12-08; ADR 0058).** The keys are the prototype's and the user has not confirmed them one by one, so they may move. As the spec says, with these choices where it was silent:
- **Differs from the spec:** a refused key's reason shows in the footer line under the list, not on the row. The line also names the selected row's keys and dims those that can't act, until the selection or the query changes.
- **Differs from the spec:** ⇧↩ asked from the panel is refused ("Ask from a tab window"), since the panel is in no Space; the spec only names a ⌘⇧N window with no tab and a window already there.
- A name must be one line that does not start with punctuation or a symbol, or `:` could not complete it. A Space saved with another name stays in the full list and switches, and ⇥ does nothing on it.
- A row counts every tab in its Space's windows, hidden runs included, as delete does.
- Delete counts every tab in the Space's windows, hidden runs included, and its message gives the count. Deleting the current Space switches first, which closes the launcher; deleting another leaves the list up.
- A rename that changes only the case of the Space's own name is allowed.
- Rename is a field in the row; while it is up every key is the field's, and a session may press none (Panel access refuses them, as it refuses the three keys at any time).
- The Space left by a move keeps its keyboard on its frontmost remaining window, else the panel when it has none.
- The menu gets no rename, delete or move item: the spec lists none.
- Not built: nothing of (b) is left out. Unverified by running: that the keys reach the field (⌘⌫ may be taken by text editing) and the row field's focus.

**As built, slice (c) (2026-12-08; ADR 0058).** The panel's views are overlays over the window that has the keyboard. Where the build differs from the spec above, and what it chose where the spec was silent:
- **Differs from the spec:** a session may not `show command=resources`, nor press ↩ on its row: the overlay takes the keyboard and Varnick's activation, which a background call must not. `show` and the board's tools also refuse while Resources is up, as they do for Settings.
- **Differs from the spec:** with no key window the overlay goes over the panel, not over the main display; that waits for (d), which removes the panel.
- **Differs from the main build:** Settings and Resources close when the keyboard goes to another window of Varnick's (Settings stayed in the panel before). ⌘W in Settings closes it.
- A card is closed by its answer, not by another overlay or a Space switch: the launcher, the board, Settings and Resources do not open while one is asked (a beep), and the Space keys, the menu's Space items and New Space do nothing. A hide still cancels both cards, and the keyboard leaving still cancels the Quit card, including a notice chosen from the menu. A switch Varnick makes itself moves a waiting Restart card or update question over the new key window.
- A card takes keys only while its own window has the keyboard (the user's call, 2026-12-08): the other windows type normally while a Restart card or update question waits.
- The quick-exit retry puts the launcher back over a window the person is in, with the prompt and the line saying why; a pane in the panel still uses the panel's own search. From a window they are not in, or while a card is asked, the window is left as it was.
- A card answered No that leaves Varnick up gives the keyboard back to the window it was asked over while that is in the current Space, else the panel.
- Not built: nothing of (c) is left out. The panel keeps the board with no tab and everything else until (d).
- Unverified by running (no one ran the app): that the overlay is key whenever a card is asked, including with Varnick hidden, with the keyboard in another app and with no window; that a card asked over Settings, the launcher or the board survives it; that Settings' fields take the keyboard and shortcut recording works in the non-activating window; that Settings, taller than a small display, is cut and scrolls; that Resources' sampling starts and stops with the overlay; that ⌘, toggles and esc closes; that the Quit card cancels on a click in another app and not otherwise; that Sparkle's question comes up over a window and follows a Space switch.

**As built, slice (d) (2026-12-09; ADR 0058).** The panel is gone: its tabs are in an ordinary window of a Space and no window is special. Where the build differs from the spec above, and what it chose where the spec was silent:
- **First, a carried-over fix:** a Chromium page made while the Quit card, the update question or the launcher is up hands the keyboard back, so it no longer cancels the card or closes the overlay.
- **Differs from the spec:** a Space with no window shows the launcher over the main display, as the spec's table says, but there is no separate blank "stage" view: closing that launcher with esc, or any other way that does not start something, hides Varnick, and the show shortcut or the menu bar icon brings the launcher back. A card's answer decides for itself, as before.
- **Differs from the spec:** a session may not open the search or the board with `show` (they take the keyboard), and `!kanban` is refused to a session. `show` is for a pane or a command that opens a tab.
- **Differs from the spec:** ⌘⇧N with no window open puts the launcher over the main display and makes no window until a tab is started; ⌘N does the same.
- **The migration** is one function at launch. Tabs an older file left in no window go together into one new window of the current Space, at the frame the panel's tab view last had (its old placement keys are read and no longer written), and none is dropped. An older build opening a file this one wrote puts every tab in its panel and ends nothing. The file's shape did not change. One addition: a file that cannot be read is copied aside once before a later save could replace it.
- **A tab nobody aimed** (a paired Mac's tab, a reopened tab; a session's `tab_open` is aimed at its opener's window, as the spec asks, wherever that is) lands in the window it was aimed at, else the key window of the current Space, else the Space's first window, else a new window on the main display. A run nobody has opened has no window until it is shown. A window made for such a tab comes in front only while Varnick is the active app, so it never lands over the app you are in.
- **Closing the last window of a Space** is refused while it holds a tab, with a five-second line under the tab saying why; an empty one closes, and Varnick hides when the Space is left with no window. The spec said "refused"; the line is the choice.
- **The overlay is one level above the windows**, which is what the panel's extra level did. "Varnick is shown" is one fact the app keeps, and every reader of it reads that.
- **Panel access** says "Varnick", names the key window and the main display where it said the panel, and the `panel` tool keeps its name. The first-run line is now "⌃Space shows and hides Varnick from any app. The Varnick icon in the menu bar opens it too."
- **Voice mode, the phone page and the menu bar:** the phone page is unchanged. The voice session's tab and Settings' Show button follow the landing rule and the tab's own window; the menu bar icon's items are unchanged.
- **Not done, and why:** three of the pure rules (a closed window's heir, where the keyboard goes after a No, and the Space switch) still take a "panel exists" input and have a panel result, which the app answers with no; rewriting rules and their cases for a name alone was not worth the risk. A few internal names and many comments saying "the panel's ranking" or "the panel's search" for the launcher keep the old word.
- **Unverified by running (no one ran the app):** the whole no-window flow (show, esc, the menu bar icon, ⌘N and ⌘⇧N, starting a session from it, and a Space switch to a Space with no window); each card asked with no window and over the main display; the older-file migration with tabs in the panel, on one display and two, and with a Space other than the first current; closing a window with tabs (the line), empty (the Space's last, and not the last); a tab landing by each of the four rules; window levels with a Chromium page under the overlay; `keys` into the launcher and the board; the first-run line; that nothing shows over a hidden Space.

**By hand, slice (d) after a restart** (the user reviews all four slices together; see also the checklists of (a) to (c) above):
- Start with a file an older version saved with tabs in the panel: the tabs are together in one new window of the current Space at the panel's old place, none missing; restart again and they stay.
- Close every window: close the last window of a Space with tabs (refused, with a line), then move or end the tabs and close it (the Space shows the launcher; esc hides Varnick; the shortcut brings it back).
- With no window: ⌘N, ⌘⇧N, the show shortcut, the menu bar icon, Settings, Resources and the board each come up over the main display; start a session from the launcher: a window opens on the main display.
- Ask for Restart, the update question and Quit with no window and with Varnick hidden: each is in front of every app; Cancel hides Varnick again; Quit's keep-or-end still asks.
- From a Claude session: `panel` says "Varnick" and the key window; `tab_open` lands in the opening session's window; `show` of the search or the board is refused; `keys` types into the launcher and the board.
- Hide and show with two windows on two displays; a Chromium page under the launcher; the first-run line on a fresh launch.

**Note, 2026-12-09, after the user tried Spaces by hand (ADR 0058's amendment of that date).** Two things above no longer hold; the status stays shipped.
- **A Space with no window is deleted unless it is the only Space.** The spec and "As built" say closing a Space's last empty window leaves a blank stage and does not delete the Space (A Space with no window; item 4 of Further Notes, which recommended no). That is now true only of the last remaining Space. With others, closing its last window, moving it to another Space with ⇧↩, or any switch away from a Space with no window deletes the Space (the account is in where-it-breaks, Windows); if it was current, Varnick goes to the previous Space, else the next, as deleting did. Saved Spaces with no window are deleted at launch. The user's words: "can we have the space disappear automatically if all windwos disappear".
- **⌘⌫ is not a key of the `:` list** (decided on the user's behalf): the field edits text with it, so it never reached the list ("does not work delete, deletes the text"). Slice (b)'s delete key and its "Delete counts every tab..." line are gone; the rule `Spaces.deletion` stays and the automatic removal uses it. The "Unverified" line of (b) about ⌘⌫ is answered: it was taken by text editing.
- **By hand after a restart:** with two Spaces, close the current Space's only (blank) window with ⌘W: you land on the other Space with the keyboard in it, the ⌃⌥ digits are given back, and `:` lists one Space. Make a Space with `:` and ↩ on New Space: it stays until its blank window is closed. Press ⇧↩ in the `:` list for a Space from a window that is its Space's only window: the window and you move, the Space you left is gone. Restart with an empty Space saved (an older file): it is gone. Close the only Space's last window: it stays and shows the launcher; then make a new Space from there: the empty one is gone. Type in the `:` list and press ⌘⌫: it deletes the text.
