---
problem: only-releases-add-to-the-launcher
title: Plugins run beside Varnick on its bundled Bun, speak a versioned protocol on their own pipes, and add `!` commands whose lists Varnick draws natively
summary: Recommended. A plugin is a folder in `~/.varnick/plugins/<name>/` holding a `varnick.json`, which declares its commands and permissions, and one bundled JavaScript or TypeScript entry. The feature sits behind a switch in Settings › Experimental, off by default, and each plugin is turned on in a new Settings › Plugins, which shows what it declares. Its commands are listed under `!` after Varnick's own, marked with the plugin's name. Running one starts the entry on Varnick's bundled Bun as a child of Varnick, on JSON lines over its standard input and output, under a protocol version of its own. A command either runs once and ends with a line, or answers with a List that Varnick draws under the search field with its own rows; what the user types after the command's name goes to the plugin as they type. An item's actions are either Varnick's own (open a page, copy, open a file, start a Claude prompt), run only on the user's key, or a callback to the plugin. Secrets a plugin declares are entered by the user and kept in the Keychain. Varnick enforces what passes through it. The process itself still runs as the user with Varnick's macOS grants, as a custom app does, until option 07. Installing from a link is option 05. Search sources, board tabs, the menu bar and Forms come later on the same protocol, and Claude sessions' tools stay Claude Code's own. Rough effort is ten days.
status: proposed
---

## Solution

A **plugin** is a folder in the user's `~/.varnick/plugins/`, one per plugin. It holds a `varnick.json` manifest and one entry file. The manifest says what the plugin adds and what it needs. The entry is the code, with its dependencies bundled in by the author.

The first contribution point is the **`!` command**. Each command a manifest declares is listed under `!` after Varnick's own, with the plugin's name beside it. A command is one of two kinds:

- **run:** ↩ starts it, and it ends with one line under the field, done or failed ("Copied 3 links").
- **list:** typing the command's word and a space (`!gh `) hands the rows under the field to the plugin. What the user types after it goes to the plugin as they type, and the plugin answers with a list that Varnick draws with its own rows.
  - ↩ runs an item's first action, ⌘↩ its second, and ⌘K lists them all.
  - An item's Detail shows a page of Markdown in place of the rows, and Esc goes back.

**The plugin draws nothing itself.** It sends a **tree** in a fixed vocabulary:
- **List,** with optional sections;
- **ListItem:** a title, a subtitle, an SF Symbol, an accessory text and its actions;
- **Detail:** Markdown;
- **Action.**

Varnick draws the tree with the panel's own rows, keys and theme, so a plugin looks and behaves like Varnick, and Varnick's keys keep working.

**The process.** Running a plugin's command starts its entry on Varnick's bundled Bun (ADR 0029), as a child of Varnick, with a pipe on its standard input and output. The two sides exchange JSON lines under a protocol version of their own. The plugin keeps running while its list shows and for five minutes after, so the next command is instant, and it ends at Quit. It never runs in zmx: it holds no screen and nothing that must survive a restart.

**Actions.** Most actions are Varnick's own, which it carries out on the user's key:
- open a page;
- copy text;
- open a file in a file pane, or show it in Finder;
- start a Claude prompt (text, folder, agent), as a typed Prompt starts one.

A plugin's own action is a callback. Varnick tells the plugin which item and action the user chose, and the plugin answers with a new list, a line, or "close". A plugin never runs an action by itself.

**Turning one on.**
- **The feature's switch,** Settings › Experimental › Plugins, is off by default.
- **Settings › Plugins** shows while that switch is on. It lists each folder in `~/.varnick/plugins/`: its name, description, commands and what it declares, with a switch per plugin, off until the user turns it on.
- **Turning a plugin on is the consent.** The sheet says what the plugin declares, and that its code runs as the user with Varnick's macOS permissions.
- **A changed declaration turns it off.** After an update or a hand edit, the plugin stays off until the user turns it on again.

**What a plugin declares** in this slice: the hosts it reaches, and the secrets it needs (an API token, say). The user enters each secret in Settings › Plugins, and Varnick keeps it in the Keychain.

Varnick enforces what passes through it:
- only the secrets a plugin declares are handed to it;
- actions run only on the user's keys.

Hosts are shown, not enforced: the process makes its own requests. Option 07 makes the declarations bind the process.

## Trade-offs

- **Native and fast.** Rows, keys and theme are Varnick's, so a plugin can't break the panel's sizing or focus, and a list feels as `!` does today. The cost is the vocabulary: anything outside it waits for a later slice (Form) or the web slot.
- **Nothing for the user to install.** The bundled Bun is always there, and its version is Varnick's.
  - Authors can't use native addons, which library validation refuses. A plugin is pure JavaScript, which also keeps option 07's profile simple.
  - A plugin may break when a release changes Bun. The protocol is what Varnick keeps stable, not Bun.
- **Enforcement stops at the pipe.** A plugin can read any file the user can, reach any host, run any program and use Varnick's grants, as a custom app can today. The consent sheet and the privacy doc say so. Option 07 is the fix, and it builds on this option without changing it.
- **The pipe is the plugin's identity.** Whatever arrives on it is that plugin's, so no token or caller check is needed, unlike a request on `peer.sock`.
- **No session tools.** Claude Code's own plugins and MCP servers already reach Varnick's panes (inferred), so a Varnick plugin adds none.
- **One more process per plugin in use,** kept for five minutes. Resources counts it under Varnick's own processes.
- **Commands only.** A plugin can't add to `?` search, the board, the menu bar or Settings yet. Meanwhile, a list under `!gh ` serves as a scoped search source.

## User Stories

1. As a person, I want to type `!gh ` and see my repository's open issues, so that I can find one without leaving the panel.
2. As that person, I want ↩ on an issue to open it, and ⌘↩ to copy its link.
3. As a person, I want each plugin command marked with its plugin's name, so that I never mistake one for Varnick's.
4. As a person, I want a plugin to do nothing until I turn it on, after I have seen what it declares.
5. As a person, I want a plugin whose declarations changed to stop until I agree again.
6. As a person, I want to give a plugin an API token once, kept in the Keychain, and given to no other plugin.
7. As a person, I want a plugin that hangs or crashes to say so in its rows, with the panel still working.
8. As a person, I want a plugin to start a Claude session only when I press a key on its item, and the session to start as one I typed would.
9. As a person, I want Resources to show what a plugin's process costs.
10. As an author, I want one documented contract, a manifest and a protocol, and a check I can run outside Varnick.
11. As an author, I want my plugin to keep working across Varnick releases while its protocol version holds, and to be told plainly when it doesn't.
12. As the user, I want the feature behind an experimental switch, with nothing listed, started or read while it is off.

## Implementation Decisions

**The plugin folder**
- **The user's folder only:** `~/.varnick/plugins/<name>/`. A project has no plugins, so a cloned repository never adds a command. Names use lowercase letters, digits and dashes.
- **The manifest** is `varnick.json`, as for a custom app; the folder it sits in says which kind it is. Its fields:
  - `name`, `description` and `entry`;
  - `protocol`, the version the plugin speaks;
  - `commands`, each with its `!` word, title, detail, SF Symbol and kind;
  - `permissions`: `network`, the hosts, shown to the user; `secrets`, names, each with a line saying what it is for.

  Unknown fields are ignored, as the app loader ignores them. A prototype, which encodes the shape:

  ```json
  { "name": "GitHub", "entry": "plugin.js", "protocol": 1,
    "commands": [{ "name": "gh", "title": "Search issues", "kind": "list", "icon": "exclamationmark.circle" }],
    "permissions": { "network": ["api.github.com"],
                     "secrets": [{ "name": "GITHUB_TOKEN", "for": "Reading your private repositories" }] } }
  ```
- **The entry is one file** that Bun runs, JavaScript or TypeScript, with its dependencies bundled in (`bun build`). Varnick installs no packages for a plugin and runs Bun with `--no-install`, so the files in the folder are all that runs, and no install script ever does.
- **Read from disk** each time `!` lists commands or Settings › Plugins shows, off the main thread, with the last read shown meanwhile, as `LauncherModel.scanProjects` does. Reading runs nothing.

**The switch's state**
- **Consent lives in UserDefaults:** one key holding, for each plugin name, a digest of the manifest's `commands` and `permissions` as the user saw them. A plugin is on while its digest matches. Consent is the user's choice, not a fact of the folder, so a folder copied in from elsewhere can't bring its own. ADR 0027's Catalog keeps its state in a marker on disk instead; that suits a copy Varnick made itself.
- **The feature switch** is a `Settings` property shown in Settings › Experimental, off by default. Off means no `!` rows, no section, no process and no folder read.

**The process**
- **The bundled Bun** comes from the resource folder (`Contents/Helpers` in the app, the build folder in a checkout), found as the text helper finds it. It runs with `--no-env-file --no-install`, in the plugin's folder.
- **A minimal environment,** never the login shell's:
  - `HOME`, `USER`, `LANG` and `TMPDIR`;
  - `VARNICK_PLUGIN_DATA`, a folder made for the plugin under Varnick's support folder (`plugin-data/<name>/`);
  - each declared secret the user has entered, by its name.

  Custom apps and the text helper get the shell's environment. A plugin from a stranger is handed none of its tokens; one that goes looking can still read the shell's files (option 07).
- **Its standard error** goes to `plugin-logs/<name>.log`, emptied at each start, as app logs are.
- **Started on demand,** one process per plugin. It is kept for five minutes after its last use, and ended at Quit, when its switch goes off, or when its folder changes. Every descriptor but the two pipes is closed in the child, so no plugin holds the account lock or the peer socket (where-it-breaks, One Varnick per account).
- **The sibling is `ClaudeConversation`** (`TaskClaude.swift`): a long-lived bundled Bun on `Subprocess.Open`, with lines matched to requests and output from an ended process dropped. The plugin host copies its shape.

**The protocol**
- **JSON lines on the pipes,** under a version of its own (`protocol` 1), not the peer protocol's or the panel request's.
- **Varnick's messages** carry an id:
  - `hello`: the version, the command and the text after its word;
  - `query`: the new text;
  - `action`: an item and an action;
  - `close`.
- **The plugin's messages** name the id they answer: `hello` (its version), `list`, `detail`, `line` (done or failed, with text) and `close`. A `list` that answers an older `query` is dropped, so a slow answer never replaces a newer one.
- **A version Varnick doesn't speak** is refused before anything else, and the command's row says which Varnick the plugin needs.
- **Deadlines.** With no `hello` within 5 seconds, or no answer to a message within 10, the rows say the plugin isn't answering, and Varnick stops the process. The next command starts it again. Varnick's main actor never waits on a plugin.
- **Caps:** 200 items in a list, titles and lines cut at a set length, and a Detail at 100 KB. What goes over a cap is cut, and the rows say so.

**Drawing the tree**
- **Varnick's own rows** (`SuggestionRow`, `KeyHint`, `WordBadge`, `Theme`), so a plugin can't change sizes, fonts or keys. Icons are SF Symbols only, since an image from a URL would be a request Varnick makes for the plugin.
- **Under the search field.** A list command's rows are a new `LauncherModel.Mode` case, read when the query is `!` followed by the word of a list command of a plugin that is on, then a space. Every branch and key handler switches over it, and `panelHeight` counts its rows (where-it-breaks, Panel size). The field keeps the keyboard, so no new first responder appears (Focus and keys).
- **Detail** shows in place of the rows, at the panel's fixed height, and scrolls. Its Markdown is drawn natively from Foundation's parser, which file panes already use (`Markdown`), with only `http` and `https` links kept. A link opens only on the user's click.
- **⌘K's list of actions** is an overlay under the field, as the strip's lists are (`StripList`), so the keyboard never leaves the field.
- **Keys.** ⌘K, ⌘↩ and the arrows are checked against `ShortcutAction`'s defaults and the user's bindings before the view takes them.

**Actions**
- **Built in:**
  - `open`: an `http` or `https` URL, opened as ↩ opens a History page (`NSWorkspace`, the panel hiding unless pinned);
  - `copy`: text;
  - `file`: a path, opened in a file pane;
  - `reveal`: a path, shown in Finder;
  - `prompt`: text, with an optional project and agent. It starts as a typed Prompt does, so Skip permissions follows Settings › Claude, as for any prompt;
  - `callback`.
- **Only on the user's key or click.** A plugin's message can change what the rows show, but never runs an action. A `callback`'s answer is a list, a line or `close`, never another action.

**Settings › Plugins**
- **A section after Apps,** shown while the experimental switch is on. Each row shows the plugin's name and description, its commands, its declared hosts and secrets, its folder, and a switch.
- **Turning a plugin on** shows its declarations and one plain line: its code runs as you, with Varnick's macOS permissions, and Varnick checks only what passes through it.
- **Secrets** are entered in the row and kept in the Keychain under Varnick's service, by plugin and name, and are never shown again. A plugin with a secret not yet entered lists its commands with a note saying so.
- **Remove** moves the folder to the Trash and drops the plugin's consent and secrets. Varnick never deletes a plugin's folder.
- **The section ends** with a button that shows the plugins folder in Finder, and a line on making a plugin: ask Claude in a session, which finds the `plugins` skill.

**Panel access**
- **Sessions can't run a plugin's command.** `show`'s commands stay `LauncherCommand`'s, the list `PanelMCP` builds.
- **`panel`** says that a plugin's list shows, naming the plugin and the command, and nothing of its rows: they may hold what the plugin read with the user's secrets.
- **`keys`** is refused while a plugin's rows show, by `PanelKeyView`'s default refusal.

**Saved state**
- **No `sessions.json` change.** One UserDefaults key for consent and one setting for the switch, plus a Keychain item per secret.

**ADRs**
- **A new ADR** once accepted records the decision: plugins are processes beside Varnick on its bundled Bun, on a pipe protocol of their own, and Varnick draws them natively.
- **It amends ADR 0029:** the bundled Bun now runs third-party code, and still nothing in the bundle is written at run time.
- **ADR 0005 stays as written.** Custom apps are unchanged, and a plugin is a different thing.

**What it can break** (where-it-breaks)
- **Panel size, Focus and keys:** the new mode, its rows and the overlay, as above.
- **Signing:** no new entitlement, never `disable-library-validation`, and nothing written in the bundle at run time.
- **One Varnick per account:** descriptors closed in the child, as above.
- **Panel access:** as above.
- **Checking by hand:** a check passes every folder in and never touches the real `~/.varnick/plugins`, UserDefaults or Keychain.

**Docs**
- **A `plugins` skill** holds the contract for authors: the manifest, the protocol, the vocabulary, the actions and the check. It is linked into `~/.claude/skills/` as `custom-apps` and `tasks` are (`InstalledApp.linkSkill`).
- **CONTEXT.md** gains **Plugin**. Custom app's _Avoid_ list drops "Plugin", which now names a different thing.
- **The guide** gains a Plugins section.
- **Privacy and security** gains Plugins, under What can act as you: what a plugin can do, what Varnick checks, and where secrets are kept.
- **where-it-breaks** gains a Plugins entry.

## Testing Decisions

- **`make build`** finishes clean.
- **A harness** compiles the manifest reader, the consent digest and the protocol's codec alone with `swiftc`, against temporary folders. It covers a valid manifest, a missing entry, an unknown protocol, a changed declaration turning a plugin off, a stale `list` being dropped, and the caps.
- **`make check-plugin PLUGIN=<folder>`** checks a manifest, then runs the plugin on the bundled Bun outside Varnick: it sends `hello` and one `query` and checks the shape of each answer, offline. Authors use the same check.
- **An example plugin** in the skill's folder lists made-up items with every kind of action. It serves the hand test and is the authors' example.
- **By hand, after a restart, by the user:**
  - the switch off: no section and no rows;
  - the switch on: the example is listed in Settings › Plugins, off, and turning it on shows its declarations;
  - `!` lists its command with its badge, and `!example foo` lists items as the text is typed;
  - ↩, ⌘↩ and ⌘K work, and Esc leaves Detail;
  - a `prompt` action starts a session as a typed prompt would;
  - a plugin that never answers says so, and the panel keeps working;
  - an edited declaration turns the plugin off;
  - after Quit, no plugin process is left.

  About an hour.
- **Effort:**
  - the folder, consent and the Settings section, two days;
  - the process host and the protocol, two days;
  - the mode, the rows, Detail and the overlay, three days;
  - the actions, a day;
  - the check, the skill and the example, a day;
  - the docs, a day.

  Ten days in all.

## Out of Scope

- **Installing from a link** (option 05), **an index to browse** (option 06) and **a sandbox** (option 07).
- **Other contribution points:** `?` search sources, board tabs, menu bar items, Settings panes, shortcuts, Forms, the web slot and Task capabilities (Further Notes).
- **Tools for Claude sessions,** which Claude Code's own plugins already provide.
- **A project's plugins,** and plugins on paired Macs, the Phone page or a headless host.
- **A TypeScript library for authors** beyond the protocol's types in the skill.
- **Plugins in the Catalog.**

## Further Notes

**Why `!` commands first.** It is the smallest protocol that gives a plugin something useful: one row kind, typed text in, a list out. Opening `?` search would touch much more, each part a new privacy statement:
- the fused ranking and the embeddings;
- the Relevance filter, whose TypeSafe call sees the rows;
- spoken requests;
- the voice session's `search` tool, which sends what it finds to Anthropic.

A list under `!gh ` gives a scoped search source without any of them.

**The order after.** Each later point adds a message or two to the same protocol:
1. **Form,** with the Outline's rules for a caret in the panel; then a plugin's preferences in Settings › Plugins.
2. **`?` search sources:** a plugin's rows as a group of their own below Varnick's. They are never embedded, filtered or given to a spoken request without a decision of their own.
3. **Menu bar items** in the status menu, under the plugin's name, each running a command.
4. **A board tab** beside Runs, drawing a plugin's List.
5. **The web slot:** a Detail that is a page the plugin serves, for visuals outside the vocabulary, under custom apps' rules for ports and the proxy.

**Why a pipe, not Varnick's socket.** The user's sketch had a local socket. A pipe that Varnick opens when it starts the plugin needs no address, no token and no check of who connected: anything that arrives on it is that plugin's. `peer.sock` admits any process of the user's, and its requests name their caller by a label. The text helper and the MCP server already speak JSON lines on standard input and output.

**Why Varnick's Bun, not the user's.** There is nothing to install, there is one version to write the protocol against, and there are no native addons, which keeps option 07's profile simple. Custom apps keep the user's Bun.

**Verified and inferred.** The closed lists, the bundled Bun's flags and process shape, how ↩ opens a page, and that `PanelMCP` lists only `LauncherCommand` were read in the code at f5b7bd2. Inferred: that library validation refuses a native addon in the bundled Bun (where-it-breaks calls it untested), and that Claude Code's own plugins load in a pane.

**Open questions, each with a recommendation**
1. **The word.** CONTEXT.md lists "Plugin" among the words to avoid for a Custom app, and Claude Code has plugins of its own, installed into the same sessions. Recommended: **Plugin**, the user's own word. CONTEXT.md would say that a Claude Code plugin is Claude Code's, with _Avoid_: extension, add-on, module.
2. **A hand-copied folder.** Recommended: off until turned on, as above. A custom app appears at once, but a `!` row runs code on ↩ wherever the user is.
3. **Rows under the field, or a full-panel view.** Recommended: under the field, which keeps the keyboard where it is. Only Detail takes the panel.
4. **How long a plugin stays warm.** Recommended: five minutes after its last use.
