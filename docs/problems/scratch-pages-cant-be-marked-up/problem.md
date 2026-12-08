---
title: A Scratch page can't be marked up, so feedback on a draft has to be put into words
description: When the user reviews a page Claude made in Scratch, the only way to point at something on it is to describe it in words, in the terminal or in a reply form. "Cross this line out", "this picture, smaller", "the gap under the second card" are slow to write and easy to misread, and the session can't see where the user is looking. A layer to draw and type notes on a page, which the session reads back as text and pictures, was built by hand for one page in another of the user's projects and used for several rounds. It is wired to that page and lives only in its folder, and the pane exposed faults in it. Every other page, in every project and for every Varnick user, starts without it.
impact: Feedback rounds on visual drafts (decks, page previews, layouts) take longer and go wrong more often than pointing would. A project that wants markup rebuilds the prototype by hand, with its faults. Clear asks `confirm()`, which the pane always answers no. Undo is on ⌘Z, which never reaches a page's own keys in the pane. Marks are lost when the Scratch pane is closed and opened again. Notes cover what they point at, and marks stay over a page that has changed under them. Other Varnick users never get it.
severity: low
evidence: The user's words of 2026-12-08 (below). A prototype another session built for one page in another of the user's projects; its three files were read here on 2026-12-08, but the page itself is private and was not read. That session's brief of what using it taught. Varnick's code and docs read at 4d5e495. Nothing was built or run.
status: open
---

## What the user said (2026-12-08)

In another project's session the user asked for a way to draw on a Scratch page so that the session could see their feedback on a draft. That session built a markup layer for the page, and the user marked several rounds with it. Then:

> I really like this markup tool, I'd like to consider making it a part of Varnick's Scratch lib so it's available when needed in other projects as well

They have accepted no option and decided nothing yet.

## Working names

- **Markup:** the layer over a page that takes marks, with its bar of tools.
- **Mark:** a pen stroke or a typed note on the page.
- **Round:** the marks the user makes between one read by the session and the next.

## Done when

The user asks for markup on any Scratch page, in any project. They draw and type notes on it and press Send. The session reads back what they marked and over what: the strokes over the content, each note's words and what it points at. It then changes the page to match. The marks are still there after the reload an edit causes, after Varnick restarts, and after the Scratch pane is closed and opened again. Once the session has changed the page under a round's marks, those marks leave it. Nothing the user didn't ask for clicks, types or scrolls in the page they are looking at. The user checks this by hand on pages in two projects, after a restart onto the build that carries it.

## The prototype

Three files beside the page they were made for: a script for the layer and its bar, a stylesheet, and a reading script. In outline:

- **The layer.** One overlay (an SVG for strokes, plus a box for each note) inside each element of one class on that page. Points are kept in a fixed coordinate space sized for that page and stretched over the element, so marks keep their place through a reload and a resize.
- **One list of marks.** Every stroke and note goes in one ordered list in `localStorage` under one key, so Undo drops the last.
- **The bar,** fixed at the top: Mark on/off, Pen, Note, four colours, Undo, Clear, Hide/Show, a picker for which element shows (wanted only on that page), Send to Claude, and a status line. Letter keys switch Mark, Pen and Note; ⌘Z is Undo.
- **Send** posts a short text through Scratch's Send route: for each element, how many strokes it has and each note's words. The strokes are not sent.
- **Reading.** The session runs the reading script with the CDP endpoint `pane_read` gives. The script reads the marks from a page global (`Runtime.evaluate`), then takes a picture of each element with `Page.captureScreenshot`, clipped to it, and saves PNGs for the session to read. The picture is what made it useful: a strike-through, an arrow or a circle means something only over the content.
- **Wired to that page:** the element class, the coordinate space's size, the storage keys and the global's name, and the element picker.

## What using it taught

As the other session reported it, with what was checked here.

1. **Pictures below the fold.** `captureBeyondViewport: true` came back blank in the pane's Chromium. A clip in the screen's coordinates without that flag works, but only for what is on screen, so an element below the fold is cut off. Reported, not reproduced here; nothing in Varnick's code or ADR 0048 mentions pictures of a page.
2. **A native `<select>` in the bar "gets stuck"** (the user's words) with the mouse in the pane, so buttons replaced it. The cause is not confirmed; see Today, The pane.
3. **Testing collided with the user.** A test that sent mouse events to the live page landed in the middle of a stroke the user was drawing. Checks must never drive the page the user is looking at.
4. **Notes hid what they pointed at** in the pictures, since a note sits on top of the spot it was placed on.
5. **Marks go stale** once the session changes the page under them, so a round should end with its marks cleared or put away. Hide did not survive the reload an edit to `index.html` causes: in the prototype's code Hide is a class on the page's body and is never stored (checked).
6. **Send arrives as a request** unless Scratch is marked Speaks for me. The session took it as word of where to look, which is right by ADR 0049.
7. **Marks survive a reload** because they are in `localStorage`, which is per origin (scheme, host and port). Whether they survive the Scratch pane being closed and opened again was not known. Today answers it: they don't.

Found here, from the prototype's code and Varnick's:

8. **Clear never cleared in the pane.** It asks `confirm()`, and the pane answers every `confirm()` false at once with no dialog (Chromium.swift's dialog handler; ADR 0048, Dialogs). The code was checked; the effect on Clear is inferred, not seen.
9. **⌘Z never reached the layer in the pane.** With a page holding the keyboard, ⌘Z goes to the Edit menu's Undo, and a page's own key handler never sees it (where-it-breaks, Focus and keys). The code was checked; the effect is inferred.
10. **The letter keys fire while the user types in a field of the page itself,** since the handler skips only the layer's own notes (checked in the prototype's code).
11. **The bar pads the top of the page's body,** which moves the page's own layout while the layer is on (checked in its stylesheet).

## Today

Verified at 4d5e495 unless marked.

**Where a page's state lives**
- **A Scratch pane's address is `http://127.0.0.1:<port>/`.** A new Scratch pane, opened from the split picker, by `pane_open` or by a split another machine asks for, gets a port the kernel picks (`CustomApp.freePort`). The port is recorded in the pane's saved record (`appPort` in `sessions.json`).
- **Across a Varnick restart** the pane reconnects to its server, still running in zmx, on the same port. A server that has to start again takes the saved port if it is free, else a new one.
- **A Scratch pane closed and opened again is a new pane, with a new port and so a new origin.** What the page kept in `localStorage` under the old origin is not seen. A later Scratch that happens to get the old port, in any project, sees it.
- **Storage outlives a restart:** every pane shares one Chromium profile, a folder on disk in Varnick's support folder. Inferred: that Chromium keeps an origin's storage in it was not checked.
- **The kit's Checklist has the same exposure.** `kit.js` keeps its ticks in `localStorage` under `k-check:` plus the list's name and nothing else. So ticks are lost when the pane is opened again, and two pages on one origin with lists of the same name share their ticks.
- **The scratch area** (`<project>/.varnick/scratch/<pane id>/`) belongs to the Claude pane, not the Scratch pane, and lasts through all of the above. The scratch root's ignore file ignores everything in it.

**The pane**
- **Dialogs:** `confirm()` is false, `alert()` returns and `prompt()` is null, answered at once with no dialog shown (ADR 0048).
- **⌘ keys:** with a page holding the keyboard, ⌘C, ⌘V, ⌘X, ⌘A, ⌘Z and ⌘⇧Z reach the page as the Edit menu's commands, and the page's own key handler never sees them (where-it-breaks, Focus and keys).
- **`<select>`:** the list is a menu the engine runs inside the pump's wait (`engineMenu`). Until 2026-11-30 every click on a `<select>` ended Varnick ("unrecognized selector"); the selectors have been answered since then. ADR 0048 lists as never checked whether the list opens, whether a pick reaches the page, and whether clicks work after it closes. The kit's catalog (`kit.md`) offers `<select class="k-field">` as a form field.
- **The click fix of 2026-12-08** (14b722b, merged at 4d5e495). Before it, every click in a page queued a refocus for the next turn, so Chromium saw the page blur and refocus 1 to 5 ms after the mouse-down. Now a page that holds the keys is left alone, and one that doesn't is focused before the mouse-down reaches it. Whether this bears on the `<select>`: the prototype dropped its `<select>` on 2026-12-07, a day before the fix, so it ran without it (checked by the files' dates). Inferred, not checked: a select's list may close when the select blurs, so the fix could cure it. The cause could instead be the list's menu loop inside the pump's wait, which the fix doesn't touch. Only a hand check can tell (Left to decide, 7).
- **CDP:** an app's page is a Chromium page. `pane_read` on it serves CDP on demand and gives the endpoint and the pane's target. CDP has no password while it runs, stops 30 minutes after the last read, and lists every Chromium pane as a target.

**The kit and the skill, the nearest sibling**
- **`kit.js`** is one script for plain and React pages. It acts on the whole document through `data-kit-*` hooks, so it needs no setup and works for markup React renders later. Its ReplyForm posts to Send.
- **Varnick's layer of the kit only grows** (ADR 0053). `kit/exports.json` records each version's pieces with their props, every `k-` class in `kit.css`, every token `kit.css` sets and every `data-kit-*` name in `kit.js`. `make check-kit` fails a drop, a rename, or an addition left unrecorded. Each piece also needs a line in `gallery.json`, an example and a line in `kit.md`. Anything that goes into `v1` is a contract for good.
- **`kit.css` styles the whole page:** the body's font, colour and background, the margins of headings and paragraphs, and box sizing. A page that keeps its own styling (SKILL.md: "a page that must look like another product") can't link it for one piece without being restyled.
- **The layers above Varnick's** (`~/.varnick/kit/` and the project's) hold pieces, stylesheets merged into every kit page's stylesheet, fonts and pictures, a catalog and examples. A layer has no script for plain pages. Still, any flat file of a layer whose type the server serves, a `.js` included, is served at `/__varnick/kit/<user|project>/<file>`. `kit.md` documents that path only for what a layer's stylesheet names with `url()`. The merged module re-exports every piece of every layer, so each layer piece's module runs on every kit React page in the projects that layer reaches. `keep.ts` copies a piece, its example and one stylesheet into a layer, nothing else.
- **Freezing:** a plain page becomes one file with `kit.js` and the page's own local classic scripts taken in. `freeze.ts` refuses a page that names any other `/__varnick/kit/` path. A folder freeze rewrites only the versioned kit names and paths.
- **Send** is Scratch's one route of its own (`/__varnick/send`). It takes text only, up to 64 KB, refuses another host and another site, and tells Varnick when a request came through Cloudflare. Whether the text is the user's word, a request or a guest's note is Varnick's finding by the door it came through (ADR 0049), never Scratch's.
- **Scripts beside the skill** (`freeze.ts`, `keep.ts`, `show-gallery.ts`) are run by Claude with bun. They ship and refresh with Scratch, so they change together with its server and skill.

**Pages away from the Mac's pane**
- **The phone and paired Macs** open a Scratch page through the port proxy, and a share link's visitor through a tunnel the user runs. Each is a browser of its own with its own `localStorage`. The CDP endpoint reaches only the Chromium panes of the Mac the session runs on.

## Unverified

- Why `captureBeyondViewport` came back blank, and whether a page in a tab not on screen (which has no window, ADR 0048) can be pictured at all.
- Whether the click fix cures the `<select>`.
- Whether Vite's hot-reload socket reaches a Scratch page on the phone through the port proxy.
- Whether a page can draw itself into a picture in Varnick's Chromium and in the phone's Safari (option 04).
- Whether a session on a headless host can reach the CDP of the Mac whose pane shows its Scratch. Inferred: no, since `pane_read`'s endpoint is the local Chromium's.

## Left to decide

These are the user's to answer. Each option says what it does with them, with its recommendation.

1. **Where markup lives:** in Varnick's kit (option 01), in the user's own kit with nothing in Varnick (option 02), or in Scratch itself, outside the versioned kit, with the marks kept by Scratch's server (option 03). Option 04, pictures the page makes itself, can be added to option 03. Recommended: option 03, with option 02 meanwhile if markup is wanted in other projects before a release.
2. **May the reading script scroll the page** to picture marks that are off screen, then put the scroll back? Or does it picture only what is on screen and say what it missed? Recommended: it may scroll, at most once for each marked element, never while the user is drawing or typing a note, and it says so. The user's yes here is the standing approval for that scroll.
3. **May someone the user shares a page with mark it?** Recommended: not in the first build.
4. **Does a frozen page carry the layer?** Recommended: no. A frozen page is for keeping or sending, and a Send there reaches nothing.
5. **When does a round end?** Recommended: when the session changes the page after reading the round. Its marks then leave the page, and Scratch keeps them with the pictures taken of them (option 03; options 01 and 02 can only do it at the next reload).
6. **Who turns markup on?** Recommended: the session, when the user asks for it. The skill also has the session offer it once when the user is reviewing a draft.
7. **The `<select>` hand check.** After a restart onto a build with the click fix, the user picks an item with the mouse from a `<select class="k-field">` on a Scratch page. Recommended: do it. If the list still sticks, that is a problem of its own for every page in a pane, and `kit.md`'s `<select>` field with it. Markup uses buttons either way.

## Overlap with other problems

- **`scratch-pages-start-from-nothing`** (closed; option 01 shipped, ADR 0053): the kit, its layers, freezing and the add-only rule, which options 01 and 02 build into.
- **`apps-cant-message-their-session`** (option 02 shipped, ADR 0049): Send, and how an app's words are taken. Every option sends through it unchanged.
- **`shared-page-cant-tell-guests-apart`** (open): if guests may mark a shared page (Left to decide, 3), their marks run together the same way.
- **`two-browser-panes`** (ADR 0048): the pane's CDP, dialogs, keys and `<select>`.
