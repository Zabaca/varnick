// What the tests in scripts/ share: temporary folders, files written into a folder, made-up layers of the kit, and one HTTP request written by hand.
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import net from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { Layer } from "../apps/scratch/kit.ts";

const made: string[] = [];

/** A new temporary folder, by its real path. `removeTempFolders` takes them all away. */
export function tempFolder(prefix = "kit-test-"): string {
  const dir = realpathSync.native(mkdtempSync(join(tmpdir(), prefix)));
  made.push(dir);
  return dir;
}

export function removeTempFolders() {
  for (const dir of made.splice(0)) rmSync(dir, { recursive: true, force: true });
}

/** Writes `files` (name to text) into `dir`, making it if it isn't there. */
export function put(dir: string, files: Record<string, string>) {
  mkdirSync(dir, { recursive: true });
  for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, name), text);
}

/** The user's layer and the project's, in a folder of their own: neither exists until something is `put` there. */
export function layersIn(root: string): { user: Layer; project: Layer } {
  return {
    user: { name: "user", dir: join(root, "home/.varnick/kit"), root: join(root, "home") },
    project: { name: "project", dir: join(root, "project/.varnick/kit"), root: join(root, "project") },
  };
}

export type Reply = { status: number; head: string; body: string; clientPort: number };

/** One request to 127.0.0.1 written on a socket, so a test sends exactly the headers it gives, Host included, and knows the client port the server sees. */
export function ask(port: number, method: string, path: string, headers: Record<string, string>, body = ""): Promise<Reply> {
  return new Promise((resolve, reject) => {
    const socket = net.connect({ host: "127.0.0.1", port });
    let clientPort = 0;
    let raw = Buffer.alloc(0);
    const finish = () => {
      const split = raw.indexOf("\r\n\r\n");
      const head = raw.subarray(0, split).toString("utf8");
      socket.destroy();
      resolve({ status: Number(head.split(" ")[1]), head: head.toLowerCase(), body: raw.subarray(split + 4).toString("utf8"), clientPort });
    };
    socket.on("connect", () => {
      clientPort = socket.localPort ?? 0;
      const lines = Object.entries({ ...headers, "content-length": String(Buffer.byteLength(body)) }).map(([name, value]) => `${name}: ${value}`);
      socket.write(`${method} ${path} HTTP/1.1\r\n${lines.join("\r\n")}\r\n\r\n${body}`);
    });
    socket.on("data", (chunk) => {
      raw = Buffer.concat([raw, chunk]);
      const split = raw.indexOf("\r\n\r\n");
      const promised = split < 0 ? null : /content-length: (\d+)/i.exec(raw.subarray(0, split).toString("utf8"));
      if (promised && raw.length - split - 4 >= Number(promised[1])) finish();
    });
    socket.on("error", reject);
    socket.on("close", finish);
  });
}
