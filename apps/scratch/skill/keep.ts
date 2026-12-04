// Keeps a piece of a Scratch page in a layer of the kit. Run by Claude with bun, when the user says keep, save or reuse; SKILL.md ("Keep a piece") says when, which layer, what to
// name it and what to tell the user, and is the one place the rules are written (a name the layer has needs --replace, one another layer has needs --shadow). Here is only how:
//   bun keep.ts <user|project> <Name> --piece <Name.jsx> --example <example.jsx> --line "<what it is for>" [--css <file.css>] [--kind <Kind>] [--replace] [--shadow] [--project <folder>]
// It copies the piece, its example and its stylesheet into the layer's folder under the names kit.md says, writes the piece's line in the layer's catalog, and checks that the piece
// and its example can be loaded; when anything is wrong it puts the folder back as it was (a folder this run made is removed) and says what. It never changes the page: Claude does,
// and the summary printed here has what it needs.
import { lstatSync, readFileSync, readdirSync, realpathSync, rmSync, rmdirSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { catalogEntries, oneLine, withCatalogLine } from "../catalog.ts";
import { defaultKitDir, exportsOf, galleryLayer, kitVersions, layerFolderToWrite, layersFor, projectOf, readLayer, varnickPieces, type Layer } from "../kit.ts";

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

export type Kept = {
  summary: string[];
  /** The files written, in the layer's folder. */
  files: string[];
  /** Who has this name further out, and gives way to the kept piece (only with `shadow`). */
  replaces: string[];
  /** Who has this name nearer, so a page there keeps getting theirs and not the kept piece. */
  overruledBy: string[];
};

const namePattern = /^[A-Z][A-Za-z0-9]*$/;
// A piece, its example and its styles are a few hundred lines; a file past this is not one.
const sourceLimit = 512 * 1024;

const label = (name: Layer["name"] | "varnick") => (name === "user" ? "the user's kit" : name === "project" ? "this project's kit" : "Varnick's kit");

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

/** The exports Varnick's newest version lists in its gallery list. */
const varnickNames = (kitDir: string): Set<string> => {
  const version = kitVersions(kitDir).at(-1);
  return new Set(version ? varnickPieces(kitDir, version).flatMap((piece) => piece.names) : []);
};

/** Whether a layer has a piece that exports `name` (a piece the server leaves out as broken exports nothing). No package is installed: only react, react-dom, the kit and files beside it. */
const holds = (layer: Layer, name: string): boolean => !!readLayer(layer, { installed: () => false })?.pieces.some((p) => p.names.includes(name) || p.defaultName === name);

/** Keeps the piece and returns what to tell the user. Throws an Error that says what is wrong, with the folder as it was. */
export function keep(options: KeepOptions): Kept {
  const { name } = options;
  if (!namePattern.test(name)) throw new Error(`${name} is not a name for a piece: it starts with a capital letter and has only letters and digits (Timeline, StatusPill).`);
  const line = oneLine(options.line);
  if (!line) throw new Error("A piece needs a line saying what it is for (--line).");

  const project = options.project ?? projectOf(resolve(options.piece));
  if (options.layer === "project" && !project) throw new Error("No project to keep it in: pass --project <folder>, or write the piece in the page's folder under .varnick/scratch.");
  // Furthest first: the layers before this one are further out and give way to it, the layers after it are nearer and win over it.
  const layers = layersFor({ project, home: options.home ?? homedir() });
  const at = layers.findIndex((l) => l.name === options.layer);
  const layer = layers[at];

  const pieceSource = sourceOf(options.piece, "piece");
  const exampleSource = sourceOf(options.example, "example");
  const cssSource = options.css ? sourceOf(options.css, "stylesheet") : undefined;
  const exported = exportsOf(pieceSource);
  if (!exported.names.includes(name) && !exported.hasDefault) throw new Error(`The piece must export ${name}: write \`export function ${name}(…)\` (the server reads the names from those lines).`);
  if (!exportsOf(exampleSource).hasDefault) throw new Error("The example must export a component by default: `export default function Example() { return <Timeline … />; }`, which draws the piece with made-up data.");

  // From here the folder may be made; when this run made it and fails, it is taken away again with the rest.
  const hadFolder = !!lstatSync(layer.dir, { throwIfNoEntry: false });
  const where = layerFolderToWrite(layer);
  if ("problem" in where) throw new Error(where.problem);
  const dir = where.dir;
  const before = new Map<string, string | undefined>();
  const restore = () => {
    for (const [file, text] of before) {
      if (text === undefined) rmSync(join(dir, file), { force: true });
      else writeFileSync(join(dir, file), text);
    }
    if (hadFolder) return;
    try {
      rmdirSync(dir);
    } catch {
      // Something has put a file there since, which this run does not remove.
    }
  };

  try {
    // What the layer already has under this name: a file (a stylesheet too), a name a piece exports, a catalog line.
    const files = readdirSync(dir);
    const catalogText = files.includes("catalog.md") ? readFileSync(join(dir, "catalog.md"), "utf8") : "";
    const has = files.includes(`${name}.jsx`) || files.includes(`${name}.css`) || holds(layer, name) || catalogEntries(catalogText).some((e) => e.name === name);
    // This Mac's disk reads names in any case, so `timeline.jsx` and `Timeline.jsx` are one file there and two in git.
    const clash = files.find((f) => [".jsx", ".example.jsx", ...(cssSource === undefined ? [] : [".css"])].some((ext) => f.toLowerCase() === name.toLowerCase() + ext && f !== name + ext));
    if (clash) throw new Error(`${label(layer.name)} has ${clash}, which is ${name} in another case, so use another name.`);
    if (has && !options.replace) {
      throw new Error(`${label(layer.name)} already has a ${name}. Replace it only if the user said to (--replace); otherwise keep this piece under another name.`);
    }

    const reach = layer.name === "user" ? "every project's pages" : "this project's pages";
    // Whose piece of this name the kept one would take over, and whose beats it.
    const replaces = [...layers.slice(0, at).filter((other) => holds(other, name)).map((other) => label(other.name)), ...(varnickNames(options.kitDir ?? defaultKitDir()).has(name) ? [label("varnick")] : [])];
    if (replaces.length && !options.shadow) {
      throw new Error(`${name} is a name ${replaces.join(" and ")} already has, so this would replace it in ${reach}. If the user wants every ${name} to look like this one, run it again with --shadow; otherwise give the piece a name of its own.`);
    }
    const overruledBy = layers.slice(at + 1).filter((other) => holds(other, name)).map((other) => label(other.name));

    // Write, remembering what was there so a failed check puts it back. A stylesheet the layer has for this name that the new piece doesn't bring is taken away, or it would stay
    // merged into every page: its styles were the old piece's.
    const staleCss = cssSource === undefined && files.includes(`${name}.css`);
    const targets: [string, string | undefined][] = [
      [`${name}.jsx`, pieceSource],
      [`${name}.example.jsx`, exampleSource],
      ...(cssSource === undefined && !staleCss ? [] : ([[`${name}.css`, cssSource]] as [string, string | undefined][])),
      ["catalog.md", withCatalogLine(catalogText, { name, line, kind: options.kind })],
    ];
    for (const [file] of targets) {
      const path = join(dir, file);
      const stat = lstatSync(path, { throwIfNoEntry: false });
      if (stat?.isSymbolicLink()) throw new Error(`${file} in ${label(layer.name)} is a link, so nothing is written through it.`);
      before.set(file, stat ? readFileSync(path, "utf8") : undefined);
    }
    for (const [file, text] of targets) {
      if (text === undefined) rmSync(join(dir, file), { force: true });
      else writeFileSync(join(dir, file), text);
    }
    const now = readLayer(layer, { installed: () => false });
    const broken = now?.broken.find((b) => b.file === `${name}.jsx`);
    if (broken) throw new Error(`${name}.jsx ${broken.problem}${staleCss ? ` (the old ${name}.css was taken away because --css was not given)` : ""}.`);
    const example = galleryLayer(now!, { installed: () => false }).examples.find((e) => e.name === name);
    if (example?.problem) throw new Error(`${name}.example.jsx ${example.problem}.`);

    const written = targets.filter(([, text]) => text !== undefined).map(([file]) => file);
    const summary = [
      `Kept ${name} in ${label(layer.name)}: ${written.join(", ")} in ${dir}.`,
      `Pages use it by \`import { ${name} } from "varnick-kit/v1"\`, in ${reach}; it shows in the gallery.`,
      ...(staleCss ? [`The old ${name}.css was taken away, since the new piece has no stylesheet of its own.`] : []),
      ...(replaces.length ? [`It replaces ${replaces.join(" and ")}'s ${name} in ${reach}.`] : []),
      ...overruledBy.map((who) => `${who} has a ${name} of its own, which is nearer, so pages that reach it keep getting that one and not this; the gallery shows which wins. Say so, and leave those pages as they are.`),
      ...(layer.name === "project" ? ["The project's kit is committed with the project: `git add .varnick/kit`."] : []),
    ];
    return { summary, files: written, replaces, overruledBy };
  } catch (error) {
    restore();
    throw error;
  }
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
