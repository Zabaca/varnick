import { describe, expect, test } from "bun:test";
import { doneSettleMs, type PushPayload } from "./pushrule";
import { SubscriptionStore } from "./pushstore";
import { PushWatcher, tickMs, type PushWorld } from "./pushwatch";
import { b64u } from "./webpush";

const own = "aaaaaaaa-0000-4000-8000-000000000000";
const phone = "bbbbbbbb-0000-4000-8000-000000000000";
const tab = "eeeeeeee-0000-4000-8000-000000000000";
const pane = "ffffffff-0000-4000-8000-000000000000";
const p256dh = b64u.encode(new Uint8Array([4, ...Array.from({ length: 64 }, (_, index) => index)]));

/** One pane the phone controls, on a fake clock, with the phone subscribed. `set` is a hook writing the pane's word or message. */
function rig(devices = new Map([[phone, "Phone"]])) {
  let now = 1_000_000_000_000;
  const store = new SubscriptionStore({ read: () => null, write: () => {} }, "k");
  store.upsert(phone, { endpoint: "https://fcm.googleapis.com/fcm/send/1", p256dh, auth: b64u.encode(new Uint8Array(16)), switches: null }, now);
  const listed: Record<string, unknown> = { id: pane, kind: "claude", title: "A secret title", running: true, control: phone, clients: 1, turn: "working" };
  const dates = { turn: now, message: 0, stop: 0 };
  const sends: PushPayload[] = [];
  const logs: string[] = [];
  const world: PushWorld = {
    now: () => now, ownID: own, askTabs: async () => ({ ok: true, reply: { tabs: [{ tab, panes: [{ ...listed, turnAge: Math.floor((now - dates.turn) / 1000) }] }] } }),
    turnDates: (ids) => new Map(ids.map((id) => [id, { ...dates }])), stopOfAnotherConversation: () => false, newPaneFolder: () => false, tabsStamp: () => "1", devices: () => devices,
    presence: () => null, presenceMarker: () => {}, hasPaneOpen: () => false, send: async (_to, payload) => { sends.push(payload); return { outcome: "sent", status: 201 }; }, log: (line) => logs.push(line),
  };
  const watcher = new PushWatcher(world, store);
  const advance = async (ms: number) => { for (let left = ms; left > 0; left -= tickMs) { now += tickMs; await watcher.tick(); await watcher.settled(); } };
  const set = (fields: Record<string, unknown>, written: Partial<typeof dates>) => { Object.assign(listed, fields); Object.assign(dates, written); };
  return { store, sends, logs, advance, set, now: () => now };
}

describe("a push", () => {
  test("a finished turn is one push, and a question is one", async () => {
    for (const [turn, kind] of [["waiting", "done"], ["question", "question"]] as const) {
      const r = rig();
      await r.advance(tickMs);
      r.set({ turn }, { turn: r.now(), stop: r.now() });
      await r.advance(doneSettleMs * 4);
      expect(r.sends).toEqual([{ v: 1, kind, tab, pane }]);
    }
  });

  test("carries none of a message's words, and the log names no session, tab, device id or address", async () => {
    const r = rig();
    await r.advance(tickMs);
    r.set({ message: { title: "A secret message", body: "secret", id: r.now() } }, { message: r.now() });
    await r.advance(doneSettleMs * 2);
    expect(r.sends).toEqual([{ v: 1, kind: "message", tab, pane }]);
    expect(r.logs.join("\n")).toContain("sent 201");
    for (const secret of ["secret", pane, tab, phone, own, "fcm.googleapis"]) expect(r.logs.join("\n")).not.toContain(secret);
  });

  test("a device the host no longer lists gets nothing and loses its subscription", async () => {
    const r = rig(new Map());
    await r.advance(tickMs);
    r.set({ turn: "waiting" }, { turn: r.now(), stop: r.now() });
    await r.advance(doneSettleMs * 2);
    expect(r.sends).toEqual([]);
    expect(r.store.all()).toEqual([]);
  });
});
