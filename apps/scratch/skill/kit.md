# Varnick's kit, version v1

The pieces a Scratch page is built from. Names and props are shadcn's where shadcn has the piece; only what differs, and the pieces shadcn lacks, are written out. Light and dark follow the Mac; fonts are the Mac's own; nothing is fetched.

**React page:** `import { Card, CardHeader, CardTitle } from "varnick-kit/v1"`. That one import brings the stylesheet and the script.
**Plain HTML page:** `<link rel="stylesheet" href="/__varnick/kit/v1/kit.css">` and `<script src="/__varnick/kit/v1/kit.js" defer></script>`, then the class names: a piece is `k-` plus its name in lower case, a part adds its name (`k-card`, `k-card-header`), a variant adds its name (`k-badge k-badge-success`, `k-btn k-btn-outline k-btn-sm`, `k-alert k-alert-warning`). Behaviour (tabs, copy, media, checklist, reply form, deck keys) works from the script with no setup.

## Shells

- **Page**: one reading column (`k-page`).
- **Dashboard** with **DashboardHeader** (`title`, `description`, children on the right): a header and a grid of cards (`k-dashboard`, `k-dash-header`).
- **Deck** (`title`) with **Slide** (`kicker`): slides that snap, move with the arrow keys, Page keys, space, Home and End, reflow to one column on a phone, print one per page, and have a dark mode; a counter sits in the bar. Plain: `k-deck` holding `k-slide` > `k-slide-inner`, a `k-deck-bar` with `data-kit-counter`; `k-kicker`, `k-lead` for the small label and the lead sentence. Make every deck from this, never a deck engine of your own.

## Layout

- **Stack** (`gap="lg"` for a wider one): a column with a gap. Plain: `k-stack`, `k-stack-lg`.
- **Row**: a wrapping row, aligned centre. Plain: `k-row`.
- **Grid** (`cols` 2, 3 or 4): two, three or four columns that fall to one on a phone. Plain: `k-grid k-cols-3`, `k-col-span-2`.
- Text classes: `k-muted`, `k-small`, `k-mono`, `k-num` (right-aligned figures), `k-title`.

## Pieces

- **Card** with **CardHeader**, **CardTitle**, **CardDescription**, **CardContent**, **CardFooter**: a bordered panel.
- **Badge** (`variant`: default, secondary, outline, success, warning, destructive): a pill or status tag.
- **Alert** (`variant`: default, success, warning, destructive) with **AlertTitle**, **AlertDescription**: a callout with an icon.
- **Table** (`caption`) with **TableHeader**, **TableBody**, **TableRow**, **TableHead**, **TableCell**: hairline rows that scroll sideways on a phone, inside the card, with a shadow on the edge that has more, so give number columns `className="k-num"`.
- **Tabs** (`defaultValue`, or `value` and `onValueChange` to control it) with **TabsList**, **TabsTrigger** (`value`), **TabsContent** (`value`): tabs, also the A/B/C variant switcher; arrow keys move between tabs.
- **Button** (`variant`: default, secondary, outline, ghost, destructive; `size`: default, sm, lg, icon): a button in five variants and four sizes. A link styled as one: `<a class="k-btn">`.
- **Separator** (`orientation`): a hairline.
- **Progress** (`value`, `max`, `label`): a bar for how far along.
- Not in shadcn:
  - **Stat** (`label`, `value`, `delta` or `hint`, `tone` up or down, children for a **Sparkline**): a number tile.
  - **Steps** with **Step** (`title`, children the sentence): a numbered plan down a line.
  - **DeviceFrame** (`kind` phone or desktop, `url`): a phone or a window around a picture or a page.
  - **Media** (`caption`): an image or SVG that opens large.
  - **CopyButton** (`text`, `label`): a code line with a button that copies it.
  - **Checklist** (`name`, `items`): ticks the page remembers, by `name`.
  - **ReplyForm** (`placeholder`, `button`): the form that sends the user's words to the session through Send; it shows the line Send answers with. Use it only when the user asked for a way to answer from the page.
  - **Icon** (`name`: check, x, arrow, copy, info, alert, clock, download): a small glyph.

## Charts

SVG, no library, refit to their width. Series colours are `--s1` to `--s5`; **seriesColor**`(i)` gives the i-th series colour.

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

- **The user's:** `~/.varnick/kit/`, used by every project's pages. It stays on this Mac: nothing commits or syncs it.
- **The project's:** `<project>/.varnick/kit/`, committed with the project, so everyone who works in it gets it (a client's colours, fonts, header). `<project>` is `$VARNICK_PROJECT`, else found as in SKILL.md.
- **Hold nothing private in either.** Scratch serves a layer's files like the page's own, so anyone a page is shared with by a link can read them, the user's included; and the project's goes to git.
- A folder that is a link is followed only where it stays reasonable: the project's must lead inside the project, and the user's must not lead to the home folder, to a folder that holds it, or to the top of a disk. Otherwise it is ignored.

**Read their catalogs before you build a page,** `catalog.md` in each folder (a line per piece: `- **Name**: what it is for`), and use a piece from there before writing your own. Most users have no folders yet: a missing folder or file is no error. A page uses a layer's pieces by the same import as Varnick's (`import { Timeline } from "varnick-kit/v1"`; Scratch's server merges the layers behind that one name), and its styles are already in the stylesheet a plain page links, so a plain page uses its classes.

**A layer is one flat folder** (no sub-folders). It holds:

- `Name.jsx`: a piece, exporting what a page imports (`export function Timeline() {…}`; a default export is the piece named for its file). Write `export function` or `export const` for each name, since the server reads the names from those lines (`export *` is not followed). Import only `react`, `react-dom`, the kit and files beside it (`./Timeline.css`): no package is installed for a layer, and the page and the kit share one React.
- `tokens.css`: tokens only, `:root { --accent: light-dark(#6d28d9, #b794f6); }`. Keep both halves of a colour. It comes before the layer's other styles.
- `Name.css` (any other `.css`): a piece's styles, reading the tokens (`var(--accent)`). Pieces and tokens both reach plain pages.
- Font files and pictures the styles name with `url(./brand.woff2)`: a layer may ship fonts of its own, and nothing is fetched. A plain name beside the stylesheet; each layer's files stay apart.
- `catalog.md`: the line per piece, `- **Name**: what it is for`, one line each. A `## Kind` heading groups the lines under it in the gallery (Shells, Layout, Pieces, Charts, Icons, or a kind of the layer's own); a line above every heading is a Piece, and a piece that replaces one of Varnick's with no heading of its own sits with it.
- `Name.example.jsx`: the piece's example, which the gallery draws once in light and once in dark: `export default function Example() { return <Timeline … />; }` with made-up data. Import the piece from its own file (`./Timeline.jsx`, so the gallery shows this piece even where another layer's replaces it) and anything else from the kit. Reserved for examples: it is never a piece, so don't name a piece `X.example`.
- Neither the catalog nor an example is served to a page or frozen (the gallery draws them; SKILL.md, beside this file, says how it is shown), and a file that is a link leading out of the folder is ignored. A piece with no catalog line, or with no example, shows in the gallery as missing it.

**Replacing is by exported name, not by file.** A `Card.jsx` that exports only `Card` replaces the Card and leaves Varnick's CardHeader, CardTitle and the rest as they are. To replace a family, export every part from the file (`Card`, `CardHeader`, `CardTitle`, `CardDescription`, `CardContent`, `CardFooter`), or the parts you don't write keep Varnick's styling beside your Card. Any name Varnick doesn't have is a new piece. For a name two files of a layer export, the file named for it wins.

**To build on the piece you replace,** import Varnick's own, which the merged name never gives back: `import { Card as VarnicksCard } from "varnick-kit/v1/varnick"`. Importing `"varnick-kit/v1"` from a piece gives the merged kit, your own piece included, so `Card` there is the one you are writing. Use either only inside functions, never to build a value when the module loads.

**A piece with a syntax error, or one that imports a file beside it that isn't there or a package that isn't installed, is left out** and the server logs it (`.vite.log` in the page's area), so only a page that uses it fails, and the page of a name it replaced gets Varnick's piece meanwhile. Fix it and it returns.

**Changing a layer changes every page that uses it,** which is the point of a restyle: "make my accent purple" is `tokens.css` in the user's folder (the project's for "this project"), and every page follows. Say once that freezing keeps a page as it is; freezing takes the merged result, layers included (a layer's fonts and pictures become data in a plain page).
