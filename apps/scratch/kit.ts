// Scratch's kit: how a page reaches the kit's pieces by one name (docs/problems/scratch-pages-start-from-nothing). Varnick's files are in `kit/<version>/` beside this file.
//
// A React page imports `varnick-kit/v1` (the pieces; the stylesheet and the script come with it) and a plain page links `/__varnick/kit/v1/kit.css` and `kit.js`. Neither
// names a folder. Varnick's layer only grows, so a page that names `v1` looks the same after every update (ADR 0053; `scripts/check-kit.ts` checks it).
//
// Two layers sit above Varnick's, the nearest winning: the user's own (`~/.varnick/kit/`) and the project's (`<project>/.varnick/kit/`). What a layer holds is written once, in
// `skill/kit.md`. The name `varnick-kit/vN` resolves to a generated module that merges the layers over Varnick's version piece by piece (`mergedModule`); `varnick-kit/vN/varnick`
// is Varnick's own index, unmerged, for a piece that builds on the piece it replaces. `kit.css` is Varnick's stylesheet with the layers' appended (`mergedCss`), and
// `skill/freeze.ts` reads the same functions, so a frozen page is the merged result. A layer is theirs to change, so a change there reaches every page that uses it.
//
// The gallery (`varnick-kit/gallery`, drawn by `gallery/gallery.jsx` from the model `gallery.ts` makes) shows every piece of every layer with its catalog line and its example. A
// layer's catalog and examples are no files for a page: they reach the browser only as that module and the example modules it imports.
//
// A layer's folder is the user's or a project's own, and a project's comes with a clone, so nothing in it is trusted to stay inside it: names are flat, a file's real path must
// stay inside the folder, a folder that is a link is followed only where it can't lead somewhere broad, and the server lets a page read a layer's files only through `layerFile`.
import { existsSync, lstatSync, mkdirSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, extname, isAbsolute, join, resolve, sep } from "node:path";
import type { Plugin } from "vite";
import { claimsOf, galleryModel, stripComments, tokensIn, tokensOf, type GalleryLayer, type GalleryModel, type Token, type VarnickPiece } from "./gallery.ts";

const kitPath = "/__varnick/kit/";

/** What a version folder is called. */
export const versionPattern = /^v\d+$/;

const importName = /^varnick-kit\/(v\d+)(?:\/(.+))?$/;
const served: Record<string, string> = {
  ".css": "text/css",
  ".js": "text/javascript",
  ".json": "application/json",
  ".svg": "image/svg+xml",
  ".woff2": "font/woff2",
  ".woff": "font/woff",
  ".ttf": "font/ttf",
  ".otf": "font/otf",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".webp": "image/webp",
};

/** Varnick's own kit folder, beside this file: what the skill's tools read when they are not given one. */
export const defaultKitDir = () => join(realpathSync(import.meta.dirname), "kit");

/** The two files of a version folder only the gallery reads: the list of its pieces, and the example of each. Nothing else names them (a frozen page leaves them out). */
export const galleryFiles = { pieces: "gallery.json", examples: "examples.jsx" } as const;

/** A script with its comments taken out, strings, template text and regular expressions left whole. */
export function withoutComments(script: string): string {
  let out = "";
  for (let i = 0; i < script.length; ) {
    const ch = script[i];
    const next = script[i + 1];
    if (ch === "/" && next === "/") {
      while (i < script.length && script[i] !== "\n") i++;
    } else if (ch === "/" && next === "*") {
      const end = script.indexOf("*/", i + 2);
      i = end < 0 ? script.length : end + 2;
    } else if (ch === '"' || ch === "'" || ch === "`" || (ch === "/" && /[(,=:[!&|?{};]\s*$|^\s*$/.test(out.slice(-40)))) {
      // A literal, up to its closing mark; a regular expression's brackets hold its own `/`.
      let j = i + 1;
      for (let inClass = false; j < script.length; j++) {
        if (script[j] === "\\") j++;
        else if (ch === "/" && script[j] === "[") inClass = true;
        else if (ch === "/" && script[j] === "]") inClass = false;
        else if (script[j] === ch && !inClass) break;
      }
      out += script.slice(i, j + 1);
      i = j + 1;
    } else {
      out += ch;
      i++;
    }
  }
  return out;
}

/** The files of a version its script loads by path (the markup layer's stylesheet), sorted: a page's script fetches them, so a version that loses one breaks its pages. */
export const filesNamedBy = (script: string): string[] =>
  [...new Set([...withoutComments(script).matchAll(/\/__varnick\/kit\/v\d+\/([A-Za-z0-9_.-]+)/g)].map((m) => m[1]))].sort();

/** The versions the kit ships, oldest first. A version's files sit directly in its folder. */
export function kitVersions(kitDir: string): string[] {
  if (!existsSync(kitDir)) return [];
  return readdirSync(kitDir)
    .filter((name) => versionPattern.test(name) && statSync(join(kitDir, name)).isDirectory())
    .sort((a, b) => Number(a.slice(1)) - Number(b.slice(1)));
}

/** The real path of `file` in `version`, or undefined when there is no such file. A name with a folder in it, or one that leaves the version's folder, is not a file of it. */
export function kitFile(kitDir: string, version: string, file: string): string | undefined {
  if (!versionPattern.test(version) || file.includes("/")) return undefined;
  const root = join(kitDir, version);
  if (!existsSync(root)) return undefined;
  const path = join(root, file);
  if (!path.startsWith(root + sep)) return undefined;
  if (!existsSync(path) || !statSync(path).isFile()) return undefined;
  return realpathSync(path);
}

// ---- Where a project's Scratch and its layers are.

const varnickFolder = ".varnick";

/** A project's scratch root: `<project>/.varnick/scratch`. */
export const scratchRootOf = (project: string) => join(project, varnickFolder, "scratch");

/** The project a Scratch page sits in, found from the page's path: the folder above `.varnick/scratch/`. */
export function projectOf(path: string): string | undefined {
  for (let at = dirname(path); dirname(at) !== at; at = dirname(at)) {
    if (at === scratchRootOf(dirname(dirname(at)))) return dirname(dirname(at));
  }
  return undefined;
}

/**
 * A layer's folder, which may not exist yet. `dir` is where it would be, its parents resolved and the folder itself not, so a link in its place is seen as one. `root` bounds where
 * it may lead: the project's folder for the project's layer, and for the user's the home folder, which no link may take in.
 */
export type Layer = { name: "user" | "project"; dir: string; root: string };

/** `path` with its nearest existing folder resolved to a real path, in the case the disk keeps it (a Mac's disk reads names in any case). */
function realpathLoose(path: string): string {
  const rest: string[] = [];
  let at = path;
  while (!existsSync(at) && dirname(at) !== at) {
    rest.unshift(basename(at));
    at = dirname(at);
  }
  return join(realpathSync.native(at), ...rest);
}

/** The user's layer and the project's, furthest first. `project` is the folder that holds `.varnick/`; none for a page outside one. */
export function layersFor(options: { project?: string; home?: string }): Layer[] {
  const layer = (name: Layer["name"], root: string): Layer => ({ name, root, dir: join(realpathLoose(join(root, varnickFolder)), "kit") });
  const layers = [layer("user", realpathLoose(options.home ?? homedir()))];
  if (options.project) layers.push(layer("project", realpathLoose(options.project)));
  return layers;
}

const inside = (path: string, root: string) => path === root || path.startsWith(root + sep);
// The disk of a Mac reads names in any case, and so does Vite's own check of what it may read, so a path is judged by this when it comes from a page.
const insideAnyCase = (path: string, root: string) => inside(path.toLowerCase(), root.toLowerCase());

/** Whether a layer's real folder is somewhere it may be: a project's inside the project; the user's not the home folder, a folder that holds it, or the top of a disk. */
function allowedFolder(layer: Layer, real: string): boolean {
  if (layer.name === "project") return inside(real, layer.root) && real !== layer.root;
  return !inside(layer.root, real) && dirname(real) !== dirname(dirname(real));
}

/**
 * The real folder a layer is read from, or undefined: it isn't there, or it is a link that leads somewhere a layer must not. A project's must stay inside the project (a clone can
 * bring a link up and out of it); the user's must not be, or hold, the home folder, or be the top of a disk. Nothing else is followed, so what is allowed and watched is this folder.
 */
export function layerDir(layer: Layer): string | undefined {
  try {
    const real = realpathSync.native(layer.dir);
    return statSync(real).isDirectory() && allowedFolder(layer, real) ? real : undefined;
  } catch {
    return undefined;
  }
}

/** The folder a layer is written to, made when it isn't there yet, or why it can't be: a folder that is a link to somewhere a layer must not be is no place to write. */
export function layerFolderToWrite(layer: Layer): { dir: string } | { problem: string } {
  const whose = layer.name === "user" ? "The user's" : "The project's";
  const there = layerDir(layer);
  if (there) return { dir: there };
  if (lstatSync(layer.dir, { throwIfNoEntry: false })) return { problem: `${whose} kit folder is not one Scratch reads (a link that leads somewhere it must not, or not a folder), so nothing is written there.` };
  // Not there yet: the folder it would be, its parents already resolved, must be somewhere the layer may be.
  if (!allowedFolder(layer, layer.dir)) return { problem: `${whose} kit folder would be somewhere it may not be, so it is not made.` };
  try {
    mkdirSync(layer.dir, { recursive: true });
  } catch (error) {
    return { problem: `${whose} kit folder could not be made: ${(error as Error).message}` };
  }
  const made = layerDir(layer);
  return made ? { dir: made } : { problem: `${whose} kit folder could not be made where it may be.` };
}

// A flat, ordinary file name: no folder, no dot at the front.
const fileNamePattern = /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/;
const pieceFile = /^[A-Z][A-Za-z0-9]*\.jsx$/;
// What a layer holds that a page never gets: its catalog and the examples for the gallery.
const isForPages = (file: string) => file !== "catalog.md" && !/\.example\.[a-z]+$/.test(file);

/** The real path of `file` in `dir`, a flat ordinary name that is a file whose real path is still inside the folder, or undefined. */
function realFileIn(dir: string, file: string): string | undefined {
  if (!fileNamePattern.test(file)) return undefined;
  try {
    const real = realpathSync.native(join(dir, file));
    return real.startsWith(dir + sep) && statSync(real).isFile() ? real : undefined;
  } catch {
    return undefined;
  }
}

/**
 * The real path of a file of `dir` that a page may have, or undefined. Neither the name nor the real name may be the catalog's or an example's: judged by the real name, in the
 * case the disk keeps, since `CATALOG.MD` and a link to the catalog are the catalog too.
 */
function fileIn(dir: string, file: string): string | undefined {
  if (!isForPages(file)) return undefined;
  const real = realFileIn(dir, file);
  return real && isForPages(basename(real)) ? real : undefined;
}

/** The real path of a file of a layer that a page may have, or undefined: not the catalog, not an example, nothing outside the folder. */
export function layerFile(layer: Layer, file: string): string | undefined {
  const dir = layerDir(layer);
  return dir ? fileIn(dir, file) : undefined;
}

/** What a layer holds, by real path. Pieces are the `Name.jsx` files with what each exports. */
export type LayerContents = {
  layer: Layer;
  dir: string;
  /** Every file a page could need of it: all but the catalog and the examples. */
  files: { file: string; path: string }[];
  pieces: { file: string; path: string; names: string[]; defaultName?: string }[];
  /** The stylesheets in cascade order: tokens first. */
  styles: { file: string; path: string }[];
  /** Pieces left out, since importing them would fail every page that imports the kit: what is wrong with each. */
  broken: { file: string; problem: string }[];
};

/** The names a piece file exports, found by reading it: `export function X`, `export const X` (let, var, class), `export { a, b as c }` and `export default`. `export *` is not followed. */
export function exportsOf(source: string): { names: string[]; hasDefault: boolean } {
  const text = stripComments(source);
  const names = new Set<string>();
  let hasDefault = false;
  for (const m of text.matchAll(/^[ \t]*export\s+(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)/gm)) names.add(m[1]);
  for (const m of text.matchAll(/^[ \t]*export\s+(?:const|let|var|class)\s+([A-Za-z_$][\w$]*)/gm)) names.add(m[1]);
  for (const m of text.matchAll(/^[ \t]*export\s*\{([^}]*)\}/gm)) {
    for (const part of m[1].split(",")) {
      const name = part.trim().split(/\s+as\s+/).at(-1)?.trim();
      if (!name) continue;
      if (name === "default") hasDefault = true;
      else names.add(name);
    }
  }
  if (/^[ \t]*export\s+default\b/m.test(text)) hasDefault = true;
  return { names: [...names].sort(), hasDefault };
}

// What a piece may import without a check: the page's own React, and the kit.
const alwaysThere = new Set(["react", "react-dom", "varnick-kit"]);

/** What would make a piece fail when the browser imports it, or undefined: a syntax error, a file beside it that isn't there, a package that isn't installed. */
function problemWith(source: string, dir: string, installed?: (pkg: string) => boolean): string | undefined {
  if (typeof Bun === "undefined") return undefined;
  const transpiler = new Bun.Transpiler({ loader: "jsx" });
  let imports: { path: string }[];
  try {
    transpiler.transformSync(source);
    imports = transpiler.scan(source).imports;
  } catch (error) {
    return `has an error: ${((error as { message?: string }).message ?? String(error)).split("\n")[0]}`;
  }
  for (const { path } of imports) {
    if (isAbsolute(path)) continue;
    if (path.startsWith(".")) {
      const name = /^\.\/([^/?#]+)/.exec(path)?.[1];
      if (!name || path.slice(2).includes("/")) return `imports ${path}, which is outside its folder`;
      if (!existsSync(join(dir, name))) return `imports ${path}, which isn't in its folder`;
      continue;
    }
    const pkg = path.startsWith("@") ? path.split("/").slice(0, 2).join("/") : path.split("/")[0];
    if (!alwaysThere.has(pkg) && installed && !installed(pkg)) return `imports ${pkg}, which isn't installed for pages`;
  }
  return undefined;
}

/** The contents of a layer, or undefined when it has no folder to read. `installed` tells whether a package a piece imports is installed for pages. */
export function readLayer(layer: Layer, options: { installed?: (pkg: string) => boolean } = {}): LayerContents | undefined {
  const dir = layerDir(layer);
  if (!dir) return undefined;
  const contents: LayerContents = { layer, dir, files: [], pieces: [], styles: [], broken: [] };
  for (const file of readdirSync(dir).sort()) {
    const path = fileIn(dir, file);
    if (!path) continue;
    contents.files.push({ file, path });
    if (extname(file) === ".css") contents.styles.push({ file, path });
    if (!pieceFile.test(file)) continue;
    const source = readFileSync(path, "utf8");
    const problem = problemWith(source, dir, options.installed);
    if (problem) {
      contents.broken.push({ file, problem });
      continue;
    }
    const { names, hasDefault } = exportsOf(source);
    const own = basename(file, ".jsx");
    contents.pieces.push({ file, path, names, defaultName: hasDefault && !names.includes(own) ? own : undefined });
  }
  contents.styles.sort((a, b) => Number(b.file === "tokens.css") - Number(a.file === "tokens.css") || a.file.localeCompare(b.file));
  return contents;
}

/** The layers that have a folder, furthest first. */
export function readLayers(layers: Layer[], options: { installed?: (pkg: string) => boolean } = {}): LayerContents[] {
  return layers.flatMap((layer) => readLayer(layer, options) ?? []);
}

// ---- The gallery: what a layer's folder holds that no page gets (its catalog and its examples), read for the one page that shows them.

const examplePattern = /^([A-Z][A-Za-z0-9]*)\.example\.jsx$/;
// A catalog is a few hundred lines at most; anything larger is not read.
const catalogLimit = 256 * 1024;

/** The real path of a layer's example for `name`, or undefined: a flat file of the folder named `Name.example.jsx` by its real name too, so a link to another file is none. */
function exampleFileIn(dir: string, name: string): string | undefined {
  const real = realFileIn(dir, `${name}.example.jsx`);
  return real && basename(real) === `${name}.example.jsx` ? real : undefined;
}

/** The text of a flat file of a layer's folder by its own name (a link that leads to another name, or out of the folder, is none), or undefined when it isn't there or is too large to be a catalog. */
function cappedTextIn(dir: string, name: string): string | undefined {
  const path = realFileIn(dir, name);
  return path && basename(path).toLowerCase() === name && statSync(path).size <= catalogLimit ? readFileSync(path, "utf8") : undefined;
}

/** What the gallery needs of a layer: its piece files, its catalog's text, and which pieces have an example, with what is wrong with an example the browser couldn't import. */
export function galleryLayer(contents: LayerContents, options: { installed?: (pkg: string) => boolean } = {}): GalleryLayer {
  const catalog = cappedTextIn(contents.dir, "catalog.md");
  const examples: GalleryLayer["examples"] = [];
  for (const file of readdirSync(contents.dir).sort()) {
    const name = examplePattern.exec(file)?.[1];
    const path = name && exampleFileIn(contents.dir, name);
    if (!name || !path) continue;
    examples.push({ name, problem: problemWith(readFileSync(path, "utf8"), contents.dir, options.installed) });
  }
  // The tokens a layer sets are in its `tokens.css`, which a page gets too (any other stylesheet's custom properties are its piece's own).
  const tokens = tokensOf(cappedTextIn(contents.dir, "tokens.css") ?? "");
  return { name: contents.layer.name, pieces: contents.pieces, broken: contents.broken, catalog, examples, tokens };
}

/** Varnick's tokens for a version: what the `:root` of its stylesheet declares, none when the version has no stylesheet. */
export function varnickTokens(kitDir: string, version: string): Token[] {
  const file = kitFile(kitDir, version, "kit.css");
  const css = file ? stripComments(readFileSync(file, "utf8")) : "";
  const open = /:root\s*\{/.exec(css);
  if (!open) return [];
  // The block ends at the brace that matches the one it opened with, wherever the closing one sits on its line.
  const start = open.index + open[0].length;
  let depth = 1;
  let end = start;
  for (; end < css.length && depth > 0; end++) depth += css[end] === "{" ? 1 : css[end] === "}" ? -1 : 0;
  return tokensIn(`{${css.slice(start, end)}`);
}

/** Varnick's own pieces for a version, from the version folder's list of them (`galleryFiles.pieces`): none when it has no such file or it can't be read. */
export function varnickPieces(kitDir: string, version: string): VarnickPiece[] {
  const file = kitFile(kitDir, version, galleryFiles.pieces);
  if (!file) return [];
  try {
    const list: unknown = JSON.parse(readFileSync(file, "utf8"));
    return Array.isArray(list) ? list.filter((p): p is VarnickPiece => typeof p?.name === "string" && Array.isArray(p.names) && typeof p.kind === "string" && typeof p.line === "string") : [];
  } catch {
    return [];
  }
}

const galleryId = "\0varnick-kit-gallery";
/** What the server tells the pages holding the gallery when a layer's catalog or an example changes, which no other page needs to hear. */
const galleryEvent = "varnick-kit:gallery";
const examplePrefix = "varnick-kit-example/";
// The only ids that name an example: a layer and a piece's name, nothing else, so the id is judged whole wherever it is read.
const exampleIdPattern = /^varnick-kit-example\/(user|project)\/([A-Z][A-Za-z0-9]*)\.jsx$/;
const exampleId = (layer: string, name: string) => `${examplePrefix}${layer}/${name}.jsx`;

/** The module that draws the gallery: the model, a loader for each example, and the page's own script. `examples` are the ids the model says can be drawn. */
export function gallerySource(options: { galleryDir: string; model: GalleryModel; examples: string[] }): string {
  const { galleryDir, model, examples } = options;
  const loaders = [
    `  varnick: () => import(${JSON.stringify(`varnick-kit/${model.version}/${galleryFiles.examples}`)}),`,
    ...examples.map((id) => `  ${JSON.stringify(id)}: () => import(${JSON.stringify(exampleId(...(id.split("/") as [string, string])))}),`),
  ];
  return [
    "// Generated by Scratch's kit (kit.ts): the gallery of every piece of every layer.",
    // Varnick's styles first and the gallery's after them; the layers' styles come with the merged kit, as they do for a page. The merged kit is imported on its own, so a piece that
    // throws when it loads (a check of its source can't see that) costs the examples that use it and not the gallery: the styles load before the pieces, and each example is imported by itself.
    `import ${JSON.stringify(`varnick-kit/${model.version}/varnick`)};`,
    `import ${JSON.stringify(join(galleryDir, "gallery.css"))};`,
    `import { mount } from ${JSON.stringify(join(galleryDir, "gallery.jsx"))};`,
    `await import(${JSON.stringify(`varnick-kit/${model.version}`)}).catch((error) => console.warn("The merged kit failed to load:", error));`,
    `mount(${JSON.stringify(model)}, {`,
    ...loaders,
    "});",
    // A catalog or an example changed: the page that holds the gallery, and no other, takes it again.
    `import.meta.hot?.on(${JSON.stringify(galleryEvent)}, () => location.reload());`,
    "",
  ].join("\n");
}

/**
 * The module `varnick-kit/vN` is: Varnick's own index, then each layer's styles in order, then the pieces the layers add or replace. Where two layers have a piece of one name
 * the nearest wins, and what a layer exports beats Varnick's of the same name (an explicit export beats `export *`), name by name: a layer's Card leaves Varnick's CardHeader.
 * A file named for a name wins over another file that also exports it, then the first by name. `specifier` turns a real path into how the module imports it.
 */
export function mergedModule(base: string, layers: LayerContents[], specifier: (path: string) => string = (path) => path): string {
  const lines = ["// Generated by Scratch's kit (kit.ts): Varnick's version merged with the user's and the project's layers, the nearest winning.", `export * from ${JSON.stringify(base)};`];
  for (const { styles } of layers) for (const style of styles) lines.push(`import ${JSON.stringify(specifier(style.path))};`);
  const taken = new Set<string>();
  for (const { pieces } of [...layers].reverse()) {
    const claims = claimsOf(pieces);
    for (const piece of pieces) {
      const own = basename(piece.file, ".jsx");
      const items: string[] = [];
      for (const name of piece.names) if (claims.get(name) === piece.file && !taken.has(name)) items.push(name);
      if (piece.defaultName && claims.get(piece.defaultName) === piece.file && !taken.has(piece.defaultName)) items.push(`default as ${piece.defaultName}`);
      if (items.length) lines.push(`export { ${items.join(", ")} } from ${JSON.stringify(specifier(piece.path))}; // ${own}`);
    }
    for (const name of claims.keys()) taken.add(name);
  }
  return lines.join("\n") + "\n";
}

/** What a file a layer's stylesheet names becomes, or undefined to leave the name as written. */
export type FileNamer = (layer: Layer, file: string, suffix: string) => string | undefined;

/** Where a layer's file is served to a plain page: under its layer's own name, so two layers' files of one name don't meet. */
const servedAt: FileNamer = (layer, file, suffix) => `${kitPath}${layer.name}/${file}${suffix}`;

/**
 * The layer's stylesheet with each relative `url(./file)` made to name that file of that layer: a stylesheet appended to Varnick's is served from Varnick's folder, where a
 * relative name would mean another file, or another layer's. `where` says what a file becomes (a frozen page inlines it).
 */
function withFilesNamed(css: string, layer: Layer, where: FileNamer): string {
  return css.replace(/url\(\s*(["']?)([^"')]*?)\1\s*\)/gi, (whole, quote: string, ref: string) => {
    if (!ref || /^([a-z][a-z0-9+.-]*:|\/|#)/i.test(ref)) return whole;
    const [target, ...rest] = ref.split(/(?=[?#])/);
    const file = target.replace(/^\.\//, "");
    if (file.includes("/")) return whole;
    const named = where(layer, file, rest.join(""));
    return named === undefined ? whole : `url(${quote}${named}${quote})`;
  });
}

/** Varnick's stylesheet for a version with the layers' appended, furthest first, so a nearer layer's token or piece wins the cascade. Undefined when the version has none. */
export function mergedCss(kitDir: string, version: string, layers: LayerContents[], where: FileNamer = servedAt): string | undefined {
  const base = kitFile(kitDir, version, "kit.css");
  if (!base) return undefined;
  let css = readFileSync(base, "utf8");
  for (const { layer, styles } of layers) {
    for (const style of styles) css += `\n/* ${layer.name} kit: ${style.file} */\n${withFilesNamed(readFileSync(style.path, "utf8"), layer, where)}`;
  }
  return css;
}

const mergedPrefix = "\0varnick-kit-merged/";

export function kitPlugin(options: { kitDir: string; layers: Layer[]; packagesDir?: string }): Plugin {
  const kitDir = realpathSync(options.kitDir);
  const layers = options.layers;
  const installed = options.packagesDir ? (pkg: string) => existsSync(join(options.packagesDir!, pkg)) : undefined;
  // What each merged module last said, so a change to a layer that changes it is told from one that doesn't (a piece's edit is the browser's to hot-swap).
  const lastSource = new Map<string, string>();
  const told = new Set<string>();
  let allow: string[] = [];
  let warn: (message: string) => void = () => {};

  /**
   * The layers that have a folder, whose real folders are let into what Vite may read (a folder made after the server started isn't in the list it began with), and the pieces left
   * out said once. A folder stays in the list until the server restarts, even after a link stops leading to it; the guard below judges every request on its own, so it opens nothing.
   */
  const readLayersAndAllow = (): LayerContents[] => {
    const found = readLayers(layers, { installed });
    for (const { layer, dir, broken } of found) {
      if (!allow.includes(dir)) allow.push(dir);
      for (const { file, problem } of broken) {
        if (told.has(`${layer.name}/${file}: ${problem}`)) continue;
        told.add(`${layer.name}/${file}: ${problem}`);
        warn(`Scratch's kit: the ${layer.name} kit's ${file} ${problem}, so it is left out until it is fixed.`);
      }
    }
    return found;
  };
  const generate = (version: string): string => mergedModule(kitFile(kitDir, version, "index.jsx") ?? "", readLayersAndAllow(), (path) => path);

  // The gallery (the page that shows every piece of every layer): its own folder beside the kit's, and a module made from what the layers hold now. A layer's example is served only
  // as that module's import, by its layer and name, and only when the model says it can be drawn: a page can't ask for the catalog or any other file through it.
  const galleryDir = join(dirname(kitDir), "gallery");
  let galleryLoaded = false;
  const galleryNow = () => {
    const version = kitVersions(kitDir).at(-1) ?? "";
    const found = readLayersAndAllow();
    const model = galleryModel({ version, varnick: varnickPieces(kitDir, version), varnickTokens: varnickTokens(kitDir, version), layers: found.map((contents) => galleryLayer(contents, { installed })) });
    return { model, found, examples: model.entries.filter((entry) => entry.layer !== "varnick" && entry.example).map((entry) => entry.id) };
  };
  const exampleSource = (id: string): string => {
    // Asked for by the browser as it stands, so the id is judged whole, not as the importer wrote it.
    const [, layerName, name] = exampleIdPattern.exec(id) ?? [];
    if (!name) throw new Error(`Scratch's kit has no example ${id.slice(examplePrefix.length)} to show.`);
    const now = galleryNow();
    const contents = now.found.find((c) => c.layer.name === layerName);
    const path = contents && now.examples.includes(`${layerName}/${name}`) ? exampleFileIn(contents.dir, name) : undefined;
    if (!path) throw new Error(`Scratch's kit has no example ${layerName}/${name} to show.`);
    return readFileSync(path, "utf8");
  };

  // What changed in the layers' folders since the last look, by file name and size and time: read directly, since a watcher on a folder that is, or later becomes, a link would follow it.
  let seen = new Map<string, string>();
  const look = (): Map<string, string> => {
    const now = new Map<string, string>();
    for (const layer of layers) {
      const dir = layerDir(layer);
      if (!dir) continue;
      // The catalog and the examples too: no page gets them, but the gallery shows them.
      for (const file of readdirSync(dir)) {
        const path = realFileIn(dir, file);
        const stat = path && statSync(path);
        if (stat) now.set(`${layer.name}/${file}`, `${stat.mtimeMs}:${stat.size}`);
      }
    }
    return now;
  };

  return {
    name: "scratch-kit",
    // Ahead of Vite's own resolver, so no installed package called `varnick-kit` can take the name.
    enforce: "pre",
    configResolved(config) {
      allow = config.server.fs.allow;
      warn = (message) => config.logger.warn(message);
    },
    resolveId(source, importer) {
      // What the merged module imports are real paths, resolved as they stand.
      if ((importer?.startsWith(mergedPrefix) || importer === galleryId) && isAbsolute(source)) return source;
      if (source === "varnick-kit/gallery") return galleryId;
      if (source.startsWith(examplePrefix) && importer === galleryId) return exampleIdPattern.test(source) ? source : null;
      // What an example imports beside it is a file of its own layer a page may have, as for a piece.
      if (importer?.startsWith(examplePrefix) && source.startsWith("./")) {
        const layer = layers.find((l) => l.name === importer.split("/")[1]);
        const file = layer && layerFile(layer, source.slice(2).split(/[?#]/)[0]);
        if (!file) throw new Error(`The example ${importer.slice(examplePrefix.length)} imports ${source}, which is no file of its layer a page may have.`);
        return file;
      }
      const match = importName.exec(source);
      if (!match) return null;
      const [, version, file = "index.jsx"] = match;
      // `/varnick` is Varnick's own index, which a layer's piece imports to build on the piece it replaces.
      const found = kitFile(kitDir, version, file === "varnick" ? "index.jsx" : file);
      if (found) return file === "index.jsx" ? mergedPrefix + version : found;
      const versions = kitVersions(kitDir);
      throw new Error(`Scratch's kit has no ${source}. Its versions: ${versions.join(", ") || "none"}; the newest is ${versions.at(-1)}.`);
    },
    load(id) {
      if (id === galleryId) {
        galleryLoaded = true;
        const now = galleryNow();
        return gallerySource({ galleryDir, model: now.model, examples: now.examples });
      }
      if (id.startsWith(examplePrefix)) return exampleSource(id);
      if (!id.startsWith(mergedPrefix)) return null;
      const source = generate(id.slice(mergedPrefix.length));
      lastSource.set(id.slice(mergedPrefix.length), source);
      return source;
    },
    configureServer(server) {
      readLayersAndAllow();
      seen = look();
      const tick = () => {
        try {
          const now = look();
          const changed = [...new Set([...seen.keys(), ...now.keys()])].filter((key) => seen.get(key) !== now.get(key));
          seen = now;
          if (!changed.length) return;
          readLayersAndAllow();
          let reload = false;
          for (const [version, was] of lastSource) {
            const text = generate(version);
            if (text === was) continue;
            reload = true;
            const module = server.moduleGraph.getModuleById(mergedPrefix + version);
            if (module) server.moduleGraph.invalidateModule(module);
            lastSource.set(version, text);
          }
          // A layer's stylesheet reaches a plain page through the kit's stylesheet, which no module imports, so the browser takes it again only by a reload; a React page that imports
          // it is swapped by Vite as well, and reloaded here with the rest.
          if (changed.some((key) => key.endsWith(".css"))) reload = true;
          // The gallery shows catalogs and examples, which no merged module holds, so anything that changed is shown again once the gallery has been loaded. Only the gallery is told
          // (its module listens for the event): another page, which a catalog or an example can't change, keeps what it holds, as when a keep from another session lands.
          if (galleryLoaded) {
            for (const [id, module] of server.moduleGraph.idToModuleMap) if (id === galleryId || id.startsWith(examplePrefix)) server.moduleGraph.invalidateModule(module);
            if (!reload) server.ws.send({ type: "custom", event: galleryEvent });
          }
          if (reload) server.ws.send({ type: "full-reload" });
        } catch (error) {
          // A file half written, or gone between the look and the read: the next look says what it became. Never the server's end.
          warn(`Scratch's kit: ${(error as Error).message}`);
        }
      };
      const timer = setInterval(tick, 1000);
      timer.unref();
      server.httpServer?.once("close", () => clearInterval(timer));

      // A page reads files outside the scratch root through Vite's /@fs, which a layer's folder is let into. Ahead of Vite, whatever the spelling (case included, since Vite's own
      // check of what it may read ignores it on a Mac): (a) a path that goes through a link must lead to a real file inside what Vite may read, so a link anywhere is no way out;
      // (b) under a layer's folder, only a flat file of the layer: never the catalog, an example, a sub-folder, or anything through a link in it.
      const canonical = (path: string) => {
        try {
          return realpathSync.native(path);
        } catch {
          return undefined;
        }
      };
      server.middlewares.use((req, res, next) => {
        const path = (req.url ?? "/").split("?")[0];
        if (!path.startsWith("/@fs/")) return next();
        let file: string;
        try {
          file = resolve("/", decodeURIComponent(path.slice("/@fs".length)));
        } catch {
          return next();
        }
        const real = canonical(file) ?? file;
        const refuse = () => {
          res.statusCode = 403;
          res.setHeader("content-type", "text/plain");
          res.end("Not a file of the kit's layers.");
        };
        // A link was crossed when the real path is another path than the one asked for, in any case. Where it leads must be somewhere Vite may read (its own list, as real folders).
        if (real.toLowerCase() !== file.toLowerCase() && !allow.some((root) => insideAnyCase(real, canonical(root) ?? root))) return refuse();
        const roots = layers.flatMap((layer) => [layer.dir, layerDir(layer) ?? layer.dir]);
        if (!roots.some((root) => insideAnyCase(file, root) || insideAnyCase(real, root))) return next();
        const parent = canonical(dirname(file));
        if (parent && layers.some((layer) => layerDir(layer) === parent && layerFile(layer, basename(real)) === real && layerFile(layer, basename(file)) === real)) return next();
        refuse();
      });

      server.middlewares.use((req, res, next) => {
        const path = (req.url ?? "/").split("?")[0];
        if (!path.startsWith(kitPath) || (req.method !== "GET" && req.method !== "HEAD")) return next();
        const [first, ...rest] = path.slice(kitPath.length).split("/");
        let body: string | Buffer | undefined;
        let type: string | undefined;
        try {
          const name = decodeURIComponent(rest.join("/"));
          const layer = layers.find((l) => l.name === first);
          if (layer) {
            // A layer's own file, by the name of its layer: what a stylesheet of the layer names with url().
            const file = layerFile(layer, name);
            type = served[extname(name)];
            if (file && type) body = readFileSync(file);
          } else if (name === "kit.css") {
            body = mergedCss(kitDir, first, readLayersAndAllow());
            type = served[".css"];
          } else {
            const file = kitFile(kitDir, first, name);
            type = served[extname(name)];
            if (file && type) body = readFileSync(file);
          }
        } catch {
          body = undefined;
        }
        if (body === undefined || !type) {
          res.statusCode = 404;
          res.setHeader("content-type", "text/plain");
          return res.end(`No such kit file: ${path}`);
        }
        res.setHeader("content-type", `${type}; charset=utf-8`);
        res.setHeader("cache-control", "no-cache");
        res.end(req.method === "HEAD" ? undefined : body);
      });
    },
  };
}
