// The gallery's model: every piece of every layer grouped by kind, each with its layer, its catalog line, whether it has an example, and which layer's piece a page gets when two
// layers have the name. Pure, over what kit.ts read from the layers' folders: no file, no path, so what a page is sent holds no part of the Mac's folders. The page that draws it is
// `gallery/gallery.jsx`; kit.ts serves both. A layer is the user's or a project's own and its files are not trusted: a name or a line of text is all this reads from them.
import { catalogEntries, defaultKind, type CatalogEntry } from "./catalog.ts";
import type { Layer } from "./kit.ts";

/** A custom property of a stylesheet: its name with the dashes, and its value as written. */
export type Token = { name: string; value: string };

// A value is a line of a stylesheet, not a document.
const tokenValueLimit = 200;

/** The text with its comments taken out: the one stripper for the kit's readers of CSS and of source. */
export const stripComments = (text: string) => text.replace(/\/\*[\s\S]*?\*\//g, "");

/** The custom properties a stylesheet declares, in the order they first appear, the last value of a name winning. A reader of it, not a parser: no selector is kept, and a value ends at its `;` outside any bracket. */
export const tokensOf = (css: string): Token[] => tokensIn(stripComments(css));

/** `tokensOf` for text whose comments are already out. */
export function tokensIn(text: string): Token[] {
  const found = new Map<string, string>();
  for (const m of text.matchAll(/(?<=[{;]\s*)(--[A-Za-z0-9_-]+)\s*:/g)) {
    const start = m.index + m[0].length;
    let depth = 0;
    let end = start;
    for (; end < text.length; end++) {
      const ch = text[end];
      if (ch === "(") depth++;
      else if (ch === ")") depth = Math.max(0, depth - 1);
      else if (depth === 0 && (ch === ";" || ch === "}")) break;
    }
    const value = text.slice(start, end).replace(/\s+/g, " ").trim().slice(0, tokenValueLimit);
    if (value) found.set(m[1], value);
  }
  return [...found].map(([name, value]) => ({ name, value }));
}

/** A layer's piece file, as `readLayer` found it. */
export type PieceFile = { file: string; names: string[]; defaultName?: string };

/** What the gallery needs of one layer that has a folder. `catalog` is the text of its catalog; an example is by the piece's name, with what is wrong with it if it can't be drawn. */
export type GalleryLayer = {
  name: Layer["name"];
  pieces: PieceFile[];
  broken: { file: string; problem: string }[];
  catalog?: string;
  examples: { name: string; problem?: string }[];
  /** What its `tokens.css` declares. */
  tokens?: Token[];
};

/** A piece of Varnick's version, from `gallery.json` beside it: `names` are the exports it stands for (Card, CardHeader and the rest). */
export type VarnickPiece = { name: string; names: string[]; kind: string; line: string };

export type GalleryEntry = {
  /** Unique, and a link target: `varnick/Card`, `user/Timeline`. */
  id: string;
  layer: Layer["name"] | "varnick";
  name: string;
  names: string[];
  kind: string;
  /** Absent for a layer's piece its catalog has no line for. */
  line?: string;
  /** The layer has a catalog line for this name but no piece file that exports it. */
  noPiece?: boolean;
  /** An example the gallery can draw, or what is wrong with the one there is (the piece itself can still be fine). */
  example: boolean;
  exampleProblem?: string;
  /** Names of this piece that another piece gives pages instead, and whose. */
  takenBy: { name: string; layer: Layer["name"] | "varnick"; file?: string }[];
  /** Names this piece gives pages that a lower layer's piece has too: it replaces them. */
  replaces: { name: string; layer: Layer["name"] | "varnick" }[];
};

/** The tokens of one source: Varnick's, or a layer's own (`replaces` is Varnick's value for a token the layer sets again). */
export type TokenGroup = { layer: Layer["name"] | "varnick"; tokens: (Token & { replaces?: string })[] };

export type GalleryModel = {
  version: string;
  /** Varnick's tokens, then each layer's that has any. */
  tokens: TokenGroup[];
  /** Which layers have a folder. */
  layers: Record<Layer["name"], boolean>;
  kinds: string[];
  entries: GalleryEntry[];
  /** Pieces left out of the kit, so no page gets them: what is wrong with each. */
  broken: { layer: Layer["name"]; file: string; problem: string }[];
};

/** For each name a layer's pieces export, the file that gives it: a file named for the name wins over another file that also exports it, then the first by name. */
export function claimsOf(pieces: { file: string; names: string[]; defaultName?: string }[]): Map<string, string> {
  const claims = new Map<string, string>();
  for (const piece of pieces) {
    const own = piece.file.replace(/\.jsx$/, "");
    const claim = (name: string) => {
      const holder = claims.get(name);
      if (!holder || (name === own && holder.replace(/\.jsx$/, "") !== name)) claims.set(name, piece.file);
    };
    for (const name of piece.names) claim(name);
    if (piece.defaultName) claim(piece.defaultName);
  }
  return claims;
}

// What the gallery draws first; a kind of a layer's own follows, by name.
const kindOrder = ["Shells", "Layout", "Pieces", "Charts", "Icons"];
// Nearest first, as a page gets them.
const nearness: Record<Layer["name"] | "varnick", number> = { project: 0, user: 1, varnick: 2 };

/** `layers` furthest first, as `readLayers` gives them. */
export function galleryModel(options: { version: string; varnick: VarnickPiece[]; varnickTokens: Token[]; layers: GalleryLayer[] }): GalleryModel {
  const { version, varnick, layers } = options;
  const { varnickTokens } = options;
  const was = new Map(varnickTokens.map((token) => [token.name, token.value]));
  const tokens: TokenGroup[] = [
    ...(varnickTokens.length ? [{ layer: "varnick" as const, tokens: varnickTokens }] : []),
    ...layers.filter((layer) => layer.tokens?.length).map((layer) => ({ layer: layer.name, tokens: layer.tokens!.map((token) => (was.has(token.name) ? { ...token, replaces: was.get(token.name)! } : token)) })),
  ];
  const byLayer = new Map(layers.map((layer) => [layer.name, layer]));
  const claims = new Map(layers.map((layer) => [layer.name, claimsOf(layer.pieces)]));
  const varnickKind = new Map(varnick.map((piece) => [piece.name, piece.kind]));
  const varnickNames = new Set(varnick.flatMap((piece) => piece.names));
  // A piece the catalog doesn't group takes the kind of the Varnick piece it replaces, so the two sit together.
  const kindOf = (name: string, item?: CatalogEntry) => (item?.explicitKind ? item.kind : (varnickKind.get(name) ?? item?.kind ?? defaultKind));

  // The layer whose piece a page gets for a name: the nearest layer that exports it.
  const nearest = [...layers].reverse();
  const winner = (name: string): { layer: Layer["name"]; file: string } | undefined => {
    for (const layer of nearest) {
      const file = claims.get(layer.name)?.get(name);
      if (file) return { layer: layer.name, file };
    }
    return undefined;
  };

  const entries: GalleryEntry[] = [];
  const takenBy = (names: string[], here: { layer: Layer["name"] | "varnick"; file?: string }): GalleryEntry["takenBy"] =>
    names.flatMap((name) => {
      const won = winner(name);
      return won && !(won.layer === here.layer && won.file === here.file) ? [{ name, layer: won.layer, file: won.file }] : [];
    });

  for (const piece of varnick) {
    entries.push({
      id: `varnick/${piece.name}`,
      layer: "varnick",
      name: piece.name,
      names: piece.names,
      kind: piece.kind,
      line: piece.line,
      example: true,
      takenBy: takenBy(piece.names, { layer: "varnick" }),
      replaces: [],
    });
  }

  for (const layer of layers) {
    const catalog: CatalogEntry[] = layer.catalog ? catalogEntries(layer.catalog) : [];
    const lineOf = new Map<string, CatalogEntry>();
    for (const item of catalog) if (!lineOf.has(item.name)) lineOf.set(item.name, item);
    const examples = new Map(layer.examples.map((example) => [example.name, example]));
    const listed = new Set<string>();

    for (const piece of layer.pieces) {
      const name = piece.file.replace(/\.jsx$/, "");
      const names = [...new Set([...piece.names, ...(piece.defaultName ? [piece.defaultName] : [])])];
      const item = lineOf.get(name);
      const example = examples.get(name);
      const lower = (n: string): (Layer["name"] | "varnick")[] => [
        ...(varnickNames.has(n) ? (["varnick"] as const) : []),
        ...layers.filter((other) => nearness[other.name] > nearness[layer.name] && claims.get(other.name)?.has(n)).map((other) => other.name),
      ];
      const won = names.filter((n) => winner(n)?.layer === layer.name && winner(n)?.file === piece.file);
      listed.add(name);
      for (const n of names) if (lineOf.has(n)) listed.add(n);
      entries.push({
        id: `${layer.name}/${name}`,
        layer: layer.name,
        name,
        names,
        kind: kindOf(name, item),
        line: item?.line || undefined,
        example: !!example && !example.problem,
        exampleProblem: example?.problem,
        takenBy: takenBy(names, { layer: layer.name, file: piece.file }),
        replaces: won.flatMap((n) => lower(n).map((of) => ({ name: n, layer: of }))),
      });
    }

    // A line for a piece no file has: left over from a piece taken away, or written before the piece was.
    for (const item of catalog) {
      if (listed.has(item.name)) continue;
      listed.add(item.name);
      entries.push({
        id: `${layer.name}/${item.name}`,
        layer: layer.name,
        name: item.name,
        names: [item.name],
        kind: kindOf(item.name, item),
        line: item.line || undefined,
        noPiece: true,
        example: false,
        takenBy: [],
        replaces: [],
      });
    }
  }

  const kinds = [...new Set(entries.map((entry) => entry.kind))].sort((a, b) => {
    const [x, y] = [kindOrder.indexOf(a), kindOrder.indexOf(b)];
    return (x < 0 ? 99 : x) - (y < 0 ? 99 : y) || a.localeCompare(b);
  });
  entries.sort(
    (a, b) =>
      kinds.indexOf(a.kind) - kinds.indexOf(b.kind) ||
      a.name.toLowerCase().localeCompare(b.name.toLowerCase()) ||
      nearness[a.layer] - nearness[b.layer],
  );
  return {
    version,
    tokens,
    layers: { user: byLayer.has("user"), project: byLayer.has("project") },
    kinds,
    entries,
    broken: layers.flatMap((layer) => layer.broken.map((item) => ({ layer: layer.name, ...item }))),
  };
}
