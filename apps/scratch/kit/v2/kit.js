/*
  Varnick kit, version 1: the one script that makes the kit's few behaving pieces behave,
  the same for a plain page and a React page. Document-level delegation, so markup that React renders
  later works with no init call. No dependencies.
*/
(() => {
  // A page that loads this both ways (the React side imports it, a plain tag loads it) would otherwise listen twice and move two slides for a key.
  if (window.__varnickKit) return;
  window.__varnickKit = true;
  const doc = document;
  // A frozen copy of the kit (freeze.ts puts this flag before it) keeps its other pieces and leaves the markup layer inert: a frozen page is for keeping or sending.
  const frozen = !!window.__varnickKitFrozen;

  // The page's storage and the tab's. Either can be refused (private mode), and what is kept then lasts for the page.
  const keeper = (area) => ({
    get(k) { try { return area().getItem(k); } catch { return null; } },
    set(k, v) { try { area().setItem(k, v); } catch { /* kept for the page only */ } },
  });
  const store = keeper(() => localStorage);
  const tabStore = keeper(() => sessionStorage);

  // Tabs of a plain page: click and arrow keys; the markup is role=tablist, role=tab (aria-controls) and role=tabpanel. The React side (data-kit-managed) switches its own.
  function selectTab(tab) {
    const tabs = tab.closest("[data-kit-tabs]");
    if (!tabs || tabs.hasAttribute("data-kit-managed")) return;
    for (const t of tabs.querySelectorAll('[role="tab"]')) {
      const on = t === tab;
      t.setAttribute("aria-selected", String(on));
      t.tabIndex = on ? 0 : -1;
      const panel = doc.getElementById(t.getAttribute("aria-controls"));
      if (panel) panel.hidden = !on;
    }
  }

  // Copy button.
  async function copy(btn) {
    const text = btn.getAttribute("data-kit-copy") ?? "";
    try { await navigator.clipboard.writeText(text); }
    catch {
      const ta = doc.createElement("textarea");
      ta.value = text; doc.body.append(ta); ta.select();
      try { doc.execCommand("copy"); } catch { /* nothing to do */ }
      ta.remove();
    }
    const label = btn.querySelector("[data-kit-label]");
    if (label) {
      const was = label.dataset.was ?? label.textContent;
      label.dataset.was = was;
      label.textContent = "Copied";
      setTimeout(() => { label.textContent = was; }, 1400);
    }
  }

  // Media: opens large in a dialog.
  function openMedia(frame) {
    let dlg = doc.getElementById("k-lightbox");
    if (!dlg) {
      dlg = doc.createElement("dialog");
      dlg.id = "k-lightbox";
      dlg.className = "k-lightbox";
      dlg.innerHTML = '<div data-slot></div><form method="dialog"><button class="k-btn k-btn-outline k-btn-sm">Close</button></form>';
      dlg.addEventListener("click", (e) => { if (e.target === dlg) dlg.close(); });
      doc.body.append(dlg);
    }
    dlg.querySelector("[data-slot]").replaceChildren(...[...frame.children].map((c) => c.cloneNode(true)));
    dlg.showModal();
  }

  doc.addEventListener("click", (e) => {
    const t = e.target instanceof Element ? e.target : null;
    if (!t) return;
    const tab = t.closest('[role="tab"]');
    if (tab) selectTab(tab);
    const cp = t.closest("[data-kit-copy]");
    if (cp) copy(cp);
    const media = t.closest("[data-kit-media]");
    if (media) openMedia(media);
  });

  doc.addEventListener("keydown", (e) => {
    const t = e.target instanceof Element ? e.target : null;
    if (!t || e.defaultPrevented) return;
    // Tabs: left and right move between triggers. A React tab (data-kit-managed) moves itself and has already called preventDefault for the keys it uses (the top of this handler
    // returns for those); the others, up and down and the Page keys among them, are the deck's, as for any other element in it.
    const tab = t.closest('[role="tab"]');
    if (tab && !tab.closest("[data-kit-managed]") && (e.key === "ArrowRight" || e.key === "ArrowLeft")) {
      const all = [...tab.closest("[data-kit-tabs]").querySelectorAll('[role="tab"]')];
      const next = all[(all.indexOf(tab) + (e.key === "ArrowRight" ? 1 : -1) + all.length) % all.length];
      next.focus(); selectTab(next); e.preventDefault();
      return;
    }
    // Deck: arrows, Page keys, space, Home and End move by slide, unless a field has the keys.
    const slides = [...doc.querySelectorAll(".k-deck .k-slide")];
    if (!slides.length || t.closest("input, textarea, select, [contenteditable], dialog")) return;
    // Space presses a focused button, link or tab; the arrow keys still move the deck after a click left focus on one.
    if (e.key === " " && t.closest("button, a, summary, [role=tab]")) return;
    const forward = ["ArrowRight", "ArrowDown", "PageDown"].includes(e.key) || (e.key === " " && !e.shiftKey);
    const back = ["ArrowLeft", "ArrowUp", "PageUp"].includes(e.key) || (e.key === " " && e.shiftKey);
    if (!forward && !back && e.key !== "Home" && e.key !== "End") return;
    const at = currentSlide(slides);
    const to = e.key === "Home" ? 0 : e.key === "End" ? slides.length - 1 : Math.min(slides.length - 1, Math.max(0, at + (forward ? 1 : -1)));
    slides[to].scrollIntoView({ block: "start" });
    e.preventDefault();
  });

  function currentSlide(slides) {
    const mid = innerHeight * 0.4;
    let best = 0;
    slides.forEach((s, i) => { if (s.getBoundingClientRect().top <= mid) best = i; });
    return best;
  }

  // Checklist: ticks are remembered by the list's name and the item's index.
  function restoreChecklists() {
    for (const list of doc.querySelectorAll("[data-kit-check]:not([data-kit-ready])")) {
      list.setAttribute("data-kit-ready", "");
      const key = "k-check:" + list.getAttribute("data-kit-check");
      const saved = JSON.parse(store.get(key) || "[]");
      const boxes = [...list.querySelectorAll('input[type="checkbox"]')];
      boxes.forEach((b, i) => { b.checked = saved.includes(i); });
      list.addEventListener("change", () => store.set(key, JSON.stringify(boxes.flatMap((b, i) => (b.checked ? [i] : [])))));
    }
  }

  // ReplyForm: posts what the user typed to Scratch's Send route (send.ts), only when the form is submitted, and shows the one line it answers with.
  // The path names no host or port, so it works from the phone and another Mac too.
  doc.addEventListener("submit", async (e) => {
    const form = e.target instanceof Element ? e.target.closest("[data-kit-reply]") : null;
    if (!form) return;
    e.preventDefault();
    const status = form.querySelector(".k-reply-status");
    const field = form.querySelector("textarea");
    const button = form.querySelector('button[type="submit"]');
    const say = (text) => { if (status) status.textContent = text; };
    const text = field ? field.value.trim() : "";
    if (!text) return say("Write something first.");
    if (button) button.disabled = true;
    say("Sending…");
    try {
      const reply = await fetch("/__varnick/send", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ text }),
      }).then((r) => r.json());
      say(reply.text);
      if (reply.sent) field.value = "";
    } catch {
      say("This page couldn't reach Scratch. Nothing was sent.");
    } finally {
      if (button) button.disabled = false;
    }
  });

  // SecretField: the frame Scratch's server draws for a secret (secret.ts), where the user types a key or a token that goes to a destination and never to the session. The page
  // can't see into the frame. What it does for it: gives a plain page's frame its address, sizes it, loads it again when it asks, and carries the sealed envelope the frame hands
  // it to Scratch's own route and the sealed answer back. It can open neither. The path names no host or port, so it works from the phone and another Mac too.
  const secretAddress = (frame) => {
    const theme = doc.documentElement.getAttribute("data-theme");
    return "/__varnick/secret?dest=" + encodeURIComponent(frame.getAttribute("data-kit-secret") || "") + (theme === "light" || theme === "dark" ? "&theme=" + theme : "");
  };
  function readySecretFields() {
    if (frozen) return;
    for (const frame of doc.querySelectorAll("iframe[data-kit-secret]:not([data-kit-ready])")) {
      frame.setAttribute("data-kit-ready", "");
      if (!frame.getAttribute("src")) frame.setAttribute("src", secretAddress(frame));
    }
  }
  addEventListener("message", async (e) => {
    const m = e.data;
    if (frozen || !m || m.varnickSecret !== 1) return;
    const frame = [...doc.querySelectorAll("iframe[data-kit-secret]")].find((f) => f.contentWindow === e.source);
    if (!frame) return;
    if (m.kind === "size" && Number.isFinite(m.height)) frame.style.height = Math.min(480, Math.max(96, Math.round(m.height))) + "px";
    else if (m.kind === "reload") frame.setAttribute("src", secretAddress(frame));
    else if (m.kind === "sealed") {
      let reply;
      try {
        reply = await fetch("/__varnick/secret", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ kid: m.kid, dest: m.dest, iv: m.iv, data: m.data }),
        }).then((r) => r.json());
      } catch {
        reply = { stored: false, note: "unreachable" };
      }
      // The frame is of no origin, so the answer can name none; its sealed part is all the frame believes.
      e.source.postMessage({ varnickSecret: 1, kind: "answer", iv: reply.iv, data: reply.data, note: reply.note }, "*");
      frame.dispatchEvent(new CustomEvent("varnick-secret", { bubbles: true, detail: { dest: frame.getAttribute("data-kit-secret"), stored: reply.stored === true } }));
    }
  });

  // Deck: the counter, found each time since a React page renders the deck after this script has run.
  function deckCounter() {
    const slides = [...doc.querySelectorAll(".k-deck .k-slide")];
    const out = doc.querySelector("[data-kit-counter]");
    // Written only when it changes: the observer below watches this very node.
    const text = `${currentSlide(slides) + 1} / ${slides.length}`;
    if (slides.length && out && out.textContent !== text) out.textContent = text;
  }
  addEventListener("scroll", deckCounter, { passive: true });
  addEventListener("resize", deckCounter);

  // Markup: an element with data-kit-markup="<name>" can be drawn on and given numbered notes (kit.md, Markup; where-it-breaks says what binds v1 and v2). One container under <html>
  // holds an overlay over each marked element, so a re-render or a clipping parent can't touch a mark; skill/read-marks.ts reads window.__varnickMarkup() over CDP.
  const markup = (() => {
    const win = window;
    const SVG = "http://www.w3.org/2000/svg";
    const STYLES = "/__varnick/kit/v2/markup.css";
    const INK = ["red", "orange", "green", "blue"];
    const GAP = 16; // between a pin and its note's box
    const PIN = 12; // a pin's radius
    const NOTE = { w: 190, h: 62 }; // a note's box before it can be measured
    let latest = 0;
    const stamp = () => (latest = Math.max(latest + 1, Date.now()));
    const near = (n) => Math.round(n * 10000) / 10000;
    const clamp01 = (n) => Math.min(1, Math.max(0, n));
    const raf = (fn) => (win.requestAnimationFrame ? win.requestAnimationFrame(fn) : setTimeout(fn, 16));

    let active = false;
    let targets = [];
    let root = null;
    let sheet = null;
    let bar = null;
    let timer = 0;
    let queued = false;
    let live = null; // the stroke being drawn
    let drag = null; // the note's box being moved
    let moving = null; // the bar being moved: where the press began and where the bar was
    let typing = null; // the note being written
    let pressing = null; // an Undo press under way: a note emptied by the blur it causes is the undo (a press: { removed })
    const stores = new Map();
    const overlays = new Map();
    const uiKey = () => "k-mark-ui:" + win.location.pathname;
    const ui = { on: true, tool: "pen", colour: "red", hide: false, notes: true, last: false, stylus: false, x: 0, y: 0 };
    let menuOpen = false; // the view menu, never kept

    // Where a note's box goes: beside its pin, on the side with more room, and never over the pin. A box the user moved keeps where it was dropped (`saved`, fractions of the
    // element). Sizes and places are in pixels of the marked element.
    function boxAt(px, py, bw, bh, w, h, saved) {
      if (saved) return { left: saved.x * w, top: saved.y * h };
      let left = px <= w - px ? px + GAP : px - GAP - bw;
      let top = py - bh / 2;
      left = Math.max(0, Math.min(left, w - bw));
      top = Math.max(0, Math.min(top, h - bh));
      // A small element can slide the box over the pin: it goes below the pin then, or above when there is no room below.
      if (px + PIN > left && px - PIN < left + bw && py + PIN > top && py - PIN < top + bh) top = py + GAP + bh <= h ? py + GAP : py - GAP - bh;
      return { left, top };
    }

    function storeOf(name) {
      let s = stores.get(name);
      if (s) return s;
      const key = "k-mark:" + win.location.pathname + ":" + name;
      try { s = JSON.parse(store.get(key) || "null"); } catch { s = null; }
      if (!s || s.v !== 1 || !Array.isArray(s.marks)) s = { v: 1, round: 1, marks: [], last: [], cleared: [] };
      s.key = key;
      // A note with no words, saved while it was open, is no mark when the page loads again.
      const worded = (m) => m.k !== "n" || (typeof m.t === "string" && m.t.trim());
      const before = s.marks.length + (s.last || []).length + (s.cleared || []).length;
      s.marks = s.marks.filter(worded);
      s.last = (s.last || []).filter(worded);
      s.cleared = (s.cleared || []).filter(worded);
      // A round that was sent leaves the page when it next loads, and is kept as the last round, whether its marks were cleared since or not (an Undo must not bring them back).
      const kept = (m) => m.r >= s.round;
      const sent = [...s.cleared, ...s.marks].filter((m) => !kept(m));
      if (sent.length) { s.last = sent; s.marks = s.marks.filter(kept); s.cleared = s.cleared.filter(kept); }
      stores.set(name, s);
      if (sent.length || before !== s.marks.length + s.last.length + s.cleared.length) save(s);
      return s;
    }
    function save(s) {
      const { key, ...plain } = s;
      store.set(key, JSON.stringify(plain));
    }
    const saveUi = () => tabStore.set(uiKey(), JSON.stringify(ui));
    const everyStore = () => [...new Set(targets.map((t) => t.name))].map(storeOf);
    // A note's number: its place among the notes of its list.
    const numberOf = (list, m) => list.filter((x) => x.k === "n").indexOf(m) + 1;

    // The marked elements: the hook's element, or each slide when it is on a deck (or on a page that holds one).
    function scan() {
      const found = [];
      const seen = {};
      for (const host of doc.querySelectorAll("[data-kit-markup]")) {
        const name = (host.getAttribute("data-kit-markup") || "").trim() || "page";
        const slides = [...host.querySelectorAll(host.matches(".k-deck") ? ".k-slide" : ".k-deck .k-slide")];
        for (const [i, el] of (slides.length ? slides : [host]).entries()) {
          const index = (seen[name] = (seen[name] ?? -1) + 1);
          found.push({ name, index, key: name + "#" + index, el, label: slides.length ? `${name}, slide ${i + 1}` : name });
        }
      }
      return found;
    }

    // An element's box in the document's own coordinates; the whole page for the body. The body's own size is read, not the document's, which the layer's overlays would hold up.
    function boxOf(el) {
      if (el === doc.body || el === doc.documentElement) {
        const b = doc.body;
        return { x: 0, y: 0, w: Math.max(b.scrollWidth || 0, doc.documentElement.clientWidth || 0, 1), h: Math.max(b.scrollHeight || 0, b.offsetHeight || 0, win.innerHeight || 0, 1) };
      }
      const r = el.getBoundingClientRect();
      return { x: r.left + (win.scrollX || 0), y: r.top + (win.scrollY || 0), w: r.width, h: r.height };
    }

    // What the page has under a point, in words for the session: the first element that is not the layer's own.
    function under(clientX, clientY) {
      const stack = typeof doc.elementsFromPoint === "function" ? doc.elementsFromPoint(clientX, clientY) : [];
      const el = stack.find((e) => !(root && root.contains(e)));
      if (!el) return null;
      const classes = (el.getAttribute("class") || "").split(/\s+/).filter(Boolean);
      const words = (el.textContent || "").trim().split(/\s+/).slice(0, 8).join(" ");
      return { tag: String(el.tagName || "").toLowerCase(), ref: classes.find((c) => c.startsWith("k-")) || (el.id ? "#" + el.id : classes[0] || ""), text: words.slice(0, 60) };
    }
    // Under a mark's start, middle and end.
    function underMarks(o, points) {
      const r = o.box.getBoundingClientRect();
      const out = [];
      for (const [fx, fy] of [points[0], points[Math.floor(points.length / 2)], points[points.length - 1]]) {
        const u = under(r.left + fx * r.width, r.top + fy * r.height);
        if (u && !out.some((x) => x.tag === u.tag && x.ref === u.ref && x.text === u.text)) out.push(u);
      }
      return out;
    }

    // The model: one ordered list of marks for each name, so Undo takes the last.
    function add(s, mark) {
      s.marks.push({ id: (s.seq = (s.seq || 0) + 1), at: stamp(), r: s.round, ...mark });
      s.cleared = [];
      save(s);
    }
    // The store whose last action is the newest: a Clear that can still be undone, or its last mark.
    function lastAction() {
      let best = null;
      for (const s of everyStore()) {
        const at = s.cleared.length ? s.clearedAt : s.marks.length ? s.marks[s.marks.length - 1].at : 0;
        if (at && (!best || at > best.at)) best = { s, at };
      }
      return best && best.s;
    }
    function undo() {
      // The press blurred a note that was empty, and its removal is the undo.
      const press = pressing;
      pressing = null;
      if (press && press.removed) return;
      const s = lastAction();
      if (!s) return;
      if (s.cleared.length) { s.marks = s.cleared; s.cleared = []; } else s.marks.pop();
      save(s);
      refresh();
    }
    function clear() {
      const at = stamp();
      for (const s of everyStore()) {
        if (!s.marks.length) continue;
        s.cleared = s.marks;
        s.clearedAt = at;
        s.marks = [];
        save(s);
      }
      refresh();
    }

    // An overlay over each marked element, holding its strokes (an SVG drawn in fractions of the box) and its notes.
    function makeOverlay(t) {
      const box = doc.createElement("div");
      box.setAttribute("data-mk", "over");
      const svg = doc.createElementNS(SVG, "svg");
      svg.setAttribute("data-mk", "svg");
      svg.setAttribute("viewBox", "0 0 1 1");
      svg.setAttribute("preserveAspectRatio", "none");
      const groups = {};
      for (const g of ["last", "ink", "links"]) {
        groups[g] = doc.createElementNS(SVG, "g");
        svg.append(groups[g]);
      }
      box.append(svg);
      root.append(box);
      const o = { t, box, groups, notes: new Map(), w: 0, h: 0, s: storeOf(t.name) };
      wire(o);
      render(o);
      return o;
    }

    function pathOf(points, colour, faint) {
      const p = doc.createElementNS(SVG, "path");
      p.setAttribute("data-c", colour);
      if (faint) p.setAttribute("data-last", "true");
      p.setAttribute("d", dOf(points));
      return p;
    }
    const dOf = (points) => (points.length === 1 ? `M${points[0][0]} ${points[0][1]}l0.0001 0` : "M" + points.map(([x, y]) => `${x} ${y}`).join("L"));

    // A note's pin and its box, kept while its mark stays so the box keeps its focus. A faint one, from the last round, is only to read.
    function noteEntry(o, id, faint) {
      let e = o.notes.get(id);
      if (e) return e;
      const pin = doc.createElement("div");
      pin.setAttribute("data-mk", "pin");
      const box = doc.createElement("div");
      box.setAttribute("data-mk", "box");
      const grip = doc.createElement("i");
      grip.setAttribute("data-mk", "grip");
      grip.setAttribute("title", "Drag the note");
      const words = doc.createElement(faint ? "div" : "textarea");
      if (faint) words.setAttribute("data-mk", "words");
      else { words.setAttribute("rows", "2"); words.setAttribute("placeholder", "Note"); words.setAttribute("spellcheck", "false"); }
      if (faint) box.append(words); else box.append(grip, words);
      o.box.append(pin, box);
      e = { pin, box, grip, words, m: null, faint };
      o.notes.set(id, e);
      if (faint) { pin.setAttribute("data-last", "true"); box.setAttribute("data-last", "true"); return e; }
      words.addEventListener("input", () => { e.m.t = words.value; save(o.s); place(); sync(); });
      words.addEventListener("focus", () => { typing = e; });
      words.addEventListener("blur", () => {
        if (typing === e) typing = null;
        if (!e.m.t.trim()) {
          o.s.marks = o.s.marks.filter((x) => x !== e.m);
          save(o.s);
          if (pressing) pressing.removed = true;
          refresh();
        }
      });
      grip.addEventListener("pointerdown", (ev) => {
        if (ev.button > 0) return;
        ev.preventDefault();
        if (grip.setPointerCapture) grip.setPointerCapture(ev.pointerId);
        const at = box.getBoundingClientRect();
        drag = { e, id: ev.pointerId, dx: ev.clientX - at.left, dy: ev.clientY - at.top };
      });
      grip.addEventListener("pointermove", (ev) => {
        if (!drag || drag.e !== e || ev.pointerId !== drag.id || !o.w || !o.h) return;
        const r = o.box.getBoundingClientRect();
        e.m.bx = near((ev.clientX - drag.dx - r.left) / o.w);
        e.m.by = near((ev.clientY - drag.dy - r.top) / o.h);
        place();
      });
      const drop = () => { if (drag && drag.e === e) { drag = null; save(o.s); } };
      grip.addEventListener("pointerup", drop);
      grip.addEventListener("pointercancel", drop);
      return e;
    }

    // What an overlay shows, from the model.
    function render(o) {
      const s = storeOf(o.t.name);
      o.s = s;
      const mine = s.marks.filter((m) => m.e === o.t.index);
      const faint = ui.last ? s.last.filter((m) => m.e === o.t.index) : [];
      const strokes = (list, isFaint) => list.filter((m) => m.k === "s").map((m) => pathOf(m.p, m.c, isFaint));
      o.groups.ink.replaceChildren(...strokes(mine, false));
      if (live && live.o === o) o.groups.ink.append(live.el);
      o.groups.last.replaceChildren(...strokes(faint, true));
      const wanted = new Map();
      for (const m of mine) if (m.k === "n") wanted.set("n" + m.id, { m, n: numberOf(s.marks, m), faint: false });
      for (const m of faint) if (m.k === "n") wanted.set("l" + m.id, { m, n: numberOf(s.last, m), faint: true });
      for (const [id, e] of o.notes) if (!wanted.has(id)) { e.pin.remove(); e.box.remove(); o.notes.delete(id); }
      for (const [id, w] of wanted) {
        const e = noteEntry(o, id, w.faint);
        e.m = w.m;
        e.pin.textContent = String(w.n);
        for (const x of [e.pin, e.box]) x.setAttribute("data-c", w.m.c);
        if (w.faint) e.words.textContent = w.m.t;
        else if (e.words.value !== w.m.t) e.words.value = w.m.t;
        e.pin.style.left = `${w.m.x * 100}%`;
        e.pin.style.top = `${w.m.y * 100}%`;
      }
    }

    // Overlays follow their elements through scrolling (of any scroller), resizing and a page that renders again. Notes' boxes are placed from the size the element has now.
    function place() {
      for (const o of overlays.values()) {
        const here = targets.find((t) => t.key === o.t.key);
        o.box.setAttribute("data-gone", String(!here || here.el.isConnected === false));
        if (!here) continue;
        o.t = here;
        const b = boxOf(here.el);
        o.w = b.w;
        o.h = b.h;
        o.box.style.left = `${b.x}px`;
        o.box.style.top = `${b.y}px`;
        o.box.style.width = `${b.w}px`;
        o.box.style.height = `${b.h}px`;
        const links = [];
        for (const e of o.notes.values()) {
          const px = e.m.x * b.w;
          const py = e.m.y * b.h;
          const bw = e.box.offsetWidth || NOTE.w;
          const bh = e.box.offsetHeight || NOTE.h;
          const at = boxAt(px, py, bw, bh, b.w, b.h, e.m.bx !== undefined && e.m.by !== undefined ? { x: e.m.bx, y: e.m.by } : null);
          e.box.style.left = `${at.left}px`;
          e.box.style.top = `${at.top}px`;
          // A short line from the pin to the nearest point of its box.
          const nx = Math.min(Math.max(px, at.left), at.left + bw);
          const ny = Math.min(Math.max(py, at.top), at.top + bh);
          if (b.w && b.h && Math.hypot(nx - px, ny - py) > PIN) {
            const line = doc.createElementNS(SVG, "line");
            line.setAttribute("data-c", e.m.c);
            if (e.faint) line.setAttribute("data-last", "true");
            for (const [k, v] of [["x1", px / b.w], ["y1", py / b.h], ["x2", nx / b.w], ["y2", ny / b.h]]) line.setAttribute(k, String(near(v)));
            links.push(line);
          }
        }
        o.groups.links.replaceChildren(...links);
      }
    }

    // Drawing and placing notes: pointer events on an overlay, which has them only while Mark is on.
    function wire(o) {
      const at = (e) => {
        const r = o.box.getBoundingClientRect();
        return { r, p: [near(clamp01((e.clientX - r.left) / (r.width || 1))), near(clamp01((e.clientY - r.top) / (r.height || 1)))] };
      };
      o.box.addEventListener("pointerdown", (e) => {
        if (!ui.on || ui.hide || e.button > 0 || e.isPrimary === false) return;
        if (e.target && e.target.closest && e.target.closest('[data-mk="box"]')) return;
        // Once a stylus has been used only the stylus draws, and a finger scrolls.
        if (e.pointerType === "pen" && !ui.stylus) { ui.stylus = true; saveUi(); sync(); }
        if (e.pointerType === "touch" && ui.stylus) return;
        e.preventDefault();
        const { p } = at(e);
        if (ui.tool === "note") {
          // A note placed with Notes folded would be written blind.
          if (!ui.notes) { ui.notes = true; saveUi(); }
          add(o.s, { k: "n", e: o.t.index, c: ui.colour, x: p[0], y: p[1], t: "", u: underMarks(o, [p]) });
          const id = "n" + o.s.marks[o.s.marks.length - 1].id;
          refresh();
          // Focus comes after the click has finished with the page, or the click would take it back.
          raf(() => { const entry = o.notes.get(id); if (entry) entry.words.focus(); });
          return;
        }
        if (o.box.setPointerCapture) o.box.setPointerCapture(e.pointerId);
        live = { o, id: e.pointerId, mark: { k: "s", e: o.t.index, c: ui.colour, p: [p] }, el: pathOf([p], ui.colour, false) };
        o.groups.ink.append(live.el);
      });
      o.box.addEventListener("pointermove", (e) => {
        if (!live || live.o !== o || e.pointerId !== live.id) return;
        const { r, p } = at(e);
        const was = live.mark.p[live.mark.p.length - 1];
        if (Math.hypot((p[0] - was[0]) * r.width, (p[1] - was[1]) * r.height) < 2) return;
        live.mark.p.push(p);
        live.el.setAttribute("d", dOf(live.mark.p));
      });
      const end = (e) => {
        if (!live || live.o !== o || e.pointerId !== live.id) return;
        const { mark } = live;
        live = null;
        add(o.s, { ...mark, u: underMarks(o, mark.p) });
        refresh();
      };
      o.box.addEventListener("pointerup", end);
      o.box.addEventListener("pointercancel", end);
    }

    // The bar: floats at the bottom left, buttons only, and moves by its handle. Off, it is the one Mark button (and Send, while marks wait); on, the rest opens beside it in one row, which may wrap on a narrow screen.
    const ICONS = {
      pen: ["M4 20l4-1L19 8l-3-3L5 16l-1 4z", "M14 7l3 3"],
      note: ["M5 5h14v11h-8l-4 3v-3H5V5z", "M9 9h6M9 12h4"],
      undo: ["M9 6L5 10l4 4", "M5 10h9a5 5 0 010 10h-3"],
      clear: ["M5 7h14M10 7V4h4v3M7 7l1 13h8l1-13"],
      eye: ["M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z", "M12 9a3 3 0 100 6 3 3 0 000-6z"],
      send: ["M4 12l16-8-6 16-3-7-7-1z"],
      move: ["M9 6h.01M15 6h.01M9 12h.01M15 12h.01M9 18h.01M15 18h.01"],
    };
    function icon(name) {
      const svg = doc.createElementNS(SVG, "svg");
      svg.setAttribute("viewBox", "0 0 24 24");
      svg.setAttribute("aria-hidden", "true");
      svg.setAttribute("data-mk", "icon");
      svg.setAttribute("data-art", name);
      for (const d of ICONS[name]) {
        const path = doc.createElementNS(SVG, "path");
        path.setAttribute("d", d);
        svg.append(path);
      }
      // The eye is struck through while the marks are hidden (the stylesheet shows the stroke).
      if (name === "eye") {
        const slash = doc.createElementNS(SVG, "path");
        slash.setAttribute("d", "M4 4l16 16");
        slash.setAttribute("data-mk", "slash");
        svg.append(slash);
      }
      return svg;
    }
    // A button with words, icons or both. `text` is what shows; `label` is the name a screen reader gets, needed only when there is no text.
    function button(what, title, onClick, { label, text, art } = {}) {
      const b = doc.createElement("button");
      b.setAttribute("type", "button");
      b.setAttribute("data-mk", what);
      b.setAttribute("title", title);
      if (label) b.setAttribute("aria-label", label);
      for (const a of [].concat(art || [])) b.append(icon(a));
      if (text) {
        const words = doc.createElement("span");
        words.textContent = text;
        b.append(words);
      }
      b.addEventListener("click", onClick);
      return b;
    }
    // A switch of the view menu: its words, and on the right whether it is on.
    function setting(what, title, label, onClick) {
      const b = button(what, title, onClick, { text: label });
      const state = doc.createElement("span");
      state.setAttribute("data-mk", "state");
      b.append(state);
      b.state = state;
      return b;
    }
    const group = (what, name, ...parts) => {
      const g = doc.createElement("span");
      g.setAttribute("data-mk", what);
      g.setAttribute("role", "group");
      g.setAttribute("aria-label", name);
      g.append(...parts);
      return g;
    };
    function build() {
      sheet = doc.createElement("link");
      sheet.setAttribute("rel", "stylesheet");
      sheet.setAttribute("href", STYLES);
      // The layer stays out of sight until its stylesheet is there, so it never shows unstyled.
      // The bar is placed once the stylesheet is there, since before it the bar has no size to hold on the screen.
      sheet.onload = () => { if (root) { root.hidden = false; placeBar(); saveUi(); } };
      doc.head.append(sheet);
      root = doc.createElement("div");
      root.setAttribute("class", "k-mk");
      root.hidden = true;
      const b = {};
      b.mark = button("mark", "Turn marking on or off", () => set({ on: !ui.on, hide: ui.on ? ui.hide : false }), { text: "Mark", art: ["pen", "eye"] });
      b.pen = button("pen", "Pen: draw", () => set({ on: true, tool: "pen", hide: false }), { label: "Pen", art: "pen" });
      b.note = button("note", "Note: click a spot and type", () => set({ on: true, tool: "note", hide: false }), { label: "Note", art: "note" });
      b.ink = INK.map((c) => {
        const x = button("ink", c, () => set({ colour: c }), { label: c });
        x.setAttribute("data-c", c);
        return x;
      });
      b.undo = button("undo", "Undo: take back the last mark", undo, { label: "Undo", art: "undo" });
      // A press ends at its own click, or at the next pointerdown or keydown anywhere (a press let go off the button has no click), so an Undo from the keyboard later is a new one. No timer: a tap's
      // blur and click may come a task after its pointerup.
      b.undo.addEventListener("pointerdown", (start) => {
        const mine = (pressing = { removed: false });
        const over = (e) => {
          if (e === start) return;
          doc.removeEventListener("pointerdown", over, true);
          doc.removeEventListener("keydown", over, true);
          if (pressing === mine) pressing = null;
        };
        doc.addEventListener("pointerdown", over, true);
        doc.addEventListener("keydown", over, true);
      });
      b.clear = button("clear", "Clear: remove every mark; Undo brings them back", clear, { label: "Clear", art: "clear" });
      b.eye = button("view", "View: hide the marks, fold the notes, show the last round", () => { menuOpen = !menuOpen; sync(); }, { label: "View", art: "eye" });
      b.hide = setting("hide", "Hide the marks, to see the page as it is", "Hide marks", () => set({ hide: !ui.hide }));
      b.notes = setting("notes", "Open the notes' words, or fold them down to their pins", "Notes", () => set({ notes: !ui.notes }));
      b.last = setting("last", "Show the last round's marks, faint", "Last round", () => set({ last: !ui.last }));
      b.menu = group("menu", "View", b.hide, b.notes, b.last);
      // Mark off with marks waiting, the user can still send them.
      b.send = button("send", "Send: tell the session the marks are ready to read", send, { text: "Send", art: "send" });
      b.count = doc.createElement("span");
      b.count.setAttribute("data-mk", "count");
      b.send.append(b.count);
      const status = doc.createElement("span");
      status.setAttribute("data-mk", "status");
      status.setAttribute("role", "status");
      b.tools = doc.createElement("span");
      b.tools.setAttribute("data-mk", "tools");
      b.tools.append(group("switch", "Tool", b.pen, b.note), group("colours", "Colour", ...b.ink), group("edits", "Edit", b.undo, b.clear), b.eye, b.menu);
      // Tabbing out of the menu closes it. A focus that goes nowhere (a click on text) is the press handler's.
      b.tools.addEventListener("focusout", (e) => {
        const to = e.relatedTarget;
        if (menuOpen && to && !b.eye.contains(to) && !b.menu.contains(to)) {
          menuOpen = false;
          sync();
        }
      });
      // The handle moves the bar: drag it, or focus it and press an arrow key; a double press puts the bar back at the bottom left.
      b.move = button("move", "Move the toolbar: drag it, or use the arrow keys; double-click puts it back", () => {}, { label: "Move the toolbar", art: "move" });
      b.move.addEventListener("pointerdown", (ev) => {
        if (ev.button > 0) return;
        ev.preventDefault();
        try { b.move.setPointerCapture(ev.pointerId); } catch { /* a pointer that is already gone; the move still follows the handle */ }
        moving = { id: ev.pointerId, px: ev.clientX, py: ev.clientY, x: ui.x, y: ui.y };
      });
      b.move.addEventListener("pointermove", (ev) => {
        if (!moving || ev.pointerId !== moving.id) return;
        ui.x = moving.x + (ev.clientX - moving.px);
        ui.y = moving.y - (ev.clientY - moving.py);
        placeBar();
      });
      const dropBar = (ev) => {
        if (!moving || ev.pointerId !== moving.id) return;
        moving = null;
        saveUi();
      };
      b.move.addEventListener("pointerup", dropBar);
      b.move.addEventListener("pointercancel", dropBar);
      b.move.addEventListener("dblclick", () => { ui.x = 0; ui.y = 0; placeBar(); saveUi(); });
      b.move.addEventListener("keydown", (ev) => {
        const step = ev.shiftKey ? 64 : 16;
        const by = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, step], ArrowDown: [0, -step] }[ev.key];
        if (!by) return;
        ev.preventDefault();
        ui.x += by[0];
        ui.y += by[1];
        placeBar();
        saveUi();
      });
      const wrap = doc.createElement("div");
      wrap.setAttribute("data-mk", "bar");
      wrap.append(b.move, b.mark, b.tools, b.send, status);
      root.append(wrap);
      doc.documentElement.append(root);
      bar = { b, status, wrap };
      placeBar();
    }
    // A window that is resized pulls the bar back on, and what it settled on is what a reload gets.
    function onResize() {
      placeBar();
      saveUi();
    }
    // Puts the bar where the user left it, and keeps all of it on the screen: the bar is fixed by its left and bottom edges, so x and y are how far it has moved right and up from the
    // corner. The view menu opens below the bar instead of above it when the bar is too near the top for it.
    function placeBar() {
      if (!bar) return;
      const { wrap } = bar;
      if (!Number.isFinite(ui.x)) ui.x = 0;
      if (!Number.isFinite(ui.y)) ui.y = 0;
      const move = () => {
        // Inline, over the stylesheet's corner: the same safe-area gaps, plus how far the bar has been moved.
        wrap.style.left = ui.x ? `calc(12px + env(safe-area-inset-left, 0px) + ${ui.x}px)` : "";
        wrap.style.bottom = ui.y ? `calc(12px + env(safe-area-inset-bottom, 0px) + ${ui.y}px)` : "";
      };
      move();
      // The bar is held on the screen as it is at its widest and tallest (tools out, Send there, a line of status), whatever it is now, so opening it, or a status line coming, never
      // has to slide it and take Mark from under the pointer.
      const { tools, send } = bar.b;
      const was = { tools: tools.hidden, send: send.hidden, status: bar.status.textContent };
      tools.hidden = send.hidden = false;
      if (!was.status) bar.status.textContent = " ";
      const r = wrap.getBoundingClientRect();
      tools.hidden = was.tools;
      send.hidden = was.send;
      bar.status.textContent = was.status;
      const w = doc.documentElement.clientWidth || win.innerWidth;
      const h = win.innerHeight;
      let dx = 0;
      let dy = 0;
      if (r.width && r.height) {
        dx = r.left < 0 ? -r.left : r.right > w ? w - r.right : 0;
        dy = r.top < 0 ? r.top : r.bottom > h ? r.bottom - h : 0;
        if (dx || dy) {
          ui.x += dx;
          ui.y += dy;
          move();
        }
      }
      // The view menu opens below the bar, not above, when the bar open is too near the top for it.
      root.setAttribute("data-flip", String(r.top - dy < 200));
    }
    function set(patch) {
      // A word from the last Send is not kept past turning Mark on or off.
      if ("on" in patch && patch.on !== ui.on) say("");
      Object.assign(ui, patch);
      if (!ui.on) menuOpen = false;
      saveUi();
      refresh();
    }
    const say = (text) => { if (bar) bar.status.textContent = text; };
    // The marks a Send carries from a marked element: its strokes and the notes with words, of the round the page is in. The count on the bar and the text of a Send are both this.
    const unsentOf = (t) => {
      const s = storeOf(t.name);
      return s.marks.filter((m) => m.e === t.index && m.r === s.round && (m.k === "s" || m.t.trim()));
    };
    const unsent = () => targets.reduce((n, t) => n + unsentOf(t).length, 0);
    function sync() {
      if (!bar) return;
      const on = ui.on && !ui.hide;
      for (const [k, v] of [["on", on], ["hide", ui.hide], ["notes", ui.notes], ["stylus", ui.stylus], ["menu", ui.on && menuOpen]]) root.setAttribute("data-" + k, String(v));
      root.setAttribute("data-tool", ui.tool);
      const { b } = bar;
      const pressed = (x, v) => x.setAttribute("aria-pressed", String(v));
      pressed(b.mark, ui.on);
      // Drawing is off while the marks are hidden, so neither tool looks in use; choosing one shows the marks again.
      pressed(b.pen, ui.tool === "pen" && !ui.hide);
      pressed(b.note, ui.tool === "note" && !ui.hide);
      // Mark off with the marks hidden: the lone button wears the struck eye, since nothing else on the page says so.
      const veiled = ui.hide && !ui.on;
      root.setAttribute("data-veiled", String(veiled));
      b.mark.setAttribute("title", veiled ? "Marks are hidden: turn Mark on to show them" : "Turn marking on or off");
      if (veiled) b.mark.setAttribute("aria-label", "Mark, marks are hidden");
      else b.mark.removeAttribute("aria-label");
      b.ink.forEach((x, i) => pressed(x, INK[i] === ui.colour));
      for (const [x, v] of [[b.hide, ui.hide], [b.notes, ui.notes], [b.last, ui.last]]) {
        pressed(x, v);
        x.state.textContent = v ? "on" : "off";
      }
      b.tools.hidden = !ui.on;
      b.menu.hidden = !(ui.on && menuOpen);
      b.eye.setAttribute("aria-expanded", String(ui.on && menuOpen));
      const all = everyStore();
      b.undo.disabled = !lastAction();
      b.clear.disabled = !all.some((s) => s.marks.length);
      b.last.hidden = !all.some((s) => s.last.length);
      const waiting = unsent();
      b.count.textContent = waiting ? String(waiting) : "";
      b.count.hidden = !waiting;
      b.send.setAttribute("aria-label", waiting ? `Send, ${waiting} unsent mark${waiting === 1 ? "" : "s"}` : "Send");
      b.send.hidden = !ui.on && !waiting;
      placeBar();
    }

    // Send: a short text through Scratch's own route, only when the user presses it. The strokes themselves are not sent; the session reads them from the page.
    function summary() {
      const lines = [];
      for (const t of targets) {
        const s = storeOf(t.name);
        const mine = unsentOf(t);
        const strokes = mine.filter((m) => m.k === "s").length;
        const notes = mine.filter((m) => m.k === "n");
        if (!strokes && !notes.length) continue;
        lines.push(`${t.label}: ${strokes} stroke${strokes === 1 ? "" : "s"}, ${notes.length} note${notes.length === 1 ? "" : "s"}`);
        for (const m of notes) lines.push(`  ${numberOf(s.marks, m)}. ${m.t.trim().slice(0, 500)}`);
      }
      return lines.join("\n");
    }
    async function send() {
      const body = summary();
      if (!body) return say("Nothing new is marked since the last Send.");
      // Hidden marks show again, so the session's pictures have them.
      if (ui.hide) set({ hide: false });
      bar.b.send.disabled = true;
      say("Sending…");
      try {
        const reply = await win.fetch("/__varnick/send", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ text: `I marked up "${doc.title || win.location.pathname}" in Scratch.\n${body}\nThe marks are ready to read.` }),
        }).then((r) => r.json());
        say(reply.text);
        // What was sent is a round; it leaves the page when the page next loads.
        if (reply.sent) for (const s of everyStore()) { s.round++; save(s); }
      } catch {
        say("This page couldn't reach Scratch. Nothing was sent.");
      } finally {
        if (bar) bar.b.send.disabled = false;
        sync();
      }
    }

    // Esc finishes the note being written, or else closes the view menu, or else turns Mark off. No other key does anything here.
    function onKey(e) {
      if (e.key !== "Escape") return;
      if (typing) typing.words.blur();
      else if (menuOpen) {
        menuOpen = false;
        sync();
        if (bar) bar.b.eye.focus();
      } else if (ui.on) set({ on: false });
    }
    // A press anywhere but on the view menu or its button closes the menu.
    function onPress(e) {
      if (!menuOpen || !bar) return;
      const t = e.target;
      const { eye, menu } = bar.b;
      if (t && (eye.contains(t) || menu.contains(t))) return;
      menuOpen = false;
      sync();
    }

    // What the reading script gets over CDP: the marks and where they are, with a version, so a script and a layer of different ages still understand each other.
    function snapshot() {
      const spread = (m) => {
        const xs = m.p.map((q) => q[0]);
        const ys = m.p.map((q) => q[1]);
        return { x: Math.min(...xs), y: Math.min(...ys), w: Math.max(...xs) - Math.min(...xs), h: Math.max(...ys) - Math.min(...ys) };
      };
      // A mark's place on the page, in document pixels: a stroke's box, or a note's pin with its box.
      const regionOf = (o, m) => {
        const b = boxOf(o.t.el);
        if (m.k === "s") {
          const r = spread(m);
          return { x: b.x + r.x * b.w, y: b.y + r.y * b.h, w: r.w * b.w, h: r.h * b.h };
        }
        const px = b.x + m.x * b.w;
        const py = b.y + m.y * b.h;
        let [x0, y0, x1, y1] = [px - PIN, py - PIN, px + PIN, py + PIN];
        const e = o.notes.get("n" + m.id);
        if (e && ui.notes) {
          const r = e.box.getBoundingClientRect();
          const bx = r.left + (win.scrollX || 0);
          const by = r.top + (win.scrollY || 0);
          [x0, y0, x1, y1] = [Math.min(x0, bx), Math.min(y0, by), Math.max(x1, bx + r.width), Math.max(y1, by + r.height)];
        }
        return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
      };
      const describe = (s, o, m, number) => {
        const out = { id: m.id, element: o.t.key, kind: m.k === "s" ? "stroke" : "note", colour: m.c, round: m.r, sent: m.r < s.round, under: m.u || [] };
        if (m.k === "s") Object.assign(out, { points: m.p.length, box: spread(m) });
        else Object.assign(out, { n: number, text: m.t, at: { x: m.x, y: m.y } });
        return out;
      };
      const marks = [];
      const earlier = [];
      for (const o of overlays.values()) {
        const s = storeOf(o.t.name);
        for (const m of s.marks) if (m.e === o.t.index && (m.k === "s" || m.t.trim())) marks.push({ ...describe(s, o, m, numberOf(s.marks, m)), region: regionOf(o, m) });
        for (const m of s.last) if (m.e === o.t.index) earlier.push(describe(s, o, m, numberOf(s.last, m)));
      }
      return {
        version: 1,
        round: Math.max(1, ...everyStore().map((s) => s.round)),
        page: { title: doc.title || "", path: win.location.pathname },
        viewport: { w: win.innerWidth, h: win.innerHeight },
        scroll: { x: win.scrollX || 0, y: win.scrollY || 0 },
        drawing: !!live || !!drag || !!moving,
        typing: !!typing,
        elements: targets.map((t) => ({ key: t.key, name: t.name, index: t.index, label: t.label, present: t.el.isConnected !== false, box: boxOf(t.el) })),
        marks,
        last: earlier,
      };
    }

    // `refresh` draws everything again from the model; `light` only follows the elements, which is all that scrolling and a re-render need.
    function ensure() {
      for (const t of targets) {
        const o = overlays.get(t.key);
        if (o) o.t = t;
        else overlays.set(t.key, makeOverlay(t));
      }
    }
    function refresh() {
      if (!active) return;
      ensure();
      for (const o of overlays.values()) if (targets.some((t) => t.key === o.t.key)) render(o);
      place();
      sync();
    }
    function light() {
      queued = false;
      if (!active) return;
      ensure();
      place();
    }
    function schedule() {
      if (queued || !active) return;
      queued = true;
      raf(light);
    }
    function start() {
      active = true;
      try { Object.assign(ui, JSON.parse(tabStore.get(uiKey()) || "{}")); } catch { /* the bar starts as new */ }
      build();
      doc.addEventListener("keydown", onKey, true);
      doc.addEventListener("pointerdown", onPress, true);
      doc.addEventListener("scroll", schedule, true);
      win.addEventListener("resize", schedule);
      win.addEventListener("resize", onResize);
      timer = win.setInterval(schedule, 600);
      win.__varnickMarkup = snapshot;
    }
    function stop() {
      active = false;
      doc.removeEventListener("keydown", onKey, true);
      doc.removeEventListener("pointerdown", onPress, true);
      doc.removeEventListener("scroll", schedule, true);
      win.removeEventListener("resize", schedule);
      win.removeEventListener("resize", onResize);
      win.clearInterval(timer);
      if (root) root.remove();
      if (sheet) sheet.remove();
      root = sheet = bar = null;
      overlays.clear();
      live = drag = moving = typing = null;
      menuOpen = false;
      delete win.__varnickMarkup;
    }

    // Called with every change of the page: finds the marked elements, and starts or stops the layer as the hook comes and goes.
    function changed() {
      if (frozen) return;
      const found = scan();
      if (!found.length) { if (active) stop(); return; }
      targets = found;
      if (active) schedule();
      else { start(); refresh(); }
    }
    return { changed };
  })();

  const ready = () => {
    const changed = () => { restoreChecklists(); readySecretFields(); deckCounter(); markup.changed(); };
    changed();
    new MutationObserver(changed).observe(doc.body, { childList: true, subtree: true, attributes: true, attributeFilter: ["data-kit-markup"] });
  };
  if (doc.readyState === "loading") doc.addEventListener("DOMContentLoaded", ready); else ready();
})();
