---
problem: scratch-pages-start-from-nothing
title: A kit Claude copies into each page, as shadcn does, from the nearest of the same three layers
summary: The same kit as option 01 (Varnick's look, light and dark, the Mac's own fonts, three shells, about fifteen pieces with shadcn's names in plain CSS, five SVG charts) and the same three layers (Varnick's, the user's own, the project's), but nothing is served by name. When Claude starts a page it copies the kit into the page's folder, taking each piece from the nearest layer, and the page uses its own copy. Scratch's server doesn't change, every page is frozen by nature, and a page's folder stands on its own. The cost is that a fix or a restyle reaches only pages made afterwards, and each page carries its own copy. "Keep that" and the gallery work as in option 01. About 11 hours of agent time (10 to 13); it reaches users with the next release, which stays the user's call.
status: proposed
---

## Solution

**The same kit and the same layers as option 01**, with one difference: a page doesn't use the kit by name, it carries a copy. When Claude starts a page, it copies the kit into the page's folder in one step, taking each piece from the nearest layer (the project's, then the user's, then Varnick's), and writes the page against that copy. This is how shadcn itself works: the components are copied into the project, which then owns them.

- **Old pages never change.** Not by a release, not by the user changing a piece. Nothing needs freezing to stay as it is.
- **A page's folder stands on its own.** It can be copied anywhere and still works; a plain page still needs its stylesheet inlined to become one file.
- **Keeping a piece** works as in option 01: Claude moves it into the user's kit (or the project's), names it, writes its catalog line and example, and later pages get it in their copy.
- **Restyling** ("make my accent purple") changes the user's kit, and pages made afterwards follow. An older page follows only when the user asks Claude to copy the kit into it again.
- **The gallery** shows every layer as it is now, which an older page may no longer match.

## Trade-offs

- **Nothing that serves pages changes.** Scratch's server stays as it is; only its skill and the kit's files are new. The release carries the least risk of the three options.
- **Every page is frozen by nature,** so no add-only rule is needed: Varnick's kit can be redesigned in any release without touching a page already made.
- **Fixes and restyles reach only new pages.** A focus ring fixed in the kit, or a new accent, is missing from every older page until it is copied again, page by page.
- **Copies drift.** A page's copy of a piece is the page's own, and Claude may change it for that page; the kit and the pages then disagree. This is today's drift from a copied template, made smaller because the copy is made by command rather than retyped.
- **Each page carries its own copy** of the kit (tens of kilobytes; inferred, not measured), and Claude must remember the copy step when it starts a page.
- **The gallery shows today's kit,** not what each page carries.

## Live Effects

Nothing live changes until a release carries it, and that release is the user's word, as for every release; a yes does not make one.

- **At that release,** every user's installed Scratch is refreshed at their next launch with no Scratch pane open (ADR 0027). Its skill and its kit folder change; its server doesn't. Nothing is fetched: the kit adds no package, so Scratch's packages carry across.
- **Pages already made** are untouched. The user's and the project's kits are created only when the user keeps a piece or restyles.
- **Sends, spend, secrets, unattended runs, new network use:** none.
- **Bounds this relies on:** the refresh carrying packages across (in the catalog's code since option 01 of `custom-apps-must-be-written-first`; not tried with this change); Chromium finding the Mac's fonts by name (not tried); a running Claude session reading the new skill (not tried).

## User Stories

1. As a Varnick user, I want the page Claude shows me to look finished the first time, light and dark, offline and on my phone.
2. As a Varnick user, I want a page I made never to change by itself, so that what I showed someone stays what they saw.
3. As a Varnick user, I want to copy a page's folder somewhere else and have it still work.
4. As a Varnick user, I want to say "keep that timeline" and have it in later pages, in any project, without code.
5. As a Varnick user, I want to keep a piece for one project only.
6. As a Varnick user, I want to change my accent colour once and have new pages follow, and to ask Claude to bring an older page up to date when I want it to.
7. As a Varnick user, I want to see every piece I can use, Varnick's and mine, in one gallery.
8. As a member of a project's team, I want the project's own pieces to come with its repository.
9. As a Claude session, I want the pieces to carry names I already know, and one catalog per layer.
10. As a maintainer, I want to improve Varnick's kit in any release without breaking a page someone already made.

## Implementation Decisions

- **The kit's form, names, tokens, look, fonts, accessibility, shells and charts** are option 01's, and so are the layers' places (the user's kit in `~/.varnick/kit/`, a project's in its `.varnick/kit/`), their contents (pieces, tokens, catalog, examples) and the nearest-wins order.
- **The copy step:** a command in Scratch's folder, run by Claude when it starts a page, writes the merged kit (each piece from its nearest layer, the tokens cascaded) into the page's folder; the page imports from its own folder by a relative path, which today's server already serves and resolves React for.
- **Bringing a page up to date** is the same command run again on that page, at the user's request; pieces the page changed are kept and named in Claude's one-line report.
- **Keeping a piece and restyling** are skill instructions, as in option 01, and the gallery is a page the kit ships.
- **No add-only rule and no versions:** each page carries the kit it was made with.
- **Docs:** the guide's Scratch section (the kit, the layers, copying, keeping, the gallery), CONTEXT.md's **Kit**, an ADR once accepted (pages carry a copy of the kit, from the nearest layer), a where-it-breaks entry. The privacy doc needs no change.
- **Effort (agent time):** the kit as in option 01's slice 1 without the server work, 5 to 6 hours; the layers, the copy command, keeping and the gallery, 3 to 4 hours; review and a fix round, 2 to 3 hours. About 11 hours in all (10 to 13).

## Testing Decisions

- **The copy command** is tested on its own, against temporary folders with made-up layers: each piece comes from the nearest layer, a tokens-only layer changes only its tokens, a second run keeps a piece the page changed.
- **A copied page loads through today's server** (React and plain), by the server test `make check-scratch` already has, extended with one page of each kind.
- **Looks are checked by eye** as in option 01: the gallery and the shells at both widths, light and dark, and a contrast check of the tokens.
- **By hand after a release:** a deck and a dashboard in two projects; keep a piece and see it in a new session's page in another project; restyle, and see a new page follow and an older one not until it is updated.

## Out of Scope

As option 01's, and also serving the kit by name and the add-only rule, which this option doesn't need.

## Further Notes

**Why it is not recommended.** It is the safest release, but it answers the user's second ask only for pages made afterwards: a piece the user improves, or a colour they change, doesn't reach the pages they already have without asking for each one. Option 01 gives the same safety for the pages that need it (freezing, add-only) while letting a fix or a restyle reach the rest.

**Assumptions:** that Claude reliably runs the copy step when it starts a page (the skill says so; not tried), and that a kit copy per page is small enough not to matter (not measured).

**Open question, with a recommendation:** whether a page should copy the whole kit or only the pieces it uses. Recommended: the whole kit, so a later edit of the page can use any piece without a second copy.
