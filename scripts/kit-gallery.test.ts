// make check-kit: keeping a piece into a layer (apps/scratch/skill/keep.ts) and showing the gallery (skill/show-gallery.ts) lose nothing the user has: a kept piece, a page, or
// a file behind a link. Over made-up folders: never the real ~/.varnick.
import { afterAll, expect, test } from "bun:test";
import { mkdirSync, readFileSync, readdirSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { layerFolderToWrite, layersFor } from "../apps/scratch/kit.ts";
import { keep } from "../apps/scratch/skill/keep.ts";
import { hideGallery, showGallery } from "../apps/scratch/skill/show-gallery.ts";
import { put, removeTempFolders, tempFolder } from "./kit-test-helpers";

afterAll(removeTempFolders);

/** A page's folder holding a piece and its example, and a home whose kit doesn't exist yet. */
function keeping() {
  const root = tempFolder();
  const area = join(root, "project/.varnick/scratch/pane1");
  const home = join(root, "home");
  put(area, {
    "Timeline.jsx": "export function Timeline() { return <ol />; }\n",
    "Broken.jsx": "export function Timeline( {\n",
    "example.jsx": 'import { Timeline } from "./Timeline.jsx";\nexport default () => <Timeline />;\n',
  });
  mkdirSync(home);
  put(join(root, "kit/v1"), { "gallery.json": "[]", "kit.css": "", "kit.js": "", "index.jsx": "" });
  const options = { layer: "user" as const, name: "Timeline", piece: join(area, "Timeline.jsx"), example: join(area, "example.jsx"), line: "dated steps", project: join(root, "project"), home, kitDir: join(root, "kit") };
  return { root, area, options, userKit: join(home, ".varnick/kit") };
}

test("a kept piece is replaced only when told, and is put back when the new one can't load", () => {
  const { area, options, userKit } = keeping();
  keep(options);
  const before = readFileSync(join(userKit, "Timeline.jsx"), "utf8");
  expect(() => keep({ ...options, line: "changed" })).toThrow(/already has a Timeline/);
  expect(() => keep({ ...options, line: "changed", piece: join(area, "Broken.jsx"), replace: true })).toThrow();
  expect(readFileSync(join(userKit, "Timeline.jsx"), "utf8")).toBe(before);
  expect(readFileSync(join(userKit, "catalog.md"), "utf8")).toContain("dated steps");
});

test("nothing is written through a link: a file of the kit, or a folder a clone brings that leads out of the project", () => {
  const { root, options, userKit } = keeping();
  const outside = join(root, "outside.md");
  writeFileSync(outside, "untouched");
  mkdirSync(userKit, { recursive: true });
  symlinkSync(outside, join(userKit, "catalog.md"));
  expect(() => keep(options)).toThrow(/catalog\.md.*link/);
  expect(readFileSync(outside, "utf8")).toBe("untouched");

  const elsewhere = tempFolder();
  const clone = tempFolder();
  symlinkSync(elsewhere, join(clone, ".varnick"));
  const layer = layersFor({ project: clone, home: root }).find(({ name }) => name === "project")!;
  expect(layerFolderToWrite(layer)).toHaveProperty("problem");
  expect(readdirSync(elsewhere)).toEqual([]);
});

test("showing the gallery keeps the user's page beside it, over no other page, and going back restores it", () => {
  const { area } = keeping();
  put(area, { "index.html": "<p>mine</p>", "page.html": "<p>other</p>" });
  expect(showGallery(area)).toEqual({ kept: "page-2.html" });
  showGallery(area);
  hideGallery(area);
  expect(readFileSync(join(area, "index.html"), "utf8")).toBe("<p>mine</p>");
  expect(readFileSync(join(area, "page.html"), "utf8")).toBe("<p>other</p>");
  expect(() => showGallery(tempFolder())).toThrow(/not a Scratch area/);
});
