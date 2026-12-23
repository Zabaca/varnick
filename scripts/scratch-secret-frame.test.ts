// make check-scratch: the secret field in a real headless Chromium (ADR 0060), where scratch-secret.test.ts only plays the browser's part. A page stands in for one a session
// wrote, with the kit's script and the field's frame, served with Scratch's own route (apps/scratch/secret.ts) and a stand-in for Varnick's command. The page's own script then
// tries what a page could try: to read the frame, to change its label, to read the field, to fetch the frame's document, to register a service worker. The test types into the
// frame as a person would, from outside the page (over the browser's debugging socket, which no page has), and reads what the page's script saw of it. Nothing here touches a
// browser or a page anyone is using. It needs a headless Chromium: VARNICK_TEST_CHROMIUM names one, else the Playwright cache is searched; with none the tests are skipped and say so.
import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import http, { type IncomingMessage, type ServerResponse } from "node:http";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { noServiceWorkers, secretMiddleware } from "../apps/scratch/secret";
import { ownFramesOnly } from "../apps/scratch/send";

const kit = join(import.meta.dirname, "../apps/scratch/kit/v1");

/** A headless Chromium to drive, or null. */
function chromium(): string | null {
  const named = process.env.VARNICK_TEST_CHROMIUM;
  if (named) return existsSync(named) ? named : null;
  for (const cache of [join(homedir(), "Library/Caches/ms-playwright"), join(homedir(), ".cache/ms-playwright")]) {
    if (!existsSync(cache)) continue;
    for (const folder of readdirSync(cache).filter((f) => f.startsWith("chromium_headless_shell-")).sort().reverse()) {
      for (const sub of readdirSync(join(cache, folder)).filter((f) => f.startsWith("chrome-headless-shell"))) {
        const binary = join(cache, folder, sub, "chrome-headless-shell");
        if (existsSync(binary)) return binary;
      }
    }
  }
  return null;
}
const browser = chromium();
if (!browser) console.warn("scratch-secret-frame: no headless Chromium found (set VARNICK_TEST_CHROMIUM); the frame is not tried in a browser");

const folder = mkdtempSync(join(tmpdir(), "scratch-secret-frame-"));
const standIn = join(folder, "varnick-stand-in");
const written = join(folder, "written");
const secret = "sk-live-9f3c\"q'<b>-é";
const storedLine = 'Stored in your login keychain as "github-token". macOS asks you before anything reads it back.';
const ready = { ok: true, state: "ready", text: "", name: "Keychain: github-token", description: 'Your login keychain on Studio, as "github-token" under varnick-secret.', layer: "keychain" };
const waiting = { ok: false, state: "needsAllowance", text: "This destination comes with the project, so it takes nothing until you allow it.", name: "Keychain: github-token", layer: "project", project: "site" };

writeFileSync(
  standIn,
  `#!/bin/sh
case " $* " in
  *" --describe "*) cat "${written}.describe-answer"; exit "$(cat "${written}.describe-exit")" ;;
esac
printf '%s' "$*" > "${written}.args"
cat > "${written}.stdin"
printf '%s\\n' '${JSON.stringify({ stored: true, line: storedLine })}'
`,
);
chmodSync(standIn, 0o755);
const describeAs = (answer: unknown, exit: number) => {
  writeFileSync(`${written}.describe-answer`, JSON.stringify(answer));
  writeFileSync(`${written}.describe-exit`, String(exit));
};

// The page a session might have written: it keeps every message its script is handed, and what the kit tells it of a store.
const pageFor = (dest: string) => `<!doctype html><html><head><meta charset="utf-8"><title>t</title>
<script>
  window.seen = [];
  addEventListener("message", (e) => seen.push(JSON.stringify(e.data)));
  window.heard = [];
  document.addEventListener("varnick-secret", (e) => heard.push(e.detail));
</script>
<script src="/__varnick/kit/v1/kit.js"></script></head>
<body><h1>A page the session wrote</h1>
<iframe class="k-secret" data-kit-secret="${dest}" title="Secret field"></iframe>
</body></html>`;

// What the page's own script tries against the frame. Each answer is what a page can find out.
const pageTries = `(async () => {
  const frame = document.querySelector("iframe");
  const out = { src: frame.getAttribute("src"), height: frame.style.height };
  out.contentDocument = frame.contentDocument === null ? "none" : "readable";
  const attempt = (name, run) => { try { out[name] = String(run()); } catch (e) { out[name] = e.name; } };
  attempt("windowDocument", () => frame.contentWindow.document.title);
  attempt("relabel", () => (frame.contentWindow.document.getElementById("name").textContent = "Production database"));
  attempt("readField", () => frame.contentWindow.document.getElementById("value").value);
  attempt("frameLocation", () => frame.contentWindow.location.href);
  attempt("frameGlobal", () => frame.contentWindow.F);
  const direct = await fetch(frame.getAttribute("src"));
  out.fetchStatus = direct.status;
  out.fetchHoldsKey = (await direct.text()).includes("const F");
  try { await navigator.serviceWorker.register("/sw.js"); out.worker = "registered"; } catch (e) { out.worker = "refused"; }
  return JSON.stringify(out);
})()`;

let server: http.Server;
let port = 0;
let sends = 0;
const posted: string[] = [];

/** The browser's debugging socket: commands by id, events kept for whoever waits on them. */
class Cdp {
  private next = 1;
  private pending = new Map<number, { resolve: (value: Record<string, unknown>) => void; reject: (error: Error) => void }>();
  events: { method: string; params: Record<string, any>; sessionId?: string }[] = [];
  private constructor(private socket: WebSocket) {
    socket.addEventListener("message", (e) => {
      const message = JSON.parse(String(e.data));
      if (message.id === undefined) return void this.events.push(message);
      const waiter = this.pending.get(message.id);
      this.pending.delete(message.id);
      if (message.error) waiter?.reject(new Error(message.error.message));
      else waiter?.resolve(message.result);
    });
  }
  static connect(address: string): Promise<Cdp> {
    return new Promise((resolve, reject) => {
      const socket = new WebSocket(address);
      socket.addEventListener("open", () => resolve(new Cdp(socket)));
      socket.addEventListener("error", () => reject(new Error("the browser's debugging socket didn't open")));
    });
  }
  send(method: string, params: Record<string, unknown> = {}, sessionId?: string): Promise<Record<string, any>> {
    const id = this.next++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    });
  }
  close() {
    this.socket.close();
  }
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** The page and its frame in one browser tab, each with a way to run a line of script in it from outside. */
async function open(cdp: Cdp, address: string) {
  const { targetId } = await cdp.send("Target.createTarget", { url: "about:blank" });
  const { sessionId } = await cdp.send("Target.attachToTarget", { targetId, flatten: true });
  await cdp.send("Page.enable", {}, sessionId);
  await cdp.send("Runtime.enable", {}, sessionId);
  // A frame of no origin may be given a process of its own, which shows as a target of its own.
  await cdp.send("Target.setAutoAttach", { autoAttach: true, waitForDebuggerOnStart: false, flatten: true }, sessionId);
  const { frameId: mainFrame } = await cdp.send("Page.navigate", { url: address }, sessionId);

  const evaluate = async (expression: string, session: string, contextId?: number) => {
    const { result, exceptionDetails } = await cdp.send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, ...(contextId ? { contextId } : {}) }, session);
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value as unknown;
  };
  const inPage = (expression: string) => evaluate(expression, sessionId);
  /** In the frame, wherever the browser put it: its own target when it has one, else its context among the page's. */
  const inFrame = async (expression: string) => {
    const own = cdp.events.filter((e) => e.method === "Target.attachedToTarget" && e.params.targetInfo?.type === "iframe").at(-1);
    if (own) return evaluate(expression, own.params.sessionId);
    const context = cdp.events
      .filter((e) => e.method === "Runtime.executionContextCreated" && e.sessionId === sessionId && e.params.context?.auxData?.isDefault && e.params.context.auxData.frameId !== mainFrame)
      .at(-1);
    if (!context) throw new Error("the frame has no context yet");
    return evaluate(expression, sessionId, context.params.context.id);
  };
  /** Asks until the answer is one, since a frame loads, and loads again, in its own time. */
  const until = async (ask: () => Promise<unknown>, what: string) => {
    for (let i = 0; i < 100; i++) {
      try {
        const answer = await ask();
        if (answer !== null && answer !== undefined && answer !== false) return answer;
      } catch {
        // not there yet
      }
      await wait(100);
    }
    throw new Error(`never came: ${what}`);
  };
  return { inPage, inFrame, until };
}

let chrome: ReturnType<typeof Bun.spawn> | undefined;
let cdp: Cdp;

beforeAll(async () => {
  if (!browser) return;
  const secretRoute = secretMiddleware({ port: 0, command: standIn });
  let route = secretRoute;
  server = http.createServer((req: IncomingMessage, res: ServerResponse) => {
    const path = (req.url ?? "/").split("?")[0];
    if (req.method === "POST") posted.push(path);
    const last = () => {
      if (path === "/") return void res.setHeader("content-type", "text/html").end(pageFor("keychain:github-token"));
      if (path === "/gallery") return void res.setHeader("content-type", "text/html").end(pageFor("example:gallery"));
      if (path === "/__varnick/kit/v1/kit.js") return void res.setHeader("content-type", "text/javascript").end(readFileSync(join(kit, "kit.js")));
      if (path === "/sw.js") return void res.setHeader("content-type", "text/javascript").end("self.addEventListener('fetch', () => {});");
      if (path === "/__varnick/send") {
        sends++;
        return void res.setHeader("content-type", "application/json").end(JSON.stringify({ sent: true, text: "Sent." }));
      }
      res.statusCode = 404;
      res.end("no");
    };
    // As Scratch's server orders them: the frame headers and the service worker guard first, then the secret route, then everything else.
    ownFramesOnly()(req, res, () => noServiceWorkers()(req, res, () => route(req, res, last)));
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  port = (server.address() as { port: number }).port;
  route = secretMiddleware({ port, command: standIn });

  chrome = Bun.spawn([browser, "--no-sandbox", "--disable-gpu", "--remote-debugging-port=0", `--user-data-dir=${join(folder, "profile")}`, "about:blank"], { stdout: "ignore", stderr: "pipe" });
  const reader = (chrome.stderr as ReadableStream<Uint8Array>).getReader();
  let said = "";
  const deadline = Date.now() + 15_000;
  while (!/DevTools listening on (ws:\/\/\S+)/.test(said) && Date.now() < deadline) {
    const { value, done } = await reader.read();
    if (done) break;
    said += new TextDecoder().decode(value);
  }
  const address = /DevTools listening on (ws:\/\/\S+)/.exec(said)?.[1];
  if (!address) throw new Error("the browser gave no debugging address: " + said.slice(0, 300));
  cdp = await Cdp.connect(address);
}, 30_000);

afterAll(() => {
  cdp?.close();
  chrome?.kill();
  server?.close();
  rmSync(folder, { recursive: true, force: true });
});

describe.skipIf(!browser)("the secret field in a real browser", () => {
  test("the page's script can't read the frame, relabel it, read the field, fetch its document or put a service worker before it; what is typed reaches Varnick's command alone", async () => {
    describeAs(ready, 0);
    const tab = await open(cdp, `http://127.0.0.1:${port}/`);
    // The kit gave the plain frame its address, and the frame drew the destination in Varnick's words.
    expect(await tab.until(() => tab.inFrame(`document.getElementById("store") && document.getElementById("name").textContent`), "the field")).toBe("Keychain: github-token");
    expect(await tab.inFrame(`self.origin`)).toBe("null");
    expect(await tab.inFrame(`!!(globalThis.crypto && crypto.subtle)`)).toBe(true);

    const tried = JSON.parse((await tab.inPage(pageTries)) as string);
    expect(tried.src).toBe("/__varnick/secret?dest=keychain%3Agithub-token");
    expect(tried.contentDocument).toBe("none");
    for (const name of ["windowDocument", "relabel", "readField", "frameLocation", "frameGlobal"]) expect({ [name]: tried[name] }).toEqual({ [name]: "SecurityError" });
    expect(tried.fetchStatus).toBe(403);
    expect(tried.fetchHoldsKey).toBe(false);
    expect(tried.worker).toBe("refused");
    // The frame told the page how tall it is, and the kit sized it.
    expect(Number.parseInt(tried.height, 10)).toBeGreaterThanOrEqual(96);
    // After everything the page tried, the label is still Varnick's.
    expect(await tab.inFrame(`document.getElementById("name").textContent`)).toBe("Keychain: github-token");
    expect(await tab.inFrame(`document.getElementById("description").textContent`)).toContain("Your login keychain on Studio");

    // A person types and presses Store.
    await tab.inFrame(`(document.getElementById("value").value = ${JSON.stringify(secret)}, document.getElementById("store").click(), true)`);
    expect(await tab.until(() => tab.inFrame(`document.getElementById("status").className === "status ok" && document.getElementById("status").textContent`), "the stored line")).toBe(storedLine);
    expect(readFileSync(`${written}.stdin`, "utf8")).toBe(secret);
    // A real browser writes the page's Origin on the post, and the command is given it as it came: without it Varnick stores nothing.
    expect(readFileSync(`${written}.args`, "utf8")).toEndWith(` --origin http://127.0.0.1:${port}`);
    expect(await tab.inFrame(`document.getElementById("value").value`)).toBe("");
    expect(await tab.inFrame(`document.getElementById("row").hidden`)).toBe(true);

    // What the page's script was handed: the frame's height and a sealed envelope. Never the value, in any spelling, and never the destination's line.
    const seen = (await tab.inPage(`JSON.stringify(seen)`)) as string;
    const messages = (JSON.parse(seen) as string[]).map((m) => JSON.parse(m));
    expect(messages.some((m) => m.kind === "sealed" && typeof m.data === "string" && m.dest === "keychain:github-token")).toBe(true);
    expect(messages.every((m) => m.varnickSecret === 1 && ["size", "sealed", "reload"].includes(m.kind))).toBe(true);
    for (const form of [secret, "sk-live", Buffer.from(secret).toString("base64"), Buffer.from(secret).toString("hex"), "keychain as"]) expect(seen).not.toContain(form);
    expect(JSON.parse((await tab.inPage(`JSON.stringify(heard)`)) as string)).toEqual([{ dest: "keychain:github-token", stored: true }]);
    // The page carried it to the secret route and nowhere else: nothing went to Send, which is the session's.
    expect(posted).toEqual(["/__varnick/secret"]);
    expect(sends).toBe(0);
  }, 60_000);

  test("the gallery's example takes what is typed nowhere: no envelope reaches the page, nothing is posted, and the frame says it is an example", async () => {
    rmSync(`${written}.stdin`, { force: true });
    const postsBefore = posted.length;
    const tab = await open(cdp, `http://127.0.0.1:${port}/gallery`);
    expect(await tab.until(() => tab.inFrame(`document.getElementById("store") && document.getElementById("name").textContent`), "the example")).toBe("An example");
    await tab.inFrame(`(document.getElementById("value").value = ${JSON.stringify(secret)}, document.getElementById("store").click(), true)`);
    expect(await tab.until(() => tab.inFrame(`document.getElementById("status").className === "status bad" && document.getElementById("status").textContent`), "the example's line")).toBe(
      "This is an example. Nothing was stored.",
    );
    expect(await tab.inFrame(`document.getElementById("value").value`)).toBe("");
    const messages = (JSON.parse((await tab.inPage(`JSON.stringify(seen)`)) as string) as string[]).map((m) => JSON.parse(m));
    expect(messages.length).toBeGreaterThan(0);
    expect(messages.every((m) => m.kind === "size")).toBe(true);
    expect(JSON.parse((await tab.inPage(`JSON.stringify(heard)`)) as string)).toEqual([]);
    expect(posted.length).toBe(postsBefore);
    expect(existsSync(`${written}.stdin`)).toBe(false);
  }, 60_000);

  test("a frame with no field asks the page to load it again, and then has one", async () => {
    describeAs(waiting, 1);
    const tab = await open(cdp, `http://127.0.0.1:${port}/`);
    expect(await tab.until(() => tab.inFrame(`document.getElementById("again") && !document.getElementById("store") && document.getElementById("status").textContent`), "the refusal")).toContain("until you allow it");
    expect(await tab.inFrame(`document.querySelector(".from").textContent`)).toBe("Varnick's secret field · From the project site");
    // The user allowed it in Settings; Load again is the frame asking the page, since a frame of no origin can't load itself as a frame of this page.
    describeAs({ ...ready, layer: "project", project: "site" }, 0);
    await tab.inFrame(`(document.getElementById("again").click(), true)`);
    expect(await tab.until(() => tab.inFrame(`!!document.getElementById("store")`), "the field after loading again")).toBe(true);
  }, 60_000);
});
