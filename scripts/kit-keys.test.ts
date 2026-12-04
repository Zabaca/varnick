// make check-kit: which keys kit.js gives to a deck and which to a tab (apps/scratch/kit/v1/kit.js). The seam is the script itself, run against a stand-in for the few parts of
// the document it touches: no browser, so what it does to a real page's focus and scrolling is for the hand check. Offline.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const script = readFileSync(join(import.meta.dirname, "../apps/scratch/kit/v1/kit.js"), "utf8");

class El {
  attrs: Record<string, string> = {};
  scrolled = 0;
  focused = false;
  tabIndex = 0;
  /** What a tab list answers when asked for its tabs. */
  tabs: El[] = [];
  constructor(public tag: string, public parent?: El, public top = 0) {}
  getAttribute(name: string) {
    return this.attrs[name] ?? null;
  }
  hasAttribute(name: string) {
    return name in this.attrs;
  }
  setAttribute(name: string, value: string) {
    this.attrs[name] = value;
  }
  querySelectorAll() {
    return this.tabs;
  }
  focus() {
    this.focused = true;
  }
  getBoundingClientRect() {
    return { top: this.top };
  }
  scrollIntoView() {
    this.scrolled++;
  }
  // The selectors kit.js asks for: a tag, `[attr]`, `[attr="value"]` and `[attr=value]`, in a comma list.
  matches(selector: string) {
    return selector.split(",").some((one) => {
      const s = one.trim();
      const attr = /^\[([a-z-]+)(?:=["']?([^"'\]]*)["']?)?\]$/.exec(s);
      if (attr) return attr[1] in this.attrs && (attr[2] === undefined || this.attrs[attr[1]] === attr[2]);
      return s === this.tag;
    });
  }
  closest(selector: string): El | null {
    for (let at: El | undefined = this; at; at = at.parent) if (at.matches(selector)) return at;
    return null;
  }
}

/** The script loaded into a stand-in document with a deck of three slides, one screen apart, and its keydown handler. */
function load() {
  const slides = [0, 800, 1600].map((top) => new El("section", undefined, top));
  const handlers: Record<string, (e: unknown) => void> = {};
  const doc = {
    readyState: "complete",
    body: new El("body"),
    addEventListener: (type: string, fn: (e: unknown) => void) => (handlers[type] = fn),
    querySelectorAll: (selector: string) => (selector === ".k-deck .k-slide" ? slides : []),
    querySelector: () => null,
    getElementById: () => null,
  };
  new Function("window", "document", "Element", "MutationObserver", "innerHeight", "addEventListener", "localStorage", script)(
    {},
    doc,
    El,
    class {
      observe() {}
    },
    900,
    () => {},
    { getItem: () => null, setItem: () => {} },
  );
  /** Presses `key` on `target`; `taken` is a handler of the page that already took it (React's tab did, with preventDefault). */
  const press = (target: El, key: string, taken = false) => {
    const e = { target, key, shiftKey: false, defaultPrevented: taken, preventDefault() { this.defaultPrevented = true; } };
    handlers.keydown(e);
    return e;
  };
  return { slides, press, moved: () => slides.map((s) => s.scrolled) };
}

/** A tab in a tab list: React's tabs (`data-kit-managed`) or a plain page's. */
function tab(managed: boolean) {
  const tabs = new El("div");
  tabs.attrs["data-kit-tabs"] = "";
  if (managed) tabs.attrs["data-kit-managed"] = "";
  const trigger = new El("button", tabs);
  trigger.attrs.role = "tab";
  return trigger;
}

describe("a tab inside a deck", () => {
  test("a React tab leaves the keys it doesn't use to the deck", () => {
    for (const key of ["ArrowDown", "PageDown"]) {
      const { press, moved } = load();
      const e = press(tab(true), key);
      expect(moved()).toEqual([0, 1, 0]);
      expect(e.defaultPrevented).toBe(true);
    }
    const { press, moved } = load();
    press(tab(true), "ArrowUp");
    expect(moved()).toEqual([1, 0, 0]);
  });

  test("a React tab keeps the keys it uses: it has taken them, so the deck doesn't move", () => {
    const { press, moved } = load();
    press(tab(true), "ArrowRight", true);
    press(tab(true), "ArrowLeft", true);
    press(tab(true), "Home", true);
    expect(moved()).toEqual([0, 0, 0]);
  });

  test("a plain page's tab moves between tabs with left and right, and gives the deck the other keys", () => {
    const { press, moved } = load();
    const first = tab(false);
    const second = new El("button", first.parent);
    second.attrs.role = "tab";
    (first.parent as El).tabs = [first, second];
    const e = press(first, "ArrowRight");
    expect(e.defaultPrevented).toBe(true);
    expect(second.focused).toBe(true);
    expect(moved()).toEqual([0, 0, 0]);
    const down = load();
    down.press(tab(false), "ArrowDown");
    expect(down.moved()).toEqual([0, 1, 0]);
  });

  test("a key in a field is the field's", () => {
    const { press, moved } = load();
    press(new El("input"), "ArrowDown");
    expect(moved()).toEqual([0, 0, 0]);
  });

  test("Space on a tab is the tab's, not the deck's", () => {
    const { press, moved } = load();
    press(tab(true), " ");
    expect(moved()).toEqual([0, 0, 0]);
  });
});
