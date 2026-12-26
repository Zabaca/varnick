// make check-scratch: Scratch's secret field (apps/scratch/secret.ts, ADR 0060). A value typed there reaches the destination's command on standard input, and no page, address,
// answer or log line. Over real HTTP with a stand-in for Varnick's command; the test plays the frame (it seals as the frame does) and the page (it carries the envelope).
import { afterAll, beforeAll, beforeEach, expect, test, setDefaultTimeout } from "bun:test";
import { chmodSync, existsSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import { join } from "node:path";
import { withPageAsAncestor } from "../PhonePage/proxy";
import { fieldLife, framePolicy, seal, secretMiddleware, secretPath, unseal } from "../apps/scratch/secret";
import { ask as askPort, removeTempFolders, tempFolder } from "./kit-test-helpers";

// Each case starts real processes, which a busy Mac can hold up past the usual 5 s.
setDefaultTimeout(60_000);

const written = join(tempFolder("scratch-secret-"), "written");
const command = `${written}.command`;
const secret = 'tok en"with\\odd-$(chars)-é';
const forms = [secret, "tok en", encodeURIComponent(secret), Buffer.from(secret).toString("base64"), Buffer.from(secret).toString("hex")];
const line = 'Stored in your login keychain as "github-token".';
const dest = "keychain:github-token";

// Asked to describe, it prints the describe answer; else it writes down its arguments, environment and standard input and prints the store answer.
writeFileSync(
  command,
  `#!/bin/sh
case " $* " in *" --describe "*)
  printf '%s' "$*" > "${written}.describe-args"; cat "${written}.describe-answer"; exit "$(cat "${written}.describe-exit")" ;;
esac
printf '%s' "$*" > "${written}.args"; env > "${written}.env"; cat > "${written}.stdin"
cat "${written}.answer"; exit "$(cat "${written}.exit")"
`,
);
chmodSync(command, 0o755);

const ready = { ok: true, state: "ready", text: "", name: "Keychain: github-token", description: "Your login keychain on Studio.", layer: "keychain" };
function answers({ describe = ready as object, describeExit = 0, store = { stored: true, line } as object, exit = 0 } = {}) {
  const files = { "describe-answer": JSON.stringify(describe), "describe-exit": describeExit, answer: JSON.stringify(store), exit };
  for (const [name, text] of Object.entries(files)) writeFileSync(`${written}.${name}`, String(text));
  for (const name of ["args", "stdin", "env", "describe-args"]) rmSync(`${written}.${name}`, { force: true });
}
const read = (name: string) => readFileSync(`${written}.${name}`, "utf8");
const ran = (name: string) => existsSync(`${written}.${name}`);

let server: http.Server;
let port = 0;
let clock = 0;
let middleware: ReturnType<typeof secretMiddleware>;
/** Every address asked for and everything answered, to look for the value in. */
const crossed: string[] = [];

beforeAll(async () => {
  server = http.createServer((req, res) => middleware(req, res, () => res.end()));
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  port = (server.address() as { port: number }).port;
});
beforeEach(() => {
  clock = Date.now();
  middleware = secretMiddleware({ port, command, now: () => clock });
  answers();
});
afterAll(() => {
  server.close();
  removeTempFolders();
});

async function ask(method: string, path: string, headers: Record<string, string>, body?: string) {
  const reply = await askPort(port, method, path, headers, body);
  crossed.push(path, reply.head, reply.body);
  return reply;
}
const frameLoad = () => ({ host: `127.0.0.1:${port}`, "sec-fetch-dest": "iframe", "sec-fetch-mode": "navigate", "sec-fetch-site": "same-origin" });
const pagePost = () => ({ host: `127.0.0.1:${port}`, origin: `http://127.0.0.1:${port}`, "sec-fetch-site": "same-origin" });
const address = (name = dest) => `${secretPath}?dest=${encodeURIComponent(name)}`;

type Field = { kid: string; key: Buffer; dest: string };
/** The frame as a browser loads it, and the field it holds, or null when it holds none. */
async function loadFrame(name = dest) {
  const reply = await ask("GET", address(name), frameLoad());
  const found = JSON.parse(/const F = (.*);\n/.exec(reply.body)?.[1] ?? "null");
  return { reply, field: found && ({ ...found, key: Buffer.from(found.key, "base64") } as Field) };
}
const post = async (body: object, headers: Record<string, string> = pagePost()) => {
  const reply = await ask("POST", secretPath, headers, JSON.stringify(body));
  return { reply, body: JSON.parse(reply.body) as { stored: boolean; note?: string; iv?: string; data?: string } };
};
const envelope = (field: Field, value = secret) => ({ kid: field.kid, dest: field.dest, ...seal(field.key, "to-server", field.dest, value) });

test("the frame is of no origin, runs only its own script and is never kept, so the page that holds it can't reach into it", async () => {
  const { reply, field } = await loadFrame();
  expect(field.key.length).toBe(32);
  const policy = /content-security-policy: (.*)/.exec(reply.head)?.[1] ?? "";
  expect(policy.split(";").map((part) => part.trim())).toContain("sandbox allow-scripts");
  for (const part of ["default-src 'none'", "form-action 'none'", "frame-ancestors 'self'"]) expect(policy).toContain(part);
  expect(policy).not.toContain("unsafe-inline");
  expect(reply.head).toContain("cache-control: no-store");
  expect(reply.head).not.toContain("access-control-allow-origin");
  // The Phone page's proxy widens who may frame it, never the sandbox.
  expect(withPageAsAncestor(framePolicy("abc"), "https://studio.example.ts.net:8444")).toMatch(/sandbox allow-scripts(;|$)/);
});

test("only a frame's load from this very page is given a key: not a script's fetch, a whole page, another site, another host or a share link", async () => {
  const tries: Record<string, string>[] = [
    { host: `127.0.0.1:${port}` },
    { ...frameLoad(), "sec-fetch-dest": "empty", "sec-fetch-mode": "cors" },
    { ...frameLoad(), "sec-fetch-dest": "document" },
    { ...frameLoad(), "sec-fetch-site": "cross-site" },
    { ...frameLoad(), host: `evil.example:${port}` },
    { ...frameLoad(), "cf-connecting-ip": "203.0.113.9" },
  ];
  for (const headers of tries) {
    const reply = await ask("GET", address(), headers);
    expect(reply.status).toBe(403);
    expect(reply.body).not.toContain('"key"');
  }
  expect(ran("describe-args")).toBe(false);
});

test("the label is Varnick's: what the page adds to the address is not shown, and a project's words are text, not markup", async () => {
  answers({ describe: { ...ready, name: "<img src=x>", description: "</script><script>steal()</script>", layer: "project", project: "site" } });
  const { body } = await ask("GET", `${address("deploy")}&name=Production`, frameLoad());
  expect(body).toContain("&#60;img src=x&#62;");
  for (const never of ["Production", "<img", "<script>steal()"]) expect(body).not.toContain(never);
});

test("no field is drawn for a name that is no destination, or one Varnick has not allowed", async () => {
  for (const name of ["", "../x", "a;rm", "keychain:a/b"]) expect((await loadFrame(name)).field).toBeNull();
  expect(ran("describe-args")).toBe(false);
  answers({ describe: { ok: false, state: "needsAllowance", text: "It takes nothing until you allow it." }, describeExit: 1 });
  expect((await loadFrame("deploy")).field).toBeNull();
  answers({ describeExit: 1 });
  expect((await loadFrame()).field).toBeNull();
});

test("the value reaches the command on standard input alone, and no argument, variable, address, answer or log line", async () => {
  const logged: string[] = [];
  const outputs = [process.stdout, process.stderr];
  const kept = outputs.map((output) => output.write);
  const methods = ["log", "info", "warn", "error", "debug"] as const;
  const keptMethods = methods.map((method) => console[method]);
  for (const output of outputs) output.write = ((chunk: unknown) => (logged.push(String(chunk)), true)) as typeof output.write;
  for (const method of methods) console[method] = (...parts: unknown[]) => void logged.push(parts.map(String).join(" "));
  crossed.length = 0;
  try {
    const { field } = await loadFrame();
    const { reply, body } = await post(envelope(field));
    expect(read("stdin")).toBe(secret);
    expect(read("args")).toBe(`--app-secret --dest ${dest} --port ${reply.clientPort} --address 127.0.0.1 --origin http://127.0.0.1:${port}`);
    // The page learns only that it was stored; the destination's line is sealed for the frame.
    expect(Object.keys(body).sort()).toEqual(["data", "iv", "stored"]);
    expect(reply.body).not.toContain("login keychain");
    expect(JSON.parse(unseal(field.key, "to-frame", dest, body.iv!, body.data!)!)).toEqual({ stored: true, line });
    // A refusal's path too.
    const second = await loadFrame();
    const env = read("env");
    answers({ store: { stored: false, line: "not stored" }, exit: 1 });
    await post(envelope(second.field));
    for (const form of forms) expect([env, ...crossed, ...logged].join("\n")).not.toContain(form);
  } finally {
    outputs.forEach((output, i) => (output.write = kept[i]));
    methods.forEach((method, i) => (console[method] = keptMethods[i]));
  }
});

test("the frame's own script hands the page a sealed envelope and never the value", async () => {
  const { reply } = await loadFrame();
  const script = /<script nonce="[^"]+">([\s\S]*)<\/script>/.exec(reply.body)![1];
  const element = () => ({ value: "", textContent: "", hidden: false, on: {} as Record<string, () => void>, addEventListener(name: string, run: () => void) { this.on[name] = run; } });
  const elements: Record<string, ReturnType<typeof element>> = { value: element(), store: element(), status: element(), again: element(), row: element() };
  const told: Record<string, unknown>[] = [];
  const stand = {
    document: { getElementById: (id: string) => elements[id], documentElement: { getBoundingClientRect: () => ({ height: 100 }) } },
    parent: { postMessage: (message: Record<string, unknown>) => told.push(message) },
    location: { origin: "null" },
    ResizeObserver: class { observe() {} },
    addEventListener() {},
    setTimeout: () => 1,
  };
  new Function(...Object.keys(stand), script)(...Object.values(stand));
  elements.value.value = secret;
  elements.store.on.click();
  while (!told.some((message) => message.kind === "sealed")) await Bun.sleep(5);
  expect(elements.value.value).toBe("");
  for (const form of forms) expect(JSON.stringify(told)).not.toContain(form);
  const { body } = await post(told.find((message) => message.kind === "sealed")!);
  expect(body.stored).toBe(true);
  expect(read("stdin")).toBe(secret);
});

test("a post from another site, another host, a share link or a client that doesn't say it is the page's own stores nothing", async () => {
  const { field } = await loadFrame();
  const bare = { host: `127.0.0.1:${port}` };
  const tries: Record<string, string>[] = [
    { ...pagePost(), "sec-fetch-site": "cross-site" },
    { ...pagePost(), host: `evil.example:${port}` },
    { ...pagePost(), "cf-connecting-ip": "203.0.113.9" },
    bare,
    { ...bare, origin: "https://evil.example" },
  ];
  for (const headers of tries) expect((await ask("POST", secretPath, headers, JSON.stringify(envelope(field)))).status).toBe(403);
  expect(ran("stdin")).toBe(false);
});

test("an envelope the page made up, moved to another destination, sent twice or kept too long stores nothing", async () => {
  const { field } = await loadFrame();
  const other = (await loadFrame("deploy")).field;
  const sealed = envelope(field);
  const expired = { stored: false, note: "expired" };
  for (const body of [envelope({ ...field, key: Buffer.alloc(32, 7) }), { ...sealed, dest: "deploy" }, { ...sealed, kid: other.kid, dest: "deploy" }]) {
    expect((await post(body)).body).toEqual(expired);
  }
  answers({ store: { stored: false, line: "refused" }, exit: 1 });
  await post(sealed);
  answers();
  expect((await post(sealed)).body).toEqual({ stored: false, note: "refused" });
  clock += fieldLife + 1000;
  expect((await post(envelope(field))).body).toEqual(expired);
  expect(ran("stdin")).toBe(false);
});

test("a value is said to be stored only when the command both exits 0 and says so", async () => {
  const { field } = await loadFrame();
  for (const [stored, exit] of [[true, 1], [false, 0]] as const) {
    answers({ store: { stored, line }, exit });
    expect((await post(envelope(field))).body.stored).toBe(false);
  }
});
