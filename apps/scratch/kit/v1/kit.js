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

  const store = {
    get(k) { try { return localStorage.getItem(k); } catch { return null; } },
    set(k, v) { try { localStorage.setItem(k, v); } catch { /* private mode: ticks last for the page */ } },
  };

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

  const ready = () => {
    const changed = () => { restoreChecklists(); deckCounter(); };
    changed();
    new MutationObserver(changed).observe(doc.body, { childList: true, subtree: true });
  };
  if (doc.readyState === "loading") doc.addEventListener("DOMContentLoaded", ready); else ready();
})();
