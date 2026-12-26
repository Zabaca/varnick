import { describe, expect, test } from "bun:test";
import { SubscriptionStore, type StoreFile } from "./pushstore";
import { b64u } from "./webpush";

function memory(text: string | null = null): StoreFile {
  return { read: () => text, write: (written) => { text = written; } };
}

const point = b64u.encode(new Uint8Array([4, ...Array.from({ length: 64 }, (_, index) => index)]));
const auth = b64u.encode(new Uint8Array(16));
const endpoint = (n: number) => `https://fcm.googleapis.com/fcm/send/${n}`;
const alice = "11111111-1111-4111-8111-111111111111";

describe("the subscription file", () => {
  test("a subscription survives a restart of the server, with its switches", () => {
    const file = memory();
    const store = new SubscriptionStore(file, "k");
    store.upsert(alice, { endpoint: endpoint(1), p256dh: point, auth, switches: { needsMe: true, done: false, errors: true, messages: true } }, 100);
    const again = new SubscriptionStore(file, "k");
    expect(again.all()).toHaveLength(1);
    expect(again.find(alice, endpoint(1))).toMatchObject({ device: alice, key: "k", switches: { done: false }, added: 100 });
  });

  test("an entry that isn't a valid subscription is dropped, the rest kept", () => {
    const file = memory(JSON.stringify({ v: 1, subscriptions: [
      { device: alice, endpoint: endpoint(1), p256dh: point, auth, key: "k", switches: { needsMe: true, done: true, errors: true }, added: 1 },
      { device: alice, endpoint: "https://127.0.0.1/x", p256dh: point, auth, key: "k", added: 1 },
      { device: alice, endpoint: endpoint(2), p256dh: "short", auth, key: "k", added: 1 },
      "junk",
    ] }));
    const store = new SubscriptionStore(file, "k");
    expect(store.all().map((entry) => entry.endpoint)).toEqual([endpoint(1)]);
  });
});
