// Reads a round of markup from the Scratch page the user is looking at: what they drew and wrote, where, and a picture of each marked element. Run by Claude with bun, when a
// Send says the marks are ready to read (SKILL.md, "Mark up a page", says when and what to do with it); `pane_read` on the Scratch pane gives the endpoint and the target:
//   bun read-marks.ts <area> <endpoint> <target> [--scroll]
//   bun read-marks.ts <area> <page websocket> [--scroll]
// It prints each marked element and then each stroke and note, and saves the pictures and a copy of the marks in `<area>/marks/round-<n>/`.
// It never sends input (no mouse, key or touch event), never focuses or activates anything and opens no target: the only commands it sends are Runtime.evaluate (the page's own
// snapshot, which kit.js's layer provides) and Page.captureScreenshot with a clip. It changes nothing on the page, except with --scroll: then, once for each place it must look, it
// scrolls an off-screen mark into view, pictures it and scrolls the page back, and never while the user is drawing or writing a note. Without --scroll it pictures what is on
// screen and lists what it missed. Say --scroll only once the user has said the session may scroll their page.
import { existsSync, mkdirSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export type Rect = { x: number; y: number; w: number; h: number };
type Under = { tag: string; ref: string; text: string };
export type Mark = {
  id: number;
  element: string;
  kind: "stroke" | "note";
  colour: string;
  sent: boolean;
  under: Under[];
  points?: number;
  /** A stroke's box, as fractions of its element. */
  box?: Rect;
  n?: number;
  text?: string;
  /** A note's pin, as fractions of its element. */
  at?: { x: number; y: number };
  /** Where the mark is on the page, in the page's pixels. */
  region?: Rect;
};
export type Element = { key: string; name: string; index: number; label: string; present: boolean; box: Rect };
export type Snapshot = {
  version: number;
  page: { title: string; path: string };
  viewport: { w: number; h: number };
  scroll: { x: number; y: number };
  drawing: boolean;
  typing: boolean;
  elements: Element[];
  marks: Mark[];
  last: Mark[];
};

/** Every version of the snapshot a page could carry, each read into the newest shape. A page with a newer layer than this script is told so, not guessed at. */
const readers: Record<number, (raw: any) => Snapshot> = {
  1: (raw) => ({
    version: 1,
    page: { title: raw.page?.title ?? "", path: raw.page?.path ?? "" },
    viewport: { w: raw.viewport?.w ?? 0, h: raw.viewport?.h ?? 0 },
    scroll: { x: raw.scroll?.x ?? 0, y: raw.scroll?.y ?? 0 },
    drawing: !!raw.drawing,
    typing: !!raw.typing,
    elements: raw.elements ?? [],
    marks: (raw.marks ?? []).map((m: Mark) => ({ ...m, under: m.under ?? [] })),
    last: (raw.last ?? []).map((m: Mark) => ({ ...m, under: m.under ?? [] })),
  }),
};

export function readSnapshot(raw: any): Snapshot {
  const version = raw?.version;
  const read = typeof version === "number" ? readers[version] : undefined;
  if (!read) throw new Error(`the page's markup layer is version ${version}, which this script does not read; refresh the Scratch skill (a newer Varnick has a newer script)`);
  return read(raw);
}

// What the script may say to the page. Nothing else is ever sent, and nothing here can send input.
const allowed = new Set(["Runtime.evaluate", "Page.captureScreenshot"]);

export class Cdp {
  private id = 0;
  private waits = new Map<number, (message: any) => void>();
  private constructor(private socket: WebSocket) {
    socket.onmessage = (event) => {
      const message = JSON.parse(String(event.data));
      if (message.id !== undefined) this.waits.get(message.id)?.(message);
    };
  }
  static async connect(url: string): Promise<Cdp> {
    const socket = new WebSocket(url);
    await new Promise<void>((resolve, reject) => {
      socket.onopen = () => resolve();
      socket.onerror = () => reject(new Error(`couldn't connect to ${url}; read the pane again (pane_read) for a fresh endpoint`));
    });
    return new Cdp(socket);
  }
  call(method: string, params: Record<string, unknown>): Promise<any> {
    if (!allowed.has(method)) throw new Error(`${method} is not a command this script sends`);
    return new Promise((resolve, reject) => {
      const id = ++this.id;
      this.waits.set(id, (message) => {
        this.waits.delete(id);
        if (message.error) reject(new Error(`${method}: ${message.error.message}`));
        else resolve(message.result);
      });
      this.socket.send(JSON.stringify({ id, method, params }));
    });
  }
  /** The value an expression gives, read by value. */
  async evaluate(expression: string): Promise<any> {
    const result = await this.call("Runtime.evaluate", { expression, returnByValue: true });
    if (result.exceptionDetails) throw new Error(`the page raised an error: ${result.exceptionDetails.exception?.description ?? result.exceptionDetails.text}`);
    return result.result?.value;
  }
  close() {
    this.socket.close();
  }
}

export const pageSocket = (endpoint: string, target?: string) =>
  /^wss?:/.test(endpoint) ? endpoint : `${endpoint.replace(/^http/, "ws").replace(/\/+$/, "")}/devtools/page/${target}`;

const readLayer = "typeof window.__varnickMarkup === 'function' ? window.__varnickMarkup() : null";
// A scroll that is not smooth, since the kit's decks scroll smoothly and a picture must wait for nothing; it answers with the snapshot as it is then.
const scrollTo = (x: number, y: number) => `(window.scrollTo({ left: ${Math.round(x)}, top: ${Math.round(y)}, behavior: 'instant' }), ${readLayer})`;

// ---- what to picture

const union = (rects: Rect[]): Rect => {
  const x0 = Math.min(...rects.map((r) => r.x));
  const y0 = Math.min(...rects.map((r) => r.y));
  return { x: x0, y: y0, w: Math.max(...rects.map((r) => r.x + r.w)) - x0, h: Math.max(...rects.map((r) => r.y + r.h)) - y0 };
};
const intersect = (a: Rect, b: Rect): Rect | null => {
  const x = Math.max(a.x, b.x);
  const y = Math.max(a.y, b.y);
  const w = Math.min(a.x + a.w, b.x + b.w) - x;
  const h = Math.min(a.y + a.h, b.y + b.h) - y;
  return w > 0.5 && h > 0.5 ? { x, y, w, h } : null;
};
const view = (s: Snapshot): Rect => ({ x: s.scroll.x, y: s.scroll.y, w: s.viewport.w, h: s.viewport.h });
const inside = (r: Rect, v: Rect) => r.x >= v.x - 0.5 && r.y >= v.y - 0.5 && r.x + r.w <= v.x + v.w + 0.5 && r.y + r.h <= v.y + v.h + 0.5;
const PAD = 24;

/** The parts of an element to picture, in the page's pixels: the element whole when it fits the screen, else the stretch around its marks, in bands no taller than the screen. */
export function bandsOf(element: Element, marks: Mark[], viewport: { w: number; h: number }): Rect[] {
  const box = element.box;
  if (box.w <= viewport.w && box.h <= viewport.h) return [box];
  const regions = marks.flatMap((m) => (m.region ? [m.region] : []));
  const around = regions.length ? union(regions) : box;
  const x = Math.max(0, around.x - PAD);
  const y = Math.max(0, around.y - PAD);
  const w = Math.min(viewport.w, around.x + around.w + PAD - x);
  const total = around.y + around.h + PAD - y;
  const n = Math.max(1, Math.ceil(total / viewport.h));
  return Array.from({ length: n }, (_, i) => ({ x, y: y + (i * total) / n, w, h: total / n }));
}

const slug = (text: string) => text.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "page";
const PICTURE = 1500;

export type Options = {
  area: string;
  socket: string;
  /** May the page scroll to picture marks that are off screen? Only when the user has said so. */
  scroll?: boolean;
  /** How long the page gets to draw after a scroll, in ms. */
  settle?: number;
};

export type Round = { text: string; dir: string; snapshot: Snapshot; pictures: string[]; scrolls: number };

export async function readMarks(options: Options): Promise<Round> {
  const cdp = await Cdp.connect(options.socket);
  try {
    return await read(cdp, options);
  } finally {
    cdp.close();
  }
}

async function read(cdp: Cdp, options: Options): Promise<Round> {
  const first = await cdp.evaluate(readLayer);
  if (!first) throw new Error("this page has no markup layer: it needs `data-kit-markup` on an element and the kit's script (kit.md, Markup)");
  let snap = readSnapshot(first);
  const start = { x: snap.scroll.x, y: snap.scroll.y };
  const dir = nextRound(options.area);
  mkdirSync(dir, { recursive: true });

  const notes: string[] = [];
  const pictures: string[] = [];
  const saved: Record<string, string[]> = {};
  let scrolls = 0;
  const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

  const shoot = async (file: string, rect: Rect, from: Snapshot) => {
    const scale = Math.min(4, Math.max(0.25, PICTURE / Math.max(rect.w, rect.h)));
    const shot = await cdp.call("Page.captureScreenshot", { format: "png", clip: { x: rect.x - from.scroll.x, y: rect.y - from.scroll.y, width: rect.w, height: rect.h, scale } });
    writeFileSync(join(dir, file), Buffer.from(shot.data, "base64"));
    pictures.push(file);
    return file;
  };

  const byElement = new Map<string, Mark[]>();
  for (const m of snap.marks) byElement.set(m.element, [...(byElement.get(m.element) ?? []), m]);
  for (const element of snap.elements) {
    const marks = byElement.get(element.key);
    if (!marks) continue;
    if (!element.present) { notes.push(`${element.label}: not on the page now, so not pictured.`); continue; }
    const bands = bandsOf(element, marks, snap.viewport);
    const files: string[] = [];
    for (const [i, band] of bands.entries()) {
      const name = `${slug(element.label)}${bands.length > 1 ? `-${i + 1}` : ""}.png`;
      try {
        if (!inside(band, view(snap)) && options.scroll) {
          // The user's strokes and notes come first: the page is left alone while they are drawing or writing.
          const now = readSnapshot(await cdp.evaluate(readLayer));
          if (now.drawing || now.typing) {
            notes.push(`${element.label}${bands.length > 1 ? `, part ${i + 1}` : ""}: not scrolled to, since the user is ${now.drawing ? "drawing" : "writing a note"} now. Read again in a moment.`);
            continue;
          }
          snap = readSnapshot(await cdp.evaluate(scrollTo(band.x - (snap.viewport.w - band.w) / 2, band.y - (snap.viewport.h - band.h) / 2)));
          scrolls++;
          await sleep(options.settle ?? 200);
          snap = readSnapshot(await cdp.evaluate(readLayer));
          notes.push(`${element.label}${bands.length > 1 ? `, part ${i + 1}` : ""}: scrolled the page to picture it.`);
        }
        const shown = inside(band, view(snap)) ? band : intersect(band, view(snap));
        if (!shown) {
          notes.push(`${element.label}${bands.length > 1 ? `, part ${i + 1}` : ""}: off screen, so not pictured. Ask the user to bring it on screen, or to say the page may scroll and read again with --scroll.`);
          continue;
        }
        files.push(await shoot(name, shown, snap));
        if (shown !== band) notes.push(`${element.label}${bands.length > 1 ? `, part ${i + 1}` : ""}: only the part on screen is pictured; marks outside it are in the text alone.`);
      } catch (error) {
        notes.push(`${element.label}: couldn't be pictured (${(error as Error).message}).`);
      }
    }
    saved[element.key] = files;
  }

  // The page goes back where the user had it.
  if (scrolls) {
    const back = readSnapshot(await cdp.evaluate(scrollTo(start.x, start.y)));
    if (Math.abs(back.scroll.x - start.x) > 1 || Math.abs(back.scroll.y - start.y) > 1) notes.push(`The page could not be put back at ${start.x},${start.y}; it is at ${back.scroll.x},${back.scroll.y}.`);
    else notes.push(`The page was scrolled ${scrolls} time${scrolls === 1 ? "" : "s"} and put back at ${start.x},${start.y}.`);
  }

  const text = report(snap, { dir, saved, notes });
  writeFileSync(join(dir, "marks.json"), JSON.stringify(snap, null, 1));
  writeFileSync(join(dir, "marks.txt"), text);
  return { text, dir, snapshot: snap, pictures, scrolls };
}

/** The next round's folder: one more than the highest `round-N` the area has. */
function nextRound(area: string): string {
  if (!existsSync(area) || !statSync(area).isDirectory()) throw new Error(`${area} is not a folder`);
  const marks = join(area, "marks");
  const taken = existsSync(marks) ? readdirSync(marks).flatMap((name) => /^round-(\d+)$/.exec(name)?.[1] ?? []).map(Number) : [];
  return join(marks, `round-${Math.max(0, ...taken) + 1}`);
}

// ---- what to say

const thirds = (v: number) => (v < 1 / 3 ? 0 : v > 2 / 3 ? 2 : 1);
/** A rough place in an element, "top right", from a point as fractions of it. */
export function placeOf(x: number, y: number): string {
  const column = ["left", "", "right"][thirds(x)];
  const row = ["top", "", "bottom"][thirds(y)];
  return [row, column].filter(Boolean).join(" ") || "centre";
}
const fraction = (n: number) => String(Math.round(n * 100) / 100);
const quote = (text: string) => `"${text.replace(/\s+/g, " ").trim()}"`;
const words = (under: Under[]) => (under.length ? under.map((u) => `${u.tag}${u.ref ? (u.ref.startsWith("#") ? u.ref : "." + u.ref) : ""}${u.text ? " " + quote(u.text) : ""}`).join("; ") : "nothing the page names");

export function report(snap: Snapshot, extra: { dir?: string; saved?: Record<string, string[]>; notes?: string[] } = {}): string {
  const lines = [`Markup on ${quote(snap.page.title || snap.page.path)} (${snap.page.path}): ${snap.marks.length} mark${snap.marks.length === 1 ? "" : "s"}.`];
  if (snap.drawing || snap.typing) lines.push(`The user is ${snap.drawing ? "drawing" : "writing a note"} right now, so these marks may not be finished.`);
  for (const element of snap.elements) {
    const marks = snap.marks.filter((m) => m.element === element.key);
    if (!marks.length) continue;
    const b = element.box;
    lines.push("", `${element.label}: ${Math.round(b.w)} x ${Math.round(b.h)} at ${Math.round(b.x)},${Math.round(b.y)} on the page.`);
    const strokes = marks.filter((m) => m.kind === "stroke");
    const notes = marks.filter((m) => m.kind === "note");
    for (const [i, m] of strokes.entries()) {
      const r = m.box ?? { x: 0, y: 0, w: 0, h: 0 };
      lines.push(`  stroke ${i + 1}: ${m.colour}, ${m.points ?? 0} point${m.points === 1 ? "" : "s"}, from ${fraction(r.x)},${fraction(r.y)} to ${fraction(r.x + r.w)},${fraction(r.y + r.h)} of the element, at the ${placeOf(r.x + r.w / 2, r.y + r.h / 2)}${m.sent ? "" : " (not sent yet)"}; over ${words(m.under)}`);
    }
    for (const m of notes) {
      lines.push(`  note ${m.n}: ${m.colour}, ${quote(m.text ?? "")}, pinned at ${fraction(m.at?.x ?? 0)},${fraction(m.at?.y ?? 0)} of the element, at the ${placeOf(m.at?.x ?? 0.5, m.at?.y ?? 0.5)}${m.sent ? "" : " (not sent yet)"}; points at ${words(m.under)}`);
    }
    const files = extra.saved?.[element.key] ?? [];
    if (extra.dir && files.length) lines.push(`  pictures: ${files.map((f) => join(extra.dir!, f)).join(", ")}`);
  }
  if (snap.last.length) lines.push("", `The last round's ${snap.last.length} mark${snap.last.length === 1 ? " is" : "s are"} kept in the snapshot's "last" list, not shown here.`);
  for (const note of extra.notes ?? []) lines.push("", note);
  if (extra.dir) lines.push("", `Saved in ${extra.dir} (marks.json, marks.txt and the pictures). Read each picture, then change the page as the marks ask.`);
  return lines.join("\n");
}

if (import.meta.main) {
  const args = process.argv.slice(2);
  const scroll = args.includes("--scroll");
  const [area, endpoint, target, ...rest] = args.filter((a) => a !== "--scroll");
  if (!area || !endpoint || rest.length || (!/^wss?:/.test(endpoint) && !target)) {
    console.error("usage: bun read-marks.ts <area> <endpoint> <target> [--scroll]   or   bun read-marks.ts <area> <page websocket> [--scroll]");
    process.exit(2);
  }
  try {
    const round = await readMarks({ area, socket: pageSocket(endpoint, target), scroll });
    console.log(round.text);
  } catch (error) {
    console.error(`error: read-marks: ${(error as Error).message}`);
    process.exit(1);
  }
}
