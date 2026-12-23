// Scratch's Send: the one route Scratch has of its own. A page posts the text a user typed to `/__varnick/send`, and it goes to the Claude session this Scratch was
// split from, by the command Varnick names in `VARNICK_APP_MESSAGE`. Varnick decides what the text is (the user's word or a guest's note) from the door it
// came in by and the page it came from, never from a word of this file's; it refuses what must not reach the command at all, and tells Varnick the connection, the
// request's `Origin` exactly as received (`--origin`, without which nothing is the user's word) and the two things it can know about a request that is not this page's
// own: that it came through Cloudflare, which a share link's tunnel does and its sender can't undo, and that it doesn't say it
// is this page's (`isPagesOwn`). What comes from the user's screens is the user's word, whichever app sends it (ADR 0063), so a press on a Scratch page is an approval:
// the page is also kept out of other sites' frames (`ownFramesOnly`). None of this tells a browser from a program that writes a browser's headers: that is the door's
// part on this Mac, and nobody's on the user's other devices (ADR 0059, "What this gives up"). The guards apply to any route of any app that sends (the `custom-apps`
// skill says so).
import type { IncomingMessage, ServerResponse } from "node:http";
import { spawn } from "node:child_process";

export const sendPath = "/__varnick/send";

/** The longest request body read: well over the longest text Varnick takes (it refuses a longer one in its own words, and owns that number), with room for JSON. */
const bodyLimit = 64 * 1024;

/**
 * Whether the request names this server's own local address. The pane, the port proxy and the user's share tunnel all do; a site that points its own name at this
 * Mac does not, so a page of that site can't post here through the user's browser.
 */
export function hasOwnHost(host: string | undefined, port: number): boolean {
  return host === `127.0.0.1:${port}` || host === `localhost:${port}`;
}

/** Whether a browser says the request is from another site: its fetch-site header, when there is one, is anything but same-origin. */
export function isCrossSite(fetchSite: string | string[] | undefined): boolean {
  if (fetchSite === undefined) return false;
  return fetchSite !== "same-origin";
}

/**
 * Whether the request says it is this page's own: a browser's `Sec-Fetch-Site: same-origin`, which a page's script can neither write nor remove, or, from a browser
 * that sends no such header (Safari before 16.4, on the phone), an `Origin` that is this server's own, which the port proxy writes in place of the proxied address.
 * A request that says neither is passed on as a guest's. `origin` is ignored when the browser sent its fetch-site.
 */
export function isPagesOwn(fetchSite: string | string[] | undefined, origin: string | string[] | undefined, port: number): boolean {
  if (fetchSite !== undefined) return fetchSite === "same-origin";
  return origin === `http://127.0.0.1:${port}` || origin === `http://localhost:${port}`;
}

/**
 * What every answer of Scratch's server says about frames: only a page of this very origin may frame it. A press on a Scratch page counts as the user's word, so a
 * site open in another pane must not be able to show the page inside its own and draw over it. The phone's tab view frames the page from the Phone page's origin;
 * the port proxy adds that one origin to the policy and drops the older header, which can name none (`withPageAsAncestor` in PhonePage/proxy.ts).
 */
export const frameHeaders: Record<string, string> = { "content-security-policy": "frame-ancestors 'self'", "x-frame-options": "SAMEORIGIN" };

/** The middleware that puts `frameHeaders` on every answer: added first, ahead of every other plugin's and of Vite's own. */
export function ownFramesOnly() {
  return (_req: IncomingMessage, res: ServerResponse, next: (error?: unknown) => void) => {
    for (const [name, value] of Object.entries(frameHeaders)) res.setHeader(name, value);
    next();
  };
}

/** Whether the request carries what Cloudflare adds to everything it forwards (a share link's tunnel): any `cf-` header, or Cloudflare in `cdn-loop`. */
export function cameThroughCloudflare(headers: IncomingMessage["headers"]): boolean {
  for (const name of Object.keys(headers)) if (name.startsWith("cf-")) return true;
  const loop = headers["cdn-loop"];
  return (Array.isArray(loop) ? loop.join(",") : (loop ?? "")).toLowerCase().includes("cloudflare");
}

export type Run = (command: string, args: string[], text: string) => Promise<{ code: number; output: string }>;

/** Runs the command with the text on standard input, never through a shell, and returns its exit status and its one line. */
export const runCommand: Run = (command, args, text) =>
  new Promise((resolve) => {
    const child = spawn(command, args, { stdio: ["pipe", "pipe", "ignore"] });
    let output = "";
    child.stdout.on("data", (chunk) => (output += chunk));
    child.on("error", () => resolve({ code: 2, output: "Varnick's command couldn't run. Nothing was sent." }));
    child.on("close", (code) => resolve({ code: code ?? 2, output: output.trim() }));
    child.stdin.on("error", () => {});
    child.stdin.end(text);
  });

function answer(res: ServerResponse, status: number, body: { sent: boolean; text: string }) {
  res.statusCode = status;
  res.setHeader("content-type", "application/json");
  res.setHeader("cache-control", "no-store");
  res.end(JSON.stringify(body));
}

/** The body as text, or null when it is over `bodyLimit`. What is over is read and thrown away, up to a megabyte, so the refusal can still be answered. */
async function readBody(req: IncomingMessage): Promise<string | null> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 1024 * 1024) break;
    if (size <= bodyLimit) chunks.push(Buffer.from(chunk));
  }
  return size > bodyLimit ? null : Buffer.concat(chunks).toString("utf8");
}

/**
 * The middleware, to be added ahead of Vite's own (so a page file can't take the path, and so the host is checked here: Vite's own check comes later). `command` is
 * `VARNICK_APP_MESSAGE`, empty or missing in a server that started before Varnick could send messages.
 */
export function sendMiddleware(options: { port: number; command: string | undefined; run?: Run }) {
  const run = options.run ?? runCommand;
  return async (req: IncomingMessage, res: ServerResponse, next: (error?: unknown) => void) => {
    const path = (req.url ?? "/").split("?")[0];
    if (path !== sendPath) return next();
    if (req.method !== "POST") return answer(res, 405, { sent: false, text: "Send takes a POST." });
    if (!hasOwnHost(req.headers.host, options.port)) return answer(res, 403, { sent: false, text: "This request names another address than this page's own. Nothing was sent." });
    if (isCrossSite(req.headers["sec-fetch-site"])) return answer(res, 403, { sent: false, text: "This request comes from another site. Nothing was sent." });
    const raw = await readBody(req);
    if (raw === null) {
      res.setHeader("connection", "close");
      return answer(res, 413, { sent: false, text: "The request is too large. Nothing was sent." });
    }
    let text: unknown;
    try {
      text = (JSON.parse(raw) as { text?: unknown }).text;
    } catch {
      text = undefined;
    }
    if (typeof text !== "string") return answer(res, 400, { sent: false, text: 'Send takes JSON like {"text": "..."}. Nothing was sent.' });
    if (!options.command) {
      return answer(res, 200, { sent: false, text: "This Scratch started before Varnick could send messages. Close this pane and open Scratch again. Nothing was sent." });
    }
    const args = ["--app-message"];
    // The connection, as this server sees it: the client's port and the address it came from (the family matters: ::1 and 127.0.0.1 are not one connection).
    const { remotePort, remoteAddress } = req.socket;
    if (remotePort && remoteAddress) args.push("--port", String(remotePort), "--address", remoteAddress);
    // Which page sent it, as the browser wrote it: Varnick takes it for the user's word only when it is this server's own address.
    args.push("--origin", req.headers.origin ?? "");
    if (cameThroughCloudflare(req.headers) || !isPagesOwn(req.headers["sec-fetch-site"], req.headers.origin, options.port)) args.push("--guest");
    const { code, output } = await run(options.command, args, text);
    // Exit 0: sent. 1: refused, in Varnick's words. 2: Varnick isn't answering.
    answer(res, code === 2 ? 502 : 200, { sent: code === 0, text: output || "Varnick didn't say what happened. Nothing may have been sent." });
  };
}
