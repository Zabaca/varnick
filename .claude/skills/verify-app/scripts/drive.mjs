// Drives varnick.com as served by launch.sh, in headless Chromium at 390 px and 1280 px wide, and writes the evidence:
// a screenshot per width (full page and hero), evidence.json with each step's result, the HTTP status and console errors.
// Exits 1 if a step fails or the page logs an error. The steps follow features/*.md; change them together.
import { createRequire } from "node:module";
import { mkdirSync, writeFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";
import { homedir } from "node:os";

const tools = process.env.VARNICK_TOOLS || join(homedir(), ".cache/varnick-tools");
const { chromium } = createRequire(join(tools, "package.json"))("playwright");
const root = execSync("git rev-parse --show-toplevel", { cwd: import.meta.dirname }).toString().trim();
const evidence = process.env.EVIDENCE || join(root, ".scratch/verify-app");
const url = `http://127.0.0.1:${process.env.PORT || 8787}/`;
mkdirSync(evidence, { recursive: true });

const report = { url, startedAt: new Date().toISOString(), widths: {} };
let failed = false;
// setup.sh unpacks Chromium's missing system libraries here when it has no root.
const libs = join(tools, "syslibs/usr/lib/x86_64-linux-gnu");
const browser = await chromium.launch({
  env: { ...process.env, LD_LIBRARY_PATH: [libs, process.env.LD_LIBRARY_PATH].filter(Boolean).join(":") },
});

for (const width of [390, 1280]) {
  const page = await browser.newPage({ viewport: { width, height: 900 } });
  const console_ = [];
  page.on("console", (m) => m.type() === "error" && console_.push(m.text()));
  page.on("pageerror", (e) => console_.push(String(e)));
  const steps = [];
  const step = async (name, fn) => {
    try { steps.push({ name, ok: true, detail: (await fn()) ?? null }); }
    catch (e) { steps.push({ name, ok: false, detail: String(e.message || e).split("\n")[0] }); failed = true; }
  };
  const must = (cond, msg) => { if (!cond) throw new Error(msg); };

  const res = await page.goto(url, { waitUntil: "load" });
  const status = res?.status();

  await step("hero: #h-hero heading", async () => {
    const h = page.locator("h1#h-hero");
    must(await h.isVisible(), "h1#h-hero not visible");
    return (await h.innerText()).trim();
  });
  await step("download: #download buttons point at the .dmg", async () => {
    const links = page.locator("#download a.btn");
    must((await links.count()) > 0, "no a.btn in #download");
    const href = await links.first().getAttribute("href");
    must(/releases\/latest\/download\/Varnick\.dmg$/.test(href), `first download href is ${href}`);
    return href;
  });
  await step("hero: #hero-anim animates", async () => {
    const fig = page.locator("#hero-anim");
    must(await fig.isVisible(), "#hero-anim not visible");
    await page.locator(".hero").screenshot({ path: join(evidence, `hero-${width}.png`) });
    const a = await fig.innerHTML();
    await page.waitForTimeout(2500);
    must((await fig.innerHTML()) !== a, "#hero-anim did not change in 2.5 s");
    return "changed";
  });
  await step("features: each section.feature has an h2", async () => {
    const ids = await page.$$eval("#features section.feature", (s) => s.map((x) => (x.querySelector("h2") ? x.id : `!${x.id}`)));
    must(ids.length > 0 && ids.every((i) => !i.startsWith("!")), `sections: ${ids.join(", ")}`);
    return ids;
  });
  await step("privacy: #privacy and its h2", async () => {
    must(await page.locator("#privacy h2#h-privacy").isVisible(), "#h-privacy not visible");
    return await page.locator("#privacy a").first().getAttribute("href");
  });
  await step("faq: a <details> opens on click", async () => {
    const d = page.locator("#faq details").first();
    must((await page.locator("#faq details").count()) > 0, "no details in #faq");
    await d.locator("summary").click();
    must(await d.evaluate((e) => e.open), "first details did not open");
    return await page.locator("#faq details").count();
  });
  await step("theme: Light, Dark and Auto set html[data-theme] and aria-pressed", async () => {
    const seen = {};
    for (const t of ["dark", "light", "auto"]) {
      const b = page.locator(`[data-theme-set="${t}"]`);
      await b.click();
      const attr = await page.evaluate(() => document.documentElement.getAttribute("data-theme"));
      must(attr === (t === "auto" ? null : t), `${t}: html[data-theme] is ${attr}`);
      must((await b.getAttribute("aria-pressed")) === "true", `${t}: aria-pressed not true`);
      seen[t] = await page.evaluate(() => localStorage.getItem("varnick-theme"));
    }
    return seen;
  });

  await page.screenshot({ path: join(evidence, `page-${width}.png`), fullPage: true });
  if (status !== 200) failed = true;
  if (console_.length) failed = true;
  report.widths[width] = { status, steps, consoleErrors: console_, screenshots: [`page-${width}.png`, `hero-${width}.png`] };
  await page.close();
}
await browser.close();

report.ok = !failed;
writeFileSync(join(evidence, "evidence.json"), JSON.stringify(report, null, 2));
for (const [w, r] of Object.entries(report.widths)) {
  console.log(`${w}px  HTTP ${r.status}  console errors: ${r.consoleErrors.length}`);
  for (const s of r.steps) console.log(`  ${s.ok ? "ok  " : "FAIL"} ${s.name}${s.ok ? "" : ": " + s.detail}`);
}
console.log(`evidence: ${evidence}/evidence.json`);
process.exit(failed ? 1 : 0);
