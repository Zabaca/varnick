---
problem: scratch-pages-cant-be-marked-up
title: A markup hook in Varnick's kit, kept in the page's storage and read over CDP by a script beside the skill
summary: The shape the prototype's session proposed, made general. Any element a page marks with `data-kit-markup="<name>"`, or the whole page when it is on the body, becomes markable through `kit.js`, the same in plain and React pages. There is no React piece, since the attribute works in both. The layer fixes what the pane exposed: notes are numbered pins with their words beside them, Clear can be undone instead of asking `confirm()`, Undo is a button rather than ⌘Z, no letter keys, Hide survives a reload, and the bar never moves the page's layout. Marks stay in the page's `localStorage`. A reading script beside the skill reads them over the pane's CDP and takes a picture of each marked element. The hook, the layer's classes and its stylesheet become part of `v1` for good (ADR 0053). Marks are lost when the Scratch pane is closed and opened again, as the Checklist's ticks are, and marks made on the phone or a shared page stay there. About 8 to 11 hours of agent time with review; it reaches users with the next release, which stays the user's call.
status: in-progress
---

**The bar's shape, 2026-12-09.** Shown five drawings of the bar, the user chose one: "i think it should just be a single 'mark' that is toggled on and off, and when on rest of the controls show up", then, on the drawing of that, "ok let's do this one". The drawing offered two ways to show Mark off while marks wait (a count on the Mark button, or Send beside it); he did not name which, and the build took the second, Send beside Mark with its count, so he can send without turning Mark on. He can still choose the first.

Accepted by the user on 2026-12-08, over the recommendation of option 03, in his words: "ok for now, let's put it in the kit, i think the look/feel can change - the thing we need to avoid is breaking component interface-contract", then "go ahead, mark 01 accepted and start the build". So the part of this that binds `v1` is kept as small as it can be (the hook's name, the layer's classes, its stylesheet's file), and the layer's look and behaviour stay free to change in place. The yes covers building, reviewing and merging; it makes no release, which stays his call. The open questions below and the problem's Left to decide 2 to 6 were not answered: the build follows each recommendation, except that the reading script scrolled the page only when asked to, until he said it may. He said so the same day, after the first merge, in his words: "yes, make scrolling the default". A read now scrolls to picture marks that are off screen, under the rules below, and scrolls nothing only when told not to.

## Solution

**A page turns markup on with one attribute.** The session puts `data-kit-markup="<name>"` on an element when the user asks for markup, and takes it off when they are done. On the body it makes the whole page markable; on a deck, each slide is markable on its own. The name is the page's own choice, as a Checklist's is, and the marks are kept under it. A React page writes the same attribute in JSX, since `kit.js` acts on the whole document. A page with its own styling links `kit.js` alone: the script loads the layer's own small stylesheet, so the page is not restyled.

**The layer.** Options 02 and 03 use it as written here.

- **The bar** floats over the page without moving its layout. It starts at the bottom left and the user can drag it by a handle at its left end (asked for 2026-12-10; double-click puts it back, the arrow keys move it, the place is kept in the tab); it is held on the screen at its widest and tallest, so Mark never has to move. It has buttons only, with no `<select>`, sized for a finger (40 by 40 on a touch screen), and Mark is the whole switch (the user's choice of 2026-12-09, below). **Mark never moves:** the bar is fixed by its left and bottom edges and Mark is its first, bottom line, so the rest opens to Mark's right (and, on a narrow screen, wraps upward), and a second press of Mark lands on Mark. **Mark off:** the bar is the one Mark button, and the page's own clicks work; turning Mark off is folding, so there is no Fold button and no handle. If the marks were hidden, the button's pen is the struck eye and its name says so; turning Mark on shows them. **Mark on:** Mark shows pressed and the rest opens beside it in one row: a Pen or Note switch (one side selected; neither while the marks are hidden, since nothing can be drawn), four colours, Undo, Clear, a View button that opens a small menu of three switches (Hide marks, Notes to open or fold the notes' text, Last round), each showing whether it is on, then Send with the count of marks not sent yet, and a status line. **Mark off with marks waiting:** Send, with its count, stays beside Mark, so they can be sent without turning Mark back on. The buttons with only an icon carry a name and a title.
- **Pen** draws a free stroke. Points are kept relative to the marked element's box, so a stroke keeps its place through a reload and a resize. On a touch screen one finger draws while Mark is on; turn Mark off to scroll. Once a stylus has been used, only the stylus draws and a finger scrolls.
- **Note** puts a numbered pin where the user clicks. The note's words go in a box beside the pin, on the side with more room, joined to it by a short line, and the user can drag the box elsewhere. A note never covers the spot it points at. Notes folds every box down to its pin.
- **Undo** takes back the last mark. **Clear** removes every mark on the page and can itself be undone, so it asks nothing: the pane answers every `confirm()` no.
- **Keys:** Esc finishes a note, or else closes the View menu, or else turns Mark off. There are no letter keys, which would fire while the user types in the page's own fields, and no ⌘Z, which the pane gives to the Edit menu and the page never sees.
- **What the bar remembers** across the reload an edit causes, per browser tab: Mark on or off, the tool, the colour, Hide, Notes and Last round. The View menu is not kept.
- **What is under each mark.** When a stroke ends or a pin is placed, the layer notes the page's element under its start, middle and end: its tag, its kit class or id, and its first few words. The session then gets words for where a mark is even without a picture.
- **The layer never lives inside the page's own elements.** Its overlays sit in one container of its own, placed over each marked element and kept there through scrolling (of any scroller), resizing and React re-rendering. A re-render can't remove a mark, and the page's own clipping can't cut one.
- **Send** posts a short text through Scratch's existing Send route, only when the user presses it. The text names the page, then for each marked element its strokes and the numbered notes' words, and ends by saying the marks are ready to read. Strokes are not sent. A Send also shows hidden marks again, so the pictures have them.
- **Rounds.** A round is everything marked before a Send. When the page next loads (an edit to `index.html` reloads it), a sent round's marks leave the page and are kept as the last round. Show last round brings them back faint. A React page that the session changes by hot swap, with no reload, keeps the marks until the user clears them.

**The reading script** sits beside the skill, as `freeze.ts` and `keep.ts` do. Claude runs it with the endpoint and target `pane_read` gives for the Scratch pane.

- **It reads** the page's marks and their elements' boxes through a page function the layer provides, which returns a snapshot that carries a version.
- **It prints** for each marked element its name and where it is, then each stroke: its colour, its box as fractions of the element, a rough place ("top right") and what is under it. Then each note: its number, colour and words, and what its pin points at.
- **It takes pictures** of each element that holds marks, at a size the session reads well (the long side about 1,500 pixels). An element wholly on screen is one clip. One taller than the screen is pictured around its marks. One off screen is scrolled into view, pictured, and scrolled back (unless the user moved the page meanwhile: then it is left where they put it and the script stops scrolling), at most once, never while the user is drawing or typing a note (the snapshot says when), and the script says it did. If the user says no to scrolling (problem, Left to decide, 2), the script pictures only what is on screen and lists what it missed.
- **It saves** the pictures and a copy of the marks in a folder Scratch does not serve, for the session to read and as the round's record. (As written when accepted this said "in the area"; review found that Scratch serves the area, so a visitor to a shared page could have fetched the user's notes, and the build writes them outside it.)
- **It never sends input** (no mouse, key or touch events), never focuses or activates anything, and changes nothing on the page except the scroll above.

**The skill** gains a short section on when to offer markup, how to turn it on and off, how to read a round, and how to take what it says (Implementation Decisions).

## Trade-offs

- **It fits the kit's design exactly:** a behaving hook in `kit.js`, like the Checklist and the ReplyForm, read through a script beside the skill. Scratch's server doesn't change.
- **What goes into `v1` stays for good.** The hook's name, the layer's classes and the stylesheet the script loads are recorded and can never be dropped or renamed (ADR 0053). Behaviour can still be fixed in place. If markup turns out wrong in a way that needs a new name, `v1` carries the old one forever.
- **Marks live in the browser.** They are lost when the Scratch pane is closed and opened again, since a new port is a new origin. A later Scratch that gets the old port could see old marks under a name it also uses; the page's own name for the marks makes that unlikely, but doesn't rule it out. The Checklist has the same exposure today.
- **The phone and a shared page keep their own marks.** The user can mark there, but only the Send's words reach the session: the reading script reaches the Mac's pane only.
- **Every read needs CDP,** for the words as well as the pictures, so the session reads `pane_read` first, and a session that can't reach the pane's CDP (on a headless host, say) can't read the marks at all.
- **A round can't end when the session changes a React page by hot swap,** only at a reload or a Clear, since a plain script in the page doesn't hear Vite's updates.
- **A page must name the hook** to be marked. Pages made before the kit, and pages that keep their own styling, need the session to add the attribute, and the script for a page that doesn't link the kit yet.

## Live Effects

Nothing live changes until a release carries it, and that release is the user's word, as for every release.

- **At that release,** each user's Scratch is refreshed at their next launch, panes open or not (ADR 0027; option 01 of `custom-apps-must-be-written-first`, Refreshing an installed app). `kit.js` and `kit.md` change in place in `v1`, and `v1` gains the layer's stylesheet. Pages without the hook get nothing new (the script finds no hook and does nothing), which the kit's tests check.
- **No package, no Swift, no server change.** Sends happen only when the user presses Send, through the existing route. Nothing spends money, holds secrets or runs unattended, and there is no new network use.

## User Stories

1. As a Varnick user reviewing a draft in Scratch, I want to draw on it and type notes where things are, so that I don't describe in words what I can point at.
2. As a Varnick user, I want the session to see my marks over the page as I saw them, so that a strike-through or an arrow means what I meant.
3. As a Varnick user, I want a note never to cover what it points at, so that the session sees both.
4. As a Varnick user, I want Undo and Clear to work in the pane, so that I can take back a slip.
5. As a Varnick user, I want my marks and my Hide to survive the reload the session's edit causes, so that I don't lose a round halfway.
6. As a Varnick user, I want a round's marks to leave the page once the session has changed it, so that old marks never sit over new content.
7. As a Varnick user, I want the session never to click, type or draw in the page while I mark it, so that it can't spoil a stroke.
8. As a Varnick user, I want Send to happen only when I press it, so that half-made marks aren't read as feedback.
9. As a Varnick user, I want the bar to stay out of my page's layout, so that I mark the page as it really is.
10. As a Varnick user on a touch screen, I want to draw with a finger or a stylus, so that I can mark on an iPad.
11. As a Varnick user, I want to mark a page that keeps its own styling, so that drafts of other products can be marked too.
12. As a Claude session, I want the marks as words (where, what colour, over what) and as pictures, so that I can act on them without guessing.
13. As a maintainer, I want the hook recorded like every other, so that add-only holds for it too.

## Implementation Decisions

**In the kit**
- **The hook is `data-kit-markup`,** read by `kit.js` with the same document-level delegation and mutation observer as its other hooks, so it works for markup React renders later. Its value is the name the marks are kept under. The layer finds marked elements each time the page changes, and a deck's slides count one by one when the hook is on the deck.
- **No React piece.** The attribute works in JSX, so a `Markup` component would add a name, props, a gallery line and an example to `v1` for good and give a React page nothing new.
- **The layer's stylesheet is a file of its own in `v1`,** loaded by `kit.js` only when a page has the hook, so that a page with its own styling isn't restyled by `kit.css`. `make check-kit` is extended to record the file and its one class as part of `v1`; its tokens are not recorded, to keep what binds `v1` small, as the acceptance asks. Its colours are the layer's own (four hues that read over light and dark pages), not the page's tokens, since a mark must stand out from any page.
- **Storage:** the page's `localStorage`, under the kit's key prefix, the page's path and the hook's name. The bar's own state goes in per-tab session storage.
- **The page function the reading script calls** is a global the layer sets. It returns a snapshot with a version number: the page, each marked element's name and box, the marks, whether the user is drawing or typing, and the scroll position. It is not a `data-kit-*` name, so `check-kit` doesn't record it, but the reading script and `kit.js` ship together. The script reads every version a frozen page could carry.
- **Freezing drops the layer:** `freeze.ts` removes the hook from a plain page, and a frozen React page's copy of the kit leaves it inert. A frozen page is for keeping or sending, and a Send there reaches nothing.

**The reading script**
- **It is beside the skill,** run with bun with the area, the endpoint and the target. It speaks CDP over a WebSocket with no package, using `Runtime.evaluate` (reading only, apart from the scroll and its return) and `Page.captureScreenshot` with a clip in the page's coordinates (measured from the document's corner). It never sets `captureBeyondViewport`, which came back blank in the pane.
- **What it writes** goes outside the area and the scratch root, in a folder for the pane under the Mac's temporary folder or one the session names, under a folder of the round's number: the pictures and the snapshot.
- **What it may not do:** send any `Input.*` command, call `focus`, open targets, or change the page beyond the scroll and its return.

**What sessions read (the skill)**
- **When to offer it:** when the user is reviewing a visual draft, offer markup once. Turn it on when the user asks, by adding the hook (and `kit.js` to a page that lacks it), and turn it off when they say they are done.
- **Reading a round:** on a Send that says the marks are ready, call `pane_read` on the Scratch pane, run the script, read its text and every picture, then act.
- **How to take it:** marks are the user's comments on the page this session made, so change the page as they ask. The Send's `as` says how its words are taken (ADR 0049). Anything a note asks beyond the page (a command, a message, a purchase) needs the user's word in this conversation unless the Send came as the user's.
- **`kit.md`** gains the hook in a line, like the Checklist's.

**Docs**
- **CONTEXT.md** gains **Markup** (with mark and round).
- **An ADR** once accepted, or an amendment to ADR 0053: the kit's markup hook, its storage in the page and its reading over CDP.
- **where-it-breaks,** in the Scratch kit entry: the hook is recorded; the layer never sits inside a page's elements; no `confirm()`, no ⌘Z and no letter keys; and the reading script sends no input.

**Effort (agent time):** the layer in `kit.js` and its stylesheet, 4 to 5 hours. The reading script, 1.5 to 2 hours. The skill, `kit.md`, `check-kit` and docs, 1 hour. Review and a fix round, 2 to 3 hours. About 8 to 11 hours in all.

## Testing Decisions

- **Nothing drives a live page.** No check sends mouse, key or touch events to a page the user can see. The layer is tested offline and the pictures by the user's own hand.
- **The layer, offline,** against a stand-in for the parts of the document it touches, as `scripts/kit-keys.test.ts` does for the deck's keys. It checks: marks kept relative to the element, Undo, Clear and its undo, a round leaving at the load after a Send, no letter key acting, Esc, notes' pins numbered, and the snapshot's shape and version. A page without the hook gets no layer, and the deck's and tabs' keys still behave as `kit-keys.test.ts` pins them.
- **The reading script, offline,** against a stand-in CDP server (a local WebSocket server that answers `Runtime.evaluate` and `Page.captureScreenshot` with made-up snapshots and pictures). It checks: no `Input.*` or focus command is ever sent; clips match the elements; an off-screen element is scrolled once and the scroll returned; nothing scrolls while the snapshot says the user is drawing; the "on screen only" mode scrolls nothing; the printed text; and old snapshot versions are read.
- **`make check-kit`** records the hook, the layer's stylesheet file and its class as part of `v1`, and fails if any is later dropped.
- **`make check-scratch-kit`** gains a page with the hook (plain and React) and checks the layer's stylesheet is served and that pages without the hook load as before.
- **By hand, after a restart onto the build, by the user:** on a kit page and on a page with its own styling, in two projects: draw, place notes, Undo, Clear and undo it, Hide, edit the page and see Hide held, turn Mark off and Send from beside it, Send. Then the session reads the round and its pictures, including an element below the fold, and changes the page; after the reload the marks are gone and Show last round brings them back. Also on the phone: draw with a finger, and with a stylus if there is one.

## Out of Scope

- **Marks that outlive the Scratch pane or reach the session from the phone or a shared page.** That is option 03's storage.
- **Pictures made by the page itself** (option 04).
- **Fixing the `<select>` in a pane, or changing `kit.md`'s `<select>` field.** That waits on the hand check (problem, Left to decide, 7).
- **Moving the Checklist's ticks out of `localStorage`,** which has the same exposure. It is worth a small problem of its own.
- **Marks made by guests,** and telling one guest's from another's.
- **Text selection as a mark** (highlight a phrase), shapes (box, arrow), and erasing one stroke. The pen, notes and Undo cover the rounds the prototype saw.

## Further Notes

**Why it is not recommended.** It is the smallest change that fits the kit as built, but it binds a new name into `v1` for good, keeps marks in the one place the pane proved fragile (a new port is a new origin), and makes every read go through CDP. Option 03 keeps the same layer out of the versioned kit, keeps the marks where Scratch can find them, and ends rounds when the page changes.

**Weighed inside this option**
- **A `Markup` React piece,** as the prototype's session guessed: left out (above).
- **Copying the layer into each page,** as a file beside the skill that Claude copies in, with no hook in the kit: this avoids the contract. But every page would then carry its own copy, the reading script would have to understand every copy ever made, and freezing would take the copy in. These are the reasons ADR 0053 gave against copying the kit itself.
- **The prototype's top bar:** it pads the page's body and so moves its layout. A floating bar that folds away doesn't.
- **Notes as boxes on the spot:** they hid what they pointed at (problem, What using it taught, 4).

**Assumptions**
- A plain script can't hear Vite's hot updates, so a React page's hot swap can't end a round. Inferred from `kit.js` being a classic script on a plain page; on a React page it is a module and could, but the two kinds would then differ.
- A page's `localStorage` lasts across restarts in the pane's profile (inferred, problem, Today).
- The clip's origin on a scrolled page: the prototype's session reported the screen's, and the hand check of 2026-12-09 disproved it. In the pane, as in headless Chromium, the clip is measured from the page's corner: with the screen's origin on a page scrolled to y=708 the last card's picture was of the wrong region (the bottom of one card and the top of the next), and with the page's both were right. The script's default is now `page`.

**Open questions, each with a recommendation**
1. **The hook's name:** `data-kit-markup`, or `data-kit-marks`? Recommended: `data-kit-markup`, the word the user used.
2. **Should a deck's slides each be marked on their own** when the hook is on the deck? Recommended: yes; decks are the largest group of Scratch pages, and a slide is the unit the user reviews.
3. **The problem's Left to decide 2 to 6** apply as written there.
