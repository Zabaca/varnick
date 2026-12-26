import { describe, expect, test } from "bun:test";
import type { Device, WhoisNode } from "./checks";
import {
  checkProxyFetch, checkProxyHost, decideProxyCaller, downstreamHeaders, planPorts, proxiedOrigin, upstreamHeaders, withPageAsAncestor,
} from "./proxy";

const ID = "5f0f3a4e-2b6e-4c0a-9d58-0a2f6f8d1c11";
const ORIGIN = "https://mac-mini.example.ts.net:5173";

describe("which ports open", () => {
  test("a port tailscale serve publishes never does, and 8444 is the page's", () => {
    const plan = planPorts([8443, 8444, 18444], {
      reserved: new Set([8444, 18444]), serve: new Set([8443]), localUp: new Set([8443, 8444, 18444]), tailnetUp: new Set(), held: new Set(), certificate: null,
    });
    expect(plan.open).toEqual([]);
  });
});

describe("who gets in", () => {
  const ME = "10000000000000001";
  const node = (change: Partial<WhoisNode> = {}): WhoisNode => ({ stableID: "nPHONE", label: "phone-1", dnsName: "phone-1.example.ts.net", tagged: false, sharee: false, userID: ME, ...change });
  const devices: Device[] = [{ id: ID, node: "nPHONE", name: "Phone" }];
  const peers = new Set(["other-mac.example.ts.net"]);

  test("a node that is neither is refused", () => {
    expect(decideProxyCaller(node({ stableID: "nOTHER", dnsName: "stranger.example.ts.net" }), ME, devices, peers)).toEqual({ admitted: false, reason: "not-listed" });
  });

  test("a whois that failed is refused", () => {
    expect(decideProxyCaller(null, ME, devices, peers)).toEqual({ admitted: false, reason: "unknown" });
  });

  test("a peer's name on a tagged, shared-in or another user's node is refused", () => {
    const named = { stableID: "nMAC", dnsName: "other-mac.example.ts.net" };
    expect(decideProxyCaller(node({ ...named, tagged: true }), ME, devices, peers)).toEqual({ admitted: false, reason: "not-own" });
    expect(decideProxyCaller(node({ ...named, sharee: true }), ME, devices, peers)).toEqual({ admitted: false, reason: "not-own" });
    expect(decideProxyCaller(node({ ...named, userID: "20000000000000002" }), ME, devices, peers)).toEqual({ admitted: false, reason: "not-own" });
  });

  test("a node with no name is not a peer", () => {
    expect(decideProxyCaller(node({ stableID: "nMAC", dnsName: null }), ME, devices, peers)).toEqual({ admitted: false, reason: "not-listed" });
  });
});

describe("what a browser may ask", () => {
  const headers = (fields: Record<string, string>) => new Headers(fields);
  const allowed = (method: string, fields: Record<string, string>) => checkProxyFetch(method, headers(fields), ORIGIN);

  test("another port's fetch is refused, though it is only same-site", () => {
    expect(allowed("GET", { "sec-fetch-site": "same-site", "sec-fetch-mode": "cors", "sec-fetch-dest": "empty" })).toBe(false);
    expect(allowed("GET", { "sec-fetch-site": "same-site", "sec-fetch-mode": "no-cors", "sec-fetch-dest": "image" })).toBe(false);
  });

  test("another site's request is refused, a subresource or a frame", () => {
    expect(allowed("GET", { "sec-fetch-site": "cross-site", "sec-fetch-mode": "no-cors", "sec-fetch-dest": "empty" })).toBe(false);
    expect(allowed("GET", { "sec-fetch-site": "cross-site", "sec-fetch-mode": "navigate", "sec-fetch-dest": "iframe" })).toBe(false);
  });

  test("a form posted from another page is not a navigation that goes through", () => {
    expect(allowed("POST", { "sec-fetch-site": "cross-site", "sec-fetch-mode": "navigate", "sec-fetch-dest": "document" })).toBe(false);
    expect(allowed("POST", { "sec-fetch-site": "same-site", "sec-fetch-mode": "navigate", "sec-fetch-dest": "iframe" })).toBe(false);
  });

  test("a page loaded into an object or embed, or by a worker, is refused unless it is the page's own", () => {
    expect(allowed("GET", { "sec-fetch-site": "same-site", "sec-fetch-mode": "navigate", "sec-fetch-dest": "object" })).toBe(false);
    expect(allowed("GET", { "sec-fetch-site": "same-site", "sec-fetch-mode": "same-origin", "sec-fetch-dest": "worker" })).toBe(false);
  });

  test("without the header, an Origin must be the proxied address, and no Origin goes through", () => {
    expect(allowed("GET", {})).toBe(true);
    expect(allowed("GET", { origin: ORIGIN })).toBe(true);
    expect(allowed("GET", { origin: "https://evil.example" })).toBe(false);
    expect(allowed("GET", { origin: "https://mac-mini.example.ts.net:5174" })).toBe(false);
  });
});

describe("what is rewritten", () => {
  test("a page's post from the phone or a paired Mac reaches the app with the Origin http://localhost:<port>, which is what Varnick takes an app's own page by", () => {
    const proxied = proxiedOrigin("mac-mini.example.ts.net", 5173);
    const post: [string, string][] = [["Origin", proxied], ["Sec-Fetch-Site", "same-origin"], ["Sec-Fetch-Mode", "cors"], ["Sec-Fetch-Dest", "empty"]];
    expect(checkProxyFetch("POST", new Headers(post), proxied)).toBe(true);
    expect(upstreamHeaders(post, 5173, proxied).get("origin")).toBe("http://localhost:5173");
    // Another site's post is refused here, and no other Origin is ever rewritten into the app's own: not another port of this host, nor `null`.
    expect(checkProxyFetch("POST", new Headers([["Origin", "https://example.com"], ["Sec-Fetch-Site", "cross-site"]]), proxied)).toBe(false);
    for (const origin of ["https://example.com", proxiedOrigin("mac-mini.example.ts.net", 5174), "null"]) {
      expect(upstreamHeaders([["Origin", origin]], 5173, proxied).get("origin")).toBe(origin);
    }
  });
});

describe("who may frame a proxied page", () => {
  const PAGE = "https://mac-mini.example.ts.net:8444";

  test("a policy that frames nowhere, names other framers only, already names the page or says nothing of frames is the app's own", () => {
    for (const policy of ["frame-ancestors 'none'", "frame-ancestors https://other.example", `frame-ancestors 'self' ${PAGE}`, "default-src 'self'", ""]) {
      expect(withPageAsAncestor(policy, PAGE)).toBe(policy);
    }
  });

  test("two policies are both kept, and only the one that frames its own origin gains the page", () => {
    const out = downstreamHeaders([["Content-Security-Policy", "frame-ancestors 'self'"], ["Content-Security-Policy", "script-src 'none'"], ["Content-Security-Policy", "frame-ancestors 'none'"]], 5173, ORIGIN, PAGE);
    expect(out.get("content-security-policy")).toBe(`frame-ancestors 'self' ${PAGE}, script-src 'none', frame-ancestors 'none'`);
  });

  test("an X-Frame-Options with no such policy beside it, or with one that isn't widened, stays", () => {
    expect(downstreamHeaders([["X-Frame-Options", "DENY"]], 5173, ORIGIN, PAGE).get("x-frame-options")).toBe("DENY");
    const none = downstreamHeaders([["Content-Security-Policy", "frame-ancestors 'none'"], ["X-Frame-Options", "DENY"]], 5173, ORIGIN, PAGE);
    expect(none.get("content-security-policy")).toBe("frame-ancestors 'none'");
    expect(none.get("x-frame-options")).toBe("DENY");
  });
});

describe("the Host", () => {
  test("must be the proxied name and port", () => {
    expect(checkProxyHost("mac-mini.example.ts.net:5173", "mac-mini.example.ts.net", 5173)).toBe(true);
    expect(checkProxyHost("MAC-MINI.example.ts.net:5173", "mac-mini.example.ts.net", 5173)).toBe(true);
    expect(checkProxyHost("mac-mini.example.ts.net:5174", "mac-mini.example.ts.net", 5173)).toBe(false);
    expect(checkProxyHost("100.64.0.7:5173", "mac-mini.example.ts.net", 5173)).toBe(false);
    expect(checkProxyHost("mac-mini.example.ts.net", "mac-mini.example.ts.net", 5173)).toBe(false);
    expect(checkProxyHost(null, "mac-mini.example.ts.net", 5173)).toBe(false);
  });
});
