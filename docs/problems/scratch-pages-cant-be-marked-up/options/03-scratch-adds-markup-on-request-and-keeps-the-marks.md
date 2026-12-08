---
problem: scratch-pages-cant-be-marked-up
title: Scratch adds markup to a page on request and keeps the marks in the area, outside the versioned kit
summary: Recommended. Markup belongs to Scratch itself, not to the kit. When the user asks, the session turns markup on for its scratch area with one command. While it is on, Scratch's server adds option 01's layer to every page it serves from that area; while it is off, pages are served exactly as today. No page names anything, so nothing enters the add-only kit, and any page can be marked: a kit page, an old page, or a draft that keeps its own styling. Scratch's server keeps the marks in the area through a route with Send's guards. They survive a reload, a restart and the Scratch pane being opened again. The Mac's pane and the phone show one set, and a session reads their words from disk, needing CDP only for pictures. A round ends by itself when the session changes the page after reading it, and its marks are kept with its pictures. Two slices, about 12 to 16 hours of agent time with review; it reaches users with the next release, which stays the user's call.
status: proposed
---

## Solution

**Markup is Scratch's, and the session turns it on.** When the user asks to mark a page up, or says yes when the session offers it while they review a draft, the session runs one command beside the skill to turn markup on for its scratch area. The area's pages reload once with the layer. While markup is on, every page Scratch serves from the area has it: the page itself, an older page, a gallery or a frozen copy there. The session runs the same command to turn it off when the user is done, or the user presses Done on the bar. With markup off, Scratch serves the area's pages byte for byte as it does today.

**The layer is option 01's** (its Solution, The layer), with three differences:

- **What can be marked.** Every element the page marks with `data-markup="<name>"` is markable. A plain attribute, outside the kit's names: nothing records it, and a page that has one loses nothing if markup goes. A page with none: each slide of a kit deck, or else the page's main content as one.
- **Rounds end when the page changes.** Once the session has read a round, its marks stay on the page as they were. At the session's next change to any of the area's files, they leave the page, and Scratch keeps them in the round's folder with the pictures taken of them. Marks drawn after the read belong to the next round. Show last round brings the last round back faint.
- **Done** on the bar turns markup off for the area.

**Scratch keeps the marks.** The page saves each change (a mark added, a note's words, marks removed) to Scratch's server, which keeps one file per page in a folder of the area. So the marks:

- **survive** the reload an edit causes, a Varnick restart and the Scratch pane being closed and opened again on a new port. The area belongs to the Claude pane, not the Scratch pane;
- **are one set for every screen showing the page.** Marks made on the phone appear in the Mac's pane, and the other way round, each page being told of a change over Vite's hot-reload socket, as the gallery is told of a change to a catalog;
- **are readable from disk,** so the session gets their words with no CDP at all.

**The reading script** sits beside the skill, as in option 01, as one command with three verbs: on, off and read. Read prints the round's marks from the area's files, in option 01's words: where each mark is, its colour, what is under it, and each note's number and words. Given the endpoint and target `pane_read` returns for the Scratch pane, it also takes option 01's pictures, under its rules: on screen, around the marks, off screen scrolled once and back, never while the user is drawing or typing, and never an input event. Without CDP (no Scratch pane on this Mac, or a session on another machine) it gives the words alone and says no picture was taken. It writes the pictures into the round's folder and records which marks it read, so Scratch can end the round at the next change.

**Send is unchanged:** the bar posts option 01's short text through Scratch's existing Send route, only when the user presses it, naming the round.

**Built in two slices,** each merged on its own:

1. **The Mac's pane:** turning markup on and off, the layer, the marks kept by Scratch, rounds that end on a change, the reading script and the skill. It works on the phone too, as far as the phone's browser allows.
2. **The phone, finished:** the bar at touch size, stylus-only drawing once a stylus is seen, the hot-reload socket through the port proxy checked, and guests' marks if the user wants them (problem, Left to decide, 3).

## Trade-offs

- **Nothing enters the versioned kit.** The layer, the route, the storage, the reading script and the skill all ship in Scratch and change together at each refresh. No page names any of them, so there is no add-only contract, and a later release may change any of it. That is the main thing option 01 can't offer.
- **Any page can be marked,** with nothing added to it. The drafts most worth marking are often ones that keep their own styling, which SKILL.md keeps off the kit. Option 01 has to add an attribute and the kit's script to each of them.
- **The marks outlive the browser:** they survive a reopened pane, and the phone and the Mac share them. That is the exposure the problem found in options 01 and 02, and in the Checklist.
- **Reading needs no CDP for the words.** Only the pictures need it, so a session that can't reach the pane still learns what was marked.
- **Rounds end at the right moment.** The server sees the session's change, React's hot swap included, which a script in the page can't in option 01.
- **Scratch's server changes for every user** at the release that carries it: a second route of its own, which writes into the area, and an HTML transform. Both are inactive until a session turns markup on, and the server checks old pages with markup off. A mistake in the transform could still stop marked pages loading.
- **A new door for writes.** The page writes into the area. The route takes Send's guards (only the server's own local address, only the page's own site, a size limit) and, in the first slice, refuses a request that came through Cloudflare, as a share link's does. Another kind of tunnel the user runs would not carry Cloudflare's headers, so a visitor through it could add marks; the user would see them appear, and the session takes a note's words as page comments only (Implementation Decisions).
- **More to build** than option 01, about half as much again, for the server's part.
- **Marks are as readable as the page:** anyone a page is shared with can read the area's files, these included. They hold nothing more private than the page they are on.

## Live Effects

Nothing live changes until a release carries it, and that release is the user's word.

- **At that release,** each user's Scratch is refreshed at a launch with no Scratch pane open (ADR 0027). Its server gains the markup route and the transform, and its skill gains the section and the command. Nothing is fetched (no package), and no setting, saved field or Swift changes.
- **Every page is served as before** until a session turns markup on for its area. The server's check asks for every existing kind of page with markup off and on.
- **Writes:** only into an area's markup folder, only from a page on Scratch's own address and site, and only while markup is on.
- **Sends** happen only when the user presses Send, through the existing route. Nothing spends money, holds secrets or runs unattended, and there is no new network use.
- **A Scratch pane open across the update** keeps the old server until it closes, by the existing rule.

## User Stories

Option 01's stories 1 to 12, and:

1. As a Varnick user, I want to ask for markup on any page Claude has shown me, old or new, kit or not, without Claude rewriting the page.
2. As a Varnick user, I want my marks still there after I close the Scratch pane and open it again, or after Varnick restarts.
3. As a Varnick user, I want to mark a page on my phone and have the session see the marks, so that I can review a draft away from my desk.
4. As a Varnick user, I want a round's marks to leave the page as soon as the session has changed it, and to be able to look back at the last round.
5. As a Varnick user, I want pages to be exactly as they were whenever markup is off.
6. As a Claude session, I want the marks' words without CDP, so that I can read a round from any machine.
7. As a maintainer, I want markup free to change at any release, so that what the first version gets wrong can be fixed without a new kit version.

## Implementation Decisions

**Scratch's server**
- **A markup module of Scratch's own,** beside the Send route, added to the server as a plugin ahead of Vite's middleware, as Send is. It serves the layer's script and stylesheet at a path no page file can take, answers the marks route, and adds the layer to HTML pages while markup is on.
- **On and off** is a marker file in the area's markup folder, written and removed by the command beside the skill (and removed by the route when the user presses Done). When it changes, the server reloads the area's pages once. The HTML transform reads the marker for each HTML page it serves and adds two tags (the layer's script and stylesheet) only while it is there.
- **The marks route.** A GET answers a page's marks and the bar's view of the round; a POST applies one change. Guards are Send's (`hasOwnHost`, `isCrossSite`, a body limit); a request that came through Cloudflare is refused in slice 1. The page is named by its path within the area. The server maps that path to a file name of its own making, so a request can't name a file. Each page's marks have a ceiling well above the prototype's busiest round, and a change over it is refused with a line for the bar.
- **Storage:** one JSON file per page in a markup folder inside the area, carrying a version. The server is its only writer. The area's watcher ignores that folder, as it ignores `.vite.log`, so saving a mark never reloads a page. The scratch root's ignore file keeps it out of git.
- **Live:** after each change, a custom event on Vite's hot-reload socket tells the area's pages to fetch the page's marks again, as the gallery's event does. A page that misses it gets them at its next load.
- **A round ends on a change.** When any file of the area outside the markup folder changes, and the reading script has recorded the marks it read, the server moves those marks into the round's folder (beside the pictures) and tells the pages. Marks added since the read stay.

**The layer** is option 01's (its Solution and Implementation Decisions, In the kit), except:
- **it is not in the kit.** Its script and stylesheet live in Scratch's folder, carry no `data-kit-` name and no `k-` class, and no `check-kit` record covers them;
- **it saves through the route,** not to `localStorage`. The bar's own state (Mark, tool, colour, Hide, Notes) stays per tab in session storage;
- **it chooses what is markable** as the Solution says, and re-reads that on each page change.

**The command beside the skill**
- **`on <area>` and `off <area>`** write and remove the marker. **`read <area>`**, with the endpoint and target or without, prints the round and takes option 01's pictures under option 01's rules (no input events, no focus, nothing changed but the scroll and its return). It writes the pictures and the list of marks read into the round's folder. It only reads the marks' files and never writes them.

**What sessions read (the skill):** option 01's section, with the command for on, off and read, and these lines:
- turn markup on only at the user's ask, or after offering it once while they review a draft;
- after a Send, read the round (with `pane_read` first when a Scratch pane is open on this Mac), look at every picture, then change the page;
- take the marks as option 01 says: comments on the page, the Send's `as` deciding how its words count, and anything beyond the page needing the user's word in the conversation.

**Freezing** doesn't change: nothing of markup is in a page, so a frozen page carries none of it. A frozen copy that Scratch serves in the area gets the layer while markup is on, like any page there.

**Docs**
- **CONTEXT.md** gains **Markup** (with mark and round).
- **An ADR** once accepted: Scratch adds a markup layer to an area's pages on request and keeps their marks in the area. It links ADR 0053 (why markup is not in the kit), ADR 0049 (Send unchanged; marks are not messages) and ADR 0048 (pictures over CDP).
- **where-it-breaks** gains a Scratch markup entry: off means byte for byte; the route's guards are Send's; the server is the marks' only writer; the watcher ignores the folder; no `confirm()`, no ⌘Z, no letter keys; the reading script sends no input.
- **The guide's Scratch section:** marking a page up, in a few lines.

**Effort (agent time)**
1. **Slice 1:** the server's part, 3 to 4 hours; the layer, 3 to 4 hours; the command, 1.5 to 2 hours; skill and docs, 1 hour; review and a fix round, 2 to 3 hours. About 10 to 13 hours.
2. **Slice 2:** 2 to 3 hours with review.

## Testing Decisions

- **Nothing drives a live page,** as in option 01.
- **The route over real HTTP,** started as `scripts/scratch-send.test.ts` starts Send. It checks Send's guards and the size limit; refusal through Cloudflare; a page's marks saved and read back; two pages kept apart; a page path that would leave the area refused; the file written only in the area's markup folder; and no route answering while markup is off, apart from turning it on.
- **The server over real HTTP,** as `scripts/scratch-kit.test.ts` does, with Vite and React. With markup off, every page kind that check already asks for (React, plain, old, with an extra package, frozen) is served exactly as before. With it on, an HTML page gets the two tags and a React page still shares one React. Turning it on or off reloads the area's pages. Saving a mark reloads nothing. A change to a page file after a recorded read moves those marks to the round's folder and tells the pages.
- **The layer, offline,** as option 01's, with the route stood in.
- **The command, offline:** read prints a made-up area's round with no CDP, and with a stand-in CDP server it keeps option 01's rules (no input or focus command, one scroll and its return, none while the user is drawing, the on-screen-only mode). On and off write and remove only the marker.
- **By hand, after a restart onto the build, by the user:** option 01's hand check, plus: close the Scratch pane and open it again and see the marks; restart Varnick and see them; mark on the phone and see the marks appear in the Mac's pane; after a read, the session's change makes the marks leave and Show last round brings them back. With markup off, a page made before the build looks and behaves as it did.

## Out of Scope

- **Pictures the page makes itself** (option 04).
- **Guests' marks** until the user asks (slice 2), and telling guests apart (`shared-page-cant-tell-guests-apart`).
- **The Checklist's ticks.** They have the same exposure, and the route could later keep them too, as a small problem of its own.
- **A switch in Varnick's own interface** (a pane menu item) to turn markup on without asking the session.
- **The `<select>` in a pane,** text highlights, shapes and erasing one stroke, as in option 01.
- **Marks on another Mac's copy of a page.** The marks live where Scratch runs, which a paired Mac and the phone reach through the port proxy.

## Further Notes

**Why this option.** It answers the user's ask ("available when needed in other projects") for every page and every user, and it fixes the faults the prototype met in the way that lasts. Marks live where Scratch can find them after a reopened pane, and a round ends when the page really changes. It keeps the kit's add-only promise free of a feature that is still being learned. Its cost over option 01 is the server's part, which follows Send's shape and guards and is off until asked for.

**Verified in the code at 4d5e495:** a new Scratch pane gets a port the kernel picks, so a reopened pane is a new origin. The area belongs to the Claude pane and lasts across all of this. The server already transforms HTML (the placeholder) and ignores `.vite.log` in its watcher. The gallery is told of a change by a custom event on the hot-reload socket. Send's guards are `hasOwnHost`, `isCrossSite` and a body limit, with Cloudflare's headers noted.

**Inferred:** that Vite runs a plugin's HTML transform for every HTML page it serves from the area, not only for the placeholder the server transforms itself. Also that its hot-reload socket reaches a page opened through the port proxy (slice 2 checks it).

**Weighed inside this option**
- **The layer in every page, idle until turned on,** so turning it on needs no reload: rejected, since every page of every user would change at the release, and off would not mean "as today".
- **Marks in the page's `localStorage`,** as options 01 and 02 keep them: rejected for the problem's reasons (a reopened pane loses them; the phone keeps its own).
- **`data-kit-markup` as the attribute:** the kit's prefix belongs to `kit.js`'s hooks, which `check-kit` records, so a Scratch-owned name keeps the two apart.
- **The reading script writing the marks' files:** rejected; the server is their only writer, and the script records what it read beside the pictures.

**Open questions, each with a recommendation**
1. **The attribute's name:** `data-markup`, or none at all (the layer picks slides or the main content)? Recommended: `data-markup`, optional, so a session can name what the user will mark when a page has several parts.
2. **May Done on the bar turn markup off,** or only the session? Recommended: Done may; it is the user's own press, and the session can turn it on again.
3. **Show last round:** in slice 1, or later? Recommended: slice 1. It is small, and it is how the user checks that the session did what they marked.
4. **The problem's Left to decide 2 to 6** apply as written there.
