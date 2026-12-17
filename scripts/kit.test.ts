// make check-kit: Varnick's kit is add-only by version (scripts/check-kit.ts). The seam is the check over a kit folder, read from disk: a made-up kit in a temporary folder
// for what must fail, and the committed kit for what must pass. Offline; no Vite and no browser.
import { afterAll, describe, expect, test } from "bun:test";
import { cpSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { stripComments } from "../apps/scratch/gallery.ts";
import { kitFile } from "../apps/scratch/kit.ts";
import { checkKit, recordKit, surfaceOf } from "./check-kit";

const repo = join(import.meta.dirname, "..");
const shippedKit = join(repo, "apps/scratch/kit");
const shippedCatalog = join(repo, "apps/scratch/skill/kit.md");

const folders: string[] = [];
afterAll(() => folders.forEach((f) => rmSync(f, { recursive: true, force: true })));

const css = `:root {
  color-scheme: light dark;
  --bg: light-dark(#ffffff, #000000);
  --panel: light-dark(#ffffff, #111111);
  --text: light-dark(#111111, #eeeeee);
  --muted: light-dark(#555555, #aaaaaa);
  --accent: light-dark(#106030, #66dd88);
  --accent-fg: light-dark(#ffffff, #001100);
  --warn: light-dark(#7a4a00, #e0a64a);
  --danger: light-dark(#a02018, #ff8a80);
  --s1: light-dark(#106030, #66dd88);
  --s2: light-dark(#1d62c9, #61adfa);
  --s3: light-dark(#8a4a00, #f2b84d);
  --s4: light-dark(#7a4bd1, #b38ff2);
  --s5: light-dark(#b0306c, #e68cbf);
}
.k-card { background: var(--panel); }
.k-card-title { color: var(--text); }
.k-badge-success { color: var(--accent); }
`;
const jsx = `export const Card = part("div", "k-card");
export function Badge({ variant = "default", className, ...p }) { return null; }
export function Chart({ data, height = 220, color = seriesColor(0), title }) { return null; }
`;
// Every class of the stylesheet is in the catalog too: what a plain page writes by hand.
const plain = "Plain: `k-card`, `k-card-title`, `k-badge-success`.\n";
const catalog = "- **Card**: a panel.\n- **Badge**: a pill.\n- **Chart**: a chart.\n" + plain;
const gallery = [
  { name: "Card", names: ["Card"], kind: "Pieces", line: "a panel" },
  { name: "Badge", names: ["Badge"], kind: "Pieces", line: "a pill" },
  { name: "Chart", names: ["Chart"], kind: "Charts", line: "a chart" },
];
const examples = "export const CardExample = () => null;\nexport function BadgeExample() { return null; }\nexport const ChartExample = () => null;\n";

/** A kit folder with one version, recorded, and a catalog beside it. */
function madeUpKit(): { kit: string; catalog: string } {
  const root = mkdtempSync(join(tmpdir(), "scratch-kit-"));
  folders.push(root);
  const kit = join(root, "kit");
  mkdirSync(join(kit, "v1"), { recursive: true });
  writeFileSync(join(kit, "v1/kit.js"), "// behaviour\n");
  writeFileSync(join(kit, "v1/kit.css"), css);
  writeFileSync(join(kit, "v1/index.jsx"), jsx);
  writeFileSync(join(kit, "v1/gallery.json"), JSON.stringify(gallery));
  writeFileSync(join(kit, "v1/examples.jsx"), examples);
  writeFileSync(join(root, "kit.md"), catalog);
  recordKit(kit);
  return { kit, catalog: join(root, "kit.md") };
}

const edit = (file: string, from: string, to: string) => {
  const text = readFileSync(file, "utf8");
  expect(text).toContain(from);
  writeFileSync(file, text.replace(from, to));
};

describe("the shipped kit", () => {
  test("holds what it recorded, has every piece in its catalog and keeps its colours readable", () => {
    expect(checkKit({ kitDir: shippedKit, catalog: shippedCatalog })).toEqual([]);
  });
});

// The shells' width (ADR 0053 amendment): v2's Page and Dashboard fill the pane, v1's keep the columns pages written against it were made with.
describe("the shells' width", () => {
  const read = (version: string) => stripComments(readFileSync(join(shippedKit, version, "kit.css"), "utf8"));
  const ruleOf = (sheet: string, selector: string) => sheet.split("}").map((block) => block.split("{")).find(([head]) => head?.trim() === selector)?.[1] ?? "";

  test("v1 is unchanged: a page that names it keeps its 44rem reading column and its 76rem dashboard", () => {
    const v1 = read("v1");
    expect(ruleOf(v1, ".k-page")).toMatch(/max-width:\s*44rem;\s*margin:\s*0 auto/);
    expect(ruleOf(v1, ".k-dashboard")).toMatch(/max-width:\s*76rem;\s*margin:\s*0 auto/);
  });

  test("v2's Page and Dashboard fill the pane: no width cap, no centring", () => {
    const v2 = read("v2");
    for (const shell of [".k-page", ".k-dashboard"]) {
      expect([shell, ruleOf(v2, shell)]).toEqual([shell, expect.not.stringMatching(/max-width|margin:\s*0 auto/)]);
    }
  });

  test("v2 keeps a way to ask for the column, and holds paragraphs to a readable line without narrowing a table, card or grid", () => {
    const v2 = read("v2");
    expect(ruleOf(v2, ".k-page-column")).toMatch(/max-width:\s*44rem;\s*margin:\s*0 auto/);
    expect(ruleOf(v2, ".k-dashboard-contained")).toMatch(/max-width:\s*76rem;\s*margin:\s*0 auto/);
    expect(ruleOf(v2, ".k-page p")).toMatch(/max-width:\s*72ch/);
    for (const selector of [".k-table", ".k-table-wrap", ".k-card", ".k-grid"]) expect([selector, ruleOf(v2, selector)]).toEqual([selector, expect.not.stringMatching(/max-width:\s*\d+(ch|rem)/)]);
  });

  test("v2's React shells add the column class only when asked", () => {
    const jsx = readFileSync(join(shippedKit, "v2/index.jsx"), "utf8");
    expect(jsx).toMatch(/export const Page = \(\{ column,[^)]*\) => <main className=\{cx\("k-page", column && "k-page-column", className\)\}/);
    expect(jsx).toMatch(/export const Dashboard = \(\{ contained,[^)]*\) => <main className=\{cx\("k-dashboard", contained && "k-dashboard-contained", className\)\}/);
  });
});

// What a hand test of the looks found wrong, held in the stylesheet (checked in a browser by hand: Playwright is no dependency of this repo, so this reads the rules).
describe("the shipped stylesheet's looks", () => {
  const sheet = stripComments(readFileSync(join(shippedKit, "v1/kit.css"), "utf8"));
  const rule = (selector: string) => sheet.split("}").map((block) => block.split("{")).find(([head]) => head?.trim() === selector)?.[1] ?? "";
  const token = (name: string) => new RegExp(`${name}:\\s*([^;]+);`).exec(sheet)?.[1].trim() ?? "";
  const px = (name: string) => parseFloat(token(name));

  test("headings step down: the title is larger than a section, which is larger than a subsection and body text", () => {
    expect(px("--text-heading")).toBeGreaterThan(px("--text-h2"));
    expect(px("--text-h2")).toBeGreaterThan(px("--text-h3"));
    expect(px("--text-h3")).toBeGreaterThan(px("--text-body"));
    // Every heading of a reading shell takes its size from the scale, at no specificity, so a piece's own class still wins.
    for (const level of ["h1", "h2", "h3"]) expect(sheet).toMatch(new RegExp(`:where\\(\\.k-page, \\.k-dashboard\\) ${level} \\{[^}]*font-size: var\\(--text-`));
  });

  test("a plain table with no wrapper spans its card, and on a phone scrolls itself instead of widening the page", () => {
    expect(rule(".k-table")).toMatch(/display:\s*table;\s*width:\s*100%/);
    expect(rule(".k-table-wrap")).toMatch(/overflow-x:\s*auto/);
    // Only under the phone breakpoint does it become a block that scrolls, and the wrapper's own table is put back.
    const phone = /@media \(max-width: 559px\) \{\s*\.k-table \{([^}]*)\}\s*\.k-table-wrap > \.k-table \{([^}]*)\}/.exec(sheet);
    expect(phone?.[1]).toMatch(/display:\s*block[^}]*overflow-x:\s*auto/);
    expect(phone?.[2]).toMatch(/display:\s*table/);
  });

  test("a dashboard spaces its children", () => {
    expect(rule(".k-dashboard")).toMatch(/display:\s*grid/);
    expect(rule(".k-dashboard")).toMatch(/gap:\s*\d+px/);
  });

  test("the first chart series is the accent, so a layer that changes the accent changes it", () => {
    expect(token("--s1")).toBe("var(--accent)");
  });

  test("an inline piece keeps its own width in a column that would stretch it", () => {
    for (const selector of [".k-badge", ".k-btn", ".k-tabs-list"]) expect([selector, rule(selector)]).toEqual([selector, expect.stringMatching(/width:\s*fit-content/)]);
  });
});

describe("what a piece's props are", () => {
  test("every prop of a signature whose defaults call functions or hold brackets", () => {
    const { kit } = madeUpKit();
    expect(surfaceOf(join(kit, "v1")).exports.Chart).toEqual(["color", "data", "height", "title"]);
  });

  test("the shipped charts record the props that follow such a default", () => {
    const record = JSON.parse(readFileSync(join(shippedKit, "exports.json"), "utf8")).v1.exports;
    expect(record.BarChart).toContain("title");
    expect(record.Sparkline).toContain("label");
  });

  test("a prop that follows such a default can't be dropped unseen", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/index.jsx"), "color = seriesColor(0), title }", "color = seriesColor(0) }");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("title");
  });
});

describe("a kit that only grows", () => {
  test("passes as recorded", () => {
    const { kit, catalog } = madeUpKit();
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
  });

  test("an addition passes once it is recorded and not before", () => {
    const { kit, catalog } = madeUpKit();
    writeFileSync(join(kit, "v1/kit.css"), css + ".k-card-extra { color: var(--muted); }\n");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("k-card-extra");
    recordKit(kit);
    // Recorded, but a plain page still has to be told of it.
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("the class k-card-extra is not in the catalog");
    writeFileSync(catalog, readFileSync(catalog, "utf8") + "`k-card-extra`\n");
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
  });
});

describe("a change that takes something a page may use away", () => {
  test("a class", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/kit.css"), ".k-card-title {", ".k-card-heading {");
    const problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain("k-card-title");
    expect(problems).toContain("v1");
  });

  test("a token", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/kit.css"), "  --muted: light-dark(#555555, #aaaaaa);\n", "");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("--muted");
  });

  test("a piece, which is a rename as far as a page can tell", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/index.jsx"), "export const Card =", "export const Panel =");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("Card");
  });

  test("a prop of a piece", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/index.jsx"), 'variant = "default", ', "");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("variant");
  });

  test("a whole version", () => {
    const { kit, catalog } = madeUpKit();
    rmSync(join(kit, "v1"), { recursive: true });
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("v1");
  });
});

// The markup layer binds `v1` by three names only: the hook kit.js reads, the one class the layer's container carries (and anything else its stylesheet writes with the k- prefix), and
// the stylesheet kit.js loads by path. Its look, its other attributes and the page function the reading script calls are free to change.
describe("the markup layer's part of the contract", () => {
  const layerKit = () => {
    const made = madeUpKit();
    writeFileSync(join(made.kit, "v1/kit.js"), "// behaviour\nconst hook = 'data-kit-markup'; const sheet = '/__varnick/kit/v1/markup.css';\n");
    writeFileSync(join(made.kit, "v1/markup.css"), ".k-mk { position: absolute; }\n.k-mk [data-mk='bar'] { color: red; }\n");
    writeFileSync(made.catalog, readFileSync(made.catalog, "utf8") + "`k-mk`\n");
    recordKit(made.kit);
    return made;
  };

  test("the shipped record holds exactly the hook, the class and the file, and none of the layer's other names", () => {
    const { v1 } = JSON.parse(readFileSync(join(shippedKit, "exports.json"), "utf8"));
    expect(v1.hooks).toContain("data-kit-markup");
    expect(v1.classes.filter((c: string) => c.startsWith("k-mk"))).toEqual(["k-mk"]);
    expect(v1.files).toEqual(["markup.css"]);
    expect(v1.tokens.filter((t: string) => t.includes("mk"))).toEqual([]);
    expect(Object.keys(v1.exports).filter((n) => /mark/i.test(n))).toEqual([]);
  });

  test("a kit that loads its layer's stylesheet records the file and the stylesheet's classes", () => {
    const { kit, catalog } = layerKit();
    const surface = surfaceOf(join(kit, "v1"));
    expect(surface.files).toEqual(["markup.css"]);
    expect(surface.classes).toContain("k-mk");
    expect(surface.hooks).toContain("data-kit-markup");
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
  });

  test("the hook, the class and the stylesheet can't be dropped or renamed", () => {
    const hook = layerKit();
    edit(join(hook.kit, "v1/kit.js"), "data-kit-markup", "data-kit-marks");
    expect(checkKit({ kitDir: hook.kit, catalog: hook.catalog }).join("\n")).toContain("the hook data-kit-markup is gone or renamed");
    const klass = layerKit();
    writeFileSync(join(klass.kit, "v1/markup.css"), ".k-marks { position: absolute; }\n");
    expect(checkKit({ kitDir: klass.kit, catalog: klass.catalog }).join("\n")).toContain("the class k-mk is gone or renamed");
    const file = layerKit();
    rmSync(join(file.kit, "v1/markup.css"));
    const problems = checkKit({ kitDir: file.kit, catalog: file.catalog }).join("\n");
    expect(problems).toContain("kit.js loads markup.css, which the version does not have");
    const renamed = layerKit();
    edit(join(renamed.kit, "v1/kit.js"), "markup.css", "marks.css");
    expect(checkKit({ kitDir: renamed.kit, catalog: renamed.catalog }).join("\n")).toContain("the file markup.css is gone or renamed");
    expect(() => recordKit(renamed.kit)).toThrow(/markup\.css/);
  });

  test("a path that only a comment names binds nothing, and a `//` inside a string or a pattern is no comment", () => {
    const { kit } = layerKit();
    writeFileSync(
      join(kit, "v1/kit.js"),
      [
        "// see /__varnick/kit/v1/other.css",
        "/* and /__varnick/kit/v1/third.css */",
        "const ns = 'http://www.w3.org/2000/svg'; const sheet = '/__varnick/kit/v1/markup.css'; // /__varnick/kit/v1/fourth.css",
        "const q = /['\"]\\/\\//.test(x); const late = '/__varnick/kit/v1/late.css';",
      ].join("\n"),
    );
    expect(surfaceOf(join(kit, "v1")).files).toEqual(["late.css", "markup.css"]);
  });

  test("a pattern after `=>` or `return` that holds `\\/` then `/` is no comment, and the path after it still binds", () => {
    const { kit } = layerKit();
    writeFileSync(
      join(kit, "v1/kit.js"),
      ["const slashes = (s) => /\\/\\//.test(s); load('/__varnick/kit/v1/markup.css');", "function more(s) { return /\\/\\//.test(s); } load('/__varnick/kit/v1/more.css'); // /__varnick/kit/v1/gone.css"].join("\n"),
    );
    expect(surfaceOf(join(kit, "v1")).files).toEqual(["markup.css", "more.css"]);
  });

  test("a class the layer's stylesheet adds must be recorded and told to a plain page, like any other", () => {
    const { kit, catalog } = layerKit();
    writeFileSync(join(kit, "v1/markup.css"), ".k-mk { position: absolute; }\n.k-mk-extra { color: red; }\n");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("k-mk-extra");
    recordKit(kit);
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("the class k-mk-extra is not in the catalog");
  });

  test("the layer's own attributes and the page function are no part of it: changing them breaks nothing", () => {
    const { kit, catalog } = layerKit();
    writeFileSync(join(kit, "v1/kit.js"), "const hook = 'data-kit-markup'; const sheet = '/__varnick/kit/v1/markup.css'; el.setAttribute('data-mk', 'other'); window.__varnickMarkup2 = 1;\n");
    writeFileSync(join(kit, "v1/markup.css"), ".k-mk [data-mk='other'] { color: blue; }\n");
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
  });
});

describe("recording", () => {
  test("refuses while anything is gone, and leaves the record as it was", () => {
    const { kit } = madeUpKit();
    const before = readFileSync(join(kit, "exports.json"), "utf8");
    edit(join(kit, "v1/kit.css"), ".k-card-title {", ".k-card-heading {");
    expect(() => recordKit(kit)).toThrow(/k-card-title/);
    expect(readFileSync(join(kit, "exports.json"), "utf8")).toBe(before);
  });

  test("refuses a version that is gone", () => {
    const { kit } = madeUpKit();
    rmSync(join(kit, "v1"), { recursive: true });
    expect(() => recordKit(kit)).toThrow(/v1/);
  });
});

describe("a kit that is not ready to ship", () => {
  test("a folder inside a version, which nothing serves or freezes", () => {
    const { kit, catalog } = madeUpKit();
    mkdirSync(join(kit, "v1/more"));
    writeFileSync(join(kit, "v1/more/extra.css"), "");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("more");
  });

  test("a version nobody recorded", () => {
    const { kit, catalog } = madeUpKit();
    cpSync(join(kit, "v1"), join(kit, "v2"), { recursive: true });
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("v2");
  });

  test("a piece the catalog doesn't name", () => {
    const { kit, catalog } = madeUpKit();
    writeFileSync(catalog, "- **Card**: a panel.\n" + plain);
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("Badge");
  });

  test("a piece the gallery doesn't list, and an entry for a piece the kit doesn't have", () => {
    const { kit, catalog } = madeUpKit();
    writeFileSync(join(kit, "v1/gallery.json"), JSON.stringify(gallery.slice(0, 2).concat({ name: "Gone", names: ["Gone"], kind: "Pieces", line: "x" })));
    const problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain("the piece Chart is not in gallery.json");
    expect(problems).toContain("lists Gone, which the kit does not export");
  });

  test("a gallery line that is not the catalog's words for the piece, or a piece the catalog doesn't bold", () => {
    const { kit, catalog } = madeUpKit();
    // Wording and spacing aside, kit.md's line for a piece holds the gallery's.
    writeFileSync(catalog, "- **Card**: A   panel, with more.\n- **Badge**: a pill.\n- **Chart**: a chart.\n" + plain);
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
    writeFileSync(catalog, "- **Card**: a bordered box.\n- **Badge**: a pill.\n- **Chart**: a chart.\n" + plain);
    const problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain('gallery.json\'s line for Card ("a panel") is not in kit.md\'s line for it');
    expect(problems).not.toContain("line for Badge");
    // Named, but not as a catalog line does (in bold): nothing for the gallery's line to agree with.
    writeFileSync(catalog, "- **Card**: a panel.\n- Badge: a pill.\n- **Chart**: a chart.\n" + plain);
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("kit.md has no line that names Badge in bold");
  });

  test("a gallery entry with no example, a name listed twice, an entry missing its line, and no gallery.json at all", () => {
    const { kit, catalog } = madeUpKit();
    writeFileSync(join(kit, "v1/examples.jsx"), "export const CardExample = () => null;\n");
    let problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain("no BadgeExample");
    expect(problems).toContain("no ChartExample");
    writeFileSync(join(kit, "v1/examples.jsx"), examples);
    writeFileSync(join(kit, "v1/gallery.json"), JSON.stringify([...gallery, { name: "Again", names: ["Card"], kind: "Pieces", line: "x" }, { name: "Bare", names: ["Bare"], kind: "Pieces" }]));
    problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain("lists Card twice");
    expect(problems).toContain("without a name, names, kind and line");
    rmSync(join(kit, "v1/gallery.json"));
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("gallery.json is missing");
  });

  test("a class the catalog never mentions, as a whole name: k-card in the catalog is not k-card-title", () => {
    const { kit, catalog } = madeUpKit();
    writeFileSync(catalog, "- **Card**: a panel.\n- **Badge**: a pill.\n- **Chart**: a chart.\nPlain: `k-card`, `k-badge-success`.\n");
    const problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain("the class k-card-title is not in the catalog");
    expect(problems).not.toContain("the class k-card is not");
    expect(problems).not.toContain("k-badge-success is not");
  });

  test("a colour that is another token's (series 1 follows the accent) is checked as that colour, and one that is nothing readable is said", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/kit.css"), "--s1: light-dark(#106030, #66dd88);", "--s1: var(--accent);");
    recordKit(kit);
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
    // Its colour is now the accent's, so an accent too faint for a chart is the series' problem too.
    edit(join(kit, "v1/kit.css"), "--accent: light-dark(#106030, #66dd88);", "--accent: light-dark(#106030, #335544);");
    const faint = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(faint).toMatch(/--s1 on --panel is [\d.]+ in the dark theme/);
    edit(join(kit, "v1/kit.css"), "--s1: var(--accent);", "--s1: var(--nowhere);");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("--s1 or --panel is not a light-dark pair");
  });

  test("a colour a reader can't see in one theme", () => {
    const { kit, catalog } = madeUpKit();
    edit(join(kit, "v1/kit.css"), "--muted: light-dark(#555555, #aaaaaa)", "--muted: light-dark(#bbbbbb, #aaaaaa)");
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toMatch(/muted.*light/);
  });

  test("a piece that sets a colour of its own instead of reading a token", () => {
    const { kit, catalog } = madeUpKit();
    writeFileSync(join(kit, "v1/kit.css"), css + ".k-card { border-color: #123456; }\n");
    recordKit(kit);
    expect(checkKit({ kitDir: kit, catalog }).join("\n")).toContain("#123456");
  });
});

describe("which kit files a name can reach", () => {
  test("a file of a version, and nothing outside the version's folder", () => {
    const { kit } = madeUpKit();
    writeFileSync(join(kit, "secret.json"), "{}");
    expect(kitFile(kit, "v1", "kit.css")).toBe(join(realpathSync(kit), "v1/kit.css"));
    expect(kitFile(kit, "v1", "missing.css")).toBeUndefined();
    expect(kitFile(kit, "v1", "../secret.json")).toBeUndefined();
    expect(kitFile(kit, "v1", "/etc/hosts")).toBeUndefined();
    // Files sit directly in a version's folder.
    mkdirSync(join(kit, "v1/more"));
    writeFileSync(join(kit, "v1/more/extra.css"), "");
    expect(kitFile(kit, "v1", "more/extra.css")).toBeUndefined();
    // A "version" that is a path is no version: it would put the kit's parent folder in reach.
    expect(kitFile(kit, "..", "secret.json")).toBeUndefined();
    expect(kitFile(kit, "../kit/v1", "kit.css")).toBeUndefined();
  });
});
