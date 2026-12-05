import AppKit
import Foundation
import VarnickPeer

// The watch tools (slice f of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens`; ADR 0054), the running Varnick's half: `watch_start`, `watch_list`,
// `watch_stop` and `watch_take`. The request is Panel access's (`PanelRequest`); `PanelAccess.run` routes it here after its own checks (the calling pane is a Claude pane of
// this Mac, whether or not another Mac or the phone controls it: it runs here and its channel is up, `WatchCaller`; a view of a session on another machine is refused); the relay half is `WatchMCP`; the rules and the words are `VarnickPeer`'s Watch*.swift; the watches themselves are `WatchManager`'s.
// Nothing is started for a refusal, and every refusal says so.

extension PanelAccess {
    func watchTool(_ request: PanelRequest, _ model: LauncherModel, caller: UUID) async throws -> Answered {
        switch request.tool {
        case WatchMCP.start: return try watchStart(request.args, model, caller: caller)
        case WatchMCP.list: return try watchList(request.args, model, caller: caller)
        case WatchMCP.stop: return try watchStop(request.args, model, caller: caller)
        case WatchMCP.take: return try watchTake(request.args, model, caller: caller)
        default: throw PanelRefusal.unknownTool(request.tool)
        }
    }

    /// Why a session can't be given events now, nil when it can: both Messages switches' first one, the kind of pane, and its channel being up and new enough to know events.
    private func watchRefusal(for session: ClaudeSession) -> String? {
        guard Settings.shared.messagesBetweenSessions else { return WatchWords.switchOff }
        if session.record.isVoice || session.record.isRun { return WatchWords.noSession }
        guard MessageQueue.receives(session.id), MessageQueue.receivesWatchEvents(session.id) else { return WatchWords.restartPane }
        return nil
    }

    private func watchCaller(_ model: LauncherModel, _ id: UUID) throws -> ClaudeSession {
        guard let (_, session) = CallingPane.find(id.uuidString, in: model).located else { throw PanelRefusal.noPane }
        return session
    }

    // MARK: watch_start

    private func watchStart(_ args: PanelArguments, _ model: LauncherModel, caller callerID: UUID) throws -> Answered {
        let manager = WatchManager.shared
        if let problem = manager.problem { throw PanelRefusal.bad(problem + " Nothing was started.") }
        let session = try watchCaller(model, callerID)
        if let why = watchRefusal(for: session) { throw PanelRefusal.bad(why) }
        let now = Date()
        let parsed: WatchRequest.Parsed
        switch WatchRequest.parse(args, now: now) {
        case .success(let value): parsed = value
        case .failure(let refusal): throw PanelRefusal.bad(refusal.message)
        }

        // The folder: the one named, which must exist, else the session's own.
        var directory = session.record.directory
        if let named = parsed.folder {
            let expanded = (named as NSString).expandingTildeInPath
            guard expanded.hasPrefix("/") else { throw PanelRefusal.bad("folder is an absolute path or one from ~. Nothing was started.") }
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isFolder), isFolder.boolValue else {
                throw PanelRefusal.bad("\(named) isn't a folder on this Mac. Nothing was started.")
            }
            directory = (expanded as NSString).standardizingPath
        }

        let mine = manager.watches.filter { $0.pane == callerID }.count
        guard mine < WatchLimits.perSession else {
            throw PanelRefusal.bad("This session already has \(WatchLimits.perSession) watches: stop one with watch_stop first. Nothing was started.")
        }
        guard manager.watches.count < WatchLimits.all else {
            throw PanelRefusal.bad("This Mac already keeps \(WatchLimits.all) watches: one has to stop first (watch_list shows them). Nothing was started.")
        }

        var whenGone = Watch.WhenGone.hold
        if let word = parsed.automation {
            let found = try watchAutomation(word, model)
            if let refusal = WatchAutomation.refusal(switchOn: Settings.shared.watchesStartAutomations, exists: true, enabled: found.enabled,
                                                     skipsPermissions: LauncherModel.permissions(for: found).skip) {
                throw PanelRefusal.bad("That automation can't be named: \(refusal.words). Nothing was started.")
            }
            whenGone = .automation(found.id)
        }

        let project = SessionMessage.projectWord((Project.root(of: session.record.directory) as NSString).lastPathComponent)
        let watch = Watch(number: manager.takeNumber(), name: parsed.name, kind: parsed.kind, command: parsed.command, every: parsed.every, filter: parsed.filter,
                          folder: directory, stop: parsed.stop, whenGone: whenGone, pane: callerID, conversation: session.record.conversationID,
                          sessionTitle: PanelAccess.oneLine(session.label, limit: 60), project: project, createdAt: now)
        if let failed = manager.add(watch) { throw PanelRefusal.bad(failed) }

        var text = "Started \(watch.label) (\(watch.name)): "
        switch watch.kind {
        case .stream: text += "a stream, kept running by Varnick and started again after a growing wait if it exits"
        case .poll: text += "a poll every \(watch.every ?? WatchLimits.defaultPoll) seconds, whose first run only records what is there"
        }
        text += ", in \((directory as NSString).abbreviatingWithTildeInPath). Its events come to this session as messages with from_watch \"\(watch.name)\"; "
        switch watch.stop {
        case .afterFirst: text += "it stops after the first event."
        case .never: text += "it goes on until stopped (watch_stop \(watch.label))."
        case .at(let date): text += "it stops at \(date.formatted(date: .abbreviated, time: .shortened))."
        }
        return Answered(text: text, action: parsed.kind == .stream ? "start stream" : "start poll", counts: "\(parsed.command.utf8.count) bytes")
    }

    /// An automation by id or by name; a name two share is refused, since the wrong one would be started.
    private func watchAutomation(_ word: String, _ model: LauncherModel) throws -> Automation {
        let all = model.automations.automations
        if let id = UUID(uuidString: word), let found = all.first(where: { $0.id == id }) { return found }
        let named = all.filter { $0.name.caseInsensitiveCompare(word) == .orderedSame }
        guard let first = named.first else { throw PanelRefusal.bad("No automation has that id or name (automations_list shows them). Nothing was started.") }
        guard named.count == 1 else { throw PanelRefusal.bad("More than one automation has that name: give its id. Nothing was started.") }
        return first
    }

    // MARK: watch_list

    private func watchList(_ args: PanelArguments, _ model: LauncherModel, caller callerID: UUID) throws -> Answered {
        guard args.isEmpty else { throw PanelRefusal.bad("watch_list takes no arguments") }
        _ = try watchCaller(model, callerID)
        let manager = WatchManager.shared
        if let problem = manager.problem { throw PanelRefusal.bad(problem) }
        guard !manager.watches.isEmpty else { return Answered(text: "No watches are kept on this Mac.", counts: "0 watches") }
        let now = Date()
        let lines = manager.watches.map { w -> String in
            let own = w.pane == callerID
            let gone = w.goneSince != nil
            var line = "\(w.label) \(w.name): " + (w.kind == .stream ? "stream" : "poll every \(w.every ?? WatchLimits.defaultPoll) s")
            if w.isEnded {
                line += ", stopped (\(w.endedWhy ?? "ended"))"
            } else if gone {
                let why = manager.goneReason(of: w.id)?.words ?? "it is not running"
                line += ", its session is gone (\(why)): watch_take \(w.label) takes it over"
            } else if own {
                line += ", yours"
            } else {
                line += ", another session's"
            }
            let held = WatchFolder(watch: w.id).heldLines()
            line += ", \(held) line\(held == 1 ? "" : "s") waiting"
            line += w.lastEvent.map { ", last event " + Self.ago(now.timeIntervalSince($0)) } ?? ", no event yet"
            if own || gone {
                // Only a watch the caller may act on shows what it runs: another live session's command is that session's.
                let command = WatchCommandText.preview(w.command, limit: 1000)
                line += "; runs \(command.text)" + (command.isCut ? " (cut: \(w.command.count) characters in all, the whole is in Settings › Automations › Watches)" : "")
                line += " in \((w.folder as NSString).abbreviatingWithTildeInPath)"
                if let error = w.lastError { line += "; last problem: \(PanelAccess.oneLine(error, limit: 160))" }
            }
            return line
        }
        return Answered(text: lines.joined(separator: "\n"), counts: "\(lines.count) watches")
    }

    private static func ago(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds))
        if value < 90 { return "\(value) s ago" }
        if value < 5400 { return "\(value / 60) min ago" }
        return "\(value / 3600) h ago"
    }

    // MARK: watch_stop and watch_take

    private func watchTarget(_ args: PanelArguments) throws -> Watch {
        guard Set(args.keys) == ["id"] else { throw PanelRefusal.bad("Give id: the watch's number (w1…) from watch_list") }
        guard let found = WatchManager.shared.watch(label: args["id"] ?? "") else {
            throw PanelRefusal.bad("No watch has that number (watch_list shows them)")
        }
        return found
    }

    private func watchStop(_ args: PanelArguments, _ model: LauncherModel, caller callerID: UUID) throws -> Answered {
        _ = try watchCaller(model, callerID)
        let manager = WatchManager.shared
        if let problem = manager.problem { throw PanelRefusal.bad(problem) }
        let found = try watchTarget(args)
        guard found.pane == callerID || found.goneSince != nil else {
            throw PanelRefusal.bad("\(found.label) belongs to another live session, so this one may not stop it. The user can stop any watch in Settings › Automations.")
        }
        let held = WatchFolder(watch: found.id).heldLines()
        manager.remove(found.id)
        return Answered(text: "Stopped \(found.label) (\(found.name))" + (held > 0 ? " and dropped \(held) held line\(held == 1 ? "" : "s")." : "."), action: "stop")
    }

    private func watchTake(_ args: PanelArguments, _ model: LauncherModel, caller callerID: UUID) throws -> Answered {
        let session = try watchCaller(model, callerID)
        let manager = WatchManager.shared
        if let problem = manager.problem { throw PanelRefusal.bad(problem) }
        let found = try watchTarget(args)
        guard found.goneSince != nil else {
            throw PanelRefusal.bad(found.pane == callerID ? "\(found.label) is already this session's." : "\(found.label)'s session is not gone, so it is not this one's to take.")
        }
        if let why = watchRefusal(for: session) { throw PanelRefusal.bad(why.replacingOccurrences(of: "Nothing was started.", with: "Nothing was taken.")) }
        let project = SessionMessage.projectWord((Project.root(of: session.record.directory) as NSString).lastPathComponent)
        manager.retarget(found.id, to: callerID, conversation: session.record.conversationID, title: PanelAccess.oneLine(session.label, limit: 60), project: project)
        let held = WatchFolder(watch: found.id).heldLines()
        return Answered(text: "Took \(found.label) (\(found.name)): its events come to this session now, and \(held) held line\(held == 1 ? "" : "s") are on their way. Tell the user what you took.",
                        action: "take")
    }
}
