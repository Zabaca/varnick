// make check-scratch-kit: Scratch's own server, started as Varnick starts it against a temporary project, and asked over real HTTP what a page gets: the kit by one name, one
// React shared by a page and the kit, the kit's stylesheet and script by path, and pages written before the kit loading as they always did. Needs Vite and React installed, so
// the first run fetches them (apps/scratch's packages by `bun install --frozen-lockfile`, React into the temporary project by Scratch itself): a local check, not part of the
// offline build. Run it with the bun on PATH: the bundled one's signature refuses Vite's native module.
import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { freeze } from "../apps/scratch/skill/freeze";

const appDir = realpathSync(join(import.meta.dirname, "../apps/scratch"));
const project = realpathSync(mkdtempSync(join(tmpdir(), "scratch-kit-server-")));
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
    env: { PATH: process.env.PATH ?? "", HOME: process.env.HOME ?? "", PORT: String(port), VARNICK_PROJECT: project, VARNICK_SPLIT_FROM: "pane1" },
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

afterAll(() => {
  server?.kill();
  rmSync(project, { recursive: true, force: true });
});

const get = (path: string) => fetch(base + path);
/** The one URL of React a module imports, as Vite rewrote it: the optimized copy under the scratch root's cache. */
const reactOf = (code: string) => code.match(/\/deps\/react\.js\?v=\w+/)?.[0];

describe("a React page that uses the kit", () => {
  test("loads, and the page and the kit import the very same React", async () => {
    expect((await get("/kit-react/index.html")).status).toBe(200);
    const main = await (await get("/kit-react/main.tsx")).text();
    // The kit is resolved by its name, to a file in Scratch's own folder.
    expect(main).toContain(`/@fs${join(appDir, "kit/v1/index.jsx")}`);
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
