// make check-kit: the kit's layers above Varnick's (apps/scratch/kit.ts): the user's folder and the project's, the nearest winning, piece by piece, with tokens that cascade.
// The seam is the functions the server and `freeze.ts` share, over made-up folders in a temporary directory: never the real ~/.varnick. Offline; no Vite. The server over HTTP
// is scripts/scratch-kit.test.ts.
import { afterAll, describe, expect, test } from "bun:test";
import { mkdirSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { exportsOf, layerDir, layerFile, layersFor, mergedCss, mergedModule, projectOf, readLayer, readLayers, type Layer } from "../apps/scratch/kit.ts";
import { layersIn, put, removeTempFolders, tempFolder } from "./kit-test-helpers";

afterAll(removeTempFolders);

/** A made-up Varnick kit with one version, and two layers that don't exist yet. */
function setup() {
  const root = tempFolder("kit-layers-");
  const kitDir = join(root, "kit");
  put(join(kitDir, "v1"), {
    "kit.css": ":root { --accent: green; }\n.k-card { color: var(--accent); }\n",
    "kit.js": "// js\n",
    "index.jsx": "export const Card = 1;\nexport const Badge = 2;\n",
  });
  return { root, kitDir, ...layersIn(root) };
}

const base = "/kit/v1/index.jsx";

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

  test("holds pieces and styles with tokens first, and files its styles name; the catalog and the examples are not for a page", () => {
    const { user } = setup();
    put(user.dir, {
      "Timeline.jsx": "export function Timeline() {}\n",
      "Timeline.example.jsx": "export default function Example() {}\n",
      "Timeline.css": ".timeline {}\n",
      "tokens.css": ":root { --accent: purple; }\n",
      "brand.woff2": "x",
      "catalog.md": "- **Timeline**: dated steps.\n",
      ".hidden": "x",
    });
    const layer = readLayer(user)!;
    expect(layer.pieces.map((p) => [p.file, p.names])).toEqual([["Timeline.jsx", ["Timeline"]]]);
    expect(layer.styles.map((s) => s.file)).toEqual(["tokens.css", "Timeline.css"]);
    expect(layer.files.map((f) => f.file)).toEqual(["Timeline.css", "Timeline.jsx", "brand.woff2", "tokens.css"]);
    expect(layerFile(user, "catalog.md")).toBeUndefined();
    expect(layerFile(user, "Timeline.example.jsx")).toBeUndefined();
    expect(layerFile(user, ".hidden")).toBeUndefined();
  });

  test("the catalog and the examples are judged by their real names: other letters or a link to one are the same file", () => {
    const { user } = setup();
    put(user.dir, { "catalog.md": "- x\n", "Timeline.example.jsx": "export default 1;\n" });
    symlinkSync(join(user.dir, "catalog.md"), join(user.dir, "notes.md"));
    symlinkSync(join(user.dir, "Timeline.example.jsx"), join(user.dir, "Plain.jsx"));
    for (const name of ["CATALOG.MD", "Catalog.md", "notes.md", "TIMELINE.EXAMPLE.JSX", "Plain.jsx"]) expect([name, layerFile(user, name)]).toEqual([name, undefined]);
    expect(readLayer(user)!.files).toEqual([]);
  });

  test("a name with a folder in it, or one that leaves the folder, is no file of it", () => {
    const { root, user } = setup();
    put(user.dir, { "a.css": "x" });
    writeFileSync(join(root, "secret.css"), "secret");
    expect(layerFile(user, "a.css")).toBe(join(user.dir, "a.css"));
    for (const name of ["../../../../secret.css", "..", "sub/a.css", "/etc/hosts", "missing.css"]) expect(layerFile(user, name)).toBeUndefined();
  });

  test("a file that is a link out of the folder is not a file of it; a link inside is", () => {
    const { root, user } = setup();
    put(user.dir, { "real.css": "inside" });
    writeFileSync(join(root, "outside.css"), "outside");
    symlinkSync(join(root, "outside.css"), join(user.dir, "leak.css"));
    symlinkSync(join(user.dir, "real.css"), join(user.dir, "alias.css"));
    expect(layerFile(user, "leak.css")).toBeUndefined();
    expect(layerFile(user, "alias.css")).toBe(join(user.dir, "real.css"));
    expect(readLayer(user)!.files.map((f) => f.file)).not.toContain("leak.css");
  });
});

describe("a layer's folder that is a link", () => {
  test("the user's, kept in a repository of its own, is read where it leads", () => {
    const { root, user } = setup();
    put(join(root, "repo"), { "tokens.css": ":root { --accent: red; }" });
    mkdirSync(join(user.dir, ".."), { recursive: true });
    symlinkSync(join(root, "repo"), user.dir);
    expect(layerDir(user)).toBe(join(root, "repo"));
    expect(readLayer(user)!.styles.map((s) => s.path)).toEqual([join(root, "repo/tokens.css")]);
  });

  test("the user's, to somewhere that holds the home folder or is the top of a disk, is not followed", () => {
    for (const target of ["home", ".", "/", "/usr"]) {
      const { root, user } = setup();
      mkdirSync(join(user.dir, ".."), { recursive: true });
      symlinkSync(target.startsWith("/") ? target : join(root, target), user.dir);
      expect(layerDir(user)).toBeUndefined();
      expect(readLayer(user)).toBeUndefined();
    }
  });

  test("the project's, to a folder inside the project, is read where it leads", () => {
    const { project } = setup();
    put(join(project.root, "design"), { "tokens.css": ":root { --accent: red; }" });
    mkdirSync(join(project.dir, ".."), { recursive: true });
    symlinkSync(join(project.root, "design"), project.dir);
    expect(layerDir(project)).toBe(join(project.root, "design"));
  });

  test("the project's, to the project or up and out of it, is not followed: a clone brings it", () => {
    for (const target of ["../..", "../../..", "/", "/usr"]) {
      const { root, project } = setup();
      mkdirSync(join(project.dir, ".."), { recursive: true });
      put(join(root, "elsewhere"), { "tokens.css": "x" });
      symlinkSync(target, project.dir);
      expect(layerDir(project)).toBeUndefined();
    }
    const { root, project } = setup();
    put(join(root, "elsewhere"), { "tokens.css": "x" });
    mkdirSync(join(project.dir, ".."), { recursive: true });
    symlinkSync(join(root, "elsewhere"), project.dir);
    expect(readLayer(project)).toBeUndefined();
  });
});

describe("where the layers are", () => {
  test("the user's is under the home folder and the project's in the project, furthest first", () => {
    const root = tempFolder();
    mkdirSync(join(root, "project"));
    const layers = layersFor({ home: join(root, "home"), project: join(root, "project") });
    expect(layers.map((l) => l.name)).toEqual(["user", "project"]);
    expect(layers[0].dir).toBe(join(root, "home/.varnick/kit"));
    expect(layers[1].dir).toBe(join(root, "project/.varnick/kit"));
    expect(layers[1].root).toBe(join(root, "project"));
    expect(layersFor({ home: join(root, "home") }).map((l) => l.name)).toEqual(["user"]);
  });

  test("a folder that doesn't exist yet is named by its nearest real parent, so it compares with what Vite reports", () => {
    const root = tempFolder();
    mkdirSync(join(root, "real"));
    symlinkSync(join(root, "real"), join(root, "link"));
    expect(layersFor({ home: join(root, "link") })[0].dir).toBe(join(root, "real/.varnick/kit"));
  });

  test("the kit folder itself is not resolved, so a link in its place is seen", () => {
    const root = tempFolder();
    mkdirSync(join(root, "repo"));
    mkdirSync(join(root, "home/.varnick"), { recursive: true });
    symlinkSync(join(root, "repo"), join(root, "home/.varnick/kit"));
    const [user] = layersFor({ home: join(root, "home") });
    expect(user.dir).toBe(join(root, "home/.varnick/kit"));
    expect(layerDir(user)).toBe(join(root, "repo"));
  });

  test("a project is the folder above .varnick/scratch, found from a page's path", () => {
    expect(projectOf("/a/b/.varnick/scratch/pane1/index.html")).toBe("/a/b");
    expect(projectOf("/a/b/.varnick/scratch/pane1/deep/main.tsx")).toBe("/a/b");
    expect(projectOf("/a/b/index.html")).toBeUndefined();
  });
});

describe("a piece that would fail every page", () => {
  const broken = (user: Layer) => readLayer(user, { installed: (pkg) => pkg !== "missing-package" })!.broken.map((b) => [b.file, b.problem.split(",")[0]]);

  test("one with a syntax error is left out, with the others kept", () => {
    const { user } = setup();
    put(user.dir, { "Broken.jsx": "export const = ;\n", "Fine.jsx": "export const Fine = () => <p />;\n" });
    const layer = readLayer(user)!;
    expect(layer.pieces.map((p) => p.file)).toEqual(["Fine.jsx"]);
    expect(layer.broken.map((b) => b.file)).toEqual(["Broken.jsx"]);
    expect(mergedModule(base, [layer])).not.toContain("Broken");
    expect(mergedModule(base, [layer])).toContain("Fine");
  });

  test("one that imports a file that isn't beside it, or a path out of its folder, is left out", () => {
    const { user } = setup();
    put(user.dir, {
      "A.jsx": 'import "./nothing.css";\nexport const A = 1;\n',
      "B.jsx": 'import x from "../up.js";\nexport const B = 1;\n',
      "C.jsx": 'import "./sub/deep.css";\nexport const C = 1;\n',
      "D.jsx": 'import "./D.css";\nexport const D = 1;\n',
      "D.css": ".d {}",
    });
    expect(broken(user).map(([file]) => file)).toEqual(["A.jsx", "B.jsx", "C.jsx"]);
  });

  test("one that imports a package that isn't installed is left out; React, the kit and what is installed are not", () => {
    const { user } = setup();
    put(user.dir, {
      "Fine.jsx": 'import { useState } from "react";\nimport { createRoot } from "react-dom/client";\nimport { Card } from "varnick-kit/v1";\nimport "installed-package/x.css";\nexport const Fine = 1;\n',
      "Lost.jsx": 'import "missing-package";\nexport const Lost = 1;\n',
      "Scoped.jsx": 'import "@scope/missing-package/x";\nexport const Scoped = 1;\n',
    });
    expect(broken(user).map(([file]) => file)).toEqual(["Lost.jsx"]);
    expect(readLayer(user, { installed: () => true })!.broken).toEqual([]);
    expect(readLayer(user)!.broken).toEqual([]);
  });
});

describe("the module a React page imports", () => {
  test("with no layer it is Varnick's index and nothing else", () => {
    expect(mergedModule(base, [])).toBe(`// Generated by Scratch's kit (kit.ts): Varnick's version merged with the user's and the project's layers, the nearest winning.\nexport * from "${base}";\n`);
  });

  test("a layer adds a piece and replaces one by name", () => {
    const { user } = setup();
    put(user.dir, { "Timeline.jsx": "export function Timeline() {}\n", "Card.jsx": "export function Card() {}\n" });
    const source = mergedModule(base, readLayers([user]));
    expect(source).toContain(`export * from "${base}";`);
    expect(source).toContain(`export { Card } from "${join(user.dir, "Card.jsx")}"`);
    expect(source).toContain(`export { Timeline } from "${join(user.dir, "Timeline.jsx")}"`);
  });

  test("the project's piece beats the user's of the same name, and the user's keeps the rest", () => {
    const { user, project } = setup();
    put(user.dir, { "Card.jsx": "export function Card() {}\n", "Timeline.jsx": "export function Timeline() {}\n" });
    put(project.dir, { "Card.jsx": "export function Card() {}\n" });
    const source = mergedModule(base, readLayers([user, project]));
    expect(source).toContain(`export { Card } from "${join(project.dir, "Card.jsx")}"`);
    expect(source).not.toContain(join(user.dir, "Card.jsx"));
    expect(source).toContain(`export { Timeline } from "${join(user.dir, "Timeline.jsx")}"`);
  });

  test("replacing is by exported name: a layer's Card leaves Varnick's CardHeader, and a file that exports the parts replaces them too", () => {
    const { user } = setup();
    put(user.dir, { "Card.jsx": "export function Card() {}\n" });
    expect(mergedModule(base, readLayers([user]))).not.toContain("CardHeader");
    put(user.dir, { "Card.jsx": "export function Card() {}\nexport function CardHeader() {}\n" });
    expect(mergedModule(base, readLayers([user]))).toContain("export { Card, CardHeader }");
  });

  test("one file in a nearer layer wins a part by name without taking the rest of Varnick's piece", () => {
    const { user } = setup();
    put(user.dir, { "CardHeader.jsx": "export function CardHeader() {}\n" });
    const source = mergedModule(base, readLayers([user]));
    expect(source).toContain("export { CardHeader }");
    expect(source).not.toContain("export { Card }");
  });

  test("a file named for a piece wins a name another file of the layer also exports", () => {
    const { user } = setup();
    put(user.dir, { "Aaa.jsx": "export const Card = 1;\n", "Card.jsx": "export const Card = 2;\n" });
    const source = mergedModule(base, readLayers([user]));
    expect(source).toContain(`export { Card } from "${join(user.dir, "Card.jsx")}"`);
    expect(source).not.toContain(join(user.dir, "Aaa.jsx"));
  });

  test("a default export is the piece named for its file", () => {
    const { user } = setup();
    put(user.dir, { "Timeline.jsx": "export default function Timeline() {}\n" });
    expect(mergedModule(base, readLayers([user]))).toContain("export { default as Timeline } from");
  });

  test("a tokens-only layer adds its styles and no piece", () => {
    const { user } = setup();
    put(user.dir, { "tokens.css": ":root { --accent: purple; }\n" });
    const source = mergedModule(base, readLayers([user]));
    expect(source).toContain(`import "${join(user.dir, "tokens.css")}";`);
    expect(source).not.toContain("export {");
  });

  test("styles come after Varnick's, the user's before the project's", () => {
    const { user, project } = setup();
    put(user.dir, { "tokens.css": "a" });
    put(project.dir, { "tokens.css": "b" });
    const source = mergedModule(base, readLayers([user, project]));
    expect(source.indexOf(base)).toBeLessThan(source.indexOf(join(user.dir, "tokens.css")));
    expect(source.indexOf(join(user.dir, "tokens.css"))).toBeLessThan(source.indexOf(join(project.dir, "tokens.css")));
  });
});

describe("the stylesheet a plain page links", () => {
  test("with no layer it is Varnick's, byte for byte", () => {
    const { kitDir } = setup();
    expect(mergedCss(kitDir, "v1", [])).toBe(":root { --accent: green; }\n.k-card { color: var(--accent); }\n");
  });

  test("a tokens-only layer changes one token after Varnick's, and the piece follows it", () => {
    const { kitDir, user } = setup();
    put(user.dir, { "tokens.css": ":root { --accent: purple; }\n" });
    const css = mergedCss(kitDir, "v1", readLayers([user]))!;
    expect(css.startsWith(mergedCss(kitDir, "v1", [])!)).toBe(true);
    expect(css.indexOf("--accent: green")).toBeLessThan(css.indexOf("--accent: purple"));
    expect(css).toContain(".k-card { color: var(--accent); }");
  });

  test("the project's styles come last, so they win; each is labelled by its layer and no path", () => {
    const { kitDir, user, project } = setup();
    put(user.dir, { "tokens.css": ":root { --accent: purple; }\n", "Timeline.css": ".timeline { color: red; }\n" });
    put(project.dir, { "tokens.css": ":root { --accent: orange; }\n" });
    const css = mergedCss(kitDir, "v1", readLayers([user, project]))!;
    expect(css.indexOf("purple")).toBeLessThan(css.indexOf(".timeline"));
    expect(css.indexOf(".timeline")).toBeLessThan(css.indexOf("orange"));
    expect(css).toContain("/* project kit: tokens.css */");
    expect(css).not.toContain(user.dir);
  });

  test("a file a layer's style names is named under its layer, so two layers' files of one name don't meet", () => {
    const { kitDir, user, project } = setup();
    put(user.dir, { "tokens.css": '@font-face { src: url(./brand.woff2) format("woff2"), url("brand.woff?v=2#x"); }\n' });
    put(project.dir, { "tokens.css": "@font-face { src: url('./brand.woff2'); }\n.bg { background: url(data:image/png;base64,AAA) url(https://example.test/a.png) url(#frag) url(/abs.png) url(./sub/deep.png); }\n" });
    const css = mergedCss(kitDir, "v1", readLayers([user, project]))!;
    expect(css).toContain('url(/__varnick/kit/user/brand.woff2) format("woff2"), url("/__varnick/kit/user/brand.woff?v=2#x")');
    expect(css).toContain("url('/__varnick/kit/project/brand.woff2')");
    // What isn't a plain name beside the stylesheet is left as written.
    expect(css).toContain("url(data:image/png;base64,AAA) url(https://example.test/a.png) url(#frag) url(/abs.png) url(./sub/deep.png)");
  });

  test("what a file becomes can be asked for, as a frozen page does", () => {
    const { kitDir, user } = setup();
    put(user.dir, { "tokens.css": "@font-face { src: url(./brand.woff2); }\n.x { background: url(./gone.png); }\n" });
    const css = mergedCss(kitDir, "v1", readLayers([user]), (layer, file) => (file === "brand.woff2" ? `data:${layer.name}` : undefined))!;
    expect(css).toContain("url(data:user)");
    expect(css).toContain("url(./gone.png)");
  });

  test("a version the kit doesn't have has none", () => {
    const { kitDir } = setup();
    expect(mergedCss(kitDir, "v9", [])).toBeUndefined();
  });
});

describe("the merged module as a JavaScript engine reads it", () => {
  test("the nearest layer's piece is the one a page gets, Varnick's stay for the rest, and a piece can import the kit by name without a loop", async () => {
    const root = tempFolder();
    const varnick = join(root, "varnick.mjs");
    writeFileSync(varnick, "export const Card = () => 'varnick card';\nexport const Badge = () => 'varnick badge';\nexport const Table = () => 'varnick table';\n");
    const { user, project } = layersIn(root);
    const index = join(root, "index.mjs");
    // A piece of a layer that builds on Varnick's imports the merged module back, and calls it inside a function, as a page's render does.
    put(user.dir, { "Card.jsx": `import { Badge } from ${JSON.stringify(index)};\nexport const Card = () => 'user card + ' + Badge();\n`, "Timeline.jsx": "export default () => 'user timeline';\n" });
    put(project.dir, { "Card.jsx": "export const Card = () => 'project card';\n" });
    writeFileSync(index, mergedModule(varnick, readLayers([user, project])));
    const kit = await import(index);
    expect(kit.Card()).toBe("project card");
    expect(kit.Badge()).toBe("varnick badge");
    expect(kit.Table()).toBe("varnick table");
    expect(kit.Timeline()).toBe("user timeline");
  });

  test("a replacing piece reaches Varnick's own piece through Varnick's unmerged index, not through the merged one", async () => {
    const root = tempFolder();
    const varnick = join(root, "varnick.mjs");
    writeFileSync(varnick, "export const Card = () => 'varnick card';\n");
    const { user } = layersIn(root);
    const index = join(root, "merged.mjs");
    put(user.dir, { "Card.jsx": `import { Card as VarnicksCard } from ${JSON.stringify(varnick)};\nexport const Card = () => 'user wraps ' + VarnicksCard();\n` });
    writeFileSync(index, mergedModule(varnick, readLayers([user])));
    expect((await import(index)).Card()).toBe("user wraps varnick card");
  });
});
