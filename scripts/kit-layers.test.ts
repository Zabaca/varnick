// make check-kit: the kit's layers above Varnick's (apps/scratch/kit.ts): the user's folder and the project's, the nearest winning, piece by piece, with tokens that cascade.
// The seam is the functions the server and `freeze.ts` share, over made-up folders in a temporary directory: never the real ~/.varnick. Offline; no Vite. The server over HTTP
// is scripts/scratch-kit.test.ts.
import { afterAll, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { exportsOf, layerFile, layersFor, mergedCss, mergedModule, projectOf, readLayer, readLayers, type Layer } from "../apps/scratch/kit.ts";

const folders: string[] = [];
afterAll(() => folders.forEach((f) => rmSync(f, { recursive: true, force: true })));

function temp(): string {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "kit-layers-")));
  folders.push(dir);
  return dir;
}

/** A made-up Varnick kit with one version, and two empty layers. */
function setup() {
  const root = temp();
  const kitDir = join(root, "kit");
  mkdirSync(join(kitDir, "v1"), { recursive: true });
  writeFileSync(join(kitDir, "v1/kit.css"), ":root { --accent: green; }\n.k-card { color: var(--accent); }\n");
  writeFileSync(join(kitDir, "v1/kit.js"), "// js\n");
  writeFileSync(join(kitDir, "v1/index.jsx"), "export const Card = 1;\nexport const Badge = 2;\n");
  const user: Layer = { name: "user", dir: join(root, "home/.varnick/kit") };
  const project: Layer = { name: "project", dir: join(root, "project/.varnick/kit") };
  return { root, kitDir, user, project };
}

function put(layer: Layer, files: Record<string, string>) {
  mkdirSync(layer.dir, { recursive: true });
  for (const [name, text] of Object.entries(files)) writeFileSync(join(layer.dir, name), text);
}

const base = "/kit/v1/index.jsx";
const as = (path: string) => path;

describe("what a piece file exports", () => {
  test("functions, constants, classes, lists and a default; nothing from a comment", () => {
    const source = `
      /* export const Gone = 1; */
      export function Card() {}
      export async function Later() {}
      export const Badge = () => null;
      export class Panel {}
      export { a, b as Renamed };
      export default function Thing() {}
      // export const AlsoGone = 1;
    `;
    expect(exportsOf(source)).toEqual({ names: ["Badge", "Card", "Later", "Panel", "Renamed", "a"], hasDefault: true });
  });

  test("a default given by a list", () => {
    expect(exportsOf("export { Foo as default };")).toEqual({ names: [], hasDefault: true });
  });
});

describe("a layer's folder", () => {
  test("does not exist yet: no layer, and nothing breaks", () => {
    const { user } = setup();
    expect(readLayer(user)).toBeUndefined();
    expect(readLayers([user])).toEqual([]);
  });

  test("holds pieces, styles with tokens first, and files its styles name; the catalog and the examples are not served", () => {
    const { user } = setup();
    put(user, {
      "Timeline.jsx": "export function Timeline() {}\n",
      "Timeline.example.jsx": "export default function Example() {}\n",
      "Timeline.css": ".timeline {}\n",
      "tokens.css": ":root { --accent: purple; }\n",
      "brand.woff2": "x",
      "catalog.md": "- **Timeline**: dated steps.\n",
      "notes.txt": "x",
      ".hidden": "x",
    });
    const layer = readLayer(user)!;
    expect(layer.pieces.map((p) => [p.file, p.names])).toEqual([["Timeline.jsx", ["Timeline"]]]);
    expect(layer.styles.map((s) => s.file)).toEqual(["tokens.css", "Timeline.css"]);
    expect(layer.files.map((f) => f.file)).toEqual(["Timeline.css", "Timeline.jsx", "brand.woff2", "notes.txt", "tokens.css"]);
  });

  test("a name with a folder in it, or one that leaves the folder, is no file of it", () => {
    const { root, user } = setup();
    put(user, { "a.css": "x" });
    writeFileSync(join(root, "secret.css"), "secret");
    expect(layerFile(user, "a.css")).toBe(join(realpathSync(user.dir), "a.css"));
    expect(layerFile(user, "../../../../secret.css")).toBeUndefined();
    expect(layerFile(user, "..")).toBeUndefined();
    expect(layerFile(user, "sub/a.css")).toBeUndefined();
    expect(layerFile(user, "/etc/hosts")).toBeUndefined();
    expect(layerFile(user, "missing.css")).toBeUndefined();
  });

  test("a file that is a link out of the folder is not a file of it; a link inside is", () => {
    const { root, user } = setup();
    put(user, { "real.css": "inside" });
    writeFileSync(join(root, "outside.css"), "outside");
    symlinkSync(join(root, "outside.css"), join(user.dir, "leak.css"));
    symlinkSync(join(user.dir, "real.css"), join(user.dir, "alias.css"));
    expect(layerFile(user, "leak.css")).toBeUndefined();
    expect(layerFile(user, "alias.css")).toBe(join(realpathSync(user.dir), "real.css"));
    expect(readLayer(user)!.files.map((f) => f.file)).not.toContain("leak.css");
  });

  test("a folder that is itself a link is read where it leads", () => {
    const { root, user } = setup();
    mkdirSync(join(root, "elsewhere"));
    writeFileSync(join(root, "elsewhere/tokens.css"), ":root { --accent: red; }");
    mkdirSync(join(user.dir, ".."), { recursive: true });
    symlinkSync(join(root, "elsewhere"), user.dir);
    expect(readLayer(user)!.styles.map((s) => s.path)).toEqual([join(root, "elsewhere/tokens.css")]);
  });
});

describe("where the layers are", () => {
  test("the user's is under the home folder and the project's in the project, furthest first", () => {
    const root = temp();
    mkdirSync(join(root, "project"));
    const layers = layersFor({ home: join(root, "home"), project: join(root, "project") });
    expect(layers.map((l) => l.name)).toEqual(["user", "project"]);
    expect(layers[0].dir).toBe(join(root, "home/.varnick/kit"));
    expect(layers[1].dir).toBe(join(root, "project/.varnick/kit"));
    expect(layersFor({ home: join(root, "home") }).map((l) => l.name)).toEqual(["user"]);
  });

  test("a folder that doesn't exist yet is named by its nearest real parent, so it compares with what Vite reports", () => {
    const root = temp();
    mkdirSync(join(root, "real"));
    symlinkSync(join(root, "real"), join(root, "link"));
    expect(layersFor({ home: join(root, "link") })[0].dir).toBe(join(root, "real/.varnick/kit"));
  });

  test("a kit folder that is a link, as when the user keeps it in a repository of its own, is named where it leads", () => {
    const root = temp();
    mkdirSync(join(root, "repo"));
    mkdirSync(join(root, "home/.varnick"), { recursive: true });
    symlinkSync(join(root, "repo"), join(root, "home/.varnick/kit"));
    expect(layersFor({ home: join(root, "home") })[0].dir).toBe(join(root, "repo"));
  });

  test("a project is the folder above .varnick/scratch, found from a page's path", () => {
    expect(projectOf("/a/b/.varnick/scratch/pane1/index.html")).toBe("/a/b");
    expect(projectOf("/a/b/.varnick/scratch/pane1/deep/main.tsx")).toBe("/a/b");
    expect(projectOf("/a/b/index.html")).toBeUndefined();
  });
});

describe("the module a React page imports", () => {
  test("with no layer it is Varnick's index and nothing else", () => {
    expect(mergedModule(base, [], as)).toBe(`// Generated by Scratch's kit (kit.ts): Varnick's version merged with the user's and the project's layers, the nearest winning.\nexport * from "${base}";\n`);
  });

  test("a layer adds a piece and replaces one by name", () => {
    const { user } = setup();
    put(user, { "Timeline.jsx": "export function Timeline() {}\n", "Card.jsx": "export function Card() {}\n" });
    const source = mergedModule(base, readLayers([user]), as);
    expect(source).toContain(`export * from "${base}";`);
    expect(source).toContain(`export { Card } from "${join(realpathSync(user.dir), "Card.jsx")}"`);
    expect(source).toContain(`export { Timeline } from "${join(realpathSync(user.dir), "Timeline.jsx")}"`);
  });

  test("the project's piece beats the user's of the same name, and the user's keeps the rest", () => {
    const { user, project } = setup();
    put(user, { "Card.jsx": "export function Card() {}\n", "Timeline.jsx": "export function Timeline() {}\n" });
    put(project, { "Card.jsx": "export function Card() {}\n" });
    const source = mergedModule(base, readLayers([user, project]), as);
    expect(source).toContain(`export { Card } from "${join(realpathSync(project.dir), "Card.jsx")}"`);
    expect(source).not.toContain(join(realpathSync(user.dir), "Card.jsx"));
    expect(source).toContain(`export { Timeline } from "${join(realpathSync(user.dir), "Timeline.jsx")}"`);
  });

  test("one file in a nearer layer wins a part by name without taking the rest of Varnick's piece", () => {
    const { user } = setup();
    put(user, { "CardHeader.jsx": "export function CardHeader() {}\n" });
    const source = mergedModule(base, readLayers([user]), as);
    expect(source).toContain("export { CardHeader }");
    expect(source).not.toContain("export { Card }");
  });

  test("a file named for a piece wins a name another file of the layer also exports", () => {
    const { user } = setup();
    put(user, { "Aaa.jsx": "export const Card = 1;\n", "Card.jsx": "export const Card = 2;\n" });
    const source = mergedModule(base, readLayers([user]), as);
    expect(source).toContain(`export { Card } from "${join(realpathSync(user.dir), "Card.jsx")}"`);
    expect(source).not.toContain(join(realpathSync(user.dir), "Aaa.jsx"));
  });

  test("a default export is the piece named for its file", () => {
    const { user } = setup();
    put(user, { "Timeline.jsx": "export default function Timeline() {}\n" });
    expect(mergedModule(base, readLayers([user]), as)).toContain("export { default as Timeline } from");
  });

  test("a tokens-only layer adds its styles and no piece", () => {
    const { user } = setup();
    put(user, { "tokens.css": ":root { --accent: purple; }\n" });
    const source = mergedModule(base, readLayers([user]), as);
    expect(source).toContain(`import "${join(realpathSync(user.dir), "tokens.css")}";`);
    expect(source).not.toContain("export {");
  });

  test("styles come after Varnick's, the user's before the project's", () => {
    const { user, project } = setup();
    put(user, { "tokens.css": "a" });
    put(project, { "tokens.css": "b" });
    const source = mergedModule(base, readLayers([user, project]), as);
    expect(source.indexOf(base)).toBeLessThan(source.indexOf(join(realpathSync(user.dir), "tokens.css")));
    expect(source.indexOf(join(realpathSync(user.dir), "tokens.css"))).toBeLessThan(source.indexOf(join(realpathSync(project.dir), "tokens.css")));
  });
});

describe("the stylesheet a plain page links", () => {
  test("with no layer it is Varnick's, byte for byte", () => {
    const { kitDir } = setup();
    expect(mergedCss(kitDir, "v1", [])).toBe(":root { --accent: green; }\n.k-card { color: var(--accent); }\n");
  });

  test("a tokens-only layer changes one token after Varnick's, and the piece follows it", () => {
    const { kitDir, user } = setup();
    put(user, { "tokens.css": ":root { --accent: purple; }\n" });
    const css = mergedCss(kitDir, "v1", readLayers([user]))!;
    expect(css.indexOf("--accent: green")).toBeLessThan(css.indexOf("--accent: purple"));
    expect(css).toContain(".k-card { color: var(--accent); }");
  });

  test("the project's styles come last, so they win; each is labelled by its layer and no path", () => {
    const { kitDir, user, project } = setup();
    put(user, { "tokens.css": ":root { --accent: purple; }\n", "Timeline.css": ".timeline { color: red; }\n" });
    put(project, { "tokens.css": ":root { --accent: orange; }\n" });
    const css = mergedCss(kitDir, "v1", readLayers([user, project]))!;
    expect(css.indexOf("purple")).toBeLessThan(css.indexOf(".timeline"));
    expect(css.indexOf(".timeline")).toBeLessThan(css.indexOf("orange"));
    expect(css).toContain("/* project kit: tokens.css */");
    expect(css).not.toContain(user.dir);
  });

  test("a version the kit doesn't have has none", () => {
    const { kitDir } = setup();
    expect(mergedCss(kitDir, "v9", [])).toBeUndefined();
  });
});

describe("the merged module as a JavaScript engine reads it", () => {
  test("the nearest layer's piece is the one a page gets, Varnick's stay for the rest, and a piece can import the kit by name without a loop", async () => {
    const root = temp();
    const varnick = join(root, "varnick.mjs");
    writeFileSync(varnick, "export const Card = () => 'varnick card';\nexport const Badge = () => 'varnick badge';\nexport const Table = () => 'varnick table';\n");
    const user: Layer = { name: "user", dir: join(root, "user") };
    const project: Layer = { name: "project", dir: join(root, "project") };
    const index = join(root, "index.mjs");
    // A piece of a layer that builds on Varnick's imports the merged module back, and calls it inside a function, as a page's render does.
    put(user, { "Card.jsx": `import { Badge } from ${JSON.stringify(index)};\nexport const Card = () => 'user card + ' + Badge();\n`, "Timeline.jsx": "export default () => 'user timeline';\n" });
    put(project, { "Card.jsx": "export const Card = () => 'project card';\n" });
    writeFileSync(index, mergedModule(varnick, readLayers([user, project]), (path) => path));
    const kit = await import(index);
    expect(kit.Card()).toBe("project card");
    expect(kit.Badge()).toBe("varnick badge");
    expect(kit.Table()).toBe("varnick table");
    expect(kit.Timeline()).toBe("user timeline");

    // Without the project's layer the user's card is the one, and it reaches Varnick's badge through the merged module.
    const userOnly = join(root, "user-only.mjs");
    writeFileSync(userOnly, mergedModule(varnick, readLayers([user]), (path) => path));
    writeFileSync(join(user.dir, "Card.jsx"), `import { Badge } from ${JSON.stringify(userOnly)};\nexport const Card = () => 'user card + ' + Badge();\n`);
    const alone = await import(userOnly);
    expect(alone.Card()).toBe("user card + varnick badge");
  });
});
