import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { escapeHTML } from "./home";
import { openHash } from "./page/pushrules.js";
import { parseTabHash } from "./page/tabrules.js";
import { appTitleTag, isWorkerFetch, pageContentPolicy, workerSource } from "./webapp";

const template = readFileSync(new URL("./page/sw.js", import.meta.url), "utf8");
const tab = "eeeeeeee-0000-4000-8000-000000000000";
const pane = "ffffffff-0000-4000-8000-000000000000";

/** The worker as a browser loads it, with the events it registers kept, the network as given and the notifications it shows recorded. */
function load(host: string, network: () => Promise<unknown>) {
  const handlers: Record<string, (event: any) => void> = {};
  const shown: { title: string; body: string }[] = [];
  const self = {
    addEventListener: (type: string, handler: (event: any) => void) => { handlers[type] = handler; }, skipWaiting: () => {}, location: { origin: "https://host.example.test:8444" },
    registration: { showNotification: async (title: string, options: { body: string }) => { shown.push({ title, body: options.body }); } },
    clients: { claim: async () => {}, matchAll: async () => [] },
  };
  new Function("self", "fetch", workerSource(template, host))(self, network);
  return { handlers, shown };
}

/** Delivers a push and waits for its notification. */
async function push(world: ReturnType<typeof load>, data: unknown) {
  let work: Promise<unknown> = Promise.resolve();
  world.handlers.push({ data: { json: () => data }, waitUntil: (promise: Promise<unknown>) => { work = promise; } });
  await work;
  return world.shown;
}

describe("a notification on the phone", () => {
  const said = (status: number) => async () => new Response(JSON.stringify({ ok: true, tab: { panes: [{ id: pane, title: "A secret title", message: { title: "A secret message" } }] } }), { status });

  test("shows the session's words only when the host answers this device, never those of a refusal or of the push itself", async () => {
    expect((await push(load("Studio", said(200)), { v: 1, tab, pane, kind: "message" }))[0]!.title).toBe("A secret message");
    for (const network of [said(403), said(502), () => Promise.reject(new TypeError("Failed to fetch"))]) {
      for (const kind of ["message", "done"]) {
        const shown = await push(load("Studio", network), { v: 1, tab, pane, kind, title: "A secret in the payload", body: "secret" });
        expect(shown).toHaveLength(1);
        expect(shown[0]!.title).toBe("Studio");
        expect(shown[0]!.body).not.toContain("secret");
      }
    }
  });

  test("a tap can send the page only to a tab or the home", () => {
    expect(openHash(`#t=${tab}&p=${pane}`, parseTabHash)).toBe(true);
    for (const hash of ["https://elsewhere.example/", "javascript:alert(1)", "#s=varnick-x", `#t=${tab}&x=1`, null]) expect(openHash(hash as never, parseTabHash)).toBe(false);
  });
});

describe("the page and its worker", () => {
  const hostile = `</script><b>x</b> "quoted" back\\slash $& `;

  test("a host's name never becomes code or markup", async () => {
    const { handlers } = load(hostile, () => Promise.reject(new TypeError("Failed to fetch")));
    let given: Promise<Response> | undefined;
    handlers.fetch({ request: { mode: "navigate", method: "GET" }, respondWith: (response: Promise<Response>) => { given = response; } });
    const html = await (await given!).text();
    expect(html).toContain(`<title>Can't reach ${escapeHTML(hostile)}</title>`);
    expect(html).not.toContain("<b>");
    expect(appTitleTag(`"<Mac>`)).toBe(`<meta name="apple-mobile-web-app-title" content="&quot;&lt;Mac&gt;">`);
  });

  test("the worker keeps nothing of what it saw", () => {
    const code = template.split("\n").filter((line) => !line.trimStart().startsWith("//")).join("\n");
    for (const word of ["caches", "indexedDB", "localStorage", "importScripts"]) expect(code).not.toContain(word);
  });

  test("the content policy starts from nothing and allows no script but the page's own", () => {
    const policy = pageContentPolicy("host.example.test", "host.example.test:8444");
    expect(policy.split("; ")).toContain("default-src 'none'");
    expect(policy.split("; ")).toContain("script-src 'self'");
    expect(policy).toContain("connect-src 'self' wss://host.example.test:8444");
    expect(policy).not.toContain("'unsafe-eval'");
  });

  test("another site's script tag, fetch or frame can't read the worker's script", () => {
    expect(isWorkerFetch(new Headers({ "sec-fetch-dest": "serviceworker" }))).toBe(true);
    expect(isWorkerFetch(new Headers())).toBe(false);
    for (const dest of ["script", "empty", "document", "iframe", "worker", "sharedworker"]) expect(isWorkerFetch(new Headers({ "sec-fetch-dest": dest }))).toBe(false);
  });
});
