import { describe, expect, test } from "bun:test";
import type { Device } from "./checks";
import type { RelayResult } from "./home";
import {
  agentsOf, closePane, isInsideFolder, parseCloseBody, parseDoneBody, parseRestartBody, parseResumeBody, parseSplitBody, parseStartBody, promptLimitBytes, reopenTab, restartPane,
  splitFiles, splitTab, startSession, type Asker,
} from "./launch";
import { PROTOCOL as V } from "./fixtures/protocol";

const device: Device = { id: "5f0f3a4e-2b6e-4c0a-9d58-0a2f6f8d1c11", node: "nEXAMPLE4CNTRL", name: "Phone" };
const folder = "/home/alex/Projects/play/cc";
const tab = "3b9d6a40-1e52-4c7f-9a08-6d2c5e8f1a77";
const other = "00000000-0000-4000-8000-00000000000a";
const fixedID = "11111111-2222-4333-8444-555555555555";
const first = "aaaaaaaa-0000-4000-8000-0000000000a1";
const terminal = "bbbbbbbb-0000-4000-8000-0000000000b1";
const page = "cccccccc-0000-4000-8000-0000000000c1";
const ok = (reply: Record<string, unknown>): RelayResult => ({ ok: true, reply: { v: V, ok: true, ...reply } });
const lost: RelayResult = { ok: false, error: "The relay didn't answer in time" };

/** The host's `tabs`: one tab, its panes controlled by `control` (this phone by default). */
const listed = (control: string | null = device.id, id = tab) => ok({
  tabs: [{
    tab: id, control, clients: 1,
    panes: [
      { id: first, kind: "claude", title: "Fix it", folder, running: true, control },
      { id: terminal, kind: "terminal", title: "Terminal", folder, running: true, control },
      { id: page, kind: "web", title: "Page", url: "https://example.com/" },
    ],
  }],
});
const projects = ok({ projects: [{ path: folder }] });
const agents = ok({ folder, agents: [{ name: "reviewer", description: "", project: false }] });

/** A relay that answers by operation and remembers what it was asked. */
function fakeRelay(answers: Record<string, RelayResult>) {
  const calls: { op: string; by: string | null; fields: Record<string, unknown> }[] = [];
  const asker: Asker = {
    async ask(op, by, fields = {}) {
      calls.push({ op, by, fields });
      return answers[op] ?? { ok: false, error: `no answer for ${op}` };
    },
  };
  return { asker, calls, asked: (op: string) => calls.filter((call) => call.op === op) };
}

describe("what a body may ask", () => {
  const forged = { id: "x", by: "someone", skipPermissions: true, op: "end", v: 1 };

  test("only its own fields are read: no identity, no skipped permissions", () => {
    expect(parseStartBody({ folder, agent: "reviewer", prompt: "Hi", ...forged })).toEqual({ ok: true, value: { folder, agent: "reviewer", prompt: "Hi" } });
    expect(parseSplitBody({ tab, pane: first, kind: "claude", agent: "reviewer", prompt: "Hi", folder: "/etc", ...forged }))
      .toEqual({ ok: true, value: { tab, pane: first, kind: "claude", agent: "reviewer", prompt: "Hi" } });
    expect(parseCloseBody({ tab, pane: first, session: "varnick-x", ...forged })).toEqual({ ok: true, value: { tab, pane: first } });
  });

  test("a prompt or an agent can't be an option to claude, and holds no control characters", () => {
    for (const bad of [{ prompt: "--dangerously-skip-permissions" }, { prompt: "-p hello" }, { prompt: "a\0b" }, { prompt: "esc\x1b[31m" }, { prompt: "a".repeat(promptLimitBytes) }, { agent: "--settings=/tmp/x.json" }, { agent: "a\nb" }]) {
      expect(parseStartBody({ folder, ...bad })).toMatchObject({ ok: false });
      expect(parseSplitBody({ tab, pane: first, kind: "claude", ...bad })).toMatchObject({ ok: false });
    }
  });

  test("a folder and a file are clean absolute paths", () => {
    for (const bad of ["relative/path", "~/project", "/with\nnewline", "/with\0nul"]) expect(parseStartBody({ folder: bad })).toMatchObject({ ok: false });
    for (const bad of ["relative.ts", `${folder}/../etc/passwd`, `${folder}/a\nb`]) expect(parseSplitBody({ tab, pane: first, kind: "file", file: bad })).toMatchObject({ ok: false });
  });

  test("a tab and a pane are ids", () => {
    for (const bad of [undefined, "", "not-a-uuid", `--${tab}`, `${tab}\n`]) {
      for (const parsed of [
        parseResumeBody({ tab: bad }), parseDoneBody({ tab: bad }), parseCloseBody({ tab: bad, pane: first }), parseCloseBody({ tab, pane: bad }),
        parseRestartBody({ tab: bad, pane: first }), parseRestartBody({ tab, pane: bad }), parseSplitBody({ tab: bad, pane: first, kind: "claude" }), parseSplitBody({ tab, pane: bad, kind: "claude" }),
      ]) expect(parsed).toMatchObject({ ok: false });
    }
  });
});

describe("starting a session", () => {
  test("is asked as the device, and never with permissions skipped", async () => {
    const relay = fakeRelay({ projects, agents, start: ok({ folder }) });
    expect((await startSession(relay.asker, device, "linux box", { folder, agent: "reviewer", prompt: "Hi" }, () => fixedID)).status).toBe(200);
    expect(relay.calls.every((call) => call.by === device.id)).toBe(true);
    expect(relay.asked("start")[0]!.fields).toEqual({ start: { id: fixedID, folder, prompt: "Hi", agent: "reviewer" } });
  });

  test("a folder that isn't one of the host's projects, or an agent that isn't the folder's, starts nothing", async () => {
    for (const bad of [{ folder: "/etc", agent: null }, { folder, agent: "nobody" }]) {
      const relay = fakeRelay({ projects, agents, start: ok({}) });
      expect((await startSession(relay.asker, device, "linux box", { ...bad, prompt: "" }, () => fixedID)).status).toBe(400);
      expect(relay.asked("start")).toEqual([]);
    }
    const relay = fakeRelay({ projects, agents });
    expect((await agentsOf(relay.asker, device, "linux box", "/etc")).status).toBe(400);
    expect(relay.asked("agents")).toEqual([]);
  });

  test("a tab that is open on the host is not opened a second time", async () => {
    const relay = fakeRelay({ tabs: listed(other), reopen: ok({}) });
    expect(await reopenTab(relay.asker, device, "linux box", tab)).toMatchObject({ status: 409, body: { openTab: tab } });
    expect(relay.asked("reopen")).toEqual([]);
  });
});

describe("a tab the phone doesn't control, or a pane that isn't in it", () => {
  const refused: [string, RelayResult, string, number][] = [
    ["a tab controlled elsewhere", listed(other), first, 409], ["a tab nobody controls", listed(null), first, 409],
    ["a tab that isn't listed", listed(device.id, other), first, 404], ["a pane of another tab", listed(), other, 400],
  ];
  for (const [name, tabs, pane, status] of refused) {
    test(`${name}: nothing is added, closed, restarted or read`, async () => {
      const relay = fakeRelay({ tabs, agents, start: ok({}), end: ok({}), restartPane: ok({}), files: ok({ entries: [] }) });
      const answers = [
        await splitTab(relay.asker, device, "Mac mini", { tab, pane, kind: "claude", agent: null, prompt: "" }, () => fixedID, false),
        await closePane(relay.asker, device, "Mac mini", { tab, pane }),
        await restartPane(relay.asker, device, "Mac mini", { tab, pane }),
        await splitFiles(relay.asker, device, "Mac mini", tab, pane, null, false),
      ];
      expect(answers.map((answer) => answer.status)).toEqual([status, status, status, status]);
      expect(relay.calls.every((call) => call.op === "tabs")).toBe(true);
    });
  }
});

describe("adding a pane", () => {
  test("is asked as the device, with no folder and no skipped permissions", async () => {
    const relay = fakeRelay({ tabs: listed(), agents, start: ok({ tab }) });
    expect((await splitTab(relay.asker, device, "linux box", { tab, pane: first, kind: "claude", agent: "reviewer", prompt: "Look" }, () => fixedID, false)).status).toBe(200);
    expect(relay.calls.every((call) => call.by === device.id)).toBe(true);
    expect(relay.asked("start")[0]!.fields).toEqual({ start: { id: fixedID, prompt: "Look", kind: "claude", agent: "reviewer" }, tab, pane: first, axis: "sideBySide" });
  });

  test("a file or a folder outside the pane's folder is refused, and an app the host doesn't list", async () => {
    expect(isInsideFolder(`${folder}/a/b`, folder)).toBe(true);
    const relay = fakeRelay({ tabs: listed(), apps: ok({ folder, apps: [{ folder: "scratch", name: "Scratch" }] }), start: ok({}), files: ok({ entries: [] }) });
    for (const outside of ["/etc", "/home/alex", `${folder}x/a`]) {
      expect((await splitTab(relay.asker, device, "Mac mini", { tab, pane: first, kind: "file", file: outside } as never, () => fixedID, false)).status).toBe(400);
      expect((await splitFiles(relay.asker, device, "Mac mini", tab, first, outside, false)).status).toBe(400);
    }
    expect((await splitTab(relay.asker, device, "Mac mini", { tab, pane: first, kind: "app", app: "nope" } as never, () => fixedID, false)).status).toBe(400);
    expect([...relay.asked("start"), ...relay.asked("files")]).toEqual([]);
  });
});

describe("what ends work", () => {
  test("closing a pane names that pane alone: its session, or the page itself", async () => {
    for (const [pane, fields] of [[first, { tab, session: `varnick-${first}` }], [terminal, { tab, session: `varnick-${terminal}` }], [page, { tab, pane: page }]] as const) {
      const relay = fakeRelay({ tabs: listed(), end: ok({}) });
      expect((await closePane(relay.asker, device, "Mac mini", { tab, pane })).status).toBe(200);
      expect(relay.asked("end")).toEqual([{ op: "end", by: device.id, fields }]);
    }
  });

  test("a restart whose answer was lost is not asked again: a second would end what the first started", async () => {
    const relay = fakeRelay({ tabs: listed(), restartPane: lost });
    expect((await restartPane(relay.asker, device, "linux box", { tab, pane: first })).status).toBe(502);
    expect(relay.asked("restartPane")).toHaveLength(1);
  });

  test("a terminal is not restarted", async () => {
    const relay = fakeRelay({ tabs: listed(), restartPane: ok({}) });
    expect((await restartPane(relay.asker, device, "linux box", { tab, pane: terminal })).status).toBe(400);
    expect(relay.asked("restartPane")).toEqual([]);
  });
});
