// make check-kit: a layer of the kit (the user's folder, or a project's, which a clone brings) is no way for a page to read a file outside it (apps/scratch/kit.ts).
import { afterAll, expect, test } from "bun:test";
import { mkdirSync, symlinkSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { galleryLayer, kitFile, layerDir, layerFile, readLayer } from "../apps/scratch/kit.ts";
import { layersIn, put, removeTempFolders, tempFolder } from "./kit-test-helpers";

afterAll(removeTempFolders);

test("a name that leaves the folder, or a file that is a link out of it, is no file of a layer", () => {
  const root = tempFolder();
  const { project } = layersIn(root);
  put(project.dir, { "a.css": "x", "A.jsx": "export const A = 1;\n" });
  writeFileSync(join(root, "secret.css"), ":root { --secret: 1; }");
  for (const link of ["leak.css", "tokens.css", "catalog.md"]) symlinkSync(join(root, "secret.css"), join(project.dir, link));
  expect(layerFile(project, "a.css")).toBe(join(project.dir, "a.css"));
  for (const name of ["../../../secret.css", "..", "/etc/hosts", "leak.css"]) expect(layerFile(project, name)).toBeUndefined();
  const layer = readLayer(project)!;
  expect(layer.files.map((f) => f.file)).toEqual(["A.jsx", "a.css"]);
  expect(galleryLayer(layer)).toMatchObject({ tokens: [], catalog: undefined });
});

test("a layer's folder that is a link out of the project, or to the home folder or the disk, is not followed", () => {
  for (const name of ["user", "project"] as const) {
    for (const target of ["/", "/usr", "../..", "../../.."]) {
      const layer = layersIn(tempFolder())[name];
      mkdirSync(dirname(layer.dir), { recursive: true });
      symlinkSync(target, layer.dir);
      expect([name, target, layerDir(layer)]).toEqual([name, target, undefined]);
    }
  }
});

test("a kit version and a file's name reach nothing outside the version's folder", () => {
  const kit = join(tempFolder(), "kit");
  put(join(kit, "v1"), { "kit.css": "" });
  put(kit, { "secret.json": "{}" });
  expect(kitFile(kit, "v1", "kit.css")).toBe(join(kit, "v1/kit.css"));
  for (const [version, name] of [["v1", "../secret.json"], ["v1", "/etc/hosts"], ["..", "secret.json"], ["../kit/v1", "kit.css"]]) expect(kitFile(kit, version, name)).toBeUndefined();
});
