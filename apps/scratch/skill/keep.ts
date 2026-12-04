// Keeps a piece of a Scratch page in a layer of the kit (the skill says when: the user says keep, save or reuse). Run by Claude with bun:
//   bun keep.ts <user|project> <Name> --piece <Name.jsx> --example <example.jsx> --line "<what it is for>" [--css <file.css>] [--kind <Kind>] [--replace] [--shadow] [--project <folder>]
// It copies the piece, its example and its stylesheet into the layer's folder under the names kit.md says, writes the piece's line in the layer's catalog, and checks that the piece
// and its example can be loaded; when anything is wrong it puts the folder back as it was and says what. It never changes the page: Claude does that, and says in one line where the
// piece went (the summary printed here has what it needs). `user` is `~/.varnick/kit` for every project, `project` is `<project>/.varnick/kit`, committed with the project.
//
// A name is replaced only when told (`--replace`): the layer already has one. A name another layer has (Varnick's, or the user's when keeping to the project) is taken over only
// with `--shadow`, since the piece then replaces that one on every page the layer reaches.
import { existsSync, lstatSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join, resolve } from "node:path";
import { catalogEntries, withCatalogLine } from "../catalog.ts";
import { exportsOf, galleryLayer, kitVersions, layerFolderToWrite, layersFor, projectOf, readLayer, varnickPieces, type Layer } from "../kit.ts";

export type KeepOptions = {
  layer: Layer["name"];
  name: string;
  /** The piece's file and its example's, wherever Claude wrote them (the page's folder, usually). */
  piece: string;
  example: string;
  css?: string;
  line: string;
  kind?: string;
  replace?: boolean;
  shadow?: boolean;
  /** The project's folder: for the project's layer, and for what a kept name would replace there. */
  project?: string;
  home?: string;
  /** Varnick's kit folder, for the names it has. */
  kitDir?: string;
};

const namePattern = /^[A-Z][A-Za-z0-9]*$/;
// A piece, its example and its styles are a few hundred lines; a file past this is not one.
const sourceLimit = 512 * 1024;

const label = (name: Layer["name"] | "varnick") => (name === "user" ? "the user's kit" : name === "project" ? "this project's kit" : "Varnick's kit");
const defaultKit = () => join(realpathSync(import.meta.dirname), "..", "kit");

function sourceOf(path: string, what: string): string {
  let file: string;
  try {
    file = realpathSync(resolve(path));
  } catch {
    throw new Error(`The ${what} file ${path} is not there.`);
  }
  const stat = statSync(file);
  if (!stat.isFile() || stat.size > sourceLimit) throw new Error(`The ${what} ${path} is not a file of a sensible size.`);
  return readFileSync(file, "utf8");
}

/** The names Varnick's newest version has, and the files of a layer that export a name. */
const varnickNames = (kitDir: string): Set<string> => {
  const version = kitVersions(kitDir).at(-1);
  return new Set(version ? varnickPieces(kitDir, version).flatMap((piece) => piece.names) : []);
};

/** Keeps the piece and returns what to tell the user. Throws an Error that says what is wrong, with the folder as it was. */
export function keep(options: KeepOptions): { summary: string[]; files: string[]; replaces: string[] } {
  const { name } = options;
  if (!namePattern.test(name)) throw new Error(`${name} is not a name for a piece: it starts with a capital letter and has only letters and digits (Timeline, StatusPill).`);
  const line = options.line.replace(/\s+/g, " ").trim();
  if (!line) throw new Error("A piece needs a line saying what it is for (--line).");

  const project = options.project ?? projectOf(resolve(options.piece));
  if (options.layer === "project" && !project) throw new Error("No project to keep it in: pass --project <folder>, or write the piece in the page's folder under .varnick/scratch.");
  const layers = layersFor({ project, home: options.home ?? homedir() });
  const layer = layers.find((l) => l.name === options.layer)!;

  const pieceSource = sourceOf(options.piece, "piece");
  const exampleSource = sourceOf(options.example, "example");
  const cssSource = options.css ? sourceOf(options.css, "stylesheet") : undefined;
  const exported = exportsOf(pieceSource);
  if (!exported.names.includes(name) && !exported.hasDefault) throw new Error(`The piece must export ${name}: write \`export function ${name}(…)\` (the server reads the names from those lines).`);
  if (!exportsOf(exampleSource).hasDefault) throw new Error("The example must export a component by default: `export default function Example() { return <Timeline … />; }`, which draws the piece with made-up data.");

  const where = layerFolderToWrite(layer);
  if ("problem" in where) throw new Error(where.problem);
  const dir = where.dir;
  const existing = readLayer(layer, { installed: () => false });

  // What the layer already has under this name: a file, a name a piece exports, a catalog line.
  const files = readdirSync(dir);
  const catalogText = files.includes("catalog.md") ? readFileSync(join(dir, "catalog.md"), "utf8") : "";
  const has =
    files.includes(`${name}.jsx`) ||
    !!existing?.pieces.some((p) => p.names.includes(name) || p.defaultName === name) ||
    catalogEntries(catalogText).some((e) => e.name === name);
  // This Mac's disk reads names in any case, so `timeline.jsx` and `Timeline.jsx` are one file there and two in git.
  const clash = files.find((f) => [".jsx", ".example.jsx", ...(cssSource === undefined ? [] : [".css"])].some((ext) => f.toLowerCase() === name.toLowerCase() + ext && f !== name + ext));
  if (clash) throw new Error(`${label(layer.name)} has ${clash}, which is ${name} in another case, so use another name.`);
  if (has && !options.replace) {
    throw new Error(`${label(layer.name)} already has a ${name}. Replace it only if the user said to (--replace); otherwise keep this piece under another name.`);
  }

  // What a nearer or equal piece of a name further out this would take over.
  const replaces: string[] = [];
  for (const other of layer.name === "project" ? layers.filter((l) => l.name === "user") : []) {
    const found = readLayer(other, { installed: () => false });
    if (found?.pieces.some((p) => p.names.includes(name) || p.defaultName === name)) replaces.push(label(other.name));
  }
  if (varnickNames(options.kitDir ?? defaultKit()).has(name)) replaces.push(label("varnick"));
  if (replaces.length && !options.shadow) {
    const reach = layer.name === "user" ? "on every page in every project" : "on every page of this project";
    throw new Error(`${name} is a name ${replaces.join(" and ")} already has, so this would replace it ${reach}. If the user wants every ${name} to look like this one, run it again with --shadow; otherwise give the piece a name of its own.`);
  }

  // Write, remembering what was there so a failed check puts it back.
  const targets: [string, string][] = [
    [`${name}.jsx`, pieceSource],
    [`${name}.example.jsx`, exampleSource],
    ...(cssSource === undefined ? [] : ([[`${name}.css`, cssSource]] as [string, string][])),
    ["catalog.md", withCatalogLine(catalogText, { name, line, kind: options.kind })],
  ];
  const before = new Map<string, string | undefined>();
  for (const [file] of targets) {
    const path = join(dir, file);
    const stat = lstatSync(path, { throwIfNoEntry: false });
    if (stat?.isSymbolicLink()) throw new Error(`${file} in ${label(layer.name)} is a link, so nothing is written through it.`);
    before.set(file, stat ? readFileSync(path, "utf8") : undefined);
  }
  const restore = () => {
    for (const [file, text] of before) {
      if (text === undefined) rmSync(join(dir, file), { force: true });
      else writeFileSync(join(dir, file), text);
    }
  };
  try {
    for (const [file, text] of targets) writeFileSync(join(dir, file), text);
    // Only react, react-dom, the kit and files beside it: a package installed for this page is not installed for the next project's.
    const now = readLayer(layer, { installed: () => false });
    const broken = now?.broken.find((b) => b.file === `${name}.jsx`);
    if (broken) throw new Error(`${name}.jsx ${broken.problem}.`);
    const example = galleryLayer(now!, { installed: () => false }).examples.find((e) => e.name === name);
    if (example?.problem) throw new Error(`${name}.example.jsx ${example.problem}.`);
  } catch (error) {
    restore();
    throw error;
  }

  const reach = layer.name === "user" ? "every project's pages" : "this project's pages";
  const summary = [
    `Kept ${name} in ${label(layer.name)}: ${targets.map(([file]) => file).join(", ")} in ${dir}.`,
    `Pages use it by \`import { ${name} } from "varnick-kit/v1"\`, in ${reach}; it shows in the gallery.`,
    ...(replaces.length ? [`It replaces ${replaces.join(" and ")}'s ${name} ${layer.name === "user" ? "on every page in every project" : "on every page of this project"}.`] : []),
    ...(layer.name === "project" ? ["The project's kit is committed with the project: `git add .varnick/kit`."] : []),
  ];
  return { summary, files: targets.map(([file]) => file), replaces };
}

if (import.meta.main) {
  const args = process.argv.slice(2);
  const flag = (name: string) => {
    const at = args.indexOf(`--${name}`);
    return at < 0 ? undefined : args[at + 1];
  };
  const [layer, name] = args;
  try {
    if ((layer !== "user" && layer !== "project") || !name || name.startsWith("--")) throw new Error("Usage: bun keep.ts <user|project> <Name> --piece <Name.jsx> --example <example.jsx> --line \"<what it is for>\" [--css <file.css>] [--kind <Kind>] [--replace] [--shadow] [--project <folder>]");
    const piece = flag("piece");
    const example = flag("example");
    if (!piece || !example) throw new Error("--piece and --example are both needed: the piece's file and an example that draws it with made-up data.");
    const result = keep({
      layer,
      name,
      piece,
      example,
      css: flag("css"),
      line: flag("line") ?? "",
      kind: flag("kind"),
      replace: args.includes("--replace"),
      shadow: args.includes("--shadow"),
      project: flag("project") ?? (process.env.VARNICK_PROJECT || undefined),
    });
    for (const line of result.summary) console.log(line);
  } catch (error) {
    console.error(`error: keep: ${(error as Error).message}`);
    process.exit(1);
  }
}
