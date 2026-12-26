import { describe, expect, test } from "bun:test";
import { actFields, parseActBody, parseFields } from "./automations";
import { draftOf, saveBody } from "./page/automationsrules.js";
import { buildRequest } from "./relay";
import { PROTOCOL as V } from "./fixtures/protocol";

const id = "3b9d6a40-1e52-4c7f-9a08-6d2c5e8f1a77";
const by = "00000000-0000-4000-8000-000000000009";

describe("what the phone may change of an automation", () => {
  test("Skip is never carried, however it is spelled", () => {
    for (const permissions of ["skip", "Skip", "skip permissions", "skip_permissions", "dangerously-skip-permissions", "", 1, null, true]) expect(parseFields({ permissions }).ok).toBe(false);
    for (const permissions of ["varnick_setting", "ask", "allowed_tools_only"]) expect(parseFields({ permissions }).ok).toBe(true);
    expect(parseActBody({ kind: "save", id, fields: { permissions: "skip" } }).ok).toBe(false);
  });

  test("a field that isn't the form's is refused", () => {
    for (const fields of [{ task: "On this site" }, { id }, { input: {} }, { savedBy: "x" }]) expect(parseFields(fields).ok).toBe(false);
  });

  test("a body can't name who is asking", () => {
    const parsed = parseActBody({ kind: "switch", id, on: true, by: "someone", v: 1, op: "start" });
    expect(parsed).toEqual({ ok: true, value: { kind: "switch", id, on: true } });
    expect(JSON.parse(buildRequest(V, "phoneAutomations", by, { ...actFields({ kind: "run", id }), by: "someone" })).by).toBe(by);
  });
});

test("an edit sends only the field that changed, so the rest is never put back over a change made elsewhere", () => {
  const row = {
    id, name: "Daily recap", prompt: "Run /daily-recap", cadence: { kind: "weekdays", hour: 15, minute: 0 }, folder: "/Users/me/Projects/x", agent: "reviewer",
    permissions: "ask", allowedTools: ["WebSearch"], workingLimitMinutes: 30, enabled: true, tellWhenDone: false,
  };
  expect(saveBody(id, draftOf(row), row)).toBeNull();
  expect(saveBody(id, { ...draftOf(row), prompt: "A new prompt" }, row)).toEqual({ kind: "save", id, fields: { prompt: "A new prompt" } });
});
