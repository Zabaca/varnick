// Freezes a Scratch page: a copy that later changes to the kit don't touch (the skill says when; kit.md says what the kit is). Run by Claude with bun:
//   bun freeze.ts <page.html | folder> [--out <path>]
// A plain page (it links the kit's stylesheet and script) becomes one file, `<name>.frozen.html`, with both inlined, that needs nothing else: commit it or send it.
// A React page (it imports `varnick-kit/vN`) is a folder: its files are copied to `<folder>/frozen/`, with the kit's version beside them and the name resolved to the copy.
// The page it was made from is not touched. The kit is read from the folder beside this skill; `kitDir` is for tests.
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, extname, join, relative } from "node:path";

const textFiles = new Set([".html", ".htm", ".js", ".jsx", ".mjs", ".ts", ".tsx", ".css"]);
const skippedNames = new Set(["node_modules", ".vite.log", ".DS_Store"]);
// `varnick-kit/v1` and `varnick-kit/v1/charts.jsx`, as a React page imports them; `/__varnick/kit/v1/kit.css`, as a plain page links them.
const byName = /varnick-kit\/(v\d+)(\/[A-Za-z0-9_./-]+)?/g;
const byPath = /\/__varnick\/kit\/(v\d+)\/([A-Za-z0-9_.-]+)/g;
const link = /<link\b[^>]*\bhref=["']\/__varnick\/kit\/(v\d+)\/kit\.css["'][^>]*>/g;
const script = /<script\b[^>]*\bsrc=["']\/__varnick\/kit\/(v\d+)\/kit\.js["'][^>]*>\s*<\/script>/g;

const defaultKit = () => join(realpathSync(import.meta.dirname), "..", "kit");

function needVersion(kitDir: string, version: string) {
  if (!existsSync(join(kitDir, version))) throw new Error(`The kit has no version ${version}, so this page can't be frozen against it.`);
}

/** Freezes `target` and returns the path of what it made. */
export function freeze(options: { target: string; kitDir?: string; out?: string }): string {
  const kitDir = options.kitDir ?? defaultKit();
  const target = realpathSync(options.target);
  return statSync(target).isDirectory() ? freezeFolder(target, kitDir, options.out) : freezeFile(target, kitDir, options.out);
}

function freezeFile(file: string, kitDir: string, out?: string): string {
  const html = readFileSync(file, "utf8");
  if (/varnick-kit\//.test(html)) throw new Error(`${basename(file)} imports the kit by name, so it is a React page: freeze its folder instead.`);
  const versions = new Set<string>();
  const inline = (text: string, pattern: RegExp, name: string, wrap: (code: string) => string) =>
    text.replace(pattern, (_whole, version: string) => {
      needVersion(kitDir, version);
      versions.add(version);
      // A closing tag inside the code would end the element the code is inlined in.
      return wrap(readFileSync(join(kitDir, version, name), "utf8").replace(/<\/(script|style)/gi, "<\\/$1"));
    });
  let frozen = inline(html, link, "kit.css", (css) => `<style>\n${css}</style>`);
  frozen = inline(frozen, script, "kit.js", (js) => `<script>\n${js}</script>`);
  if (!versions.size) throw new Error(`${basename(file)} uses nothing from the kit, so there is nothing to freeze. (A page whose script files import the kit is frozen by its folder.)`);
  if (/\/__varnick\/kit\//.test(frozen)) throw new Error(`${basename(file)} reaches the kit by a path other than its stylesheet and script, so freeze its folder instead.`);
  const to = out ?? join(dirname(file), `${basename(file, extname(file))}.frozen${extname(file)}`);
  writeFileSync(to, frozen);
  return to;
}

type Planned = { path: string; text: string | null };

function freezeFolder(folder: string, kitDir: string, out?: string): string {
  const defaultOut = join(folder, "frozen");
  const to = out ?? defaultOut;
  if (existsSync(to) && to !== defaultOut) throw new Error(`${to} exists. Freeze to a path that doesn't, or leave out --out.`);

  const versions = new Set<string>();
  const plan: Planned[] = [];
  const walk = (dir: string) => {
    for (const name of readdirSync(dir)) {
      const path = join(dir, name);
      if (skippedNames.has(name) || path === to || path === defaultOut) continue;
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
    for (const name of readdirSync(join(kitDir, version))) {
      mkdirSync(join(to, "kit", version), { recursive: true });
      copyFileSync(join(kitDir, version, name), join(to, "kit", version, name));
    }
  }
  return to;
}

if (import.meta.main) {
  const args = process.argv.slice(2);
  const outAt = args.indexOf("--out");
  const out = outAt >= 0 ? args.splice(outAt, 2)[1] : undefined;
  if (args.length !== 1 || (outAt >= 0 && !out)) {
    console.error("usage: bun freeze.ts <page.html | folder> [--out <path>]");
    process.exit(2);
  }
  try {
    console.log(freeze({ target: args[0], out }));
  } catch (error) {
    console.error(`error: ${(error as Error).message}`);
    process.exit(1);
  }
}
