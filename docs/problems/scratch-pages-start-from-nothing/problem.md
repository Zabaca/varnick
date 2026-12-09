---
title: Every Scratch page is styled from nothing
description: Scratch gives Claude a live page beside its session and nothing to build the page from. There are no pieces (a card, a status pill, a table, a chart), no colours or fonts, and no page or deck shell, so every page Claude writes, for every Varnick user, starts with styles of its own. Pages cost more to write than their content needs, look unlike each other, and keep missing the same things (dark mode, visible keyboard focus, a layout for the phone). A user who likes something Claude made on one page has nowhere to keep it for the next.
impact: Every page carries a large share of styling written fresh, and Claude spends that work on every page instead of on what the page says. Pages drift: copies of one hand-kept template lose parts of it, and pages that load fonts from the web show the wrong type offline. Every person who installs Varnick at the launch meets the same blank start, and nothing they like can be reused.
severity: mid
evidence: The user's words of 2026-12-03 (below). A sweep of the user's own Scratch pages across their projects on 2026-12-03, by a script that counted what each page builds and how it is styled (measured on the user's machine; figures kept locally in the problem's scratch folder). Scratch's code, its skill and the catalog's refresh read on 2026-12-03 at aaa8f9d. Nothing was built or run.
status: closed
---

## What the user wants (2026-12-03)

After going through every Scratch page they have made:

> for varnick, i'm thinking scratch can come with a ui components / design system that can be used vs you having to come up with it from scratch all the time

Then:

> is there a way every varnick user can create their own components as well? so we provide some standard ones as you recommended, but if the user also wants to add or create their own they can

So: standard pieces that ship with Scratch, and a way for each user to add pieces of their own beside them, without writing code.

## Done when

A page Claude writes in Scratch, in any project, is built from the kit's pieces and carries styles only for what no piece covers; it follows the Mac's light or dark setting, works offline and reflows on a phone. A piece the user asked Claude to keep appears in the gallery and in the next session's pages. A page made before an update looks the same after it. Read from the user's own pages in the first week after the release that carries it, by a sweep like the one above.

## Today

Verified at aaa8f9d unless marked.

- **What Scratch gives Claude.** A Vite dev server with the React plugin over the pane's scratch area, with React and react-dom installed once per project in the scratch root (exact versions, written only when the root has no package file). The server allows reads from the scratch root and from Scratch's own folder, and has no aliases or shared-package rule. The skill says how to make a page, how to add packages and how to let the user write back; it says nothing about how a page should look.
- **What the user's pages show** (figures kept locally). Decision decks are the largest group, then product prototypes, reading pages, games, worksheets and dashboards. Almost every deck copies one style block from a template one of the user's projects keeps; every other page is styled from nothing, with many accent colours, fonts and token names between them, and a large share of each page is styling. The same dozen pieces are rebuilt by hand page after page: cards, status pills, callouts, stat tiles, tables, steps, tabs, charts, device frames, copy buttons, media, a saved checklist and the reply form. Three different deck engines are in use. No deck has a dark mode; several copied decks lost the template's arrow keys; one deck shrinks its text to a few pixels on a phone; few pages style keyboard focus; many load fonts from the web at run time. No page uses a UI, chart or icon package.
- **Varnick's own look** lives in two places: the app's tokens (corner, gutter, hairline and fill opacities, a caution orange that holds its contrast) and the Phone page's light and dark variables (neutral greys, a green accent, an amber warning, the system font).
- **What a release does to Scratch.** Scratch is a catalog app (ADR 0027). A release that changes it refreshes each user's installed copy at launch, panes open or not (since 2026-12-09; `custom-apps-must-be-written-first`, option 01), and carries its installed packages across when its package file and lockfile are byte for byte the same, so nothing is fetched. A pane that is open keeps its running server, which serves the new files, and gets the new server code when it is next opened. The skill is linked from the installed copy, so it changes with the refresh.
- **Where a user's own things could live.** The installed copy is Varnick's and is replaced at each refresh, so nothing of the user's can live in it. The scratch root's ignore file ignores everything, so nothing in it can be committed with the project.

## Unverified

- Whether a Claude session already running when Scratch is refreshed reads the new skill, or only sessions started afterwards (also open in `custom-apps-must-be-written-first`).
- Whether Varnick's own Chromium finds the Mac's fonts as a stock Chromium on the Mac does: the system font gives San Francisco, while SF Mono, New York and Safari's `ui-` font names are not found by name (tried by option 01's sample on 2026-12-03).
- How Vite resolves React for a component that lives outside the scratch root (in Scratch's folder or a kit folder): believed to need Vite's shared-package rule (`dedupe`) so the page and the component share one React.
