// make check-kit: the script that reads a round of markup (apps/scratch/skill/read-marks.ts). The seam is the page's CDP socket: a stand-in server on a local port answers
// Runtime.evaluate and Page.captureScreenshot with made-up snapshots and pictures and writes down every command it is sent, so what the script says to a page is checked without
// one. Nothing here touches a browser or a page anyone is looking at. Offline.
import { afterEach, describe, expect, test } from "bun:test";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { Cdp, bandsOf, placeOf, readMarks, readSnapshot, type Mark, type Rect } from "../apps/scratch/skill/read-marks.ts";
import { removeTempFolders, tempFolder } from "./kit-test-helpers";

afterEach(() => {
  removeTempFolders();
  for (const stop of stops.splice(0)) stop();
});
const stops: (() => void)[] = [];

const PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

type Page = {
  viewport: { w: number; h: number };
  scrollY: number;
  docHeight: number;
  drawing: boolean;
  typing: boolean;
  /** What window.__varnickMarkup() answers, given the scroll; null is a page with no layer. */
  layer: ((scroll: { x: number; y: number }) => unknown) | null;
};

/** A page that answers on a local WebSocket. `commands` is everything the script sent; `scrolls` is every scroll it asked for. */
function standIn(page: Page) {
  const commands: { method: string; params: any }[] = [];
  const scrolls: number[] = [];
  const clips: any[] = [];
  const server = Bun.serve({
    port: 0,
    fetch: (req, s) => (s.upgrade(req) ? undefined : new Response("no")),
    websocket: {
      message(ws, raw) {
        const { id, method, params } = JSON.parse(String(raw));
        commands.push({ method, params });
        const reply = (result: unknown) => ws.send(JSON.stringify({ id, result }));
        if (method === "Runtime.evaluate") {
          const scroll = /scrollTo\(\{ left: (-?\d+), top: (-?\d+)/.exec(params.expression);
          if (scroll) {
            page.scrollY = Math.min(Math.max(0, Number(scroll[2])), page.docHeight - page.viewport.h);
            scrolls.push(page.scrollY);
          }
          reply({ result: { value: page.layer ? page.layer({ x: 0, y: page.scrollY }) : null } });
        } else if (method === "Page.captureScreenshot") {
          clips.push(params.clip);
          reply({ data: PNG });
        } else ws.send(JSON.stringify({ id, error: { message: `not a command this stand-in knows: ${method}` } }));
      },
    },
  });
  stops.push(() => server.stop(true));
  return { url: `ws://127.0.0.1:${server.port}/devtools/page/T1`, commands, scrolls, clips, page };
}

const stroke = (over: Partial<Mark> = {}): Mark => ({
  id: 1, element: "cover#0", kind: "stroke", colour: "red", sent: true, points: 12,
  box: { x: 0.1, y: 0.1, w: 0.3, h: 0.1 }, under: [{ tag: "h1", ref: "k-title", text: "Quarterly results" }],
  region: { x: 140, y: 110, w: 120, h: 20 }, ...over,
});
const note = (over: Partial<Mark> = {}): Mark => ({
  id: 2, element: "cover#0", kind: "note", colour: "blue", sent: false, n: 1, text: "make the title larger",
  at: { x: 0.8, y: 0.9 }, under: [{ tag: "img", ref: "", text: "" }], region: { x: 400, y: 250, w: 190, h: 70 }, ...over,
});

/** A page with one element at (100, 90), 400 by 200, and the marks given. */
function pageWith(marks: Mark[], over: Partial<Page> = {}, box: Rect = { x: 100, y: 90, w: 400, h: 200 }): Page {
  const page: Page = {
    viewport: { w: 1000, h: 800 }, scrollY: 0, docHeight: 4000, drawing: false, typing: false,
    layer: (scroll) => ({
      version: 1,
      page: { title: "A draft", path: "/" },
      viewport: page.viewport,
      scroll,
      drawing: page.drawing,
      typing: page.typing,
      elements: [{ key: "cover#0", name: "cover", index: 0, label: "cover", present: true, box }],
      marks,
      last: [],
    }),
    ...over,
  };
  return page;
}

const read = (stand: ReturnType<typeof standIn>, options: { scroll?: boolean } = {}) => readMarks({ area: tempFolder("read-marks-"), socket: stand.url, settle: 0, ...options });

describe("what the script says to a page", () => {
  test("only reads and pictures: no input, no focus, no new target, whatever it does", async () => {
    const stand = standIn(pageWith([stroke(), note()], {}, { x: 100, y: 1500, w: 400, h: 200 }));
    await read(stand, { scroll: true });
    const methods = new Set(stand.commands.map((c) => c.method));
    expect([...methods].sort()).toEqual(["Page.captureScreenshot", "Runtime.evaluate"]);
    for (const { method } of stand.commands) expect(method).not.toMatch(/^Input\.|focus|bringToFront|createTarget|activate/i);
    // It never asks for a capture beyond the viewport, which came back blank in the pane.
    for (const { params } of stand.commands) expect(JSON.stringify(params)).not.toContain("captureBeyondViewport");
  });

  test("can't be made to send input: the client refuses any command it was not written to send", async () => {
    const stand = standIn(pageWith([]));
    const cdp = await Cdp.connect(stand.url);
    expect(() => cdp.call("Input.dispatchMouseEvent", { type: "mousePressed" })).toThrow("not a command this script sends");
    expect(() => cdp.call("Page.bringToFront", {})).toThrow();
    cdp.close();
    expect(stand.commands).toEqual([]);
  });
});

describe("what it pictures", () => {
  test("an element wholly on screen is one clip of the element, at about 1,500 pixels on its long side, and nothing scrolls", async () => {
    const stand = standIn(pageWith([stroke(), note()]));
    const round = await read(stand);
    expect(stand.scrolls).toEqual([]);
    expect(stand.clips).toHaveLength(1);
    expect(stand.clips[0]).toMatchObject({ x: 100, y: 90, width: 400, height: 200 });
    expect(stand.clips[0].scale * 400).toBeCloseTo(1500, 0);
    expect(round.pictures).toEqual(["cover.png"]);
    expect(readdirSync(round.dir).sort()).toEqual(["cover.png", "marks.json", "marks.txt"]);
  });

  test("the clip is in the screen's coordinates: the page's own position less where it is scrolled", async () => {
    const stand = standIn(pageWith([stroke(), note()], { scrollY: 50 }));
    await read(stand);
    expect(stand.clips[0]).toMatchObject({ x: 100, y: 40, width: 400, height: 200 });
  });

  test("an element off screen is scrolled into view once, pictured, and the scroll put back", async () => {
    const stand = standIn(pageWith([stroke(), note()], { scrollY: 120 }, { x: 100, y: 1500, w: 400, h: 200 }));
    const round = await read(stand, { scroll: true });
    expect(stand.scrolls).toHaveLength(2);
    expect(stand.scrolls[1]).toBe(120);
    expect(stand.page.scrollY).toBe(120);
    expect(round.scrolls).toBe(1);
    // The clip is where the element is after the scroll: inside the screen.
    const clip = stand.clips[0];
    expect(clip.y).toBeGreaterThanOrEqual(0);
    expect(clip.y + clip.height).toBeLessThanOrEqual(800);
    expect(clip.y).toBe(1500 - stand.scrolls[0]);
    expect(round.text).toContain("scrolled the page to picture it");
    expect(round.text).toContain("put back at 0,120");
  });

  test("with no scroll asked for, it pictures nothing off screen, scrolls nothing and says what it missed", async () => {
    const stand = standIn(pageWith([stroke(), note()], {}, { x: 100, y: 1500, w: 400, h: 200 }));
    const round = await read(stand);
    expect(stand.scrolls).toEqual([]);
    expect(stand.clips).toEqual([]);
    expect(round.pictures).toEqual([]);
    expect(round.text).toContain("off screen, so not pictured");
    expect(round.text).toContain("--scroll");
  });

  test("an element part on screen is pictured as far as it shows, and the rest is said to be missed", async () => {
    const stand = standIn(pageWith([stroke(), note()], { scrollY: 200 }, { x: 100, y: 90, w: 400, h: 200 }));
    const round = await read(stand);
    expect(stand.clips).toHaveLength(1);
    expect(stand.clips[0]).toMatchObject({ x: 100, y: 0, width: 400, height: 90 });
    expect(round.text).toContain("only the part on screen");
  });

  test("nothing scrolls while the user is drawing or writing a note, and the text says so", async () => {
    for (const state of [{ drawing: true }, { typing: true }]) {
      const stand = standIn(pageWith([stroke(), note()], state, { x: 100, y: 1500, w: 400, h: 200 }));
      const round = await read(stand, { scroll: true });
      expect(stand.scrolls).toEqual([]);
      expect(stand.clips).toEqual([]);
      expect(round.text).toContain("not scrolled to, since the user is");
    }
  });

  test("an element taller than the screen is pictured around its marks, in bands the screen can hold", async () => {
    const tall = { x: 0, y: 0, w: 1000, h: 3000 };
    const marks = [stroke({ region: { x: 100, y: 500, w: 200, h: 100 } }), note({ region: { x: 300, y: 2500, w: 150, h: 60 } })];
    const bands = bandsOf({ key: "cover#0", name: "cover", index: 0, label: "cover", present: true, box: tall }, marks, { w: 1000, h: 800 });
    expect(bands.length).toBeGreaterThan(1);
    for (const b of bands) expect(b.h).toBeLessThanOrEqual(800);
    expect(bands[0].y).toBeLessThanOrEqual(500);
    expect(bands.at(-1)!.y + bands.at(-1)!.h).toBeGreaterThanOrEqual(2560);
    const stand = standIn(pageWith(marks, { scrollY: 0 }, tall));
    const round = await read(stand, { scroll: true });
    expect(round.pictures).toEqual(bands.map((_, i) => `cover-${i + 1}.png`));
    expect(stand.page.scrollY).toBe(0);
    // Without leave to scroll, only what is on screen: the first band, and the rest is listed.
    const unsent = standIn(pageWith(marks, {}, tall));
    const plain = await read(unsent);
    expect(unsent.scrolls).toEqual([]);
    expect(plain.text).toContain("off screen");
  });

  test("a round's folder is the next number, and a second read does not overwrite the first", async () => {
    const area = tempFolder("read-marks-area-");
    const stand = standIn(pageWith([stroke(), note()]));
    const first = await readMarks({ area, socket: stand.url, settle: 0 });
    const second = await readMarks({ area, socket: stand.url, settle: 0 });
    expect(first.dir).toBe(join(area, "marks", "round-1"));
    expect(second.dir).toBe(join(area, "marks", "round-2"));
    expect(JSON.parse(readFileSync(join(first.dir, "marks.json"), "utf8")).version).toBe(1);
    expect(existsSync(join(second.dir, "cover.png"))).toBe(true);
  });
});

describe("what it prints", () => {
  test("each marked element, then each stroke with its colour, box, place and what is under it, then each note with its number, words and what it points at", async () => {
    const stand = standIn(pageWith([stroke(), note()]));
    const { text } = await read(stand);
    expect(text).toContain('Markup on "A draft" (/): 2 marks.');
    expect(text).toContain("cover: 400 x 200 at 100,90 on the page.");
    expect(text).toContain("stroke 1: red, 12 points, from 0.1,0.1 to 0.4,0.2 of the element, at the top left; over h1.k-title \"Quarterly results\"");
    expect(text).toContain('note 1: blue, "make the title larger", pinned at 0.8,0.9 of the element, at the bottom right (not sent yet); points at img');
    expect(text).toContain("pictures: ");
    expect(text).toContain("Saved in ");
  });

  test("a rough place is the third of the element the point is in", () => {
    expect([placeOf(0.1, 0.1), placeOf(0.5, 0.1), placeOf(0.9, 0.1), placeOf(0.1, 0.5), placeOf(0.5, 0.5), placeOf(0.9, 0.9), placeOf(0.5, 0.95)]).toEqual([
      "top left", "top", "top right", "left", "centre", "bottom right", "bottom",
    ]);
  });

  test("says when the user is in the middle of marking", async () => {
    const stand = standIn(pageWith([stroke()], { typing: true }));
    expect((await read(stand)).text).toContain("writing a note right now");
  });
});

describe("what snapshot it reads", () => {
  test("a version-1 snapshot with its optional parts missing is read", () => {
    const snap = readSnapshot({ version: 1, page: { path: "/" }, viewport: { w: 800, h: 600 }, marks: [{ id: 1, element: "a#0", kind: "stroke", colour: "red" }] });
    expect(snap).toMatchObject({ version: 1, page: { title: "", path: "/" }, scroll: { x: 0, y: 0 }, drawing: false, typing: false, elements: [], last: [] });
    expect(snap.marks[0].under).toEqual([]);
  });

  test("a snapshot of a version it doesn't know is refused, saying why", () => {
    expect(() => readSnapshot({ version: 2 })).toThrow("version 2");
    expect(() => readSnapshot({})).toThrow("version undefined");
  });

  test("a page with no layer is said to have none, and nothing is written", async () => {
    const stand = standIn(pageWith([], { layer: null }));
    const area = tempFolder("read-marks-none-");
    await expect(readMarks({ area, socket: stand.url, settle: 0 })).rejects.toThrow("no markup layer");
    expect(existsSync(join(area, "marks"))).toBe(false);
  });
});
