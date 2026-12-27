// Shared pages (ADR 0064): a paired Mac or a listed device sees and drives the host's own page in a web pane at an outside address. This file is the
// server's half: who may (the port proxy's rule), the fixed list of what a viewer may send, and one websocket a viewer joined to the running app's
// owner-only socket (`share.sock`), which holds the page. The server passes on only what `parseViewerMessage` built, never the viewer's own bytes.
//
// What is logged: opens, closes and counts. Never a frame, an address, typed text or anything copied.

import type { ServerWebSocket, Socket as UnixSocket, WebSocketHandler } from "bun";
import { dirname, join } from "node:path";
import { decideCaller, type Device, type WhoisNode } from "./checks";
import { decideProxyCaller } from "./proxy";
import { isObject, uuidPattern, type Json } from "./json";
import { clean, Admissions, type Admission } from "./relay";
import { closeCode } from "./terminal";

/** The app's socket, beside the device list in its support folder. A host with no app behind it has none. */
export const shareSocketPath = (devicesPath: string): string => join(dirname(devicesPath), "share.sock");

/** A viewer as the app is told it: a listed device by its id, a paired Mac by its full tailnet name. */
export type ViewerIdentity = { kind: "device"; id: string } | { kind: "mac"; node: string };

/**
 * Who may view: a listed device, or a Mac this host lists, both the user's own untagged nodes (`decideProxyCaller`, the port proxy's rule). Null is a
 * caller who may not. "unknown", as for the port proxy, is one who can't be told this time (`tailscale whois` failed, or the host's Macs couldn't be
 * read): not admitted, and a view already open stays. `key` is what the caps count by.
 */
export function decideViewer(node: WhoisNode | null, selfUserID: string | null, devices: Device[], peers: ReadonlySet<string> | null):
  { identity: ViewerIdentity; key: string; label: string } | "unknown" | null {
  const admitted = decideProxyCaller(node, selfUserID, devices, peers ?? new Set());
  if (!admitted.admitted) return admitted.reason === "unknown" || (admitted.reason === "not-listed" && peers === null) ? "unknown" : null;
  const caller = decideCaller(node, selfUserID, devices);
  const identity: ViewerIdentity = caller.kind === "device" ? { kind: "device", id: caller.device.id } : { kind: "mac", node: node!.dnsName! };
  return { identity, key: admitted.key, label: admitted.label ?? "unknown" };
}

// ---------------------------------------------------------------------------------------------------------------
// What a viewer sends

/** The longest text one message carries: a paste, an address. A longer paste is sent in pieces. */
export const longestText = 100_000;
/** The longest piece of a file, as base64. */
export const longestPiece = 400_000;

const number = (value: unknown, low: number, high: number): number | null => (typeof value === "number" && Number.isFinite(value) && value >= low && value <= high ? value : null);
const whole = (value: unknown, low: number, high: number): number | null => (Number.isInteger(value) ? number(value, low, high) : null);
const string = (value: unknown, most: number): string | null => (typeof value === "string" && value.length <= most ? value : null);
const word = <Word extends string>(value: unknown, words: readonly Word[]): Word | null => (words.includes(value as Word) ? (value as Word) : null);
const flag = (value: unknown): boolean | null => (typeof value === "boolean" ? value : null);

/** `fields` when every one of them was good, else null: a message with one bad field is not a message. */
function built(t: string, fields: Record<string, unknown>): Json | null {
  return Object.values(fields).includes(null) ? null : { t, ...fields };
}

/**
 * Whether an address typed into a shared page's bar is a web one, as the host's own bar would read it (`ClaudeSession.url(from:)`: no `://` gets `http://` for
 * a local address and `https://` otherwise). The host checks it again.
 */
export function isWebAddress(typed: string): boolean {
  const text = typed.trim();
  if (text === "") return false;
  const local = text.startsWith("localhost") || text.startsWith("127.") || /^[0-9]/.test(text);
  try {
    const url = new URL(text.includes("://") ? text : `${local ? "http" : "https"}://${text}`);
    return (url.protocol === "http:" || url.protocol === "https:") && url.hostname !== "";
  } catch {
    return false;
  }
}

/**
 * One of the fixed list of messages, rebuilt from its checked fields alone; null for anything else, which closes the socket. Nothing here names a method
 * or a target of the engine's: the app maps each to its own commands on the one page of the socket's pane.
 */
export function parseViewerMessage(text: string): Json | null {
  let m: unknown;
  try { m = JSON.parse(text); } catch { return null; }
  if (!isObject(m)) return null;
  const at = () => ({ x: number(m.x, 0, 10_000), y: number(m.y, 0, 10_000), mods: whole(m.mods, 0, 15) });
  switch (m.t) {
    case "ping": case "ack": case "back": case "forward": case "reload":
      return { t: m.t };
    case "size":
      return built("size", { w: whole(m.w, 1, 10_000), h: whole(m.h, 1, 10_000), dpr: number(m.dpr, 0.25, 8) });
    case "mouse":
      return built("mouse", { ...at(), kind: word(m.kind, ["down", "up", "move"]), button: word(m.button, ["left", "middle", "right", "none"]), buttons: whole(m.buttons, 0, 7), clicks: whole(m.clicks, 0, 3) });
    case "wheel":
      return built("wheel", { ...at(), dx: number(m.dx, -100_000, 100_000), dy: number(m.dy, -100_000, 100_000) });
    case "key":
      return built("key", { kind: word(m.kind, ["down", "up"]), key: string(m.key, 32), code: string(m.code, 32), keyCode: whole(m.keyCode, 0, 255), text: string(m.text, 8), mods: whole(m.mods, 0, 15) });
    case "text":
      return built("text", { text: string(m.text, longestText) });
    case "copy":
      return built("copy", { cut: flag(m.cut) });
    // Any text: one that isn't a web address is answered in words (`Shares.pass`), not by ending the view.
    case "navigate":
      return built("navigate", { url: string(m.url, 8000) });
    case "dialog":
      return built("dialog", { id: typeof m.id === "string" && /^[0-9]{1,20}$/.test(m.id) ? m.id : null, accept: flag(m.accept), text: string(m.text, longestText) });
    case "select":
      return built("select", { index: whole(m.index, -1, 100_000) });
    case "file":
      return built("file", { ask: whole(m.ask, 0, 1_000_000_000), name: string(m.name, 300), data: typeof m.data === "string" && m.data.length <= longestPiece && /^[A-Za-z0-9+/]*={0,2}$/.test(m.data) ? m.data : null, start: flag(m.start) });
    case "files":
      return built("files", { ask: whole(m.ask, 0, 1_000_000_000), cancel: flag(m.cancel) });
    default:
      return null;
  }
}

/** A frame as the websocket carries it: the page's width and height in points, four bytes each, then the JPEG. */
export function frameBytes(width: number, height: number, jpeg: Uint8Array): Uint8Array {
  const bytes = new Uint8Array(8 + jpeg.length);
  const view = new DataView(bytes.buffer);
  view.setUint32(0, width);
  view.setUint32(4, height);
  bytes.set(jpeg, 8);
  return bytes;
}

// ---------------------------------------------------------------------------------------------------------------
// The channel

const concurrentLimit = 8;
const perViewerLimit = 6;
/** How often a viewer's admission is decided again. The app checks its own lists too, four times a second. */
const recheckMs = 2000;
/** The longest line of the app's: a frame of a large page at full quality. */
const longestLine = 24_000_000;

export interface SharedData {
  kind: "shared";
  pane: string;
  label: string;
  identity: ViewerIdentity;
  admission: Admission;
  /** Whether this viewer is still admitted, asked again while it is connected. */
  still: () => Promise<boolean>;
  opened: number;
  frames: number;
  closed: boolean;
  /** A picture is on its way and the viewer hasn't said it drew it. */
  drawing: boolean;
  /** The newest picture since, which waits for that. */
  waiting?: Uint8Array;
  app?: UnixSocket<undefined>;
  /** What the app's socket hasn't taken yet: bytes, since a write may take part of a line. */
  unsent: Uint8Array;
  recheck?: ReturnType<typeof setInterval>;
}

type Socket = ServerWebSocket<SharedData>;

export class Shares {
  private admissions = new Admissions(concurrentLimit, perViewerLimit);

  constructor(private socketPath: string, private log: (line: string) => void) {}

  /** A place for one more view by this viewer, or null when it, or the host, has its share open already, or `pane` is no pane's id. */
  admit(pane: string | null, viewer: { identity: ViewerIdentity; key: string; label: string }, still: () => Promise<boolean>): SharedData | null {
    if (pane === null || !uuidPattern.test(pane)) return null;
    const admission = this.admissions.admit({ id: viewer.key });
    return admission && { kind: "shared", pane: pane.toLowerCase(), label: viewer.label, identity: viewer.identity, admission, still, opened: Date.now(), frames: 0, closed: false, unsent: new Uint8Array(0), drawing: false };
  }

  handlers(): Pick<WebSocketHandler<SharedData>, "open" | "message" | "close" | "drain"> {
    return {
      open: (ws) => void this.open(ws),
      message: (ws, raw) => {
        const message = typeof raw === "string" ? parseViewerMessage(raw) : null;
        if (!message) return this.finish(ws, closeCode.badRequest, "Bad request");
        this.pass(ws, message);
      },
      close: (ws, code) => {
        this.log(`shared close ${clean(ws.data.label)} ${code} after ${Math.round((Date.now() - ws.data.opened) / 1000)}s frames=${ws.data.frames}`);
        this.cleanup(ws.data);
      },
      drain: () => {},
    };
  }

  private async open(ws: Socket): Promise<void> {
    const data = ws.data;
    let pending = "";
    const decoder = new TextDecoder();
    try {
      const app = await Bun.connect<undefined>({
        unix: this.socketPath,
        socket: {
          data: (_, chunk) => {
            pending += decoder.decode(chunk, { stream: true });
            let end = pending.indexOf("\n");
            while (end >= 0) {
              this.fromApp(ws, pending.slice(0, end));
              pending = pending.slice(end + 1);
              end = pending.indexOf("\n");
            }
            if (pending.length > longestLine) this.finish(ws, closeCode.failed, "Unreadable");
          },
          drain: () => this.flush(data),
          close: () => this.finish(ws, 1000, "Ended"),
          error: () => this.finish(ws, closeCode.failed, "Ended"),
        },
      });
      if (data.closed) return void app.end();
      data.app = app;
    } catch {
      // No app behind this server: the viewer is told, and asks again.
      if (!data.closed) ws.send(JSON.stringify({ t: "unavailable", unavailable: "Varnick isn't running on that machine." }));
      return this.finish(ws, 1000, "No app");
    }
    this.log(`shared open ${clean(data.label)}`);
    // Ahead of anything the viewer sent while the socket was connecting.
    const early = data.unsent;
    data.unsent = new Uint8Array(0);
    this.write(data, `${JSON.stringify({ open: { pane: data.pane, viewer: data.identity } })}\n`);
    this.queue(data, early);
    data.recheck = setInterval(() => void data.still().then((admitted) => { if (!admitted) this.finish(ws, closeCode.refused, "Not listed"); }), recheckMs);
  }

  private pass(ws: Socket, message: Json): void {
    // Answered here: a viewer that hears nothing knows its host is gone.
    if (message.t === "ping") return void ws.send('{"t":"pong"}');
    if (message.t === "navigate" && !isWebAddress(message.url as string)) return void ws.send(JSON.stringify({ t: "note", text: "Only http and https addresses can be opened." }));
    if (message.t === "ack") {
      ws.data.drawing = false;
      this.picture(ws);
    }
    this.write(ws.data, `${JSON.stringify(message)}\n`);
    // An app that reads nothing has a viewer typing into the dark. Room for the pieces of a file sent faster than they are written.
    if (ws.data.unsent.length > 64_000_000) this.finish(ws, closeCode.failed, "The host isn't taking input");
  }

  private write(data: SharedData, line: string): void {
    this.queue(data, new TextEncoder().encode(line));
  }

  private queue(data: SharedData, bytes: Uint8Array): void {
    if (bytes.length === 0) return;
    const joined = new Uint8Array(data.unsent.length + bytes.length);
    joined.set(data.unsent);
    joined.set(bytes, data.unsent.length);
    data.unsent = joined;
    this.flush(data);
  }

  private flush(data: SharedData): void {
    if (!data.app || data.unsent.length === 0) return;
    const taken = data.app.write(data.unsent);
    if (taken > 0) data.unsent = data.unsent.slice(taken);
  }

  /** A line of the app's: a frame goes as bytes, everything else as it came. */
  private fromApp(ws: Socket, line: string): void {
    if (ws.data.closed) return;
    let message: unknown;
    try { message = JSON.parse(line); } catch { return; }
    if (!isObject(message)) return;
    if (message.t === "frame") {
      if (typeof message.d !== "string" || typeof message.w !== "number" || typeof message.h !== "number") return;
      ws.data.waiting = frameBytes(message.w, message.h, Buffer.from(message.d, "base64"));
      this.picture(ws);
    } else {
      ws.send(line);
    }
  }

  /**
   * One picture at a time: never one behind another the viewer hasn't drawn, so a slow link gets fewer pictures and no queue (the app sends a new one
   * after 2 s without an answer, which takes the waiting one's place here).
   */
  private picture(ws: Socket): void {
    const { waiting } = ws.data;
    if (ws.data.drawing || !waiting || ws.data.closed) return;
    ws.data.waiting = undefined;
    ws.data.drawing = true;
    ws.data.frames += 1;
    ws.send(waiting);
  }

  private finish(ws: Socket, code: number, reason: string): void {
    if (ws.data.closed) return;
    this.cleanup(ws.data);
    try { ws.close(code, reason); } catch { /* already closed */ }
  }

  private cleanup(data: SharedData): void {
    if (data.closed) return;
    data.closed = true;
    clearInterval(data.recheck);
    data.app?.end();
    data.app = undefined;
    data.admission.giveBack();
  }
}
