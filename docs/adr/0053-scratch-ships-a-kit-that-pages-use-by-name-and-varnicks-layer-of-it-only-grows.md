# Scratch ships a kit that pages use by name, and Varnick's layer of it only grows

Every page Claude wrote in Scratch was styled from nothing (`docs/problems/scratch-pages-start-from-nothing`). Scratch, a catalog app ([ADR 0027](0027-a-catalog-of-apps-ships-in-each-release-and-a-switch-copies-an-app-into-the-users-own.md)), now ships a **Kit** in a folder beside its server: a stylesheet of tokens (colours that follow the Mac's light or dark setting, type, corners, a focus ring), three shells (a reading page, a dashboard, a deck), pieces named as shadcn names them and written in plain CSS, and five charts drawn in SVG. It adds no package, so a release's refresh fetches nothing, and no Swift.

Four decisions:

- **Pages reach the kit by one name, which Scratch's server resolves.** A React page imports `varnick-kit/v1` (the stylesheet and the script come with it); a plain page links `/__varnick/kit/v1/kit.css` and `kit.js`. Neither names a folder. The server resolves the name ahead of Vite's own resolver and lets Vite read the kit's folder (already inside what it may read, with Scratch's own). A kit file's React and react-dom resolve from the page's own root, so a page and the kit share one React.
- **Varnick's layer is add-only by version.** A version's pieces, props, classes, tokens and the hooks its script reads are recorded in `kit/exports.json`, and `make check-kit` (run by `app-guard`) fails a release that drops or renames one, or adds one unrecorded. A redesign is a new folder, `v2`, beside `v1`; versions ship for good. A page names the version it was written against, so a release never changes a page already made.
- **Claude builds from the kit by what the skill says.** The skill sends it to the kit's catalog (`kit.md`, beside the skill, so the skill's link reaches it) before it writes a page. `freeze.ts`, beside the skill too, copies a page's kit files into the page's own folder, or inlines them, with the page's own local stylesheets, scripts and pictures, into one file for a plain page, listing what it could not take in, so a page that must never change, or that leaves Scratch, stands alone.

- **Two layers sit above Varnick's, and the nearest piece wins** (slice 2 of option 01). The user's kit is a folder on their Mac, `~/.varnick/kit/`, used in every project; a project's is `.varnick/kit/` in the project, outside the scratch root so it can be committed with the project. A layer is one flat folder: `Name.jsx` pieces, `tokens.css` and other `.css`, a `catalog.md` and the fonts its styles name. It adds a piece, replaces one by name, or only changes tokens. `varnick-kit/vN` resolves to a module the server generates (`mergedModule`): Varnick's index, each layer's styles, then the layers' pieces by name, an explicit export beating `export *`, so a piece is replaced one name at a time. The stylesheet a plain page links is Varnick's with the layers' appended (`mergedCss`), so a token set in a layer is set in every piece. `freeze.ts` reads the same two functions and freezes the merged result. A layer is theirs to change, so a change there reaches every page that uses it, which freezing answers; only Varnick's layer is add-only. Kit file names stay flat and a path can't leave its layer's folder (a file that is a link out of it is not a file of the layer). The layers' folders are let into what Vite may read, and nothing else of `~/.varnick`.

Keeping a piece ("keep that") and the gallery are the last slice of option 01.

## Considered Options

- **The kit copied into each page** (option 02): rejected for now. A fix or a new piece would reach no page already made, and every page would carry the styling it was meant to stop carrying.
- **shadcn's own components with Tailwind in each project's Scratch** (option 03): not chosen. It needs a build step in Scratch and pages full of class lists.
- **Vite's shared-package rule (`dedupe`) as the one thing keeping a single React:** not needed in the tests. Vite's dependency optimizer already maps the kit's `react` and `react-dom` to the copy the page uses, with the kit's folder outside the scratch root, with a second React planted beside the kit, and with the page written after the server started. `dedupe` stays as a guard for an import the optimizer hasn't seen.
- **A kit that is a package in each project's `node_modules`:** rejected. It would put Varnick's code in the user's packages and make every release a fetch.

## Consequences

- **A page depends on the kit being there.** A page that leaves Scratch is frozen first (`freeze.ts`).
- **Scratch's server changes for every user at the release that carries it.** A mistake in how it finds the kit could stop pages loading, so `make check-scratch-kit` asks a real server for pages written before the kit as well as new ones.
- **Two looks can live side by side** once there is a `v2`: pages made on `v1` keep `v1`.
- **A project's kit is code from the repository.** It runs in every kit page of that project's Scratch (the merged module imports all its pieces), with the same reach as the project's other files there, Send's route included: a Scratch marked **Speaks for me** trusts it as it trusts a project's files (ADR 0049). The user's kit is the user's own.
- **A broken piece in a layer breaks the pages that import the kit,** since the merged module imports every piece; the page shows Vite's error naming the file. The server itself stays up.
- **The kit's files are readable through Scratch's server,** as the project's Scratch pages already are, by anyone a page is shared with. Varnick's are public in the repository.
- **Pages use the Mac's fonts only,** and nothing is fetched. Chromium finds San Francisco through the system font and Menlo and Georgia by name; SF Mono and New York it does not find by name.
