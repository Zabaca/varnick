// make check-kit: the markup layer in kit.js (data-kit-markup). The seam is the script itself, run against a stand-in for the parts of the document it touches (a small tree of
// nodes with events, storage and boxes you set): no browser, and nothing here sends an event to a page anyone is looking at. What the layer does to a real page's pointer, focus and
// look is for the hand check. Offline.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const script = readFileSync(join(import.meta.dirname, "../apps/scratch/kit/v1/kit.js"), "utf8");

type Handler = (e: any) => void;

/** A node of the stand-in document. */
class Node {
  attrs: Record<string, string> = {};
  children: Node[] = [];
  parent?: Node;
  listeners: Record<string, Handler[]> = {};
  style: Record<string, string> = {};
  hidden = false;
  disabled = false;
  value = "";
  id = "";
  tabIndex = 0;
  rect?: { left: number; top: number; width: number; height: number };
  onload?: () => void;
  isConnected = true;
  offsetWidth = 0;
  offsetHeight = 0;
  private text = "";
  constructor(public tagName: string, public doc?: Doc) {
    this.tagName = tagName.toUpperCase();
  }
  get textContent(): string {
    return this.children.length ? this.children.map((c) => c.textContent).join(" ") : this.text;
  }
  set textContent(v: string) {
    this.children = [];
    this.text = v;
  }
  setAttribute(k: string, v: string) {
    this.attrs[k] = v;
    if (k === "class") this.id = this.id;
  }
  getAttribute(k: string) {
    return this.attrs[k] ?? null;
  }
  hasAttribute(k: string) {
    return k in this.attrs;
  }
  removeAttribute(k: string) {
    delete this.attrs[k];
  }
  append(...nodes: Node[]) {
    for (const n of nodes) {
      n.remove();
      n.parent = this;
      this.children.push(n);
      if (n.tagName === "LINK") queueMicrotask(() => n.onload?.());
    }
  }
  replaceChildren(...nodes: Node[]) {
    for (const c of this.children) c.parent = undefined;
    this.children = [];
    this.append(...nodes);
  }
  remove() {
    if (!this.parent) return;
    this.parent.children = this.parent.children.filter((c) => c !== this);
    this.parent = undefined;
  }
  addEventListener(type: string, fn: Handler) {
    (this.listeners[type] ??= []).push(fn);
  }
  contains(n: Node | null): boolean {
    for (let at: Node | undefined = n ?? undefined; at; at = at.parent) if (at === this) return true;
    return false;
  }
  /** Runs the node's own listeners, then its parents' (events bubble), then the document's. */
  dispatch(type: string, e: Record<string, any> = {}) {
    const event = { type, target: this, defaultPrevented: false, preventDefault() { this.defaultPrevented = true; }, ...e };
    if (!e.target) event.target = this;
    for (let at: Node | undefined = this; at; at = at.parent) for (const fn of at.listeners[type] ?? []) fn(event);
    for (const fn of this.doc?.listeners[type] ?? []) fn(event);
    return event;
  }
  focus() {
    const doc = this.doc!;
    if (doc.active === this) return;
    doc.active = this;
    for (const fn of this.listeners.focus ?? []) fn({ target: this });
  }
  blur() {
    const doc = this.doc!;
    if (doc.active !== this) return;
    doc.active = undefined;
    for (const fn of this.listeners.blur ?? []) fn({ target: this });
  }
  setPointerCapture() {}
  scrollIntoView() {}
  getBoundingClientRect() {
    if (this.rect) return { ...this.rect, right: this.rect.left + this.rect.width, bottom: this.rect.top + this.rect.height };
    const n = (k: string) => parseFloat(this.style[k] ?? "0") || 0;
    const left = n("left") - (this.doc?.win.scrollX ?? 0);
    const top = n("top") - (this.doc?.win.scrollY ?? 0);
    return { left, top, width: n("width"), height: n("height"), right: left + n("width"), bottom: top + n("height") };
  }
  // The selectors the script asks for: a tag, classes, `[attr]`, `[attr="v"]`, `:not([attr])`, a comma list and a descendant pair.
  matches(selector: string): boolean {
    return selector.split(",").some((one) => {
      const parts = one.trim().split(/\s+/);
      if (!this.matchesOne(parts[parts.length - 1])) return false;
      let at = this.parent;
      for (let i = parts.length - 2; i >= 0; i--) {
        while (at && !at.matchesOne(parts[i])) at = at.parent;
        if (!at) return false;
        at = at.parent;
      }
      return true;
    });
  }
  private matchesOne(s: string): boolean {
    const tag = /^[a-z][a-z0-9]*/i.exec(s)?.[0];
    if (tag && tag.toUpperCase() !== this.tagName) return false;
    const rest = tag ? s.slice(tag.length) : s;
    for (const m of rest.matchAll(/\.([\w-]+)|:not\(\[([\w-]+)\]\)|\[([\w-]+)(?:=["']?([^"'\]]*)["']?)?\]/g)) {
      if (m[1] !== undefined) {
        if (!(this.attrs.class ?? "").split(/\s+/).includes(m[1])) return false;
      } else if (m[2] !== undefined) {
        if (m[2] in this.attrs) return false;
      } else if (!(m[3] in this.attrs) || (m[4] !== undefined && this.attrs[m[3]] !== m[4])) return false;
    }
    return true;
  }
  closest(selector: string): Node | null {
    for (let at: Node | undefined = this; at; at = at.parent) if (at.matches(selector)) return at;
    return null;
  }
  querySelectorAll(selector: string): Node[] {
    const found: Node[] = [];
    const walk = (n: Node) => {
      for (const c of n.children) {
        if (c.matches(selector)) found.push(c);
        walk(c);
      }
    };
    walk(this);
    return found;
  }
  querySelector(selector: string) {
    return this.querySelectorAll(selector)[0] ?? null;
  }
}

class Storage {
  items = new Map<string, string>();
  getItem(k: string) {
    return this.items.get(k) ?? null;
  }
  setItem(k: string, v: string) {
    this.items.set(k, v);
  }
}

class Doc {
  listeners: Record<string, Handler[]> = {};
  documentElement: Node;
  head: Node;
  body: Node;
  active?: Node;
  title = "A draft";
  readyState = "complete";
  /** What elementsFromPoint answers: the page's elements under a point, topmost first. */
  stack: Node[] = [];
  constructor(public win: any) {
    this.documentElement = new Node("html", this);
    this.head = new Node("head", this);
    this.body = new Node("body", this);
    this.documentElement.append(this.head, this.body);
    (this.documentElement as any).scrollWidth = 1000;
    (this.documentElement as any).scrollHeight = 2000;
  }
  createElement(tag: string) {
    return new Node(tag, this);
  }
  createElementNS(_ns: string, tag: string) {
    return new Node(tag, this);
  }
  addEventListener(type: string, fn: Handler) {
    (this.listeners[type] ??= []).push(fn);
  }
  removeEventListener(type: string, fn: Handler) {
    this.listeners[type] = (this.listeners[type] ?? []).filter((f) => f !== fn);
  }
  querySelectorAll(s: string) {
    return this.documentElement.querySelectorAll(s);
  }
  querySelector(s: string) {
    return this.documentElement.querySelector(s);
  }
  getElementById() {
    return null;
  }
  elementsFromPoint() {
    return this.stack;
  }
  /** A key pressed with `target` holding focus. */
  press(key: string, target?: Node, extra: Record<string, any> = {}) {
    const t = target ?? this.body;
    return t.dispatch("keydown", { key, ...extra });
  }
}

type Sent = { url: string; body: any };

/** The script loaded into a stand-in page. `storage` and `session` carry over from an earlier load, as a reload keeps them. */
function load(options: { storage?: Storage; session?: Storage; frozen?: boolean; build?: (doc: Doc) => void; reply?: { sent: boolean; text: string } } = {}) {
  const storage = options.storage ?? new Storage();
  const session = options.session ?? new Storage();
  const frames: (() => void)[] = [];
  const sent: Sent[] = [];
  let observer: (() => void) | undefined;
  const win: any = {
    location: { pathname: "/" },
    localStorage: storage,
    sessionStorage: session,
    innerWidth: 1000,
    innerHeight: 800,
    scrollX: 0,
    scrollY: 0,
    requestAnimationFrame: (fn: () => void) => frames.push(fn),
    setInterval: () => 1,
    clearInterval: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
    // A confirm() stops the page for whoever is on it, so the layer must never ask.
    confirm: () => {
      throw new Error("confirm() was called");
    },
    fetch: async (url: string, init: { body: string }) => {
      sent.push({ url, body: JSON.parse(init.body) });
      return { json: async () => options.reply ?? { sent: true, text: "Sent to the session." } };
    },
  };
  if (options.frozen) win.__varnickKitFrozen = true;
  const doc = new Doc(win);
  options.build?.(doc);
  new Function("window", "document", "Element", "MutationObserver", "innerHeight", "addEventListener", "localStorage", "sessionStorage", script)(
    win,
    doc,
    Node,
    class {
      constructor(fn: () => void) {
        observer = fn;
      }
      observe() {}
    },
    800,
    () => {},
    storage,
    session,
  );
  const frame = () => frames.splice(0).forEach((fn) => fn());
  const layer = () => doc.documentElement.children.find((c) => c.attrs.class === "k-mk");
  const find = (what: string) => layer()?.querySelectorAll(`[data-mk="${what}"]`) ?? [];
  const press = (what: string, i = 0) => {
    const b = find(what)[i];
    if (!b) throw new Error(`no ${what} button`);
    return b.dispatch("click");
  };
  const snapshot = () => win.__varnickMarkup();
  return { doc, win, storage, session, sent, frame, layer, find, press, snapshot, mutate: () => observer?.() };
}

/** A plain page with one element to mark: 400 by 200 at (100, 50). */
const figure = (name = "draft") => (doc: Doc) => {
  const el = new Node("figure", doc);
  el.setAttribute("data-kit-markup", name);
  el.rect = { left: 100, top: 50, width: 400, height: 200 };
  el.textContent = "Quarterly results";
  doc.body.append(el);
};

const over = (page: ReturnType<typeof load>, i = 0) => page.find("over")[i];
let pointer = 0;
const at = (x: number, y: number, extra: Record<string, any> = {}) => ({ clientX: x, clientY: y, pointerId: ++pointer, pointerType: "mouse", button: 0, isPrimary: true, ...extra });
/** A stroke over the first overlay through the points, in the page's coordinates. */
function draw(page: ReturnType<typeof load>, points: [number, number][], extra: Record<string, any> = {}, i = 0) {
  const target = over(page, i);
  const first = at(points[0][0], points[0][1], extra);
  target.dispatch("pointerdown", first);
  for (const [x, y] of points.slice(1)) target.dispatch("pointermove", { ...first, clientX: x, clientY: y });
  const last = points[points.length - 1];
  target.dispatch("pointerup", { ...first, clientX: last[0], clientY: last[1] });
}
/** A note at the point, with its words typed. */
function note(page: ReturnType<typeof load>, x: number, y: number, words: string, i = 0) {
  page.press("note");
  over(page, i).dispatch("pointerdown", at(x, y));
  page.frame();
  const box = page.find("box").at(-1)!;
  const field = box.children.find((c) => c.tagName === "TEXTAREA")!;
  field.focus();
  field.value = words;
  field.dispatch("input");
  field.blur();
  return field;
}
const stored = (page: ReturnType<typeof load>, name = "draft") => JSON.parse(page.storage.getItem(`k-mark:/:${name}`)!);

describe("a page without the hook", () => {
  test("gets no layer: nothing added, no stylesheet, no key, no page function", () => {
    const page = load({ build: (doc) => doc.body.append(new Node("p", doc)) });
    expect(page.layer()).toBeUndefined();
    expect(page.doc.head.children).toEqual([]);
    expect(page.win.__varnickMarkup).toBeUndefined();
    expect(page.doc.listeners.keydown?.length).toBe(1);
  });

  test("a frozen copy of the kit leaves the hook inert", () => {
    const page = load({ frozen: true, build: figure() });
    expect(page.layer()).toBeUndefined();
    expect(page.win.__varnickMarkup).toBeUndefined();
  });
});

describe("the layer's place", () => {
  test("is one container under <html>, never inside the page's elements, and its stylesheet loads only for a page that has the hook", async () => {
    const page = load({ build: figure() });
    const layer = page.layer()!;
    expect(layer).toBeDefined();
    expect(layer.parent).toBe(page.doc.documentElement);
    expect(page.doc.body.contains(layer)).toBe(false);
    const link = page.doc.head.children[0];
    expect(link.attrs.href).toBe("/__varnick/kit/v1/markup.css");
    // Out of sight until the stylesheet is there.
    expect(layer.hidden).toBe(true);
    await Promise.resolve();
    expect(layer.hidden).toBe(false);
  });

  test("an overlay sits over the element and follows it when it moves or grows, a re-render included", () => {
    const page = load({ build: figure() });
    const fig = page.doc.querySelector("[data-kit-markup]")!;
    expect(over(page).style).toMatchObject({ left: "100px", top: "50px", width: "400px", height: "200px" });
    fig.rect = { left: 100, top: 20, width: 800, height: 200 };
    page.win.scrollY = 30;
    page.mutate();
    page.frame();
    expect(over(page).style).toMatchObject({ left: "100px", top: "50px", width: "800px", height: "200px" });
    // React renders a new element for the same hook: the overlay and its marks stay.
    draw(page, [[150, 100], [250, 150]]);
    const fresh = new Node("figure", page.doc);
    fresh.setAttribute("data-kit-markup", "draft");
    fresh.rect = { left: 10, top: 10, width: 100, height: 100 };
    fig.remove();
    page.doc.body.append(fresh);
    page.mutate();
    page.frame();
    expect(over(page).style.width).toBe("100px");
    expect(page.snapshot().marks).toHaveLength(1);
  });

  test("the hook on the body marks the whole page, sized by the body and not by the document the layer's own overlays would hold up", () => {
    const page = load({
      build: (doc) => {
        doc.body.setAttribute("data-kit-markup", "page");
        Object.assign(doc.body, { scrollWidth: 1000, scrollHeight: 3000 });
        (doc.documentElement as any).scrollHeight = 9000;
      },
    });
    expect(over(page).style).toMatchObject({ left: "0px", top: "0px", width: "1000px", height: "3000px" });
    draw(page, [[0, 0], [500, 1500]]);
    expect(stored(page, "page").marks[0].p).toEqual([[0, 0], [0.5, 0.5]]);
  });

  test("the hook taken off takes the layer away, and the marks stay in storage", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.doc.querySelector("[data-kit-markup]")!.removeAttribute("data-kit-markup");
    page.mutate();
    expect(page.layer()).toBeUndefined();
    expect(page.win.__varnickMarkup).toBeUndefined();
    expect(page.doc.head.children).toHaveLength(0);
    expect(stored(page).marks).toHaveLength(1);
  });
});

describe("a note with no words", () => {
  test("saved while it was open is not a mark when the page loads again, and not a numbered pin", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    page.frame();
    expect(stored(page).marks.map((m: any) => m.k)).toEqual(["s", "n"]);
    // The tab went away with the note still open: it was never blurred, so it is still in the store.
    const reloaded = load({ storage: page.storage, session: page.session, build: figure() });
    expect(reloaded.snapshot().marks.map((m: any) => m.kind)).toEqual(["stroke"]);
    expect(stored(reloaded).marks.map((m: any) => m.k)).toEqual(["s"]);
    expect(reloaded.find("pin")).toHaveLength(0);
  });

  test("a note with words is kept through the reload", () => {
    const page = load({ build: figure() });
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    page.frame();
    const field = page.doc.active!;
    field.value = "words";
    field.dispatch("input");
    const reloaded = load({ storage: page.storage, session: page.session, build: figure() });
    expect(reloaded.snapshot().marks.map((m: any) => m.text)).toEqual(["words"]);
  });
});

describe("a stroke", () => {
  test("is kept as fractions of the element's box, so it keeps its place through a resize and a reload", () => {
    const page = load({ build: figure() });
    draw(page, [[100, 50], [300, 150], [500, 250]]);
    const s = stored(page);
    expect(s.marks).toHaveLength(1);
    expect(s.marks[0]).toMatchObject({ k: "s", c: "red", p: [[0, 0], [0.5, 0.5], [1, 1]] });
    // Resized: the fractions are the same, so the path is.
    page.doc.querySelector("[data-kit-markup]")!.rect = { left: 100, top: 50, width: 800, height: 400 };
    page.frame();
    const reloaded = load({ storage: page.storage, session: page.session, build: figure() });
    expect(reloaded.snapshot().marks[0].box).toEqual({ x: 0, y: 0, w: 1, h: 1 });
    const path = reloaded.find("svg")[0].querySelectorAll("path")[0];
    expect(path.attrs.d).toBe("M0 0L0.5 0.5L1 1");
  });

  test("outside the element is held to its edge, and a tiny move is not a point", () => {
    const page = load({ build: figure() });
    draw(page, [[90, 40], [91, 40], [900, 900]]);
    expect(stored(page).marks[0].p).toEqual([[0, 0], [1, 1]]);
  });

  test("with Mark off draws nothing", () => {
    const page = load({ build: figure() });
    page.press("mark");
    draw(page, [[150, 100], [250, 150]]);
    expect(page.storage.getItem("k-mark:/:draft")).toBeNull();
  });

  test("a stroke under way is on the snapshot as drawing", () => {
    const page = load({ build: figure() });
    const target = over(page);
    const first = at(150, 100);
    target.dispatch("pointerdown", first);
    target.dispatch("pointermove", { ...first, clientX: 200, clientY: 120 });
    expect(page.snapshot().drawing).toBe(true);
    target.dispatch("pointerup", { ...first, clientX: 200, clientY: 120 });
    expect(page.snapshot().drawing).toBe(false);
  });

  test("notes what the page has under its start, middle and end, and not the layer's own", () => {
    const page = load({ build: figure() });
    const card = new Node("div", page.doc);
    card.setAttribute("class", "k-card hero");
    card.textContent = "Quarterly results   up   12 percent";
    page.doc.stack = [page.layer()!.children[0], card];
    draw(page, [[150, 100], [250, 150]]);
    expect(page.snapshot().marks[0].under).toEqual([{ tag: "div", ref: "k-card", text: "Quarterly results up 12 percent" }]);
  });
});

describe("a note", () => {
  test("is a numbered pin with its words in a box, and the numbers follow the notes that are left", () => {
    const page = load({ build: figure() });
    note(page, 150, 100, "tighten this");
    note(page, 300, 200, "swap the picture");
    expect(page.find("pin").map((p) => p.textContent)).toEqual(["1", "2"]);
    const snap = page.snapshot();
    expect(snap.marks.map((m: any) => [m.kind, m.n, m.text])).toEqual([["note", 1, "tighten this"], ["note", 2, "swap the picture"]]);
    page.press("undo");
    page.press("undo");
    expect(page.find("pin")).toHaveLength(0);
  });

  test("whose words are emptied goes, so no empty pin stays", () => {
    const page = load({ build: figure() });
    note(page, 150, 100, "keep");
    const gone = note(page, 300, 200, "   ");
    expect(gone).toBeDefined();
    expect(page.find("pin")).toHaveLength(1);
    expect(stored(page).marks).toHaveLength(1);
  });

  test("never covers the spot it points at, wherever the pin is", () => {
    const page = load({ build: figure() });
    const cells: [number, number][] = [];
    for (const fx of [0, 0.1, 0.5, 0.9, 1]) for (const fy of [0, 0.5, 1]) cells.push([100 + fx * 400, 50 + fy * 200]);
    for (const [x, y] of cells) note(page, x, y, "x");
    const pins = page.find("pin");
    const boxes = page.find("box");
    expect(boxes).toHaveLength(cells.length);
    for (const [i, [x, y]] of cells.entries()) {
      const left = parseFloat(boxes[i].style.left);
      const top = parseFloat(boxes[i].style.top);
      // The overlay's own coordinates; the box is the layer's fallback size until a browser measures it.
      const px = x - 100;
      const py = y - 50;
      const covers = px + 12 > left && px - 12 < left + 190 && py + 12 > top && py - 12 < top + 62;
      expect(covers).toBe(false);
      expect(pins[i].style.left).toBe(`${(px / 400) * 100}%`);
    }
  });

  test("goes on the side with more room, and a box the user dragged keeps where it was dropped", () => {
    const page = load({ build: figure() });
    note(page, 120, 100, "left side");
    note(page, 480, 100, "right side");
    const [a, b] = page.find("box");
    expect(parseFloat(a.style.left)).toBeGreaterThan(20);
    expect(parseFloat(b.style.left)).toBeLessThan(380);
    const grip = a.children.find((c) => c.attrs["data-mk"] === "grip")!;
    const first = at(a.getBoundingClientRect().left, a.getBoundingClientRect().top);
    grip.dispatch("pointerdown", first);
    expect(page.snapshot().drawing).toBe(true);
    grip.dispatch("pointermove", { ...first, clientX: 300, clientY: 150 });
    grip.dispatch("pointerup", first);
    expect(page.snapshot().drawing).toBe(false);
    expect(stored(page).marks[0]).toMatchObject({ bx: expect.any(Number), by: expect.any(Number) });
    const moved = parseFloat(page.find("box")[0].style.left);
    page.frame();
    expect(parseFloat(page.find("box")[0].style.left)).toBe(moved);
  });

  test("placed with Notes folded, unfolds Notes, so it is not written blind", () => {
    const page = load({ build: figure() });
    page.press("notes");
    expect(page.layer()!.attrs["data-notes"]).toBe("false");
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    expect(page.layer()!.attrs["data-notes"]).toBe("true");
    expect(page.find("notes")[0].attrs["aria-pressed"]).toBe("true");
  });

  test("folds down to its pin with Notes, and a note under way is on the snapshot as typing", () => {
    const page = load({ build: figure() });
    page.press("note");
    over(page).dispatch("pointerdown", at(200, 100));
    page.frame();
    expect(page.snapshot().typing).toBe(true);
    page.doc.press("Escape", page.doc.active);
    expect(page.snapshot().typing).toBe(false);
    note(page, 200, 100, "words");
    page.press("notes");
    expect(page.layer()!.attrs["data-notes"]).toBe("false");
    page.press("notes");
    expect(page.layer()!.attrs["data-notes"]).toBe("true");
  });
});

describe("Undo and Clear", () => {
  test("Undo takes back the last mark, and is off when nothing is left", () => {
    const page = load({ build: figure() });
    expect(page.find("undo")[0].disabled).toBe(true);
    draw(page, [[150, 100], [250, 150]]);
    note(page, 300, 200, "a note");
    page.press("undo");
    expect(page.snapshot().marks.map((m: any) => m.kind)).toEqual(["stroke"]);
    page.press("undo");
    expect(page.snapshot().marks).toEqual([]);
    expect(page.find("undo")[0].disabled).toBe(true);
  });

  test("Undo pressed while an empty note is open takes back that note and nothing more", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    page.frame();
    const field = page.doc.active!;
    // The press blurs the field first, which removes the empty note; the click that follows is the same Undo.
    page.find("undo")[0].dispatch("pointerdown");
    field.blur();
    expect(page.snapshot().marks.map((m: any) => m.kind)).toEqual(["stroke"]);
    page.press("undo");
    expect(page.snapshot().marks.map((m: any) => m.kind)).toEqual(["stroke"]);
    // The next Undo is a new one.
    page.find("undo")[0].dispatch("pointerdown");
    page.press("undo");
    expect(page.snapshot().marks).toEqual([]);
  });

  describe("the press on Undo that blurs an empty note", () => {
    // A stroke, then an empty note open, then the press: what each order of events leaves.
    const pressed = () => {
      const page = load({ build: figure() });
      draw(page, [[150, 100], [250, 150]]);
      page.press("note");
      over(page).dispatch("pointerdown", at(300, 200));
      page.frame();
      return { page, field: page.doc.active!, undo: page.find("undo")[0] };
    };
    const every = (page: ReturnType<typeof load>, type: string, event: object = {}) => (page.doc.listeners[type] ?? []).slice().forEach((f) => f(event));
    const kinds = (page: ReturnType<typeof load>) => page.snapshot().marks.map((m: any) => m.kind);

    test("a mouse press: pointerdown, pointerup, blur and click in one task take back the note only", () => {
      const { page, field, undo } = pressed();
      undo.dispatch("pointerdown");
      every(page, "pointerup");
      field.blur();
      page.press("undo");
      expect(kinds(page)).toEqual(["stroke"]);
    });

    test("a tap: a task boundary between the pointerup and the blur and click does not make it two Undos", async () => {
      const { page, field, undo } = pressed();
      undo.dispatch("pointerdown");
      every(page, "pointerup");
      await new Promise((r) => setTimeout(r, 0));
      field.blur();
      page.press("undo");
      expect(kinds(page)).toEqual(["stroke"]);
      await new Promise((r) => setTimeout(r, 0));
    });

    test("a press let go off the button, or cancelled, has no click: a keyboard Undo after a key is its own", async () => {
      for (const type of ["pointerup", "pointercancel"]) {
        const { page, field, undo } = pressed();
        undo.dispatch("pointerdown");
        field.blur();
        every(page, type);
        await new Promise((r) => setTimeout(r, 0));
        every(page, "keydown", { key: "Enter" });
        page.press("undo");
        expect(kinds(page)).toEqual([]);
      }
    });

    test("a press that has no click is over at the next pointerdown anywhere", () => {
      const { page, field, undo } = pressed();
      undo.dispatch("pointerdown");
      field.blur();
      every(page, "pointerdown");
      page.press("undo");
      expect(kinds(page)).toEqual([]);
    });
  });

  test("Undo pressed while a note with words is open takes back that note, once", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    page.frame();
    const field = page.doc.active!;
    field.value = "words";
    field.dispatch("input");
    page.find("undo")[0].dispatch("pointerdown");
    field.blur();
    page.press("undo");
    expect(page.snapshot().marks.map((m: any) => m.kind)).toEqual(["stroke"]);
  });

  test("Clear removes every mark and asks nothing; Undo then brings them all back", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    note(page, 300, 200, "a note");
    page.press("clear");
    expect(page.snapshot().marks).toEqual([]);
    page.press("undo");
    expect(page.snapshot().marks).toHaveLength(2);
    // Another Undo takes back the last mark again.
    page.press("undo");
    expect(page.snapshot().marks).toHaveLength(1);
  });

  test("a mark made after a Clear is the last one, so Undo takes back that and not the Clear", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("clear");
    draw(page, [[160, 110], [260, 160]]);
    page.press("undo");
    expect(page.snapshot().marks).toEqual([]);
    expect(page.find("undo")[0].disabled).toBe(true);
  });
});

describe("keys", () => {
  test("no letter key, with or without ⌘, does anything", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    const before = JSON.stringify([stored(page), page.session.items]);
    for (const key of ["m", "p", "n", "z", "h", "u", "c"]) {
      page.doc.press(key);
      page.doc.press(key, undefined, { metaKey: true });
      page.doc.press(key, undefined, { ctrlKey: true });
    }
    expect(JSON.stringify([stored(page), page.session.items])).toBe(before);
    expect(page.layer()!.attrs["data-on"]).toBe("true");
  });

  test("Esc turns Mark off when no note is being written", () => {
    const page = load({ build: figure() });
    page.doc.press("Escape");
    expect(page.layer()!.attrs["data-on"]).toBe("false");
    expect(page.find("mark")[0].attrs["aria-pressed"]).toBe("false");
  });

  test("Esc finishes the note being written, and keeps Mark on", () => {
    const page = load({ build: figure() });
    page.press("note");
    over(page).dispatch("pointerdown", at(200, 100));
    page.frame();
    const field = page.doc.active!;
    expect(field.tagName).toBe("TEXTAREA");
    field.value = "words";
    field.dispatch("input");
    page.doc.press("Escape", field);
    expect(page.doc.active).toBeUndefined();
    expect(page.layer()!.attrs["data-on"]).toBe("true");
    expect(stored(page).marks[0].t).toBe("words");
  });
});

describe("the bar: Mark is the whole switch", () => {
  const buttons = (page: ReturnType<typeof load>) => page.layer()!.querySelectorAll("button");
  const shown = (page: ReturnType<typeof load>, what: string) => {
    for (let at: Node | undefined = page.find(what)[0]; at && at !== page.layer(); at = at.parent) if (at.hidden) return false;
    return true;
  };

  test("with Mark off the bar is the Mark button alone: no tools, no menu, no Send with nothing to send, and no Fold or handle", () => {
    const page = load({ build: figure() });
    page.press("mark");
    expect(page.find("mark")[0].attrs["aria-pressed"]).toBe("false");
    for (const what of ["tools", "menu", "send"]) expect(shown(page, what)).toBe(false);
    expect(shown(page, "mark")).toBe(true);
    expect(page.find("fold")).toHaveLength(0);
    expect(page.find("handle")).toHaveLength(0);
  });

  test("with Mark on the rest opens beside it: the tool switch, four colours, Undo, Clear, the view button and Send", () => {
    const page = load({ build: figure() });
    expect(page.find("mark")[0].attrs["aria-pressed"]).toBe("true");
    for (const what of ["tools", "pen", "note", "ink", "undo", "clear", "view", "send"]) expect(shown(page, what)).toBe(true);
    expect(page.find("ink")).toHaveLength(4);
    // The menu opens from the view button, not by itself.
    expect(shown(page, "menu")).toBe(false);
    // Hide, Notes and Last round are in the menu and no longer on the bar.
    expect(page.find("menu")[0].querySelectorAll("button").map((b) => b.attrs["data-mk"])).toEqual(["hide", "notes", "last"]);
  });

  test("the tool switch has exactly one side selected, and choosing one moves it", () => {
    const page = load({ build: figure() });
    const sides = () => [page.find("pen")[0], page.find("note")[0]].map((b) => b.attrs["aria-pressed"]);
    expect(sides()).toEqual(["true", "false"]);
    page.press("note");
    expect(sides()).toEqual(["false", "true"]);
    page.press("pen");
    expect(sides()).toEqual(["true", "false"]);
  });

  test("while the marks are hidden neither tool looks in use, since nothing can be drawn; choosing one shows the marks again", () => {
    const page = load({ build: figure() });
    page.press("hide");
    expect([page.find("pen")[0], page.find("note")[0]].map((b) => b.attrs["aria-pressed"])).toEqual(["false", "false"]);
    page.press("note");
    expect(page.layer()!.attrs["data-hide"]).toBe("false");
    expect([page.find("pen")[0], page.find("note")[0]].map((b) => b.attrs["aria-pressed"])).toEqual(["false", "true"]);
  });

  test("Mark off with the marks hidden is said on the lone Mark button, and turning Mark on shows them", () => {
    const page = load({ build: figure() });
    const mark = page.find("mark")[0];
    expect(page.layer()!.attrs["data-veiled"]).toBe("false");
    expect(mark.attrs["aria-label"]).toBeUndefined();
    page.press("hide");
    // Marks hidden with Mark on: the eye in the bar says it, not the Mark button.
    expect(page.layer()!.attrs["data-veiled"]).toBe("false");
    page.press("mark");
    expect(page.layer()!.attrs["data-veiled"]).toBe("true");
    expect(mark.attrs["aria-label"]).toBe("Mark, marks are hidden");
    expect(mark.attrs.title).toContain("hidden");
    page.press("mark");
    expect(page.layer()!.attrs["data-hide"]).toBe("false");
    expect(page.layer()!.attrs["data-veiled"]).toBe("false");
    expect(mark.attrs["aria-label"]).toBeUndefined();
  });

  test("every button has a name for a screen reader and a title, the icon-only ones included", () => {
    const page = load({ build: figure() });
    const all = buttons(page);
    expect(all.length).toBeGreaterThan(10);
    for (const b of all) {
      expect(b.attrs.title).toBeTruthy();
      const named = b.attrs["aria-label"] || b.children.filter((c) => c.tagName === "SPAN").map((c) => c.textContent).join("");
      expect(named).toBeTruthy();
    }
    for (const what of ["pen", "note", "undo", "clear", "view"]) expect(page.find(what)[0].attrs["aria-label"]).toBeTruthy();
    for (const b of page.find("ink")) expect(b.attrs["aria-label"]).toBe(b.attrs["data-c"]);
    // An icon is not read out as well.
    for (const icon of page.find("icon")) expect(icon.attrs["aria-hidden"]).toBe("true");
  });

  test("Send counts the marks not sent yet: strokes and notes with words, never a note left empty", () => {
    const page = load({ build: figure() });
    const count = () => (page.find("count")[0].hidden ? "" : page.find("count")[0].textContent);
    expect(count()).toBe("");
    draw(page, [[150, 100], [250, 150]]);
    expect(count()).toBe("1");
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    page.frame();
    expect(count()).toBe("1");
    const field = page.doc.active!;
    field.value = "bigger";
    field.dispatch("input");
    expect(count()).toBe("2");
    field.blur();
    page.press("undo");
    expect(count()).toBe("1");
    expect(page.find("send")[0].attrs["aria-label"]).toBe("Send, 1 unsent mark");
  });

  test("with Mark off and marks waiting, Send stays beside Mark with its count and sends", async () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    draw(page, [[160, 110], [260, 160]]);
    page.press("mark");
    expect(shown(page, "tools")).toBe(false);
    expect(shown(page, "send")).toBe(true);
    expect(page.find("count")[0].textContent).toBe("2");
    await page.press("send");
    await new Promise((r) => setTimeout(r, 0));
    expect(page.sent).toHaveLength(1);
    expect(page.sent[0].body.text).toContain("2 strokes");
    // What was sent is no longer waiting, so Send leaves again.
    expect(shown(page, "send")).toBe(false);
    expect(page.find("status")[0].textContent).toBe("Sent to the session.");
    // The word from Send is not kept past turning Mark on again.
    page.press("mark");
    expect(page.find("status")[0].textContent).toBe("");
    expect(shown(page, "send")).toBe(true);
    expect(page.find("count")[0].hidden).toBe(true);
  });

  test("Undo and Clear are disabled with nothing to take back, as before", () => {
    const page = load({ build: figure() });
    expect(page.find("undo")[0].disabled).toBe(true);
    expect(page.find("clear")[0].disabled).toBe(true);
    draw(page, [[150, 100], [250, 150]]);
    expect(page.find("undo")[0].disabled).toBe(false);
    expect(page.find("clear")[0].disabled).toBe(false);
  });

  describe("the view menu", () => {
    test("opens from the eye, shows each switch's state, and a switch flips it", () => {
      const page = load({ build: figure() });
      const view = page.find("view")[0];
      expect(view.attrs["aria-expanded"]).toBe("false");
      page.press("view");
      expect(shown(page, "menu")).toBe(true);
      expect(view.attrs["aria-expanded"]).toBe("true");
      const state = (what: string) => page.find(what)[0].children.find((c) => c.attrs["data-mk"] === "state")!.textContent;
      expect([state("hide"), state("notes"), state("last")]).toEqual(["off", "on", "off"]);
      page.press("hide");
      page.press("notes");
      expect([state("hide"), state("notes")]).toEqual(["on", "off"]);
      expect(page.find("hide")[0].attrs["aria-pressed"]).toBe("true");
      expect(page.layer()!.attrs["data-hide"]).toBe("true");
      // The menu stays open for the next switch.
      expect(shown(page, "menu")).toBe(true);
      page.press("view");
      expect(shown(page, "menu")).toBe(false);
    });

    test("Last round is in the menu only when there is a last round", async () => {
      const page = load({ build: figure() });
      expect(page.find("last")[0].hidden).toBe(true);
      draw(page, [[150, 100], [250, 150]]);
      await page.press("send");
      await new Promise((r) => setTimeout(r, 0));
      const again = load({ storage: page.storage, session: page.session, build: figure() });
      expect(again.find("last")[0].hidden).toBe(false);
    });

    test("Esc closes it and keeps Mark on; the next Esc turns Mark off", () => {
      const page = load({ build: figure() });
      page.press("view");
      page.doc.press("Escape");
      expect(shown(page, "menu")).toBe(false);
      expect(page.layer()!.attrs["data-on"]).toBe("true");
      expect(page.doc.active).toBe(page.find("view")[0]);
      page.doc.press("Escape");
      expect(page.layer()!.attrs["data-on"]).toBe("false");
    });

    test("a press anywhere else closes it, and a press on the menu does not", () => {
      const page = load({ build: figure() });
      page.press("view");
      page.find("hide")[0].dispatch("pointerdown", at(0, 0));
      expect(shown(page, "menu")).toBe(true);
      page.find("view")[0].dispatch("pointerdown", at(0, 0));
      expect(shown(page, "menu")).toBe(true);
      over(page).dispatch("pointerdown", at(150, 100));
      expect(shown(page, "menu")).toBe(false);
    });

    test("tabbing out of it closes it; moving between its own controls, or to nowhere, does not", () => {
      const page = load({ build: figure() });
      const tools = page.find("tools")[0];
      page.press("view");
      tools.dispatch("focusout", { relatedTarget: page.find("hide")[0] });
      tools.dispatch("focusout", { relatedTarget: page.find("view")[0] });
      tools.dispatch("focusout", { relatedTarget: null });
      expect(shown(page, "menu")).toBe(true);
      tools.dispatch("focusout", { relatedTarget: page.find("send")[0] });
      expect(shown(page, "menu")).toBe(false);
    });

    test("turning Mark off closes it", () => {
      const page = load({ build: figure() });
      page.press("view");
      page.press("mark");
      expect(shown(page, "menu")).toBe(false);
      page.press("mark");
      expect(shown(page, "menu")).toBe(false);
    });
  });
});

describe("what the bar remembers", () => {
  test("Mark, the tool, the colour, Hide, Notes and Last round come back after a reload, in the same tab; the view menu does not", () => {
    const page = load({ build: figure() });
    page.press("note");
    page.press("ink", 2);
    page.press("view");
    page.press("hide");
    page.press("notes");
    expect(page.find("menu")[0].hidden).toBe(false);
    page.press("mark");
    const again = load({ storage: page.storage, session: page.session, build: figure() });
    const root = again.layer()!;
    expect(root.attrs).toMatchObject({ "data-tool": "note", "data-hide": "true", "data-notes": "false", "data-menu": "false" });
    // Mark was turned on by the Note button and off by its own button; Hide keeps it off either way.
    expect(root.attrs["data-on"]).toBe("false");
    expect(again.find("mark")[0].attrs["aria-pressed"]).toBe("false");
    expect(again.find("tools")[0].hidden).toBe(true);
    expect(again.find("ink")[2].attrs["aria-pressed"]).toBe("true");
    expect(again.find("hide")[0].attrs["aria-pressed"]).toBe("true");
    expect(again.find("state")[0].textContent).toBe("on");
    expect(again.find("menu")[0].hidden).toBe(true);
  });

  test("a new tab starts with the bar as new, though the marks are the page's", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("hide");
    const other = load({ storage: page.storage, build: figure() });
    expect(other.layer()!.attrs["data-hide"]).toBe("false");
    expect(other.snapshot().marks).toHaveLength(1);
  });
});

describe("moving the bar", () => {
  const barOf = (page: ReturnType<typeof load>) => page.find("bar")[0];
  const handle = (page: ReturnType<typeof load>) => page.find("move")[0];

  test("the handle is the first control, so Mark stays beside it; the bar starts in its corner", () => {
    const page = load({ build: figure() });
    expect(barOf(page).children[0]).toBe(handle(page));
    expect(barOf(page).children[1]).toBe(page.find("mark")[0]);
    expect(barOf(page).style.left ?? "").toBe("");
    expect(barOf(page).style.bottom ?? "").toBe("");
  });

  test("dragging the handle moves the bar by how far the pointer went, up and right being positive, and it holds still when the pointer is let go", () => {
    const page = load({ build: figure() });
    const first = at(40, 700);
    handle(page).dispatch("pointerdown", first);
    expect(page.snapshot().drawing).toBe(true);
    handle(page).dispatch("pointermove", { ...first, clientX: 140, clientY: 600 });
    expect(barOf(page).style.left).toContain("+ 100px");
    expect(barOf(page).style.bottom).toContain("+ 100px");
    handle(page).dispatch("pointerup", first);
    expect(page.snapshot().drawing).toBe(false);
    // A move with no press under it does nothing.
    handle(page).dispatch("pointermove", { ...first, clientX: 500, clientY: 100 });
    expect(barOf(page).style.left).toContain("+ 100px");
  });

  test("the place is kept in the tab, and a double click puts the bar back", () => {
    const page = load({ build: figure() });
    const first = at(40, 700);
    handle(page).dispatch("pointerdown", first);
    handle(page).dispatch("pointermove", { ...first, clientX: 90, clientY: 650 });
    handle(page).dispatch("pointerup", first);
    const again = load({ storage: page.storage, session: page.session, build: figure() });
    expect(barOf(again).style.left).toContain("+ 50px");
    expect(barOf(again).style.bottom).toContain("+ 50px");
    handle(again).dispatch("dblclick");
    expect(barOf(again).style.left).toBe("");
    expect(barOf(again).style.bottom).toBe("");
    const third = load({ storage: page.storage, session: page.session, build: figure() });
    expect(barOf(third).style.left).toBe("");
  });

  test("the arrow keys move it by 16, or 64 with Shift", () => {
    const page = load({ build: figure() });
    const key = handle(page).dispatch("keydown", { key: "ArrowRight" });
    expect(key.defaultPrevented).toBe(true);
    handle(page).dispatch("keydown", { key: "ArrowUp", shiftKey: true });
    expect(barOf(page).style.left).toContain("+ 16px");
    expect(barOf(page).style.bottom).toContain("+ 64px");
    expect(handle(page).dispatch("keydown", { key: "a" }).defaultPrevented).toBe(false);
  });

  test("the bar is held on the screen, and the view menu opens below it near the top", () => {
    const page = load({ build: figure() });
    const bar = barOf(page);
    // The stand-in has no layout, so the bar's box is set by hand: 300 wide, 50 tall, bottom left at (12, 788) before any move.
    const box = () => {
      const x = parseFloat(/\+ (-?[\d.]+)px/.exec(bar.style.left ?? "")?.[1] ?? "0");
      const y = parseFloat(/\+ (-?[\d.]+)px/.exec(bar.style.bottom ?? "")?.[1] ?? "0");
      return { left: 12 + x, top: 800 - 12 - y - 50, width: 300, height: 50 };
    };
    bar.getBoundingClientRect = () => {
      const r = box();
      return { ...r, right: r.left + r.width, bottom: r.top + r.height };
    };
    const first = at(40, 700);
    handle(page).dispatch("pointerdown", first);
    handle(page).dispatch("pointermove", { ...first, clientX: -900, clientY: -900 });
    expect(box().left).toBe(0);
    expect(box().top).toBe(0);
    expect(page.layer()!.attrs["data-flip"]).toBe("true");
    handle(page).dispatch("pointermove", { ...first, clientX: 5000, clientY: 5000 });
    expect(box().left + 300).toBe(1000);
    expect(box().top + 50).toBe(800);
    expect(page.layer()!.attrs["data-flip"]).toBe("false");
    handle(page).dispatch("pointerup", first);
  });
});

describe("a stylus", () => {
  test("once used, draws alone and a finger scrolls", () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]], { pointerType: "touch" });
    expect(stored(page).marks).toHaveLength(1);
    draw(page, [[150, 100], [250, 150]], { pointerType: "pen" });
    expect(stored(page).marks).toHaveLength(2);
    expect(page.layer()!.attrs["data-stylus"]).toBe("true");
    draw(page, [[160, 110], [260, 160]], { pointerType: "touch" });
    expect(stored(page).marks).toHaveLength(2);
  });
});

describe("Send and rounds", () => {
  test("posts a short text only when pressed: the page, each element's strokes and the numbered notes, and no points", async () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    note(page, 300, 200, "swap the picture");
    expect(page.sent).toHaveLength(0);
    await page.press("send");
    await Promise.resolve();
    expect(page.sent).toHaveLength(1);
    const { url, body } = page.sent[0];
    expect(url).toBe("/__varnick/send");
    expect(body.text).toContain('"A draft"');
    expect(body.text).toContain("draft: 1 stroke, 1 note");
    expect(body.text).toContain("1. swap the picture");
    expect(body.text).not.toContain("0.");
    expect(body.text.length).toBeLessThan(400);
    // It ends by saying the marks are ready to read.
    expect(body.text.endsWith("The marks are ready to read.")).toBe(true);
  });

  test("never carries an empty note: one still open is left out, and counts for nothing", async () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("note");
    over(page).dispatch("pointerdown", at(300, 200));
    page.frame();
    expect(page.doc.active!.tagName).toBe("TEXTAREA");
    await page.press("send");
    expect(page.sent[0].body.text).toContain("draft: 1 stroke, 0 notes");
    expect(page.sent[0].body.text).not.toMatch(/\d\. *$/m);
    expect(page.snapshot().marks.map((m: any) => m.kind)).toEqual(["stroke"]);
  });

  test("says so when nothing is marked, and sends nothing", async () => {
    const page = load({ build: figure() });
    await page.press("send");
    expect(page.sent).toHaveLength(0);
    expect(page.find("status")[0].textContent).toContain("Nothing new");
  });

  test("shows hidden marks again", async () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    page.press("hide");
    expect(page.layer()!.attrs["data-hide"]).toBe("true");
    await page.press("send");
    expect(page.layer()!.attrs["data-hide"]).toBe("false");
  });

  test("a round leaves the page at the next load, and is kept as the last round, faint on request", async () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    note(page, 300, 200, "swap the picture");
    await page.press("send");
    await new Promise((r) => setTimeout(r, 0));
    // Still on the page until it loads again, marked as sent; a mark made now is the next round's.
    expect(page.snapshot().marks.every((m: any) => m.sent)).toBe(true);
    page.press("pen");
    draw(page, [[160, 110], [260, 160]]);
    expect(page.snapshot().marks.map((m: any) => m.sent)).toEqual([true, true, false]);
    const again = load({ storage: page.storage, session: page.session, build: figure() });
    expect(again.snapshot().marks).toHaveLength(1);
    expect(again.snapshot().last.map((m: any) => m.kind)).toEqual(["stroke", "note"]);
    expect(again.find("last")[0].hidden).toBe(false);
    expect(again.find("svg")[0].querySelectorAll("path").filter((p) => p.attrs["data-last"])).toHaveLength(0);
    again.press("last");
    expect(again.find("svg")[0].querySelectorAll("path").filter((p) => p.attrs["data-last"])).toHaveLength(1);
    expect(again.find("pin").some((p) => p.attrs["data-last"] === "true")).toBe(true);
  });

  test("a round that was sent and then cleared is still the last round after the reload, and Undo does not bring it back live", async () => {
    const page = load({ build: figure() });
    draw(page, [[150, 100], [250, 150]]);
    note(page, 300, 200, "swap the picture");
    await page.press("send");
    await new Promise((r) => setTimeout(r, 0));
    page.press("clear");
    expect(page.snapshot().marks).toEqual([]);
    const again = load({ storage: page.storage, session: page.session, build: figure() });
    expect(again.snapshot().last.map((m: any) => m.kind)).toEqual(["stroke", "note"]);
    expect(again.snapshot().marks).toEqual([]);
    expect(again.find("undo")[0].disabled).toBe(true);
    again.press("undo");
    expect(again.snapshot().marks).toEqual([]);
    expect(stored(again).cleared).toEqual([]);
  });

  test("a Send that was not taken (no session) leaves the round open", async () => {
    const page = load({ build: figure(), reply: { sent: false, text: "No session to tell." } });
    draw(page, [[150, 100], [250, 150]]);
    await page.press("send");
    await new Promise((r) => setTimeout(r, 0));
    expect(page.find("status")[0].textContent).toBe("No session to tell.");
    const again = load({ storage: page.storage, session: page.session, build: figure() });
    expect(again.snapshot().marks).toHaveLength(1);
  });

  test("the last round never shows its button on a page that has none", () => {
    const page = load({ build: figure() });
    expect(page.find("last")[0].hidden).toBe(true);
  });
});

describe("a deck", () => {
  const deck = (doc: Doc) => {
    const d = new Node("main", doc);
    d.setAttribute("class", "k-deck");
    d.setAttribute("data-kit-markup", "slides");
    for (const [i, top] of [0, 800, 1600].entries()) {
      const slide = new Node("section", doc);
      slide.setAttribute("class", "k-slide");
      slide.rect = { left: 0, top, width: 1000, height: 800 };
      slide.textContent = `Slide ${i + 1}`;
      d.append(slide);
    }
    doc.body.append(d);
  };

  test("marks each slide on its own", () => {
    const page = load({ build: deck });
    expect(page.find("over")).toHaveLength(3);
    draw(page, [[100, 1700], [300, 1750]], {}, 2);
    draw(page, [[100, 100], [300, 150]], {}, 0);
    const stroke = (i: number) => stored(page, "slides").marks.filter((m: any) => m.e === i);
    expect(stroke(2)).toHaveLength(1);
    expect(stroke(0)).toHaveLength(1);
    expect(stroke(1)).toHaveLength(0);
    expect(page.snapshot().elements.map((e: any) => e.label)).toEqual(["slides, slide 1", "slides, slide 2", "slides, slide 3"]);
  });

  test("the hook on the body does the same for a page that holds a deck", () => {
    const page = load({
      build: (doc) => {
        deck(doc);
        doc.querySelector(".k-deck")!.removeAttribute("data-kit-markup");
        doc.body.setAttribute("data-kit-markup", "slides");
      },
    });
    expect(page.snapshot().elements).toHaveLength(3);
  });

  test("the deck's own keys still move it, with the layer on", () => {
    const page = load({ build: deck });
    const e = page.doc.press("ArrowDown");
    expect(e.defaultPrevented).toBe(true);
  });
});

describe("the snapshot the reading script calls", () => {
  test("carries a version, the page, where it is scrolled, each element's box and each mark with where it is", () => {
    const page = load({ build: figure("cover") });
    page.win.scrollY = 40;
    draw(page, [[150, 100], [250, 150]]);
    note(page, 300, 200, "the title");
    const snap = page.snapshot();
    expect(snap.version).toBe(1);
    expect(snap.round).toBe(1);
    expect(snap.marks.map((m: any) => m.round)).toEqual([1, 1]);
    expect(snap.page).toEqual({ title: "A draft", path: "/" });
    expect(snap.viewport).toEqual({ w: 1000, h: 800 });
    expect(snap.scroll).toEqual({ x: 0, y: 40 });
    expect(snap).toMatchObject({ drawing: false, typing: false, last: [] });
    expect(snap.elements).toEqual([{ key: "cover#0", name: "cover", index: 0, label: "cover", present: true, box: { x: 100, y: 90, w: 400, h: 200 } }]);
    const [stroke, text] = snap.marks;
    expect(stroke).toMatchObject({ kind: "stroke", element: "cover#0", colour: "red", sent: false, points: 2 });
    expect(stroke.box.w).toBeCloseTo(0.25);
    expect(stroke.region.x).toBeCloseTo(100 + 0.125 * 400);
    expect(text).toMatchObject({ kind: "note", n: 1, text: "the title", at: { x: 0.5, y: 0.75 } });
    expect(text.region.w).toBeGreaterThan(24);
  });

  test("is a page function only while the hook is there", () => {
    const page = load({ build: figure() });
    expect(typeof page.win.__varnickMarkup).toBe("function");
  });
});
