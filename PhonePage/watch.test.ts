import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { parseWatchOpen } from "./watch";

const name = "varnick-7c0e1f3a-5b2d-4c9e-8a11-3d4f5a6b7c8d";

describe("a watch is read-only", () => {
  const source = readFileSync(new URL("./watcher.ts", import.meta.url), "utf8").replace(/^\s*\/\/.*$/gm, "");

  test("its first message names a session, and nothing else in it is read", () => {
    expect(parseWatchOpen(JSON.stringify({ session: name, take: true, cols: 80, rows: 24, by: "someone" }))).toEqual({ session: name });
    for (const text of ["", "not json", "{}", JSON.stringify({ session: "varnick-1" }), JSON.stringify({ session: `${name}; rm -rf /` })]) expect(parseWatchOpen(text)).toBeNull();
  });

  test("the relay is asked for `watch`, takes nothing, and nothing is ever written to its input", () => {
    expect(source).toContain('"watch"');
    expect(source).toContain('stdin: "pipe"');
    expect(source).not.toMatch(/take\s*:|terminal\s*:|process\.terminal|\.write\(/);
  });
});
