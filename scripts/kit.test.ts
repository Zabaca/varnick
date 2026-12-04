// make check-kit: Varnick's kit is add-only by version (scripts/check-kit.ts). The seam is the check over a kit folder, read from disk: a made-up kit in a temporary folder
// for what must fail, and the committed kit for what must pass. Offline; no Vite and no browser.
import { afterAll, describe, expect, test } from "bun:test";
import { cpSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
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
const catalog = "- **Card**: a panel.\n- **Badge**: a pill.\n- **Chart**: a chart.\n";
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
    writeFileSync(catalog, "- **Card**: a panel.\n");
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
    writeFileSync(catalog, "- **Card**: A   panel, with more.\n- **Badge**: a pill.\n- **Chart**: a chart.\n");
    expect(checkKit({ kitDir: kit, catalog })).toEqual([]);
    writeFileSync(catalog, "- **Card**: a bordered box.\n- **Badge**: a pill.\n- **Chart**: a chart.\n");
    const problems = checkKit({ kitDir: kit, catalog }).join("\n");
    expect(problems).toContain('gallery.json\'s line for Card ("a panel") is not in kit.md\'s line for it');
    expect(problems).not.toContain("line for Badge");
    // Named, but not as a catalog line does (in bold): nothing for the gallery's line to agree with.
    writeFileSync(catalog, "- **Card**: a panel.\n- Badge: a pill.\n- **Chart**: a chart.\n");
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
