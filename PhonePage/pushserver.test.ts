import { afterAll, describe, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { Device } from "./checks";
import { keyFileName, loadKey, pushRoute, setupPush, takeKeyFile, writePrivate } from "./pushserver";
import { Shared } from "./pushwatch";
import { b64u, parsePushKey } from "./webpush";

const root = mkdtempSync(join(tmpdir(), "push-"));
afterAll(() => rmSync(root, { recursive: true, force: true }));
let counter = 0;
const folder = () => { const path = join(root, `f${(counter += 1)}`); mkdirSync(path, { recursive: true, mode: 0o700 }); return path; };
const mode = (path: string) => statSync(path).mode & 0o777;

const point = b64u.encode(new Uint8Array([4, ...Array.from({ length: 64 }, (_, index) => index)]));
const auth = b64u.encode(new Uint8Array(16));
const device: Device = { id: "11111111-1111-4111-8111-111111111111", node: "n", name: "Phone" };
const subscription = { endpoint: "https://fcm.googleapis.com/fcm/send/1", keys: { p256dh: point, auth } };

describe("the key", () => {
  test("the file Varnick hands the key over in is read and deleted at once, and nothing is left", () => {
    const dir = folder();
    const file = join(dir, "push-key-handoff");
    writeFileSync(file, "the key", { mode: 0o600 });
    expect(takeKeyFile(file)).toBe("the key");
    expect(existsSync(file)).toBe(false);
    expect(takeKeyFile(file)).toBeUndefined();
    expect(takeKeyFile(undefined)).toBeUndefined();
  });

  test("a headless host makes its key at the first start, owner-only, and keeps it", async () => {
    const dir = folder();
    const first = await loadKey({ folder: dir, panes: "/p", presence: "/q" }, true);
    expect("key" in first).toBe(true);
    expect(mode(join(dir, keyFileName))).toBe(0o600);
    const again = await loadKey({ folder: dir, panes: "/p", presence: "/q" }, true);
    expect(again).toEqual(first);
    expect(parsePushKey(readFileSync(join(dir, keyFileName), "utf8"))).toEqual((first as { key: object }).key as never);
  });

  test("a private file is replaced whole and closed to others", () => {
    const dir = folder();
    const file = join(dir, "x.json");
    writePrivate(file, "one");
    writePrivate(file, "two");
    expect(readFileSync(file, "utf8")).toBe("two");
    expect(mode(file)).toBe(0o600);
  });
});

async function pushIn() {
  const dir = folder();
  const push = await setupPush({
    push: { folder: dir, panes: join(dir, "panes"), presence: join(dir, "presence") }, headless: true, ownID: "66666666-6666-4666-8666-666666666666",
    hostTabs: new Shared(async () => ({ ok: true as const, reply: { tabs: [] } }), () => Date.now(), 1500), tabsStamp: () => "none", devices: () => [device], log: () => {},
  });
  return push!;
}

describe("the routes", () => {
  const world = { now: () => 1000, log: () => {} };

  test("a device sees and removes only its own", async () => {
    const push = await pushIn();
    const other: Device = { ...device, id: "77777777-7777-4777-8777-777777777777", name: "Tablet" };
    await pushRoute(push, device, "/api/push/subscribe", { subscription }, world);
    expect((await pushRoute(push, other, "/api/push/state", { endpoint: subscription.endpoint }, world)).body).toEqual({ ok: true, subscribed: false });
    await pushRoute(push, other, "/api/push/unsubscribe", { endpoint: subscription.endpoint }, world);
    expect(push.store.all()).toHaveLength(1);
  });

  test("an address that isn't a push service's is refused before it is stored", async () => {
    const push = await pushIn();
    for (const endpoint of ["https://example.com/x", "http://fcm.googleapis.com/x", "https://127.0.0.1/x", "https://100.64.1.1:8444/x"]) {
      const refused = await pushRoute(push, device, "/api/push/subscribe", { subscription: { endpoint, keys: { p256dh: point, auth } } }, world);
      expect(refused.status).toBe(400);
    }
    expect(push.store.all()).toEqual([]);
    expect((await pushRoute(push, device, "/api/push/test", { endpoint: "https://example.com/x" }, world)).status).toBe(400);
    expect((await pushRoute(push, device, "/api/push/state", null, world)).status).toBe(400);
  });
});
