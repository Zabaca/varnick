// Scratch: a Vite dev server (HMR, React Fast Refresh) over the scratch area of the pane this
// app was split from, <project>/.varnick/scratch/<VARNICK_SPLIT_FROM>/. Claude writes the page
// there; see skill/SKILL.md beside this file (linked as ~/.claude/skills/scratch while Scratch is on in Settings > Apps).
//
// Layout: the scratch root, <project>/.varnick/scratch/, holds the page packages
// (package.json, node_modules) and one folder per Claude pane, which is a Vite root. Pages
// resolve packages from the root above them. The root's .gitignore ignores everything, so
// the project's own ignore file needs no edit. Varnick's kit (kit/, resolved by kit.ts) is what pages are built from, with the user's (~/.varnick/kit) and the project's (<project>/.varnick/kit) layers over it; skill/kit.md lists it.
import react from "@vitejs/plugin-react";
import { appendFileSync, existsSync, mkdirSync, realpathSync, writeFileSync } from "node:fs";
import { basename, isAbsolute, join } from "node:path";
import { createLogger, createServer, type Plugin } from "vite";
import { kitPlugin, layersFor, scratchRootOf } from "./kit.ts";
import { noServiceWorkers, secretMiddleware } from "./secret";
import { ownFramesOnly, sendMiddleware } from "./send";

const port = Number(process.env.PORT);
const project = process.env.VARNICK_PROJECT;
const paneId = process.env.VARNICK_SPLIT_FROM;
if (!port || !project || !paneId) {
  console.error("Scratch needs PORT, VARNICK_PROJECT and VARNICK_SPLIT_FROM; Varnick sets them.");
  process.exit(1);
}
if (!isAbsolute(project) || basename(paneId) !== paneId || paneId === "." || paneId === "..") {
  console.error("VARNICK_PROJECT must be an absolute path and VARNICK_SPLIT_FROM a single folder name.");
  process.exit(1);
}

// Vite resolves module ids to real paths and compares them with fs.allow as given, so every
// path handed to it must be real: VARNICK_PROJECT can go through a link (/tmp, /var).
mkdirSync(join(scratchRootOf(project), paneId), { recursive: true });
const appDir = realpathSync(import.meta.dirname);
const scratchRoot = realpathSync(scratchRootOf(project));
const area = join(scratchRoot, paneId);
// The kit's layers above Varnick's: the user's folder and the project's, read where they are (kit.ts). They may not exist yet; Claude makes one when the user keeps something.
const kitLayers = layersFor({ project });

function writeIfMissing(path: string, contents: string) {
  if (!existsSync(path)) writeFileSync(path, contents);
}

writeIfMissing(join(scratchRoot, ".gitignore"), "*\n");
writeIfMissing(
  join(scratchRoot, "package.json"),
  JSON.stringify(
    {
      private: true,
      type: "module",
      // Exact versions, as the catalog's rules ask: no lockfile covers this install.
      dependencies: { react: "19.3.0", "react-dom": "19.3.0" },
      devDependencies: { "@types/react": "19.3.0", "@types/react-dom": "19.3.0" },
    },
    null,
    2,
  ) + "\n",
);

// First use, or a fresh clone: the page packages. Claude adds more to the root's package.json
// and runs this itself.
if (!existsSync(join(scratchRoot, "node_modules"))) {
  console.log("Installing page packages in", scratchRoot);
  const install = Bun.spawn([process.execPath, "install"], {
    cwd: scratchRoot,
    stdout: "inherit",
    stderr: "inherit",
  });
  if ((await install.exited) !== 0) {
    console.error("bun install failed in", scratchRoot);
    process.exit(1);
  }
}

// Vite's output goes to the area's .vite.log (for Claude to read when the user reports a
// problem) and to this process's output, which the pane shows if the server dies.
const logFile = join(area, ".vite.log");
writeFileSync(logFile, "");
const logger = createLogger("info", { allowClearScreen: false });
for (const level of ["info", "warn", "warnOnce", "error"] as const) {
  const write = logger[level];
  logger[level] = (message, options) => {
    appendFileSync(logFile, `[${level}] ${message}\n`);
    write(message, options);
  };
}

const placeholder = `<!doctype html>
<html>
  <head>
    <meta charset="utf-8" />
    <title>Scratch</title>
    <style>
      :root { color-scheme: light dark; }
      body { font: 15px/1.5 -apple-system, system-ui, sans-serif; margin: 3rem; max-width: 40rem; }
      code { font-family: ui-monospace, Menlo, monospace; }
    </style>
  </head>
  <body>
    <h2>Scratch is waiting for a page</h2>
    <p>Ask Claude in the pane this was split from to show you something. It writes
    <code>index.html</code> in <code>${area}</code> and the page replaces this one by itself.</p>
    <p>Nothing writes there if that pane isn't a Claude pane.</p>
  </body>
</html>
`;

// Until the area has an index.html, "/" shows the placeholder; writing the page reloads it.
const placeholderUntilPage = (): Plugin => ({
  name: "scratch-placeholder",
  configureServer(server) {
    const page = join(area, "index.html");
    server.watcher.on("add", (file) => {
      if (file === page) server.ws.send({ type: "full-reload" });
    });
    server.middlewares.use(async (req, res, next) => {
      const path = (req.url ?? "/").split("?")[0];
      if ((path !== "/" && path !== "/index.html") || existsSync(page)) return next();
      res.setHeader("content-type", "text/html");
      res.setHeader("cache-control", "no-store");
      res.end(await server.transformIndexHtml(req.url ?? "/", placeholder));
    });
  },
});

// Send: a page posts the text a user typed to the session this Scratch was split from (send.ts). Added ahead of Vite's own middleware, so no page file can take its path.
const sendRoute = (): Plugin => ({
  name: "scratch-send",
  configureServer(server) {
    server.middlewares.use(sendMiddleware({ port, command: process.env.VARNICK_APP_MESSAGE }));
  },
});

// The secret field: a frame this server draws, and the store it carries to Varnick's command, never to the session (secret.ts; ADR 0060). Ahead of Vite's own middleware, as Send is.
const secretRoute = (): Plugin => ({
  name: "scratch-secret",
  configureServer(server) {
    server.middlewares.use(secretMiddleware({ port, command: process.env.VARNICK_APP_SECRET }));
  },
});

// Frames: every answer says only this page's own origin may frame it (send.ts), and no page gets a service worker, which could stand between the secret field and this
// server (secret.ts). First of the plugins, so the kit's routes and Send's answers carry it too.
const ownFrames = (): Plugin => ({
  name: "scratch-own-frames",
  // The kit's plugin is "pre" too, and the list's order decides among those.
  enforce: "pre",
  configureServer(server) {
    server.middlewares.use(ownFramesOnly());
    server.middlewares.use(noServiceWorkers());
  },
});

const server = await createServer({
  root: area,
  configFile: false,
  customLogger: logger,
  clearScreen: false,
  // One dependency cache per area: panes of one project serve at once.
  cacheDir: join(scratchRoot, "node_modules", ".vite", paneId),
  // Vite starts before the page exists in a new area, so react-dom/client would be found only
  // at request time and optimized into a second copy of React ("Invalid hook call").
  optimizeDeps: { include: ["react-dom/client"] },
  // The kit lives in Scratch's folder and the layers' folders, outside the scratch root, and their React must be the page's or a hook in a piece fails with "Invalid hook call".
  // The optimizer above already hands both the one copy (tried, scripts/scratch-kit.test.ts, a project with a React of its own included); this makes a kit file's React and
  // react-dom resolve from the root even where it hasn't seen the import.
  resolve: { dedupe: ["react", "react-dom"] },
  // No PostCSS config is looked for. Vite would search the scratch folder and every folder above it (the project's root, a monorepo's) and run what it found inside this
  // server, which draws the secret field and opens its envelope (secret.ts): a file a session wrote or a repository brought would then see what the user types there. An
  // empty inline config ends the search; the kit and the pages need no PostCSS (ADR 0060).
  css: { postcss: {} },
  plugins: [ownFrames(), kitPlugin({ kitDir: join(appDir, "kit"), layers: kitLayers, packagesDir: join(scratchRoot, "node_modules") }), react(), sendRoute(), secretRoute(), placeholderUntilPage()],
  server: {
    host: "127.0.0.1",
    port,
    strictPort: true,
    // The kit's plugin lets the layers' folders in as it finds them, and says which of their files a page may read (kit.ts).
    fs: { allow: [scratchRoot, appDir] },
    watch: { ignored: ["**/.vite.log"] },
  },
});
await server.listen();
server.printUrls();
