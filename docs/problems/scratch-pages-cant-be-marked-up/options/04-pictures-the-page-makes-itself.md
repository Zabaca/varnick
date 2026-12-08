---
problem: scratch-pages-cant-be-marked-up
title: Pictures the page makes itself, for a page no pane on the session's Mac shows
summary: An addition to option 03, for a page the reading script can't reach over CDP: the phone with no Scratch pane open on the Mac, another Mac, a shared page, or a session on a headless host. On Send, the page draws each element that holds marks, with its marks, into a picture itself. It does so by copying the element and the page's own styles into an SVG drawn on a canvas, the way common page-to-image libraries work, written by hand with no package. It saves the pictures to the round's folder through option 03's route. Probably feasible in Chromium, with gaps in what it can draw; untried in Varnick's Chromium, and least certain in the phone's Safari, where it would matter most. Not recommended now: with option 03, marks made on the phone already appear in the Mac's pane, where the reading script takes true pictures. A spike of 1 to 2 hours first if wanted, then about 5 to 7 hours.
status: proposed
---

## Solution

**On Send, the page makes its own pictures.** For each element that holds marks, the page copies the element, its marks and the page's own stylesheets into an SVG, draws that on a canvas and saves a PNG. It posts the pictures with the Send to option 03's route, which keeps them in the round's folder. The reading script prints their paths with the round, marked as the page's own pictures.

**The reading script prefers a true picture.** When it can reach a Scratch pane on its own Mac over CDP it takes option 01's pictures there and lists the page's as a second view. Without CDP, the page's pictures are all there is, and the script says so.

**It rides on option 03:** its route, its round folders and its reading script. Option 01 and option 02 keep the marks in the page's storage and have no route that takes a picture; Send takes text only, up to 64 KB.

## Trade-offs

- **It works where CDP can't reach:** the phone with no Mac pane open, another Mac, a shared page (if guests may mark), and a session on a headless host.
- **The pictures are copies, not what the screen showed.** An SVG copy can't draw content from other sites (Scratch pages have none by the kit's rule, but a page that loads from the web loses it), the inside of a `<canvas>`, `<video>` or frame unless copied in, or layout that depends on the page around the element (sizes relative to the screen, tokens set on the page's root, which reach the copy only by inheritance). The session can't tell a gap in the copy from a gap in the page.
- **The phone is the least certain.** Safari has refused or tainted canvases drawn from such SVGs in some versions (inferred from page-to-image libraries' notes, not checked), and the phone is the case this option exists for.
- **Bigger requests into the area:** a picture is hundreds of kilobytes to a few megabytes, so the route takes a far larger body for pictures than for marks, with a ceiling for each round.
- **Written by hand:** about 200 to 300 lines of copying and drawing, to keep Scratch free of packages. A package would mean a fetch at each refresh.

## User Stories

1. As a Varnick user on my phone, away from the Mac, I want the session to see my marks over the page, so that I can review a draft from anywhere.
2. As a Varnick user whose session runs on a headless host, I want my marks read with pictures, so that markup works there too.
3. As a Claude session, I want to know whether a picture is the screen's or the page's copy, so that I trust the right one.

## Implementation Decisions

- **The drawing** copies the element's subtree and every stylesheet of the page's own site into an SVG's foreign-content box sized to the element. It inlines the page's own pictures as data and copies a `<canvas>`'s current image. It draws at the screen's density, capped at option 01's picture size, and leaves out the bar.
- **When:** on Send only, for the elements that hold marks in the round. Never by itself.
- **Where it goes:** a POST of the pictures to option 03's route, under its guards, with a per-picture and per-round ceiling. They are kept in the round's folder, named so the reading script can tell them from its own.
- **The reading script** lists the page's pictures, marked as copies, and prefers its own when it has them.
- **A spike first,** on a throwaway page the user opens for it, by hand, in Varnick's Chromium and in the phone's Safari: a kit page, a deck slide, a page with its own styling and a picture, compared with a screen capture. The option goes ahead only if the copies are close enough to act on.

## Testing Decisions

- **The spike** decides whether to build (above). No check drives a page the user is looking at.
- **The drawing, offline:** what it copies (the subtree, the site's own stylesheets, data for pictures) against a stand-in document. How it looks can only be checked in a browser, by the spike and by hand.
- **The route's picture limits** over real HTTP, beside option 03's checks.
- **By hand, by the user:** mark on the phone with the Mac's Scratch pane closed and see the session read pictures; then with the pane open, and see the session prefer its own.

## Out of Scope

- Anything without option 03's route.
- Video, frames and content from other sites in a picture.
- A package for drawing pages.

## Further Notes

**Why it is not recommended now.** With option 03 the marks a phone makes are the Mac's too, and the Mac's pane, usually open beside the session, gives true pictures. This option pays off only once the user marks with no Mac pane open, or works from a headless host, and the phone's Safari is where it is least sure to work. It is worth the spike once either happens.

**Inferred, not tried:** the drawing method, from how page-to-image libraries work in Chromium. Whether Varnick's Chromium or the phone's Safari allow it to be saved as a PNG is not known.

**Open question, with a recommendation:** run the spike now, or once the need shows? Recommended: once the need shows.
