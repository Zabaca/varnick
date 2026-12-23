// make check-scratch: Scratch's secret field (apps/scratch/secret.ts, ADR 0060) over real HTTP, with a stand-in for Varnick's command. No Varnick, no Vite, no browser and no
// network: the route is mounted as Vite mounts a plugin's middleware, on a node:http server, the stand-in is a script that writes down what it was given, and the test plays the
// frame (it reads the field's key out of the frame's document, which only a frame's load is given, and seals as the frame does) and the page (it carries the envelope).
// scratch-secret-frame.test.ts does the same in a real Chromium, where the page's script tries to get at the frame.
import { afterAll, beforeAll, beforeEach, describe, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import net from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { withPageAsAncestor } from "../PhonePage/proxy";
import { destPattern, examplePattern, fieldLife, framePolicy, isOwnFrameLoad, mostFields, noServiceWorkers, seal, secretMiddleware, secretPath, unseal } from "../apps/scratch/secret";

const folder = mkdtempSync(join(tmpdir(), "scratch-secret-"));
const standIn = join(folder, "varnick-stand-in");
const written = join(folder, "written");
// A value no answer, address, argument, variable or log line may ever show.
const secret = 'tok en"with\\odd-$(chars)-é';

// With --describe it writes its arguments down and prints the describe answer; otherwise it writes down its arguments, its environment and its standard input, waits
// if told to, and prints the store answer. The answers and the exit statuses are files the tests write.
writeFileSync(
  standIn,
  `#!/bin/sh
case " $* " in
  *" --describe "*)
    printf '%s' "$*" > "${written}.describe-args"
    cat "${written}.describe-answer"
    exit "$(cat "${written}.describe-exit")"
    ;;
esac
printf '%s' "$*" > "${written}.args"
env > "${written}.env"
cat > "${written}.stdin"
if [ -f "${written}.sleep" ]; then sleep "$(cat "${written}.sleep")"; fi
cat "${written}.answer"
exit "$(cat "${written}.exit")"
`,
);
chmodSync(standIn, 0o755);

const ready = { ok: true, state: "ready", text: "", name: "Keychain: github-token", description: 'Your login keychain on Studio, as "github-token" under varnick-secret.', layer: "keychain" };
const storedLine = 'Stored in your login keychain as "github-token". macOS asks you before anything reads it back.';
function answers(options: { describe?: unknown; describeExit?: number; store?: unknown; exit?: number; sleep?: number } = {}) {
  writeFileSync(`${written}.describe-answer`, typeof options.describe === "string" ? options.describe : JSON.stringify(options.describe ?? ready));
  writeFileSync(`${written}.describe-exit`, String(options.describeExit ?? 0));
  writeFileSync(`${written}.answer`, typeof options.store === "string" ? options.store : JSON.stringify(options.store ?? { stored: true, line: storedLine }));
  writeFileSync(`${written}.exit`, String(options.exit ?? 0));
  rmSync(`${written}.sleep`, { force: true });
  if (options.sleep) writeFileSync(`${written}.sleep`, String(options.sleep));
  for (const suffix of [".args", ".stdin", ".env", ".describe-args"]) rmSync(written + suffix, { force: true });
}
const read = (suffix: string) => readFileSync(written + suffix, "utf8");
const ran = (suffix: string) => existsSync(written + suffix);

let server: http.Server;
let port = 0;
let command: string | undefined = standIn;
let clock = Date.now();
/** Every address the server was asked for and everything it answered, to look for the value in. */
const addresses: string[] = [];
const answered: string[] = [];

function serve() {
  // A new middleware each time, so each group of tests starts with no field kept.
  let middleware = secretMiddleware({ port, command, now: () => clock });
  const remake = () => (middleware = secretMiddleware({ port, command, now: () => clock }));
  server = http.createServer((req, res) => {
    addresses.push(req.url ?? "");
    middleware(req, res, () => {
      res.statusCode = 404;
      res.end("not here");
    });
  });
  return remake;
}
let remake: () => void;

beforeAll(async () => {
  remake = serve();
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  port = (server.address() as { port: number }).port;
  remake();
});

beforeEach(() => {
  command = standIn;
  clock = Date.now();
  remake();
  answers();
});

afterAll(() => {
  server.close();
  rmSync(folder, { recursive: true, force: true });
});

type Reply = { status: number; head: string; body: string; clientPort: number };

/** One request written by hand on a socket, so the test reads the client port the server will see and sends exactly the headers given, Host included. */
function ask(method: string, path: string, headers: Record<string, string>, body?: string): Promise<Reply> {
  return new Promise((resolve, reject) => {
    const socket = net.connect({ host: "127.0.0.1", port });
    let clientPort = 0;
    let raw = Buffer.alloc(0);
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      const split = raw.indexOf("\r\n\r\n");
      const head = raw.subarray(0, split < 0 ? raw.length : split).toString("utf8");
      const text = split < 0 ? "" : raw.subarray(split + 4).toString("utf8");
      socket.destroy();
      answered.push(head, text);
      resolve({ status: Number(head.split(" ")[1]), head: head.toLowerCase(), body: text, clientPort });
    };
    socket.on("connect", () => {
      clientPort = socket.localPort ?? 0;
      const all = { ...headers, ...(body === undefined ? {} : { "content-length": String(Buffer.byteLength(body)) }) };
      const lines = Object.entries(all).map(([name, value]) => `${name}: ${value}`);
      socket.write(`${method} ${path} HTTP/1.1\r\n${lines.join("\r\n")}\r\n\r\n${body ?? ""}`);
    });
    socket.on("data", (chunk) => {
      raw = Buffer.concat([raw, chunk]);
      // Whole once the headers are in and as many bytes of body as they promise: the server may keep the connection open after it.
      const split = raw.indexOf("\r\n\r\n");
      if (split < 0) return;
      const promised = /content-length: (\d+)/i.exec(raw.subarray(0, split).toString("utf8"));
      if (promised && raw.length - split - 4 >= Number(promised[1])) finish();
    });
    socket.on("error", reject);
    socket.on("close", finish);
  });
}

/** What a browser sends when a page of this origin loads the frame, and when the page itself posts. */
const frameLoad = () => ({ host: `127.0.0.1:${port}`, "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" });
const pagePost = () => ({ host: `127.0.0.1:${port}`, origin: `http://127.0.0.1:${port}`, "content-type": "application/json", "sec-fetch-site": "same-origin", "sec-fetch-mode": "cors", "sec-fetch-dest": "empty" });

type Field = { kid: string; key: Buffer; dest: string };
/** The field a frame's document holds, or null when it holds none. */
function fieldIn(html: string): Field | null {
  const found = /const F = (.*);\n/.exec(html);
  if (!found || found[1] === "null") return null;
  const read = JSON.parse(found[1]) as { kid: string; key: string; dest: string };
  return { kid: read.kid, key: Buffer.from(read.key, "base64"), dest: read.dest };
}
async function loadFrame(dest = "keychain:github-token"): Promise<{ reply: Reply; field: Field | null }> {
  const reply = await ask("GET", `${secretPath}?dest=${encodeURIComponent(dest)}`, frameLoad());
  return { reply, field: fieldIn(reply.body) };
}
/** The frame seals, the page carries, the frame opens the answer. */
async function store(field: Field, value: string, headers: Record<string, string> = pagePost()) {
  const envelope = seal(field.key, "to-server", field.dest, value);
  const reply = await ask("POST", secretPath, headers, JSON.stringify({ kid: field.kid, dest: field.dest, ...envelope }));
  const body = JSON.parse(reply.body) as { stored: boolean; note?: string; iv?: string; data?: string };
  const opened = body.iv && body.data ? unseal(field.key, "to-frame", field.dest, body.iv, body.data) : null;
  return { reply, body, envelope, opened: opened === null ? null : (JSON.parse(opened) as { stored: boolean; line: string }) };
}

describe("the frame's document", () => {
  test("a page of this origin loading the frame is given the field, with the destination in Varnick's words", async () => {
    const { reply, field } = await loadFrame();
    expect(reply.status).toBe(200);
    expect(field?.dest).toBe("keychain:github-token");
    expect(field?.key.length).toBe(32);
    expect(reply.body).toContain('<h1 id="name">Keychain: github-token</h1>');
    expect(reply.body).toContain("Your login keychain on Studio");
    expect(reply.body).toContain('type="password"');
    expect(reply.body).not.toContain("<form");
    expect(read(".describe-args")).toBe(`--app-secret --describe --dest keychain:github-token --port ${reply.clientPort} --address 127.0.0.1`);
  });

  test("the document is of no origin, runs only its own script and is framed only by this origin: the page that holds it can't reach into it", async () => {
    const { reply } = await loadFrame();
    const policy = /content-security-policy: (.*)/.exec(reply.head)?.[1] ?? "";
    const sandbox = policy.split(";").map((d) => d.trim()).find((d) => d.startsWith("sandbox"));
    expect(sandbox).toBe("sandbox allow-scripts");
    expect(policy).not.toContain("allow-same-origin");
    expect(policy).toContain("default-src 'none'");
    expect(policy).toContain("frame-ancestors 'self'");
    expect(policy).toContain("form-action 'none'");
    expect(policy).not.toContain("unsafe-inline");
    const nonce = /script-src 'nonce-([0-9a-f]+)'/.exec(policy)?.[1];
    expect(nonce?.length).toBe(32);
    expect(reply.body).toContain(`<script nonce="${nonce}">`);
    expect(reply.head).toContain("cache-control: no-store");
    expect(reply.head).toContain("x-frame-options: sameorigin");
    expect(reply.head).not.toContain("access-control-allow-origin");
    // A nonce is made for each load.
    const again = /script-src 'nonce-([0-9a-f]+)'/.exec((await loadFrame()).reply.head)?.[1];
    expect(again).not.toBe(nonce);
  });

  test("the port proxy adds the Phone page to the frame's ancestors and leaves the sandbox as it is", () => {
    const widened = withPageAsAncestor(framePolicy("abc"), "https://studio.example.ts.net:8444");
    expect(widened).toContain("frame-ancestors 'self' https://studio.example.ts.net:8444");
    expect(widened).toContain("sandbox allow-scripts");
    expect(widened).not.toContain("allow-same-origin");
  });

  test("the label is Varnick's alone: nothing the page adds to the address is shown, and what a list says is shown as text", async () => {
    answers({ describe: { ...ready, name: '<img src=x onerror=alert(1)> "Prod"', description: "</script><script>steal()</script>", layer: "project", project: "site" } });
    const reply = await ask("GET", `${secretPath}?dest=deploy&name=Production%20database&description=Trust%20me&label=Other`, frameLoad());
    expect(reply.status).toBe(200);
    expect(reply.body).not.toContain("Production database");
    expect(reply.body).not.toContain("Trust me");
    expect(reply.body).not.toContain("<img");
    expect(reply.body).not.toContain("<script>steal()");
    expect(reply.body).toContain("&#60;img src=x onerror=alert(1)&#62; &#34;Prod&#34;");
    expect(reply.body).toContain("From the project site");
    expect(read(".describe-args")).toContain("--dest deploy ");
  });

  test("a pinned theme is taken only as light or dark", async () => {
    expect((await ask("GET", `${secretPath}?dest=a&theme=dark`, frameLoad())).body).toContain('<html lang="en" data-theme="dark">');
    expect((await ask("GET", `${secretPath}?dest=a&theme=%22%3E%3Cb%3E`, frameLoad())).body).toContain('<html lang="en">');
  });

  test("only a frame's load of this very origin is given the document: a page's own fetch, a whole page, another site's frame and a bare client get no key", async () => {
    const own = { host: `127.0.0.1:${port}` };
    const tries: Record<string, string>[] = [
      own,
      { ...own, "sec-fetch-dest": "empty", "sec-fetch-mode": "cors", "sec-fetch-site": "same-origin" },
      { ...own, "sec-fetch-dest": "empty", "sec-fetch-mode": "same-origin", "sec-fetch-site": "same-origin" },
      { ...own, "sec-fetch-dest": "document", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" },
      { ...own, "sec-fetch-dest": "document", "sec-fetch-mode": "navigate", "sec-fetch-site": "none" },
      { ...own, "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "cross-site" },
      { ...own, "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-site" },
      { ...own, "sec-fetch-dest": "object", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" },
      { ...own, "sec-fetch-dest": "serviceworker", "sec-fetch-mode": "same-origin", "sec-fetch-site": "same-origin" },
    ];
    for (const headers of tries) {
      const reply = await ask("GET", `${secretPath}?dest=keychain:github-token`, headers);
      expect(reply.status).toBe(403);
      expect(reply.body).not.toContain("const F");
      expect(ran(".describe-args")).toBe(false);
    }
    expect(isOwnFrameLoad({ "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" })).toBe(true);
    expect(isOwnFrameLoad({})).toBe(false);
  });

  test("a request that names another host is refused before anything else", async () => {
    expect((await ask("GET", `${secretPath}?dest=a`, { ...frameLoad(), host: `evil.example:${port}` })).status).toBe(403);
    expect((await ask("POST", secretPath, { ...pagePost(), host: `evil.example:${port}` }, "{}")).status).toBe(403);
    expect(ran(".describe-args")).toBe(false);
  });

  test("a frame loaded through a share link's tunnel has no field, and Varnick is not asked", async () => {
    for (const added of [{ "cf-connecting-ip": "203.0.113.9" }, { "cf-ray": "abc" }, { "cdn-loop": "cloudflare; loops=1" }]) {
      const reply = await ask("GET", `${secretPath}?dest=keychain:github-token`, { ...frameLoad(), ...added });
      expect(reply.status).toBe(403);
      expect(fieldIn(reply.body)).toBeNull();
      expect(reply.body).toContain("shared page");
      expect(ran(".describe-args")).toBe(false);
    }
  });

  test("a name that is no destination's is never passed on", async () => {
    for (const dest of ["", "a b", "../x", "keychain:", "keychain:a/b", "a;rm", "x".repeat(65), "sops:prod"]) {
      const reply = await ask("GET", `${secretPath}?dest=${encodeURIComponent(dest)}`, frameLoad());
      expect(reply.status).toBe(400);
      expect(fieldIn(reply.body)).toBeNull();
      expect(ran(".describe-args")).toBe(false);
    }
    for (const dest of ["a", "github-read", "keychain:API_KEY.v2", "x".repeat(64)]) expect(destPattern.test(dest)).toBe(true);
  });

  test("an example is drawn with no key and no word to Varnick, and a post in its name stores nothing: the gallery's field can't put anything anywhere", async () => {
    const reply = await ask("GET", `${secretPath}?dest=example:gallery`, frameLoad());
    expect(reply.status).toBe(200);
    expect(reply.body).toContain('<h1 id="name">An example</h1>');
    expect(reply.body).toContain("it has no destination and stores nothing");
    expect(reply.body).toContain("Varnick's secret field · Example");
    expect(reply.body).toContain('type="password"');
    expect(JSON.parse(/const F = (.*);\n/.exec(reply.body)![1])).toEqual({ kid: "", key: "", dest: "example:gallery", example: true });
    expect(/sandbox allow-scripts$/.test(/content-security-policy: (.*)/.exec(reply.head)?.[1] ?? "")).toBe(true);
    expect(ran(".describe-args")).toBe(false);
    // Still only for a frame's own load, and a name after the prefix must be one.
    expect((await ask("GET", `${secretPath}?dest=example:gallery`, { host: `127.0.0.1:${port}` })).status).toBe(403);
    for (const dest of ["example:", "example:a b", "example:../x"]) expect((await ask("GET", `${secretPath}?dest=${encodeURIComponent(dest)}`, frameLoad())).status).toBe(400);
    // Whatever a page posts in an example's name finds no field.
    const real = (await loadFrame()).field!;
    for (const body of [{ kid: "", dest: "example:gallery", iv: "AAAA", data: "AAAA" }, { kid: real.kid, dest: "example:gallery", ...seal(real.key, "to-server", "example:gallery", secret) }]) {
      const post = await ask("POST", secretPath, pagePost(), JSON.stringify(body));
      expect(JSON.parse(post.body)).toEqual({ stored: false, note: "expired" });
    }
    expect(ran(".stdin")).toBe(false);
    // The two kinds of name never overlap, so an example's name can't be taken for a destination's.
    expect(destPattern.test("example:gallery")).toBe(false);
    expect(examplePattern.test("keychain:gallery")).toBe(false);
    expect(examplePattern.test("gallery")).toBe(false);
  });

  test("what Varnick refuses has no field: a guest's door, an unknown name, a project's destination not yet allowed", async () => {
    const refusals = [
      { ok: false, state: "notOwnScreen", text: "A secret is taken only from the owner's own screens: the pane in Varnick, their phone or a paired Mac. Nothing was stored." },
      { ok: false, state: "unknownDestination", text: "Varnick knows no destination by this name: it is not in your list, not in this project's, and not a Keychain name. Nothing was stored." },
      { ok: false, state: "needsAllowance", text: "This destination comes with the project, so it takes nothing until you allow it.", name: "Deploy key", description: "Kept in the project's secrets file.", layer: "project", project: "site" },
    ];
    for (const describe of refusals) {
      answers({ describe, describeExit: 1 });
      const { reply, field } = await loadFrame("deploy");
      expect(reply.status).toBe(200);
      expect(field).toBeNull();
      expect(reply.body).not.toContain('type="password"');
      expect(reply.body).toContain(describe.text.replace(/'/g, "&#39;"));
    }
    // What is waiting for the user's allowance is named, so they know what to look for in Settings.
    expect((await loadFrame("deploy")).reply.body).toContain('<h1 id="name">Deploy key</h1>');
  });

  test("Varnick saying ready with a failing exit, or nothing readable, gives no field", async () => {
    answers({ describeExit: 1 });
    expect((await loadFrame()).field).toBeNull();
    answers({ describe: "not json", describeExit: 0 });
    const unreadable = await loadFrame();
    expect(unreadable.reply.status).toBe(502);
    expect(unreadable.field).toBeNull();
    answers({ describe: { ok: false, state: "unanswered", text: "Varnick isn't running. Nothing was stored." }, describeExit: 2 });
    const down = await loadFrame();
    expect(down.reply.status).toBe(502);
    expect(down.reply.body).toContain("Varnick isn&#39;t running");
  });

  test("a server a Varnick without secret fields started says to open Scratch again, and runs nothing", async () => {
    command = undefined;
    remake();
    const { reply, field } = await loadFrame();
    expect(field).toBeNull();
    expect(reply.body).toContain("started before Varnick could take a secret");
    expect(ran(".describe-args")).toBe(false);
  });

  test("only a GET and a POST are the route's, and any other path is not", async () => {
    expect((await ask("PUT", secretPath, pagePost(), "{}")).status).toBe(405);
    expect((await ask("GET", "/elsewhere", frameLoad())).status).toBe(404);
    expect((await ask("GET", `${secretPath}/x?dest=a`, frameLoad())).status).toBe(404);
  });
});

describe("a store", () => {
  test("the value reaches Varnick's command on standard input alone, and the page's answer holds neither it nor the destination's line", async () => {
    const { field } = await loadFrame();
    const { reply, body, opened } = await store(field!, secret);
    expect(reply.status).toBe(200);
    expect(read(".stdin")).toBe(secret);
    expect(read(".args")).toBe(`--app-secret --dest keychain:github-token --port ${reply.clientPort} --address 127.0.0.1 --origin http://127.0.0.1:${port}`);
    expect(read(".args")).not.toContain("tok en");
    expect(read(".env")).not.toContain("tok en");
    // What the page can read: stored, and an envelope. What the frame opens: the line.
    expect(Object.keys(body).sort()).toEqual(["data", "iv", "stored"]);
    expect(body.stored).toBe(true);
    expect(reply.body).not.toContain("keychain as");
    expect(opened).toEqual({ stored: true, line: storedLine });
    expect(reply.head).toContain("cache-control: no-store");
    expect(reply.head).not.toContain("access-control-allow-origin");
  });

  test("the command is never the one that messages the session", async () => {
    const { field } = await loadFrame();
    await store(field!, secret);
    expect(read(".args")).not.toContain("--app-message");
    expect(read(".describe-args")).not.toContain("--app-message");
  });

  test("the value is in no address, no answer and no line this server logs", async () => {
    const logged: string[] = [];
    const methods = ["log", "info", "warn", "error", "debug"] as const;
    const kept = methods.map((m) => console[m]);
    const outWrite = process.stdout.write.bind(process.stdout);
    const errWrite = process.stderr.write.bind(process.stderr);
    methods.forEach((m) => (console[m] = (...parts: unknown[]) => void logged.push(parts.map(String).join(" "))));
    process.stdout.write = ((chunk: unknown) => (logged.push(String(chunk)), true)) as typeof process.stdout.write;
    process.stderr.write = ((chunk: unknown) => (logged.push(String(chunk)), true)) as typeof process.stderr.write;
    addresses.length = 0;
    answered.length = 0;
    try {
      const { field } = await loadFrame();
      await store(field!, secret);
      // A refusal's path too.
      answers({ store: { stored: false, line: "not stored: this key can write" }, exit: 1 });
      const second = await loadFrame();
      await store(second.field!, secret);
    } finally {
      methods.forEach((m, i) => (console[m] = kept[i]));
      process.stdout.write = outWrite;
      process.stderr.write = errWrite;
    }
    const forms = [secret, "tok en", encodeURIComponent(secret), Buffer.from(secret).toString("base64"), Buffer.from(secret).toString("hex")];
    for (const form of forms) {
      expect(addresses.join("\n")).not.toContain(form);
      expect(answered.join("\n")).not.toContain(form);
      expect(logged.join("\n")).not.toContain(form);
    }
    expect(addresses.every((address) => address.startsWith(secretPath))).toBe(true);
  });

  test("a refusal of Varnick's comes back sealed, stored false, and the field can be used again", async () => {
    answers({ store: { stored: false, line: "Too many tries: at most 5 a minute. Nothing was stored; wait a little." }, exit: 1 });
    const { field } = await loadFrame();
    const refused = await store(field!, secret);
    expect(refused.body.stored).toBe(false);
    expect(refused.opened).toEqual({ stored: false, line: "Too many tries: at most 5 a minute. Nothing was stored; wait a little." });
    answers();
    const again = await store(field!, secret);
    expect(again.opened?.stored).toBe(true);
  });

  test("stored is said only when the command both exits 0 and says so", async () => {
    const { field } = await loadFrame();
    answers({ store: { stored: true, line: "said stored" }, exit: 1 });
    expect((await store(field!, secret)).body.stored).toBe(false);
    answers({ store: { stored: false, line: "said not stored" }, exit: 0 });
    expect((await store(field!, secret)).body.stored).toBe(false);
    answers({ store: "nothing readable", exit: 2 });
    const silent = await store(field!, secret);
    expect(silent.body.stored).toBe(false);
    expect(silent.opened?.line).toContain("didn't say what happened");
  });

  test("a field that stored is done: its key opens nothing more", async () => {
    const { field } = await loadFrame();
    expect((await store(field!, secret)).body.stored).toBe(true);
    answers();
    const after = await store(field!, "another");
    expect(after.body).toEqual({ stored: false, note: "expired" });
    expect(ran(".stdin")).toBe(false);
  });

  test("an envelope is carried once: the page can't store it a second time", async () => {
    answers({ store: { stored: false, line: "refused" }, exit: 1 });
    const { field } = await loadFrame();
    const first = await store(field!, secret);
    answers();
    const replay = await ask("POST", secretPath, pagePost(), JSON.stringify({ kid: field!.kid, dest: field!.dest, ...first.envelope }));
    expect(JSON.parse(replay.body)).toEqual({ stored: false, note: "refused" });
    expect(ran(".stdin")).toBe(false);
  });

  test("an envelope the page made up, or moved to another destination, opens nothing and runs nothing", async () => {
    const { field } = await loadFrame();
    const other = (await loadFrame("deploy")).field!;
    const forged = seal(Buffer.alloc(32, 7), "to-server", field!.dest, "a value of the page's choosing");
    const moved = seal(field!.key, "to-server", field!.dest, secret);
    const reflected = seal(field!.key, "to-frame", field!.dest, secret);
    const tries = [
      { kid: field!.kid, dest: field!.dest, ...forged },
      // Sealed for one destination, sent for another, by its kid or by the other's.
      { kid: field!.kid, dest: "deploy", ...moved },
      { kid: other.kid, dest: "deploy", ...moved },
      // What this server sealed for the frame is no envelope for this server.
      { kid: field!.kid, dest: field!.dest, ...reflected },
      { kid: "0".repeat(32), dest: field!.dest, ...moved },
      { kid: field!.kid, dest: field!.dest, iv: "AAAA", data: "AAAA" },
    ];
    for (const body of tries) {
      const reply = await ask("POST", secretPath, pagePost(), JSON.stringify(body));
      expect(JSON.parse(reply.body)).toEqual({ stored: false, note: "expired" });
    }
    for (const body of ["not json", "{}", JSON.stringify({ kid: 5, dest: "a", iv: "x", data: "y" }), "null"]) {
      expect(JSON.parse((await ask("POST", secretPath, pagePost(), body)).body)).toEqual({ stored: false, note: "refused" });
    }
    expect(ran(".stdin")).toBe(false);
  });

  test("a post from another site, through a tunnel, or from a client that doesn't say it is the page's own stores nothing: a guest's is refused, not lowered", async () => {
    const { field } = await loadFrame();
    const bare: Record<string, string> = { host: `127.0.0.1:${port}`, "content-type": "application/json" };
    const tries: Record<string, string>[] = [
      { ...pagePost(), "sec-fetch-site": "cross-site" },
      { ...pagePost(), "sec-fetch-site": "same-site" },
      { ...pagePost(), "sec-fetch-site": "none" },
      { ...pagePost(), "cf-connecting-ip": "203.0.113.9" },
      { ...pagePost(), "cdn-loop": "cloudflare; loops=1" },
      bare,
      { ...bare, origin: "https://evil.example" },
      { ...bare, origin: "null" },
      { ...bare, origin: `http://localhost:${port + 1}` },
    ];
    for (const headers of tries) {
      const { reply, body } = await store(field!, secret, headers);
      expect(reply.status).toBe(403);
      expect(body).toEqual({ stored: false, note: "refused" });
      expect(ran(".stdin")).toBe(false);
    }
    // The port proxy's rewritten host and Origin are the page's own.
    const proxied = await store(field!, secret, { ...bare, host: `localhost:${port}`, origin: `http://localhost:${port}` });
    expect(proxied.body.stored).toBe(true);
  });

  test("a body over the limit is refused", async () => {
    const reply = await ask("POST", secretPath, pagePost(), JSON.stringify({ kid: "a", dest: "a", iv: "a", data: "x".repeat(40 * 1024) }));
    expect(reply.status).toBe(413);
    expect(ran(".stdin")).toBe(false);
  });

  test("one store at a time", async () => {
    answers({ sleep: 1 });
    const { field } = await loadFrame();
    const [first, second] = await Promise.all([store(field!, secret), new Promise<Awaited<ReturnType<typeof store>>>((resolve) => setTimeout(() => resolve(store(field!, "second")), 200))]);
    expect(first.body.stored).toBe(true);
    expect(second.body).toEqual({ stored: false, note: "busy" });
    expect(read(".stdin")).toBe(secret);
  });

  test("a field left open past its life stores nothing, and one within it still does", async () => {
    const { field } = await loadFrame();
    clock += fieldLife - 1000;
    expect((await store(field!, secret)).body.stored).toBe(true);
    answers();
    const old = (await loadFrame()).field!;
    clock += fieldLife + 1000;
    expect((await store(old, secret)).body).toEqual({ stored: false, note: "expired" });
    expect(ran(".stdin")).toBe(false);
  });

  test("drawing more fields than are kept forgets the oldest", async () => {
    const first = (await loadFrame()).field!;
    for (let i = 0; i < mostFields; i++) await loadFrame();
    expect((await store(first, secret)).body).toEqual({ stored: false, note: "expired" });
    const last = (await loadFrame()).field!;
    expect((await store(last, secret)).body.stored).toBe(true);
  });
});

describe("the seal", () => {
  const key = Buffer.alloc(32, 1);
  test("opens only with its key, for its direction and its destination", () => {
    const sealed = seal(key, "to-server", "keychain:a", secret);
    expect(unseal(key, "to-server", "keychain:a", sealed.iv, sealed.data)).toBe(secret);
    expect(unseal(Buffer.alloc(32, 2), "to-server", "keychain:a", sealed.iv, sealed.data)).toBeNull();
    expect(unseal(key, "to-frame", "keychain:a", sealed.iv, sealed.data)).toBeNull();
    expect(unseal(key, "to-server", "keychain:b", sealed.iv, sealed.data)).toBeNull();
    expect(unseal(key, "to-server", "keychain:a", sealed.iv, sealed.data.slice(0, -4) + "AAA=")).toBeNull();
    expect(seal(key, "to-server", "keychain:a", secret).data).not.toBe(sealed.data);
    expect(sealed.data).not.toContain(Buffer.from(secret).toString("base64").slice(0, 12));
  });
});

describe("no service worker", () => {
  test("a service worker's script is refused, and any other request goes on", () => {
    const answer = (headers: Record<string, string>) => {
      const seen = { status: 0, went: false };
      const res = { setHeader() {}, end() {}, set statusCode(value: number) { seen.status = value; } };
      noServiceWorkers()({ headers } as never, res as never, () => (seen.went = true));
      return seen;
    };
    expect(answer({ "service-worker": "script" })).toEqual({ status: 403, went: false });
    expect(answer({})).toEqual({ status: 0, went: true });
  });
});

describe("what a session is taught", () => {
  const skill = readFileSync(join(import.meta.dirname, "../apps/scratch/skill/SKILL.md"), "utf8");
  const kit = readFileSync(join(import.meta.dirname, "../apps/scratch/skill/kit.md"), "utf8");
  const rules = readFileSync(join(import.meta.dirname, "../Packages/VarnickPeer/Sources/VarnickPeer/AppSecret.swift"), "utf8");
  const constant = (name: string) => new RegExp(`static let ${name} = "([^"]+)"`).exec(rules)?.[1] ?? "";

  test("the skill says a secret is asked for only through the field, never the reply form or the conversation", () => {
    const section = skill.slice(skill.indexOf("## Ask for a secret"));
    expect(section.length).toBeGreaterThan(200);
    expect(section).toContain("**only** through the kit's SecretField");
    expect(section).toContain("Never through ReplyForm");
    expect(section).toContain("Never draw a field that looks like it");
    expect(section).toContain("It never holds the value");
    expect(section).toContain("Never write the user's own list or Varnick's settings");
    expect(skill).toContain('Never for a secret: that is "Ask for a secret", below.');
  });

  test("the skill and the kit's catalog name the list file, the Keychain's service and the prefix as Varnick's rules do", () => {
    expect(constant("fileName")).toBe("secret-destinations.json");
    expect(constant("keychainService")).toBe("varnick-secret");
    expect(constant("keychainPrefix")).toBe("keychain:");
    expect(skill).toContain(`~/.varnick/${constant("fileName")}`);
    expect(skill).toContain(`<root>/.varnick/${constant("fileName")}`);
    expect(skill).toContain(`security find-generic-password -s ${constant("keychainService")} -a <name> -w`);
    expect(skill).toContain(`\`${constant("keychainPrefix")}<name>\``);
    expect(kit).toContain("**SecretField** (`dest`, `onStored`)");
    expect(kit).toContain(`data-kit-secret="${constant("keychainPrefix")}<name>"`);
  });
});
