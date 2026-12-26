// make check-scratch-kit: Scratch's own server, started as Varnick starts it against a temporary project and a temporary HOME, and asked over real HTTP what only the real one
// shows: who may frame a page, whose code runs beside the secret field, and what a page can read of the disk. Needs Vite and React, so the first run fetches them
// (`bun install --frozen-lockfile` in apps/scratch; React by Scratch itself). Run it with the bun on PATH: the bundled one's signature refuses Vite's native module.
import { afterAll, beforeAll, expect, setDefaultTimeout, test } from "bun:test";
import { existsSync, realpathSync, symlinkSync } from "node:fs";
import { join } from "node:path";
import { put, removeTempFolders, tempFolder } from "./kit-test-helpers";

setDefaultTimeout(30_000);

const appDir = realpathSync(join(import.meta.dirname, "../apps/scratch"));
const project = tempFolder("scratch-kit-server-");
const home = tempFolder("scratch-kit-home-");
const userKit = join(home, ".varnick/kit");
const projectKit = join(project, ".varnick/kit");
const area = join(project, ".varnick/scratch/pane1");
const postcssMarker = join(home, "postcss-ran");

let server: ReturnType<typeof Bun.spawn> | undefined;
let base = "";
const get = (path: string, headers: Record<string, string> = {}) => fetch(base + path, { headers });

beforeAll(async () => {
  if (!existsSync(join(appDir, "node_modules/vite"))) throw new Error("Run `bun install --frozen-lockfile` in apps/scratch first.");
  const probe = Bun.serve({ port: 0, fetch: () => new Response("") });
  const port = probe.port;
  probe.stop(true);
  base = `http://127.0.0.1:${port}`;

  // A PostCSS config wherever Vite would look for one: where a session writes, and where a repository could bring one.
  const config = `require("node:fs").writeFileSync(${JSON.stringify(postcssMarker)}, "ran");\nmodule.exports = { plugins: [] };\n`;
  for (const folder of [area, join(area, ".."), project]) put(folder, { "postcss.config.cjs": config });
  put(area, { "page.css": "p { color: rebeccapurple; }\n" });
  // Each layer holds a link out of it: the user's to a folder elsewhere, the project's (which a clone brings) up to the project.
  put(join(project, "outside"), { "secret.txt": "outside" });
  put(userKit, { "tokens.css": ":root {}\n", "catalog.md": "- **A**: x\n" });
  put(projectKit, { "tokens.css": ":root {}\n" });
  symlinkSync(join(project, "outside"), join(userKit, "out"));
  symlinkSync("../..", join(projectKit, "up"));

  server = Bun.spawn([process.execPath, "run", join(appDir, "server.ts")], {
    cwd: appDir,
    env: {
      PATH: process.env.PATH ?? "",
      HOME: home,
      // HOME is a temporary one; bun keeps reading the packages it already fetched from its own cache.
      BUN_INSTALL_CACHE_DIR: process.env.BUN_INSTALL_CACHE_DIR ?? join(process.env.BUN_INSTALL ?? join(process.env.HOME ?? "", ".bun"), "install", "cache"),
      PORT: String(port),
      VARNICK_PROJECT: project,
      VARNICK_SPLIT_FROM: "pane1",
    },
    stdout: "ignore",
    stderr: "pipe",
  });
  for (const deadline = Date.now() + 180_000; ; await Bun.sleep(200)) {
    if (Date.now() > deadline) throw new Error("Scratch's server didn't answer in three minutes.");
    if (server.exitCode !== null) throw new Error(`Scratch's server exited with ${server.exitCode}: ${await new Response(server.stderr as ReadableStream).text()}`);
    if (await get("/").then((answer) => answer.ok, () => false)) break;
  }
}, 200_000);

afterAll(() => {
  server?.kill();
  removeTempFolders();
});

test("every answer keeps to frames of its own origin, since a press on a page is the user's word, and no page gets a service worker", async () => {
  for (const path of ["/", "/__varnick/kit/v1/kit.js", "/__varnick/send", "/no-such-file.js"]) {
    const { headers } = await get(path);
    expect([path, headers.get("content-security-policy"), headers.get("x-frame-options")]).toEqual([path, "frame-ancestors 'self'", "SAMEORIGIN"]);
  }
  expect((await get("/sw.js", { "service-worker": "script" })).status).toBe(403);
});

test("the secret field's frame keeps its own policy on the real server, and is given only to a frame's load", async () => {
  const frame = await get("/__varnick/secret?dest=keychain:example", { "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" });
  expect(frame.headers.get("content-security-policy")).toMatch(/sandbox allow-scripts(;|$)/);
  expect(frame.headers.get("cache-control")).toBe("no-store");
  // Started with no VARNICK_APP_SECRET, it has nowhere to put a value, so it draws no field.
  expect(await frame.text()).not.toContain('type="password"');
  expect((await get("/__varnick/secret?dest=keychain:example")).status).toBe(403);
});

test("a PostCSS config of a session's or a repository's is never run by the server that draws the secret field", async () => {
  for (const path of ["/page.css", "/page.css?import"]) expect(await (await get(path)).text()).toContain("rebeccapurple");
  expect(existsSync(postcssMarker)).toBe(false);
});

test("a page reads nothing outside a layer's folder through it, by a link, a path or other letters", async () => {
  expect((await get(`/@fs${join(userKit, "tokens.css")}`)).status).toBe(200);
  const paths = [
    `/@fs${userKit}/out/secret.txt`,
    `/@fs${userKit}/out/secret.txt?raw`,
    `/@fs${userKit}/%6fut/secret.txt`,
    `/@fs${userKit}/OUT/secret.txt`,
    `/@fs${userKit.replace(".varnick/kit", ".VARNICK/KIT")}/out/secret.txt`,
    `/@fs${projectKit}/up/outside/secret.txt`,
    `/@fs${userKit}/catalog.md`,
    "/@fs/etc/hosts",
    "/__varnick/kit/v1/..%2f..%2fserver.ts",
  ];
  for (const path of paths) expect([path, [403, 404].includes((await get(path)).status)]).toEqual([path, true]);
});
