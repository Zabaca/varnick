// Who may see and drive a shared page, and what a viewer may send: a viewer acts as the user on any site the host is signed in to.

import { describe, expect, test } from "bun:test";
import type { Device, WhoisNode } from "./checks";
import { decideViewer, isWebAddress, parseViewerMessage, Shares } from "./sharing";

const ME = "10000000000000001";
const ID = "5f0f3a4e-2b6e-4c0a-9d58-0a2f6f8d1c11";
const node = (change: Partial<WhoisNode> = {}): WhoisNode => ({ stableID: "nPHONE", label: "phone-1", dnsName: "phone-1.example.ts.net", tagged: false, sharee: false, userID: ME, ...change });
const devices: Device[] = [{ id: ID, node: "nPHONE", name: "Phone" }];
const macs = new Set(["other-mac.example.ts.net"]);
const mac = { stableID: "nMAC", label: "other-mac", dnsName: "other-mac.example.ts.net" };

describe("who may view", () => {
  test("a listed device and a paired Mac, each told to the app as what it is", () => {
    expect(decideViewer(node(), ME, devices, macs)).toMatchObject({ identity: { kind: "device", id: ID } });
    expect(decideViewer(node(mac), ME, devices, macs)).toMatchObject({ identity: { kind: "mac", node: "other-mac.example.ts.net" } });
  });

  test("nobody else: unknown, unlisted, unpaired, tagged, shared in or another user's", () => {
    // Not told who it is: not admitted, and not taken for a stranger.
    expect(decideViewer(null, ME, devices, macs)).toBe("unknown");
    expect(decideViewer(node({ stableID: "nOTHER", dnsName: "stranger.example.ts.net" }), ME, devices, macs)).toBeNull();
    expect(decideViewer(node(mac), ME, devices, new Set())).toBeNull();
    expect(decideViewer(node(mac), ME, devices, null)).toBe("unknown");
    for (const change of [{ tagged: true }, { sharee: true }, { userID: "20000000000000002" }]) {
      expect(decideViewer(node(change), ME, devices, macs)).toBeNull();
      expect(decideViewer(node({ ...mac, ...change }), ME, devices, macs)).toBeNull();
    }
  });

  test("a view is of a pane's id and nothing else", () => {
    const shares = new Shares("/nonexistent", () => {});
    const viewer = decideViewer(node(), ME, devices, macs);
    if (viewer === null || viewer === "unknown") throw new Error("the listed device wasn't admitted");
    for (const pane of [null, "", "browser", "../share.sock", `${ID}/x`]) expect(shares.admit(pane, viewer, async () => true)).toBeNull();
    expect(shares.admit(ID.toUpperCase(), viewer, async () => true)?.pane).toBe(ID);
  });
});

describe("what a viewer may send", () => {
  const parse = (message: unknown) => parseViewerMessage(JSON.stringify(message));

  test("only the listed messages, and never the engine's own commands", () => {
    for (const message of [
      { method: "Runtime.evaluate", params: { expression: "document.cookie" } },
      { t: "Runtime.evaluate", expression: "1" },
      { t: "evaluate", expression: "1" },
      { t: "open", pane: ID },
      { open: { pane: ID, viewer: { kind: "device", id: ID } } },
      [], "size", 1, null,
    ]) expect(parse(message)).toBeNull();
    expect(parseViewerMessage("not json")).toBeNull();
  });

  test("a message is rebuilt from its own fields, so nothing rides along", () => {
    expect(parse({ t: "reload", method: "Page.navigate", sessionId: "x" })).toEqual({ t: "reload" });
    expect(parse({ t: "text", text: "hi", method: "x" })).toEqual({ t: "text", text: "hi" });
  });

  test("a field out of bounds or of another type refuses the message", () => {
    const mouse = { t: "mouse", kind: "down", button: "left", buttons: 1, clicks: 1, x: 10, y: 10, mods: 0 };
    expect(parse(mouse)).toEqual(mouse);
    for (const change of [{ x: -1 }, { x: "10" }, { kind: "drag" }, { button: "back" }, { buttons: 1.5 }, { mods: 16 }]) expect(parse({ ...mouse, ...change })).toBeNull();
    expect(parse({ t: "text", text: "a".repeat(100_001) })).toBeNull();
    expect(parse({ t: "file", ask: 1, name: "a", data: "not base64!", start: true })).toBeNull();
    expect(parse({ t: "dialog", id: "1); x", accept: true, text: "" })).toBeNull();
  });

  test("an address typed into the bar is a web one", () => {
    for (const url of ["https://example.com/a", "example.com", "localhost:5173", "127.0.0.1:3000"]) expect(isWebAddress(url)).toBe(true);
    for (const url of ["file:///etc/passwd", "javascript://x%0aalert(1)", "chrome://settings", "data://text/html,x", "swift docs", "", "   "]) expect(isWebAddress(url)).toBe(false);
  });

  test("an address that isn't a web one is answered in words and never reaches the app", () => {
    const shares = new Shares("/nonexistent", () => {});
    const viewer = decideViewer(node(), ME, devices, macs);
    if (viewer === null || viewer === "unknown") throw new Error("the listed device wasn't admitted");
    const data = shares.admit(ID, viewer, async () => true)!;
    const said: string[] = [];
    shares.handlers().message!({ data, send: (text: string) => said.push(text) } as never, JSON.stringify({ t: "navigate", url: "file:///etc/passwd" }));
    expect(data.unsent.length).toBe(0);
    expect(JSON.parse(said[0]).t).toBe("note");
  });
});
