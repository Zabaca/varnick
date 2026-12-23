// make check-scratch: Scratch's Send route (apps/scratch/send.ts) over real HTTP, with a stand-in for Varnick's command. No Varnick, no Vite and no network: the route is
// mounted as Vite mounts a plugin's middleware, on a node:http server, and the stand-in is a script that writes down what it was given.
import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import net from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { cameThroughCloudflare, frameHeaders, hasOwnHost, isCrossSite, isPagesOwn, ownFramesOnly, sendMiddleware, sendPath } from "../apps/scratch/send";

const folder = mkdtempSync(join(tmpdir(), "scratch-send-"));
const standIn = join(folder, "varnick-stand-in");
const written = join(folder, "written");
// Writes the arguments and the standard input down and prints one line; EXIT_WITH and SAY choose the answer.
writeFileSync(
  standIn,
  `#!/bin/sh
printf '%s' "$*" > "${written}.args"
cat > "${written}.stdin"
printf '%s\\n' "\${SAY:-Sent as your words.}"
exit \${EXIT_WITH:-0}
`,
);
chmodSync(standIn, 0o755);

let server: http.Server;
let port = 0;
let command: string | undefined = standIn;

beforeAll(async () => {
  server = http.createServer((req, res) => {
    sendMiddleware({ port, command })(req, res, () => {
      res.statusCode = 404;
      res.end("not here");
    });
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  port = (server.address() as { port: number }).port;
});

afterAll(() => {
  server.close();
  rmSync(folder, { recursive: true, force: true });
});

type Reply = { status: number; body: string; clientPort: number };

/**
 * One request, written by hand on a socket so the test reads the client port the server will see (a client library keeps it to itself): headers as given, Host included.
 * The answer is whole when its headers are in and as many bytes of body as they promise.
 */
function ask(method: string, path: string, headers: Record<string, string>, body?: string): Promise<Reply> {
  return new Promise((resolve, reject) => {
    const socket = net.connect({ host: "127.0.0.1", port });
    let clientPort = 0;
    let raw = "";
    socket.setEncoding("utf8");
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      const split = raw.indexOf("\r\n\r\n");
      const status = Number(raw.slice(0, split < 0 ? undefined : split).split(" ")[1]);
      socket.destroy();
      resolve({ status, body: split < 0 ? "" : raw.slice(split + 4), clientPort });
    };
    socket.on("connect", () => {
      clientPort = socket.localPort ?? 0;
      const head = { ...headers, ...(body === undefined ? {} : { "content-length": String(Buffer.byteLength(body)) }) };
      const lines = Object.entries(head).map(([name, value]) => `${name}: ${value}`);
      socket.write(`${method} ${path} HTTP/1.1\r\n${lines.join("\r\n")}\r\n\r\n${body ?? ""}`);
    });
    socket.on("data", (chunk) => {
      raw += chunk;
      // Whole once the headers are in and as many bytes of body as they promise.
      const split = raw.indexOf("\r\n\r\n");
      if (split < 0) return;
      const promised = Number(/content-length: (\d+)/i.exec(raw.slice(0, split))?.[1] ?? 0);
      if (Buffer.byteLength(raw.slice(split + 4)) >= promised) finish();
    });
    socket.on("error", reject);
    socket.on("close", finish);
  });
}

const own = () => ({ host: `127.0.0.1:${port}`, origin: `http://127.0.0.1:${port}`, "content-type": "application/json", "sec-fetch-site": "same-origin" });
/** The command's arguments for a post that came in on `clientPort` with `origin`. */
const passed = (clientPort: number, origin = `http://127.0.0.1:${port}`) => `--app-message --port ${clientPort} --address 127.0.0.1 --origin ${origin}`;
const args = () => readFileSync(`${written}.args`, "utf8");
const stdin = () => readFileSync(`${written}.stdin`, "utf8");
const forgetWritten = () => {
  for (const suffix of [".args", ".stdin"]) rmSync(written + suffix, { force: true });
};

describe("the guards", () => {
  test("only the server's own local address is its host", () => {
    expect(hasOwnHost("127.0.0.1:5000", 5000)).toBe(true);
    expect(hasOwnHost("localhost:5000", 5000)).toBe(true);
    expect(hasOwnHost("evil.example:5000", 5000)).toBe(false);
    expect(hasOwnHost("127.0.0.1:5001", 5000)).toBe(false);
    expect(hasOwnHost("127.0.0.1", 5000)).toBe(false);
    expect(hasOwnHost(undefined, 5000)).toBe(false);
  });
  test("a request a browser marks as from another site is cross-site; none marked, or the same origin, is not", () => {
    expect(isCrossSite("cross-site")).toBe(true);
    expect(isCrossSite("same-site")).toBe(true);
    expect(isCrossSite("none")).toBe(true);
    expect(isCrossSite("same-origin")).toBe(false);
    expect(isCrossSite(undefined)).toBe(false);
  });
  test("a request is the page's own when a browser says same-origin, or, with no fetch-site at all, when its Origin is this server's", () => {
    expect(isPagesOwn("same-origin", undefined, 5000)).toBe(true);
    expect(isPagesOwn(undefined, "http://127.0.0.1:5000", 5000)).toBe(true);
    expect(isPagesOwn(undefined, "http://localhost:5000", 5000)).toBe(true);
    expect(isPagesOwn(undefined, undefined, 5000)).toBe(false);
    expect(isPagesOwn(undefined, "http://localhost:5001", 5000)).toBe(false);
    expect(isPagesOwn(undefined, "https://localhost:5000", 5000)).toBe(false);
    expect(isPagesOwn(undefined, "https://evil.example", 5000)).toBe(false);
    expect(isPagesOwn(undefined, "null", 5000)).toBe(false);
    expect(isPagesOwn(undefined, ["http://localhost:5000", "http://localhost:5000"], 5000)).toBe(false);
  });
  test("a browser's fetch-site decides alone: an Origin of this server's doesn't make another site's request the page's", () => {
    expect(isPagesOwn("same-site", "http://localhost:5000", 5000)).toBe(false);
    expect(isPagesOwn("cross-site", "http://127.0.0.1:5000", 5000)).toBe(false);
    expect(isPagesOwn("none", "http://localhost:5000", 5000)).toBe(false);
    expect(isPagesOwn(["same-origin", "same-origin"], undefined, 5000)).toBe(false);
  });
  test("every answer keeps the page to frames of its own origin", () => {
    expect(frameHeaders).toEqual({ "content-security-policy": "frame-ancestors 'self'", "x-frame-options": "SAMEORIGIN" });
    const set: Record<string, string> = {};
    let went = false;
    ownFramesOnly()({} as never, { setHeader: (name: string, value: string) => (set[name] = value) } as never, () => (went = true));
    expect(set).toEqual(frameHeaders);
    expect(went).toBe(true);
  });
  test("what Cloudflare adds is told by a cf- header or its name in cdn-loop", () => {
    expect(cameThroughCloudflare({ "cf-connecting-ip": "203.0.113.9" })).toBe(true);
    expect(cameThroughCloudflare({ "cf-ray": "abc" })).toBe(true);
    expect(cameThroughCloudflare({ "cdn-loop": "cloudflare; loops=1" })).toBe(true);
    expect(cameThroughCloudflare({ host: "x", "content-type": "application/json" })).toBe(false);
  });
});

describe("the route", () => {
  test("a same-origin post is passed on with its text on standard input and the connection's port", async () => {
    forgetWritten();
    const reply = await ask("POST", sendPath, own(), JSON.stringify({ text: "go ahead\nand push" }));
    expect(reply.status).toBe(200);
    expect(JSON.parse(reply.body)).toEqual({ sent: true, text: "Sent as your words." });
    expect(stdin()).toBe("go ahead\nand push");
    expect(args()).toBe(passed(reply.clientPort));
    expect(reply.clientPort).toBeGreaterThan(0);
  });

  test("the proxy's rewritten host and Origin, localhost, pass too, the Origin as received", async () => {
    forgetWritten();
    const reply = await ask("POST", sendPath, { ...own(), host: `localhost:${port}`, origin: `http://localhost:${port}` }, JSON.stringify({ text: "x" }));
    expect(reply.status).toBe(200);
    expect(args()).toBe(passed(reply.clientPort, `http://localhost:${port}`));
  });

  test("a request with a cf- header is passed on as a guest's", async () => {
    forgetWritten();
    const reply = await ask("POST", sendPath, { ...own(), "cf-connecting-ip": "203.0.113.9" }, JSON.stringify({ text: "hello from outside" }));
    expect(reply.status).toBe(200);
    expect(args()).toBe(`${passed(reply.clientPort)} --guest`);
  });

  test("a request that names another host is refused and the command doesn't run", async () => {
    forgetWritten();
    const reply = await ask("POST", sendPath, { ...own(), host: `evil.example:${port}` }, JSON.stringify({ text: "x" }));
    expect(reply.status).toBe(403);
    expect(JSON.parse(reply.body).sent).toBe(false);
    expect(() => args()).toThrow();
  });

  test("a request a browser marks as from another site is refused and the command doesn't run", async () => {
    forgetWritten();
    const reply = await ask("POST", sendPath, { ...own(), "sec-fetch-site": "cross-site" }, JSON.stringify({ text: "x" }));
    expect(reply.status).toBe(403);
    expect(() => args()).toThrow();
  });

  test("a request with no fetch-site header and no Origin (a script that says nothing of itself) is passed on as a guest's, with an empty Origin", async () => {
    forgetWritten();
    const headers: Record<string, string> = { ...own() };
    delete headers["sec-fetch-site"];
    delete headers.origin;
    const reply = await ask("POST", sendPath, headers, JSON.stringify({ text: "x" }));
    expect(reply.status).toBe(200);
    expect(args()).toBe(`${passed(reply.clientPort, "")} --guest`);
  });

  test("with no fetch-site header, an Origin that is this server's (a browser too old to send one; the proxy writes localhost) is the page's own, and any other is a guest's", async () => {
    const bare: Record<string, string> = { ...own() };
    delete bare["sec-fetch-site"];
    for (const origin of [`http://127.0.0.1:${port}`, `http://localhost:${port}`]) {
      forgetWritten();
      const reply = await ask("POST", sendPath, { ...bare, origin }, JSON.stringify({ text: "yes" }));
      expect(args()).toBe(passed(reply.clientPort, origin));
    }
    for (const origin of ["https://evil.example", `http://localhost:${port + 1}`, "null"]) {
      forgetWritten();
      const reply = await ask("POST", sendPath, { ...bare, origin }, JSON.stringify({ text: "yes" }));
      expect(args()).toBe(`${passed(reply.clientPort, origin)} --guest`);
    }
  });

  test("the page's own post, through the proxy's rewritten host too, is never passed on as a guest's", async () => {
    for (const host of [`127.0.0.1:${port}`, `localhost:${port}`]) {
      forgetWritten();
      const reply = await ask("POST", sendPath, { ...own(), host }, JSON.stringify({ text: "yes" }));
      expect(args()).toBe(passed(reply.clientPort));
    }
  });

  test("only a POST sends, and any other path is not the route's", async () => {
    forgetWritten();
    expect((await ask("GET", sendPath, own())).status).toBe(405);
    expect((await ask("POST", "/elsewhere", own(), "{}")).status).toBe(404);
    expect(() => args()).toThrow();
  });

  test("a body that isn't JSON with a text is refused", async () => {
    forgetWritten();
    expect((await ask("POST", sendPath, own(), "not json")).status).toBe(400);
    expect((await ask("POST", sendPath, own(), JSON.stringify({ text: 5 }))).status).toBe(400);
    expect(() => args()).toThrow();
  });

  test("a body over the limit is refused", async () => {
    expect((await ask("POST", sendPath, own(), JSON.stringify({ text: "x".repeat(70 * 1024) }))).status).toBe(413);
  });

  test("a refusal of Varnick's is the answer, in its words, with sent false", async () => {
    process.env.EXIT_WITH = "1";
    process.env.SAY = "Messages between sessions is off in Varnick's Settings (Claude). Nothing was sent.";
    const reply = await ask("POST", sendPath, own(), JSON.stringify({ text: "x" }));
    delete process.env.EXIT_WITH;
    delete process.env.SAY;
    expect(reply.status).toBe(200);
    expect(JSON.parse(reply.body)).toEqual({ sent: false, text: "Messages between sessions is off in Varnick's Settings (Claude). Nothing was sent." });
  });

  test("Varnick not answering is a 502 with its words", async () => {
    process.env.EXIT_WITH = "2";
    process.env.SAY = "Varnick isn't running. Nothing was sent.";
    const reply = await ask("POST", sendPath, own(), JSON.stringify({ text: "x" }));
    delete process.env.EXIT_WITH;
    delete process.env.SAY;
    expect(reply.status).toBe(502);
    expect(JSON.parse(reply.body).sent).toBe(false);
  });

  test("a server that started before Varnick named the command says to open Scratch again", async () => {
    command = undefined;
    const reply = await ask("POST", sendPath, own(), JSON.stringify({ text: "x" }));
    command = standIn;
    expect(reply.status).toBe(200);
    expect(JSON.parse(reply.body).sent).toBe(false);
    expect(JSON.parse(reply.body).text).toContain("started before Varnick could send messages");
  });

  test("text with shell characters reaches the command as it is, never through a shell", async () => {
    forgetWritten();
    const text = "$(touch pwned); `id` \"quoted\" 'single' & | > <";
    await ask("POST", sendPath, own(), JSON.stringify({ text }));
    expect(stdin()).toBe(text);
  });
});
