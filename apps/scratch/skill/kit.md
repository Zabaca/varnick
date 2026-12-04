# Varnick's kit, version v1

The pieces a Scratch page is built from. Names and props are shadcn's where shadcn has the piece; only what differs, and the pieces shadcn lacks, are written out. Light and dark follow the Mac; fonts are the Mac's own; nothing is fetched.

**React page:** `import { Card, CardHeader, CardTitle } from "varnick-kit/v1"`. That one import brings the stylesheet and the script.
**Plain HTML page:** `<link rel="stylesheet" href="/__varnick/kit/v1/kit.css">` and `<script src="/__varnick/kit/v1/kit.js" defer></script>`, then the class names: a piece is `k-` plus its name in lower case, a part adds its name (`k-card`, `k-card-header`), a variant adds its name (`k-badge k-badge-success`, `k-btn k-btn-outline k-btn-sm`, `k-alert k-alert-warning`). Behaviour (tabs, copy, media, checklist, reply form, deck keys) works from the script with no setup.

## Shells

- **Page**: one reading column (`k-page`).
- **Dashboard** with **DashboardHeader** (`title`, `description`, children on the right): a header and a grid of cards (`k-dashboard`, `k-dash-header`).
- **Deck** (`title`) with **Slide** (`kicker`): slides that snap, move with the arrow keys, Page keys, space, Home and End, reflow to one column on a phone, print one per page, and have a dark mode; a counter sits in the bar. Plain: `k-deck` holding `k-slide` > `k-slide-inner`, a `k-deck-bar` with `data-kit-counter`; `k-kicker`, `k-lead` for the small label and the lead sentence. Make every deck from this, never a deck engine of your own.

## Layout

- **Stack** (`gap="lg"` for a wider one), **Row** (wraps, aligned centre), **Grid** (`cols` 2, 3 or 4; falls to one column on a phone). Plain: `k-stack`, `k-stack-lg`, `k-row`, `k-grid k-cols-3`, `k-col-span-2`.
- Text classes: `k-muted`, `k-small`, `k-mono`, `k-num` (right-aligned figures), `k-title`.

## Pieces

- **Card** with **CardHeader**, **CardTitle**, **CardDescription**, **CardContent**, **CardFooter**: a bordered panel.
- **Badge** (`variant`: default, secondary, outline, success, warning, destructive): a pill or status tag.
- **Alert** (`variant`: default, success, warning, destructive) with **AlertTitle**, **AlertDescription**: a callout with an icon.
- **Table** (`caption`) with **TableHeader**, **TableBody**, **TableRow**, **TableHead**, **TableCell**: hairlines; on a phone it scrolls sideways inside its card with a shadow on the edge that has more, so give number columns `className="k-num"`.
- **Tabs** (`defaultValue`, or `value` and `onValueChange` to control it) with **TabsList**, **TabsTrigger** (`value`), **TabsContent** (`value`): also the A/B/C variant switcher; arrow keys move between tabs.
- **Button** (`variant`: default, secondary, outline, ghost, destructive; `size`: default, sm, lg, icon). A link styled as one: `<a class="k-btn">`.
- **Separator** (`orientation`), **Progress** (`value`, `max`, `label`).
- Not in shadcn:
  - **Stat** (`label`, `value`, `delta` or `hint`, `tone` up or down, children for a **Sparkline**): a number tile.
  - **Steps** with **Step** (`title`, children the sentence): a numbered plan down a line.
  - **DeviceFrame** (`kind` phone or desktop, `url`): a phone or a window around a picture or a page.
  - **Media** (`caption`): an image or SVG that opens large.
  - **CopyButton** (`text`, `label`): a code line with a button that copies it.
  - **Checklist** (`name`, `items`): ticks the page remembers, by `name`.
  - **ReplyForm** (`placeholder`, `button`): the form that sends the user's words to the session through Send; it shows the line Send answers with. Use it only when the user asked for a way to answer from the page.
  - **Icon** (`name`: check, x, arrow, copy, info, alert, clock, download).

## Charts

SVG, no library, refit to their width. Series colours are `--s1` to `--s5`; **seriesColor**`(i)` gives the i-th.

- **BarChart** (`data` `[{label, value}]`, `height`, `color`, `title`): one series, values on the bars.
- **LineChart** (`labels`, `series` `[{name, values}]`, `height`, `title`): lines over a faint area, last value written.
- **Sparkline** (`values`, `width`, `height`): a small line for a tile.
- **Meter** (`value`, `max`, `label`, `unit`, `size`): a ring with the value in it.
- **StackedBar** (`rows` `[{label, parts}]`, `keys` `[{name}]`, `title`) with its **Legend** (`keys`): a bar per row split into parts.
- Plain page, CSS alone: a bar chart is `k-bars` > `div` > `span`, `k-bars-track` > `i style="--value:70%"`, `span.k-num`; a meter is `<div class="k-ring" style="--value:71%"><span>71%</span></div>`.

## Tokens

Change one on `:root` or on an element and every piece follows: `--bg --panel --line --text --muted --accent --accent-fg --warn --danger --button --fill`, `--s1`..`--s5`, `--font --mono --serif`, `--text-small --text-body --text-title --text-heading --text-stat --text-display`, `--radius --radius-control --gutter --focus --shadow`. A colour is a `light-dark(light, dark)` pair; keep both. Pin a theme with `data-theme="light"` or `"dark"` on `<html>`.

## Layers: the user's own and the project's

Two folders can sit above Varnick's, and for a piece's name the nearest wins: the project's, then the user's, then Varnick's. Tokens cascade the same way, so a layer that sets only a colour changes only that colour, in every piece.

- **The user's:** `~/.varnick/kit/`, used by every project's pages. Private to this Mac; no release writes to it.
- **The project's:** `<project>/.varnick/kit/`, committed with the project, so everyone who works in it gets it (a client's colours, fonts, header). `<project>` is `$VARNICK_PROJECT`, else found as in SKILL.md.

**Read their catalogs before you build a page,** `catalog.md` in each folder (a line per piece: `- **Name**: what it is for`), and use a piece from there before writing your own. Most users have no folders yet: a missing folder or file is no error. A page uses a layer's pieces by the same import as Varnick's (`import { Timeline } from "varnick-kit/v1"`; Scratch's server merges the layers behind that one name), and its styles are already in the stylesheet a plain page links, so a plain page uses its classes.

A layer is one flat folder (no sub-folders; a file that is a link leading out of it is ignored):

- `Name.jsx`: a piece, exporting what a page imports (`export function Timeline() {…}`; a default export is the piece named for its file). A file named `Card.jsx` exporting `Card` **replaces** Varnick's Card, or the user's if it is the project's, in every page that imports it; any other name **adds** a piece. Write `export function` or `export const` for each name, one per piece or a few that belong together: the server reads the names from those lines. A piece may import Varnick's (`import { Card } from "varnick-kit/v1"`) and use them inside its functions. Import only `react`, `react-dom` and the kit: the page and the kit share one React, and nothing else is installed for a layer.
- `tokens.css`: tokens only, `:root { --accent: light-dark(#6d28d9, #b794f6); }`. Keep both halves of a colour. It comes before the layer's other styles.
- `Name.css` (any other `.css`): a piece's styles, reading the tokens (`var(--accent)`). Pieces and tokens both reach plain pages.
- `catalog.md`: the line per piece. `Name.example.jsx` is the piece's example for the gallery (not built yet); neither is served to a page or frozen.
- Font files and pictures the styles name with `url(./brand.woff2)`: a layer may ship fonts of its own, and nothing is fetched.

**Changing a layer changes every page that uses it,** which is the point of a restyle: "make my accent purple" is `tokens.css` in the user's folder (the project's for "this project"), and every page follows. Say once that freezing keeps a page as it is; freezing takes the merged result, layers included.

**Hold nothing private in either folder:** Scratch's server serves their files, so whoever a page is shared with can read them, and the project's goes to git.
