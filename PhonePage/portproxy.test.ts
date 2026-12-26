import { afterEach, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readdirSync, readFileSync, readlinkSync, rmSync, statSync } from "node:fs";
import { request as httpRequest } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { Device, WhoisNode } from "./checks";
import { answers, openPipe, PortProxy, type ProxyWorld } from "./portproxy";

// The proxy on throwaway ports and a copy of its code, never the running page. The "tailnet address" is ::1 and the server is on 127.0.0.1,
// the same port on two addresses as on a real host. Nothing here listens on a tailnet address. It passes with
// HTTP_PROXY and HTTPS_PROXY set or not, because constructing a `PortProxy` exempts localhost.

const NAME = "test.example.ts.net";
const PAGE_ORIGIN = `https://${NAME}:8444`;
const DEVICE: Device = { id: "5f0f3a4e-2b6e-4c0a-9d58-0a2f6f8d1c11", node: "nPHONE", name: "Phone" };
const PHONE: WhoisNode = { stableID: "nPHONE", label: "phone-1", dnsName: "phone-1.example.ts.net", tagged: false, sharee: false, userID: "1" };
const SAME_ORIGIN = { "sec-fetch-site": "same-origin", "sec-fetch-mode": "no-cors", "sec-fetch-dest": "empty" };

const ipv6 = await (async () => {
  try { const probe = Bun.serve({ hostname: "::1", port: 0, fetch: () => new Response("") }); await probe.stop(true); return true; } catch { return false; }
})();

const cleanups: (() => Promise<void> | void)[] = [];
afterEach(async () => { for (const clean of cleanups.splice(0).reverse()) await clean(); });

/** The proxy's record of who is on which connection, empty when it has written none. */
const callers = (folder: string): { port: number; from: number; address: string; node: string | null }[] => {
  try { return JSON.parse(readFileSync(join(folder, "proxy-callers.json"), "utf8")).connections; } catch { return []; }
};

interface Rig { dir: string; port: number; proxy: PortProxy; tabs: { value: Record<string, unknown> }; logs: string[]; world: ProxyWorld; host: string }

/** A server on 127.0.0.1 that echoes what it was asked, a proxy on ::1 in front of it, and a tabs answer naming its port. */
async function rig(change: { whois?: WhoisNode | null; peers?: string[] } = {}): Promise<Rig> {
  const folder = mkdtempSync(join(tmpdir(), "portproxy-"));
  cleanups.push(() => rmSync(folder, { recursive: true, force: true }));
  const backend = Bun.serve({
    hostname: "127.0.0.1",
    port: 0,
    async fetch(request, server) {
      const url = new URL(request.url);
      if (url.pathname === "/ws") return server.upgrade(request) ? undefined : new Response("no", { status: 400 });
      // What the server knows of a request while it handles it: the connection it came in on, and what the proxy has recorded by then.
      if (url.pathname === "/who") return Response.json({ from: server.requestIP(request), host: request.headers.get("host"), body: await request.text(), recorded: callers(folder) });
      if (url.pathname === "/forever") return new Response(new ReadableStream({ start(c) { const tick = setInterval(() => { try { c.enqueue(new TextEncoder().encode("tick\n")); } catch { clearInterval(tick); } }, 30); } }), { headers: { "content-type": "text/event-stream" } });
      return Response.json({ host: request.headers.get("host"), origin: request.headers.get("origin"), method: request.method, path: url.pathname + url.search, body: await request.text() });
    },
    websocket: { open(ws) { ws.send("connected"); }, message() {} },
  });
  cleanups.push(() => { void backend.stop(true); });
  const port = backend.port!;
  const tabs = { value: { tabs: [{ panes: [{ id: "a", kind: "app", port, url: `http://127.0.0.1:${port}/start` }] }] } as Record<string, unknown> };
  const logs: string[] = [];
  const world: ProxyWorld = {
    tabs: async () => ({ ok: true, reply: tabs.value }),
    servePorts: async () => new Set(),
    addresses: async () => ["::1"],
    certificate: async () => ({ ok: false, note: "none" }),
    whois: async () => (change.whois === undefined ? PHONE : change.whois),
    devices: () => [DEVICE],
    peers: async () => new Set(change.peers ?? []),
    log: (line) => logs.push(line),
  };
  const proxy = new PortProxy(world, { dnsName: NAME, userID: "1", reserved: [], pageOrigin: PAGE_ORIGIN, statusPath: join(folder, "status.json"), folder, tls: false, upstreams: ["127.0.0.1"] });
  cleanups.push(() => proxy.stop());
  const host = `${NAME}:${port}`;
  return { dir: folder, port, proxy, tabs, logs, world, host };
}

interface Answer { status: number; text: string; json: () => Record<string, string> }

/** One request to the proxy as a browser on the tailnet would make it. node:http, since fetch follows HTTP_PROXY, which a shell may set. */
const ask = (r: Rig, path: string, init: { method?: string; body?: string; headers?: Record<string, string> } = {}) =>
  new Promise<Answer>((resolve, reject) => {
    const sent = httpRequest({ host: "::1", port: r.port, path, method: init.method ?? "GET", headers: { host: r.host, ...SAME_ORIGIN, ...init.headers } }, (response) => {
      const chunks: Buffer[] = [];
      response.on("data", (chunk) => chunks.push(chunk));
      response.on("end", () => {
        const text = Buffer.concat(chunks).toString("utf8");
        resolve({ status: response.statusCode!, text, json: () => JSON.parse(text) });
      });
    });
    sent.on("error", reject);
    sent.end(init.body);
  });

describe.skipIf(!ipv6)("a port opens and forwards", () => {
  test("a request goes to the server with Host as localhost, the method, the query and the body untouched", async () => {
    const r = await rig();
    await r.proxy.look();
    const reply = (await ask(r, "/a/b?c=d", { method: "POST", body: "payload", headers: { origin: `https://${NAME}:${r.port}` } })).json();
    expect(reply).toEqual({ host: `localhost:${r.port}`, origin: `http://localhost:${r.port}`, method: "POST", path: "/a/b?c=d", body: "payload" });
  });
});

describe.skipIf(!ipv6)("who and what is refused", () => {
  test("a Host that isn't the proxied name and port is 421", async () => {
    const r = await rig();
    await r.proxy.look();
    expect((await ask(r, "/", { headers: { host: `${NAME}:1` } })).status).toBe(421);
    expect((await ask(r, "/", { headers: { host: "100.64.0.1:1" } })).status).toBe(421);
  });

  test("a node that is neither a listed device nor a listed peer gets nothing, and never reaches the server", async () => {
    const r = await rig({ whois: { ...PHONE, stableID: "nOTHER", dnsName: "stranger.example.ts.net" } });
    await r.proxy.look();
    expect((await ask(r, "/")).status).toBe(403);
  });

  test("a failed whois is asked to come back, not refused", async () => {
    const r = await rig({ whois: null });
    await r.proxy.look();
    expect((await ask(r, "/")).status).toBe(503);
  });

  test("another port's fetch and another site's request are refused, a page load is not", async () => {
    const r = await rig();
    await r.proxy.look();
    const sameSite = { "sec-fetch-site": "same-site", "sec-fetch-mode": "cors", "sec-fetch-dest": "empty" };
    expect((await ask(r, "/", { headers: sameSite })).status).toBe(403);
    expect((await ask(r, "/", { headers: { "sec-fetch-site": "cross-site", "sec-fetch-mode": "no-cors", "sec-fetch-dest": "empty" } })).status).toBe(403);
    expect((await ask(r, "/", { headers: { "sec-fetch-site": "none", "sec-fetch-mode": "navigate", "sec-fetch-dest": "document" } })).status).toBe(200);
    expect((await ask(r, "/", { headers: { "sec-fetch-site": "same-site", "sec-fetch-mode": "navigate", "sec-fetch-dest": "iframe" } })).status).toBe(200);
  });

  test("a refusal is logged by its port and code, never its path", async () => {
    const r = await rig();
    await r.proxy.look();
    await ask(r, "/secret-path?token=1", { headers: { host: "wrong:1" } });
    expect(r.logs.some((line) => line === `proxy :${r.port} 421`)).toBe(true);
    expect(r.logs.join("\n")).not.toContain("secret");
  });
});

describe.skipIf(!ipv6)("what stays open", () => {
  const openSocket = async (r: Rig) => {
    const socket = new WebSocket(`ws://[::1]:${r.port}/ws`, { headers: { host: r.host, origin: `https://${NAME}:${r.port}`, ...SAME_ORIGIN } } as unknown as string[]);
    await new Promise<void>((resolve, reject) => { socket.onmessage = () => resolve(); socket.onerror = () => reject(new Error("socket error")); setTimeout(() => reject(new Error("no message")), 3000); });
    return socket;
  };
  const closed = (socket: WebSocket) => new Promise<number>((resolve) => { socket.onclose = (event) => resolve(event.code); setTimeout(() => resolve(-1), 3000); });

  test("a socket of a caller no longer admitted is closed at the next look", async () => {
    const r = await rig();
    await r.proxy.look();
    const socket = await openSocket(r);
    const ended = closed(socket);
    r.world.devices = () => [];
    // The page's whois answer is kept for a minute in the real server; here it is fresh each time.
    await r.proxy.look();
    expect(await ended).toBe(1008);
    expect(r.proxy.heldPorts()).toEqual([r.port]);
  });

  test("a response being streamed to a caller no longer admitted is cut off", async () => {
    const r = await rig();
    await r.proxy.look();
    const ended = new Promise<string>((resolve) => {
      const sent = httpRequest({ host: "::1", port: r.port, path: "/forever", headers: { host: r.host, ...SAME_ORIGIN } }, (response) => {
        response.once("data", () => { r.world.devices = () => []; void r.proxy.look(); });
        response.on("error", () => resolve("error"));
        response.on("aborted", () => resolve("aborted"));
        response.on("close", () => resolve("close"));
      });
      sent.on("error", () => resolve("error"));
      sent.end();
      setTimeout(() => resolve("still open"), 3000);
    });
    expect(await ended).not.toBe("still open");
  });
});

describe.skipIf(!ipv6)("when a port is open", () => {
  test("a port no tab names isn't opened, and one that stops being named closes", async () => {
    const r = await rig();
    r.tabs.value = { tabs: [{ panes: [{ id: "t", kind: "terminal" }] }] };
    await r.proxy.look();
    expect(r.proxy.heldPorts()).toEqual([]);
    expect(await answers("::1", r.port)).toBe(false);
    r.tabs.value = { tabs: [{ panes: [{ id: "a", kind: "app", port: r.port }] }] };
    await r.proxy.look();
    expect(await answers("::1", r.port)).toBe(true);
    r.tabs.value = { tabs: [] };
    await r.proxy.look();
    expect(r.proxy.heldPorts()).toEqual([]);
    expect(await answers("::1", r.port)).toBe(false);
  });
});

// ADR 0062: Varnick learns which device a click came from by the connection the app's server saw it on, so the proxy records that connection with the
// caller's tailnet name before a byte of the request reaches the server.
describe.skipIf(!ipv6)("a request that changes something on an app's port says who made it", () => {
  const MAC: WhoisNode = { ...PHONE, stableID: "nMAC", label: "other-mac", dnsName: "other-mac.example.ts.net" };
  const paired = { whois: MAC, peers: ["other-mac.example.ts.net"] };
  interface Who { from: { address: string; port: number }; host: string; body: string; recorded: { port: number; from: number; address: string; node: string | null }[] }
  const who = async (r: Rig, init: Parameters<typeof ask>[2] = { method: "POST", body: "go" }) => JSON.parse((await ask(r, "/who", init)).text) as Who;

  test("while the server handles it, the record holds the connection it sees and the caller's tailnet name", async () => {
    const r = await rig(paired);
    await r.proxy.look();
    const seen = await who(r);
    expect(seen.recorded).toEqual([{ port: r.port, from: seen.from.port, address: "127.0.0.1", node: MAC.dnsName }]);
    expect(seen.body).toBe("go");
    expect(seen.host).toBe(`localhost:${r.port}`);
  });

  test("a listed device's request is recorded under its own name, whatever a header of the caller's says", async () => {
    const r = await rig();
    await r.proxy.look();
    const seen = await who(r, { method: "POST", headers: { "x-varnick-caller": "other-mac.example.ts.net", "x-forwarded-for": "100.64.0.1" } });
    expect(seen.recorded.map((entry) => entry.node)).toEqual([PHONE.dnsName]);
  });

  test("the record goes once the request is answered", async () => {
    const r = await rig(paired);
    await r.proxy.look();
    await who(r);
    for (let i = 0; i < 50 && callers(r.dir).length > 0; i += 1) await Bun.sleep(10);
    expect(callers(r.dir)).toEqual([]);
  });
});

/** The TCP ports this process listens on: what a sweep of local ports could reach of it. Only its own, so a run knocks on nothing else of the machine's. */
function ownListeningPorts(): number[] {
  if (process.platform === "linux") {
    const inodes = new Set(readdirSync("/proc/self/fd").flatMap((fd) => {
      try { return /^socket:\[(\d+)\]$/.exec(readlinkSync(`/proc/self/fd/${fd}`))?.[1] ?? []; } catch { return []; }
    }));
    return ["/proc/net/tcp", "/proc/net/tcp6"].flatMap((table) => readFileSync(table, "utf8").split("\n").slice(1).flatMap((line) => {
      const fields = line.trim().split(/\s+/);
      return fields[3] === "0A" && inodes.has(fields[9]!) ? [parseInt(fields[1]!.split(":")[1]!, 16)] : [];
    }));
  }
  const listed = Bun.spawnSync(["/usr/sbin/lsof", "-nP", "-a", "-p", String(process.pid), "-iTCP", "-sTCP:LISTEN", "-Fn"]).stdout.toString();
  return [...listed.matchAll(/^n.*:(\d+)$/gm)].map((match) => Number(match[1]));
}

/** A request of a stranger's at a local port: written, then whatever comes back is waited for. */
const knock = (port: number) => new Promise<void>((resolve) => {
  const done = () => { clearTimeout(timer); resolve(); };
  const timer = setTimeout(done, 500);
  Bun.connect({ hostname: "127.0.0.1", port, socket: {
    open(socket) { socket.write("POST /swept HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); },
    data(socket) { socket.end(); done(); }, close: done, error: done, connectError: done,
  } }).catch(done);
});

describe("the pipe a request with a named caller goes through", () => {
  /** A server that notes each request's path and the port it came from, and a pipe to it. */
  async function piped() {
    const folder = mkdtempSync(join(tmpdir(), "pipe-"));
    cleanups.push(() => rmSync(folder, { recursive: true, force: true }));
    const seen: { path: string; from: number }[] = [];
    const server = Bun.serve({ hostname: "127.0.0.1", port: 0, fetch(request, self) {
      seen.push({ path: new URL(request.url).pathname, from: self.requestIP(request)!.port });
      return new Response("ok");
    } });
    cleanups.push(() => { void server.stop(true); });
    const pipe = (await openPipe(folder, "127.0.0.1", server.port!, 5000))!;
    cleanups.push(() => pipe.close());
    const forward = () => fetch(`http://127.0.0.1:${server.port}/forward`, { method: "POST", body: "go", unix: pipe.path, keepalive: false } as RequestInit);
    return { folder, seen, pipe, forward };
  }

  test("a sweep of local ports can't reach it: it is a socket of the folder's, the user's alone, gone once taken", async () => {
    const r = await piped();
    expect(r.pipe.path.startsWith(`${r.folder}/`)).toBe(true);
    expect(statSync(r.pipe.path).isSocket()).toBe(true);
    expect(statSync(r.pipe.path).mode & 0o777).toBe(0o600);
    const ports = ownListeningPorts();
    expect(ports.length).toBeGreaterThan(0);
    for (const port of ports) await knock(port);
    expect(r.seen.filter((request) => request.from === r.pipe.from)).toEqual([]);
    expect(await (await r.forward()).text()).toBe("ok");
    expect(r.seen.filter((request) => request.from === r.pipe.from).map((request) => request.path)).toEqual(["/forward"]);
    expect(existsSync(r.pipe.path)).toBe(false);
    await expect(r.forward()).rejects.toThrow();
  });
});
