// A layer's catalog (`catalog.md` in the user's kit or a project's): a line per piece, `- **Name**: what it is for`, which every session reads before it builds a page and the gallery
// shows beside the piece. A `## Kind` heading groups the lines under it (Shells, Layout, Pieces, Charts, Icons, or a kind of the layer's own); a line above every heading is a
// Piece. Text only: `skill/keep.ts` writes it, `gallery.ts` reads it, and neither trusts what is in it beyond a name and a line.

export type CatalogEntry = { name: string; line: string; kind: string; /** The kind was written as a heading, not left to the default. */ explicitKind: boolean };

export const defaultKind = "Pieces";
const lineLimit = 200;

// `##` and deeper name a kind; a single `#` is a title.
const heading = /^#{2,6}\s+(.+?)\s*#*\s*$/;
const entry = /^\s*[-*]\s+\*\*([A-Za-z][A-Za-z0-9]*)\*\*\s*(?:[:—–-]\s*)?(.*)$/;

/** The entries of a catalog, in order. A line that isn't an entry is ignored. */
export function catalogEntries(text: string): CatalogEntry[] {
  const found: CatalogEntry[] = [];
  let kind = defaultKind;
  let explicitKind = false;
  for (const raw of text.split(/\r?\n/)) {
    const head = heading.exec(raw);
    if (head) {
      kind = head[1];
      explicitKind = true;
      continue;
    }
    const match = entry.exec(raw);
    if (match) found.push({ name: match[1], line: match[2].trim(), kind, explicitKind });
  }
  return found;
}

/** One line of text for a catalog (a piece's line, a kind): no line breaks, no leading or trailing space, and short. The one place that does it, `keep.ts` included. */
export function oneLine(text: string): string {
  const line = text.replace(/\s+/g, " ").trim();
  return line.length > lineLimit ? line.slice(0, lineLimit - 1).trimEnd() + "…" : line;
}

/**
 * The catalog with `name`'s line written: where the name's line stood, when that is under the kind's heading; else at the end of that heading's lines, or under a new heading at
 * the end of the file. The default kind's lines may sit above every heading, so that is where it goes when the catalog has no `## Pieces`.
 */
export function withCatalogLine(text: string, item: { name: string; line: string; kind?: string }): string {
  const kind = oneLine(item.kind ?? "") || defaultKind;
  const row = `- **${item.name}**: ${oneLine(item.line)}`;
  const lines = text.length ? text.replace(/\r?\n$/, "").split(/\r?\n/) : [];

  // Take every line of the name away first, remembering where the first stood.
  let stood = -1;
  for (let i = 0; i < lines.length; i++) {
    if (entry.exec(lines[i])?.[1] !== item.name) continue;
    if (stood < 0) stood = i;
    lines.splice(i--, 1);
  }

  // The sections: what is above every heading, then each heading's lines (`start` is its first line, `end` is past its last).
  const sections: { kind: string; start: number; end: number }[] = [{ kind: defaultKind, start: 0, end: lines.length }];
  lines.forEach((line, i) => {
    const head = heading.exec(line);
    if (!head) return;
    sections.at(-1)!.end = Math.min(sections.at(-1)!.end, i);
    sections.push({ kind: head[1], start: i + 1, end: lines.length });
  });
  const named = sections.find((s, i) => i > 0 && s.kind.toLowerCase() === kind.toLowerCase());
  const target = named ?? (kind === defaultKind ? sections[0] : undefined);

  if (!target) {
    if (lines.length && lines.at(-1)?.trim()) lines.push("");
    lines.push(`## ${kind}`, "", row);
  } else if (stood >= target.start && stood <= target.end) {
    lines.splice(stood, 0, row);
  } else {
    let at = target.end;
    while (at > target.start && !lines[at - 1].trim()) at--;
    lines.splice(at, 0, row);
  }
  return lines.join("\n") + "\n";
}
