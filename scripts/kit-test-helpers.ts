// What the kit's tests share (scripts/kit-layers.test.ts, scratch-freeze.test.ts, scratch-kit.test.ts): temporary folders, files written into a folder, and made-up layers.
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { Layer } from "../apps/scratch/kit.ts";

const made: string[] = [];

/** A new temporary folder, by its real path. `removeTempFolders` takes them all away. */
export function tempFolder(prefix = "kit-test-"): string {
  const dir = realpathSync.native(mkdtempSync(join(tmpdir(), prefix)));
  made.push(dir);
  return dir;
}

export function removeTempFolders() {
  for (const dir of made.splice(0)) rmSync(dir, { recursive: true, force: true });
}

/** Writes `files` (name to text) into `dir`, making it if it isn't there. */
export function put(dir: string, files: Record<string, string>) {
  mkdirSync(dir, { recursive: true });
  for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, name), text);
}

/** The user's layer and the project's, in a folder of their own: neither exists until something is `put` there. */
export function layersIn(root: string): { user: Layer; project: Layer } {
  return {
    user: { name: "user", dir: join(root, "home/.varnick/kit"), root: join(root, "home") },
    project: { name: "project", dir: join(root, "project/.varnick/kit"), root: join(root, "project") },
  };
}
