// Reads a round of markup from the Scratch page the user is looking at: what they drew and wrote, where, and a picture of each marked element. Run by Claude with bun when a Send
// says the marks are ready to read (SKILL.md, "Mark up a page"); `pane_read` on the Scratch pane gives the endpoint and the target:
//   bun read-marks.ts <area> <endpoint> <target> [--scroll] [--clip-origin screen|page] [--out <folder>]
// It prints the marks and saves the pictures and a copy of the marks in `<out>/round-<n>/` (n is the round's own number; reading it again overwrites), never in the area, which Scratch serves.
// It sends nothing but Runtime.evaluate (the page's snapshot, from kit.js's layer) and Page.captureScreenshot with a clip: no input, no focus, no new target. It scrolls the page only
// with --scroll, at most once for each marked element, never while the user is drawing or writing, and puts it back.
import { existsSync, mkdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve } from "node:path";

export type Rect = { x: number; y: number; w: number; h: number };
type Under = { tag: string; ref: string; text: string };
export type Mark = {
  id: number;
  element: string;
  kind: "stroke" | "note";
  colour: string;
  /** The round the mark was made in. */
  round?: number;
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
  /** The round the page is in now: the one its next marks belong to. */
  round?: number;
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
    round: raw.round,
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

/** The one picture of an element, in the page's pixels: the element whole when it fits the screen, else the stretch around its marks, as much as the screen holds, centred on them. */
export function pictureOf(element: Element, marks: Mark[], viewport: { w: number; h: number }): Rect {
  const box = element.box;
  const regions = marks.flatMap((m) => (m.region ? [m.region] : []));
  // A note's box may stick out of the element: the picture takes it in when the screen holds both.
  const whole = union([box, ...regions]);
  if (whole.w <= viewport.w && whole.h <= viewport.h) return whole;
  if (box.w <= viewport.w && box.h <= viewport.h) return box;
  const around = regions.length ? union(regions) : box;
  const w = Math.min(viewport.w, around.w + 2 * PAD);
  const h = Math.min(viewport.h, around.h + 2 * PAD);
  return { x: Math.max(0, around.x + around.w / 2 - w / 2), y: Math.max(0, around.y + around.h / 2 - h / 2), w, h };
}

/** What the marks of an element are called in the text, for saying which a picture left out. */
function namesOf(marks: Mark[]): Map<Mark, string> {
  const names = new Map<Mark, string>();
  for (const [i, m] of marks.filter((x) => x.kind === "stroke").entries()) names.set(m, `stroke ${i + 1}`);
  for (const m of marks.filter((x) => x.kind === "note")) names.set(m, `note ${m.n}`);
  return names;
}

const slug = (text: string) => text.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "page";
const PICTURE = 1500;
/** How many times the script looks again for the user to finish drawing or writing before it leaves the page where it is. */
const PATIENCE = 5;

/** Where a clip's x and y are measured from. `screen` is the viewport's corner, which the prototype's session used in the pane; `page` is the document's. Neither is checked in the pane on a scrolled page. */
export type ClipOrigin = "screen" | "page";
export const clipOrigins: ClipOrigin[] = ["screen", "page"];

export type Options = {
  area: string;
  socket: string;
  /** Where the round goes: outside the area, so Scratch never serves it. Default: a folder for the pane under the OS temp folder. */
  out?: string;
  /** May the page scroll to picture marks that are off screen? Only when the user has said so. */
  scroll?: boolean;
  clipOrigin?: ClipOrigin;
  /** How long to wait after a scroll, and between looks for the user to finish, in ms. */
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
  const origin = options.clipOrigin ?? "screen";
  const dir = roundFolder(options, snap);
  rmSync(dir, { recursive: true, force: true });
  mkdirSync(dir, { recursive: true });

  const notes: string[] = [];
  const pictures: string[] = [];
  const saved: Record<string, string[]> = {};
  let scrolls = 0;
  let scrolledShot: { x: number; y: number } | null = null;
  const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
  const current = async () => readSnapshot(await cdp.evaluate(readLayer));

  const shoot = async (file: string, rect: Rect, from: Snapshot) => {
    const scale = Math.min(4, Math.max(0.25, PICTURE / Math.max(rect.w, rect.h)));
    const at = origin === "screen" ? from.scroll : { x: 0, y: 0 };
    const shot = await cdp.call("Page.captureScreenshot", { format: "png", clip: { x: rect.x - at.x, y: rect.y - at.y, width: rect.w, height: rect.h, scale } });
    writeFileSync(join(dir, file), Buffer.from(shot.data, "base64"));
    if (from.scroll.x || from.scroll.y) scrolledShot = { ...from.scroll };
    pictures.push(file);
    return file;
  };

  const byElement = new Map<string, Mark[]>();
  for (const m of snap.marks) byElement.set(m.element, [...(byElement.get(m.element) ?? []), m]);
  for (const element of snap.elements) {
    const marks = byElement.get(element.key);
    if (!marks) continue;
    if (!element.present) { notes.push(`${element.label}: not on the page now, so not pictured.`); continue; }
    const picture = pictureOf(element, marks, snap.viewport);
    try {
      if (!inside(picture, view(snap)) && options.scroll) {
        // The user's strokes and notes come first: the page is left alone while they are drawing or writing.
        const now = await current();
        if (now.drawing || now.typing) {
          notes.push(`${element.label}: not scrolled to, since the user is ${now.drawing ? "drawing" : "writing a note"} now. Read again in a moment.`);
          continue;
        }
        snap = readSnapshot(await cdp.evaluate(scrollTo(picture.x - (snap.viewport.w - picture.w) / 2, picture.y - (snap.viewport.h - picture.h) / 2)));
        scrolls++;
        await sleep(options.settle ?? 200);
        snap = await current();
        notes.push(`${element.label}: scrolled the page once to picture it.`);
      }
      const shown = inside(picture, view(snap)) ? picture : intersect(picture, view(snap));
      if (!shown) {
        notes.push(`${element.label}: off screen, so not pictured. Ask the user to bring it on screen, or to say the page may scroll and read again with --scroll.`);
        continue;
      }
      saved[element.key] = [await shoot(`${slug(element.label)}.png`, shown, snap)];
      // What one picture can't hold is in the text alone.
      const names = namesOf(marks);
      const left = marks.filter((m) => m.region && !inside(m.region, shown)).map((m) => names.get(m));
      if (left.length) notes.push(`${element.label}: the picture leaves out ${left.join(", ")}; they are in the text above.`);
    } catch (error) {
      notes.push(`${element.label}: couldn't be pictured (${(error as Error).message}).`);
    }
  }

  // The page goes back where the user had it, unless they are drawing or writing: then it stays, and the text says so.
  if (scrolls) {
    let now = await current();
    for (let tries = 0; (now.drawing || now.typing) && tries < PATIENCE; tries++) {
      await sleep(options.settle ?? 400);
      now = await current();
    }
    if (now.drawing || now.typing) {
      notes.push(`The user is ${now.drawing ? "drawing" : "writing a note"}, so the page was left scrolled at ${now.scroll.x},${now.scroll.y}. They had it at ${start.x},${start.y}; scroll it back, or read again later and it is put back then.`);
    } else {
      const back = readSnapshot(await cdp.evaluate(scrollTo(start.x, start.y)));
      if (Math.abs(back.scroll.x - start.x) > 1 || Math.abs(back.scroll.y - start.y) > 1) notes.push(`The page could not be put back at ${start.x},${start.y}; it is at ${back.scroll.x},${back.scroll.y}.`);
      else notes.push(`The page was scrolled ${scrolls} time${scrolls === 1 ? "" : "s"} and put back at ${start.x},${start.y}.`);
    }
  }
  if (scrolledShot) {
    const s = scrolledShot as { x: number; y: number };
    const other = origin === "screen" ? "page" : "screen";
    notes.push(`A picture was taken of a page scrolled to ${s.x},${s.y}, with the clip measured from the ${origin}'s corner. That case is not verified in the pane: if a picture is blank, read again with --clip-origin ${other}.`);
  }

  const text = report(snap, { dir, saved, notes, origin });
  writeFileSync(join(dir, "marks.json"), JSON.stringify(snap, null, 1));
  writeFileSync(join(dir, "marks.txt"), text);
  return { text, dir, snapshot: snap, pictures, scrolls };
}

/** The round's number: the newest round the marks belong to, so a second read of the same round writes the same folder. */
export const roundOf = (snap: Snapshot) => (snap.marks.length ? Math.max(...snap.marks.map((m) => m.round ?? snap.round ?? 1)) : (snap.round ?? 1));

/** The round's folder, outside the area (a folder Scratch serves) and outside everything Vite may read: under `out`, or the pane's own folder in the OS temp folder. */
function roundFolder(options: Options, snap: Snapshot): string {
  if (!existsSync(options.area) || !statSync(options.area).isDirectory()) throw new Error(`${options.area} is not a folder`);
  const out = options.out ?? join(tmpdir(), "varnick-marks", slug(basename(realpathSync(options.area))));
  // The area's folder and the scratch root above it are what Scratch serves.
  const served = dirname(realpathSync(options.area));
  const from = relative(served, resolve(out));
  if (from === "" || (!from.startsWith("..") && !isAbsolute(from))) throw new Error(`${out} is inside ${served}, which Scratch serves; give --out a folder outside it`);
  return join(out, `round-${roundOf(snap)}`);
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

export function report(snap: Snapshot, extra: { dir?: string; saved?: Record<string, string[]>; notes?: string[]; origin?: ClipOrigin } = {}): string {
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
  if (extra.dir) lines.push("", `Saved in ${extra.dir} (marks.json, marks.txt and the pictures; clip origin: ${extra.origin ?? "screen"}). Read each picture, then change the page as the marks ask.`);
  return lines.join("\n");
}

if (import.meta.main) {
  const args = process.argv.slice(2);
  const flags = { scroll: false, clipOrigin: "screen" as ClipOrigin, out: undefined as string | undefined };
  const positional: string[] = [];
  let usage = false;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--scroll") flags.scroll = true;
    else if (args[i] === "--clip-origin" && clipOrigins.includes(args[i + 1] as ClipOrigin)) flags.clipOrigin = args[++i] as ClipOrigin;
    else if (args[i] === "--out" && args[i + 1]) flags.out = args[++i];
    else if (args[i].startsWith("--")) usage = true;
    else positional.push(args[i]);
  }
  const [area, endpoint, target, ...rest] = positional;
  if (usage || !area || !endpoint || rest.length || (!/^wss?:/.test(endpoint) && !target)) {
    console.error("usage: bun read-marks.ts <area> <endpoint> <target> [--scroll] [--clip-origin screen|page] [--out <folder>]   or   <area> <page websocket> [...]");
    process.exit(2);
  }
  try {
    const round = await readMarks({ area, socket: pageSocket(endpoint, target), ...flags });
    console.log(round.text);
  } catch (error) {
    console.error(`error: read-marks: ${(error as Error).message}`);
    process.exit(1);
  }
}
