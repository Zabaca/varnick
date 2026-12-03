---
problem: scratch-pages-start-from-nothing
title: shadcn's own components, with Tailwind, set up in each project's Scratch, and the user's own pieces as shadcn registries
summary: Scratch's server gains Tailwind, and each project's Scratch gains shadcn's own setup the first time it is used, themed in Varnick's colours. Claude adds components with shadcn's command into the project's scratch folder; charts are shadcn's, on Recharts; icons are Lucide. The user's own pieces and a project's live in two shadcn registries (a folder of the user's and a folder in the project) that the same command adds from. Claude knows this stack best of all, and it brings the most pieces, with Radix's accessibility for dialogs and menus. The costs: many more packages fetched in every project, a new web service asked each time a component is added, plain pages (most decks) can't use it without becoming React pages, and Scratch's own packages change, so every user fetches them again after the release. About 13 hours of agent time (11 to 15), more if shadcn's command needs work to run unattended; it reaches users with the next release, which stays the user's call.
status: proposed
---

## Solution

**shadcn itself, in every project's Scratch.** Scratch's server gains Tailwind's Vite plugin. The first time Scratch is used in a project after the release, it writes shadcn's settings and a theme in Varnick's colours into the scratch root and installs what shadcn needs there (Tailwind, the class helpers, Lucide's icons). When a page needs a component, Claude adds it with shadcn's own command, which copies it into the project's scratch folder (fetching it, and the Radix package it is built on, from the web); every page in that project can then use it. Charts are shadcn's, built on Recharts.

**The user's own pieces** live in a shadcn registry of the user's (a folder on their Mac), and a project's in a registry in the project, committed with it. "Keep that timeline" makes Claude turn the piece into a registry item; the next page adds it with the same command. A gallery page lists what the three registries hold.

## Trade-offs

- **The stack Claude knows best.** shadcn and Tailwind are what most AI-made interfaces are written in, so pages need almost no instruction, and there are many more pieces (dialogs, menus, popovers, date pickers), with Radix's accessibility behind them.
- **Much more is fetched.** Each project's first use installs Tailwind and shadcn's helpers, each added component may fetch a Radix package, and charts bring Recharts: many packages from the npm registry, needing the network, where today a project fetches only React.
- **A new web service.** shadcn's command fetches components from shadcn's own registry on the web each time one is added, so building a page offline fails, and the privacy doc gains a third party.
- **Plain pages are left out.** Tailwind's classes need its build, which runs only in Scratch's server for pages it serves; a deck or a page that must be one plain file (most decks today) can't use the kit without becoming a React page and a build step to get one file back.
- **Scratch's own packages change** (Tailwind's plugin and its native parts), so after the release every user's first Scratch pick installs them again, which needs the network, and the release's review covers native binaries fetched on every Mac.
- **The familiar shadcn look.** Unless themed further, pages look like a great many other AI-made pages; Varnick's colours change the palette, not the shape.
- **Pages fill with class lists,** which a session reads and edits every time it changes a page.
- **Tailwind must be told where pages are,** since the scratch root's ignore file ignores everything and Tailwind skips ignored files when it looks for classes (inferred from Tailwind 4's documentation, not tried).

## Live Effects

Nothing live changes until a release carries it, and that release is the user's word, as for every release; a yes does not make one.

- **At that release,** every user's installed Scratch is refreshed at their next launch with no Scratch pane open (ADR 0027). Its package file and lockfile change, so the first Scratch pick afterwards installs its packages again from the npm registry (offline, the pane shows the install's error until the network is back).
- **The first Scratch page in each project afterwards** installs Tailwind and shadcn's helpers into that project's scratch root, and each component Claude adds reaches shadcn's registry on the web and may install more packages.
- **Pages already made** keep working: they use none of it (checked).
- **Sends, spend, secrets, unattended runs:** none. **New network use:** the npm registry for more packages, and shadcn's registry on the web, which the privacy doc must name.
- **Bounds this relies on:** Tailwind finding classes in an ignored folder once told to (not tried); shadcn's command running non-interactively in a session's shell and adding from a folder registry (not tried); Scratch's new native packages installing frozen to the lockfile on every Mac (not tried).

## User Stories

1. As a Varnick user, I want the page Claude shows me to look finished the first time, light and dark.
2. As a Varnick user, I want dialogs, menus and pickers that behave properly, so that a prototype feels real.
3. As a Varnick user, I want to keep a piece and have it in later pages, in any project.
4. As a member of a project's team, I want the project's own pieces to come with its repository.
5. As a Claude session, I want to write pages in the stack I know best, with no catalog to read.

## Implementation Decisions

- **Scratch's server** gains Tailwind's Vite plugin and a rule naming the pages' folders as Tailwind's sources.
- **Each project's scratch root** gets shadcn's settings, a theme in Varnick's colours (light and dark) and shadcn's helpers at first use, written only when missing, as React is today; components go in a folder of the scratch root that every page of the project shares.
- **Adding a component** is shadcn's own command, run by Claude in the scratch root; the skill gives the exact form that runs without questions.
- **Charts** are shadcn's chart components on Recharts; **icons** are Lucide.
- **The user's and the project's pieces** are shadcn registries in a folder of the user's and a folder of the project's; keeping a piece writes a registry item.
- **Plain pages** keep styling themselves, or become React pages.
- **Docs:** the guide's Scratch section, the privacy doc (the npm registry's larger share and shadcn's registry on the web), the catalog's network line for Scratch, an ADR once accepted, a where-it-breaks entry.
- **Effort (agent time):** Tailwind in the server, the setup and the theme 3 to 4 hours; charts on Recharts in Varnick's colours 1 to 2 hours; registries, keeping and the gallery 3 to 4 hours; the extra review of packages, native parts and network use, and a fix round, 4 to 5 hours. About 13 hours in all (11 to 15), more if shadcn's command needs work to run unattended.

## Testing Decisions

- **Scratch's server test** (`make check-scratch`'s file) gains a Tailwind page that builds, and old pages that load unchanged; it needs the network once to install.
- **A first use in a temporary project** installs the setup and adds one component non-interactively.
- **`make check-apps`** with Scratch's new packages and lockfile.
- **Looks by eye,** both themes, both widths.
- **By hand after a release:** the first pick reinstalls; a new project's first page installs the setup; offline, adding a component fails plainly.

## Out of Scope

Plain pages and one-file decks; option 01's add-only versions and freezing; syncing the user's registry between Macs.

## Further Notes

**Why it is not recommended.** It gives Claude the most familiar stack, but at a price every Varnick user pays: more downloads in every project, a web service asked while building a page, a reinstall of Scratch after the release, and nothing for the plain pages that most decks are. The user's own words ask for pieces Varnick provides and users add to; option 01 keeps shadcn's names, which is what makes shadcn easy for Claude, without its packages.

**Assumption:** that shadcn's command can run unattended from a session and add from a folder of the user's (believed from its documentation; not tried).
