import { describe, expect, test } from "bun:test";
import type { Device } from "./checks";
import { escapeHTML, shapeHome, shapePane, unlistedPage } from "./home";
import { buildRequest, relayArguments, relayEnvironment } from "./relay";
import { PROTOCOL as V } from "./fixtures/protocol";

const device: Device = { id: "5f0f3a4e-2b6e-4c0a-9d58-0a2f6f8d1c11", node: "nEXAMPLE4CNTRL", name: "Phone" };
const mac = "00000000-0000-4000-8000-000000000001";
const ok = (reply: Record<string, unknown>) => ({ ok: true as const, reply: { v: V, ok: true, ...reply } });
const host = { name: "Mac mini", headless: false };
const tabA = "aaaaaaaa-0000-4000-8000-00000000000a";

/** A listed pane of a Claude session or a terminal, with what the relay leaves on it for this device. */
const pane = (id: string, fields: Record<string, unknown> = {}) => ({ id, kind: "claude", title: "T", folder: "/f", running: true, ...fields });
const paneA = "aaaaaaaa-0000-4000-8000-0000000000a1";
const paneB = "bbbbbbbb-0000-4000-8000-0000000000b1";

describe("the proxied address of a pane", () => {
  const shape = (fields: Record<string, unknown>) => shapePane({ id: paneA, kind: "app", ...fields }, device)!;

  test("an address that isn't https is not one the page frames", () => {
    for (const bad of ["http://mac-mini.example.ts.net:5173/", "javascript:alert(1)", "data:text/html,x", "nonsense", 5, null]) expect(shape({ proxy: bad }).proxy).toBeNull();
  });
});

describe("a pane", () => {
  test("never passes a controller's id on to the browser", () => {
    const home = shapeHome({
      host, loopback: false, device,
      tabs: ok({ tabs: [{ tab: tabA, control: mac, controlName: "Mac mini", clients: 1, panes: [pane(paneA, { control: mac, controlName: "Mac mini", clients: 1 }), pane(paneB, { control: device.id, clients: 0 })] }] }),
      recent: ok({ recent: [] }),
    });
    const json = JSON.stringify(home);
    expect(json).not.toContain(mac);
    expect(json).not.toContain(device.id);
    expect(json).not.toContain('"control"');
  });
});

describe("the page an unlisted caller gets", () => {
  test("names are escaped", () => {
    const page = unlistedPage({ reason: "not-listed", label: null }, { name: "<script>alert(1)</script>", headless: false }, true);
    expect(page).not.toContain("<script>");
    expect(page).toContain("&lt;script&gt;");
    expect(escapeHTML(`a&b"c'd`)).toBe("a&amp;b&quot;c&#39;d");
  });
});

describe("the relay", () => {
  test("by is the server's alone: a client's by is dropped", () => {
    const request = JSON.parse(buildRequest(V, "tabs", device.id, { by: "11111111-1111-4111-8111-111111111111", op: "rows" }));
    expect(request).toEqual({ v: V, op: "tabs", by: device.id });
  });

  test("text a user typed stays inside the JSON", () => {
    const args = relayArguments("/r", buildRequest(V, "start", device.id, { start: { prompt: "'; rm -rf / #\n" } }));
    expect(args[2]).toMatch(/^[A-Za-z0-9+/=]+$/);
  });

  test("the relay gets a small environment, not the server's", () => {
    expect(relayEnvironment({}, "/home/u")).toEqual({ HOME: "/home/u", PATH: "/usr/bin:/bin" });
    expect(relayEnvironment({ zmxDir: "/tmp/z", userHome: "/tmp/h" }, "/home/u")).toEqual({
      HOME: "/home/u", PATH: "/usr/bin:/bin", VARNICK_ZMX_DIR: "/tmp/z", CFFIXED_USER_HOME: "/tmp/h",
    });
  });
});
