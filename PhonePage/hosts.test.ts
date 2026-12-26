import { expect, test } from "bun:test";
import { hostNodes } from "./hosts";

const own = "mac-mini.example.ts.net";
const nodes = new Set([own, "linux-box.example.ts.net", "phone-1.example.ts.net"]);
const reply = (...hosts: Array<[string, string]>) => ({ hosts: hosts.map(([name, address]) => ({ name, address })) });

// These names are the paired Macs the port proxy lets in (server.ts `peers`).
test("a listed host counts as a paired Mac only when it is a node of the tailnet", () => {
  expect(hostNodes(reply(["linux box", "alex@linux-box"], ["Self", "alex@mac-mini"], ["Check", "alex@check"], ["Elsewhere", "box.example.com"], ["An IP", "100.64.0.9"]), own, nodes))
    .toEqual([{ name: "linux box", dns: "linux-box.example.ts.net" }]);
});
