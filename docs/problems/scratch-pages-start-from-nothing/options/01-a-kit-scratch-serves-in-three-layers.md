---
problem: scratch-pages-start-from-nothing
title: A kit Scratch serves to every page, in three layers where the nearest wins (Varnick's, the user's own and the project's)
summary: Scratch ships a kit in Varnick's look, light and dark, with the Mac's own fonts: a page shell, a dashboard shell and a deck shell, about fifteen pieces with shadcn's names written in plain CSS (Card, Badge, Alert, Table, Tabs, a stat tile, steps and more) and five SVG charts, which pages use by one name that Scratch's server resolves. Two more layers sit above it, the nearest winning: the user's own kit, a folder on their Mac used in every project, and a project's kit, a folder committed in the project and shared with its team. A layer adds pieces, replaces one by name, or only changes tokens so every piece follows. "Keep that" makes Claude move a piece from a page into the user's kit with a name and one line in a catalog every session reads; a gallery shows every piece of every layer. Varnick's layer is add-only by version, so a release never changes a page already made. Three slices, about 15 hours of agent time (13 to 17); it reaches users with the next release, which stays the user's call.
status: shipped
---

Accepted by the user on 2026-12-03 (relayed by the Home orchestrator, from the deck in Scratch), in his words: "ok recommended". The yes covers building, reviewing and merging the three slices; it makes no release, which stays his call.

## Solution

**Scratch comes with a kit.** Claude builds a page from the kit's pieces and writes only what the page says, plus styles for anything no piece covers. The kit is in Varnick's own look (neutral greys, the green accent, the caution orange, Varnick's corners and hairlines), follows the Mac's light or dark setting, and uses the Mac's own fonts, so nothing is downloaded and every page works offline. It holds:

- **Shells:** a reading page, a dashboard, and a deck (slides that move with the arrow keys, reflow to one column on a phone, print one slide per page, and have a dark mode).
- **Pieces,** named as shadcn names them so Claude already knows them: Card, Badge (pills and status tags), Alert (callouts), Table, Tabs (including an A/B/C variant switcher), Button, Separator, Progress, plus pieces shadcn lacks: Stat (a number tile with its label and change), Steps (a numbered plan or timeline), DeviceFrame (a phone or a desktop around a picture or a page), Media (an image or video that opens large), CopyButton, Checklist (ticks the page remembers), ReplyForm (the form that sends the user's words to the session) and a small set of icons drawn in the kit.
- **Charts,** drawn in SVG with no chart library: bars, a line, a sparkline, a meter and a stacked bar, with a series palette checked in both themes.

**Three layers, nearest wins.** Varnick's kit ships inside Scratch with each release. The user's own kit is a folder on their Mac (`~/.varnick/kit/`) that every project's pages can use. A project's kit is a folder in the project (`.varnick/kit/`), committed with it, so everyone who works in the project gets it: a client's colours, fonts and header, for instance. A layer can add a piece, replace a piece of the same name, or only change tokens (a colour, the font, the corners), and every piece follows. For a piece's name the project's layer wins, then the user's, then Varnick's.

**Making a piece of one's own needs no code.** The user says "keep that timeline" (or "save that card for this project"). Claude moves the piece from the page into the user's kit (or the project's), gives it a name and a one-line description in that layer's catalog, adds an example for the gallery, changes the page to use it, and says in one line where it went. Every session reads the catalogs before it builds a page, so the next page anywhere can use it. "Make my accent purple" changes a token in the user's kit, and every page that uses the kit follows. "Show me my components" shows the **gallery**: every piece of every layer, each with its name, its layer and its line, in light and dark side by side, with a replaced piece showing which layer wins.

**Old pages stay as they were.** Pages made before the kit use none of it, so they don't change. Varnick's layer only grows: a release adds pieces and options and never removes, renames or redesigns one a page may use; a redesign comes as a new version of the kit beside the old one. A change to the user's own piece does change the pages that use it, so a page to keep exactly gets a **frozen copy** that later changes don't touch, and a plain page that must stand alone, such as a file committed to a repository or sent to someone, is frozen into one file that needs nothing else.

Built in three slices, each merged on its own: (1) Varnick's kit, its shells, pieces and charts, freezing, and the skill; (2) the user's and the project's layers; (3) "keep that" and the gallery.

## Trade-offs

- **One kit, many pages.** A fix or a new piece in a layer reaches every page that uses it, and pages stay small: they hold what they say, not their styling. The cost is that a page depends on the kit being there, so a page leaving Scratch is frozen first.
- **The user's changes reach old pages.** Changing a piece in the user's or the project's kit changes every page that uses it, which is what restyling wants and what a page kept for the record doesn't. Freezing is the answer, and the skill says so when the user changes a piece.
- **Varnick's look by default.** Pages in every project look like Varnick until a project's or the user's kit changes the tokens. Pages that must look like another product (a prototype of a client's site, a game) gain little and keep styling themselves.
- **The Mac's fonts only.** Every page uses San Francisco and its mono, so pages look like Apple's apps rather than a magazine; a brand font means putting its file in a project's or the user's kit.
- **Add-only means two looks can live side by side.** When Varnick's kit gets a second version, pages made on the first keep the first. That is the price of a release never changing a page already made.
- **The user's kit lives on one Mac.** A piece kept on the laptop is not on another Mac until the folder is copied or kept in git. A project's kit travels with the project's git.
- **Scratch's server changes,** so the change reaches every Varnick user's Scratch at the release that carries it. It adds no package, so nothing new is fetched, but a mistake in how the server finds the kit could stop pages loading for everyone; the checks below cover old pages as well as new ones.
- **The kits are readable through Scratch's server,** like the project's Scratch pages already are, so whoever a page is shared with can read the kits' files. A kit should hold nothing private, and the guide says so.

## Live Effects

Nothing live changes until a release carries it. Merging any slice into main changes no one's Scratch, and the release that carries it is the user's word, as for every release; a yes to this option does not make one.

- **At that release,** every user's installed Scratch is refreshed at their next launch, panes open or not, as for any change to Scratch (ADR 0027; option 01 of `custom-apps-must-be-written-first`, Refreshing an installed app). Its server and its skill change. Nothing is fetched: the kit adds no package, so Scratch's package file and lockfile stay the same and its installed packages carry across. No setting, saved field or user file changes; the user's kit and a project's kit are created only when the user keeps a piece or restyles.
- **Pages already made** keep their look: they use nothing from the kit. The server's new rules (where the kit is found, one shared React) apply to them too, and must not change how they load (checked below).
- **A Scratch pane open across the update** keeps the old server until it closes, by the existing rule.
- **Sends:** none. **Spend:** none. **Secrets:** none. **Unattended runs:** none. **New network use:** none; pages stop needing web fonts.
- **Bounds this relies on:**
  - the refresh carries packages across when the package files are unchanged: in the catalog's code and its harness since option 01 of `custom-apps-must-be-written-first`; not tried with this change;
  - one React shared by a page and a kit component that lives outside the scratch root: not tried (step 1 of slice 1 proves it before anything else is built);
  - the Mac's fonts in Varnick's Chromium: tried in a stock Chromium on the Mac by the sample (San Francisco found through the system font; SF Mono and New York not found by name, so Menlo and Georgia stand in); Varnick's own not tried;
  - a running Claude session reading the new skill: not tried; a session started after the refresh does.

## User Stories

1. As a Varnick user, I want the page Claude shows me to look finished the first time, so that I judge what it says, not its styling.
2. As a Varnick user, I want pages to follow my Mac's light or dark setting, so that a page beside a dark terminal isn't a white glare.
3. As a Varnick user, I want pages to work with no network, so that a page I open on a train still has its type and layout.
4. As a Varnick user, I want a deck that moves with the arrow keys, reflows on my phone and prints one slide per page, every time, so that no deck lacks one of them.
5. As a Varnick user, I want pages I make in different projects to look like one family, so that I know where to look on each.
6. As a Varnick user, I want Claude to spend its turn on what my page says, so that pages come back sooner.
7. As a Varnick user, I want to say "keep that timeline" and have it there on the next page, in any session and any project, so that I build my own set without writing code.
8. As a Varnick user, I want to keep a piece for one project only, so that a client's header doesn't appear in my other work.
9. As a Varnick user, I want to change my accent colour or font once and have every page follow, so that my pages look like mine.
10. As a Varnick user, I want to see every piece I can use, Varnick's and mine, in one gallery, light and dark, so that I can point at one and ask for it.
11. As a Varnick user, I want the gallery to show which piece wins when mine replaces Varnick's, so that I know what a page will get.
12. As a Varnick user, I want a page made last month to look the same after Varnick updates, so that a page I showed someone still matches what they saw.
13. As a Varnick user, I want to freeze a page I want to keep exactly, so that my later changes to a piece don't touch it.
14. As a Varnick user, I want to turn a plain page into one file that needs nothing else, so that I can commit it or send it.
15. As a member of a project's team, I want the project's own pieces and colours to come with the project's repository, so that my pages match my teammates'.
16. As a Varnick user, I want my own kit left alone by every update and by turning Scratch off and on, so that nothing I kept is lost.
17. As a Varnick user, I want a page shared with a guest, or opened from my phone or another Mac, to look the same, so that sharing needs no extra step.
18. As a Varnick user, I want keyboard focus visible on every button, tab and field of a page, so that I can use a page from the keyboard.
19. As a Varnick user who installed Varnick at the launch, I want my first Scratch page to look as good as the screenshots, so that the feature makes the case for itself.
20. As a Claude session, I want the pieces to carry names I already know, so that I can use them after reading a short catalog, not a manual.
21. As a Claude session, I want one catalog per layer, a line per piece, so that I can see what exists before I build something again.
22. As a maintainer, I want a check that fails a release that removes or renames a piece a page may use, so that add-only holds without anyone remembering it.
23. As a maintainer, I want a check that old pages, React pages and plain pages all still load through the changed server, so that no user's Scratch breaks at the release.

## Implementation Decisions

**The kit's form**
- **It lives in Scratch's catalog entry,** in a folder beside the server, and ships, installs and refreshes with Scratch by the catalog's existing rules. No new install path and no new Swift code.
- **No new packages.** The kit is a stylesheet, one small script and React components that use the pages' own React. Scratch's package file and lockfile don't change, so a refresh fetches nothing.
- **Every piece works two ways:** as class names a plain HTML page uses, and as a React component of the same name for a React page, rendering the same markup. The few pieces that behave (the deck, tabs, the copy button, media, the checklist, the reply form) behave the same in both, from the one script.
- **Names are shadcn's** where shadcn has the piece (Card with its header, title, description, content and footer; Badge and its variants; Alert; Table and its parts; Tabs and its list, trigger and content; Button and its variants; Separator; Progress), with the same props, written in plain CSS with no Tailwind. Pieces shadcn lacks get plain names in the same style. The catalog lists only what differs from shadcn and the pieces it lacks, so a session reads little.
- **Tokens are CSS custom properties** (colours, chart series, type scale, spacing, corners, shadows, focus ring), and every piece reads only tokens, so setting a token on a page or in a layer restyles every piece. Their values come from Varnick's own look (the Phone page's light and dark variables, the app's corners and hairlines). Varnick's look has no red for errors and no chart colours, so the kit adds both, each at 3:1 contrast or more in both themes (the sample's, below).
- **Light and dark** follow the Mac's setting; a page can pin one. One set of tokens serves both through the browser's own light-and-dark colour function, which needs Chromium 123 or later; Varnick's Chromium is 157 (ADR 0048), and a frozen page opened in a browser from before 2024 loses its colours.
- **Fonts are the Mac's own,** and nothing is fetched: the system font (San Francisco) for text, Menlo for code and Georgia for a serif. Chromium does not find SF Mono or New York by name, nor the `ui-` font names Safari knows (tried in a stock Chromium on the Mac by the sample, 2026-12-03; Varnick's own Chromium not tried). A layer may add font files it ships itself.
- **Accessibility is part of each piece:** visible keyboard focus, reduced motion honoured, roles on tabs and the deck, contrast checked in both themes.
- **The deck shell** is the scrolling, snapping kind with keys, phone reflow and print, the shape the user's own deck template already proves. Not a fixed stage scaled down, which shrinks text to nothing on a phone.
- **Charts** are SVG components with their numbers as props; a plain page gets the bar chart and the meter as CSS alone.

**How a page reaches the kit**
- **One name.** A React page imports pieces from one name that Scratch's server resolves; a plain page links the kit's stylesheet and script by one path the server answers. Neither names a folder.
- **One React.** The server makes a kit component resolve React from the page's own packages, so a page and the kit share one copy (believed to be Vite's shared-package rule plus an alias; proved first, before the pieces are built, since a second copy breaks every hook).
- **The server may read the kit folders,** added to the scratch root and Scratch's own folder that it reads today.
- **Edits to a layer show at once:** a page using a piece reloads when the piece's file changes, as it does for the page's own files (inferred: Vite watches files a page loads from allowed folders).

**Add-only by version**
- **A release adds and never takes away.** Varnick's layer never removes, renames or changes the layout of a piece, a class, a component's prop or a token a page may use. A fix that changes no layout may go in place.
- **A redesign is a new version** of Varnick's kit, shipped beside the old. A page names the version it was written against; the skill writes the newest. Earlier versions ship for good: they are small.
- **A committed list of what each version exports** (pieces, classes, props, tokens) lets a check fail any change that drops or renames one.

**Layers**
- **The user's kit** is `~/.varnick/kit/`. No release writes to it, and turning Scratch off doesn't touch it. Claude creates it the first time the user keeps a piece or restyles.
- **A project's kit** is `.varnick/kit/` in the project, outside the scratch root, whose ignore file ignores everything, so it can be committed. Claude creates it the first time the user keeps a piece "for this project".
- **Each layer holds** one file per piece named as the piece, an optional tokens stylesheet, a catalog (a line per piece: its name, what it is for) and an example of each piece for the gallery.
- **Nearest wins,** looked up per piece name: the project's layer, then the user's, then Varnick's. Tokens cascade in the same order, so a layer that sets only a colour changes only that colour.
- **A layer that replaces a piece of Varnick's** takes over everywhere that piece is used in its reach (every project for the user's, one project for a project's), old pages included. The gallery shows it.

**What sessions read**
- **The Scratch skill** gains a short section: before writing a page, read the catalogs of the layers that exist (Varnick's ships beside the skill), build from the pieces, and write styles only for what no piece covers; name a deck by the deck shell, never a new engine; never load a web font.
- **Keeping a piece** (slice 3): when the user says keep, save or reuse, move the piece into the user's kit, or the project's when the user says so or the piece carries the project's brand; name it (shadcn's name if it is a variant of one of shadcn's pieces); write its catalog line and example; change the page to use it; say in one line where it went. A name already in that layer is replaced only when the user said to; otherwise it gets a new name.
- **Restyling:** a token the user changes goes in the user's kit, or the project's for "this project", and the skill reminds the user once that freezing keeps a page as it is.

**The gallery** (slice 3)
- **A page the kit ships,** shown in the area when the user asks for it: every piece of every layer grouped by kind, each with its name, its layer, its line and its example in light and dark side by side; a replaced piece shows which layer wins.

**Freezing** (slice 1)
- **A command in Scratch's folder,** run by Claude: it copies the kit files a page uses into the page's folder so later changes to any layer don't touch it, and for a plain page inlines the kit's stylesheet and script into the page's one file. A React page freezes as a folder.

**Docs**
- **The guide's Scratch section:** the kit, the three layers and where they live, keeping a piece, the gallery, freezing, add-only, and that a kit should hold nothing private.
- **CONTEXT.md** gains **Kit** (the pieces and tokens a Scratch page is built from, in three layers: Varnick's, the user's and a project's; the nearest layer's piece wins) and **Frozen page**.
- **An ADR** once accepted: Scratch ships a kit that pages use by name; three layers, nearest wins; Varnick's layer is add-only by version. It links ADR 0027.
- **where-it-breaks** gains a Scratch kit entry: one React, add-only, the layers' folders, the check.
- **Privacy and security:** nothing new leaves the Mac; the kits are readable through Scratch's server by anyone a page is shared with.

**Slices and effort (agent time)**
1. **Varnick's kit:** the proof of one React through the server, tokens, the three shells, the pieces, the charts, freezing, the skill's section, the add-only check and the server check. Build 5 to 7 hours, including a screenshot pass of every piece in both themes at both widths; review and a fix round about 2 hours.
2. **Layers:** the two folders, nearest wins, the token cascade, the catalogs. Build 2 to 3 hours; review about 1 hour.
3. **Keeping a piece and the gallery.** Build 2 to 3 hours; review about 1 hour.

About 15 hours of agent time in all (13 to 17), run one slice after another, with no wait on the user except the release.

## Testing Decisions

- **The seam is Scratch's server over real HTTP,** started against a temporary project, as `make check-scratch` already tests the Send route. New cases, in the same test file or one beside it:
  - a React page that imports kit pieces loads, and the page and the kit share one React (a component with a hook renders);
  - a plain page that links the kit's stylesheet and script gets both;
  - a page written before the kit (React, plain, and one with an extra package) loads exactly as before;
  - with made-up user and project layers: a piece in each layer resolves to the nearest; a tokens-only layer changes only its tokens; a project with no layers falls back to Varnick's;
  - a page names an old kit version and gets it.

  Unlike the Send test, this needs Vite and React installed, so its first run fetches them; it is a local check for the builder and reviewer, not part of the offline build.
- **The add-only check** is offline: it compares the kit against the committed list of each shipped version's exports and fails on anything dropped or renamed, with a made-up removal in a temporary copy to prove it fails.
- **`make check-apps`** still passes: the catalog entry gains a folder and no package.
- **Looks are checked by eye:** the gallery and the three shells screenshotted at 1440 by 900 and 390 by 844, light and dark, read by the builder and the reviewer, with the token colours run through a contrast check in both themes.
- **Freezing:** a plain page frozen to one file renders the same with the kit folder moved away; a frozen React page keeps its look after a piece in the user's layer changes.
- **By hand, after a release with it, on the user's Mac:** a page made before the update looks the same; in two projects, ask Claude for a deck and a dashboard and see them built from the kit, light and dark, and on the phone; keep a piece, start a new session in another project and see it used and in the gallery; restyle the accent in the user's kit and see an unfrozen page follow and a frozen one not.

## Out of Scope

- **Pages that must look like another product** (a site preview, a game, a client's app). They keep their own styling, or a project's kit carries that product's look.
- **Changing pages made before the kit.** They stay as they are; a user can ask Claude to move one onto the kit.
- **Syncing the user's kit between Macs** or with a headless host. The folder can be kept in git by hand; a later problem if asked for.
- **A one-file export of a React page.** React pages freeze as a folder.
- **Moving a project's own deck templates or deck skills onto the kit.** That is each project's change, made in that project after a release carries the kit. Decks a client sees in the client's branding stay with their own template and may borrow pieces.
- **Sharing kits between people** beyond a project's git (a gallery of others' kits, a catalog of kits).
- **A Settings section for the kit.** The gallery is a page; no Swift changes.
- **Tailwind and shadcn's own components** (option 03), and copying pieces into each page (option 02).

## Further Notes

**Why this option.** It is the smallest design that answers both asks for every Varnick user: standard pieces from the first page, and pieces of one's own that every later page can use, without code. Serving the kit by name keeps pages small and lets a fix or a restyle reach them, and the add-only rule and freezing keep that from ever changing a page someone relies on. It rides the catalog's existing refresh, adds no package and no Swift code, and its one risky change (how the server finds the kit) is proved first and covered by a server check.

**The sample (2026-12-03).** Another agent built a stand-in of this kit under the limits above, and a deck, a dashboard of Varnick's public releases and the gallery from it, at a computer's and a phone's width, light and dark; the user's deck shows its pictures. It found the font names above and the missing red and chart colours, and drew the charts in about 200 lines of SVG that refit to their width. It did not prove the one name pages import from or the one shared React (its pages were bundled outside Scratch's server), its kept timeline is a copy rather than a real "keep that", and its reply box posts nowhere.

**Weighed inside this option**
- **A kit with names of our own** instead of shadcn's: Claude would read a fuller page about it before every page. shadcn's names and props are ones Claude knows by heart, so only the extras need a line each.
- **Tailwind under the pieces:** it would need a build step in Scratch, a source rule for the scratch root's ignore file, and pages full of class lists; plain CSS works in plain pages too. Option 03 is the full version.
- **The kit as its own catalog app or a Settings switch:** a kit only matters inside Scratch, so it ships with it.
- **A gallery in Settings:** a page shows real pieces as pages will draw them, with no Swift.

**Assumptions**
- Most pages are decks, reading pages, dashboards and worksheets, which a kit of this size covers; read from the user's own pages (figures kept locally).
- A kit of this size stays small enough to ship every version for good: the sample's stand-in kit came to about 41 KB unminified (stylesheet 19, script 6, components 8, charts 8).
- Sessions follow the skill's instruction to read the catalogs and build from pieces; how often they still hand-style a page is only known after the release.

**Open questions, each with a recommendation**
1. **Should decks take Varnick's look?** Recommended: yes, by default, like every kit page; a project that wants its own deck look sets it in the project's kit tokens.
2. **Where does a kept piece go when the user doesn't say?** Recommended: the user's kit, so it is there in every project; the project's kit only when the user says "for this project" or the piece carries the project's brand.
3. **Ship all three slices before a release, or release after slice 1?** Recommended: release when the user next releases, whatever has merged by then; slice 1 is useful alone.
4. **What the user sees the kit called.** Recommended: "components" in the guide and in what Claude says ("your components", "Varnick's components"), and **Kit** as the term in the code and docs.
