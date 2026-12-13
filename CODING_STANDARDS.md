# Coding standards

How Varnick code is written. `varnick-builder` follows these; `varnick-reviewer` checks diffs against them (the Standards axis of `/code-review`). What a change can break even when it follows them is in `docs/agents/where-it-breaks.md`.

## Wiring

- **New shortcut:** add a `ShortcutAction` case with `title`, `group` and `defaultCombo` in `Settings.swift`, handle it in `AppDelegate.perform(_:)`, and show hints with `ShortcutHint(action:)` — never a hard-coded key label, since every shortcut is rebindable.
- **Global shortcut** (works while Varnick is in the background): set `isGlobal` on its `ShortcutAction` and register a `HotKey` with its own id in `registerHotKey`; `perform(_:)` never sees it.
- **New saved field:** on `SessionRecord`, `SavedTab` or `State`, make it Optional (or give it a decoding default). One field that fails to decode drops its whole tab or record (each list in `sessions.json` is read entry by entry). A field on `State` is also read in `State.init(from:)`, which lists them by hand. State is saved on every change (`saveSessions()`), not at quit: the app is stopped by signal.
- **New setting:** a `@Published` property on `Settings` that writes UserDefaults in `didSet`, read with a default in `init`, plus a `SettingRow` in `SettingsView`. An experimental feature gets a switch of its own in Settings › Experimental.
- **New launcher row or list:** add its height to `LauncherModel.searchPanelHeight` in the same branch the view shows it, using a named `static let …Height` constant.
- **New claude flag:** add it in `ClaudeCommand.arguments` (`Packages/VarnickPeer`; `ClaudeSession` and the headless relay both call it) as separate array elements, before the `--` and the prompt. Anything a session was started with must be stored on its record and passed again on resume (an automation run's `dontAsk` and `allowedTools` are), except `mcpConfig` (which sets a pane gets is `ClaudeSession.launchClaude`'s, ADR 0031's amendment of 2026-10-17; `record.voice` also adds the voice session's two hook entries (`voice:`)) and the channel's `channelPlugin:` (Messages between sessions, with `send` in `mcpConfig`), and `permissionHooks:` with the delete prompt's `skipDeletePromptEntry` environment entry (Settings › Skip the delete prompt too), which are read at each start.
- **Slow work** (disk walks, network): off the main thread, with the last result shown meanwhile (see `LauncherModel.scanProjects`).
- **Async work:** model and sessions are main-actor; hop back with `Task { @MainActor in … }` or `await MainActor.run`. Check `Task.isCancelled` after each `await` before writing state. Closures a session or tab holds capture it weakly (see `makeSession`).
- **Focus:** moving focus back to search goes through `focusToken += 1`; key handlers return `.ignored` for keys they don't act on.
- **UI:** use `Theme` tokens and the existing row patterns (`SessionRow`, `SuggestionRow`, `KeyHint`, `WordBadge`); match font sizes (13 medium titles, 11.5 secondary).

## Style

- Match the surrounding code. Doc comments (`///`) say why or what a user sees, in one or two lines; no comments that restate the code.
- Names follow what's there (`record`, `session`, `tab`).
- Keep changes as small as the feature allows; no drive-by refactors, no new abstractions for a single use, no new dependencies (SwiftTerm, plus mlx-swift, mlx-swift-lm and swift-transformers for embeddings, reranking and text generation; see ADRs 0003, 0006 and 0012; zmx, a prebuilt binary `make build` fetches, see ADR 0004; Bun, fetched the same way, with `@zabaca/agent` and the Agent SDK bundled into the text helper, see ADR 0029; Sparkle, fetched by `make app-bundle` and loaded only by the installed app, see ADR 0052).
- A Settings row's text is at most three sentences (the user's rule, 2026-10-19). It says what the switch does, what leaves the Mac and what can act without asking, and points to its section of `docs/privacy-and-security.md` (or SECURITY.md) for the rest. Where `docs/agents/where-it-breaks.md` says the Settings text must say something, that is its short form: the full account goes in the privacy doc.
