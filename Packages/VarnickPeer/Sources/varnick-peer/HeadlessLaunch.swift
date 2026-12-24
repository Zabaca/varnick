import Foundation
import VarnickPeer

/// The account claude runs as, from the account record: the relay's own environment is the ssh session's.
struct HeadlessAccount {
    var home: String
    var user: String
    var shell: String

    static var current: HeadlessAccount? {
        guard let entry = getpwuid(getuid()) else { return nil }
        let account = HeadlessAccount(home: String(cString: entry.pointee.pw_dir), user: String(cString: entry.pointee.pw_name),
                                      shell: String(cString: entry.pointee.pw_shell))
        return account.shell.isEmpty ? nil : account
    }
}

extension HeadlessPeerHost {
    /// The grid a session is created at, as the spike made them. The Mac that attaches resizes it.
    private static let startGrid = (cols: UInt16(120), rows: UInt16(40))
    /// How long a start waits for the labels (`replyOnceRunning` waits 80 times 100 ms).
    private static let startWait = 8.0

    /// Creates the zmx session for a saved record marked starting, and hands it over: claude (resumed with `conversation`, or fresh under
    /// `freshUnder` with no prompt), or a terminal record's login shell. Order and locks: where-it-breaks › Peers. `failed` undoes the
    /// caller's record; the reply is `ok` with the folder.
    func launch(_ record: HeadlessSession, control: String, origin: String?, resuming conversation: String?, freshUnder: String? = nil,
                failed: () -> Void) -> PeerReply {
        guard let uuid = UUID(uuidString: record.id), let account = HeadlessAccount.current else {
            failed()
            return .failure("\(name) has no login shell for its account")
        }
        let session = Zmx.sessionName(uuid)
        let folder = config.folder(of: record, conversation: conversation ?? freshUnder)
        // Home is where a record with no folder lands: made and marked trusted before claude starts in it.
        if folder == VarnickHome.path { VarnickHome.madeAndTrusted() }
        // A fresh pane starts under the conversation it follows, with no prompt: a reopened tab's untouched one never sends its first again.
        let startID = freshUnder ?? record.id
        let prompt = freshUnder == nil ? record.prompt ?? "" : ""
        // It may find an empty transcript under that id, which claude refuses as in use.
        if conversation == nil, !record.isTerminal { TranscriptReader.removeEmpty(directory: folder, conversation: startID) }

        // Pane folder: the hooks write here, with no report left from an earlier run; claude must not start without it. A terminal has no hooks.
        if !record.isTerminal {
            do {
                try FileManager.default.createDirectory(at: PaneFolder.url(for: uuid), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: PaneFolder.sessionFile(for: uuid))
                // Every start here is a new claude: the last run's tasks died with it, and its Stop input would be read as this start's. Removed first,
                // so the new word is never beside it.
                PaneFolder.clearStop(for: uuid)
                PaneFolder.writeTurn(ClaudeCommand.firstTurn(resuming: conversation, prompt: prompt), for: uuid)
                PaneFolder.clearMessage(for: uuid)
                // Nothing sent to an earlier run of the pane reaches this one, and the old run's channel mark goes.
                let dropped = MessageQueue.clear(for: uuid)
                if dropped > 0 { FileHandle.standardError.write(Data("varnick-peer: a claude start dropped \(dropped) waiting message\(dropped == 1 ? "" : "s")\n".utf8)) }
            } catch {
                failed()
                return stateFailure(error)
            }
        }

        // Pty client: the Mac's command and a fresh environment, on a pty of the relay's own, with the labels written in the same attach.
        // claude exits on an unknown --agent, so only one that exists is passed.
        let shellArguments: [String]
        let skips = record.skipPermissions ?? config.skipPermissions
        // Messages (option 07 of `sessions-cant-reach-each-other-reliably`): a Claude session that is not an automation's run gets the channel and `send` while the host is
        // ready (its saved check passed, the Mac's last test did not fail, and Varnick's file is in the policy folder now). Otherwise it starts exactly as it did before.
        let relay = root.appendingPathComponent("varnick-peer").path
        let receivesMessages = !record.isTerminal && record.automation == nil && startsWithChannel
        if receivesMessages { ChannelPlugin.write(command: relay) }
        if record.isTerminal {
            shellArguments = ["-l"]
        } else {
            let agent = record.agent.flatMap { wanted in Agent.available(in: folder).contains { $0.name == wanted } ? wanted : nil }
            shellArguments = ClaudeCommand.shellArguments(ClaudeCommand.arguments(
                skipPermissions: skips, agent: agent, resuming: conversation, sessionID: startID,
                prompt: prompt,
                mcpConfig: NotifyTool.relayConfiguration(command: relay, pane: uuid, send: receivesMessages),
                dontAsk: record.dontAsk == true, allowedTools: record.allowedTools ?? [],
                appendSystemPrompt: openerNote(for: record, startingOn: conversation ?? freshUnder ?? record.id)?.paragraph(messages: receivesMessages),
                channelPlugin: receivesMessages ? ChannelPlugin.folder.path : nil))
        }
        guard let command = Zmx.attachCommand(uuid, running: account.shell, shellArguments, control: control, origin: origin) else {
            failed()
            return .failure("zmx isn't installed next to Varnick on \(name)")
        }
        // The relay's own SIGPIPE setting would pass to claude through zmx; the client resets it, and this
        // keeps a write to a closed reply from ending the relay before it has marked the record.
        signal(SIGPIPE, SIG_IGN)
        guard let client = PtyClient.spawn(command.executable, command.arguments, environment: claudeEnvironment(account, uuid, folder),
                                           directory: folder, cols: Self.startGrid.cols, rows: Self.startGrid.rows) else {
            failed()
            return .failure("zmx couldn't be started on \(name)")
        }

        // Wait for the labels, draining the pty: `zmx get` succeeds before they are set.
        let deadline = Date().addingTimeInterval(Self.startWait)
        var ready = false
        while !ready {
            if let labels = Zmx.labels(of: session), Zmx.isVarnick(labels), Zmx.sameID(Zmx.control(in: labels), control) {
                ready = true
            } else if client.hasExited() {
                client.finish(waiting: 0)
                // A session the client made before it exited is nobody's to keep.
                if Zmx.labels(of: session) != nil { Zmx.killNow(uuid) }
                failed()
                return .failure("\(record.isTerminal ? "The shell" : "Claude") exited as it started on \(name)")
            } else if Date() >= deadline {
                Zmx.killNow(uuid)
                client.finish(waiting: 2000)
                failed()
                return .failure("The session didn't start on \(name)")
            } else {
                client.drain(for: 100)
            }
        }

        // Detach: the Mac's pane attaches with take next, as to a session its own host started.
        Zmx.detachClients(of: session)
        client.finish(waiting: 3000)
        do {
            try state.update(record.id) {
                if $0.ended == nil {
                    $0.starting = false
                    if !record.isTerminal { $0.startedSkipping = skips }
                }
            }
        } catch {
            return stateFailure(error)
        }
        var reply = PeerReply.success()
        reply.folder = folder
        // A record is a tab under its id, unless a `resume` put it in another (ADR 0032).
        reply.tab = record.tabID
        return reply
    }

    /// The opener's note while the session is still on the conversation it was opened as (its pane id); a session that moved on (`/clear`, `/resume`) was not opened by that
    /// session, as on a Mac (`ClaudeSession.checkConversation`).
    private func openerNote(for record: HeadlessSession, startingOn conversation: String) -> OpenerNote? {
        record.opener.flatMap { conversation.lowercased() == record.id.lowercased() ? $0 : nil }
    }

    /// The environment claude is given, built here and never taken from the relay's own: HOME and the rest
    /// from the account, what SwiftTerm gives a Mac's pane, the hook's file, and zmx's two variables.
    /// `DISABLE_AUTO_UPDATE` is for oh-my-zsh's update prompt, which blocks `zsh -l -i`.
    private func claudeEnvironment(_ account: HeadlessAccount, _ id: UUID, _ folder: String) -> [String] {
        ["TERM=xterm-256color", "COLORTERM=truecolor", "LANG=en_US.UTF-8",
         "HOME=\(account.home)", "USER=\(account.user)", "LOGNAME=\(account.user)", "SHELL=\(account.shell)",
         "VARNICK_SESSION_FILE=\(PaneFolder.sessionFile(for: id).path)", "VARNICK_PANE_ID=\(id.uuidString.lowercased())",
         "VARNICK_PROJECT=\(Project.root(of: folder))", "DISABLE_AUTO_UPDATE=true",
         ClaudeCommand.presenceEntry(phoneFolder: root.appendingPathComponent("phone", isDirectory: true))] + Zmx.paneEnvironment
    }
}
