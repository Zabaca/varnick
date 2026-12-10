---
title: Only Varnick's own releases add to the launcher, so nobody else can publish a command, a search source or a view that people install from inside Varnick
description: Outside a pane, everything the launcher offers is fixed in Varnick's Swift code. That covers the `!` commands, what `?` searches, the panel's views and the board's tabs, the split picker's built-ins, the menu bar menu, Settings' sections and the shortcuts, and only a Varnick release adds to them. A pane can hold anyone's code as a custom app (ADR 0005), and the Catalog (ADR 0027) ships reviewed apps, but a catalog app also arrives only with a release. Nobody else can publish an addition to the launcher that a person installs from inside Varnick without a new build.
impact: Every launcher feature waits on the maintainers and a release. People who would write a command for their own tools (an issue list, a team's runbooks, a clipboard history) have no way in. The one door, the custom app, opens only in a pane, after a split. Varnick has no ecosystem beyond what its own repository holds.
severity: mid
evidence: The user's request of 2026-10-19, relayed by the coordinator, with the direction talked through in that conversation. Code and docs read on main at f5b7bd2 on 2026-10-19. Nothing was built, installed or run. Facts about Raycast, Claude Code, macOS's sandbox and code signing marked inferred come from their published documentation as known to the planner, not re-read for this problem and not tried.
status: open
---

## What the user wants (2026-10-19)

- **Other people publish plugins,** and people install them from inside Varnick. Installing needs no new Varnick build, and the person installing publishes nothing.
- **Beyond the pane:** launcher commands, search sources, board sections, the menu bar, tools for Claude sessions.
- **The direction talked through, not decided** (the Raycast model):
  - a plugin is a folder outside Varnick's process, with a manifest and a JavaScript or TypeScript entry run by Varnick's bundled Bun (ADR 0029), reusing what custom apps already do;
  - the manifest declares contribution points;
  - it talks to Varnick through a versioned JSON protocol, as the peer protocol is versioned;
  - it describes its UI as a tree from a fixed vocabulary (List, ListItem, Detail, Form, Action) that Varnick draws natively, with a web-view slot as the escape hatch.
- **Distribution:** install from a link (a git repository or a tarball, pinned to a commit), a registry index repository that authors open pull requests against, or both, with plugins installed from their authors' repositories.
- **Trust is the hard part,** and the user says so. ADR 0027 let only reviewed code in, and rejected fetching the catalog at run time. Third-party plugins need a trust model of their own: declared permissions, consent at install, enforcement where Varnick can enforce.
- **First step:** one contribution point, to keep the protocol small.

## Why this is its own problem

- **`pane-kinds-are-built-in`** (closed) opened panes to the user's own code, as custom apps. The launcher outside panes stayed closed.
- **`custom-apps-must-be-written-first`** (closed) decided where pane apps come from: the Catalog, reviewed and shipped in each release. Its option 02, fetching the catalog at run time, was rejected by ADR 0027 for the catalog. A plugin, by this problem's terms, can't wait for a release.
- **`panes-share-launchys-permissions`** (open) applies to any process Varnick starts, a plugin's included. Its answer bounds what any trust model here can promise.
- **`sessions-cant-read-or-drive-varnick`** gave Claude sessions tools on Varnick's own model (ADR 0031). A plugin would be a second kind of outside code acting on the panel, with different rules.

## Today

Verified at f5b7bd2 unless marked.

### What is fixed in the code

Each of these is a closed list in Swift, so adding to it means a release:

- **`!` commands:** `LauncherCommand`, seven cases (`listen`, `transcript`, `kanban`, `outline`, `problems`, `resources`, `task`), with their names, symbols, titles and actions in one enum and `LauncherModel.run`. None takes text after its name. Panel access's `show` runs them by name, and its list is built from the same enum (`PanelMCP`).
- **`?` search:** one SQLite store of History pages, Bookmarks and Claude sessions. It ranks by keyword, then by meaning, then through the Relevance filter (TypeSafe or this Mac). The same search answers spoken requests and the voice session's `search` tool. Results are grouped under a row for their tab.
- **The prompt's suggestions:** `^` peers, `#` projects and `@` agents.
- **The panel's views:** the search, a tab, the session board, the Outline and Resources, with Settings over them. The board's tabs are `SessionBoard.Tab`: Sessions, Problems, Runs.
- **The split picker:** Claude, Terminal and Browser, and Website while Tasks are on (`PaneKind`), then custom apps.
- **The menu bar:** one status item. Its menu is built once in `AppDelegate` (Show, Pin, Listening, Voice mode, Transcript, Restart, Quit), with standing notices above it.
- **Settings:** `SettingsSection`, twelve sections.
- **Shortcuts:** `ShortcutAction`, every one rebindable.
- **A Task's capabilities:** `TaskCapability` (Claude, Website, Judge, Notify, Task).
- **Varnick's tools for sessions:** the sets of the `varnick` MCP server, listed from static constants.

### What already comes from disk, with no release

- **Custom apps,** from a project's `.varnick/custom-apps/` and the user's `~/.varnick/custom-apps/`, read each time the picker opens. They get no Varnick API and no sandbox. ADR 0005 says their security "waits for a marketplace that lets people share and install apps".
- **Tasks,** JSON files in `.varnick/tasks`, listed by `!task` and to sessions (ADR 0041).
- **Agents,** listed by `@` (ADR 0002).
- **Claude sessions' own tools.** Varnick adds its server with `--mcp-config` and doesn't pass `--strict-mcp-config` (verified in `ClaudeCommand.arguments`). So a session in a pane also loads the user's own MCP servers and Claude Code plugins (inferred from Claude Code's documented behaviour; not checked in a pane). Tools for Claude sessions can therefore already be extended, through Claude Code's own plugins and marketplaces, outside Varnick.

### How outside code gets in today

- **A custom app** is a folder the user writes or copies. A cloned repository's project apps appear in the picker, and picking one runs its code (`docs/privacy-and-security.md`).
- **A catalog app** is reviewed in this repository, ships inside the release, and is copied into the user's apps by a switch (ADR 0027). Nothing installs from a link.
- **ADR 0027 rejected fetching at run time** for three reasons:
  - Varnick would make a request of its own each time the section showed;
  - the section would be empty offline;
  - code merged to main would run before a release carried it.

  Its option 02 adds that checking what was fetched needs a signed index or digests pinned somewhere trusted.
- **Packages.** A custom app's install with the user's Bun at its first pick; a catalog app's are frozen to its committed lockfile.

### What a plugin process would run as

- **The bundled Bun** is in `Contents/Helpers`. It is signed by Varnick's team with its own identifier, the hardened runtime and `allow-jit` alone (ADR 0029).
  - It runs the text helper with `--no-env-file --no-install`, with JSON lines on its input and output: once per request (`TextHelper.run`), or kept open across messages (`ClaudeConversation`, for a Task's Claude).
  - ADR 0029 passed over a compiled helper partly because "it can't later run anything else".
- **No native addons on it.** Native `.node` addons, or `bun:ffi` with libraries that aren't Apple's, would need `disable-library-validation` (where-it-breaks, Signing; untested). Apple's own libraries pass library validation, so `bun:ffi` can reach them (inferred).
- **Custom apps run on the user's own Bun,** found by the login shell, inside zmx, with the shell's environment, tokens included.
- **Every process Varnick starts gets Varnick's macOS grants.** macOS holds Varnick responsible for it: the microphone and system audio, and Accessibility and Screen Recording once Point at the screen is granted (`panes-share-launchys-permissions`, measured 2026-10-09). A plugin process Varnick starts would be one of them.
- **Varnick's socket admits any process of the user's.** `peer.sock` is user-only, and requests on it are told apart by their keys. A panel or screen request names its caller by a pane id, which is "a label, not a credential" (where-it-breaks, Panel access). So a plugin speaking on that socket couldn't be told from any other process of the user's (inferred from that).

### Why compiled plugins are out

Loading a third party's `.bundle` or `.dylib` into Varnick was talked through on 2026-10-19 and ruled out:

- **Library validation** refuses code signed by another team. `Varnick.entitlements` holds only the microphone's entitlement (verified).
- **`disable-library-validation`** would let any library into a process that holds Accessibility, Screen Recording and the microphone.
- **No stable interface.** Varnick's internal Swift types have no stable interface between builds.

It is recorded here so that no option proposes it.

## Unverified

- Whether the bundled Bun runs, with its JIT, under a sandbox profile (`sandbox-exec` or `sandbox_init`), and whether such a profile can limit the network by host name or only by address and port (inferred: address and port only).
- Whether responsibility disclaimed at spawn, measured for a process started from a pane, holds for a Bun Varnick starts itself.
- Whether JavaScriptCore inside Varnick's own process runs, and at what speed, without `allow-jit` on Varnick's signature.
- Whether a Claude session in a Varnick pane lists the user's own MCP servers and Claude Code plugins. A hand check: `/mcp` in a pane.
- Whether GitHub's archive of a commit is byte-stable over time, so that a digest of it stays a valid pin.

## Later

- Plugins on a paired Mac's tab, on the Phone page and on a headless host.
- Paid plugins, accounts, and authors' identities beyond their repositories.
- A plugin as a Task capability.
