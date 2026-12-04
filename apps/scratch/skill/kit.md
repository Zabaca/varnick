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
