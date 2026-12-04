// Freezes a Scratch page: a copy that later changes to the kit don't touch (the skill says when; kit.md says what the kit is). Run by Claude with bun:
//   bun freeze.ts <page.html | folder>
// A plain page (it links the kit's stylesheet and script) becomes one file, `<name>.frozen.html`, with the kit and the page's own local stylesheets, scripts and pictures inlined.
// What it could not take in (a module script, a file that is missing, a link to another page) stays as written and is listed as a warning: the file then needs those beside it.
// A React page (it imports `varnick-kit/vN`) is a folder: its files are copied to `<folder>/frozen/`, with the kit's version beside them and the name resolved to the copy.
// The page it was made from is not touched. The kit is read from the folder beside this skill; `kitDir` is for tests.
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, extname, join, relative } from "node:path";
import { kitVersions } from "../kit.ts";

const textFiles = new Set([".html", ".htm", ".js", ".jsx", ".mjs", ".ts", ".tsx", ".css"]);
const skippedNames = new Set(["node_modules", ".vite.log", ".DS_Store"]);
const pictures: Record<string, string> = { ".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".gif": "image/gif", ".webp": "image/webp", ".svg": "image/svg+xml", ".avif": "image/avif" };
// `varnick-kit/v1` and `varnick-kit/v1/charts.jsx`, as a React page imports them; `/__varnick/kit/v1/kit.css`, as a plain page links them.
const byName = /varnick-kit\/(v\d+)(\/[A-Za-z0-9_./-]+)?/g;
const byPath = /\/__varnick\/kit\/(v\d+)\/([A-Za-z0-9_.-]+)/g;
const kitLink = /<link\b[^>]*\bhref=["']\/__varnick\/kit\/(v\d+)\/kit\.css["'][^>]*>/g;
const kitScript = /<script\b[^>]*\bsrc=["']\/__varnick\/kit\/(v\d+)\/kit\.js["'][^>]*>\s*<\/script>/g;

const defaultKit = () => join(realpathSync(import.meta.dirname), "..", "kit");

function needVersion(kitDir: string, version: string) {
  if (!kitVersions(kitDir).includes(version)) throw new Error(`The kit has no version ${version}, so this page can't be frozen against it.`);
  for (const name of readdirSync(join(kitDir, version))) {
    if (statSync(join(kitDir, version, name)).isDirectory()) throw new Error(`The kit's ${version} has a folder, ${name}, which a frozen page would not carry.`);
  }
}

/** Freezes `target` and returns the path of what it made, and what a plain page still needs beside it. */
export function freeze(options: { target: string; kitDir?: string }): { path: string; warnings: string[] } {
  const kitDir = options.kitDir ?? defaultKit();
  const target = realpathSync(options.target);
  return statSync(target).isDirectory() ? { path: freezeFolder(target, kitDir), warnings: [] } : freezeFile(target, kitDir);
}

// A reference that names a file beside the page: not a fragment, an address with a scheme (https:, data:, mailto:) or a kit path, which freezing resolves.
const isLocal = (ref: string) => !/^(#|[a-z][a-z0-9+.-]*:|\/\/|\/__varnick\/kit\/)/i.test(ref);
const escapeEnd = (code: string) => code.replace(/<\/(script|style)/gi, "<\\/$1");

function freezeFile(file: string, kitDir: string): { path: string; warnings: string[] } {
  const html = readFileSync(file, "utf8");
  if (/varnick-kit\//.test(html)) throw new Error(`${basename(file)} imports the kit by name, so it is a React page: freeze its folder instead.`);
  const here = dirname(file);

  // Every file the page names, and the ones left when everything that can be taken in has been.
  const unresolved = new Set<string>();
  for (const tag of html.matchAll(/<[a-z][^>]*>/gi)) {
    for (const m of tag[0].matchAll(/\b(?:src|href|poster)=["']([^"']+)["']/gi)) if (isLocal(m[1])) unresolved.add(m[1]);
  }
  const local = (ref: string): string | undefined => {
    const path = join(here, ref.split(/[?#]/)[0]);
    return isLocal(ref) && !ref.startsWith("/") && existsSync(path) && statSync(path).isFile() ? path : undefined;
  };

  const versions = new Set<string>();
  const inlineKit = (text: string, pattern: RegExp, name: string, wrap: (code: string) => string) =>
    text.replace(pattern, (_whole, version: string) => {
      needVersion(kitDir, version);
      versions.add(version);
      return wrap(escapeEnd(readFileSync(join(kitDir, version, name), "utf8")));
    });
  let frozen = inlineKit(html, kitLink, "kit.css", (css) => `<style>\n${css}</style>`);
  frozen = inlineKit(frozen, kitScript, "kit.js", (js) => `<script>\n${js}</script>`);
  if (!versions.size) throw new Error(`${basename(file)} uses nothing from the kit, so there is nothing to freeze. (A page whose script files import the kit is frozen by its folder.)`);
  if (/\/__varnick\/kit\//.test(frozen)) throw new Error(`${basename(file)} reaches the kit by a path other than its stylesheet and script, so freeze its folder instead.`);

  const warnings: string[] = [];
  // The page's own stylesheets.
  frozen = frozen.replace(/<link\b(?=[^>]*\brel=["']stylesheet["'])[^>]*\bhref=["']([^"']+)["'][^>]*>/gi, (tag, ref: string) => {
    const path = local(ref);
    if (!path) return tag;
    unresolved.delete(ref);
    const css = readFileSync(path, "utf8");
    if (/url\(\s*(?!["']?(?:data:|https?:|#))/i.test(css)) warnings.push(`${ref} names files with url(), which stay beside the page`);
    return `<style>\n${escapeEnd(css)}</style>`;
  });
  // Its own classic scripts. A deferred one runs after the page is parsed, so it goes to the end of the body; a module script imports other files and stays.
  const deferred: string[] = [];
  frozen = frozen.replace(/<script\b([^>]*)\bsrc=["']([^"']+)["']([^>]*)>\s*<\/script>/gi, (tag, before: string, ref: string, after: string) => {
    const path = local(ref);
    if (!path || /\btype=["']module["']/i.test(before + after)) return tag;
    unresolved.delete(ref);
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
    unresolved.delete(ref);
    return `${head}data:${type};base64,${readFileSync(path).toString("base64")}${tail}`;
  });

  for (const ref of unresolved) warnings.push(`${ref} stays a link to a file beside the page`);
  const path = join(here, `${basename(file, extname(file))}.frozen${extname(file)}`);
  writeFileSync(path, frozen);
  return { path, warnings };
}

type Planned = { path: string; text: string | null };

function freezeFolder(folder: string, kitDir: string): string {
  const to = join(folder, "frozen");
  const versions = new Set<string>();
  const plan: Planned[] = [];
  const walk = (dir: string) => {
    for (const name of readdirSync(dir)) {
      const path = join(dir, name);
      if (skippedNames.has(name) || path === to) continue;
      if (statSync(path).isDirectory()) {
        walk(path);
        continue;
      }
      const rel = relative(folder, path);
      if (!textFiles.has(extname(name))) {
        plan.push({ path: rel, text: null });
        continue;
      }
      // The copy sits in `kit/<version>/` beside the page's files, so a name or a path becomes a path from this file to it.
      const toCopy = (version: string, file: string) => {
        versions.add(version);
        const from = relative(dirname(rel), join("kit", version, file));
        return from.startsWith(".") ? from : `./${from}`;
      };
      const text = readFileSync(path, "utf8")
        .replace(byName, (_whole, version: string, file?: string) => toCopy(version, file ? file.slice(1) : "index.jsx"))
        .replace(byPath, (_whole, version: string, file: string) => toCopy(version, file));
      plan.push({ path: rel, text });
    }
  };
  walk(folder);
  if (!versions.size) throw new Error(`${basename(folder)} uses nothing from the kit, so there is nothing to freeze.`);
  for (const version of versions) needVersion(kitDir, version);

  rmSync(to, { recursive: true, force: true });
  for (const { path, text } of plan) {
    const dest = join(to, path);
    mkdirSync(dirname(dest), { recursive: true });
    if (text === null) copyFileSync(join(folder, path), dest);
    else writeFileSync(dest, text);
  }
  for (const version of versions) {
    mkdirSync(join(to, "kit", version), { recursive: true });
    for (const name of readdirSync(join(kitDir, version))) copyFileSync(join(kitDir, version, name), join(to, "kit", version, name));
  }
  return to;
}

if (import.meta.main) {
  if (process.argv.length !== 3) {
    console.error("usage: bun freeze.ts <page.html | folder>");
    process.exit(2);
  }
  try {
    const { path, warnings } = freeze({ target: process.argv[2] });
    for (const warning of warnings) console.error(`warning: ${warning}`);
    console.log(path);
  } catch (error) {
    console.error(`error: ${(error as Error).message}`);
    process.exit(1);
  }
}
