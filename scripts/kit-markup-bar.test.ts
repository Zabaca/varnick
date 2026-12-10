// make check-kit: where the markup bar sits, measured in a real headless Chromium (kit-markup.test.ts has no layout, so it cannot say). The page is served from a throwaway local server on
// loopback with a stub for the Send route, and it clicks its own buttons from inside itself; nothing here touches a browser or a page anyone is using. It needs a headless Chromium: VARNICK_TEST_CHROMIUM names
// one, else the Playwright cache is searched; with none the tests are skipped and say so. Offline.
import { describe, expect, test } from "bun:test";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const kit = join(import.meta.dirname, "../apps/scratch/kit/v1");

/** A headless Chromium to measure with, or null. */
function chromium(): string | null {
  const named = process.env.VARNICK_TEST_CHROMIUM;
  if (named) return existsSync(named) ? named : null;
  for (const cache of [join(homedir(), "Library/Caches/ms-playwright"), join(homedir(), ".cache/ms-playwright")]) {
    if (!existsSync(cache)) continue;
    for (const folder of readdirSync(cache).filter((f) => f.startsWith("chromium_headless_shell-")).sort().reverse()) {
      for (const sub of readdirSync(join(cache, folder)).filter((f) => f.startsWith("chrome-headless-shell"))) {
        const binary = join(cache, folder, sub, "chrome-headless-shell");
        if (existsSync(binary)) return binary;
      }
    }
  }
  return null;
}
const browser = chromium();
if (!browser) console.warn("kit-markup-bar: no headless Chromium found (set VARNICK_TEST_CHROMIUM); the bar's layout is not measured");

// What the page does and measures; it writes the answer into the page, which --dump-dom prints.
const driver = `
const q = (w) => document.querySelector('.k-mk [data-mk="' + w + '"]');
const rect = (el) => { const r = el.getBoundingClientRect(); return { x: Math.round(r.left * 10) / 10, y: Math.round(r.top * 10) / 10, w: Math.round(r.width * 10) / 10, h: Math.round(r.height * 10) / 10 }; };
const states = [];
const note = (state) => states.push({ state, mark: rect(q("mark")), bar: rect(q("bar")), send: q("send").hidden ? null : rect(q("send")) });
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const draw = () => {
  const over = document.querySelector('[data-mk="over"]'), r = over.getBoundingClientRect();
  const ev = (t, x, y) => over.dispatchEvent(new PointerEvent(t, { clientX: x, clientY: y, pointerId: 1, pointerType: "mouse", isPrimary: true, bubbles: true }));
  ev("pointerdown", r.left + 40, r.top + 60); ev("pointermove", r.left + 160, r.top + 100); ev("pointerup", r.left + 160, r.top + 100);
};
setTimeout(async () => {
  const flipAtLoad = document.querySelector(".k-mk").getAttribute("data-flip");
  note("on");
  q("mark").click(); note("off");
  q("mark").click(); note("on again");
  draw(); q("mark").click(); note("off, a mark waiting");
  q("send").click(); await wait(200); note("off, after Send (a status line)");
  q("mark").click(); note("on, with a status line");
  q("view").click(); note("on, the menu open");
  q("hide").click(); q("view").click(); q("mark").click(); note("off, marks hidden");
  q("mark").click(); note("on again, marks shown");
  const tools = ["move", "pen", "note", "undo", "clear", "view", "send"].map((w) => [w, rect(q(w))]);
  const swatches = [...document.querySelectorAll('.k-mk [data-mk="ink"]')].map((b) => rect(b));
  const grip = q("move"), pev = (t, x, y) => grip.dispatchEvent(new PointerEvent(t, { clientX: x, clientY: y, pointerId: 1, pointerType: "mouse", isPrimary: true, button: 0, bubbles: true }));
  const moved = { start: rect(q("bar")) };
  pev("pointerdown", 20, 300); pev("pointermove", 60, 250); moved.right40Up50 = rect(q("bar"));
  pev("pointermove", -99999, -99999); moved.farTopLeft = rect(q("bar")); moved.flipped = document.querySelector(".k-mk").getAttribute("data-flip");
  pev("pointermove", 99999, 99999); moved.farBottomRight = rect(q("bar")); pev("pointerup", 99999, 99999);
  // At the far corner, Mark is pressed off and on again: it must not move, or the second press would land on another control.
  moved.markOn = rect(q("mark")); q("mark").click(); moved.markOff = rect(q("mark")); q("mark").click(); moved.markOnAgain = rect(q("mark"));
  
  grip.dispatchEvent(new MouseEvent("dblclick", { bubbles: true })); moved.back = rect(q("bar"));
  document.body.insertAdjacentHTML("beforeend", "<pre id=out>" + JSON.stringify({ flipAtLoad, states, moved, tools, swatches, coarse: matchMedia('(pointer: coarse)').matches }) + "</pre>");
}, 300);
`;

type Box = { x: number; y: number; w: number; h: number };
type Seen = { flipAtLoad: string; states: { state: string; mark: Box; bar: Box; send: Box | null }[]; moved: Record<string, Box> & { flipped: string }; tools: [string, Box][]; swatches: Box[]; coarse: boolean };

/** Drives the bar in a window of the size, with a finger as the pointer when `coarse`. */
async function measure(width: number, height: number, coarse = false): Promise<Seen> {
  const html = `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>t</title><script src="/__varnick/kit/v1/kit.js"></script></head>
<body><main data-kit-markup="shot" style="padding:24px;min-height:400px"><h1>Quarterly results</h1><p>Some words on a page.</p></main><script>${driver}</script></body></html>`;
  const server = Bun.serve({
    hostname: "127.0.0.1",
    port: 0,
    fetch(req) {
      const path = new URL(req.url).pathname;
      if (path === "/") return new Response(html, { headers: { "content-type": "text/html" } });
      if (path === "/__varnick/kit/v1/kit.js") return new Response(readFileSync(join(kit, "kit.js")), { headers: { "content-type": "text/javascript" } });
      if (path === "/__varnick/kit/v1/markup.css") return new Response(readFileSync(join(kit, "markup.css")), { headers: { "content-type": "text/css" } });
      if (path === "/__varnick/send") return Response.json({ sent: true, text: "Sent to the session." });
      return new Response("no", { status: 404 });
    },
  });
  try {
    const args = ["--no-sandbox", "--disable-gpu", "--hide-scrollbars", `--window-size=${width},${height}`, "--virtual-time-budget=4000", "--dump-dom"];
    if (coarse) args.push("--blink-settings=primaryPointerType=2,availablePointerTypes=2");
    const proc = Bun.spawn([browser!, ...args, `http://127.0.0.1:${server.port}/`], { stdout: "pipe", stderr: "ignore" });
    const dom = await new Response(proc.stdout).text();
    await proc.exited;
    const found = /<pre id="out">(.*?)<\/pre>/s.exec(dom);
    if (!found) throw new Error("the page measured nothing: " + dom.slice(0, 300));
    return JSON.parse(found[1].replace(/&quot;/g, '"').replace(/&amp;/g, "&"));
  } finally {
    server.stop(true);
  }
}

describe.skipIf(!browser)("the bar in a real browser", () => {
  for (const [width, height] of [[1280, 600], [390, 500]]) {
    test(`Mark stays where it is, at ${width} wide, whether the bar is off, on, wrapped, carrying a status line or a Send, or the marks are hidden`, async () => {
      const seen = await measure(width, height);
      const first = seen.states[0];
      for (const s of seen.states) expect({ state: s.state, ...s.mark }).toEqual({ state: s.state, ...first.mark });
      // The states differ in size, so the check is about the same thing in each: Mark's own box, and it is on screen.
      expect(first.mark.x).toBeGreaterThanOrEqual(0);
      expect(first.mark.y + first.mark.h).toBeLessThanOrEqual(height);
      const sizes = Object.fromEntries(seen.states.map((s) => [s.state, s.bar]));
      expect(sizes["on"].w).toBeGreaterThan(sizes["off"].w);
      // The bar never runs off the screen, however it is open.
      for (const s of seen.states) {
        expect(s.bar.x).toBeGreaterThanOrEqual(0);
        expect(s.bar.x + s.bar.w).toBeLessThanOrEqual(width);
      }
      // Send opens to Mark's right, so it does not take Mark's place either.
      for (const s of seen.states) if (s.send) expect(s.send.x).toBeGreaterThan(first.mark.x + first.mark.w - 1);
      if (width < 600) expect(sizes["on"].h).toBeGreaterThan(sizes["off"].h);
      else expect(sizes["on"].h).toBe(sizes["off"].h);
    }, 20_000);
  }

  for (const [width, height] of [[1280, 600], [390, 500]]) {
    test(`the bar moves with the handle at ${width} wide, stays whole on the screen at every edge, and a double click puts it back`, async () => {
      const { moved } = await measure(width, height);
      // Right by 40, unless the bar is already near the right edge (a narrow window), where it stops at the edge.
      expect(moved.right40Up50.x).toBeCloseTo(Math.min(moved.start.x + 40, width - moved.start.w), 0);
      expect(moved.right40Up50.y).toBeCloseTo(moved.start.y - 50, 0);
      expect(moved.farTopLeft.x).toBe(0);
      // Room is kept above the bar for a status line, so Mark does not move when one comes.
      expect(moved.farTopLeft.y).toBeGreaterThanOrEqual(0);
      expect(moved.farTopLeft.y).toBeLessThanOrEqual(20);
      expect(moved.flipped).toBe("true");
      // The room Send would take stays free at the right, so the bar opening with marks waiting never slides.
      expect(moved.farBottomRight.x + moved.farBottomRight.w).toBeLessThanOrEqual(width);
      expect(moved.farBottomRight.x + moved.farBottomRight.w).toBeGreaterThan(width - 160);
      expect(moved.farBottomRight.y + moved.farBottomRight.h).toBeCloseTo(height, 0);
      expect(moved.back).toEqual(moved.start);
      // At the far corner Mark holds still as the bar folds and opens.
      expect(moved.markOff).toEqual(moved.markOn);
      expect(moved.markOnAgain).toEqual(moved.markOn);
    }, 20_000);
  }

  test("the view menu opens above the bar in its first corner, as soon as the page has loaded", async () => {
    expect((await measure(1280, 600)).flipAtLoad).toBe("false");
  }, 20_000);

  test("with a finger as the pointer every control is at least 40 by 40", async () => {
    const seen = await measure(390, 500, true);
    expect(seen.coarse).toBe(true);
    for (const [what, box] of seen.tools) {
      expect(box.w).toBeGreaterThanOrEqual(40);
      expect(box.h).toBeGreaterThanOrEqual(40);
      expect(what).toBeTruthy();
    }
    expect(seen.swatches).toHaveLength(4);
    for (const box of seen.swatches) {
      expect(box.w).toBeGreaterThanOrEqual(40);
      expect(box.h).toBeGreaterThanOrEqual(40);
    }
    const mark = seen.states[0].mark;
    expect(mark.w).toBeGreaterThanOrEqual(40);
    expect(mark.h).toBeGreaterThanOrEqual(40);
  }, 20_000);
});
