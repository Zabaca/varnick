# Spaces hold only Varnick's windows, a window is in one Space, and a switch orders windows out and in

Slice (a) of option 06 of `tabs-tied-to-one-window`, accepted by the user on 2026-12-08 (all four slices, built in order) after they tried a prototype of it. [ADR 0055](0055-tabs-live-in-windows-beside-the-panel-the-space-always-floats-together-and-the-launcher-and-the-board-are-overlays.md) made the panel and the tab windows one **Space**; this makes several, each with windows and tabs of its own. The user's direction is that the concept of a main window disappears. Slice (a) leaves the panel as it is, over every Space, until slice (d) makes it a window like the others; this ADR is amended at (d)'s merge.

## Decision

- **A Space is a named set of Varnick's windows, and nothing else.** Other apps' windows are not in a Space and do not switch (options 03 to 05 of the problem stay on record). A Space is not a macOS Space.
- **Every tab window is in exactly one Space** (`TabSurface.space`, saved as `SavedWindow.space`), a tab in one window, a name at most 20 characters and no two equal ignoring case. A saved list of Spaces is read lossily: a Space that does not decode is skipped and never fails the saved state. The Spaces are kept in creation order, there is always at least one, and one is current. The panel is in none and shows over every Space, with its own tabs, through slice (c): the alternative, a panel per Space, would filter the panel's strip and be deleted when the panel's tabs move into a window.
- **A switch orders windows out and in** (`LauncherModel.switchSpace`, the one place the current Space changes): it closes the launcher's overlay, any picker and a tab drag as hiding does, orders out every window not in the Space switched to, orders in the Space's, and gives the keyboard to the window last keyed there, else its first, else the panel. Nothing ends; a window that is ordered out is never key, so a hidden Space's sessions raise their notices as before. The alternative, moving windows off screen as AeroSpace does, needs a free corner on every display and shows in Mission Control.
- **Showing a tab switches Space first, and nothing else does.** `activate` and `bringForward` switch when the tab's window is in another Space, so search, the board, Recent, a notice and the move picker take the user to the tab. Panel access never switches Space: a session's `show` of such a tab and a plain `find_open` refuse and say so.
- **The rules are pure** (`Spaces`, `Packages/VarnickPeer`, checked by `make check-windows`): the switch's out, in and keyboard, a closed window's heir (the previous window of its Space in ⌘` order, the next if it was the first, the panel only from the Space's last window), the `:` list's rows (exact name, starts with, contains, then New Space), names, the display of a new Space's window, and the fallbacks when saved state is read.
- **The keys are ⌃⌥1 to ⌃⌥9**, nine global shortcuts, each rebindable, yielding its default to a key the user already bound. A key is registered only while there are two or more Spaces and its Space exists, so a user with one Space loses no key to Varnick, and a key with no Space behind it stays with the app that has it. This was decided on 2026-12-08 by the session coordinating the work, on the user's behalf and not in their words (the first build registered ⌃⌥1 at launch); the user may reverse it. The keys wait while the Restart or Quit card is up, as ⌘` does, and a switch also cancels a pane drag. The menu bar menu lists the Spaces, and `:` in the launcher lists, switches and makes them.
- **`:` is the Spaces list only when what follows could be a Space's name** (`Spaces.isQuery`): one line of at most 20 characters that does not begin with whitespace, punctuation or a symbol. A pasted `::before`, `:root {…}` or `:)`, `: foo` and anything longer or on several lines stay prompts. Also decided on 2026-12-08 by the coordinating session on the user's behalf; the user may reverse it.


## Considered Options

- **Registering ⌃⌥1 from the first launch** (the first build): took the key from every other app, and from Varnick's own terminals, for a user who never makes a second Space. Replaced above.
- **Slice 2 of option 01, Spaces over a panel that belongs to none, with Settings › Spaces:** the first design, kept on record. Superseded by the prototype the user approved.
- **Spaces as macOS Spaces** (option 05): not chosen; no public API reads or switches them.
- **Windows parked off screen:** not chosen, above.

## Consequences

- **Until slice (d), the panel and its tabs show in every Space.** A user who wants a tab to belong to one Space keeps it in a tab window.
- **Closing a window no longer sends its tabs to the panel** unless it was its Space's last window.
- **`:` takes over a prompt that is a colon and a short name;** one that really is, such as `:wip`, needs a leading space.
- **Going back to an earlier build ends nothing:** a slice-1 build ignores the Spaces, shows every window of every Space at once, and its first save drops them.
- **More windows exist at launch:** a hidden Space's windows are made and kept ordered out, as every restored window is.
- **Unproven by running when this was written:** a Chromium page and a terminal in a window kept ordered out while others show, answering after the switch back; AppKit leaving an ordered-out window alone when the displays change; ⌃⌥ with a digit being free of the apps the user runs.

## Amendment, 2026-12-08: the `:` list edits Spaces (slice (b))

The list renames the selected Space (⌃R), deletes it (⌘⌫) and moves the window the launcher was asked from into it (⇧↩). The keys are the prototype's and the user has not confirmed them one by one. The rules are `Spaces.rename`, `Spaces.deletion` and `Spaces.moveRefusal` (checked), and what each key does and refuses is in the guide (Spaces) and the option's "As built, slice (b)"; nothing here restates it. Three decisions need a reason:

- **A name must be one `:` can complete** (one line, not starting with punctuation or a symbol), or ⇥ would make a prompt. A Space saved with another name stays in the full `:` list and switches by ↩, the menu and the keys; typing its name narrows nothing, and ⇥ does nothing on it.
- **A session presses none of the keys,** and no key while a name is being typed; `show` and `find_open` wait for a rename to end.
- **The menu offers none of them:** the option says the menu lists, switches and makes only.

## Amendment, 2026-12-08: Settings, Resources and the cards are overlays (slice (c))

The panel's other views over a window become the overlay that the launcher and the board already use: Settings, Resources, the Restart Varnick card, the update's question and the Quit card, over the window that has the keyboard (the panel when none has). They are `OverlayContent` cases of the one overlay window, so there is still one overlay at a time and one way to close it. A card is the exception to "any other overlay replaces it": no other overlay replaces it and no Space switch or `show` closes it (`Overlays.mayOpen`, `Overlays.mayClose`, checked), because the Quit card asks whether to keep or end sessions. What ended a card before still does: its answer, a hide (both cards), and the keyboard leaving the Quit card (a notice chosen from the menu does that). The Space keys, the menu's Space items and New Space wait for a card; a switch Varnick makes itself moves a waiting Restart card or update question over the new key window. A card takes keys only while its overlay is the key window: the user decided on 2026-12-08 that other windows type normally while a Restart card or update question waits. Settings and Resources now close when the keyboard goes to another window of Varnick's, where Settings stayed in the panel. The panel is no longer resized for these views, and `coversTabs` is the board's alone. What each one does and refuses is in the guide (Spaces and windows) and where-it-breaks (Windows), and the option's "As built, slice (c)".


## Amendment, 2026-12-09: the panel becomes a window (slice (d))

The panel is gone. Its tabs are in an ordinary window of a Space, no window is special, and Varnick being shown is one fact the app keeps. This supersedes what [ADR 0055](0055-tabs-live-in-windows-beside-the-panel-the-space-always-floats-together-and-the-launcher-and-the-board-are-overlays.md) says of the panel: that a tab is in the panel or in one tab window, that the panel is always one level above the tab windows, that closing a window sends tabs to the panel, and that the panel's own search and board stand with no tab. The launcher and the board are overlays always, which ADR 0055 made them only while the panel showed a tab.

- **A Space may have no window, and then it shows the launcher over the main display.** The pure rules are `Stage` (landing, strays, what a show brings, hiding when closed, close refusal) and `Spaces.heir`'s `.refused` and `.stage`, checked by `make check-windows`. The show shortcut and the menu bar icon always have a keyboard route, so no session is left running with none; closing that launcher hides Varnick, and a card's answer decides for itself.
- **The last window of a Space closes only while it holds no tab.** The alternative, the tabs going nowhere or into a hidden window, ends or hides work; a line under the tab says why.
- **A tab nobody aimed lands in the key window of the current Space, else its first, else a new window on the main display.** A tab saved with no window, from an older file where it was in the panel, is homed once at launch into one new window of the current Space at the panel's old frame, in one function; the file's shape does not change, so an older build reading this one's file puts its tabs in its panel and ends nothing. An unreadable file is now copied aside once before a later save could replace it.
- **"Varnick is shown" is the app's own fact**, not a window's visibility. Every reader of it (notices, Presence, the board's and Resources' tickers, Panel access) reads that one.
- **The overlay is one level above the windows**, which is what the panel's extra level was for.
- **Panel access says "Varnick".** `show` has no `view`: the search and the board take the keyboard, so a session may not open them (`!kanban` is refused to a session too). `keys` types into the window or overlay that has the keyboard. The tool keeps its name `panel`, which is a name outside the app.
- **Left in place on purpose:** `Spaces.Place.panel`, `Heir.panel` and the `panelExists` parameters stay in the pure rules, which the app calls with `false`, so a rule and its cases are not rewritten for a name; `panelDidShow` and the update's `panelHidden` answer keep their names.

What each part does and refuses is in the guide (Spaces and windows), where-it-breaks (Windows) and the option's "As built (d)".

## Amendment, 2026-12-09: ⌘[ and ⌘] step through the Spaces

The user asked for ⌘[ and ⌘] to switch Spaces. Two more actions, Previous Space and Next Space, go to the Space before and after the current one in list order and wrap (`Spaces.neighbour`, checked). Unlike the nine digits they are in-app shortcuts, taken by the key monitor while a Varnick window or overlay has the keyboard, as ⌘` is; a system-wide ⌘[ would have taken the key from every app. That they are in-app only, not system-wide like the digits, was also decided on the user's behalf, not in their words. Decisions that need a reason:

- **They are taken only while there are two or more Spaces,** as the digits are registered only then: with one Space the key reaches the pane, as if unbound. With two or more it is Varnick's, which means a page or a program in a pane no longer gets ⌘[ and ⌘]; the user rebinds the two actions to give them back. This is a choice made on the user's behalf from what they asked, not their words, and they may reverse it.
- **A switch is the same switch:** they go through `goToSpace` and `switchSpace(to:)`, so the keyboard returns to the Space's last window, a Restart or Quit card makes them do nothing, and a pane drag, a picker and a rename (a Space's or a tab's, cancelled as losing focus cancels it) end.
- **A session presses neither** while two or more Spaces exist (`PanelKeys.neverSent`), the same rule that refuses the registered digits.
- **The menu shows no key for them,** since they do nothing outside a window.

## Amendment, 2026-12-09: a Space with no window goes away by itself, and the `:` list has no delete key

The user tried Spaces by hand on 2026-12-09 and said: "does not work delete, deletes the text. can we have the space disappear automatically if all windwos disappear". Two changes, one the user's and one decided on their behalf:

- **A Space whose last window goes is deleted, unless it is the only Space** (the user's request). A Space with no window is deleted whenever a window leaves it (closed, or moved into another Space with ⇧↩) and at the end of every switch away from it (so the only Space, left with no window, goes when a new Space is made); the Space entered is never looked at, since a new one has no window yet. It goes by the one rule that deleted a Space before (`Spaces.deletion`, now called by `Spaces.pruning`; checked). When it was the current Space Varnick switches to the Space before it, else the next, as that rule always said, and the keyboard lands as any switch lands it. At launch a saved Space with no window is deleted the same way, and the current one, if it goes, falls to the first. The only Space stays whatever it holds, and with no window shows the launcher over the main display, as before. A new Space still opens with its blank window, so it lasts until that window is closed. This supersedes, for a Space with others, "Closing its last empty window is allowed. The Space then shows a blank stage and is not deleted" in option 06 and the "recommended no" of its open question. Only the Space just left (by a window or a switch) is looked at, never every empty Space: a Space is listed a moment before its blank window exists.
- **⌘⌫ no longer deletes a Space in the `:` list** (decided on 2026-12-09 by the session coordinating the work, on the user's behalf and not in their words; the user may reverse it). The search field edits text with ⌘⌫ (delete to the start of the line), so the key never reached the list, which is what the user saw; and a Space now goes by itself, so the key has nothing left to do. In the list ⌘⌫ is plain text editing again. `Spaces.deletion` stays, since the automatic removal uses it (its count of tabs, which only a key could have used, is gone). Rename (⌃R) and move window here (⇧↩) stay; reading AppKit's standard key bindings found no editing command on ⌃R and the same one on ⇧↩ as on ↩, so neither should be swallowed the way ⌘⌫ was, but this is unverified by running.

Where each part is kept: the guide (Spaces), where-it-breaks (Windows), and a dated note on option 06.

## Amendment, 2026-12-09: the session board filters its cards by Space

The user asked for the session board to be filterable by Space, looked at a prototype of four places for the filter, and chose a list down the board's left side. The board's cards are all of the tabs' sessions, which is now more than one Space's, and finding the ones of the Space you are working in was a scan. The rule is `BoardSpaces` (`Packages/VarnickPeer`, checked by `make check-windows`); the board only draws it.

What the user chose:

- **The list:** All, a rule, each Space in order with its ⌃⌥ digit (as it is bound now) and its count of cards (a card is a tab, as the columns' counts are), a rule, then **No Space** with its count; a dot marks the current Space. Choosing a row filters all three columns (Running, Stopped, Completed), and the columns' counts follow.
- **A card's Space is the Space of the window its tab sits in.** A card with no tab in a window here (a paired Mac's or a headless host's tab that no tab here shows, an ended or Completed tab, an unopened run, a tab whose window does not resolve) is in **No Space**, the wording the user accepted. A tab of another machine that is open here in a window of this Mac has that window's Space.
- **Under All each card that has a Space carries a chip with its name beside its project pill;** with one Space chosen there is no chip.

What follows was decided by the lead session coordinating the work (its brief to the builder), on the user's behalf and not in their words; the user may reverse any of it:

- **The board opens on the current Space each time it is opened.** The choice is not remembered between openings.
- **The list shows only while there are two or more Spaces,** and only on the Sessions tab; with one Space the board is as it was, and Runs is unchanged.
- **⌘[ and ⌘] step the filter while the board's Sessions tab is up,** up and down the list All, the Spaces, No Space, wrapping, and **do not switch Space** there (they still do on Runs, over the launcher and Settings, and in a window). With one Space they are not taken by the board, so they are the Space switch's, as before. The arrows keep moving between cards; the board's hint shows only ⌘[ ⌘] (the lead's call: the prototype's "↑ ↓" hint was wrong for the real board).
- **A selected card that the filter hides** hands the selection on as a card leaving the board does (`SessionBoard.neighbour`): the next card in its column that shows, else the one before it, else the first card that shows.
- **Opening a card keeps what it did,** including the Space switch `activate` makes for a tab on another Space.
- **A Space deleted or renamed while the board is up:** the list follows (it keeps the Space by id, so a rename changes only its row and chips), and a filter on a deleted Space falls back to All.
- **A step onto a row with no cards, then onto one with cards, selects the first card that shows** (the board's opening rule), so ↩, D and R are never left with nothing selected.

Decided by the builder, not in the lead's brief (the brief said to say what the board shows only where Panel access already reports board state, and to add no power):

- **Panel access:** `board_read` still lists every card, so a session finds the ids of sessions the user's filter hides (they are what `send` and `pane_read` take); its first line says what the list shows while the board is up. The builder proposed this and the lead accepted it at review; that no power is added was the lead's brief. `panel` naming the filter with the board is the builder's alone. The Space of a card is not reported.
- **The board reads the Spaces afresh at ⌘[ and ⌘]** and at each tick, so a Space made or deleted between ticks does not make a key switch Space instead of stepping the list.

## Amendment, 2026-12-10: a tab window's strip says its Space

The user asked: "in the top bar where we show #launchy and @agents can we also add :space so i can tell which space i'm in". A tab window's header now ends in a `:name` badge, a `WordBadge` after the `#project` and `@agent` ones. The word is `Spaces.stripWord` (`Packages/VarnickPeer`, checked by `make check-windows`); `ClaudePane` draws it. This is the one account of the rule; the guide says what it looks like.

Decided by the lead session coordinating the work, on the user's behalf and not in their words; the user may reverse any of it:

- **The tint is the board's Space colour** (`Theme.spaceTint`, shared with the board's chip and dot), so a Space looks the same in both places.
- **It follows the window at once:** a window moved to another Space, a Space renamed and a Space deleted by auto-removal each redraw it.
- **It comes last,** so `#project @agent :space` reads in the order the user wrote it.
- **It is a label only:** no click, no menu (the neighbouring badges have none either).
- **It shows only while there are two or more Spaces,** like the ⌃⌥ digits and the board's Space list.
- **It takes room as the other badges do** (revised from the lead's first brief, which had it the first badge to go on a narrow strip and never pushing the tabs): the same `layoutPriority(1)` as `#project` and `@agent`, at most 120 pt wide, a longer name cut with a tail ellipsis so it never shrinks to a stub. A tab may therefore wrap or move into the +N chip when a second Space appears, exactly as it may when a project or agent badge appears. (A drop below some pane width was built first and removed: a tab window cannot be narrower than it, so it could never fire.)
- The stage launcher and the overlays have no strip, so nothing changes there.

Decided by the builder: `TabSurface.space` is `@Published`, since a window moved to another Space would otherwise not redraw its strip.

## Amendment, 2026-12-13: the board's list shows each Space's windows, and a card dropped on a Space or a window moves its tab there

The user asked: "i wish the space also showed windows, and so that I can drag session tabs to it and move from one space to another". Decided by the builder from the request and the model above (a window is in exactly one Space, a tab is in exactly one window), not in the user's words; the user may reverse any of it. The rules are `BoardSpaces` (`Packages/VarnickPeer`, checked by `make check-windows`).

- **Each Space lists its windows under it,** in the order they were made, named as the move picker names a window ("Window on Studio Display", a second one on the same display "Window on Studio Display 2"), each with its count of cards. A Space with no window lists none. Clicking a window filters the columns to its cards, as a Space does; a window that closes while chosen, or one of a Space that goes, falls back to All. ⌘[ and ⌘] still step the Spaces only, a window's row stepping from its Space's.
- **A card dropped on a window moves its tab into that window; dropped on a Space it goes to the window that last had the keyboard there, else the Space's first window, else a new window on the display the board is over.** It is `LauncherModel.move(_:to:)`, the move the strip's drag and the move picker make, with `showing` off: the board stays up, no Space is switched and no window comes forward. The card stays in its column; its Space chip and the list's counts follow at once. A tab already in the Space or window dropped on stays where it is.
- **No Space takes no drop:** every tab is in a window and every window in a Space, so a tab cannot leave its Space, only change it.
- **A card with no tab open on this Mac** (a paired Mac's tab that no tab here shows, an ended or Completed card) is refused, with the reason said under the list. A tab of another Mac (or the phone) that is open here in a window of this Mac moves like any other: which window shows it is this Mac's own arrangement, and the app refuses nothing of the kind in the move picker (only a pane's move into or out of such a tab is refused).

## Amendment, 2026-12-17: the board's list can be reordered by dragging a Space's row

The user asked: "for the Varnick session board, I wish I can reorder by spaces". Decided by the builder from the request, not in the user's words; the user may reverse any of it. The rule is `Spaces.moving` (`Packages/VarnickPeer`, checked by `make check-windows`).

- **A Space's row dragged onto another Space's row takes that row's place,** the ones between shifting by one; dropped on one of another Space's window rows it counts as dropped on that window's Space. All, No Space and a window's row cannot be dragged, and dropping on All or No Space does nothing.
- **The order is the Spaces' order everywhere:** the list's rows and digit hints, ⌃⌥ digits, ⌘[ and ⌘], the `:` list and the saved list (`LauncherModel.moveSpace` saves at once). Windows, tabs and the current Space do not change.
- **A dragged Space carries `space:` and its id,** a card its bare id, so a Space dropped on a card's target (a row's tab move, the Completed column) is refused and a card dropped on a row is never read as a Space.

