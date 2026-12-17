// make check-scratch-kit: Scratch's own server, started as Varnick starts it against a temporary project, and asked over real HTTP what a page gets: the kit by one name, one
// React shared by a page and the kit, the kit's stylesheet and script by path, pages written before the kit loading as they always did, and the layers above Varnick's (the
// user's folder and the project's, made after the server started, as Claude makes them): the nearest piece winning, tokens cascading, one React for pieces outside the scratch
// root, and a frozen page keeping the merged result. The user's folder is under a temporary HOME, never the real one. Needs Vite and React installed, so
// the first run fetches them (apps/scratch's packages by `bun install --frozen-lockfile`, React into the temporary project by Scratch itself): a local check, not part of the
// offline build. Run it with the bun on PATH: the bundled one's signature refuses Vite's native module.
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from "bun:test";
import { existsSync, mkdirSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { layersFor } from "../apps/scratch/kit";
import { put, removeTempFolders, tempFolder } from "./kit-test-helpers";
import { freeze } from "../apps/scratch/skill/freeze";

// A test waits for what the watcher tells the server, which takes a moment.
setDefaultTimeout(30_000);

const appDir = realpathSync(join(import.meta.dirname, "../apps/scratch"));
const project = tempFolder("scratch-kit-server-");
const home = tempFolder("scratch-kit-home-");
const userKit = join(home, ".varnick", "kit");
const projectKit = join(project, ".varnick", "kit");
const scratchRoot = join(project, ".varnick", "scratch");
const area = join(scratchRoot, "pane1");
const postcssMarker = join(home, "postcss-ran");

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

  // A PostCSS config planted wherever Vite would look for one: the scratch folder a session writes, the scratch root, and the project's own root, as a repository could
  // bring one. Each would write its marker from inside Scratch's server if it ran (ADR 0060); a page with a stylesheet of its own is what would set it off.
  for (const folder of [area, scratchRoot, project]) {
    mkdirSync(folder, { recursive: true });
    writeFileSync(join(folder, "postcss.config.cjs"), `require("node:fs").writeFileSync(${JSON.stringify(postcssMarker)}, "ran in " + __dirname);\nmodule.exports = { plugins: [] };\n`);
  }
  page("styled/index.html", '<!doctype html><link rel="stylesheet" href="./page.css"><p>styled</p>\n');
  page("styled/page.css", "p { color: rebeccapurple; }\n");
  page("styled/main.ts", 'import "./page.css";\n');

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

  // Pages that turn the markup layer on: the hook on the body of a plain page, and in the HTML a React page is mounted in.
  page(
    "kit-markup-plain/index.html",
    '<!doctype html><html><head><title>marked</title></head><body data-kit-markup="draft"><p>plain page with the hook</p><script src="/__varnick/kit/v1/kit.js" defer></script></body></html>\n',
  );
  page("kit-markup-react/index.html", '<!doctype html><html><body data-kit-markup="draft"><div id="root"></div><script type="module" src="./main.tsx"></script></body></html>\n');
  page(
    "kit-markup-react/main.tsx",
    'import { createRoot } from "react-dom/client";\nimport { Card } from "varnick-kit/v1";\ncreateRoot(document.getElementById("root")!).render(<Card>react page with the hook</Card>);\n',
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
  removeTempFolders();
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

  test("v1 and v2 are both served: v1's page is still a reading column, v2's fills the pane", async () => {
    const width = async (version: string) => (await (await get(`/__varnick/kit/${version}/kit.css`)).text()).match(/\.k-page \{([^}]*)\}/)?.[1] ?? "";
    expect(await width("v1")).toContain("max-width: 44rem");
    expect(await width("v2")).not.toContain("max-width");
    expect((await get("/__varnick/kit/v2/kit.js")).status).toBe(200);
    expect((await get("/__varnick/kit/v2/markup.css")).status).toBe(200);
  });

  test("a page with the markup hook gets the layer's stylesheet by path, and the script that loads it", async () => {
    const sheet = await get("/__varnick/kit/v1/markup.css");
    expect(sheet.status).toBe(200);
    expect(sheet.headers.get("content-type")).toContain("text/css");
    expect(await sheet.text()).toContain(".k-mk");
    const script = await (await get("/__varnick/kit/v1/kit.js")).text();
    expect(script).toContain("data-kit-markup");
    expect(script).toContain("/__varnick/kit/v1/markup.css");
    const plain = await get("/kit-markup-plain/index.html");
    expect(plain.status).toBe(200);
    expect(await plain.text()).toContain('data-kit-markup="draft"');
  });

  test("a React page with the hook loads, and gets the very same script through the kit", async () => {
    const html = await get("/kit-markup-react/index.html");
    expect(html.status).toBe(200);
    expect(await html.text()).toContain('data-kit-markup="draft"');
    expect((await get("/kit-markup-react/main.tsx")).status).toBe(200);
    const kit = await (await get(`/@fs${join(appDir, "kit/v1/index.jsx")}`)).text();
    expect(kit).toContain("kit.js");
    expect((await get(`/@fs${join(appDir, "kit/v1/kit.js")}`)).status).toBe(200);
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

  test("a page, the kit's files and Send's answers all keep to frames of their own origin (a press on a page is the user's word)", async () => {
    for (const path of ["/", "/__varnick/kit/v1/kit.js", "/__varnick/send", "/no-such-file.js"]) {
      const answer = await get(path);
      expect([path, answer.headers.get("content-security-policy")]).toEqual([path, "frame-ancestors 'self'"]);
      expect([path, answer.headers.get("x-frame-options")]).toEqual([path, "SAMEORIGIN"]);
    }
  });

  test("a PostCSS config in the scratch folder, the scratch root or the project is never run by the server: no code of a session's or a repository's gets in beside the secret field", async () => {
    const linked = await get("/styled/page.css");
    expect(linked.status).toBe(200);
    expect(await linked.text()).toContain("rebeccapurple");
    // As a module's import too, which is the path Vite runs its CSS plugins on.
    const imported = await get("/styled/page.css?import");
    expect(imported.status).toBe(200);
    expect(await imported.text()).toContain("rebeccapurple");
    expect((await get("/styled/main.ts")).status).toBe(200);
    expect(existsSync(postcssMarker)).toBe(false);
  });

  test("the secret field's frame is the real server's: of no origin, given only to a frame's own load, with no field from a server Varnick gave no command, and no service worker for any page (ADR 0060)", async () => {
    const asFrame = { "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" };
    const frame = await fetch(`${base}/__varnick/secret?dest=keychain:example`, { headers: asFrame });
    expect(frame.status).toBe(200);
    const policy = frame.headers.get("content-security-policy") ?? "";
    expect(policy).toContain("sandbox allow-scripts");
    expect(policy).not.toContain("allow-same-origin");
    expect(policy).toContain("frame-ancestors 'self'");
    expect(frame.headers.get("cache-control")).toBe("no-store");
    // This server was started with no VARNICK_APP_SECRET, as one an older Varnick started is.
    const body = await frame.text();
    expect(body).toContain("started before Varnick could take a secret");
    expect(body).not.toContain('type="password"');
    expect((await get("/__varnick/secret?dest=keychain:example")).status).toBe(403);
    const post = await fetch(`${base}/__varnick/secret`, { method: "POST", headers: { "content-type": "application/json", "sec-fetch-site": "cross-site" }, body: "{}" });
    expect(post.status).toBe(403);
    expect((await fetch(`${base}/sw.js`, { headers: { "service-worker": "script" } })).status).toBe(403);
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

const mergedUrl = "/@id/__x00__varnick-kit-merged/v1";
const merged = async () => (await get(mergedUrl)).text();
const until = async (check: () => Promise<boolean> | boolean, what: string) => {
  const deadline = Date.now() + 10_000;
  while (Date.now() < deadline) {
    if (await check()) return;
    await Bun.sleep(100);
  }
  throw new Error(`Gave up waiting for ${what}.`);
};

/**
 * Waits until the server's one-second poll has gone quiet: two polls' worth of time with no new message. A fixed sleep guesses that the poll has already looked at what was just
 * written, and under load it hasn't (the poll runs when the event loop gets to it), so a late look landed after the messages were cleared or the "no reload" was asserted.
 */
const quiet = async (messages: string[]) => {
  let seen = messages.length;
  for (let calm = 0; calm < 2; ) {
    await Bun.sleep(1100);
    if (messages.length === seen) calm++;
    else {
      seen = messages.length;
      calm = 0;
    }
  }
};

describe("the layers above Varnick's, made after the server started", () => {
  const messages: string[] = [];
  let socket: WebSocket | undefined;
  let outside = "";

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

    put(userKit, {
      "tokens.css": ":root { --accent: purple; }\n",
      "Timeline.css": ".k-timeline { color: var(--accent); }\n@font-face { font-family: Brand; src: url(./brand.woff2) format(\"woff2\"); }\n",
      "Timeline.jsx": 'import { useState } from "react";\nexport function Timeline() { const [n] = useState(1); return <ol className="k-timeline">{n}</ol>; }\n',
      "Card.jsx": 'export function Card(props) { return <section className="user-card" {...props} />; }\n',
      "catalog.md": "- **Timeline**: dated steps.\n",
      "brand.woff2": "the user's font",
      "kit.js": "evil();\n",
    });
    symlinkSync(outside, join(userKit, "leak.css"));
    put(projectKit, {
      "tokens.css": ":root { --accent: orange; }\n@font-face { font-family: Brand; src: url(./brand.woff2); }\n",
      "brand.woff2": "the project's font",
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
    expect(css).not.toContain("content: 'secret'"); // the linked file's line: the kit's own stylesheet has a piece named for a secret (SecretField)
  });

  test("a layer's file is reached by its layer's path only for what a page needs, and nothing outside the folder", async () => {
    const font = await get("/__varnick/kit/user/brand.woff2");
    expect(font.status).toBe(200);
    expect(font.headers.get("content-type")).toContain("font/woff2");
    expect(await font.text()).toBe("the user's font");
    for (const path of ["user/Timeline.jsx", "user/Card.jsx", "user/catalog.md", "user/leak.css", "user/..%2f..%2fsecret", "user/..%2f.varnick%2fkit%2fbrand.woff2", "user/sub%2fa.css", "v1/brand.woff2", "v1/Timeline.css"]) {
      expect((await get(`/__varnick/kit/${path}`)).status).toBe(404);
    }
    // A layer can't take the kit's script from Varnick.
    const script = await (await get("/__varnick/kit/v1/kit.js")).text();
    expect(script).toContain("__varnickKit");
    expect(script).not.toContain("evil");
  });

  test("two layers' fonts of one name stay apart: each stylesheet names its own layer's file", async () => {
    const css = await (await get("/__varnick/kit/v1/kit.css")).text();
    expect(css).toContain('url(/__varnick/kit/user/brand.woff2) format("woff2")');
    expect(css).toContain("url(/__varnick/kit/project/brand.woff2)");
    expect(await (await get("/__varnick/kit/project/brand.woff2")).text()).toBe("the project's font");
    expect(await (await get("/__varnick/kit/user/brand.woff2")).text()).toBe("the user's font");
  });

  test("Vite reads the layers' folders and not the rest of ~/.varnick", async () => {
    writeFileSync(join(home, ".varnick", "config.json"), "{}");
    expect((await get(`/@fs${join(home, ".varnick", "config.json")}`)).status).toBe(403);
    expect((await get(`/@fs${join(userKit, "Timeline.css")}`)).status).toBe(200);
    expect((await get(`/@fs${join(userKit, "catalog.md")}`)).status).toBe(403);
    // A link out of the folder is not a file of the layer, so no style of it reached the stylesheet.
    expect(await (await get("/__varnick/kit/v1/kit.css")).text()).not.toContain("content: 'secret'");
  });

  test("a piece that came or went tells the page to reload; an edit that changes no export does not", async () => {
    expect(messages.some((m) => m.includes('"full-reload"'))).toBe(true);
    // Let the watcher finish with what the setup wrote before counting.
    await quiet(messages);
    messages.length = 0;
    writeFileSync(join(projectKit, "Banner.jsx"), 'import { useState } from "react";\nexport function Banner() { const [n] = useState(2); return <header>{n}</header>; }\n');
    await quiet(messages);
    expect(messages.some((m) => m.includes('"full-reload"'))).toBe(false);
    put(projectKit, { "Footer.jsx": "export function Footer() { return null; }\n" });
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

  test("a piece with an error is left out and said so, and no page that doesn't use it fails", async () => {
    put(userKit, { "Broken.jsx": "export const Broken = ;\n", "Lost.jsx": 'import "not-installed-anywhere";\nexport const Lost = 1;\n' });
    await until(async () => (await Bun.file(join(area, ".vite.log")).text()).includes("Lost.jsx"), "the server to say what it left out");
    const log = await Bun.file(join(area, ".vite.log")).text();
    expect(log).toContain("the user kit's Broken.jsx");
    expect(log).toContain("not-installed-anywhere");
    const code = await merged();
    expect(code).not.toContain("Broken");
    expect(code).not.toContain("Lost");
    expect(code).toContain("export { Timeline }");
    // The page of slice 1 still loads its kit, and so does the server.
    expect((await get("/")).status).toBe(200);
    expect((await get("/kit-react/main.tsx")).status).toBe(200);
    expect((await get(mergedUrl)).status).toBe(200);
    expect((await get("/__varnick/kit/v1/kit.css")).status).toBe(200);
    // Mended, the piece is back.
    put(userKit, { "Broken.jsx": "export const Broken = () => null;\n" });
    await until(async () => (await merged()).includes("Broken"), "the mended piece");
    rmSync(join(userKit, "Broken.jsx"));
    rmSync(join(userKit, "Lost.jsx"));
    await until(async () => !(await merged()).includes("Broken"), "the piece to go");
  });

  test("a piece builds on Varnick's own piece through Varnick's unmerged index, not the merged one it is part of", async () => {
    put(userKit, { "Fancy.jsx": 'import { Card } from "varnick-kit/v1/varnick";\nexport function Fancy() { return <Card />; }\n' });
    await until(async () => (await merged()).includes("Fancy"), "the piece");
    const code = await (await get(`/@fs${join(userKit, "Fancy.jsx")}`)).text();
    expect(code).toContain(`/@fs${join(appDir, "kit/v1/index.jsx")}`);
    expect(code).not.toContain("varnick-kit-merged");
    rmSync(join(userKit, "Fancy.jsx"));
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
    // Vite learns of the rewritten files from its watcher, a moment after.
    await until(async () => (await (await get("/kit-react/frozen/kit/v1/index.jsx")).text()).includes("kit/project/Card.jsx"), "Vite to see the frozen files");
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

describe("a layer's folder is no way to read what is outside it", () => {
  const forbidden = async (path: string) => expect((await get(path)).status).toBe(403);
  let outsideDir = "";

  beforeAll(() => {
    outsideDir = join(project, "outside-folder");
    mkdirSync(outsideDir, { recursive: true });
    writeFileSync(join(outsideDir, "secret.txt"), "outside secret");
    writeFileSync(join(project, "secret-in-project.txt"), "project secret");
    // The user's folder holds a link to a folder elsewhere, and the project's (which a clone brings) a link up to the project's own folder.
    symlinkSync(outsideDir, join(userKit, "out"));
    symlinkSync("../..", join(projectKit, "up"));
    mkdirSync(join(userKit, "sub"), { recursive: true });
    writeFileSync(join(userKit, "sub", "nested.css"), ".nested {}");
    writeFileSync(join(userKit, "Timeline.example.jsx"), "export default 1;\n");
    writeFileSync(join(userKit, "Timeline.example.css"), ".example {}");
    writeFileSync(join(userKit, "catalog.md"), "- **Timeline**: dated steps.\n");
  });

  test("a link to a folder elsewhere reads nothing, raw or not", async () => {
    await forbidden(`/@fs${join(userKit, "out", "secret.txt")}`);
    await forbidden(`/@fs${join(userKit, "out", "secret.txt")}?raw`);
    await forbidden(`/@fs${join(userKit, "out", "secret.txt")}?import&raw`);
    await forbidden(`/@fs${userKit}/out/../out/secret.txt`);
    await forbidden(`/@fs${userKit}/%6fut/secret.txt`);
  });

  test("a link up out of the project's folder reads nothing", async () => {
    await forbidden(`/@fs${join(projectKit, "up", "secret-in-project.txt")}`);
    await forbidden(`/@fs${join(projectKit, "up", "secret-in-project.txt")}?raw`);
  });

  test("the catalog, an example and a sub-folder are no files of the layer for a page", async () => {
    await forbidden(`/@fs${join(userKit, "catalog.md")}`);
    await forbidden(`/@fs${join(userKit, "Timeline.example.jsx")}`);
    await forbidden(`/@fs${join(userKit, "sub", "nested.css")}`);
    await forbidden(`/@fs${join(userKit, "sub")}`);
    await forbidden(`/@fs${userKit}`);
    expect((await get(`/__varnick/kit/user/Timeline.example.css`)).status).toBe(404);
  });

  // The disk of a Mac is case-blind, and so is Vite's own check of what it may read, so a path spelled in other letters reaches the same files.
  const shout = (path: string, part: string) => path.replace(part, part.toUpperCase());
  const caseBlind = () => existsSync(join(userKit, "TOKENS.CSS"));

  test("a path spelled with other letters is no way out: through a link, a link up, or to what isn't a file of the layer", async () => {
    const name = basename(project);
    const paths = [
      `/@fs${shout(userKit, ".varnick/kit")}/out/secret.txt`,
      `/@fs${shout(userKit, "kit")}/out/secret.txt`,
      `/@fs${shout(userKit, ".varnick")}/out/secret.txt`,
      `/@fs${shout(userKit, basename(home))}/out/secret.txt`,
      `/@fs${join(userKit, "OUT", "secret.txt")}`,
      `/@fs${join(userKit, "out", "SECRET.TXT")}?raw`,
      `/@fs${shout(projectKit, "kit")}/up/secret-in-project.txt`,
      `/@fs${shout(projectKit, name)}/up/secret-in-project.txt`,
      `/@fs${join(projectKit, "UP", "secret-in-project.txt")}`,
      `/@fs${shout(projectKit, ".varnick/kit")}/up/secret-in-project.txt?raw`,
      // What isn't a file of a layer, by its name in other letters.
      `/@fs${join(userKit, "CATALOG.MD")}`,
      `/@fs${join(userKit, "Catalog.md")}`,
      `/@fs${join(userKit, "TIMELINE.EXAMPLE.JSX")}`,
      `/@fs${join(userKit, "SUB", "nested.css")}`,
      `/__varnick/kit/user/CATALOG.MD`,
      `/__varnick/kit/user/TIMELINE.EXAMPLE.CSS`,
    ];
    for (const path of paths) expect([path, [403, 404].includes((await get(path)).status)]).toEqual([path, true]);
  });

  test("a piece and a page's own file named in other letters are not turned away by the guard, where the disk reads them alike", async () => {
    if (!caseBlind()) return;
    const piece = await get(`/@fs${join(userKit, "TIMELINE.JSX")}`);
    expect(piece.status).toBe(200);
    const own = await get(`/@fs${join(area, "OLD-REACT", "main.tsx")}`);
    expect(await own.text()).not.toContain("Not a file of the kit's layers");
    // What Vite itself asks for is the real path, in the case the disk keeps.
    const main = await (await get("/kit-react/main.tsx")).text();
    for (const url of main.match(/"\/@fs[^"?]+/g) ?? []) expect((await get(url.slice(1))).status).toBe(200);
  });

  test("a piece and a style of the layer are still read", async () => {
    expect((await get(`/@fs${join(userKit, "Timeline.jsx")}`)).status).toBe(200);
    expect((await get(`/@fs${join(userKit, "Timeline.css")}`)).status).toBe(200);
    expect((await get(`/@fs${join(userKit, "catalog.md")}`)).status).toBe(403);
    expect((await get(`/@fs${join(userKit, "tokens.css")}`)).status).toBe(200);
  });

  test("a project's kit folder that is a link to / adds nothing to what Vite reads, and none of its pieces", async () => {
    rmSync(projectKit, { recursive: true });
    symlinkSync("/", projectKit);
    await until(async () => !(await merged()).includes("Banner"), "the project's pieces to go");
    await forbidden(`/@fs/etc/hosts`);
    await forbidden(`/@fs${projectKit}/etc/hosts`);
    expect(await (await get("/__varnick/kit/v1/kit.css")).text()).not.toContain("--accent: orange");
    rmSync(projectKit);
  });
});

describe("a layer that only changes tokens", () => {
  test("adds its tokens after Varnick's and nothing else: every piece, class and export is Varnick's", async () => {
    rmSync(userKit, { recursive: true, force: true });
    rmSync(projectKit, { recursive: true, force: true });
    put(userKit, { "tokens.css": ":root { --accent: teal; --radius: 2px; }\n", "catalog.md": "- nothing but tokens\n" });
    await until(async () => !(await merged()).includes("Timeline") && (await merged()).includes("tokens.css"), "the merged module to hold the tokens alone");

    const code = await merged();
    expect(code).toContain(`export * from "/@fs${join(appDir, "kit/v1/index.jsx")}"`);
    expect(code).not.toContain("export {");
    expect(code.match(/^import "/gm)?.length).toBe(1);

    const varnicks = readFileSync(join(appDir, "kit/v1/kit.css"), "utf8");
    const css = await (await get("/__varnick/kit/v1/kit.css")).text();
    expect(css.startsWith(varnicks)).toBe(true);
    expect(css.slice(varnicks.length).trim()).toBe("/* user kit: tokens.css */\n:root { --accent: teal; --radius: 2px; }");
  });
});

describe("the gallery: every piece of every layer, drawn by one page the server makes", () => {
  const galleryUrl = "/@id/__x00__varnick-kit-gallery";
  const gallery = async () => (await get(galleryUrl)).text();
  const messages: string[] = [];
  let socket: WebSocket | undefined;
  let secret = "";

  beforeAll(async () => {
    rmSync(userKit, { recursive: true, force: true });
    rmSync(projectKit, { recursive: true, force: true });
    page("gallery/index.html", '<!doctype html><html><body><div id="root"></div><script type="module">import "varnick-kit/gallery";</script></body></html>\n');
    secret = join(project, "secret-example.txt");
    writeFileSync(secret, "export default function Example() { return 'the secret'; }\n");
    put(userKit, {
      "tokens.css": ":root { --accent: purple; }\n",
      "Timeline.jsx": 'import { useState } from "react";\nexport function Timeline() { const [n] = useState(1); return <ol className="k-timeline">{n}</ol>; }\n',
      "Timeline.example.jsx": 'import { useState } from "react";\nimport { Timeline } from "./Timeline.jsx";\nexport default function Example() { const [n] = useState(1); return <div>{n}<Timeline /></div>; }\n',
      "Card.jsx": 'export function Card(props) { return <section className="user-card" {...props} />; }\n',
      "Odd.jsx": "export function Odd() { return null; }\n",
      "Odd.example.jsx": 'import x from "left-pad";\nexport default function Example() { return x; }\n',
      "Bad.jsx": "export function Bad( {\n",
      "catalog.md": "- **Timeline**: dated steps down a rule\n- **Card**: a dashed card\n- **Gone**: a piece nobody wrote\n",
    });
    symlinkSync(secret, join(userKit, "Linked.example.jsx"));
    writeFileSync(join(userKit, "Odd.example.jsx.bak"), "x");
    put(projectKit, {
      "Banner.jsx": 'export function Banner() { return <header className="banner" />; }\n',
      "Banner.example.jsx": 'import { Banner } from "./Banner.jsx";\nexport default function Example() { return <Banner />; }\n',
      "Card.jsx": 'export function Card(props) { return <section className="project-card" {...props} />; }\n',
      "catalog.md": "## Shells\n\n- **Banner**: Acme's header strip\n",
    });
    const token = (await (await get("/@vite/client")).text()).match(/wsToken = "([^"]+)"/)?.[1];
    socket = new WebSocket(`${base.replace("http", "ws")}/?token=${token}`, "vite-hmr");
    socket.onmessage = (event) => messages.push(String(event.data));
    await until(() => socket?.readyState === WebSocket.OPEN, "the channel to open");
    await until(async () => (await gallery()).includes('"id":"project/Banner"') && (await merged()).includes("Banner"), "the gallery and the merged module to hold the pieces");
  }, 30_000);

  afterAll(() => socket?.close());

  test("the page that asks for it loads, and the module it gets draws the model and the page's own gallery files", async () => {
    const html = await (await get("/gallery/index.html")).text();
    expect(html).toContain("html-proxy");
    const code = await gallery();
    expect(code).toContain(`/@fs${join(appDir, "gallery/gallery.jsx")}`);
    expect(code).toContain(`/@fs${join(appDir, "gallery/gallery.css")}`);
    expect(code).toContain("__x00__varnick-kit-merged/v2");
    expect(code).toContain(`/@fs${join(appDir, "kit/v2/examples.jsx")}`);
    for (const path of ["gallery/gallery.jsx", "gallery/gallery.css", "kit/v2/examples.jsx"]) expect((await get(`/@fs${join(appDir, path)}`)).status).toBe(200);
  });

  test("it holds Varnick's pieces and each layer's, which wins, and what is wrong with a piece or an example", async () => {
    const code = await gallery();
    for (const id of ["varnick/Card", "varnick/Table", "varnick/seriesColor", "user/Timeline", "user/Card", "project/Card", "project/Banner", "user/Gone"]) expect([id, code.includes(`"id":"${id}"`)]).toEqual([id, true]);
    expect(code).toContain('"takenBy":[{"name":"Card","layer":"project","file":"Card.jsx"}]');
    expect(code).toContain('"replaces":[{"name":"Card","layer":"varnick"},{"name":"Card","layer":"user"}]');
    expect(code).toContain('"line":"Acme\'s header strip","example":true');
    expect(code).toContain('"kind":"Shells"');
    expect(code).toContain('"noPiece":true');
    expect(code).toContain("imports left-pad, which isn't installed for pages");
    expect(code).toContain('"file":"Bad.jsx"');
    // A broken piece and a broken example are said, and the module loads all the same.
    expect((await get(galleryUrl)).status).toBe(200);
  });

  test("it shows Varnick's tokens and the ones each layer's tokens.css sets, saying which of Varnick's they replace, and follows a change to the file", async () => {
    const code = await gallery();
    expect(code).toContain('"tokens":[{"layer":"varnick","tokens":[');
    expect(code).toContain('{"name":"--s1","value":"var(--accent)"}');
    expect(code).toMatch(/\{"layer":"user","tokens":\[\{"name":"--accent","value":"purple","replaces":"light-dark\([^"]+\)"\}\]\}/);
    // The project's has no tokens.css, so no group.
    expect(code).not.toContain('"layer":"project","tokens"');
    messages.length = 0;
    writeFileSync(join(userKit, "tokens.css"), ":root { --accent: teal; --brand: #123456; }\n");
    await until(async () => (await gallery()).includes('"name":"--brand","value":"#123456"}'), "the changed tokens");
    expect(await gallery()).toContain('"value":"teal"');
    // The stylesheet changed too, so pages reload, as they did before the gallery.
    await until(() => messages.some((m) => m.includes('"full-reload"')), "the reload");
    writeFileSync(join(userKit, "tokens.css"), ":root { --accent: purple; }\n");
    await until(async () => !(await gallery()).includes('"--brand"'), "the tokens to be as they were");
  });

  test("an example is served by its layer and name, drawn by the page's own React, and only when it can be drawn", async () => {
    const response = await get("/@id/varnick-kit-example/user/Timeline.jsx");
    expect(response.status).toBe(200);
    const code = await response.text();
    expect(code).toContain("jsx");
    expect(code).toContain(`/@fs${join(userKit, "Timeline.jsx")}`);
    expect(reactOf(code)).toBe(reactOf(await (await get("/kit-react/main.tsx")).text()));
    expect((await get("/@id/varnick-kit-example/project/Banner.jsx")).status).toBe(200);
    // The module it imports is a file of its layer a page may have; the page's React is the one the layer's piece has.
    expect(reactOf(await (await get(`/@fs${join(userKit, "Timeline.jsx")}`)).text())).toBe(reactOf(code));
    // One with a package that isn't installed, one that is a link out of the folder, one that isn't there, and the gallery's own ids with other layers and names.
    for (const id of ["user/Odd.jsx", "user/Linked.jsx", "user/Nothing.jsx", "other/Timeline.jsx", "user/timeline.jsx", "user/Timeline.example.jsx", "user/../Timeline.jsx", "user/Odd.example.jsx.bak"]) {
      const answer = await get(`/@id/varnick-kit-example/${id}`);
      expect([id, answer.status === 200]).toEqual([id, false]);
      expect(await answer.text()).not.toContain("the secret");
    }
  });

  test("what the gallery shows is no way to read the catalog or an example as a file, and no path of the Mac is in what it sends", async () => {
    for (const path of ["catalog.md", "Timeline.example.jsx", "Linked.example.jsx", "Odd.example.jsx"]) expect([path, (await get(`/@fs${join(userKit, path)}`)).status]).toEqual([path, 403]);
    expect((await get(`/@fs${secret}`)).status).toBe(403);
    expect((await get(`/__varnick/kit/user/catalog.md`)).status).toBe(404);
    const everything = (await gallery()) + (await (await get("/gallery/index.html")).text());
    expect(everything).not.toContain(home);
    expect(everything).not.toContain(project);
    expect(await merged()).not.toContain("Odd.example");
  });

  test("a catalog line or an example that changes is told to the gallery by an event only it listens for, and reloads no page", async () => {
    // The gallery's module is the listener; a page that never loaded it has nothing that answers the event, and no full reload is sent to it either.
    expect(await gallery()).toContain('import.meta.hot?.on("varnick-kit:gallery", () => location.reload());');
    // What the merged module is once the poll is done with every write so far: a write the poll sees late re-stamps the module's imports, which is a change to the module that is not
    // this test's, so the module is read after the quiet and not before it.
    await quiet(messages);
    const before = await merged();
    messages.length = 0;
    writeFileSync(join(userKit, "catalog.md"), "- **Timeline**: a new line for dated steps\n- **Card**: a dashed card\n");
    await until(async () => (await gallery()).includes("a new line for dated steps"), "the new line");
    await until(() => messages.some((m) => m.includes('"varnick-kit:gallery"')), "the gallery to be told");
    expect(messages.some((m) => m.includes('"full-reload"'))).toBe(false);
    // The merged module is what a page gets: a catalog and an example are not in it.
    expect(await merged()).toBe(before);

    messages.length = 0;
    writeFileSync(join(userKit, "Timeline.example.jsx"), "export default function Example() { return <b>a changed example</b>; }\n");
    await until(async () => (await (await get("/@id/varnick-kit-example/user/Timeline.jsx")).text()).includes("a changed example"), "the changed example");
    await until(() => messages.some((m) => m.includes('"varnick-kit:gallery"')), "the gallery to be told again");
    expect(messages.some((m) => m.includes('"full-reload"'))).toBe(false);
    expect(await merged()).toBe(before);
  });

  test("a piece that comes with its example shows at once, and one that goes leaves the gallery; a new export still reloads every page", async () => {
    messages.length = 0;
    put(projectKit, {
      "Footer.jsx": "export function Footer() { return <footer />; }\n",
      "Footer.example.jsx": 'import { Footer } from "./Footer.jsx";\nexport default () => <Footer />;\n',
      "catalog.md": "## Shells\n\n- **Banner**: Acme's header strip\n- **Footer**: the page's end\n",
    });
    await until(async () => (await gallery()).includes('"id":"project/Footer"'), "the new piece");
    // The merged module changed (a new export), so a page that holds it is reloaded, as before the gallery existed.
    await until(() => messages.some((m) => m.includes('"full-reload"')), "the reload for the new export");
    expect(await gallery()).toContain('"line":"the page\'s end","example":true');
    expect((await get("/@id/varnick-kit-example/project/Footer.jsx")).status).toBe(200);
    rmSync(join(projectKit, "Footer.jsx"));
    rmSync(join(projectKit, "Footer.example.jsx"));
    // Its catalog line stays, now with no piece to draw.
    await until(async () => (await gallery()).includes('"line":"the page\'s end","noPiece":true'), "the piece to go");
    expect((await get("/@id/varnick-kit-example/project/Footer.jsx")).status).not.toBe(200);
  });

  test("with no layer at all it holds Varnick's pieces alone", async () => {
    rmSync(userKit, { recursive: true, force: true });
    rmSync(projectKit, { recursive: true, force: true });
    await until(async () => !(await gallery()).includes('"id":"user/'), "the layers to go");
    const code = await gallery();
    expect(code).toContain('"layers":{"user":false,"project":false}');
    expect(code).toContain('"id":"varnick/Card"');
    expect(code).not.toContain('"id":"project/');
    expect(code).not.toContain('"takenBy":[{');
  });
});
