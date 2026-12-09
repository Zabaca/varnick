// make check-kit: Varnick's kit (apps/scratch/kit) is add-only by version. A version records what a page may use (the pieces and their props, the classes, the tokens, the
// hooks kit.js reads, the files it loads by path) in kit/exports.json, and this check fails when the kit has lost or renamed any of it, when it has something the record lacks (record it:
// `bun scripts/check-kit.ts --record`), when a version has no record or a record has no version, when a piece is missing from the catalog or from the gallery (gallery.json lists
// each export once, in the words kit.md has for it, and examples.jsx has an example for each entry), when kit.md leaves out a class a plain page writes, and when a colour can't be read in one of the themes. Offline.
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { stripComments } from "../apps/scratch/gallery.ts";
import { galleryFiles, kitVersions } from "../apps/scratch/kit.ts";

type Surface = { exports: Record<string, string[]>; classes: string[]; tokens: string[]; hooks: string[]; files: string[] };

const recordFile = "exports.json";
const unique = (items: Iterable<string>) => [...new Set(items)].sort();

/** The text between the parenthesis that opens at `open` and the one that closes it, brackets and strings inside counted: a default value may call a function. */
function parametersAt(source: string, open: number): string {
  let depth = 0;
  let quote = "";
  for (let i = open; i < source.length; i++) {
    const ch = source[i];
    if (quote) {
      if (ch === "\\") i++;
      else if (ch === quote) quote = "";
    } else if (ch === '"' || ch === "'" || ch === "`") quote = ch;
    else if ("({[".includes(ch)) depth++;
    else if (")}]".includes(ch) && --depth === 0) return source.slice(open + 1, i);
  }
  return "";
}

/** The identifiers of a destructured first parameter, `{ a, b = f(1), ...rest }`, or none when the function takes no such object. */
function propsOf(parameters: string): string[] {
  const open = parameters.indexOf("{");
  if (open < 0) return [];
  const inside = parametersAt(parameters, open).trim();
  const parts: string[] = [];
  let part = "";
  let depth = 0;
  let quote = "";
  for (let i = 0; i < inside.length; i++) {
    const ch = inside[i];
    if (quote) {
      if (ch === "\\") part += inside[i++];
      else if (ch === quote) quote = "";
    } else if (ch === '"' || ch === "'" || ch === "`") quote = ch;
    else if ("({[".includes(ch)) depth++;
    else if (")}]".includes(ch)) depth--;
    if (ch === "," && depth === 0 && !quote) {
      parts.push(part);
      part = "";
    } else part += ch;
  }
  parts.push(part);
  return parts
    .map((p) => p.trim())
    .filter((p) => p && !p.startsWith("..."))
    .map((p) => /^[A-Za-z_$][\w$]*/.exec(p)?.[0] ?? "")
    .filter(Boolean);
}

/** What a module exports: functions and constants with their props, and what `export * from "./x"` brings. */
function exportsOf(file: string, found: Record<string, string[]> = {}): Record<string, string[]> {
  const source = readFileSync(file, "utf8");
  for (const m of source.matchAll(/^export function (\w+)\s*\(/gm)) found[m[1]] = propsOf(parametersAt(source, m.index + m[0].length - 1));
  for (const m of source.matchAll(/^export const (\w+)\s*=\s*(\()?/gm)) found[m[1]] = m[2] ? propsOf(parametersAt(source, m.index + m[0].length - 1)) : [];
  for (const m of source.matchAll(/^export \* from "(\.[^"]+)"/gm)) exportsOf(join(dirname(file), m[1]), found);
  return found;
}

/** The files of a version that kit.js loads by path (the markup layer's stylesheet): a page's script fetches them, so a version that loses one breaks its pages. */
const filesNamedBy = (script: string) => unique(script.matchAll(/\/__varnick\/kit\/v\d+\/([A-Za-z0-9_.-]+)/g).map((m) => m[1]));

export function surfaceOf(versionDir: string): Surface {
  const css = stripComments(readFileSync(join(versionDir, "kit.css"), "utf8"));
  const script = readFileSync(join(versionDir, "kit.js"), "utf8");
  const pieces = exportsOf(join(versionDir, "index.jsx"));
  const files = filesNamedBy(script);
  // The classes of kit.css, and of any other stylesheet kit.js loads: a page may style or hide the layer by them.
  const sheets = [css, ...files.filter((f) => f.endsWith(".css") && f !== "kit.css" && existsSync(join(versionDir, f))).map((f) => stripComments(readFileSync(join(versionDir, f), "utf8")))];
  return {
    exports: Object.fromEntries(Object.entries(pieces).sort(([a], [b]) => a.localeCompare(b)).map(([name, props]) => [name, unique(props)])),
    classes: unique(sheets.flatMap((sheet) => [...sheet.matchAll(/\.(k-[a-z0-9-]+)/g)].map((m) => m[1]))),
    tokens: unique(css.matchAll(/(--[a-z0-9-]+)\s*:/g).map((m) => m[1])),
    hooks: unique(script.matchAll(/data-kit-[a-z]+/g).map((m) => m[0])),
    files,
  };
}

const readRecord = (kitDir: string): Record<string, Surface> =>
  existsSync(join(kitDir, recordFile)) ? JSON.parse(readFileSync(join(kitDir, recordFile), "utf8")) : {};

/** What the record says a page may use that the kit no longer has: a version folder, a piece, a prop, a class, a token, a hook. */
function droppedProblems(kitDir: string): string[] {
  const problems: string[] = [];
  const versions = kitVersions(kitDir);
  for (const [version, was] of Object.entries(readRecord(kitDir))) {
    if (!versions.includes(version)) {
      problems.push(`${version}: a version ships for good, and its folder is gone`);
      continue;
    }
    const now = surfaceOf(join(kitDir, version));
    const dropped = (what: string, before: string[], after: string[]) => {
      for (const item of before) if (!after.includes(item)) problems.push(`${version}: ${what} ${item} is gone or renamed, and a page may use it`);
    };
    for (const [name, props] of Object.entries(was.exports)) {
      if (!(name in now.exports)) problems.push(`${version}: the piece ${name} is gone or renamed, and a page may use it`);
      else dropped(`the prop of ${name}`, props, now.exports[name]);
    }
    dropped("the class", was.classes, now.classes);
    dropped("the token", was.tokens, now.tokens);
    dropped("the hook", was.hooks, now.hooks);
    dropped("the file", was.files ?? [], now.files);
  }
  return problems;
}

/** Writes what every version holds now as the record. It only adds: it refuses while anything the record has is gone, so a drop is never recorded away. */
export function recordKit(kitDir: string) {
  const gone = droppedProblems(kitDir);
  if (gone.length) throw new Error(`Not recorded, since a record that forgets what a page may use hides the loss:\n${gone.join("\n")}`);
  const record = Object.fromEntries(kitVersions(kitDir).map((v) => [v, surfaceOf(join(kitDir, v))]));
  writeFileSync(join(kitDir, recordFile), JSON.stringify(record, null, 2) + "\n");
}

// WCAG contrast of the tokens that are light-dark pairs of six-digit colours: text 4.5, graphics 3.
const luminance = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const ratio = (a: string, b: string) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
};
const readable: [string, string, number][] = [
  ["text", "bg", 4.5], ["text", "panel", 4.5], ["muted", "panel", 4.5], ["muted", "bg", 4.5],
  ["accent", "panel", 4.5], ["accent-fg", "accent", 4.5], ["warn", "panel", 4.5], ["danger", "panel", 4.5],
  ["s1", "panel", 3], ["s2", "panel", 3], ["s3", "panel", 3], ["s4", "panel", 3], ["s5", "panel", 3],
];

function contrastProblems(version: string, css: string): string[] {
  const pairs: Record<string, [string, string]> = {};
  for (const m of css.matchAll(/--([a-z0-9-]+):\s*light-dark\((#[0-9a-f]{6}),\s*(#[0-9a-f]{6})\)/gi)) pairs[m[1]] = [m[2], m[3]];
  // A token that is another's (`--s1: var(--accent)`) is that colour; one that points at nothing readable stays unread, and is said below.
  for (const m of css.matchAll(/--([a-z0-9-]+):\s*var\(--([a-z0-9-]+)\)\s*[;}]/gi)) if (pairs[m[2]]) pairs[m[1]] = pairs[m[2]];
  const problems: string[] = [];
  for (const [fg, bg, min] of readable) {
    for (const [i, theme] of ["light", "dark"].entries()) {
      if (!pairs[fg] || !pairs[bg]) {
        problems.push(`${version}: --${fg} or --${bg} is not a light-dark pair of colours, so its contrast can't be checked`);
        break;
      }
      const got = ratio(pairs[fg][i], pairs[bg][i]);
      if (got < min) problems.push(`${version}: --${fg} on --${bg} is ${got.toFixed(2)} in the ${theme} theme, and needs ${min}`);
    }
  }
  return problems;
}

/** What the gallery needs of a version: `gallery.json` names every export once (and nothing else) in the words `kit.md` has for it, and `examples.jsx` has an `<Name>Example` for each entry. */
function galleryProblems(version: string, versionDir: string, exported: string[], catalogText: string): string[] {
  const problems: string[] = [];
  const listFile = join(versionDir, galleryFiles.pieces);
  const examplesFile = join(versionDir, galleryFiles.examples);
  let list: { name?: unknown; names?: unknown; kind?: unknown; line?: unknown }[] = [];
  try {
    list = JSON.parse(readFileSync(listFile, "utf8"));
    if (!Array.isArray(list)) throw new Error("not a list");
  } catch (error) {
    return [`${version}: ${galleryFiles.pieces} is missing or unreadable (${(error as Error).message}); the gallery draws Varnick's pieces from it`];
  }
  const listed = new Map<string, string>();
  for (const entry of list) {
    const text = (value: unknown) => typeof value === "string" && value.trim().length > 0;
    if (!text(entry?.name) || !Array.isArray(entry.names) || !entry.names.length || !entry.names.every(text) || !text(entry.kind) || !text(entry.line)) {
      problems.push(`${version}: ${galleryFiles.pieces} has an entry without a name, names, kind and line: ${JSON.stringify(entry)}`);
      continue;
    }
    for (const name of entry.names as string[]) {
      if (listed.has(name)) problems.push(`${version}: ${galleryFiles.pieces} lists ${name} twice (${listed.get(name)} and ${entry.name})`);
      listed.set(name, String(entry.name));
    }
    if (!(entry.names as string[]).includes(String(entry.name))) problems.push(`${version}: ${galleryFiles.pieces}'s ${entry.name} does not list itself in names`);
  }
  for (const name of exported) if (!listed.has(name)) problems.push(`${version}: the piece ${name} is not in ${galleryFiles.pieces}, so the gallery does not show it`);
  for (const name of listed.keys()) if (!exported.includes(name)) problems.push(`${version}: ${galleryFiles.pieces} lists ${name}, which the kit does not export`);
  // The line the gallery shows beside a piece is the catalog's own words: kit.md's bullet that bolds the piece has them, so the two can't say different things.
  const squash = (text: string) => text.replace(/\s+/g, " ").trim().toLowerCase();
  const bullets = catalogText.split(/\r?\n/).map(squash);
  for (const entry of list) {
    if (typeof entry?.name !== "string" || typeof entry.line !== "string") continue;
    const own = bullets.filter((bullet) => bullet.includes(`**${entry.name.toLowerCase()}**`));
    if (!own.length) problems.push(`${version}: kit.md has no line that names ${entry.name} in bold, so ${galleryFiles.pieces}'s line for it has no counterpart`);
    else if (!own.some((bullet) => bullet.includes(squash(entry.line as string)))) problems.push(`${version}: ${galleryFiles.pieces}'s line for ${entry.name} ("${entry.line}") is not in kit.md's line for it; write the same words in both`);
  }
  const examples = existsSync(examplesFile) ? Object.keys(exportsOf(examplesFile)) : [];
  for (const entry of list) {
    if (typeof entry?.name === "string" && !examples.includes(`${entry.name}Example`)) problems.push(`${version}: ${galleryFiles.examples} has no ${entry.name}Example, so the gallery has no example of ${entry.name}`);
  }
  return problems;
}

/** One line for each problem; an empty list is a kit ready to ship. `catalog` is the skill's page that names every piece. */
export function checkKit(options: { kitDir: string; catalog: string }): string[] {
  const { kitDir, catalog } = options;
  const problems = droppedProblems(kitDir);
  const recorded = readRecord(kitDir);
  const catalogText = existsSync(catalog) ? readFileSync(catalog, "utf8") : "";

  for (const version of kitVersions(kitDir)) {
    const was = recorded[version];
    for (const name of readdirSync(join(kitDir, version))) {
      if (statSync(join(kitDir, version, name)).isDirectory()) problems.push(`${version}: has a folder, ${name}; its files sit directly in it, since nothing serves or freezes a nested one`);
    }
    if (!was) {
      problems.push(`${version}: has no record of what it exports; record it with \`bun scripts/check-kit.ts --record\``);
      continue;
    }
    const now = surfaceOf(join(kitDir, version));
    const added = [
      ...Object.keys(now.exports).filter((n) => !(n in was.exports)),
      ...Object.entries(now.exports).flatMap(([n, props]) => props.filter((p) => !was.exports[n]?.includes(p)).map((p) => `${n}'s prop ${p}`)),
      ...now.classes.filter((c) => !was.classes.includes(c)),
      ...now.tokens.filter((t) => !was.tokens.includes(t)),
      ...now.hooks.filter((h) => !was.hooks.includes(h)),
      ...now.files.filter((f) => !(was.files ?? []).includes(f)),
    ];
    if (added.length) problems.push(`${version}: has ${added.join(", ")} that the record lacks; record them with \`bun scripts/check-kit.ts --record\``);

    for (const name of Object.keys(now.exports)) {
      if (!new RegExp(`\\b${name}\\b`).test(catalogText)) problems.push(`${version}: the piece ${name} is not named in the catalog`);
    }
    // A plain page writes the classes by hand, so the catalog says each one, as a whole name (`k-card` is not `k-card-title`).
    for (const name of now.classes) {
      if (!new RegExp(`(?<![\\w-])${name}(?![\\w-])`).test(catalogText)) problems.push(`${version}: the class ${name} is not in the catalog; a plain page can't know to use it`);
    }

    for (const file of now.files) {
      if (!existsSync(join(kitDir, version, file))) problems.push(`${version}: kit.js loads ${file}, which the version does not have`);
    }

    problems.push(...galleryProblems(version, join(kitDir, version), Object.keys(now.exports), catalogText));

    const css = readFileSync(join(kitDir, version, "kit.css"), "utf8");
    problems.push(...contrastProblems(version, stripComments(css)));
    // Everything after the token block reads tokens: a colour written into a piece would not follow a layer that changes the token.
    const afterTokens = stripComments(css).replace(/^[\s\S]*?:root\s*\{[\s\S]*?\n\}/, "");
    for (const m of afterTokens.matchAll(/#[0-9a-fA-F]{3,8}\b|rgba?\((?!\s*0 0 0 \/)[^)]*\)/g)) {
      problems.push(`${version}: kit.css writes the colour ${m[0]} outside the tokens; a piece reads a token`);
    }
  }
  return problems;
}

if (import.meta.main) {
  const kitDir = join(import.meta.dirname, "../apps/scratch/kit");
  if (process.argv.includes("--record")) {
    try {
      recordKit(kitDir);
      console.log("check-kit: recorded", kitVersions(kitDir).join(", "));
    } catch (error) {
      console.error(`error: check-kit: ${(error as Error).message}`);
      process.exit(1);
    }
  } else {
    const problems = checkKit({ kitDir, catalog: join(import.meta.dirname, "../apps/scratch/skill/kit.md") });
    for (const problem of problems) console.error(`error: check-kit: ${problem}`);
    if (!problems.length) console.log(`check-kit: ${kitVersions(kitDir).join(", ")} ok`);
    process.exit(problems.length ? 1 : 0);
  }
}
