// Scratch's kit: how a page reaches Varnick's pieces by one name (docs/problems/scratch-pages-start-from-nothing). The kit's files are in `kit/<version>/` beside this file.
//
// A React page imports `varnick-kit/v1` (the pieces; the stylesheet and the script come with it) and a plain page links `/__varnick/kit/v1/kit.css` and `kit.js`. Neither
// names a folder. A version only grows, so a page that names `v1` looks the same after every update (ADR 0053; `scripts/check-kit.ts` checks it).
//
// Resolution is per file, through `kitFile`. Slice 2's layers (the user's and a project's, nearest wins) are more than a change to it: a piece found in a nearer layer needs the
// name `varnick-kit/vN` to resolve to a generated module that merges the layers piece by piece, a layer's tokens appended to the stylesheet, and `skill/freeze.ts`, which reads the
// kit's files itself, to look pieces up the same way.
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { extname, join, sep } from "node:path";
import type { Plugin } from "vite";

const kitPath = "/__varnick/kit/";

/** What a version folder is called. */
export const versionPattern = /^v\d+$/;

const importName = /^varnick-kit\/(v\d+)(?:\/(.+))?$/;
const served: Record<string, string> = {
  ".css": "text/css",
  ".js": "text/javascript",
  ".json": "application/json",
  ".svg": "image/svg+xml",
  ".woff2": "font/woff2",
};

/** The versions the kit ships, oldest first. A version's files sit directly in its folder. */
export function kitVersions(kitDir: string): string[] {
  if (!existsSync(kitDir)) return [];
  return readdirSync(kitDir)
    .filter((name) => versionPattern.test(name) && statSync(join(kitDir, name)).isDirectory())
    .sort((a, b) => Number(a.slice(1)) - Number(b.slice(1)));
}

/** The real path of `file` in `version`, or undefined when there is no such file. A name with a folder in it, or one that leaves the version's folder, is not a file of it. */
export function kitFile(kitDir: string, version: string, file: string): string | undefined {
  if (!versionPattern.test(version) || file.includes("/")) return undefined;
  const root = join(kitDir, version);
  if (!existsSync(root)) return undefined;
  const path = join(root, file);
  if (!path.startsWith(root + sep)) return undefined;
  if (!existsSync(path) || !statSync(path).isFile()) return undefined;
  return realpathSync(path);
}

export function kitPlugin(options: { kitDir: string }): Plugin {
  const kitDir = realpathSync(options.kitDir);
  return {
    name: "scratch-kit",
    // Ahead of Vite's own resolver, so no installed package called `varnick-kit` can take the name.
    enforce: "pre",
    resolveId(source) {
      const match = importName.exec(source);
      if (!match) return null;
      const [, version, file = "index.jsx"] = match;
      const found = kitFile(kitDir, version, file);
      if (found) return found;
      const versions = kitVersions(kitDir);
      throw new Error(`Scratch's kit has no ${source}. Its versions: ${versions.join(", ") || "none"}; the newest is ${versions.at(-1)}.`);
    },
    configureServer(server) {
      server.middlewares.use((req, res, next) => {
        const path = (req.url ?? "/").split("?")[0];
        if (!path.startsWith(kitPath) || (req.method !== "GET" && req.method !== "HEAD")) return next();
        const [version, ...rest] = path.slice(kitPath.length).split("/");
        let file: string | undefined;
        try {
          file = kitFile(kitDir, version, decodeURIComponent(rest.join("/")));
        } catch {
          file = undefined;
        }
        const type = file && served[extname(file)];
        if (!file || !type) {
          res.statusCode = 404;
          res.setHeader("content-type", "text/plain");
          return res.end(`No such kit file: ${path}`);
        }
        res.setHeader("content-type", `${type}; charset=utf-8`);
        res.setHeader("cache-control", "no-cache");
        res.end(req.method === "HEAD" ? undefined : readFileSync(file));
      });
    },
  };
}
