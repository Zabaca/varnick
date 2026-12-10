# Tabs live in windows beside the panel, the Space always floats together, and the launcher and the board are overlays

Slice 1 of option 01 of `tabs-tied-to-one-window`, accepted by the user on 2026-12-07 as an experiment, tried on a branch, and accepted as the behaviour on 2026-12-08. The panel was Varnick's one window; with three displays, tabs could not use them. A set of Varnick's windows with their tabs that are shown together is called a **Space**, the user's word of 2026-12-08, one level; exactly one exists today, the panel and every tab window. This ADR said "the group" until then, and its file name was renamed with it. Several Spaces and switching between them (slice 2, which called a Space a "desk") are not built, and nothing here decides them or what the panel is in them.

> The panel this decision keeps beside the tab windows was made an ordinary window in slice (d) of option 06 (2026-12-09): see the last amendment of [ADR 0058](0058-spaces-hold-only-varnicks-windows-a-window-is-in-one-space-and-a-switch-orders-windows-out-and-in.md). Where this record says a tab is "in the panel", the panel is always one level above the tab windows, or the panel's own search and board, read it as that amendment says.

## Decision

- **A tab is in the panel or in one tab window** (`CONTEXT.md`), by `ClaudeTab.windowID` (nil is the panel). A tab whose window id no window holds is the panel's. Each window has a surface (`TabSurface`) with a strip of its own and a tab shown; `LauncherModel.activate` is the one way to show a tab, so every reader of "the tab on screen" says which of three it means: the panel's, the key window's or any visible window's (where-it-breaks.md, Windows).
- **A window is placed by a wish, not a frame:** a display (its UUID, then its name when only one has it) and shares of its visible area, kept when the display goes and worked out again when the displays change. One whose display is gone waits on the main display, and goes back when its display returns. A move or a resize the system makes while the displays change is not the user's and never becomes the wish. The rule is pure and checked (`make check-windows`).
- **The Space floats and is shown and hidden as one.** The panel and every tab window are non-activating floating panels, the panel always one level above the windows so a window can never bury it. The show/hide shortcut shows and hides all of them; the keyboard going to another app hides nothing. There is no pin: the user asked to remove the pin toggle and have the Space "just be a pinned float". The Space is shown by `showSpace` and nothing else shows or hides a window alone.
- **The launcher and the session board are an overlay over the window a key was pressed in:** one `SearchOverlayWindow`, a level above the panel, holding the search or the board, one at a time, with one way to close it (`closeSearchOverlay`). The search is the overlay while the panel shows a tab (⌘N, a strip's +), and always for ⌘⇧N; with no tab in the panel it is the panel's own search, aimed at the window. The board is the overlay over any tab window and over the panel while it shows a tab, and the panel's own where the panel has no tab or a full view over it. The alternative, the panel's own search or board brought up for the window, hid the panel's tabs and left the keyboard in the window the key was pressed in. Settings, the outline and Resources stayed the panel's, and the key brought the panel up with the keyboard; ADR 0058's amendment of 2026-12-08 made Settings and Resources overlays too (the outline is gone).
- **⌘⇧N makes a window for the launcher, and an empty one never lingers:** it is closed when the launcher goes without a tab put in it, and is never saved while empty.
- **Closing a window ends nothing:** its tabs go into the panel. Moving a tab moves the panes' views, so nothing restarts. Amended by [ADR 0058](0058-spaces-hold-only-varnicks-windows-a-window-is-in-one-space-and-a-switch-orders-windows-out-and-in.md): the tabs go to the previous window of the closed window's Space, and into the panel only from the Space's last window. It also makes several Spaces, so "the Space" here is the current one.

## Considered Options

- **Windows as ordinary windows at the normal level, hiding with the keyboard** (the first build): rejected by the user, who wanted everything to show up together.
- **Every window a whole panel** (option 02), **other apps' windows brought into Spaces** (options 03 and 04) and **Spaces as macOS Spaces** (option 05): not chosen; they stay on record in the problem.

## Consequences

- **Every shortcut acts on the key window's tab,** and the monitors in `main.swift` act on the window an event came in. A path that tests `event.window === panel` is wrong for a window.
- **A restart brings every window back, and starts the panes of the tabs they show,** attached again in zmx rather than started over.
- **An older build ignores the saved windows,** and its first save drops them: going back puts every tab in the panel and loses the arrangement.
- **Unproven by running when this was written:** the display UUIDs and the unplug, a Chromium page surviving the move between windows, and whether macOS's own window cycling shortcut reaches the app before the key monitor.

## Amendment, 2026-12-09: ⌘1 to ⌘9 show a tab of the window's strip

The user asked to switch tabs from a window with ⌘ and a number. Nine more actions, Go to tab 1 to 9, show the nth tab of the strip of the window that has the keyboard, as drawn and in that window only (`TabNumber.index`, checked), through the `activate` that ⌘⇧[ and ⌘⇧] use. They are in-app shortcuts and do nothing over an overlay, as those two do. Two choices were made on the user's behalf, not in their words, and they may reverse them:

- **⌘9 is the last tab, whatever the count,** as browsers do, not the 9th.
- **A number with no tab is not taken:** the key goes on to the pane. A window with a tab for the number takes the key from the pane, so a page or program that used ⌘1 to ⌘9 itself loses them until the user rebinds the actions.

## Amendment, 2026-12-10: the session board's overlay is resized by its edges

The user asked whether the board could be resized, over a screenshot of it with the Spaces list down its left side; they gave no reason. (The lead's reading: the list takes 196 pt of the overlay's 760, so the three columns are narrow and card titles are cut.) The board's overlay (⌘⇧B) is now dragged by its edges and corners, as a tab window is: `SearchOverlayWindow` is the same borderless, non-activating panel, given `.resizable` while it holds the board and not otherwise (the second amendment of the day replaced that with a band of Varnick's own). What follows was decided by the lead session coordinating the work, on the user's behalf and not in their words; the user may reverse any of it:

- **The columns and cards take the width and height added;** the Spaces list keeps its width.
- **Only the board resizes** (Sessions and Runs). The launcher, Settings, Resources and the cards keep their sizes, and switching content puts the window back to that content's own.
- **One size is remembered for the board,** across openings and restarts, in `UserDefaults` (`boardOverlaySize`, written only when the person lets go of an edge): not per Space, display or window.
- **Smallest size: the size it had** (760 by 600). **Largest: the visible area of the display it opens on** (the window's, or the main display's over the stage; not the window's own size). A remembered size past that display is cut for that opening only and not rewritten (`Overlays.boardSize`, checked by `make check-windows`).
- **It opens where it did** (centred on the window it was asked in, kept on the display) at the remembered size; an edge resizes it as a window's does. Moving it by the header was already so and is unchanged. No new key and no Settings row.

## Amendment, 2026-12-10, second: the board's resize band is Varnick's own

The user tried the resizable board and reported that the resize cursor "doesn't seem to align with the actual area": it was sometimes hard to bring up, though a drag still resized. They gave no cause. The lead's reading, from the code and not from running it: AppKit's resize zone for a borderless panel is a thin band that partly lies outside the frame, and the content's own tracking areas and cursor rects (the hosting view, cards that track hover) take the cursor back, so the cursor showed unreliably while the drag, which AppKit decides separately, worked. The design is the lead's, not the user's words, and the user may reverse it:

- **The overlay holds one band, drawn by Varnick, and is no longer `.resizable`.** `SearchOverlayWindow` reads the pointer in `sendEvent`, before any view, as `DividerGrab` does in the event monitor: a band 6 pt deep inside each edge and a 14 pt square at each corner (`BoardEdges`, pure, checked by `make check-windows`) shows the matching cursor whenever the pointer is in it, and a press there drags that edge or corner, the opposite one staying put. Nothing outside the band resizes, and AppKit's own zones no longer exist beside it, so the cursor and the drag cannot disagree. Where a corner is rounded (`Theme.corner`) the band stops at the shape: no cursor shows, and no press is taken, where the board is not drawn.
- **A dragged edge stops at the visible area of the display the board opened on** (below the menu bar, beside the Dock), unless it was already past it (the header moved the board there), when it stays and goes no further out. It is no wider or taller than that area, nor smaller than the board's first size.
- **The band takes the press, the drag and the cursor and passes nothing on,** so a click in the outer 6 pt of the board (14 pt at a corner) is a resize and never reaches the content. What that covers: the top 6 pt of the header and its top corners, which move the window by the header everywhere else; the Runs tab's scroller, which lies at the right edge; and the corner squares, which overlap the edge of the content in them. The rest is clear of it: the header's keys sit 16 pt in, the Spaces list's rows 8 pt, the Sessions columns' cards 6 pt.
- **Everything the earlier amendment decided is unchanged:** only the board resizes, its smallest and largest sizes, the one remembered size (now written when the person lets go of the band after moving an edge, not on AppKit's live-resize end), and the closing rules; the header's drag to move is unchanged outside the band.

## Amendment, 2026-12-10, third: a window beneath the overlay hears no pointer where the overlay covers it

The user reported that "the parts that are ontop of the tab are hard to get, but the parts that are outside is easy", and, with a screenshot of the board straddling a tab window's edge, "the right side is easy, the left side here is hard". (Earlier, of the first resize build, they had said "i can still click and drag and it changes".) The lead's description of the screenshot, not the user's words: the left edge lay over a tab window with a Chromium page and terminals in it, the right edge over nothing of Varnick's. Dragging still worked; the cursor was the unreliable part.

The cause is unconfirmed; nobody ran the app. Candidates, read from the code and not seen:

- **Tracking areas of SwiftUI's hosting view** in the tab window (the `.onHover`s in `Panes.swift` and `ClaudeSession.swift`, the pane grip's push and pop of a cursor in `PaneDrag.swift`) and **the Chromium page view's own tracking and cursor-update handling**, delivering moves, enters and cursor updates to the tab window, which is not key, while the overlay lies over it.
- **The divider's monitor** (`DividerGrab`), which sets a resize cursor on every move in its zone, if moves are addressed to a tab window under the overlay.
- **The terminal's I-beam** is the less likely one: its cursor rect applies to the key window, which the overlay is, and SwiftTerm's tracking area is `.activeAlways, .mouseEnteredAndExited` with no `.cursorUpdate` (and `NSTrackingArea.h` says `.activeAlways` is not supported for cursor updates).
- **A cursor set with no event**, such as the engine's from a page's own cursor, or cursor rects AppKit evaluates again after a layout, which dropping events cannot stop.

To confirm: log `event.type`, `event.trackingArea?.options` and its owner for each event addressed to a tab window while the board is up. If none arrives, the cause is the last candidate, and the next step is `disableCursorRects()` on the windows beneath while an overlay is up, which also loses their I-beams outside the overlay's frame.

The design is the lead's, not the user's words, and the user may reverse it:

- **A window of Varnick's beneath the overlay gets no mouse move, no mouse enter, no cursor update and no exit that only ends a cursor update, while the pointer is over the overlay's rounded shape and on its display.** `VarnickApplication.sendEvent` drops them before any view or monitor sees them (`SearchOverlayWindow.shields`, from `PointerShield`, pure, checked by `make check-windows`); the divider's monitor asks the same rule too, since monitor order is undocumented. Outside the overlay's frame, in its transparent corners and on another display it lies partly over, the windows beneath behave as before (what macOS draws of a board dragged across displays is unverified; the rule cuts it to the display it is on). A window at the overlay's level or above and the overlay's own events are untouched.
- **It holds for every overlay content,** not only the board: the launcher, Settings, Resources and the cards cover the windows beneath the same way, so a terminal's I-beam should no longer show through the launcher's field (unverified).
- **An exit that ends a hover is never dropped.** The board can lie past a window's edge, so such an exit may arrive with the pointer inside the overlay's frame; dropping it would leave a hover on for good. The opposite cost is accepted: an enter dropped under the overlay is not sent again, so a hover beneath may not light until the pointer leaves that view's area and comes back.
- **Clicks, drags, scrolling and keys are not touched,** nor is the band's own handling.
