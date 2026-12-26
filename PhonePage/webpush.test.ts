import { describe, expect, test } from "bun:test";
import { sendPush, type SendWorld } from "./pushsend";
import { b64u, encrypt, generatePushKey, isPushEndpoint, publicKeyBytes, type PushKey } from "./webpush";

// RFC 8291 section 5: the worked example, every value as the RFC prints it.
const example = {
  plaintext: "When I grow up, I want to be a watermelon",
  authSecret: "BTBZMqHH6r4Tts7J_aSIgg",
  receiverPublic: "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
  senderPrivate: "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw",
  senderPublic: "BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8",
  salt: "DGv6ra1nlYgDCS1FRnbzlw",
  body:
    "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27ml" +
    "mlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPT" +
    "pK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN",
};

test("a push is encrypted for the phone alone, as RFC 8291's worked example", async () => {
  const point = b64u.decode(example.senderPublic);
  const sender: PushKey = { kty: "EC", crv: "P-256", x: b64u.encode(point.slice(1, 33)), y: b64u.encode(point.slice(33, 65)), d: example.senderPrivate };
  const out = await encrypt({
    plaintext: new TextEncoder().encode(example.plaintext), receiverPublic: b64u.decode(example.receiverPublic), authSecret: b64u.decode(example.authSecret), sender, salt: b64u.decode(example.salt),
  });
  expect(b64u.encode(out.body)).toBe(example.body);
});

describe("where a push may go", () => {
  test("only a known push service, over https on 443", () => {
    for (const good of ["https://fcm.googleapis.com/fcm/send/abc:def", "https://web.push.apple.com/QWERTY", "https://updates.push.services.mozilla.com/wpush/v2/abc", "https://wns2-par02p.notify.windows.com/w/?token=abc"]) {
      expect(isPushEndpoint(good)).toBe(true);
    }
    for (const bad of [
      "http://fcm.googleapis.com/x", "https://fcm.googleapis.com:8443/x", "https://localhost/x", "https://127.0.0.1/x", "https://[::1]/x", "https://100.64.0.1/x", "https://example.com/x",
      "https://fcm.googleapis.com.evil.example/x", "https://evilfcm.googleapis.com/x", "https://user:pass@fcm.googleapis.com/x", "https://x.notify.windows.com.evil.example/x", "not a url", "",
    ]) expect(isPushEndpoint(bad)).toBe(false);
  });

  test("a stored address that isn't one is never fetched, and a redirect is not followed", async () => {
    const calls: { url: string; init: RequestInit }[] = [];
    const world: SendWorld = {
      fetch: (async (url: string, init: RequestInit) => { calls.push({ url, init }); return new Response(null, { status: 201 }); }) as unknown as typeof fetch, sleep: async () => {}, now: () => 1_000_000,
    };
    const key = await generatePushKey();
    const to = (endpoint: string) => ({ endpoint, p256dh: b64u.encode(publicKeyBytes(key)), auth: b64u.encode(new Uint8Array(16)) });
    expect((await sendPush(world, key, to("http://localhost:8444/x"), { v: 1, kind: "test" })).outcome).toBe("failed");
    expect(calls).toEqual([]);
    expect((await sendPush(world, key, to("https://fcm.googleapis.com/x"), { v: 1, kind: "test" })).outcome).toBe("sent");
    expect(calls[0]!.init.redirect).toBe("manual");
  });
});
