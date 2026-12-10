---
problem: only-releases-add-to-the-launcher
title: Plugin processes start with Varnick's responsibility disclaimed and under a sandbox profile, so the network, the user's files and secrets reach a plugin only through Varnick, and only as declared
summary: What makes option 01's declarations bind, and the step to take before plugins nobody reviewed are offered by an index. Varnick starts each plugin's Bun itself, with responsibility disclaimed (the private spawn attribute `panes-share-launchys-permissions` option 01 measured on 2026-10-09). macOS then checks the process as the bundled Bun, which the user never granted anything, so none of Varnick's grants reach it. It also runs under a Seatbelt profile that denies by default: it may read only its own folder, its data folder and what Bun needs to run, write only its data folder, start no program and open no network connection. Its `fetch` goes over the pipe instead. Varnick makes the request only to a declared host, adds a declared secret as a header there, and never hands the secret to the process. A shim the plugin's bundle includes replaces `fetch`, so libraries that use it keep working. The costs are that `sandbox-exec` and `sandbox_init` are deprecated and their profile language undocumented, that the spawn attribute is private, that some of Bun may need what the profile denies, and that streaming and WebSocket wait for later. It settles `panes-share-launchys-permissions` for plugin processes, not for panes. A day's spike first. Rough effort is six days with the spike.
status: proposed
---

## Solution

Option 01 starts a plugin as a child of Varnick, which macOS holds responsible for it, and which leaves it free to do anything the user can. This option changes only how the process starts, and adds one message to the protocol.

**Its own process, as far as macOS is concerned.** Varnick starts the plugin's Bun with `posix_spawn` and the attribute that disclaims responsibility. That is the call `panes-share-launchys-permissions` option 01 measured from a pane on 2026-10-09: Accessibility and Screen Recording read false, and a prompt named the process, not Varnick. A plugin's process is then checked as the bundled Bun, whose identifier (`com.zabaca.varnick.bun`) the user has never granted anything. Varnick's microphone, system audio, Accessibility and Screen Recording don't reach it.

**In a sandbox.** The process runs under a Seatbelt profile that denies by default. It may:
- read its own folder, its data folder, the bundled Bun, and the system libraries Bun needs;
- write its data folder and a temporary folder of its own;
- use the two pipes it was started with.

Everything else is denied: other files (the user's documents, the shell's startup files, the Keychain's files), starting a program, every network connection, the pasteboard, and other Mach services beyond what Bun needs to run.

**The network goes through Varnick.** A new protocol message, `fetch`, carries a request over the pipe. Varnick makes it with a session of the plugin's own, only to a host the manifest declares, and sends back the status, the headers and the body. A shim, which the author's bundle includes from the `plugins` skill, replaces the global `fetch`, so a library that calls `fetch` keeps working.

**Secrets never enter the process.** A declared secret names its host and the header it goes in (`Authorization: Bearer …` for `api.github.com`). Varnick adds the header to requests to that host, so the token never enters the plugin's memory and can't be sent anywhere else.

With this in place, the declarations on option 01's sheet become what the plugin can do. Its plain line changes to: this plugin can reach only these hosts, and read only its own files.

## Trade-offs

- **Declarations become the boundary.** A plugin that declares one host reaches one host, reads none of the user's files, and holds none of Varnick's grants. That is what lets a plugin from a stranger be installed on the strength of its sheet.
- **Deprecated machinery.** `sandbox-exec` and `sandbox_init` have been deprecated for years, and the profile language is undocumented. They still ship, and large programs still rely on them: Chrome's renderers, and Claude Code's own sandbox on macOS (inferred from their published sources and docs). A macOS release could change what a profile allows, so the spike's checks are kept as a script to run on each new macOS.
- **A private spawn attribute.** The disclaim is undocumented. If a macOS release drops it, the sandbox still holds for files and network, and Varnick's grants come back to plugins. The check script catches that.
- **Bun under a profile is unmeasured.** Its JIT, its worker threads and its start may need things the profile denies: executable memory, Mach services. The spike measures that before anything else.
- **The network through a pipe is narrower.** Requests and replies are whole, with bodies capped, and WebSocket and streaming wait for a later message. A plugin that needs a live socket can't have one yet.
- **No secret in hand.** A plugin that must sign requests itself (an HMAC, a cloud provider's signature) can't, in this option.
- **Panes are untouched.** Custom apps, terminals and Claude panes keep Varnick's grants. `panes-share-launchys-permissions` stays open for them.

## User Stories

1. As a person, I want a plugin that declares one host to be unable to reach any other.
2. As a person, I want no plugin to read my files, my shell's startup files or my clipboard.
3. As a person, I want no plugin to use the microphone, the screen or Accessibility through Varnick's grants.
4. As a person, I want a plugin's API token used only on requests to the host it was given for.
5. As an author, I want the libraries I bundle, which call `fetch`, to keep working.

## Implementation Decisions

**The spike, first, a day.** A throwaway check, run outside Varnick, starts the bundled Bun disclaimed and under the profile, with a test script, and records:
- that Bun starts, its JIT works and the pipe carries lines;
- that `fetch`, `Bun.spawn`, reading the shell's startup files and reading the pasteboard all fail;
- that Accessibility's trust check reads false, and a screen capture is refused;
- the macOS version it ran on.

If Bun can't run under a profile that denies the network and process starts, this option stops there, and the result goes into the problem.

**Starting the process**
- **Varnick spawns Bun itself,** with the disclaim attribute and every descriptor but the two pipes closed. The profile is applied by a small launcher that calls `sandbox_init` and then execs Bun, or by `sandbox-exec`, whichever the spike shows working. Nothing is added to Varnick's own entitlements.
- **The profile is generated per plugin** from its folder and data folder. It is never read from the plugin's own files.

**`fetch` over the pipe**
- **The message** carries a method, a URL, headers and a body of up to 5 MB. The reply carries the status, the headers and a body of up to 5 MB.
- **Checks.** Only `https`, only to a declared host. Redirects are followed only to declared hosts. No cookies, and no cache shared with Varnick.
- **The shim** is a short file the `plugins` skill holds. It sets the global `fetch` to send the message and await the reply. `make check-plugin` refuses a plugin, run under the profile, that tries the network without it.

**Secrets**
- **Declared with their host and header.** Varnick adds them to requests to that host and never puts them in the environment. That changes option 01, where a secret is passed in the environment: with this option on, a manifest's secret needs a host and a header.
- **The secret stays out of the log.** Varnick's log holds a request's host, status and duration, never its headers, body or URL path.

**ADRs**
- **A new ADR** records the decision: plugin processes run disclaimed and sandboxed, and reach out only through Varnick.
- **It amends ADR 0029:** the bundled Bun also starts in this way, and the text helper's start is unchanged.
- **It settles `panes-share-launchys-permissions`** for plugin processes, which that problem's text names, and leaves it open for panes.

**What it can break** (where-it-breaks)
- **Signing:** the launcher, if there is one, is signed inside out like zmx and Bun, and gets no entitlements.
- **The plugin entry** gains the profile's rules, the check script and the rule that the profile is never taken from the plugin.

**Effort:** the spike, a day; the spawn and the profile, a day and a half; `fetch` and the shim, two days; secrets as headers, half a day; the docs, a day. Six days.

## Testing Decisions

- **The spike's checks, kept as a script** that starts Bun under a generated profile with a test plugin and expects each denial. It is run by hand on each new macOS and before each release that changes Bun.
- **`make build`,** and a harness for the profile generator and the `fetch` checks: an undeclared host, a redirect to one, `http`, an oversized body, a secret only on its host.
- **By hand, after a restart:** the example plugin lists items from a declared test host; Resources shows its process; a variant that reads the shell's startup files, starts `pbpaste` or fetches another host gets an error in its log, and the panel keeps working.

## Out of Scope

- Panes, custom apps and the text helper.
- WebSocket and streaming bodies.
- A plugin's own reads of folders the user picks, which a later `folders` declaration could add to the profile.

## Further Notes

**Deno, considered.** Deno enforces permissions in its runtime (`--allow-net` by host name, no `--allow-run`, no `--allow-ffi`), which would bind the declarations without Seatbelt. It isn't chosen:
- a second runtime in the bundle, signed and kept in step, beside Bun;
- the user moved Scratch from Deno to Bun (`pane-kinds-are-built-in`);
- its checks are the runtime's own, so a Deno bug is the boundary;
- a Deno that Varnick starts still holds Varnick's grants unless it is disclaimed too.

**Open question, with a recommendation.** Whether a plugin may have a secret handed to it, as an exception the sheet names, for signing schemes: recommended no, until a plugin that needs one exists.
