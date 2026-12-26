import { describe, expect, test } from "bun:test";
import { checkOrigin, gateUpgrade, type Device } from "./checks";
import { buildRequest } from "./relay";
import { decideOpen, isSessionName, parseOpen, recheckControl } from "./terminal";
import { PROTOCOL as V } from "./fixtures/protocol";

const device: Device = { id: "5f0f3a4e-2b6e-4c0a-9d58-0a2f6f8d1c11", node: "nEXAMPLE4CNTRL", name: "Phone" };
const mac = "00000000-0000-4000-8000-000000000001";
const name = "varnick-7c0e1f3a-5b2d-4c9e-8a11-3d4f5a6b7c8d";
const reply = (sessions: Record<string, unknown>) => ({ ok: true as const, reply: { v: V, ok: true, sessions } });

describe("a reconnect, from status and the device's id", () => {
  test("a controller's id the relay should have hidden doesn't make the session this device's", () => {
    const opening = decideOpen(reply({ [name]: { running: true, clients: 1, control: mac, controlName: "Mac mini" } }), name, device);
    expect(opening.state).toBe("other");
    expect(JSON.stringify(opening)).not.toContain(mac);
  });
});

describe("the label read a second after a client attaches", () => {
  test("another Mac took the session between the relay's check and the attach: let go with 4001 and its name", () => {
    expect(recheckControl(reply({ [name]: { running: true, controlName: "Mac mini (check)" } }), name, device)).toEqual({ code: 4001, reason: '{"controller":"Mac mini (check)"}' });
  });
});

describe("the first message", () => {
  test("a session, a grid, and take only when it is literally true", () => {
    expect(parseOpen(JSON.stringify({ session: name, cols: 50, rows: 30 }))).toEqual({ session: name, cols: 50, rows: 30, take: false });
    expect(parseOpen(JSON.stringify({ session: name, cols: 50, rows: 30, take: true }))!.take).toBe(true);
    for (const take of ["true", 1, "yes", null, [true]]) expect(parseOpen(JSON.stringify({ session: name, cols: 50, rows: 30, take }))!.take).toBe(false);
  });

  test("a name that isn't varnick-<uuid> is refused", () => {
    for (const session of ["phone", "varnick-", "varnick-not-a-uuid", `${name}x`, `x${name}`, `${name}\n`, "../varnick-7c0e1f3a-5b2d-4c9e-8a11-3d4f5a6b7c8d", 5, null]) {
      expect(parseOpen(JSON.stringify({ session, cols: 50, rows: 30 }))).toBeNull();
      expect(isSessionName(session)).toBe(false);
    }
    expect(isSessionName(name.toUpperCase().replace("VARNICK", "varnick"))).toBe(false);
    expect(isSessionName(name)).toBe(true);
  });

  test("a client's `by` has nowhere to go", () => {
    const open = parseOpen(JSON.stringify({ session: name, cols: 50, rows: 30, by: mac, op: "end" }))!;
    expect(Object.keys(open).sort()).toEqual(["cols", "rows", "session", "take"]);
    // The request is built from the open's fields and the server's device: `by` is written last.
    const request = JSON.parse(buildRequest(V, "attach", device.id, { session: open.session, by: mac }));
    expect(request.by).toBe(device.id);
    expect(request.op).toBe("attach");
  });
});

describe("the websocket upgrade", () => {
  const origin = "https://mac-mini.example.ts.net:8444";
  const headers = (values: Record<string, string>) => new Headers(values);
  const upgrade = { upgrade: "websocket", origin };

  test("a foreign origin, or none, is refused before anything is spawned", () => {
    expect(gateUpgrade("GET", headers({ upgrade: "websocket", origin: "https://evil.example" }), origin)).toEqual({ status: 403, reason: "origin" });
    expect(gateUpgrade("GET", headers({ upgrade: "websocket" }), origin)).toEqual({ status: 403, reason: "origin" });
    expect(gateUpgrade("GET", headers({ upgrade: "websocket", origin: `${origin}.evil.example` }), origin)).toEqual({ status: 403, reason: "origin" });
    expect(checkOrigin("null", origin)).toBe(false);
  });

  test("a cross-site fetch is refused even with the right-looking origin", () => {
    expect(gateUpgrade("GET", headers({ ...upgrade, "sec-fetch-site": "cross-site" }), origin)).toEqual({ status: 403, reason: "cross-site" });
    expect(gateUpgrade("GET", headers({ ...upgrade, "sec-fetch-site": "same-site" }), origin)).toEqual({ status: 403, reason: "cross-site" });
  });
});
