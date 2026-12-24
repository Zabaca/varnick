import Foundation

/// The pieces of the claude command line, for one definition across hosts: a Mac's `ClaudeSession` and the
/// headless relay, each running the account's login shell, both run
/// `<shell> -l -i -c <script> claude <arguments>` with them.
public enum ClaudeCommand {
    // Runs as an interactive login shell (-l -i) so it loads the account shell's startup files like a
    // terminal does: that's where ~/.local/bin (claude, node for hooks) gets onto PATH.
    // The prompt is passed as "$1", never interpolated into the script, so quotes in it can't break the command.
    public static let script = #"exec claude "$@""#

    /// The settings claude is started with (`--settings`), added to the user's own hooks: ADR 0001's SessionStart
    /// hook and the turn hooks of ADR 0010. The hook for a session's own message (`PaneMessage`) and the allowance for
    /// `notify` are always there. `allowedTools` are Claude Code permission rules an automation's run may use without a dialog
    /// (option 01 of `prompts-cant-run-on-a-schedule`), added beside `notify`'s. `permissionHooks: false` is for a session that gets
    /// `skipDeletePromptEntry`: it has no `PermissionRequest` entry, which would keep Claude Code's delete prompt on (`docs/agents/where-it-breaks.md`).
    public static func hookSettings(allowedTools: [String] = [], voice: Bool = false,
                                    permissionHooks: Bool = true) -> String {
        let question = "AskUserQuestion", plan = "ExitPlanMode"
        func turn(_ turn: Turn, matcher: String? = nil) -> HookSettings.Entry {
            .init(matcher: matcher, command: turnCommand(turn))
        }
        var hooks: [String: [HookSettings.Entry]] = [
            "SessionEnd": [.init(matcher: "prompt_input_exit|logout", command: quitCommand)],
            "SessionStart": [.init(command: #"cat > "$VARNICK_SESSION_FILE""#),
                             .init(matcher: "clear", command: clearCommand), .init(matcher: "clear", command: messageClearCommand),
                             turn(.waiting, matcher: "resume")],
            "UserPromptSubmit": [.init(command: promptCommand), .init(command: leadEndedCommand(.working)), .init(command: messageClearCommand)],
            "Stop": [turn(.waiting), .init(command: stopInputCommand), .init(command: leadEndedCommand(.waiting)), .init(command: turnDoneCommand)],
            "StopFailure": [turn(.waiting), .init(command: stopInputKeepCommand), .init(command: leadEndedCommand(.waiting)), .init(command: turnDoneCommand)],
            "Notification": [turn(.waiting, matcher: "idle_prompt")],
            "PostToolUse": [turn(.working, matcher: "\(question)|\(plan)"), .init(matcher: messageMatcher, command: messageInputCommand)],
            "PostToolBatch": [.init(command: answeredCommand)],
            "SubagentStop": [.init(command: answeredCommand)],
            "Elicitation": [turn(.input)],
            "ElicitationResult": [turn(.working)],
        ]
        if permissionHooks {
            hooks["PermissionRequest"] = [.init(matcher: "^(?!(\(question)|\(plan))$)", command: askedCommand),
                                          turn(.question, matcher: question), turn(.plan, matcher: plan)]
        } else {
            // A question and a plan from PreToolUse, first there; a permission dialog from its notification, given back at the batch's end.
            hooks["PreToolUse"] = [turn(.question, matcher: question), turn(.plan, matcher: plan)]
            hooks["Notification", default: []].append(.init(matcher: "permission_prompt", command: permissionPromptCommand))
            hooks["PostToolBatch", default: []].append(.init(command: permissionClearCommand))
        }
        if voice {
            // The voice session's two markers (option 09 of `listening-never-answers`), after every other entry of their events.
            hooks["UserPromptSubmit", default: []].append(.init(command: VoiceSession.takenCommand))
            hooks["PreToolUse", default: []].append(.init(matcher: VoiceSession.webMatcher, command: VoiceSession.webCommand))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Plain strings and arrays: encoding can't fail, and a silent fallback would drop every hook.
        let allow = [NotifyTool.qualifiedName] + allowedTools
        return String(decoding: try! encoder.encode(HookSettings(hooks: hooks, permissions: .init(allow: allow))), as: UTF8.self)
    }

    private struct HookSettings: Encodable {
        var hooks: [String: [Entry]]
        /// `notify` is allowed in every session, so calling it never stops the turn on a permission dialog (which would itself raise Needs you).
        /// A list in `--settings` adds to the user's own (checked on Claude Code 2.1.300).
        var permissions: Permissions

        struct Permissions: Encodable {
            var allow: [String]
        }

        struct Entry: Encodable {
            var matcher: String?
            var hooks: [Command]

            init(matcher: String? = nil, command: String) {
                self.matcher = matcher
                hooks = [Command(command: command)]
            }
        }

        struct Command: Encodable {
            var type = "command"
            var command: String
        }
    }

    /// The shell command of a turn hook: writes the word to the turn file beside `$VARNICK_SESSION_FILE`, by
    /// rename and only when it differs, and exits 0 whatever happens.
    static func turnCommand(_ turn: Turn) -> String {
        writeCommand(choosing: "", word: turn.rawValue)
    }

    /// `PermissionRequest` for an ordinary tool: marks the pane permission and notes the asker, keeping the word to give back.
    /// The mechanism is in `docs/agents/where-it-breaks.md`.
    static let askedCommand =
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.turnFileName)"; [ -n "$VARNICK_SESSION_FILE" ] && { inp=$(cat); \#(askerShell) "#
        + #"[ -d "$f.askers" ] || { [ "$(cat "$f" 2>/dev/null)" = permission ] || { cp -p "$f" "$f.before" || rm -f "$f.before"; }; }; "#
        + #"mkdir -p "$f.askers" && : > "$f.askers/$asker"; "#
        + #"[ "$(cat "$f" 2>/dev/null)" = permission ] || { printf permission > "$f.$$" && mv "$f.$$" "$f"; }; } >/dev/null 2>&1; exit 0"#

    /// Notification `permission_prompt`, in a session with no `PermissionRequest` hook: marks the pane permission unless a question or a plan holds the word.
    static let permissionPromptCommand = writeCommand(
        choosing: #"case "$(cat "$f" 2>/dev/null)" in question|plan) exit 0;; esac; "#, word: Turn.permission.rawValue)

    /// `PostToolBatch` in that session: the dialog is answered, so a permission word goes back to working.
    static let permissionClearCommand = writeCommand(
        choosing: #"[ "$(cat "$f" 2>/dev/null)" = permission ] || exit 0; "#, word: Turn.working.rawValue)

    /// `PostToolBatch` and `SubagentStop`: the asker's dialog is answered or its agent gone, and the last asker gives the saved
    /// word back.
    static let answeredCommand =
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.turnFileName)"; "#
        + #"[ -n "$VARNICK_SESSION_FILE" ] && [ -d "$f.askers" ] && { inp=$(cat); \#(askerShell) "#
        + #"[ -f "$f.askers/$asker" ] && { rm -f "$f.askers/$asker"; rmdir "$f.askers" 2>/dev/null && { "#
        + #"if [ "$(cat "$f" 2>/dev/null)" != permission ]; then rm -f "$f.before"; "#
        + #"elif [ -f "$f.before" ]; then mv "$f.before" "$f"; "#
        + #"else printf working > "$f.$$" && mv "$f.$$" "$f"; fi; }; }; } >/dev/null 2>&1; exit 0"#

    /// `Stop`, `StopFailure` and `UserPromptSubmit`: the lead's own dialog can't be open now (a Deny fires no hook), so its mark
    /// goes; with other askers left, the word to give back is the one just written.
    static func leadEndedCommand(_ turn: Turn) -> String {
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.turnFileName)"; "#
            + #"[ -n "$VARNICK_SESSION_FILE" ] && [ -d "$f.askers" ] && { rm -f "$f.askers/lead"; "#
            + #"if rmdir "$f.askers" 2>/dev/null; then rm -f "$f.before"; "#
            + #"else printf \#(turn.rawValue) > "$f.before.$$" && mv "$f.before.$$" "$f.before"; fi; } >/dev/null 2>&1; exit 0"#
    }

    /// Sets `asker` to the hook input's `agent_id`, else `lead`. Only the fields before `hook_event_name` are searched: a
    /// subagent's own are there (2.1.295), and the `tool_input` after it can hold any key.
    private static let askerShell =
        #"h=${inp%%\"hook_event_name\"*}; "#
        + #"asker=$(printf '%s' "$h" | grep -oE '[{,]"agent_id":"[A-Za-z0-9_-]+"' | head -n 1 | cut -d'"' -f4); [ -n "$asker" ] || asker=lead;"#

    /// `Stop`'s input, which lists the background tasks still running, saved as it comes (no jq in a hook's shell) to the
    /// stop file beside the turn file, by rename. `PaneFolder.runningTasks` reads it.
    static let stopInputCommand =
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.stopFileName)"; "#
        + #"[ -n "$VARNICK_SESSION_FILE" ] && { cat > "$f.$$" && mv "$f.$$" "$f" || rm -f "$f.$$"; } 2>/dev/null; exit 0"#

    /// `StopFailure`'s input has no task list, and a turn that ends on an API error leaves the shells of the turn before
    /// running: the stop file is kept by dating it again, so the reader doesn't drop it as an earlier turn's.
    static let stopInputKeepCommand =
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.stopFileName)"; "#
        + #"[ -n "$VARNICK_SESSION_FILE" ] && [ -f "$f" ] && touch "$f" 2>/dev/null; exit 0"#

    /// The tools whose calls are messages to the user: Varnick's `notify` and Claude Code's own PushNotification (option 04 of
    /// `phone-page-is-only-a-browser-tab`). Anchored, so no other tool's name matches.
    static let messageMatcher = "^(\(NotifyTool.qualifiedName)|\(PaneMessage.pushNotificationTool))$"

    /// `PostToolUse` for those tools: the hook's input saved as it comes (no jq in a hook's shell) to the message file beside the turn file, by
    /// rename. It is the only writer of that file, and `PaneMessage` reads it. A call that fails fires `PostToolUseFailure`, not this.
    static let messageInputCommand =
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.messageFileName)"; "#
        + #"[ -n "$VARNICK_SESSION_FILE" ] && { cat > "$f.$$" && mv "$f.$$" "$f" || rm -f "$f.$$"; } 2>/dev/null; exit 0"#

    /// `UserPromptSubmit` and a `/clear`: a message lasts until the user's next prompt or the conversation is cleared.
    static let messageClearCommand =
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.messageFileName)"; "#
        + #"[ -n "$VARNICK_SESSION_FILE" ] && rm -f "$f" 2>/dev/null; exit 0"#

    /// The variable that points Claude Code's client-presence check at the host's marker (option 04): while the file exists Claude Code skips
    /// its own Remote Control mobile pushes, because the host's page server keeps it while it has a push subscription of its own.
    public static let presenceVariable = "CLAUDE_CLIENT_PRESENCE_FILE"
    /// The marker's name in the page server's folder (`pushserver.ts`).
    public static let presenceMarkerName = "claude-client-present"

    /// The environment entry for a host whose page server's folder is `phoneFolder`.
    public static func presenceEntry(phoneFolder: URL) -> String {
        "\(presenceVariable)=\(phoneFolder.appendingPathComponent(presenceMarkerName).path)"
    }

    /// Turns off Claude Code's delete prompt (before `rm` on a path it can't resolve or that could be home or the project's root) in a session that skips
    /// permissions. Launch environment only: Claude Code ignores it in `--settings`.
    public static let skipDeletePromptEntry = "CLAUDE_CODE_EVEN_MORE_DANGEROUSLY_SKIP_PERMISSIONS=1"

    /// `UserPromptSubmit` writes working even over working: a prompt starts a new working period, and Esc leaves
    /// the file at working.
    static let promptCommand = writeCommand(choosing: "", word: Turn.working.rawValue, always: true)

    /// `/exit`, ctrl-d and `/logout`: the user ended Claude, which a pane in zmx can't tell from its end.
    static let quitCommand = #"[ -n "$VARNICK_SESSION_FILE" ] && : > "${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.quitFileName)"; exit 0"#

    /// `Stop` and `StopFailure`: a turn has ended in this pane, so claude has had its first message.
    static let turnDoneCommand = #"[ -n "$VARNICK_SESSION_FILE" ] && : > "${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.turnDoneFileName)"; exit 0"#

    /// `/clear` writes waiting, except over a plan: approving it with "clear context" resolves the plan as a
    /// denial, so no `PostToolUse` follows, and Claude goes on working in the new conversation.
    static let clearCommand = writeCommand(choosing: #"w=waiting; [ "$(cat "$f" 2>/dev/null)" = plan ] && w=working; "#,
                                           word: #""$w""#)

    /// `choosing` is shell run once `$f` is set, and `word` is shell for the word to write, only when it
    /// differs from the file's unless `always`.
    private static func writeCommand(choosing: String, word: String, always: Bool = false) -> String {
        #"f="${VARNICK_SESSION_FILE%/*}/\#(PaneFolder.turnFileName)"; \#(choosing)"#
            + #"[ -n "$VARNICK_SESSION_FILE" ] && "#
            + (always ? "" : #"[ "$(cat "$f" 2>/dev/null)" != \#(word) ] && "#)
            + #"{ printf \#(word) > "$f.$$" && mv "$f.$$" "$f"; } 2>/dev/null; exit 0"#
    }

    /// The word a pane that starts claude writes first: working with a first message on the command line, else
    /// waiting.
    public static func firstTurn(resuming conversation: String?, prompt: String) -> Turn {
        conversation == nil && !prompt.isEmpty ? .working : .waiting
    }

    /// What the login shell is given: an interactive login shell (`-l -i`) running the script, with `claude`
    /// as `$0` and `claudeArguments` as `"$@"`.
    public static func shellArguments(_ claudeArguments: [String]) -> [String] {
        ["-l", "-i", "-c", script, "claude"] + claudeArguments
    }

    /// What a login shell exits with when `exec claude` finds nothing to run.
    static let commandNotFoundStatus: Int32 = 127

    /// Whether a client that ended is the shell saying it found no `claude`, as against a `claude` that started and exited. `status` is what the terminal
    /// reported, which is the exit status when one path noticed the end and the raw `waitpid` status (the exit status shifted left 8) when another did.
    public static func shellFoundNoClaude(status: Int32?) -> Bool {
        guard let status else { return false }
        return status == commandNotFoundStatus || (status & 0x7f == 0 && (status >> 8) & 0xff == commandNotFoundStatus)
    }

    /// The line a Claude pane that ended in its first seconds, or before it got going, shows (`quickExitLine`), on the prompt or over a pane
    /// (`quickExitPlace`). Each is true however long the end took to be seen.
    public enum QuickExitLine: Equatable {
        /// "… restarted, but Claude exited before it got going."
        case restartFailed
        /// "Couldn't resume …"
        case resumeFailed
        /// "Claude exited before it got going."
        case exited
        /// Claude Code was not found, with the install page.
        case notFound
    }

    /// Which line a Claude pane that ended in its first seconds shows. A pane that restarted or resumed keeps its own line, and one on a peer the
    /// plain one (its status is ssh's and says nothing of this machine's `claude`). For a new pane here the shell's not-found status means a missing
    /// Claude Code, and so does no status at all when the login shell finds no `claude`: a pane in zmx reports none (zmx's client exits 0 however its
    /// session ended). `shellFindsClaude` is what the login shell said when asked, nil before it has answered: until then the status alone decides,
    /// and the answer may change the line either way (a `claude` that starts and exits 127 for its own reasons is not missing). The shell is worth
    /// asking exactly when its two answers give different lines.
    public static func quickExitLine(status: Int32?, restarted: Bool, resumed: Bool, onPeer: Bool, shellFindsClaude: Bool?) -> QuickExitLine {
        if restarted { return .restartFailed }
        if resumed { return .resumeFailed }
        guard !onPeer else { return .exited }
        if shellFoundNoClaude(status: status) { return shellFindsClaude == true ? .exited : .notFound }
        if status == nil { return shellFindsClaude == false ? .notFound : .exited }
        return .exited
    }

    /// Whether a Claude pane's first message went with it: it ended without anyone asking, before Claude Code kept anything of it. Age has no part,
    /// since a `claude` can sit for minutes on a sign-in and then fail. `status` is nil for a pane in zmx, so a `/exit` is told by its hook instead
    /// (`quitByHand`). A turn that has ended (`turnDone`, or the word it left) had the message, wherever its transcript is.
    public static func lostPrompt(status: Int32?, endedByUser: Bool, quitByHand: Bool, turnDone: Bool, hasTranscript: Bool, turn: Turn?) -> Bool {
        status != 0 && !endedByUser && !quitByHand && !turnDone && !hasTranscript && turn != .waiting && turn != .failed && turn != .background
    }

    /// Where the line of a Claude pane that ended in its first seconds shows (`quickExitPlace`).
    public enum QuickExitPlace: Equatable {
        /// On the prompt, with the message kept to send again: the pane was its tab's last, so the tab closed with it.
        case prompt
        /// Over the pane that takes its place: other panes remain and the tab stays, as when the pane came from the split picker.
        case pane
    }

    /// Where a Claude pane that ended in its first seconds says its line (`quickExitLine`), nil when it says none. One that ended cleanly says none.
    /// A tab's last pane takes its tab with it and says its line on the prompt, whatever kind of start it was. A pane that leaves others behind used
    /// to say nothing, so Claude from the split picker with no Claude Code installed opened and closed without a word; a new pane on this machine
    /// now says its line over the pane that takes its place. A pane the person closed says nothing there, and one that resumed, restarted or runs
    /// on a peer keeps the silence it had: only the new pane's case was seen and asked for.
    public static func quickExitPlace(status: Int32?, lastPane: Bool, endedByUser: Bool, restarted: Bool, resumed: Bool, onPeer: Bool) -> QuickExitPlace? {
        guard status != 0 else { return nil }
        if lastPane { return .prompt }
        return endedByUser || restarted || resumed || onPeer ? nil : .pane
    }

    /// What follows `claude` in the script's arguments: the MCP config, the hooks' settings, skip permissions and agent,
    /// then `--resume <conversation>` or `--session-id <sessionID>` and the prompt after `--`. The order is
    /// part of the contract, and user text stays one argument each. `agent` is the one the host has found
    /// to exist, since claude exits on an unknown one. `mcpConfig` (Screen access) goes first: `--mcp-config` takes several values
    /// and stops at the next option, `--settings`. `voice` is the voice session's (`VoiceSession`): two more hook entries, read from the record at each
    /// start. `permissionHooks` is `hookSettings`'s: false only for a session that gets `skipDeletePromptEntry`, read at each start. `dontAsk` is an automation's Allowed tools only (`--permission-mode dontAsk`: anything not
    /// allowed is refused with no dialog) and `allowedTools` its rules; both are stored on the record and passed again on resume. No run names `--setting-sources`:
    /// the allow rules of the user's and the folder's own settings apply beside `allowedTools`, since narrowing them loses the folder's agent and CLAUDE.md.
    /// `channelPlugin` is the folder of Varnick's channel plugin (`ChannelPlugin`), which a pane that receives messages loads with `--plugin-dir` and listens to
    /// with `--channels` (option 01 of `sessions-cant-reach-each-other-reliably`), read at each start like `mcpConfig` and not stored. Both flags take several
    /// values, so they go before `--settings`, which ends their lists.
    /// `appendSystemPrompt` is the paragraph a session opened with `tab_open` is told who opened it (`OpenerNote`), kept on the record and passed at every
    /// start until the pane moves to another conversation; Claude Code records the system prompt with the conversation at its first request and resends
    /// that record on a resume, so a later start's text matters only after a compaction.
    public static func arguments(skipPermissions: Bool, agent: String?, resuming conversation: String?,
                                 sessionID: String, prompt: String, mcpConfig: String? = nil,
                                 dontAsk: Bool = false, allowedTools: [String] = [], voice: Bool = false,
                                 appendSystemPrompt: String? = nil, channelPlugin: String? = nil, permissionHooks: Bool = true) -> [String] {
        (mcpConfig.map { ["--mcp-config", $0] } ?? [])
            + (channelPlugin.map { ["--plugin-dir", $0, "--channels", SessionMessage.channelArgument] } ?? [])
            + ["--settings", hookSettings(allowedTools: allowedTools, voice: voice, permissionHooks: permissionHooks)]
            + (skipPermissions ? ["--dangerously-skip-permissions"] : [])
            + (dontAsk && !skipPermissions ? ["--permission-mode", "dontAsk"] : [])
            + (agent.map { ["--agent", $0] } ?? [])
            + (appendSystemPrompt.map { ["--append-system-prompt", $0] } ?? [])
            + (conversation.map { ["--resume", $0] }
                ?? ["--session-id", sessionID] + (prompt.isEmpty ? [] : ["--", operand(prompt)]))
    }

    /// The prompt as claude's first operand. `--` before it makes a prompt that starts with a dash a prompt, not an
    /// option, but claude's argument parser (commander) still reads the first operand as a subcommand when it
    /// equals a command's name: the prompt `doctor` would run `claude doctor`. A command name has no whitespace, so a
    /// prompt that has none gets a trailing space, which no name equals and which the prompt doesn't miss.
    static func operand(_ prompt: String) -> String {
        prompt.contains(where: \.isWhitespace) ? prompt : prompt + " "
    }
}
