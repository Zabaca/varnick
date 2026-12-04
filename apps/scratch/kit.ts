// Scratch's kit: how a page reaches Varnick's pieces by one name (docs/problems/scratch-pages-start-from-nothing). The kit's files are in `kit/<version>/` beside this file.
//
// A React page imports `varnick-kit/v1` (the pieces; the stylesheet and the script come with it) and a plain page links `/__varnick/kit/v1/kit.css` and `kit.js`. Neither
// names a folder. A version never changes the layout of a piece, a class, a prop or a token it had (`scripts/check-kit.ts` fails a release that drops one), so a page that
// names `v1` looks the same after every update; a redesign is a new folder beside it.
//
// The lookup is one function, `kitFile`, so the user's and a project's layers (slice 2, nearest wins) change it and nothing around it.
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { extname, join, sep } from "node:path";
import type { Plugin } from "vite";

export const kitPath = "/__varnick/kit/";

const importName = /^varnick-kit\/(v\d+)(?:\/(.+))?$/;
const served: Record<string, string> = {
  ".css": "text/css",
  ".js": "text/javascript",
  ".json": "application/json",
  ".svg": "image/svg+xml",
  ".woff2": "font/woff2",
};

/** The versions the kit ships, oldest first. */
export function kitVersions(kitDir: string): string[] {
  if (!existsSync(kitDir)) return [];
  return readdirSync(kitDir)
    .filter((name) => /^v\d+$/.test(name) && statSync(join(kitDir, name)).isDirectory())
    .sort((a, b) => Number(a.slice(1)) - Number(b.slice(1)));
}

/** The real path of `file` in `version`, or undefined when there is no such file. A name that leaves the version's folder is not a file of it. */
export function kitFile(kitDir: string, version: string, file: string): string | undefined {
  if (!/^v\d+$/.test(version)) return undefined;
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
