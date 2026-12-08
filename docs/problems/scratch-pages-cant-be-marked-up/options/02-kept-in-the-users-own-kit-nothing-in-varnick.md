---
problem: scratch-pages-cant-be-marked-up
title: Kept in the user's own kit and a skill of their own, with nothing changed in Varnick
summary: The cheap route. A session puts option 01's layer in the user's own kit folder (`~/.varnick/kit/`), which every project's Scratch on this Mac already serves. A plain page links the layer's script and stylesheet by their layer path; a React page imports a `Markup` piece from the kit as it imports any kept piece. The reading script and the words on when to use it go in a skill of the user's own in their Claude skills folder. Varnick's code, kit, skill and release don't change, nothing is reviewed or merged, and it works the same day. It reaches only this user, on this Mac, and keeps option 01's limits: marks in the page's storage, lost when the pane is opened again, read only over CDP. About 1 to 2 hours of one session's time.
status: proposed
---

## Solution

**The layer is option 01's,** written once and kept in the user's own kit, the folder Scratch already reads in every project on this Mac:

- **`markup.js`:** the layer and its bar (option 01's Solution, The layer). It does nothing until a page asks for it, by an element with its attribute or by the piece below.
- **`Markup.css`:** the layer's styles, under class names of its own. Scratch merges every stylesheet in the user's kit into every kit page's stylesheet, so these must style nothing but the layer's own elements.
- **`Markup.jsx`, its example and its catalog line,** so a React page uses it by `import { Markup } from "varnick-kit/v1"` and the gallery lists it with the user's other pieces. The piece loads the layer once and renders nothing of its own.

**A page turns it on** with the layer's attribute on an element, as in option 01. A plain kit page links `/__varnick/kit/user/markup.js`, which Scratch serves as a file of the user's kit. A page with its own styling links that script and `/__varnick/kit/user/Markup.css`, without the kit's stylesheet, so it isn't restyled.

**The reading script and the instructions** go in a skill of the user's own, in their Claude skills folder beside Scratch's link. It holds option 01's reading script and a short `SKILL.md`: when to offer markup, how to turn it on and read a round, and how to take what it says. Claude Code reads the user's own skills in every project.

**A session in any project makes it** when the user asks, at their word. `keep.ts` writes the piece, its example, its stylesheet and the catalog line; the script and the skill are written by hand.

## Trade-offs

- **Nothing in Varnick changes.** No review, no merge, no release, no add-only contract. It works today in every project on this Mac.
- **Only this user, on this Mac.** Other Varnick users never get it, and another Mac of the user's needs the kit folder and the skill copied (the user's kit stays on one Mac, `kit.md` says).
- **Option 01's storage limits stand:** marks in the page's `localStorage`, lost when the Scratch pane is opened again, kept apart on the phone and a shared page, and read only over CDP.
- **The layer rides on paths the kit doesn't promise.** Scratch serves a layer's `.js` at the layer's path because it serves any flat file of a type it knows, a path `kit.md` describes only for files a stylesheet names. A later Scratch may narrow that without breaking anything it documents.
- **The piece runs on every kit React page.** Scratch's merged module re-exports every piece of the user's kit, so `Markup.jsx`, and the layer script it imports, are loaded by every kit React page in every project. The layer must do nothing until a page asks for it, or every page pays for it.
- **Freezing:** a plain page that links the layer can't be frozen to one file (`freeze.ts` refuses a page that names any kit path but the versioned stylesheet and script) until the links are taken out. A folder freeze leaves the link as written, so the frozen copy loads the live layer while Scratch serves it, and nothing elsewhere.
- **It is a fair trial.** What the user learns living with it (which tools they use, whether rounds feel right, whether the phone matters) carries straight into option 01 or 03. The files are deleted when either ships.

## User Stories

1. As the user, I want markup in my other projects this week, without waiting for a release.
2. As the user, I want the same tools as the prototype, with its faults fixed, on any Scratch page I open on this Mac.
3. As a Claude session in any of the user's projects, I want a skill that tells me how to turn markup on and read a round.
4. As the user, I want to drop it without trace once Varnick has its own.

## Implementation Decisions

- **The layer, its bar, its storage, the reading script and its rules** are option 01's, with the attribute and the storage under names of the user's own rather than a `data-kit-` name, which belongs to Varnick's own script, so nothing collides with a markup Varnick ships later.
- **Files:** `markup.js`, `Markup.css`, `Markup.jsx` and `Markup.example.jsx` in the user's kit, with a catalog line under a kind of its own (Markup). Nothing in the kit holds anything private, since a share link's visitor can read the user's kit (`kit.md`).
- **The skill** is the user's own, in their Claude skills folder: `SKILL.md` and the reading script beside it. It names the user's kit's paths and nothing of Varnick's beyond the Send route and `pane_read`.
- **No change** to Scratch, its skill, `kit.md`, the kit's record or any check.
- **Effort:** 1 to 2 hours of one session, with the user trying it by hand. No reviewer or merge, since nothing enters the repository.

## Testing Decisions

- **By hand, by the user,** as option 01's hand check, on this Mac only: a kit page and a page with its own styling, in two projects; the gallery lists the piece; a kit React page without the attribute shows nothing new.
- **The reading script** is checked once against a page the user opened for it, reading only. No mouse, key or touch event is sent to a page the user can see.
- **No repository checks run,** since nothing enters the repository. A later Scratch release is checked against it only by the user's use.

## Out of Scope

- Everything that reaches other users or other Macs.
- Option 03's storage, rounds that end on the session's change, and pictures from the phone.
- Any change to Varnick, its kit or its skill.

## Further Notes

**When to choose it.** As a stopgap while option 01 or 03 waits for a build and a release, or alone if markup turns out to be the user's own habit and not something every Varnick user needs. It doesn't stop either of the others and costs almost nothing to remove.

**Verified in the code at 4d5e495:** Scratch serves any flat file of the user's kit of a type it knows (a `.js` included) at `/__varnick/kit/user/<file>`. It merges the kit's stylesheets into every kit page's stylesheet, and its merged module re-exports every piece of the kit. `keep.ts` copies only a piece, its example and one stylesheet. A one-file freeze refuses any other kit path, and a folder freeze rewrites only versioned kit paths.

**Open question, with a recommendation:** make it now, before deciding between options 01 and 03? Recommended: only if the user wants markup in another project before the next release. Otherwise build option 03 and skip this one.
