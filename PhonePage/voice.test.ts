import { describe, expect, test } from "bun:test";
import { buildRequest } from "./relay";
import { audioFields, maxChunkText, parseAudioBody } from "./voice";
import { openMic } from "./page/voicerules.js";
import { PROTOCOL as V } from "./fixtures/protocol";

const id = "2b6b0d6e-8f0a-4c1e-9d3a-5a7c1e2f3b4d";
const run = "7f3c9a10-2b4d-4e8f-a6c1-0d9e8f7a6b5c";
const chunk = (extra: Record<string, unknown> = {}) => ({ id, run, seq: 0, last: false, audio: "AAAA", ...extra });

describe("an audio chunk from the page", () => {
  test("carries no device or session of the body's, and goes as the device", () => {
    const parsed = parseAudioBody(chunk({ rate: 48000, by: "someone", session: "varnick-x", take: true }));
    if (!parsed.ok) throw new Error(parsed.error);
    expect(Object.keys(parsed.value).sort()).toEqual(["audio", "id", "last", "run", "seq"]);
    expect(JSON.parse(buildRequest(V, "voiceAudio", "device", audioFields(parsed.value))).by).toBe("device");
  });

  test("anything malformed is refused", () => {
    for (const body of [null, chunk({ id: "not-a-uuid" }), chunk({ run: "not-a-uuid" }), chunk({ audio: "not base64!" }), chunk({ audio: "A".repeat(maxChunkText + 4) }), chunk({ zone: "../../etc" })]) {
      expect(parseAudioBody(body).ok).toBe(false);
    }
  });
});

test("a Voice mode closed while the microphone was being opened leaves no microphone on", async () => {
  const state = { carMode: false, closed: false };
  let stopped = 0;
  const open = async () => { state.closed = true; return { getTracks: () => [{ stop: () => { stopped += 1; } }] }; };
  expect(await openMic(open, state)).toBeNull();
  expect(stopped).toBe(1);
});
