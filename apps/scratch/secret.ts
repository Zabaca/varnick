// Scratch's secret field (ADR 0060): how a page lets the user hand a secret (a key, a token) to this Mac without the value reaching the session, which Send's text does.
// The page names a destination and nothing more. The field is a frame this server draws at `/__varnick/secret?dest=<name>`, with the destination's name and description as
// Varnick gives them (`VARNICK_APP_SECRET --describe`), never as the page words them. The frame's document is sandboxed by its own header, so it is of no origin: the page
// that holds it, which the session wrote, can read neither the field nor the label, and cannot change them. What the user types is sealed in the frame with a key only the
// frame and this server hold, carried by the page as an envelope it cannot open (so the request is the page's own, same-origin, and passes the port proxy as Send does),
// opened here and handed to Varnick's command on standard input. The page learns stored or refused; the destination's own line comes back sealed, for the frame alone.
//
// Send's guards apply (the server's own host, never another site, never through Cloudflare), and here a request that is not the page's own is refused, not lowered: a
// guest stores nothing. Whether the request came in at the user's door, which destination the name means and whether a project's destination was allowed are Varnick's
// to say; this file never reads a list. None of it stops a page from drawing a field of its own that looks like this one: the scratch skill forbids it, and ADR 0060 says
// what that is worth.
import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";
import type { IncomingMessage, ServerResponse } from "node:http";
import { cameThroughCloudflare, hasOwnHost, isCrossSite, isPagesOwn, runCommand, type Run } from "./send";

export const secretPath = "/__varnick/secret";

/** A destination's name as a page may write it: a listed id, or `keychain:` and a name. Varnick checks it again (`AppSecret.isName`). */
export const destPattern = /^(?:keychain:)?[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/;

/** A name that draws the field as an example, which the kit's gallery shows: `example:` and a name. It is this server's alone and never Varnick's: no command is run for
 * it, no key is made, and whatever is typed into it stays in the frame, which says it is an example. A page can only make a field do less by it. */
export const examplePattern = /^example:[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/;
const exampleShown: Shown = { ok: true, state: "example", text: "", name: "An example", description: "The secret field as a page would show it. This one is an example: it has no destination and stores nothing.", layer: "example" };

/** The longest request body read: a sealed value of the longest length Varnick takes (4096 bytes), as base64 in JSON, with room. */
const bodyLimit = 32 * 1024;
/** How long a drawn field can still store: a field left open over a night still works in the morning, and one left for days does not. */
export const fieldLife = 12 * 60 * 60 * 1000;
/** The fields kept at once; drawing one more forgets the oldest. */
export const mostFields = 64;

/** What Varnick says a destination is (`--describe`): `ok` when a value may go to it from this screen, else `state` and `text` say why not. */
export type Shown = { ok: boolean; state: string; text: string; name?: string; description?: string; layer?: "keychain" | "user" | "project" | "example"; project?: string };

type Field = { key: Buffer; dest: string; made: number; used: Set<string> };
/** What the frame's script is given: the field's key and destination, or, for an example, neither a key nor anything to send. */
type FrameField = { kid: string; key: string; dest: string; example?: true };
type Direction = "to-server" | "to-frame";

const bound = (direction: Direction, dest: string) => Buffer.from(`varnick-secret:${direction}:${dest}`);

/** Seals a text with a field's key (AES-256-GCM, a fresh nonce, bound to the direction and the destination), as the frame's WebCrypto opens it: the tag follows the data. */
export function seal(key: Buffer, direction: Direction, dest: string, text: string): { iv: string; data: string } {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  cipher.setAAD(bound(direction, dest));
  const data = Buffer.concat([cipher.update(text, "utf8"), cipher.final(), cipher.getAuthTag()]);
  return { iv: iv.toString("base64"), data: data.toString("base64") };
}

/** Opens what `seal`, or the frame, sealed; null when it was not sealed with this key for this direction and destination. */
export function unseal(key: Buffer, direction: Direction, dest: string, iv: string, data: string): string | null {
  try {
    const nonce = Buffer.from(iv, "base64");
    const sealed = Buffer.from(data, "base64");
    if (nonce.length !== 12 || sealed.length < 16) return null;
    const decipher = createDecipheriv("aes-256-gcm", key, nonce);
    decipher.setAAD(bound(direction, dest));
    decipher.setAuthTag(sealed.subarray(sealed.length - 16));
    return Buffer.concat([decipher.update(sealed.subarray(0, sealed.length - 16)), decipher.final()]).toString("utf8");
  } catch {
    return null;
  }
}

/**
 * Refuses a service worker's script: a page that registered one could put it between the frame and this server, read the frame's document (its key with it) and draw
 * a field of its own in the frame's place. A browser marks the script's request, and a page's script can't unmark it. No Scratch page has had a use for one.
 */
export function noServiceWorkers() {
  return (req: IncomingMessage, res: ServerResponse, next: (error?: unknown) => void) => {
    if (req.headers["service-worker"] === undefined) return next();
    res.statusCode = 403;
    res.setHeader("content-type", "text/plain");
    res.setHeader("cache-control", "no-store");
    res.end("Scratch serves no service worker.");
  };
}

/**
 * Whether a browser says the request loads a frame of a page of this very origin: the only way the field's document is given out. A page's script can neither write
 * these headers nor make such a request and read its answer, so the document, and the key in it, reach the frame and nothing else. A browser that sends none of them
 * (Safari before 16.4) gets no field.
 */
export function isOwnFrameLoad(headers: IncomingMessage["headers"]): boolean {
  return headers["sec-fetch-dest"] === "iframe" && headers["sec-fetch-mode"] === "navigate" && headers["sec-fetch-site"] === "same-origin";
}

const escapeHtml = (text: string) => text.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
/** JSON for an inline script: no character that could end the script or the line. */
const scriptJson = (value: unknown) => JSON.stringify(value).replace(/[<>&\u2028\u2029]/g, (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, "0")}`);

/** The policy of the frame's document. `sandbox` with no `allow-same-origin` is what keeps the page out of it: the document is of no origin, whatever tag loaded it. */
export const framePolicy = (nonce: string) =>
  `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors 'self'; sandbox allow-scripts`;

const where = (shown: Shown) =>
  shown.layer === "keychain" ? "Keychain" : shown.layer === "user" ? "From your own list" : shown.layer === "project" ? `From the project ${shown.project ?? ""}`.trim() : shown.layer === "example" ? "Example" : "";

const frameStyle = `
:root { color-scheme: light dark; --text: light-dark(#1c1c1e, #f2f2f7); --muted: light-dark(#6b6b70, #a1a1a8); --line: light-dark(#d4d4d8, #3a3a3f); --panel: light-dark(#ffffff, #1c1c1e); --ok: light-dark(#1a7f37, #4ade80); --bad: light-dark(#b42318, #f97066); }
:root[data-theme="light"] { color-scheme: light; }
:root[data-theme="dark"] { color-scheme: dark; }
* { box-sizing: border-box; }
html, body { margin: 0; background: var(--panel); color: var(--text); font: 14px/1.45 -apple-system, system-ui, sans-serif; }
main { padding: 12px 14px; display: grid; gap: 6px; }
.from { margin: 0; font-size: 11px; letter-spacing: .04em; text-transform: uppercase; color: var(--muted); }
h1 { margin: 0; font-size: 15px; font-weight: 600; overflow-wrap: anywhere; }
p { margin: 0; overflow-wrap: anywhere; }
.description, .status { font-size: 12.5px; color: var(--muted); }
.status.ok { color: var(--ok); }
.status.bad { color: var(--bad); }
.row { display: flex; gap: 8px; margin-top: 4px; }
input { flex: 1; min-width: 0; font: inherit; padding: 6px 9px; border: 1px solid var(--line); border-radius: 7px; background: transparent; color: inherit; }
button { font: inherit; padding: 6px 12px; border: 1px solid var(--line); border-radius: 7px; background: transparent; color: inherit; }
button:disabled, input:disabled { opacity: .55; }
[hidden] { display: none; }
`;

// The frame's script. It talks to the page that holds it only through messages: the height it needs, a sealed envelope to carry, a request to be loaded again. An answer is
// taken only from the page above, and only its sealed part is believed.
const frameScript = (field: FrameField | null) => `
(() => {
  const F = ${scriptJson(field)};
  const $ = (id) => document.getElementById(id);
  const input = $("value"), button = $("store"), status = $("status"), again = $("again");
  const tell = (m) => parent.postMessage(Object.assign({ varnickSecret: 1 }, m), location.origin);
  const size = () => tell({ kind: "size", height: Math.ceil(document.documentElement.getBoundingClientRect().height) });
  new ResizeObserver(size).observe(document.documentElement);
  size();
  if (again) again.addEventListener("click", () => tell({ kind: "reload" }));
  if (!F) return;
  const say = (text, tone) => { status.textContent = text; status.className = "status" + (tone ? " " + tone : ""); };
  const notes = {
    unreachable: "This page couldn't reach Scratch. Nothing was stored.",
    expired: "This field is out of date. Nothing was stored; press Load again.",
    busy: "Another store is still running. Nothing was stored; try again in a moment.",
    refused: "Scratch refused the request. Nothing was stored.",
  };
  if (F.example) {
    // The gallery's field: what is typed goes nowhere, not even to the page that holds the frame.
    const refuse = () => { input.value = ""; say("This is an example. Nothing was stored.", "bad"); };
    button.addEventListener("click", refuse);
    input.addEventListener("keydown", (e) => { if (e.key === "Enter") refuse(); });
    return;
  }
  if (!globalThis.crypto || !crypto.subtle) { input.disabled = button.disabled = true; return say("This browser can't seal a secret here. Open the page in Varnick.", "bad"); }
  const text = new TextEncoder(), untext = new TextDecoder();
  const b64 = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes)));
  const unb64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
  const bound = (direction) => text.encode("varnick-secret:" + direction + ":" + F.dest);
  const key = crypto.subtle.importKey("raw", unb64(F.key), "AES-GCM", false, ["encrypt", "decrypt"]);
  let waiting = null;
  const settle = () => { clearTimeout(waiting); waiting = null; input.disabled = button.disabled = false; };
  async function store() {
    if (waiting) return;
    // Taken out of the field at once, whatever happens next.
    const value = input.value;
    input.value = "";
    if (!value) return say("Type or paste the secret first.");
    input.disabled = button.disabled = true;
    say("Storing\\u2026");
    waiting = setTimeout(() => { settle(); say("No answer came. It may or may not have been stored.", "bad"); }, 100000);
    try {
      const iv = crypto.getRandomValues(new Uint8Array(12));
      const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: bound("to-server") }, await key, text.encode(value));
      tell({ kind: "sealed", kid: F.kid, dest: F.dest, iv: b64(iv), data: b64(data) });
    } catch {
      settle();
      say("This browser couldn't seal it. Nothing was stored.", "bad");
    }
  }
  button.addEventListener("click", store);
  input.addEventListener("keydown", (e) => { if (e.key === "Enter") store(); });
  addEventListener("message", async (e) => {
    const m = e.data;
    if (e.source !== parent || !m || m.varnickSecret !== 1 || m.kind !== "answer" || !waiting) return;
    settle();
    if (typeof m.iv !== "string" || typeof m.data !== "string") {
      if (m.note === "expired") { $("row").hidden = true; again.hidden = false; }
      return say(notes[m.note] || notes.unreachable, "bad");
    }
    try {
      const opened = JSON.parse(untext.decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: unb64(m.iv), additionalData: bound("to-frame") }, await key, unb64(m.data))));
      say(String(opened.line), opened.stored === true ? "ok" : "bad");
      if (opened.stored === true) { $("row").hidden = true; again.textContent = "Store another"; again.hidden = false; }
    } catch {
      say("The answer couldn't be read. It may or may not have been stored.", "bad");
    }
  });
})();
`;

/** The frame's document: the destination as Varnick described it and, when a value may go to it, the field. Every word from outside is escaped. */
export function frameDocument(options: { nonce: string; shown: Shown; field: FrameField | null; theme?: string }): string {
  const { nonce, shown, field } = options;
  const theme = options.theme === "light" || options.theme === "dark" ? ` data-theme="${options.theme}"` : "";
  const from = where(shown);
  return `<!doctype html>
<html lang="en"${theme}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>Secret field</title>
<style nonce="${nonce}">${frameStyle}</style>
</head>
<body>
<main>
<p class="from">Varnick's secret field${from ? ` · ${escapeHtml(from)}` : ""}</p>
${shown.name ? `<h1 id="name">${escapeHtml(shown.name)}</h1>` : ""}
${shown.description ? `<p class="description" id="description">${escapeHtml(shown.description)}</p>` : ""}
${field ? `<div class="row" id="row"><input id="value" type="password" autocomplete="off" autocapitalize="off" spellcheck="false" aria-labelledby="name" placeholder="Paste or type the secret"><button id="store" type="button">Store</button></div>` : ""}
<p class="status${field ? "" : " bad"}" id="status" role="status">${escapeHtml(field?.example ? "In a real field, what you type goes to the destination named above and never to the session." : field ? "It goes to this destination only. The session is told that it was stored, never the value." : shown.text)}</p>
<div><button id="again" type="button"${field ? " hidden" : ""}>Load again</button></div>
</main>
<script nonce="${nonce}">${frameScript(field)}</script>
</body>
</html>
`;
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

const startedBefore = "This Scratch started before Varnick could take a secret. Close this pane and open Scratch again.";

/**
 * The middleware, to be added ahead of Vite's own, as Send's is. `command` is `VARNICK_APP_SECRET`, missing in a server a Varnick without secret fields started. It is run
 * with `--app-secret --dest <name>`, the connection's port and address, and `--describe` for a frame or the value on standard input for a store; it prints one line of JSON.
 */
export function secretMiddleware(options: { port: number; command: string | undefined; run?: Run; now?: () => number }) {
  const run = options.run ?? runCommand;
  const now = options.now ?? Date.now;
  const fields = new Map<string, Field>();
  let storing = false;

  const plain = (res: ServerResponse, status: number, text: string) => {
    res.statusCode = status;
    res.setHeader("content-type", "text/plain; charset=utf-8");
    res.setHeader("cache-control", "no-store");
    res.end(text);
  };
  const page = (res: ServerResponse, status: number, shown: Shown, field: FrameField | null, theme?: string) => {
    const nonce = randomBytes(16).toString("hex");
    res.statusCode = status;
    res.setHeader("content-type", "text/html; charset=utf-8");
    res.setHeader("cache-control", "no-store");
    res.setHeader("content-security-policy", framePolicy(nonce));
    res.setHeader("x-frame-options", "SAMEORIGIN");
    res.setHeader("x-content-type-options", "nosniff");
    res.setHeader("referrer-policy", "no-referrer");
    res.end(frameDocument({ nonce, shown, field, theme }));
  };
  const note = (text: string): Shown => ({ ok: false, state: "refused", text });
  const json = (res: ServerResponse, status: number, body: { stored: boolean; note?: string; iv?: string; data?: string }) => {
    res.statusCode = status;
    res.setHeader("content-type", "application/json");
    res.setHeader("cache-control", "no-store");
    res.end(JSON.stringify(body));
  };
  /** The connection, as this server sees it: Varnick finds the door from it (send.ts). */
  const connection = (req: IncomingMessage): string[] => {
    const { remotePort, remoteAddress } = req.socket;
    return remotePort && remoteAddress ? ["--port", String(remotePort), "--address", remoteAddress] : [];
  };
  const forget = () => {
    for (const [kid, field] of fields) if (now() - field.made > fieldLife) fields.delete(kid);
    while (fields.size >= mostFields) fields.delete(fields.keys().next().value as string);
  };

  async function frame(req: IncomingMessage, res: ServerResponse, url: URL) {
    if (!isOwnFrameLoad(req.headers)) return plain(res, 403, "The secret field loads only as a frame of its own Scratch page, in a browser that says so.");
    const theme = url.searchParams.get("theme") ?? undefined;
    if (cameThroughCloudflare(req.headers)) return page(res, 403, note("A secret can't be handed over on a shared page: only from the owner's own screens."), null, theme);
    const dest = url.searchParams.get("dest") ?? "";
    // An example is drawn with no key and no word to Varnick: there is nothing it could store.
    if (examplePattern.test(dest)) return page(res, 200, exampleShown, { kid: "", key: "", dest, example: true }, theme);
    if (!destPattern.test(dest)) return page(res, 400, note("This page asked for a destination by a name that is none. Nothing can be stored."), null, theme);
    if (!options.command) return page(res, 200, note(startedBefore), null, theme);
    const { code, output } = await run(options.command, ["--app-secret", "--describe", "--dest", dest, ...connection(req)], "");
    let shown: Shown | undefined;
    try {
      const read = JSON.parse(output) as Shown;
      if (typeof read.ok === "boolean" && typeof read.text === "string") shown = read;
    } catch {
      shown = undefined;
    }
    if (code === 2 || !shown) return page(res, 502, note(shown?.text || "Varnick isn't answering. Nothing can be stored."), null, theme);
    if (!shown.ok || code !== 0) return page(res, 200, { ...shown, ok: false }, null, theme);
    forget();
    const kid = randomBytes(16).toString("hex");
    const key = randomBytes(32);
    fields.set(kid, { key, dest, made: now(), used: new Set() });
    page(res, 200, shown, { kid, key: key.toString("base64"), dest }, theme);
  }

  async function store(req: IncomingMessage, res: ServerResponse) {
    // A guest stores nothing: what Send passes on as a guest's note is refused here.
    if (isCrossSite(req.headers["sec-fetch-site"]) || cameThroughCloudflare(req.headers) || !isPagesOwn(req.headers["sec-fetch-site"], req.headers.origin, options.port)) {
      return json(res, 403, { stored: false, note: "refused" });
    }
    const raw = await readBody(req);
    if (raw === null) {
      res.setHeader("connection", "close");
      return json(res, 413, { stored: false, note: "refused" });
    }
    let sent: { kid?: unknown; dest?: unknown; iv?: unknown; data?: unknown };
    try {
      sent = JSON.parse(raw) as typeof sent;
    } catch {
      sent = {};
    }
    const { kid, dest, iv, data } = sent ?? {};
    if (typeof kid !== "string" || typeof dest !== "string" || typeof iv !== "string" || typeof data !== "string") return json(res, 400, { stored: false, note: "refused" });
    const field = fields.get(kid);
    if (!field || field.dest !== dest || now() - field.made > fieldLife) return json(res, 200, { stored: false, note: "expired" });
    // An envelope is carried once: the page that carries it can't store the same value a second time.
    if (field.used.has(iv)) return json(res, 200, { stored: false, note: "refused" });
    const value = unseal(field.key, "to-server", dest, iv, data);
    if (value === null) return json(res, 200, { stored: false, note: "expired" });
    field.used.add(iv);
    if (storing) return json(res, 200, { stored: false, note: "busy" });
    if (!options.command) return json(res, 200, { stored: false, ...seal(field.key, "to-frame", dest, JSON.stringify({ stored: false, line: startedBefore })) });
    storing = true;
    let result = { stored: false, line: "Varnick didn't say what happened. Nothing may have been stored." };
    try {
      // The value goes on standard input, never in an argument. Exit 0: stored. 1: refused, in the line's words. 2: Varnick isn't answering.
      // The page's Origin too, as the browser wrote it: Varnick stores only for a request from this server's own page.
      const { code, output } = await run(options.command, ["--app-secret", "--dest", dest, ...connection(req), "--origin", req.headers.origin ?? ""], value);
      try {
        const read = JSON.parse(output) as { stored?: unknown; line?: unknown };
        if (typeof read.line === "string") result = { stored: code === 0 && read.stored === true, line: read.line };
      } catch {
        // what was printed was no answer
      }
    } finally {
      storing = false;
    }
    // A field that stored is done: the frame offers another, which is a new field with a new key.
    if (result.stored) fields.delete(kid);
    json(res, 200, { stored: result.stored, ...seal(field.key, "to-frame", dest, JSON.stringify(result)) });
  }

  return async (req: IncomingMessage, res: ServerResponse, next: (error?: unknown) => void) => {
    let url: URL;
    try {
      url = new URL(req.url ?? "/", "http://scratch.invalid");
    } catch {
      return next();
    }
    if (url.pathname !== secretPath) return next();
    if (!hasOwnHost(req.headers.host, options.port)) return plain(res, 403, "This request names another address than this page's own.");
    if (req.method === "GET") return frame(req, res, url);
    if (req.method === "POST") return store(req, res);
    plain(res, 405, "The secret field takes a GET for its frame and a POST for a store.");
  };
}
