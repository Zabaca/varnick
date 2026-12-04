// make check-kit: keeping a piece and the gallery (apps/scratch/catalog.ts, gallery.ts, skill/keep.ts, skill/show-gallery.ts and the reading of a layer's catalog and examples in
// kit.ts). Over made-up folders in a temporary directory, with a temporary HOME's place: never the real ~/.varnick. Offline; no Vite. The server over HTTP is
// scripts/scratch-kit.test.ts.
import { afterAll, describe, expect, test } from "bun:test";
import { existsSync, mkdirSync, readFileSync, readdirSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { catalogEntries, oneLine, withCatalogLine } from "../apps/scratch/catalog.ts";
import { galleryModel, tokensOf, type GalleryLayer, type VarnickPiece } from "../apps/scratch/gallery.ts";
import { galleryLayer, gallerySource, layerFolderToWrite, layersFor, readLayer, varnickPieces, varnickTokens } from "../apps/scratch/kit.ts";
import { keep } from "../apps/scratch/skill/keep.ts";
import { hideGallery, showGallery } from "../apps/scratch/skill/show-gallery.ts";
import { layersIn, put, removeTempFolders, tempFolder } from "./kit-test-helpers";

afterAll(removeTempFolders);

describe("a layer's catalog", () => {
  test("lines are `- **Name**: text`, grouped by `##` headings, with the lines above every heading as Pieces", () => {
    const text = "# Mine\n\n- **Timeline**: dated steps\n* **Pill** - a status pill\n\n## Shells\n\n- **Banner**: Acme's strip\nnot a line\n\n### Odd kind\n- **Thing**: x\n";
    expect(catalogEntries(text)).toEqual([
      { name: "Timeline", line: "dated steps", kind: "Pieces", explicitKind: false },
      { name: "Pill", line: "a status pill", kind: "Pieces", explicitKind: false },
      { name: "Banner", line: "Acme's strip", kind: "Shells", explicitKind: true },
      { name: "Thing", line: "x", kind: "Odd kind", explicitKind: true },
    ]);
  });

  test("a kind with a line break in it is one line, as a piece's line is, so it can't write a catalog line of its own", () => {
    const text = withCatalogLine("", { name: "Timeline", line: "dated steps", kind: "Odd\n- **Evil**: injected" });
    expect(text).toBe("## Odd - **Evil**: injected\n\n- **Timeline**: dated steps\n");
    expect(catalogEntries(text).map((e) => e.name)).toEqual(["Timeline"]);
    expect(oneLine("  a\n  b\t c ")).toBe("a b c");
  });

  test("a new line goes at the end of its kind, a new kind gets a heading, an old line is replaced where it stands", () => {
    let text = withCatalogLine("", { name: "Timeline", line: "dated steps" });
    expect(text).toBe("- **Timeline**: dated steps\n");
    text = withCatalogLine(text, { name: "Banner", line: "a strip", kind: "Shells" });
    expect(text).toBe("- **Timeline**: dated steps\n\n## Shells\n\n- **Banner**: a strip\n");
    // The default kind goes above the headings, after the lines already there.
    text = withCatalogLine(text, { name: "Pill", line: "a pill" });
    expect(text).toBe("- **Timeline**: dated steps\n- **Pill**: a pill\n\n## Shells\n\n- **Banner**: a strip\n");
    text = withCatalogLine(text, { name: "Hero", line: "a big one", kind: "Shells" });
    expect(text.split("\n").filter(Boolean)).toEqual(["- **Timeline**: dated steps", "- **Pill**: a pill", "## Shells", "- **Banner**: a strip", "- **Hero**: a big one"]);
    // Replaced where it stands, the neighbours untouched.
    const replaced = withCatalogLine(text, { name: "Pill", line: "a rounder pill" });
    expect(replaced.split("\n").filter(Boolean)).toEqual(["- **Timeline**: dated steps", "- **Pill**: a rounder pill", "## Shells", "- **Banner**: a strip", "- **Hero**: a big one"]);
    // A different kind moves it.
    const moved = withCatalogLine(text, { name: "Pill", line: "a pill", kind: "Shells" });
    expect(catalogEntries(moved).find((e) => e.name === "Pill")?.kind).toBe("Shells");
    expect(catalogEntries(moved).filter((e) => e.name === "Pill")).toHaveLength(1);
    // A catalog with a `## Pieces` heading gets the default kind there.
    const headed = withCatalogLine("## Pieces\n\n- **A**: a\n\n## Shells\n\n- **B**: b\n", { name: "C", line: "c" });
    expect(headed).toBe("## Pieces\n\n- **A**: a\n- **C**: c\n\n## Shells\n\n- **B**: b\n");
  });

  test("a line is one short line of text", () => {
    const text = withCatalogLine("", { name: "Long", line: `first\nsecond   ${"x".repeat(300)}` });
    expect(text.trimEnd().split("\n")).toHaveLength(1);
    expect(catalogEntries(text)[0].line.length).toBeLessThanOrEqual(200);
    expect(catalogEntries(text)[0].line.startsWith("first second")).toBe(true);
  });
});

const varnick: VarnickPiece[] = [
  { name: "Card", names: ["Card", "CardHeader", "CardTitle"], kind: "Pieces", line: "a bordered panel" },
  { name: "Badge", names: ["Badge"], kind: "Pieces", line: "a pill" },
  { name: "Deck", names: ["Deck", "Slide"], kind: "Shells", line: "slides" },
];
const piece = (file: string, names: string[], defaultName?: string) => ({ file, names, defaultName });
const layer = (name: GalleryLayer["name"], rest: Partial<GalleryLayer>): GalleryLayer => ({ name, pieces: [], broken: [], examples: [], ...rest });

describe("the gallery's model", () => {
  test("Varnick's pieces are there with no layer; kinds come in the order the gallery draws them", () => {
    const model = galleryModel({ version: "v1", varnickTokens: [], varnick, layers: [] });
    expect(model.kinds).toEqual(["Shells", "Pieces"]);
    expect(model.entries.map((e) => `${e.layer}/${e.name}`)).toEqual(["varnick/Deck", "varnick/Badge", "varnick/Card"]);
    expect(model.layers).toEqual({ user: false, project: false });
    expect(model.entries.every((e) => e.example && !e.takenBy.length && !e.replaces.length)).toBe(true);
  });

  test("a layer's piece has its catalog line, kind and example; its heading gives the kind, else the Varnick piece it replaces does", () => {
    const model = galleryModel({
      version: "v1",
      varnickTokens: [],
      varnick,
      layers: [
        layer("user", {
          pieces: [piece("Timeline.jsx", ["Timeline"]), piece("Badge.jsx", ["Badge"]), piece("Hero.jsx", ["Hero"])],
          catalog: "- **Timeline**: dated steps\n- **Badge**: a square badge\n\n## Shells\n\n- **Hero**: a big opener\n",
          examples: [{ name: "Timeline" }, { name: "Hero", problem: "imports left-pad, which isn't installed for pages" }],
        }),
      ],
    });
    const at = (id: string) => model.entries.find((e) => e.id === id)!;
    expect(at("user/Timeline")).toMatchObject({ kind: "Pieces", line: "dated steps", example: true, takenBy: [], replaces: [] });
    expect(at("user/Hero")).toMatchObject({ kind: "Shells", line: "a big opener", example: false, exampleProblem: "imports left-pad, which isn't installed for pages" });
    // Not grouped by its catalog, so it sits with the piece it replaces.
    expect(at("user/Badge")).toMatchObject({ kind: "Pieces", replaces: [{ name: "Badge", layer: "varnick" }], example: false });
    // And its place in the order: by name, the nearer layer first.
    const ids = model.entries.map((e) => e.id);
    expect(ids.indexOf("user/Badge")).toBeLessThan(ids.indexOf("varnick/Badge"));
    expect(model.layers).toEqual({ user: true, project: false });
  });

  test("a replaced piece says who wins; a partly replaced family says which parts; the winner says what it replaces", () => {
    const model = galleryModel({
      version: "v1",
      varnickTokens: [],
      varnick,
      layers: [
        layer("user", { pieces: [piece("Card.jsx", ["Card", "CardHeader"])], catalog: "- **Card**: dashed" }),
        layer("project", { pieces: [piece("Card.jsx", ["Card"])], catalog: "- **Card**: accent edge" }),
      ],
    });
    const at = (id: string) => model.entries.find((e) => e.id === id)!;
    expect(at("project/Card")).toMatchObject({ takenBy: [], replaces: [{ name: "Card", layer: "varnick" }, { name: "Card", layer: "user" }] });
    expect(at("user/Card").takenBy).toEqual([{ name: "Card", layer: "project", file: "Card.jsx" }]);
    expect(at("user/Card").replaces).toEqual([{ name: "CardHeader", layer: "varnick" }]);
    // Varnick's Card: its own name is taken by the project, CardHeader by the user, CardTitle is still Varnick's.
    expect(at("varnick/Card").takenBy).toEqual([{ name: "Card", layer: "project", file: "Card.jsx" }, { name: "CardHeader", layer: "user", file: "Card.jsx" }]);
  });

  test("a file named for a name wins over another that exports it, and the other says so", () => {
    const model = galleryModel({ version: "v1", varnickTokens: [], varnick: [], layers: [layer("user", { pieces: [piece("Extras.jsx", ["Pill", "Extra"]), piece("Pill.jsx", ["Pill"])] })] });
    expect(model.entries.find((e) => e.id === "user/Extras")?.takenBy).toEqual([{ name: "Pill", layer: "user", file: "Pill.jsx" }]);
    expect(model.entries.find((e) => e.id === "user/Pill")?.takenBy).toEqual([]);
  });

  test("a catalog line with no piece is shown as such, and a layer's broken pieces are listed", () => {
    const model = galleryModel({
      version: "v1",
      varnickTokens: [],
      varnick,
      layers: [layer("project", { pieces: [piece("Banner.jsx", ["Banner"])], catalog: "- **Banner**: a strip\n- **Gone**: left over\n- **Ghost**: also left over\n", broken: [{ file: "Bad.jsx", problem: "has an error: Parse error" }] })],
    });
    expect(model.entries.find((e) => e.id === "project/Gone")).toMatchObject({ noPiece: true, example: false, line: "left over" });
    expect(model.entries.filter((e) => e.noPiece).map((e) => e.name)).toEqual(["Ghost", "Gone"]);
    expect(model.broken).toEqual([{ layer: "project", file: "Bad.jsx", problem: "has an error: Parse error" }]);
  });

  test("a default export is the piece named for its file", () => {
    const model = galleryModel({ version: "v1", varnickTokens: [], varnick: [], layers: [layer("user", { pieces: [piece("Thing.jsx", [], "Thing")] })] });
    expect(model.entries[0]).toMatchObject({ name: "Thing", names: ["Thing"] });
  });
});

describe("the tokens the gallery shows", () => {
  test("a stylesheet's custom properties: name and value, comments left out, the last of a name wins, a long value is cut", () => {
    const css = `/* --fake: 1; */ :root { --accent: light-dark(#6d28d9, #b794f6); --radius:2px;
      --font: "A B", serif; --accent: orange; }
    [data-theme="dark"] { --muted: #999; }
    .not-a-token { color: red; background: url(data:image/png;base64,AAA); --x: ${"y".repeat(400)}; }`;
    const tokens = tokensOf(css);
    expect(tokens.map((t) => t.name)).toEqual(["--accent", "--radius", "--font", "--muted", "--x"]);
    expect(tokens.find((t) => t.name === "--accent")?.value).toBe("orange");
    expect(tokens.find((t) => t.name === "--font")?.value).toBe('"A B", serif');
    expect(tokens.find((t) => t.name === "--x")!.value.length).toBeLessThanOrEqual(200);
    expect(tokensOf("")).toEqual([]);
  });

  test("a layer's tokens say which of Varnick's they replace, and Varnick's are listed first", () => {
    const model = galleryModel({
      version: "v1",
      varnick,
      varnickTokens: [{ name: "--accent", value: "light-dark(#197a3e, #5fd08a)" }, { name: "--radius", value: "12px" }],
      layers: [layer("user", { tokens: [{ name: "--accent", value: "purple" }, { name: "--brand", value: "#123456" }] }), layer("project", {})],
    });
    expect(model.tokens.map((group) => group.layer)).toEqual(["varnick", "user"]);
    expect(model.tokens[0].tokens).toEqual([{ name: "--accent", value: "light-dark(#197a3e, #5fd08a)" }, { name: "--radius", value: "12px" }]);
    expect(model.tokens[1].tokens).toEqual([
      { name: "--accent", value: "purple", replaces: "light-dark(#197a3e, #5fd08a)" },
      { name: "--brand", value: "#123456" },
    ]);
  });

  test("no tokens file gives no group; Varnick's come from the version's stylesheet root", () => {
    expect(galleryModel({ version: "v1", varnickTokens: [], varnick, layers: [layer("user", {})] }).tokens).toEqual([]);
    const kit = join(tempFolder(), "kit");
    put(join(kit, "v1"), { "kit.css": ":root {\n  --bg: #fff; /* x */\n  --s1: var(--accent);\n}\n.k-a { --local: 1; }\n" });
    expect(varnickTokens(kit, "v1")).toEqual([{ name: "--bg", value: "#fff" }, { name: "--s1", value: "var(--accent)" }]);
    expect(varnickTokens(kit, "v9")).toEqual([]);
    // The block's end is its own closing brace, wherever it sits: on the last declaration's line, or after an indented one.
    put(join(kit, "v2"), { "kit.css": "/* :root { --no: 1; } */\n:root { --a: 1px; --b: light-dark(#111111, #eeeeee) }\n.k-a { --local: 2; }\n" });
    expect(varnickTokens(kit, "v2")).toEqual([{ name: "--a", value: "1px" }, { name: "--b", value: "light-dark(#111111, #eeeeee)" }]);
    put(join(kit, "v3"), { "kit.css": ":root {\n  --a: 1px;\n  }\n.k-a { --local: 2; }\n" });
    expect(varnickTokens(kit, "v3")).toEqual([{ name: "--a", value: "1px" }]);
  });

  test("a layer's tokens.css is read as a file of the layer: a link out of the folder gives none", () => {
    const root = tempFolder();
    const { user, project } = layersIn(root);
    put(user.dir, { "tokens.css": ":root { --accent: teal; }\n", "A.jsx": "export const A = 1;\n" });
    expect(galleryLayer(readLayer(user)!).tokens).toEqual([{ name: "--accent", value: "teal" }]);
    writeFileSync(join(root, "outside.css"), ":root { --secret: 1; }");
    put(project.dir, { "A.jsx": "export const A = 1;\n" });
    symlinkSync(join(root, "outside.css"), join(project.dir, "tokens.css"));
    expect(galleryLayer(readLayer(project)!).tokens).toEqual([]);
  });
});

describe("what the gallery reads of a layer's folder", () => {
  test("the catalog's text and the examples that can be drawn; a link, a lower-case name and a large catalog give nothing", () => {
    const root = tempFolder();
    const { user } = layersIn(root);
    put(user.dir, {
      "Timeline.jsx": "export function Timeline() { return null; }\n",
      "Timeline.example.jsx": 'import { Timeline } from "./Timeline.jsx";\nexport default function Example() { return <Timeline />; }\n',
      "Odd.jsx": "export function Odd() { return null; }\n",
      "Odd.example.jsx": 'import x from "left-pad";\nexport default () => x;\n',
      "Nested.jsx": "export function Nested() { return null; }\n",
      "Nested.example.jsx": 'import "./missing.js";\nexport default () => null;\n',
      "catalog.md": "- **Timeline**: dated steps\n",
    });
    writeFileSync(join(root, "outside.md"), "- **Secret**: do not show\n");
    symlinkSync(join(root, "outside.md"), join(user.dir, "Linked.example.jsx"));
    const contents = readLayer(user)!;
    const read = galleryLayer(contents, { installed: () => false });
    expect(read.catalog).toContain("Timeline");
    expect(read.examples.map((e) => e.name)).toEqual(["Nested", "Odd", "Timeline"]);
    expect(read.examples.find((e) => e.name === "Timeline")?.problem).toBeUndefined();
    expect(read.examples.find((e) => e.name === "Odd")?.problem).toContain("left-pad");
    expect(read.examples.find((e) => e.name === "Nested")?.problem).toContain("./missing.js");

    // A catalog that is a link out of the folder, or an enormous one, is not read.
    const other = layersIn(tempFolder()).user;
    put(other.dir, { "A.jsx": "export const A = 1;\n" });
    symlinkSync(join(root, "outside.md"), join(other.dir, "catalog.md"));
    expect(galleryLayer(readLayer(other)!).catalog).toBeUndefined();
    const big = layersIn(tempFolder()).user;
    put(big.dir, { "catalog.md": "- **A**: " + "x".repeat(300 * 1024) });
    expect(galleryLayer(readLayer(big)!).catalog).toBeUndefined();
  });

  test("Varnick's pieces come from gallery.json, and a missing or broken file gives none", () => {
    const kit = join(tempFolder(), "kit");
    put(join(kit, "v1"), { "gallery.json": JSON.stringify([{ name: "A", names: ["A"], kind: "Pieces", line: "an a" }, { name: 3 }, "x"]) });
    expect(varnickPieces(kit, "v1")).toEqual([{ name: "A", names: ["A"], kind: "Pieces", line: "an a" }]);
    put(join(kit, "v2"), { "gallery.json": "{" });
    expect(varnickPieces(kit, "v2")).toEqual([]);
    expect(varnickPieces(kit, "v3")).toEqual([]);
  });

  test("the module that draws it imports the example of each entry the model says can be drawn, and holds none of the folders' paths", () => {
    const model = galleryModel({ version: "v1", varnickTokens: [], varnick, layers: [layer("user", { pieces: [piece("Timeline.jsx", ["Timeline"])], examples: [{ name: "Timeline" }] })] });
    const source = gallerySource({ galleryDir: "/app/gallery", model, examples: ["user/Timeline"] });
    // The merged kit is imported on its own, after what the gallery needs to draw itself, so one piece that throws can't stop the gallery.
    expect(source).toContain('import "varnick-kit/v1/varnick";');
    expect(source).toMatch(/await import\("varnick-kit\/v1"\)\.catch\(/);
    expect(source).not.toMatch(/^import "varnick-kit\/v1";/m);
    expect(source.indexOf("gallery.jsx")).toBeLessThan(source.indexOf('await import("varnick-kit/v1")'));
    expect(source.indexOf('await import("varnick-kit/v1")')).toBeLessThan(source.indexOf("mount("));
    expect(source).toContain('"/app/gallery/gallery.jsx"');
    expect(source).toContain('"user/Timeline": () => import("varnick-kit-example/user/Timeline.jsx")');
    expect(source).toContain('varnick: () => import("varnick-kit/v1/examples.jsx")');
    expect(source.indexOf('import "varnick-kit/v1/varnick"')).toBeLessThan(source.indexOf("gallery.css"));
  });
});

describe("where a layer is written", () => {
  test("the folder is made when it isn't there; a link out of the project is no place to write", () => {
    const root = tempFolder();
    mkdirSync(join(root, "project"), { recursive: true });
    mkdirSync(join(root, "home"), { recursive: true });
    const { project, user } = layersIn(root);
    expect(layerFolderToWrite(project)).toEqual({ dir: join(root, "project/.varnick/kit") });
    expect(existsSync(join(root, "project/.varnick/kit"))).toBe(true);
    expect(layerFolderToWrite(user)).toEqual({ dir: join(root, "home/.varnick/kit") });

    // A clone that brings `.varnick` as a link out of the project: nothing is made, and nothing is written where it leads.
    const clone = tempFolder();
    const elsewhere = tempFolder();
    mkdirSync(join(clone, "project"), { recursive: true });
    symlinkSync(elsewhere, join(clone, "project/.varnick"));
    const linked = layersFor({ project: join(clone, "project"), home: join(clone, "nohome") }).find((l) => l.name === "project")!;
    expect(layerFolderToWrite(linked)).toHaveProperty("problem");
    expect(existsSync(join(elsewhere, "kit"))).toBe(false);

    // And one that brings `.varnick/kit` itself as a link out.
    const clone2 = tempFolder();
    mkdirSync(join(clone2, "project/.varnick"), { recursive: true });
    symlinkSync(elsewhere, join(clone2, "project/.varnick/kit"));
    const linked2 = layersFor({ project: join(clone2, "project"), home: join(clone2, "nohome") }).find((l) => l.name === "project")!;
    expect(layerFolderToWrite(linked2)).toHaveProperty("problem");
    expect(readdirSync(elsewhere)).toEqual([]);
  });
});

/** A project and a home in a temporary folder, with the page's folder holding a piece, an example and a stylesheet Claude wrote there. */
function keeping(extra: Record<string, string> = {}) {
  const root = tempFolder();
  const project = join(root, "project");
  const home = join(root, "home");
  const area = join(project, ".varnick/scratch/pane1");
  put(area, {
    "Timeline.jsx": 'import "./Timeline.css";\nexport function Timeline({ items }) { return <ol className="k-timeline">{items.map((i) => <li key={i}>{i}</li>)}</ol>; }\n',
    "Timeline.css": ".k-timeline { color: var(--accent); }\n",
    "example.jsx": 'import { Timeline } from "./Timeline.jsx";\nexport default function Example() { return <Timeline items={["a", "b"]} />; }\n',
    ...extra,
  });
  mkdirSync(home, { recursive: true });
  const kitDir = join(root, "varnick-kit");
  put(join(kitDir, "v1"), { "gallery.json": JSON.stringify([{ name: "Card", names: ["Card", "CardHeader"], kind: "Pieces", line: "a panel" }]), "kit.css": "", "kit.js": "", "index.jsx": "" });
  const base = { name: "Timeline", piece: join(area, "Timeline.jsx"), example: join(area, "example.jsx"), css: join(area, "Timeline.css"), line: "dated steps down a rule", project, home, kitDir };
  return { root, project, home, area, kitDir, base, userKit: join(home, ".varnick/kit"), projectKit: join(project, ".varnick/kit") };
}

describe("keeping a piece", () => {
  test("into the user's kit: the piece, its stylesheet, its example and its catalog line, in a folder made for it", () => {
    const { base, userKit, home } = keeping();
    const result = keep({ ...base, layer: "user" });
    expect(readdirSync(userKit).sort()).toEqual(["Timeline.css", "Timeline.example.jsx", "Timeline.jsx", "catalog.md"]);
    expect(readFileSync(join(userKit, "catalog.md"), "utf8")).toBe("- **Timeline**: dated steps down a rule\n");
    expect(readFileSync(join(userKit, "Timeline.jsx"), "utf8")).toContain("export function Timeline");
    expect(result.files).toEqual(["Timeline.jsx", "Timeline.example.jsx", "Timeline.css", "catalog.md"]);
    expect(result.summary.join("\n")).toContain("the user's kit");
    expect(result.summary.join("\n")).not.toContain("git add");
    // The server's own reading sees a piece, an example that can be drawn and the line.
    const layer = layersFor({ home }).find((l) => l.name === "user")!;
    const read = galleryLayer(readLayer(layer)!, { installed: () => false });
    expect(read.examples).toEqual([{ name: "Timeline", problem: undefined }]);
    expect(catalogEntries(read.catalog!)).toHaveLength(1);
  });

  test("into the project's kit it says to commit it, and the user's kit is not touched", () => {
    const { base, projectKit, userKit } = keeping();
    const result = keep({ ...base, layer: "project", kind: "Shells" });
    expect(existsSync(join(projectKit, "Timeline.jsx"))).toBe(true);
    expect(existsSync(userKit)).toBe(false);
    expect(readFileSync(join(projectKit, "catalog.md"), "utf8")).toBe("## Shells\n\n- **Timeline**: dated steps down a rule\n");
    expect(result.summary.join("\n")).toContain("git add .varnick/kit");
  });

  test("the project is found from the piece's path when it isn't told", () => {
    const { base, projectKit } = keeping();
    keep({ ...base, layer: "project", project: undefined });
    expect(existsSync(join(projectKit, "Timeline.jsx"))).toBe(true);
  });

  test("a name the layer has is replaced only when told; otherwise it says to use another", () => {
    const { base, userKit } = keeping();
    keep({ ...base, layer: "user" });
    expect(() => keep({ ...base, layer: "user", line: "changed" })).toThrow(/already has a Timeline.*another name/s);
    expect(readFileSync(join(userKit, "catalog.md"), "utf8")).toContain("dated steps");
    const result = keep({ ...base, layer: "user", line: "a better line", replace: true });
    expect(readFileSync(join(userKit, "catalog.md"), "utf8")).toBe("- **Timeline**: a better line\n");
    expect(result.replaces).toEqual([]);
  });

  test("a name only the catalog has, or one another file of the layer exports, is the layer's too", () => {
    const { base, userKit, area } = keeping({
      "Orphan.jsx": "export function Orphan() { return null; }\n",
      "Chip.jsx": "export function Chip() { return null; }\n",
    });
    put(userKit, { "Extras.jsx": "export function Chip() {}\n", "catalog.md": "- **Orphan**: a line without a piece\n" });
    expect(() => keep({ ...base, layer: "user", name: "Orphan", piece: join(area, "Orphan.jsx") })).toThrow(/already has a Orphan/);
    expect(() => keep({ ...base, layer: "user", name: "Chip", piece: join(area, "Chip.jsx") })).toThrow(/already has a Chip/);
  });

  test("a name in another case is no other name", () => {
    const { base, userKit } = keeping();
    put(userKit, { "timeline.jsx": "export function timeline() {}\n" });
    expect(() => keep({ ...base, layer: "user" })).toThrow(/timeline\.jsx.*another case/);
    expect(readdirSync(userKit)).toEqual(["timeline.jsx"]);
  });

  test("a name Varnick has is taken only with --shadow, and the summary says what it replaces and where", () => {
    const { base, userKit, project } = keeping({
      "Card.jsx": 'export function Card() { return <div className="x" />; }\n',
      "card-example.jsx": 'import { Card } from "./Card.jsx";\nexport default () => <Card />;\n',
    });
    const card = { ...base, name: "Card", piece: join(project, ".varnick/scratch/pane1/Card.jsx"), example: join(project, ".varnick/scratch/pane1/card-example.jsx"), css: undefined, line: "a dashed card" };
    expect(() => keep({ ...card, layer: "user" })).toThrow(/Varnick's kit already has.*every project's pages.*--shadow/s);
    // Refused before anything was made: no folder is left behind.
    expect(existsSync(userKit)).toBe(false);
    const result = keep({ ...card, layer: "user", shadow: true });
    expect(result.replaces).toEqual(["Varnick's kit"]);
    expect(result.summary.join("\n")).toContain("replaces Varnick's kit's Card in every project's pages");
    // The part of a family counts too.
    expect(() => keep({ ...card, layer: "user", name: "CardHeader", piece: card.piece })).toThrow(/must export CardHeader/);
  });

  test("keeping to the project a name the user's kit has is shadowing it", () => {
    const { base, userKit } = keeping();
    keep({ ...base, layer: "user" });
    expect(readdirSync(userKit)).toContain("Timeline.jsx");
    expect(() => keep({ ...base, layer: "project" })).toThrow(/the user's kit already has.*this project/s);
    const result = keep({ ...base, layer: "project", shadow: true });
    expect(result.replaces).toEqual(["the user's kit"]);
  });

  test("a nearer layer's piece of the name wins, and the summary says so instead of promising every project's pages", () => {
    const { base, projectKit, userKit } = keeping();
    put(projectKit, { "Timeline.jsx": "export function Timeline() { return null; }\n" });
    const result = keep({ ...base, layer: "user" });
    expect(result.overruledBy).toEqual(["this project's kit"]);
    expect(result.replaces).toEqual([]);
    expect(result.summary.join("\n")).toMatch(/this project's kit has a Timeline of its own, which is nearer/);
    expect(existsSync(join(userKit, "Timeline.jsx"))).toBe(true);
    // Keeping to the project itself, or where nothing nearer holds the name, says nothing of the sort.
    expect(keep({ ...base, layer: "project", replace: true, shadow: true }).overruledBy).toEqual([]);
    const other = keeping();
    expect(keep({ ...other.base, layer: "user" }).overruledBy).toEqual([]);
  });

  test("a replace with no stylesheet takes the old one away, and puts it back when the new piece fails", () => {
    const { base, userKit, area } = keeping({ "Plain.jsx": "export function Timeline() { return null; }\n", "Needs.jsx": 'import "./Timeline.css";\nexport function Timeline() { return null; }\n' });
    keep({ ...base, layer: "user" });
    expect(existsSync(join(userKit, "Timeline.css"))).toBe(true);
    // The new piece imports the stylesheet that is going away: refused, and the old one stays.
    expect(() => keep({ ...base, layer: "user", piece: join(area, "Needs.jsx"), css: undefined, replace: true })).toThrow(/Timeline\.css was taken away because --css was not given/);
    expect(readFileSync(join(userKit, "Timeline.css"), "utf8")).toContain("--accent");
    expect(readFileSync(join(userKit, "Timeline.jsx"), "utf8")).toContain("k-timeline");
    const result = keep({ ...base, layer: "user", piece: join(area, "Plain.jsx"), css: undefined, replace: true });
    expect(existsSync(join(userKit, "Timeline.css"))).toBe(false);
    expect(result.files).toEqual(["Timeline.jsx", "Timeline.example.jsx", "catalog.md"]);
    expect(result.summary.join("\n")).toContain("old Timeline.css was taken away");
  });

  test("a stylesheet of the name with no piece is the layer's, so keeping over it needs --replace too", () => {
    const { base, userKit } = keeping();
    put(userKit, { "Timeline.css": ".k-old {}\n" });
    expect(() => keep({ ...base, layer: "user" })).toThrow(/already has a Timeline/);
    expect(readFileSync(join(userKit, "Timeline.css"), "utf8")).toBe(".k-old {}\n");
  });

  test("a first keep that fails leaves no folder behind, and a folder that was already there stays", () => {
    const { base, userKit, area } = keeping({ "Bad.jsx": "export function Bad( { return <b>; }\n", "NoCss.jsx": 'import "./missing.css";\nexport function NoCss() { return null; }\n' });
    expect(() => keep({ ...base, layer: "user", name: "NoCss", piece: join(area, "NoCss.jsx"), css: undefined })).toThrow(/missing\.css/);
    expect(existsSync(userKit)).toBe(false);
    expect(() => keep({ ...base, layer: "user", name: "Bad", piece: join(area, "Bad.jsx"), css: undefined })).toThrow(/error/);
    expect(existsSync(userKit)).toBe(false);
    mkdirSync(userKit, { recursive: true });
    expect(() => keep({ ...base, layer: "user", name: "NoCss", piece: join(area, "NoCss.jsx"), css: undefined })).toThrow(/missing\.css/);
    expect(readdirSync(userKit)).toEqual([]);
  });

  test("a piece that can't load, or an example that can't, leaves the folder as it was", () => {
    const { base, userKit, area } = keeping({
      "Bad.jsx": "export function Bad( { return <b>; }\n",
      "NeedsPackage.jsx": 'import left from "left-pad";\nexport function NeedsPackage() { return left; }\n',
      "NoCss.jsx": 'import "./missing.css";\nexport function NoCss() { return null; }\n',
      "bad-example.jsx": 'import x from "left-pad";\nexport default function Example() { return x; }\n',
    });
    put(userKit, { "Keep.jsx": "export function Keep() {}\n", "catalog.md": "- **Keep**: stays\n" });
    const files = () => readdirSync(userKit).sort();
    const first = files();
    const catalog = readFileSync(join(userKit, "catalog.md"), "utf8");
    for (const [name, message] of [["Bad", /error/], ["NeedsPackage", /left-pad/], ["NoCss", /missing\.css/]] as const) {
      expect(() => keep({ ...base, layer: "user", name, piece: join(area, `${name}.jsx`), css: undefined })).toThrow(message);
      expect(files()).toEqual(first);
      expect(readFileSync(join(userKit, "catalog.md"), "utf8")).toBe(catalog);
    }
    expect(() => keep({ ...base, layer: "user", example: join(area, "bad-example.jsx") })).toThrow(/Timeline\.example\.jsx.*left-pad/);
    expect(files()).toEqual(first);
  });

  test("a replaced piece that turns out broken is put back as it was", () => {
    const { base, userKit, area } = keeping({ "Worse.jsx": "export function Timeline( {\n" });
    keep({ ...base, layer: "user" });
    const before = readFileSync(join(userKit, "Timeline.jsx"), "utf8");
    expect(() => keep({ ...base, layer: "user", replace: true, piece: join(area, "Worse.jsx"), line: "changed" })).toThrow();
    expect(readFileSync(join(userKit, "Timeline.jsx"), "utf8")).toBe(before);
    expect(readFileSync(join(userKit, "catalog.md"), "utf8")).toContain("dated steps");
  });

  test("what it refuses to take or to write", () => {
    const { base, userKit, area, root } = keeping({ "Lower.jsx": "export function Other() {}\n", "NoDefault.jsx": "export function Example() {}\n" });
    expect(() => keep({ ...base, layer: "user", name: "timeline" })).toThrow(/not a name/);
    expect(() => keep({ ...base, layer: "user", name: "../Evil" })).toThrow(/not a name/);
    expect(() => keep({ ...base, layer: "user", line: "  " })).toThrow(/line/);
    expect(() => keep({ ...base, layer: "user", piece: join(area, "Lower.jsx") })).toThrow(/must export Timeline/);
    expect(() => keep({ ...base, layer: "user", example: join(area, "NoDefault.jsx") })).toThrow(/by default/);
    expect(() => keep({ ...base, layer: "user", piece: join(area, "nothing.jsx") })).toThrow(/not there/);
    expect(() => keep({ ...base, layer: "project", project: undefined, piece: join(root, "elsewhere.jsx") })).toThrow();
    // Nothing was wrong enough to make the folder for.
    expect(existsSync(userKit)).toBe(false);
    put(userKit, {});

    // A file of the layer that is a link is not written through, a catalog included.
    const outside = join(root, "outside.md");
    writeFileSync(outside, "- **Secret**: untouched\n");
    symlinkSync(outside, join(userKit, "catalog.md"));
    expect(() => keep({ ...base, layer: "user" })).toThrow(/catalog\.md.*link/);
    expect(readFileSync(outside, "utf8")).toBe("- **Secret**: untouched\n");
    expect(readdirSync(userKit)).toEqual(["catalog.md"]);
  });

  test("the user's folder as a link to the home folder is not written", () => {
    const { base, home } = keeping();
    mkdirSync(join(home, ".varnick"), { recursive: true });
    symlinkSync(home, join(home, ".varnick", "kit"));
    expect(() => keep({ ...base, layer: "user" })).toThrow(/not one Scratch reads/);
    expect(readdirSync(home)).toEqual([".varnick"]);
  });
});

describe("showing the gallery in an area", () => {
  const area = () => {
    const root = tempFolder();
    const dir = join(root, "project/.varnick/scratch/pane1");
    mkdirSync(dir, { recursive: true });
    return dir;
  };

  test("an area with no page gets the gallery as its page, and going back leaves it with none", () => {
    const dir = area();
    expect(showGallery(dir)).toEqual({ kept: undefined });
    const page = readFileSync(join(dir, "index.html"), "utf8");
    expect(page).toContain('import "varnick-kit/gallery"');
    expect(page).toContain('<div id="root">');
    expect(hideGallery(dir)).toEqual({ shown: true });
    expect(existsSync(join(dir, "index.html"))).toBe(false);
  });

  test("a page that was there is kept beside it, shown again by going back, and a second show changes nothing", () => {
    const dir = area();
    writeFileSync(join(dir, "index.html"), "<p>my page</p>");
    expect(showGallery(dir)).toEqual({ kept: "page.html" });
    expect(readFileSync(join(dir, "page.html"), "utf8")).toBe("<p>my page</p>");
    expect(showGallery(dir)).toEqual({ kept: "page.html" });
    expect(readFileSync(join(dir, "page.html"), "utf8")).toBe("<p>my page</p>");
    expect(hideGallery(dir)).toEqual({ restored: "page.html", shown: true });
    expect(readFileSync(join(dir, "index.html"), "utf8")).toBe("<p>my page</p>");
    expect(existsSync(join(dir, "page.html"))).toBe(false);
    expect(hideGallery(dir)).toEqual({ shown: false });
  });

  test("a page.html already there is not overwritten", () => {
    const dir = area();
    writeFileSync(join(dir, "page.html"), "<p>other</p>");
    writeFileSync(join(dir, "index.html"), "<p>mine</p>");
    expect(showGallery(dir)).toEqual({ kept: "page-2.html" });
    expect(readFileSync(join(dir, "page.html"), "utf8")).toBe("<p>other</p>");
  });

  test("only a Scratch area", () => {
    const dir = tempFolder();
    expect(() => showGallery(dir)).toThrow(/not a Scratch area/);
    expect(existsSync(join(dir, "index.html"))).toBe(false);
  });
});
