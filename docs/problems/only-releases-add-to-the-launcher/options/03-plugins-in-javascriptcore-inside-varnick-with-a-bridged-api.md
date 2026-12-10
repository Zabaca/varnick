---
problem: only-releases-add-to-the-launcher
title: Plugins run in JavaScriptCore inside Varnick's own process, and can do only what a bridged API gives them
summary: Not recommended. Plugins have option 01's manifest, commands and native vocabulary, but no process of their own: Varnick loads each plugin's script into a JavaScriptCore context on a thread of its own, and hands it one object, `varnick`, to answer with lists and to ask for what it needs. The script has no file system, no processes, no sockets and no FFI. It can fetch only from the hosts it declared, through Varnick, and store only in its own data. This is the one design here whose declared permissions bind with no operating-system sandbox. The price is third-party code inside the process that holds Accessibility, Screen Recording and the microphone, so a flaw in JavaScriptCore or in the bridge is a flaw in Varnick. Apple itself runs untrusted script only in sandboxed processes. Two more costs: no npm library that expects Node or Bun works without a shim, and every new need (timers, storage, streaming, crypto) is Swift code in Varnick. Whether JavaScriptCore runs at a useful speed under Varnick's hardened runtime without `allow-jit` is unverified. Rough effort is eight days, plus a day's spike.
status: proposed
---

## Solution

A plugin is a folder with option 01's manifest and one script. Its commands are listed, run and drawn as in option 01: the same vocabulary, under the search field, with Varnick's own actions on the user's keys.

The difference is where the script runs. Varnick creates a **JavaScriptCore context** for each plugin that is on, on a thread of its own, and evaluates the script there. The context holds one global, **`varnick`**, and nothing of Node or Bun:
- `varnick.onQuery`, `varnick.onAction` and `varnick.list` handle the command's life;
- `varnick.fetch(url, options)` reaches a declared host. Varnick makes the request with `URLSession` and refuses any other host;
- `varnick.secret(name)` returns a declared secret;
- `varnick.storage` is a small key-value store in the plugin's data folder;
- `varnick.setTimeout` and `varnick.log`.

There is nothing else. Without a file system, `require`, processes, sockets or FFI, a plugin can do exactly what the bridge lets it, and **the manifest's permissions are enforced** by the bridge, not merely shown.

## Trade-offs

- **Declared permissions bind.** No other option here gets that without an operating-system sandbox. A plugin that declares one host reaches one host.
- **Untrusted code in the most privileged process.** Varnick holds Accessibility, Screen Recording, the microphone and system audio, the Keychain items and the peer link.
  - A memory-safety flaw in JavaScriptCore, or a mistake in the bridge (an object handed over that reaches more than meant), is a flaw in Varnick itself.
  - Safari runs the same engine on untrusted pages only inside sandboxed WebContent processes, never in the app that holds the user's grants (inferred from Apple's published architecture).
- **A plugin's hang or leak is Varnick's.** A busy loop holds a thread, and memory grows in Varnick's own footprint. Stopping a runaway script needs JavaScriptCore's execution time limit, which is in its private header (inferred), or abandoning the thread.
- **No ecosystem.** npm libraries that expect `fetch`, `Buffer`, `process` or `require` fail unless shimmed. Authors write against `varnick` alone, and bundle what's left.
- **Every capability is Swift.** Each thing a plugin may need, such as streaming bodies, WebSocket, crypto or dates across time zones, is bridge code that Varnick writes and maintains. Options 01 and 07 give the runtime's own and gate it.
- **The JIT.** JavaScriptCore inside a hardened-runtime app without `com.apple.security.cs.allow-jit` may run interpreted, or fail where it needs executable memory (unverified). Adding the entitlement to Varnick itself weakens the runtime for the whole app. The rule is to add an entitlement only for a failure seen.
- **No new binary and no process.** No child to start, keep warm, time out or kill, and no pipe protocol to version, only the bridge's API.

## User Stories

As option 01's, plus:

1. As a person, I want a plugin that says it reaches one host to be unable to reach any other.
2. As a person, I want a plugin to be unable to read my files.

## Implementation Decisions

- **One context per plugin,** in its own virtual machine (`JSVirtualMachine`) on its own thread, so contexts share nothing. Varnick hops to the main actor only to show a result.
- **The bridge** is a small set of functions on `varnick`, each checking the manifest before it acts. No Objective-C object of Varnick's is ever exported into a context, only plain values, so a script can't walk from a bridged object to the rest of the app.
- **Fetch** goes through a `URLSession` of the plugin's own, with no cookies and no cache shared with Varnick. It refuses hosts the manifest doesn't name, and redirects to them.
- **Limits.** A call with no answer in 10 seconds marks the plugin as not answering, and its context is abandoned and made again. Memory is watched through Resources; a plugin over a cap is stopped.
- **The JIT spike comes first:** a throwaway signed app with the hardened runtime and no `allow-jit` evaluates a benchmark script in a `JSContext`. It measures whether that works and how fast, against the same script on the bundled Bun.
- **ADRs.** A new ADR, which is the first to put third-party code in Varnick's process. If the spike fails, it also amends `Varnick.entitlements` with `allow-jit` and its reason. It leaves ADR 0029 alone: plugins don't use the bundled Bun.
- **Effort:** the spike, a day; the context host and the bridge, four days; option 01's rows, actions and Settings, which this shares, three days; the docs, a day. Eight days and the spike.

## Testing Decisions

- `make build`. A harness that compiles the bridge alone and runs scripts against it: a fetch to an undeclared host refused; no `require`; a busy loop stopped; a secret only when declared.
- By hand, as option 01.

## Out of Scope

- npm compatibility shims.
- Anything option 01 leaves out.

## Further Notes

A variant moves the contexts into a sandboxed helper process of Varnick's own, an XPC service, keeping the bridge. That keeps the enforced permissions and moves the code out of Varnick's process, but then it is option 01 with option 07's sandbox on a runtime that has no ecosystem. Options 01 and 07 reach the same boundary on Bun, so this option is on record for its one strength, permissions that bind, and not recommended.
