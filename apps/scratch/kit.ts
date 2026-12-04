// Scratch's kit: how a page reaches the kit's pieces by one name (docs/problems/scratch-pages-start-from-nothing). Varnick's files are in `kit/<version>/` beside this file.
//
// A React page imports `varnick-kit/v1` (the pieces; the stylesheet and the script come with it) and a plain page links `/__varnick/kit/v1/kit.css` and `kit.js`. Neither
// names a folder. Varnick's layer only grows, so a page that names `v1` looks the same after every update (ADR 0053; `scripts/check-kit.ts` checks it).
//
// Two layers sit above Varnick's, the nearest winning: the user's own (`~/.varnick/kit/`, every project) and the project's (`<project>/.varnick/kit/`, committed). A layer is a
// flat folder of its own, whatever its files hold:
//   Name.jsx     a piece, or a few that belong together, exporting what a page imports; replaces the piece of that name in a layer further out
//   *.css        styles; `tokens.css` first, then the rest by name. Tokens and pieces alike, for React pages and plain ones
//   catalog.md   a line per piece, which sessions read; Name.example.jsx is the piece's example, for the gallery to come; neither is served or frozen
//   fonts, svg   what the styles name with url()
// The name `varnick-kit/vN` resolves to a generated module that merges the layers over Varnick's version piece by piece (`mergedModule`), `kit.css` is Varnick's stylesheet
// with the layers' appended (`mergedCss`), and `skill/freeze.ts` reads the same functions, so a frozen page is the merged result. Varnick's layer is add-only; a user's or
// a project's is theirs to change, so a change there reaches every page that uses it, and a frozen page is how one stays as it is.
//
// File names are flat and a path can't leave its layer's folder (a file that is a link out of it is not a file of the layer).
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, extname, isAbsolute, join, sep } from "node:path";
import type { Plugin } from "vite";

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
};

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

// ---- The layers above Varnick's.

/** A layer's folder, which may not exist yet: the user's (`user`) or the project's (`project`). The list a caller passes runs from the furthest layer to the nearest. */
export type Layer = { name: "user" | "project"; dir: string };

/** `path` with its nearest existing folder resolved to a real path, so a folder that doesn't exist yet still compares with what Vite reports. */
function realpathLoose(path: string): string {
  const rest: string[] = [];
  let at = path;
  while (!existsSync(at) && dirname(at) !== at) {
    rest.unshift(basename(at));
    at = dirname(at);
  }
  return join(realpathSync(at), ...rest);
}

/** The user's layer and the project's, furthest first. `project` is the folder that holds `.varnick/` (Scratch's root is `.varnick/scratch` in it); none for a page outside one. */
export function layersFor(options: { project?: string; home?: string }): Layer[] {
  const layers: Layer[] = [{ name: "user", dir: realpathLoose(join(options.home ?? homedir(), ".varnick", "kit")) }];
  if (options.project) layers.push({ name: "project", dir: realpathLoose(join(options.project, ".varnick", "kit")) });
  return layers;
}

/** The project a Scratch page sits in: the folder above `.varnick/scratch/`, found from the page's path. */
export function projectOf(path: string): string | undefined {
  for (let at = dirname(path); dirname(at) !== at; at = dirname(at)) {
    if (basename(at) === "scratch" && basename(dirname(at)) === ".varnick") return dirname(dirname(at));
  }
  return undefined;
}

const layerName = /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/;
const pieceFile = /^[A-Z][A-Za-z0-9]*\.jsx$/;

/** What a layer holds, by real path. Pieces are the `Name.jsx` files with what each exports; the examples and the catalog are not styles or pieces. */
export type LayerContents = {
  layer: Layer;
  /** Every file a page could need of it: all but the catalog and the examples. */
  files: { file: string; path: string }[];
  pieces: { file: string; path: string; names: string[]; defaultName?: string }[];
  /** The stylesheets in cascade order: tokens first. */
  styles: { file: string; path: string }[];
};

/** The real path of `file` in a layer, or undefined: a flat, ordinary name that is a file whose real path is still inside the folder. */
export function layerFile(layer: Layer, file: string): string | undefined {
  if (!layerName.test(file) || !existsSync(layer.dir)) return undefined;
  const root = realpathSync(layer.dir);
  const path = join(root, file);
  try {
    const real = realpathSync(path);
    return real.startsWith(root + sep) && statSync(real).isFile() ? real : undefined;
  } catch {
    return undefined;
  }
}

/** The names a piece file exports, found by reading it: `export function X`, `export const X` (let, var, class), `export { a, b as c }` and `export default`. `export *` is not followed. */
export function exportsOf(source: string): { names: string[]; hasDefault: boolean } {
  const text = source.replace(/\/\*[\s\S]*?\*\//g, "");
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

/** The contents of a layer, or undefined when its folder doesn't exist. */
export function readLayer(layer: Layer): LayerContents | undefined {
  if (!existsSync(layer.dir) || !statSync(layer.dir).isDirectory()) return undefined;
  const files: LayerContents["files"] = [];
  const pieces: LayerContents["pieces"] = [];
  const styles: LayerContents["styles"] = [];
  for (const file of readdirSync(layer.dir).sort()) {
    const path = layerFile(layer, file);
    if (!path || file === "catalog.md" || /\.example\.[a-z]+$/.test(file)) continue;
    files.push({ file, path });
    if (extname(file) === ".css") styles.push({ file, path });
    if (!pieceFile.test(file)) continue;
    const { names, hasDefault } = exportsOf(readFileSync(path, "utf8"));
    const own = basename(file, ".jsx");
    pieces.push({ file, path, names, defaultName: hasDefault && !names.includes(own) ? own : undefined });
  }
  styles.sort((a, b) => Number(b.file === "tokens.css") - Number(a.file === "tokens.css") || a.file.localeCompare(b.file));
  return { layer, files, pieces, styles };
}

/** The layers that exist, furthest first. */
export function readLayers(layers: Layer[]): LayerContents[] {
  return layers.flatMap((layer) => readLayer(layer) ?? []);
}

/**
 * The module `varnick-kit/vN` is: Varnick's own index, then each layer's styles in order, then the pieces the layers add or replace. Where two layers have a piece of one name
 * the nearest wins, and what a layer exports beats Varnick's of the same name (an explicit export beats `export *`). A file named for a name wins over another file that also
 * exports it, then the first by name. `specifier` turns a real path into how the module imports it.
 */
export function mergedModule(base: string, layers: LayerContents[], specifier: (path: string) => string): string {
  const lines = ["// Generated by Scratch's kit (kit.ts): Varnick's version merged with the user's and the project's layers, the nearest winning.", `export * from ${JSON.stringify(base)};`];
  for (const { styles } of layers) for (const style of styles) lines.push(`import ${JSON.stringify(specifier(style.path))};`);
  const taken = new Set<string>();
  for (const { pieces } of [...layers].reverse()) {
    const exportsOfLayer = new Map<string, string>();
    for (const piece of pieces) {
      const own = basename(piece.file, ".jsx");
      const claim = (name: string, from: string) => {
        const holder = exportsOfLayer.get(name);
        if (!holder || (name === own && basename(holder, ".jsx") !== name)) exportsOfLayer.set(name, from);
      };
      for (const name of piece.names) claim(name, piece.file);
      if (piece.defaultName) claim(piece.defaultName, piece.file);
    }
    for (const piece of pieces) {
      const own = basename(piece.file, ".jsx");
      const items: string[] = [];
      for (const name of piece.names) if (exportsOfLayer.get(name) === piece.file && !taken.has(name)) items.push(name);
      if (piece.defaultName && exportsOfLayer.get(piece.defaultName) === piece.file && !taken.has(piece.defaultName)) items.push(`default as ${piece.defaultName}`);
      if (items.length) lines.push(`export { ${items.join(", ")} } from ${JSON.stringify(specifier(piece.path))}; // ${own}`);
    }
    for (const name of exportsOfLayer.keys()) taken.add(name);
  }
  return lines.join("\n") + "\n";
}

/** Varnick's stylesheet for a version with the layers' appended, furthest first, so a nearer layer's token or piece wins the cascade. Undefined when the version has none. */
export function mergedCss(kitDir: string, version: string, layers: LayerContents[]): string | undefined {
  const base = kitFile(kitDir, version, "kit.css");
  if (!base) return undefined;
  let css = readFileSync(base, "utf8");
  for (const { layer, styles } of layers) {
    for (const style of styles) css += `\n/* ${layer.name} kit: ${style.file} */\n${readFileSync(style.path, "utf8")}`;
  }
  return css;
}

/** A file a page asks the kit for by path: the nearest layer's, then the version's. */
function staticFile(kitDir: string, version: string, layers: Layer[], file: string): string | undefined {
  if (file === "kit.js") return kitFile(kitDir, version, file);
  for (const layer of [...layers].reverse()) {
    const found = layerFile(layer, file);
    if (found) return found;
  }
  return kitFile(kitDir, version, file);
}

const mergedPrefix = "\0varnick-kit-merged/";

export function kitPlugin(options: { kitDir: string; layers: Layer[] }): Plugin {
  const kitDir = realpathSync(options.kitDir);
  const layers = options.layers;
  // What each merged module last said, so a change to a layer that changes it is told from one that doesn't (a piece's edit is the browser's to hot-swap).
  const lastSource = new Map<string, string>();
  let allow: string[] = [];

  /** The layers that exist, with their real folders let into what Vite may read: a folder made after the server started, or a link, isn't in the list it began with. */
  const present = (): LayerContents[] => {
    const found = readLayers(layers);
    for (const { layer } of found) {
      const real = realpathSync(layer.dir);
      if (!allow.includes(real)) allow.push(real);
    }
    return found;
  };
  const generate = (version: string): string => mergedModule(kitFile(kitDir, version, "index.jsx") ?? "", present(), (path) => path);

  return {
    name: "scratch-kit",
    // Ahead of Vite's own resolver, so no installed package called `varnick-kit` can take the name.
    enforce: "pre",
    configResolved(config) {
      allow = config.server.fs.allow;
    },
    resolveId(source, importer) {
      // What the merged module imports are real paths, resolved as they stand.
      if (importer?.startsWith(mergedPrefix) && isAbsolute(source)) return source;
      const match = importName.exec(source);
      if (!match) return null;
      const [, version, file = "index.jsx"] = match;
      const found = kitFile(kitDir, version, file);
      if (found) return file === "index.jsx" ? mergedPrefix + version : found;
      const versions = kitVersions(kitDir);
      throw new Error(`Scratch's kit has no ${source}. Its versions: ${versions.join(", ") || "none"}; the newest is ${versions.at(-1)}.`);
    },
    load(id) {
      if (!id.startsWith(mergedPrefix)) return null;
      const source = generate(id.slice(mergedPrefix.length));
      lastSource.set(id.slice(mergedPrefix.length), source);
      return source;
    },
    configureServer(server) {
      // A layer is read where it is, outside the scratch root. Watching its folder tells a piece that comes or goes, and a folder made after the server started.
      server.watcher.add(layers.map((layer) => layer.dir));
      const inLayer = (file: string) => layers.some(({ dir }) => file === dir || file.startsWith(dir + sep));
      const changed = (file: string) => {
        if (!inLayer(file)) return;
        try {
          refresh(file);
        } catch (error) {
          // A file half-written, or gone between the event and the read: the next event says what it became. Never the server's end.
          server.config.logger.warn(`Scratch's kit: ${(error as Error).message}`);
        }
      };
      const refresh = (file: string) => {
        let reload = false;
        for (const [version, was] of lastSource) {
          const now = generate(version);
          if (now === was) continue;
          reload = true;
          const module = server.moduleGraph.getModuleById(mergedPrefix + version);
          if (module) server.moduleGraph.invalidateModule(module);
          lastSource.set(version, now);
        }
        // A layer's stylesheet reaches a plain page through the kit's stylesheet, which no module imports, so the browser takes it again only by a reload; a React page that imports
        // it is swapped by Vite as well, and reloaded here with the rest.
        if (extname(file) === ".css") reload = true;
        if (reload) server.ws.send({ type: "full-reload" });
      };
      for (const event of ["add", "change", "unlink", "addDir", "unlinkDir"] as const) server.watcher.on(event, changed);

      server.middlewares.use((req, res, next) => {
        const path = (req.url ?? "/").split("?")[0];
        if (!path.startsWith(kitPath) || (req.method !== "GET" && req.method !== "HEAD")) return next();
        const [version, ...rest] = path.slice(kitPath.length).split("/");
        let file: string | undefined;
        let body: string | Buffer | undefined;
        let type: string | undefined;
        try {
          const name = decodeURIComponent(rest.join("/"));
          if (name === "kit.css") {
            body = mergedCss(kitDir, version, present());
            type = served[".css"];
          } else {
            file = staticFile(kitDir, version, layers, name);
            type = file && served[extname(file)];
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
