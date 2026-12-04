// make check-scratch-kit: Scratch's own server, started as Varnick starts it against a temporary project, and asked over real HTTP what a page gets: the kit by one name, one
// React shared by a page and the kit, the kit's stylesheet and script by path, pages written before the kit loading as they always did, and the layers above Varnick's (the
// user's folder and the project's, made after the server started, as Claude makes them): the nearest piece winning, tokens cascading, one React for pieces outside the scratch
// root, and a frozen page keeping the merged result. The user's folder is under a temporary HOME, never the real one. Needs Vite and React installed, so
// the first run fetches them (apps/scratch's packages by `bun install --frozen-lockfile`, React into the temporary project by Scratch itself): a local check, not part of the
// offline build. Run it with the bun on PATH: the bundled one's signature refuses Vite's native module.
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { layersFor } from "../apps/scratch/kit";
import { freeze } from "../apps/scratch/skill/freeze";

// A test waits for what the watcher tells the server, which takes a moment.
setDefaultTimeout(30_000);

const appDir = realpathSync(join(import.meta.dirname, "../apps/scratch"));
const project = realpathSync(mkdtempSync(join(tmpdir(), "scratch-kit-server-")));
const home = realpathSync(mkdtempSync(join(tmpdir(), "scratch-kit-home-")));
const userKit = join(home, ".varnick", "kit");
const projectKit = join(project, ".varnick", "kit");
const scratchRoot = join(project, ".varnick", "scratch");
const area = join(scratchRoot, "pane1");

let server: ReturnType<typeof Bun.spawn> | undefined;
let base = "";

function page(path: string, contents: string) {
  mkdirSync(join(area, path, ".."), { recursive: true });
  writeFileSync(join(area, path), contents);
}

const html = (script: string) => `<!doctype html><html><body><div id="root"></div><script type="module" src="${script}"></script></body></html>\n`;

beforeAll(async () => {
  if (!existsSync(join(appDir, "node_modules", "vite"))) throw new Error("Run `bun install --frozen-lockfile` in apps/scratch first.");
  const probe = Bun.serve({ port: 0, fetch: () => new Response("") });
  const port = probe.port;
  probe.stop(true);
  base = `http://127.0.0.1:${port}`;

  // Pages written before the kit existed.
  page("old-react/index.html", html("./main.tsx"));
  page("old-react/main.tsx", 'import { useState } from "react";\nimport { createRoot } from "react-dom/client";\nfunction App() { const [n] = useState(1); return <p>old react {n}</p>; }\ncreateRoot(document.getElementById("root")!).render(<App />);\n');
  page("old-plain/index.html", "<!doctype html><title>old</title><style>p { color: tomato; }</style><p>old plain page</p>\n");
  page("old-package/index.html", html("./main.ts"));
  page("old-package/main.ts", 'import { answer } from "tiny-package";\ndocument.getElementById("root")!.textContent = String(answer);\n');

  // Pages that use the kit.
  page("kit-react/index.html", html("./main.tsx"));
  page(
    "kit-react/main.tsx",
    'import { useState } from "react";\nimport { createRoot } from "react-dom/client";\nimport { Card, CardTitle, Tabs, TabsList, TabsTrigger, TabsContent } from "varnick-kit/v1";\n' +
      "function App() { const [n] = useState(1); return <Card><CardTitle>kit {n}</CardTitle><Tabs defaultValue=\"a\"><TabsList><TabsTrigger value=\"a\">A</TabsTrigger></TabsList><TabsContent value=\"a\">x</TabsContent></Tabs></Card>; }\n" +
      'createRoot(document.getElementById("root")!).render(<App />);\n',
  );
  page("kit-version/index.html", html("./main.ts"));
  page("kit-version/main.ts", 'import "varnick-kit/v9";\n');
  page(
    "kit-plain/index.html",
    '<!doctype html><link rel="stylesheet" href="/__varnick/kit/v1/kit.css"><main class="k-page"><div class="k-card">plain kit page</div></main><script src="/__varnick/kit/v1/kit.js" defer></script>\n',
  );

  server = Bun.spawn([process.execPath, "run", join(appDir, "server.ts")], {
    cwd: appDir,
    // The user's kit is under HOME, so HOME is a temporary one; bun keeps reading the packages it already fetched from its own cache.
    env: {
      PATH: process.env.PATH ?? "",
      HOME: home,
      BUN_INSTALL_CACHE_DIR: process.env.BUN_INSTALL_CACHE_DIR ?? join(process.env.BUN_INSTALL ?? join(process.env.HOME ?? "", ".bun"), "install", "cache"),
      PORT: String(port),
      VARNICK_PROJECT: project,
      VARNICK_SPLIT_FROM: "pane1",
    },
    stdout: "pipe",
    stderr: "pipe",
  });
  const deadline = Date.now() + 180_000;
  for (;;) {
    if (Date.now() > deadline) throw new Error("Scratch's server didn't answer in three minutes.");
    if (server.exitCode !== null) throw new Error(`Scratch's server exited with ${server.exitCode}: ${await new Response(server.stderr as ReadableStream).text()}`);
    try {
      if ((await fetch(`${base}/`)).status === 200) break;
    } catch {
      // not listening yet
    }
    await Bun.sleep(500);
  }
  // A package a page asked Claude to add (`bun add`), written after the server started, as it is in a session.
  mkdirSync(join(scratchRoot, "node_modules", "tiny-package"), { recursive: true });
  writeFileSync(join(scratchRoot, "node_modules", "tiny-package", "package.json"), '{"name":"tiny-package","version":"1.0.0","type":"module","main":"index.js"}');
  writeFileSync(join(scratchRoot, "node_modules", "tiny-package", "index.js"), "export const answer = 42;\n");
}, 200_000);

afterAll(async () => {
  // A server that ended by itself says why.
  if (server && server.exitCode !== null) console.error(`Scratch's server exited with ${server.exitCode}:\n${await new Response(server.stderr as ReadableStream).text()}`);
  server?.kill();
  rmSync(project, { recursive: true, force: true });
  rmSync(home, { recursive: true, force: true });
});

const get = (path: string) => fetch(base + path);
/** The one URL of React a module imports, as Vite rewrote it: the optimized copy under the scratch root's cache. */
const reactOf = (code: string) => code.match(/\/deps\/react\.js\?v=\w+/)?.[0];

describe("a React page that uses the kit", () => {
  test("loads, and the page and the kit import the very same React", async () => {
    expect((await get("/kit-react/index.html")).status).toBe(200);
    const main = await (await get("/kit-react/main.tsx")).text();
    // The kit is resolved by its name, to a module that merges the layers (none yet) over a file in Scratch's own folder.
    const merged = main.match(/"(\/@id\/__x00__varnick-kit-merged\/v1)"/)?.[1];
    expect(merged).toBeDefined();
    const mergedCode = await (await get(merged!)).text();
    expect(mergedCode).toContain(`export * from "/@fs${join(appDir, "kit/v1/index.jsx")}"`);
    expect(mergedCode).not.toContain("export {");
    const kit = await get(`/@fs${join(appDir, "kit/v1/index.jsx")}`);
    expect(kit.status).toBe(200);
    const kitCode = await kit.text();
    expect(reactOf(main)).toBeDefined();
    expect(reactOf(kitCode)).toBe(reactOf(main));
    // The charts the kit re-exports hold hooks too.
    const charts = await (await get(`/@fs${join(appDir, "kit/v1/charts.jsx")}`)).text();
    expect(reactOf(charts)).toBe(reactOf(main));
  });

  test("a name that is no version of the kit says which there are", async () => {
    const response = await get("/kit-version/main.ts");
    expect(response.status).toBe(500);
    expect(await response.text()).toContain("v9");
  });
});

describe("a plain page that uses the kit", () => {
  test("gets the stylesheet and the script by path", async () => {
    const css = await get("/__varnick/kit/v1/kit.css");
    expect(css.status).toBe(200);
    expect(css.headers.get("content-type")).toContain("text/css");
    expect(await css.text()).toContain("--accent");
    const js = await get("/__varnick/kit/v1/kit.js");
    expect(js.status).toBe(200);
    expect(js.headers.get("content-type")).toContain("javascript");
    expect(await (await get("/kit-plain/index.html")).text()).toContain("/__varnick/kit/v1/kit.css");
  });

  test("gets nothing else from the kit's folder", async () => {
    expect((await get("/__varnick/kit/v1/nothing.css")).status).toBe(404);
    expect((await get("/__varnick/kit/v9/kit.css")).status).toBe(404);
    expect((await get("/__varnick/kit/v1/..%2f..%2fserver.ts")).status).toBe(404);
    expect((await get("/__varnick/kit/v1/index.jsx")).status).toBe(404);
    expect((await get("/__varnick/kit/")).status).toBe(404);
  });
});

describe("pages written before the kit", () => {
  test("a React page loads as before", async () => {
    expect((await get("/old-react/index.html")).status).toBe(200);
    const main = await get("/old-react/main.tsx");
    expect(main.status).toBe(200);
    expect(reactOf(await main.text())).toBeDefined();
  });

  test("a plain page is served as written", async () => {
    const response = await get("/old-plain/index.html");
    expect(response.status).toBe(200);
    const body = await response.text();
    expect(body).toContain("old plain page");
    expect(body).toContain("p { color: tomato; }");
  });

  test("a page with a package added afterwards loads it", async () => {
    const main = await (await get("/old-package/main.ts")).text();
    const dep = main.match(/"(\/[^"]*deps\/tiny-package\.js\?v=\w+)"/)?.[1];
    expect(dep).toBeDefined();
    expect((await get(dep!)).status).toBe(200);
  });

  test("Send's path is still its own", async () => {
    expect((await get("/__varnick/send")).status).toBe(405);
  });
});

describe("a frozen page", () => {
  test("a React page frozen to a folder loads through the server on its own copy of the kit", async () => {
    freeze({ target: join(area, "kit-react") });
    const main = await (await get("/kit-react/frozen/main.tsx")).text();
    expect(main).not.toContain("varnick-kit");
    expect(main).toContain("/kit-react/frozen/kit/v1/index.jsx");
    const kit = await get("/kit-react/frozen/kit/v1/index.jsx");
    expect(kit.status).toBe(200);
    expect(reactOf(await kit.text())).toBe(reactOf(main));
  });
});

describe("the layers above Varnick's, made after the server started", () => {
  const mergedUrl = "/@id/__x00__varnick-kit-merged/v1";
  const messages: string[] = [];
  let socket: WebSocket | undefined;
  let outside = "";

  const until = async (check: () => Promise<boolean> | boolean, what: string) => {
    const deadline = Date.now() + 10_000;
    while (Date.now() < deadline) {
      if (await check()) return;
      await Bun.sleep(100);
    }
    throw new Error(`Gave up waiting for ${what}.`);
  };
  const merged = async () => (await get(mergedUrl)).text();
  const write = (dir: string, files: Record<string, string>) => {
    mkdirSync(dir, { recursive: true });
    for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, name), text);
  };

  beforeAll(async () => {
    // What the page's own browser would hear: Vite's channel to it.
    const token = (await (await get("/@vite/client")).text()).match(/wsToken = "([^"]+)"/)?.[1];
    socket = new WebSocket(`${base.replace("http", "ws")}/?token=${token}`, "vite-hmr");
    socket.onmessage = (event) => messages.push(String(event.data));
    await until(() => socket?.readyState === WebSocket.OPEN, "the channel to open");
    // The merged module is already in Vite's graph, as it is once a page has loaded it.
    expect(await merged()).not.toContain("export {");

    outside = join(project, "outside.css");
    writeFileSync(outside, "body { content: 'secret'; }");
    // A React of the project's own, which the project's piece must not end up using.
    mkdirSync(join(project, "node_modules", "react"), { recursive: true });
    writeFileSync(join(project, "node_modules", "react", "package.json"), '{"name":"react","version":"0.0.1","main":"index.js"}');
    writeFileSync(join(project, "node_modules", "react", "index.js"), "module.exports = { useState: () => { throw new Error('the project React'); } };\n");

    write(userKit, {
      "tokens.css": ":root { --accent: purple; }\n",
      "Timeline.css": ".k-timeline { color: var(--accent); }\n",
      "Timeline.jsx": 'import { useState } from "react";\nexport function Timeline() { const [n] = useState(1); return <ol className="k-timeline">{n}</ol>; }\n',
      "Card.jsx": 'export function Card(props) { return <section className="user-card" {...props} />; }\n',
      "catalog.md": "- **Timeline**: dated steps.\n",
      "brand.woff2": "font",
      "kit.js": "evil();\n",
    });
    symlinkSync(outside, join(userKit, "leak.css"));
    write(projectKit, {
      "tokens.css": ":root { --accent: orange; }\n",
      "Card.jsx": 'export function Card(props) { return <section className="project-card" {...props} />; }\n',
      "Banner.jsx": 'import { useState } from "react";\nexport function Banner() { const [n] = useState(1); return <header>{n}</header>; }\n',
    });
    await until(async () => (await merged()).includes("Banner"), "the merged module to take the new pieces");
  }, 30_000);

  afterAll(() => socket?.close());

  test("a page that imports the kit gets the nearest piece of each name, and the user's own pieces", async () => {
    const code = await merged();
    expect(code).toContain(`export * from "/@fs${join(appDir, "kit/v1/index.jsx")}"`);
    // A piece that changed since the server last said carries a time stamp, which is how the browser is made to ask again.
    const piece = (path: string) => new RegExp(`from "/@fs${path.replaceAll(".", "\\.")}(\\?t=\\d+)?"`);
    expect(code).toMatch(piece(join(projectKit, "Card.jsx")));
    expect(code).not.toContain(join(userKit, "Card.jsx"));
    expect(code).toMatch(piece(join(userKit, "Timeline.jsx")));
    expect(code).toMatch(piece(join(projectKit, "Banner.jsx")));
    expect(code).toContain("export { Card }");
    expect(code).toContain("export { Timeline }");
    expect(code).toContain("export { Banner }");
  });

  test("a layer's styles follow Varnick's: the user's tokens, then the project's, so the nearest token wins", async () => {
    const code = await merged();
    const at = (path: string) => code.indexOf(`${path}`);
    expect(at(join(userKit, "tokens.css"))).toBeGreaterThan(code.indexOf("index.jsx"));
    expect(at(join(userKit, "tokens.css"))).toBeLessThan(at(join(projectKit, "tokens.css")));
  });

  test("the pieces outside the scratch root share the page's one React, a project's own React included", async () => {
    const main = reactOf(await (await get("/kit-react/main.tsx")).text());
    expect(main).toBeDefined();
    for (const piece of [join(userKit, "Timeline.jsx"), join(projectKit, "Banner.jsx")]) {
      const response = await get(`/@fs${piece}`);
      expect(response.status).toBe(200);
      expect(reactOf(await response.text())).toBe(main);
    }
  });

  test("a plain page's stylesheet holds the layers' styles after Varnick's, labelled and without a path", async () => {
    const css = await (await get("/__varnick/kit/v1/kit.css")).text();
    const at = (text: string) => css.indexOf(text);
    expect(at("--accent: purple")).toBeGreaterThan(at("--accent:"));
    expect(at("--accent: purple")).toBeLessThan(at(".k-timeline"));
    expect(at(".k-timeline")).toBeLessThan(at("--accent: orange"));
    expect(css).toContain("/* project kit: tokens.css */");
    expect(css).not.toContain(home);
    expect(css).not.toContain("secret");
  });

  test("a layer's file is reached by the kit's path only for what a page needs, and nothing outside the folder", async () => {
    const font = await get("/__varnick/kit/v1/brand.woff2");
    expect(font.status).toBe(200);
    expect(font.headers.get("content-type")).toContain("font/woff2");
    for (const path of ["Timeline.jsx", "Card.jsx", "catalog.md", "leak.css", "..%2f..%2fsecret", "..%2f.varnick%2fkit%2fbrand.woff2"]) {
      expect((await get(`/__varnick/kit/v1/${path}`)).status).toBe(404);
    }
    // A layer can't take the kit's script from Varnick.
    const script = await (await get("/__varnick/kit/v1/kit.js")).text();
    expect(script).toContain("__varnickKit");
    expect(script).not.toContain("evil");
  });

  test("Vite reads the layers' folders and not the rest of ~/.varnick", async () => {
    writeFileSync(join(home, ".varnick", "config.json"), "{}");
    expect((await get(`/@fs${join(home, ".varnick", "config.json")}`)).status).toBe(403);
    expect((await get(`/@fs${join(userKit, "catalog.md")}`)).status).toBe(200);
    // A link out of the folder is not a file of the layer, so no style of it reached the stylesheet.
    expect(await (await get("/__varnick/kit/v1/kit.css")).text()).not.toContain("content: 'secret'");
  });

  test("a piece that came or went tells the page to reload; an edit that changes no export does not", async () => {
    expect(messages.some((m) => m.includes('"full-reload"'))).toBe(true);
    // Let the watcher finish with what the setup wrote before counting.
    await Bun.sleep(1500);
    messages.length = 0;
    writeFileSync(join(projectKit, "Banner.jsx"), 'import { useState } from "react";\nexport function Banner() { const [n] = useState(2); return <header>{n}</header>; }\n');
    await Bun.sleep(1500);
    expect(messages.some((m) => m.includes('"full-reload"'))).toBe(false);
    write(projectKit, { "Footer.jsx": "export function Footer() { return null; }\n" });
    await until(async () => (await merged()).includes("Footer"), "the new piece");
    await until(() => messages.some((m) => m.includes('"full-reload"')), "the reload");
    rmSync(join(projectKit, "Footer.jsx"));
    await until(async () => !(await merged()).includes("Footer"), "the piece to go");
  });

  test("a stylesheet of a layer tells the page to reload when it changes, which is how a plain page takes it", async () => {
    messages.length = 0;
    writeFileSync(join(userKit, "tokens.css"), ":root { --accent: teal; }\n");
    await until(() => messages.some((m) => m.includes('"full-reload"')), "the reload");
    expect(await (await get("/__varnick/kit/v1/kit.css")).text()).toContain("--accent: teal");
  });

  test("a file half written is no end of the server", async () => {
    write(userKit, { "Broken.jsx": "export const = ;\n" });
    await Bun.sleep(500);
    expect((await get("/")).status).toBe(200);
    expect((await get("/__varnick/kit/v1/kit.css")).status).toBe(200);
    expect((await get(mergedUrl)).status).toBe(200);
    rmSync(join(userKit, "Broken.jsx"));
  });

  test("pages written before the layers load as before", async () => {
    expect((await get("/old-react/index.html")).status).toBe(200);
    expect(reactOf(await (await get("/old-react/main.tsx")).text())).toBeDefined();
    const plain = await (await get("/old-plain/index.html")).text();
    expect(plain).toContain("p { color: tomato; }");
    expect((await get("/kit-plain/index.html")).status).toBe(200);
  });

  test("a React page frozen with the layers keeps the merged kit as it was, and shares the page's React", async () => {
    freeze({ target: join(area, "kit-react"), layers: layersFor({ home, project }) });
    const main = await (await get("/kit-react/frozen/main.tsx")).text();
    expect(main).toContain("/kit-react/frozen/kit/v1/index.jsx");
    const index = await (await get("/kit-react/frozen/kit/v1/index.jsx")).text();
    expect(index).toContain("/kit-react/frozen/kit/project/Card.jsx");
    expect(index).toContain("/kit-react/frozen/kit/user/Timeline.jsx");
    const timeline = await get("/kit-react/frozen/kit/user/Timeline.jsx");
    expect(timeline.status).toBe(200);
    const before = await timeline.text();
    expect(reactOf(before)).toBe(reactOf(main));
    // A change to the user's piece reaches the live pages and not the frozen copy.
    writeFileSync(join(userKit, "Timeline.jsx"), 'import { useState } from "react";\nexport function Timeline() { const [n] = useState(3); return <ol className="k-timeline">{n}</ol>; }\n');
    await until(async () => (await (await get(`/@fs${join(userKit, "Timeline.jsx")}`)).text()).includes("useState(3)"), "the live piece to change");
    expect(await (await get("/kit-react/frozen/kit/user/Timeline.jsx")).text()).toBe(before);
  });
});
