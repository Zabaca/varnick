// Freezes a Scratch page: a copy that later changes to the kit don't touch (the skill says when; kit.md says what the kit is). Run by Claude with bun:
//   bun freeze.ts <page.html | folder>
// A plain page (it links the kit's stylesheet and script) becomes one file, `<name>.frozen.html`, with the kit and the page's own local stylesheets, scripts and pictures inlined.
// What it could not take in (a module script, a file that is missing, a link to another page) stays as written and is listed as a warning: the file then needs those beside it.
// A React page (it imports `varnick-kit/vN`) is a folder: its files are copied to `<folder>/frozen/`, with the kit's version beside them and the name resolved to the copy.
// What is frozen is the merged kit: Varnick's version with the user's (~/.varnick/kit) and the project's (<project>/.varnick/kit) layers over it, nearest winning, as Scratch's
// server serves it (kit.ts), so later changes to any layer don't touch the copy. The page it was made from is not touched.
// The kit is read from the folder beside this skill; `kitDir` and `layers` are for tests (the command finds the layers from the page's path and the home folder).
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, extname, join, relative } from "node:path";
import { defaultKitDir, filesNamedBy, galleryFiles, kitVersions, layerFile, layersFor, mergedCss, mergedModule, projectOf, readLayers, type Layer, type LayerContents } from "../kit.ts";

const textFiles = new Set([".html", ".htm", ".js", ".jsx", ".mjs", ".ts", ".tsx", ".css"]);
const skippedNames = new Set(["node_modules", ".vite.log", ".DS_Store"]);
const pictures: Record<string, string> = { ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".gif": "image/gif", ".webp": "image/webp", ".svg": "image/svg+xml", ".avif": "image/avif" };
// What a layer's stylesheet may name with url() and a frozen page takes in as data.
const fonts: Record<string, string> = { ".woff2": "font/woff2", ".woff": "font/woff", ".ttf": "font/ttf", ".otf": "font/otf" };
// `varnick-kit/v1`, `varnick-kit/v1/varnick` (Varnick's own index) and `varnick-kit/v1/charts.jsx`, as a React page imports them; `/__varnick/kit/v1/kit.css`, as a plain page links them.
const byName = /varnick-kit\/(v\d+)(\/[A-Za-z0-9_./-]+)?/g;
const byPath = /\/__varnick\/kit\/(v\d+)\/([A-Za-z0-9_.-]+)/g;
const kitLink = /<link\b[^>]*\bhref=["']\/__varnick\/kit\/(v\d+)\/kit\.css["'][^>]*>/g;
const kitScript = /<script\b[^>]*\bsrc=["']\/__varnick\/kit\/(v\d+)\/kit\.js["'][^>]*>\s*<\/script>/g;

const galleryOnly = new Set<string>(Object.values(galleryFiles));
// A frozen page can't be marked up: kit.js reads this flag, which makes the markup layer inert in every frozen copy.
const inert = (js: string) => `window.__varnickKitFrozen = true;\n${js}`;
const markupHook = /\sdata-kit-markup(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>"']+))?/gi;

function needVersion(kitDir: string, version: string) {
  if (!kitVersions(kitDir).includes(version)) throw new Error(`The kit has no version ${version}, so this page can't be frozen against it.`);
  for (const name of readdirSync(join(kitDir, version))) {
    if (statSync(join(kitDir, version, name)).isDirectory()) throw new Error(`The kit's ${version} has a folder, ${name}, which a frozen page would not carry.`);
  }
}

/** Freezes `target` and returns the path of what it made, and what a plain page still needs beside it. `layers`, furthest first, are the kit's layers above Varnick's: none by default. */
export function freeze(options: { target: string; kitDir?: string; layers?: Layer[] }): { path: string; warnings: string[] } {
  const kitDir = options.kitDir ?? defaultKitDir();
  const layers = readLayers(options.layers ?? []);
  const target = realpathSync(options.target);
  return statSync(target).isDirectory() ? { path: freezeFolder(target, kitDir, layers), warnings: [] } : freezeFile(target, kitDir, layers);
}

// A reference that names a file beside the page: not a fragment, an address with a scheme (https:, data:, mailto:) or a kit path, which freezing resolves.
const isLocal = (ref: string) => !/^(#|[a-z][a-z0-9+.-]*:|\/\/|\/__varnick\/kit\/)/i.test(ref);
const hasUrl = (css: string) => /url\(\s*(?!["']?(?:data:|https?:|#))/i.test(css);
const escapeEnd = (code: string) => code.replace(/<\/(script|style)/gi, "<\\/$1");

function freezeFile(file: string, kitDir: string, layers: LayerContents[]): { path: string; warnings: string[] } {
  // The hook comes off the page's tags: a frozen page can't be marked, since a Send from it reaches nothing.
  const html = readFileSync(file, "utf8").replace(/<[a-z][^>]*>/gi, (tag) => tag.replace(markupHook, ""));
  if (/varnick-kit\//.test(html)) throw new Error(`${basename(file)} imports the kit by name, so it is a React page: freeze its folder instead.`);
  const here = dirname(file);

  const local = (ref: string): string | undefined => {
    const path = join(here, ref.split(/[?#]/)[0]);
    return isLocal(ref) && !ref.startsWith("/") && existsSync(path) && statSync(path).isFile() ? path : undefined;
  };

  const versions = new Set<string>();
  const inlineKit = (text: string, pattern: RegExp, wrap: (code: string) => string, read: (version: string) => string) =>
    text.replace(pattern, (_whole, version: string) => {
      needVersion(kitDir, version);
      versions.add(version);
      return wrap(escapeEnd(read(version)));
    });
  // The stylesheet is Varnick's with the layers' appended, as the server serves it, and the fonts and pictures its layers' styles name are taken in as data.
  const warnings = new Set<string>();
  const inlineFile = (layer: Layer, name: string) => {
    const path = layerFile(layer, name);
    const type = path && { ...pictures, ...fonts }[extname(path).toLowerCase()];
    if (path && type) return `data:${type};base64,${readFileSync(path).toString("base64")}`;
    warnings.add(`the ${layer.name} kit's styles name ${name}, which a frozen page doesn't carry`);
    return undefined;
  };
  let frozen = inlineKit(html, kitLink, (css) => `<style>\n${css}</style>`, (version) => mergedCss(kitDir, version, layers, inlineFile) ?? "");
  const scripts: string[] = [];
  frozen = inlineKit(frozen, kitScript, (js) => (scripts.push(js), `<script>\n${js}</script>`), (version) => inert(readFileSync(join(kitDir, version, "kit.js"), "utf8")));
  if (!versions.size) throw new Error(`${basename(file)} uses nothing from the kit, so there is nothing to freeze. (A page whose script files import the kit is frozen by its folder.)`);
  // The kit's own script names the stylesheet it loads, which is no reference of the page's.
  if (/\/__varnick\/kit\//.test(scripts.reduce((text, js) => text.replace(js, ""), frozen))) throw new Error(`${basename(file)} reaches the kit by a path other than its stylesheet and script, so freeze its folder instead.`);

  // The page's own stylesheets.
  frozen = frozen.replace(/<link\b(?=[^>]*\brel=["']stylesheet["'])[^>]*\bhref=["']([^"']+)["'][^>]*>/gi, (tag, ref: string) => {
    const path = local(ref);
    if (!path) return tag;
    const css = readFileSync(path, "utf8");
    if (hasUrl(css)) warnings.add(`${ref} names files with url(), which stay beside the page`);
    return `<style>\n${escapeEnd(css)}</style>`;
  });
  // Its own classic scripts. A deferred one runs after the page is parsed, so it goes to the end of the body; a module script imports other files and stays.
  const deferred: string[] = [];
  frozen = frozen.replace(/<script\b([^>]*)\bsrc=["']([^"']+)["']([^>]*)>\s*<\/script>/gi, (tag, before: string, ref: string, after: string) => {
    const path = local(ref);
    if (!path || /\btype=["']module["']/i.test(before + after)) return tag;
    const inline = `<script>\n${escapeEnd(readFileSync(path, "utf8"))}</script>`;
    if (!/\bdefer\b/i.test(before + after)) return inline;
    deferred.push(inline);
    return "";
  });
  if (deferred.length) frozen = /<\/body>/i.test(frozen) ? frozen.replace(/<\/body>/i, () => `${deferred.join("\n")}\n</body>`) : frozen + deferred.join("\n");
  // Its pictures.
  frozen = frozen.replace(/(<img\b[^>]*\bsrc=["'])([^"']+)(["'][^>]*>)/gi, (tag, head: string, ref: string, tail: string) => {
    const path = local(ref);
    const type = path && pictures[extname(path).toLowerCase()];
    if (!path || !type) return tag;
    return `${head}data:${type};base64,${readFileSync(path).toString("base64")}${tail}`;
  });

  // What still names a file beside the page, by tag. One reference two tags use (a picture and a link to it) is taken in by one and stays in the other, and the warning is for the
  // tag that stays. Only the tags are read, not the code between a script's or a style's.
  for (const tag of frozen.replace(/(<(script|style)\b[^>]*>)[\s\S]*?(<\/\2>)/gi, "$1$3").matchAll(/<([a-z][a-z0-9]*)\b[^>]*>/gi)) {
    for (const m of tag[0].matchAll(/\b(?:src|href|poster)=["']([^"']+)["']/gi)) if (isLocal(m[1])) warnings.add(`${m[1]} stays a link to a file beside the page, in <${tag[1].toLowerCase()}>`);
  }
  const path = join(here, `${basename(file, extname(file))}.frozen${extname(file)}`);
  writeFileSync(path, frozen);
  return { path, warnings: [...warnings] };
}

/** A file of the frozen folder: its text, rewritten, or a file to copy as it is. */
type Planned = { path: string; text: string } | { path: string; source: string };

function freezeFolder(folder: string, kitDir: string, layers: LayerContents[]): string {
  const to = join(folder, "frozen");
  const versions = new Set<string>();
  const plan: Planned[] = [];
  // Layers that hold something a page uses are merged over the version; with none, the version is copied as it is.
  const merged = layers.filter((l) => l.pieces.length || l.styles.length);
  // The copy sits in `kit/<version>/` and `kit/<layer>/` beside the page's files, so a name or a path becomes a path from this file to it. Varnick's own index is `index.varnick.jsx`
  // under a merged one.
  const rewrite = (text: string, rel: string) => {
    const toCopy = (version: string, file: string) => {
      versions.add(version);
      const from = relative(dirname(rel), join("kit", version, file === "varnick" ? (merged.length ? "index.varnick.jsx" : "index.jsx") : file));
      return from.startsWith(".") ? from : `./${from}`;
    };
    return text
      .replace(byName, (_whole, version: string, file?: string) => toCopy(version, file ? file.slice(1) : "index.jsx"))
      .replace(byPath, (_whole, version: string, file: string) => toCopy(version, file));
  };
  const planFile = (rel: string, source: string) => plan.push(textFiles.has(extname(rel)) ? { path: rel, text: rewrite(readFileSync(source, "utf8"), rel) } : { path: rel, source });
  const walk = (dir: string) => {
    for (const name of readdirSync(dir)) {
      const path = join(dir, name);
      // An earlier round of marks is no part of the page.
      if (skippedNames.has(name) || path === to || (dir === folder && name === "marks")) continue;
      if (statSync(path).isDirectory()) walk(path);
      else planFile(relative(folder, path), path);
    }
  };
  walk(folder);
  if (!versions.size) throw new Error(`${basename(folder)} uses nothing from the kit, so there is nothing to freeze.`);
  // The layers' files, which the page's pieces and styles come from, beside the kit's version. A piece of theirs may import the kit by name too.
  for (const { layer, files } of merged) for (const { file, path } of files) planFile(join("kit", layer.name, file), path);
  for (const version of versions) needVersion(kitDir, version);

  rmSync(to, { recursive: true, force: true });
  for (const item of plan) {
    const dest = join(to, item.path);
    mkdirSync(dirname(dest), { recursive: true });
    if ("text" in item) writeFileSync(dest, item.text);
    else copyFileSync(item.source, dest);
  }
  const copyOf = new Map(merged.flatMap(({ layer, files }) => files.map(({ path, file }) => [path, `../${layer.name}/${file}`] as const)));
  for (const version of versions) {
    mkdirSync(join(to, "kit", version), { recursive: true });
    // Not the gallery's files, which no page imports, nor the files kit.js loads by path (the markup layer's stylesheet), which a frozen page never loads.
    const script = join(kitDir, version, "kit.js");
    const loaded = existsSync(script) ? filesNamedBy(readFileSync(script, "utf8")) : [];
    for (const name of readdirSync(join(kitDir, version))) {
      if (galleryOnly.has(name) || loaded.includes(name)) continue;
      const dest = join(to, "kit", version, name === "index.jsx" && merged.length ? "index.varnick.jsx" : name);
      if (name === "kit.js") writeFileSync(dest, inert(readFileSync(join(kitDir, version, name), "utf8")));
      else copyFileSync(join(kitDir, version, name), dest);
    }
    // With layers over it the version's index is the merged module, importing Varnick's own beside it and the layers' copies.
    if (merged.length) writeFileSync(join(to, "kit", version, "index.jsx"), mergedModule("./index.varnick.jsx", merged, (path) => copyOf.get(path) ?? path));
  }
  return to;
}

if (import.meta.main) {
  if (process.argv.length !== 3) {
    console.error("usage: bun freeze.ts <page.html | folder>");
    process.exit(2);
  }
  try {
    const project = projectOf(realpathSync(process.argv[2]));
    const { path, warnings } = freeze({ target: process.argv[2], layers: layersFor({ project }) });
    for (const warning of warnings) console.error(`warning: ${warning}`);
    console.log(path);
  } catch (error) {
    console.error(`error: ${(error as Error).message}`);
    process.exit(1);
  }
}
