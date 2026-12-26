// make check-scratch: who Scratch's Send route (apps/scratch/send.ts, ADR 0059) takes for the user. Over real HTTP, with a stand-in for Varnick's command that writes down
// what it was given.
import { afterAll, beforeAll, beforeEach, expect, test, setDefaultTimeout } from "bun:test";
import { chmodSync, existsSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import http from "node:http";
import { join } from "node:path";
import { sendMiddleware, sendPath } from "../apps/scratch/send";
import { ask, removeTempFolders, tempFolder } from "./kit-test-helpers";

// Each case starts real processes, which a busy Mac can hold up past the usual 5 s.
setDefaultTimeout(60_000);

const written = join(tempFolder("scratch-send-"), "written");
const command = `${written}.command`;
writeFileSync(command, `#!/bin/sh\nprintf '%s' "$*" > "${written}.args"\ncat > "${written}.stdin"\necho "\${SAY:-Sent as your words.}"\nexit \${EXIT_WITH:-0}\n`);
chmodSync(command, 0o755);

let server: http.Server;
let port = 0;
beforeAll(async () => {
  server = http.createServer((req, res) => sendMiddleware({ port, command })(req, res, () => res.end()));
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  port = (server.address() as { port: number }).port;
});
beforeEach(() => rmSync(`${written}.args`, { force: true }));
afterAll(() => {
  server.close();
  removeTempFolders();
});

/** What the page's own post says of itself; `without` leaves headers out, as an old browser or a script does. */
const own = (more: Record<string, string> = {}, ...without: string[]) => {
  const headers: Record<string, string> = { host: `127.0.0.1:${port}`, origin: `http://127.0.0.1:${port}`, "sec-fetch-site": "same-origin", ...more };
  for (const name of without) delete headers[name];
  return headers;
};
const send = (headers: Record<string, string>, text = "yes") => ask(port, "POST", sendPath, headers, JSON.stringify({ text }));
const args = () => readFileSync(`${written}.args`, "utf8");

test("the page's own post is the user's: its text as typed, never through a shell, with the connection and the Origin as they came", async () => {
  const text = "go ahead\nand $(touch pwned) `id` \"push\"";
  const reply = await send(own(), text);
  expect(JSON.parse(reply.body)).toEqual({ sent: true, text: "Sent as your words." });
  expect(readFileSync(`${written}.stdin`, "utf8")).toBe(text);
  expect(args()).toBe(`--app-message --port ${reply.clientPort} --address 127.0.0.1 --origin http://127.0.0.1:${port}`);
  // A browser too old to say where a request is from is known by its Origin.
  await send(own({}, "sec-fetch-site"));
  expect(args()).not.toContain("--guest");
});

test("a post through a share link, or one that doesn't show it is the page's own, is a guest's", async () => {
  const guests = [
    own({ "cf-connecting-ip": "203.0.113.9" }),
    own({ "cdn-loop": "cloudflare; loops=1" }),
    own({}, "sec-fetch-site", "origin"),
    ...["https://evil.example", `http://localhost:${port + 1}`, "null"].map((origin) => own({ origin }, "sec-fetch-site")),
  ];
  for (const headers of guests) {
    await send(headers);
    expect(args()).toEndWith(" --guest");
    rmSync(`${written}.args`);
  }
});

test("a post for another host or from another site is refused, and nothing is sent", async () => {
  for (const headers of [own({ host: `evil.example:${port}` }), own({ "sec-fetch-site": "cross-site" }), own({ "sec-fetch-site": "same-site" })]) {
    expect((await send(headers)).status).toBe(403);
  }
  expect((await ask(port, "GET", sendPath, own())).status).toBe(405);
  expect(existsSync(`${written}.args`)).toBe(false);
});

test("a message Varnick refused, or never answered, is not said to be sent", async () => {
  for (const code of ["1", "2"]) {
    process.env.EXIT_WITH = code;
    process.env.SAY = "Nothing was sent.";
    const reply = await send(own());
    delete process.env.EXIT_WITH;
    delete process.env.SAY;
    expect(JSON.parse(reply.body)).toEqual({ sent: false, text: "Nothing was sent." });
  }
});
