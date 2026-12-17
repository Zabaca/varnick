# Varnick's kit, version v2

The pieces a Scratch page is built from. Names and props are shadcn's where shadcn has the piece; only what differs, and the pieces shadcn lacks, are written out. Light and dark follow the Mac; fonts are the Mac's own; nothing is fetched.

**React page:** `import { Card, CardHeader, CardTitle } from "varnick-kit/v2"`. That one import brings the stylesheet and the script.
**Plain HTML page:** `<link rel="stylesheet" href="/__varnick/kit/v2/kit.css">` and `<script src="/__varnick/kit/v2/kit.js" defer></script>`, then the class names: a piece is `k-` plus its name in lower case, a part adds its name (`k-card`, `k-card-header`), a variant adds its name (`k-badge k-badge-success`, `k-btn k-btn-outline k-btn-sm`, `k-alert k-alert-warning`). Every plain class is written out beside its piece below. Behaviour (tabs, copy, media, checklist, reply form, secret field, deck keys) works from the script with no setup.

## Shells

Version v1 is still served for pages written against it, with the same pieces, props and classes: its Page is one 44rem reading column and its Dashboard stops at 76rem. Everything below is v2; a page that names v1 keeps its look, and a new page names v2.

- **Page** (`column`): a page across the pane's full width (`k-page`), so a wide table or grid gets all of it; paragraphs and lists keep a readable line length of their own, without narrowing a card, table or grid. For a text page that should read as one reading column, write `<Page column>` (plain: `k-page k-page-column`). Its headings are a real scale, h1 the page's title, then h2 a section, h3 a subsection, h4 a label (set by `--text-heading`, `--text-h2`, `--text-h3`): write `<h1>` once and `<h2>` for each section, never an h2 for the title.
- **Dashboard** (`contained`) with **DashboardHeader** (`title`, `description`, children on the right): a header and a grid of cards across the pane's full width (`k-dashboard`, `k-dash-header`); `<Dashboard contained>` (plain: `k-dashboard k-dashboard-contained`) stops it at 76rem, centred. Its children (the header, a `k-grid` of stats, a card) are spaced down the page for you; the same heading scale applies.
- **Deck** (`title`) with **Slide** (`kicker`): slides that snap, move with the arrow keys, Page keys, space, Home and End, reflow to one column on a phone, print one per page, and have a dark mode; a counter sits in the bar. Plain: `k-deck` holding `k-slide` > `k-slide-inner`, a `k-deck-bar` with `data-kit-counter`; `k-kicker`, `k-lead` for the small label and the lead sentence. Make every deck from this, never a deck engine of your own.

## Layout

- **Stack** (`gap="lg"` for a wider one): a column with a gap. Plain: `k-stack`, `k-stack-lg`.
- **Row**: a wrapping row, aligned centre. Plain: `k-row`.
- **Grid** (`cols` 2, 3 or 4): two, three or four columns that fall to one on a phone. Plain: `k-grid` with `k-cols-2`, `k-cols-3` or `k-cols-4`; `k-col-span-2` on a child that takes two columns.
- Text classes: `k-muted`, `k-small`, `k-mono`, `k-num` (right-aligned figures), `k-title`, and `k-sr` for text only a screen reader gets.
- A badge, a button and a tab list keep their own width wherever they sit (a slide, a stack, a flex or grid column of your own); they are never stretched across it.

## Pieces

- **Card** with **CardHeader**, **CardTitle**, **CardDescription**, **CardContent**, **CardFooter**: a bordered panel. Plain: `k-card` holding `k-card-header` (with `k-card-title` and `k-card-description`), `k-card-content`, `k-card-footer`.
- **Badge** (`variant`: default, secondary, outline, success, warning, destructive): a pill or status tag. Plain: `k-badge` and one of `k-badge-default`, `k-badge-secondary`, `k-badge-outline`, `k-badge-success`, `k-badge-warning`, `k-badge-destructive`.
- **Alert** (`variant`: default, success, warning, destructive) with **AlertTitle**, **AlertDescription**: a callout with an icon. Plain: `k-alert` and `k-alert-success`, `k-alert-warning` or `k-alert-destructive` (none for the default), holding an icon (`<svg class="k-icon">`) and one `<div>` with `k-alert-title` and `k-alert-description`.
- **Table** (`caption`) with **TableHeader**, **TableBody**, **TableRow**, **TableHead**, **TableCell**: hairline rows that scroll sideways on a phone, inside the card, with a shadow on the edge that has more, so give number columns `className="k-num"`. Plain: `<div class="k-table-wrap"><table class="k-table">…</table></div>`; write the `k-table-wrap` div, which keeps the table the width of its card and scrolls it sideways when it is wider. A `k-table` with no wrapper spans its card on a wide screen but is not guarded there (a table wider than its card runs past it), and on a phone scrolls by itself without widening the page, though a table narrower than the phone then only reaches as far as its columns.
- **Tabs** (`defaultValue`, or `value` and `onValueChange` to control it) with **TabsList**, **TabsTrigger** (`value`), **TabsContent** (`value`): tabs, also the A/B/C variant switcher; arrow keys move between tabs. Plain: `<div data-kit-tabs>` holding a `k-tabs-list` (`role="tablist"`) of `k-tabs-trigger` buttons (`role="tab"`, `data-value`, `aria-selected`) and a `k-tabs-content` (`role="tabpanel"`, `data-value`) for each.
- **Button** (`variant`: default, secondary, outline, ghost, destructive; `size`: default, sm, lg, icon): a button in five variants and four sizes. A link styled as one: `<a class="k-btn">`. Plain: `k-btn` with `k-btn-secondary`, `k-btn-outline`, `k-btn-ghost` or `k-btn-destructive`, and `k-btn-sm`, `k-btn-lg` or `k-btn-icon`.
- **Separator** (`orientation`): a hairline. Plain: `k-separator`, `k-separator-vertical` (inside a `k-row`).
- **Progress** (`value`, `max`, `label`): a bar for how far along. Plain: `<div class="k-progress" style="--value:40%"><span></span></div>`.
- A form field is `<input class="k-field">`, `<textarea class="k-field">` or `<select class="k-field">`: a bordered input in the page's own tokens.
- Not in shadcn:
  - **Stat** (`label`, `value`, `delta` or `hint`, `tone` up or down, children for a **Sparkline**): a number tile. Plain: `k-stat` holding `k-stat-label`, `k-stat-value` and `k-stat-foot` (the change or the hint, written in a `<span>`, and a sparkline at its end); the change is `k-delta-up` (the accent) or `k-delta-down` on that span.
  - **Steps** with **Step** (`title`, children the sentence): a numbered plan down a line. Plain: `<ol class="k-steps">` of `<li class="k-step">`, each with a `k-step-title` and an optional `k-step-body`; the numbers and the line are the stylesheet's.
  - **DeviceFrame** (`kind` phone or desktop, `url`): a phone or a window around a picture or a page. Plain: `k-device k-device-phone` or `k-device k-device-desktop`, holding a `k-device-screen`; the desktop one has a `k-device-bar` first (three `<i>` and a `<span>` for the address).
  - **Media** (`caption`): an image or SVG that opens large. Plain: `<figure class="k-media">` with a `<button class="k-media-frame" data-kit-media>` around the picture and a `<figcaption>`; the script makes the `k-lightbox` that opens it.
  - **CopyButton** (`text`, `label`): a code line with a button that copies it. Plain: `<div class="k-copy"><code>…</code><button class="k-btn k-btn-outline k-btn-sm" data-kit-copy="the text">` with `<span data-kit-label>Copy</span>` inside.
  - **Checklist** (`name`, `items`): ticks the page remembers, by `name`. Plain: `<ul class="k-checklist" data-kit-check="name">` of `<li><label><input type="checkbox"><span>…</span></label></li>`.
  - **ReplyForm** (`placeholder`, `button`): the form that sends the user's words to the session through Send; it shows the line Send answers with. Use it only when the user asked for a way to answer from the page. Plain: `<form class="k-reply" data-kit-reply>` with a `<textarea class="k-field">`, a button and a `<span class="k-reply-status" role="status">`.
  - **SecretField** (`dest`, `onStored`): a field for a secret that goes to a destination, never to the session (a key or a token, kept on this Mac). It is a frame Varnick draws, with the destination's name and description in Varnick's words, so nothing in it is the page's to set or read. `dest` is `keychain:<name>` (the Mac's Keychain, no setup) or the id of a destination in the user's list or the project's; SKILL.md ("Ask for a secret") says how to choose, and that a secret is asked for only through this piece. `onStored` hears that one was stored, never the value. `example:<name>` draws the field with no destination, which stores nothing and says so (the gallery's; never to ask for a secret). Plain: `<iframe class="k-secret" data-kit-secret="keychain:<name>" title="Secret field"></iframe>`; the script gives the frame its address and carries what it seals, so a plain page needs `kit.js`.
  - **Icon** (`name`: check, x, arrow, copy, info, alert, clock, download): a small glyph. Plain: an `<svg class="k-icon" viewBox="0 0 16 16">` with the glyph's path inside (the React Icon draws them).

## Charts

SVG, no library, refit to their width. Series colours are `--s1` to `--s5`; **seriesColor**`(i)` gives the i-th series colour. Series 1 is the accent (`--s1: var(--accent)`), so a layer that changes `--accent` changes the first series along with every button and badge, and nothing else; to part them, or to change the others, set `--s1` to `--s5` in `tokens.css` as colours (`--s2: light-dark(#0f766e, #5eead4);`, each readable on a card in both themes). When the accent you choose is near the hue of another series (a blue accent beside `--s2`, an orange one beside `--s3`), two lines or bars would look alike: give `--s1`, or that other series, a colour of its own in `tokens.css`. The gallery's Tokens section warns when series 1 is close to another series. One chart can also take a colour of its own: `color` on **BarChart**, **Sparkline** and **Meter**, and on an item of `series` or `keys`.

- **BarChart** (`data` `[{label, value}]`, `height`, `color`, `title`): one series, values on the bars.
- **LineChart** (`labels`, `series` `[{name, values}]`, `height`, `title`): lines over a faint area, last value written.
- **Sparkline** (`values`, `width`, `height`): a small line for a tile.
- **Meter** (`value`, `max`, `label`, `unit`, `size`): a ring with the value in it.
- **StackedBar** (`rows` `[{label, parts}]`, `keys` `[{name}]`, `title`) with its **Legend** (`keys`): a bar per row split into parts.
- Plain page, CSS alone: a bar chart is `k-bars` > `div` > `span`, `k-bars-track` > `i style="--value:70%"`, `span.k-num`; a meter is `<div class="k-ring" style="--value:71%"><span>71%</span></div>`. Both draw in series 1.
- Plain classes of the React charts, for an SVG you draw by hand: `k-chart` around the `<svg>`, `k-axis` (an axis label), `k-value` (a value written on a mark), `k-gridline`, `k-meter-label`, `k-meter-value`; `k-legend` of `<span><i style="background:var(--s2)"></i>name</span>` is the legend.

## Markup

Not a piece: one attribute that lets the user draw and write numbered notes on the page. SKILL.md ("Mark up a page") says when to turn it on and how to read what they mark.

- `data-kit-markup="<name>"` on an element, or on the body for the whole page, makes it markable, the same in a React page (write the attribute in JSX; there is no component) and a plain one. On a deck, or a page that holds one, each slide is marked on its own. `<name>` is the page's own word for these marks, which the page keeps under it.
- `kit.js` does the rest, and only for a page with the attribute, so a page that keeps its own styling can link `kit.js` alone and is not restyled. The layer adds one element, `k-mk`, under `<html>` and outside the page's own elements (a page may hide it in a print stylesheet of its own), a stylesheet link in `<head>` (`/__varnick/kit/v2/markup.css`), and the page function `window.__varnickMarkup` that the reading script calls. Take the attribute off and all three go.

## Tokens

Change one on `:root` or on an element and every piece follows, except the chart series, which follow `:root` only (a layer's `tokens.css` is that). Colours: `--bg --panel --line --text --muted --accent --accent-fg --warn --danger --button --fill`, and the series `--s1`..`--s5`. Type: `--font --mono --serif`, `--text-small --text-body --text-title --text-heading --text-h2 --text-h3 --text-stat --text-display`. Shape: `--radius --radius-control --gutter --focus --shadow`. A colour is a `light-dark(light, dark)` pair, and both halves are always written. Pin a theme with `data-theme="light"` or `"dark"` on `<html>`.

## Layers: the user's own and the project's

Two folders can sit above Varnick's, and for a piece's name the nearest wins: the project's, then the user's, then Varnick's. Tokens cascade the same way, so a layer that sets only a colour changes only that colour, in every piece.

- **The user's:** `~/.varnick/kit/`, used by every project's pages. It stays on this Mac: nothing commits or syncs it.
- **The project's:** `<project>/.varnick/kit/`, committed with the project, so everyone who works in it gets it (a client's colours, fonts, header). `<project>` is `$VARNICK_PROJECT`, else found as in SKILL.md.
- **Hold nothing private in either.** Scratch serves a layer's files like the page's own, so anyone a page is shared with by a link can read them, the user's included; and the project's goes to git.
- A folder that is a link is followed only where it stays reasonable: the project's must lead inside the project, and the user's must not lead to the home folder, to a folder that holds it, or to the top of a disk. Otherwise it is ignored.

**Read their catalogs before you build a page,** `catalog.md` in each folder (a line per piece: `- **Name**: what it is for`), and use a piece from there before writing your own. Most users have no folders yet: a missing folder or file is no error. A page uses a layer's pieces by the same import as Varnick's (`import { Timeline } from "varnick-kit/v2"`; Scratch's server merges the layers behind that one name), and its styles are already in the stylesheet a plain page links, so a plain page uses its classes.

**A layer is one flat folder** (no sub-folders). It holds:

- `Name.jsx`: a piece, exporting what a page imports (`export function Timeline() {…}`; a default export is the piece named for its file). Write `export function` or `export const` for each name, since the server reads the names from those lines (`export *` is not followed). Import only `react`, `react-dom`, the kit and files beside it (`./Timeline.css`): no package is installed for a layer, and the page and the kit share one React.
- `tokens.css`: tokens only, `:root { --accent: light-dark(#6d28d9, #b794f6); }`. It comes before the layer's other styles.
- `Name.css` (any other `.css`): a piece's styles, reading the tokens (`var(--accent)`). Pieces and tokens both reach plain pages.
- Font files and pictures the styles name with `url(./brand.woff2)`: a layer may ship fonts of its own, and nothing is fetched. A plain name beside the stylesheet; each layer's files stay apart.
- `catalog.md`: the line per piece, `- **Name**: what it is for`, one line each. A `## Kind` heading groups the lines under it in the gallery (Shells, Layout, Pieces, Charts, Icons, or a kind of the layer's own); a line above every heading is a Piece, and a piece that replaces one of Varnick's with no heading of its own sits with it.
- `Name.example.jsx`: the piece's example, which the gallery draws once in light and once in dark: `export default function Example() { return <Timeline … />; }` with made-up data. Import the piece from its own file (`./Timeline.jsx`, so the gallery shows this piece even where another layer's replaces it) and anything else from the kit. Reserved for examples: it is never a piece, so don't name a piece `X.example`.
- Neither the catalog nor an example is served to a page or frozen (the gallery draws them; SKILL.md, beside this file, says how it is shown), and a file that is a link leading out of the folder is ignored. A piece with no catalog line, or with no example, shows in the gallery as missing it.

**Replacing is by exported name, not by file.** A `Card.jsx` that exports only `Card` replaces the Card and leaves Varnick's CardHeader, CardTitle and the rest as they are. To replace a family, export every part from the file (`Card`, `CardHeader`, `CardTitle`, `CardDescription`, `CardContent`, `CardFooter`), or the parts you don't write keep Varnick's styling beside your Card. Any name Varnick doesn't have is a new piece. For a name two files of a layer export, the file named for it wins.

**To build on the piece you replace,** import Varnick's own, which the merged name never gives back: `import { Card as VarnicksCard } from "varnick-kit/v2/varnick"`. Importing `"varnick-kit/v2"` from a piece gives the merged kit, your own piece included, so `Card` there is the one you are writing. Use either only inside functions, never to build a value when the module loads.

**A piece with a syntax error, or one that imports a file beside it that isn't there or a package that isn't installed, is left out** and the server logs it (`.vite.log` in the page's area), so only a page that uses it fails, and the page of a name it replaced gets Varnick's piece meanwhile. Fix it and it returns.

**Changing a layer changes every page that uses it,** which is the point of a restyle: "make my accent purple" is `tokens.css` in the user's folder (the project's for "this project"), and every page follows. Say once that freezing keeps a page as it is; freezing takes the merged result, layers included (a layer's fonts and pictures become data in a plain page).
