import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Hosting for peers: what a paired Mac may ask this one to do with tabs and sessions.
extension LauncherModel {
    /// A peer's `start`: this Mac's Varnick runs the session, in a background tab with a pane of
    /// its own, started at once without being shown. The pane builds the claude command line with
    /// `startClaude` like any other, and the zmx session is created labelled for the peer. Replies
    /// once the session exists, since the peer attaches to it next. With `resume` it is a session
    /// that ended here when this Mac restarted, started again the same way (`hostResume`).
    func hostStart(_ request: PeerRequest, by peer: String) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        guard Zmx.isAvailable else { return .failure(Zmx.missingForPeers(on: here)) }
        guard let start = request.start, let id = UUID(uuidString: start.id) else { return .failure("The request had no session id") }
        let existing = tabs.flatMap(\.sessions).first { $0.id == id }
        if start.resume == true { return await hostResume(id: id, by: peer, existing: existing) }
        guard existing == nil else { return .failure("That session already exists on \(here)") }
        guard start.kind == nil || start.kind == .claude || start.isTerminal || start.isWebOrApp || start.isFile else {
            return .failure("\(here) doesn't start that kind of pane")
        }
        if start.isFile { return await hostOpenFile(request, start: start, id: id, here: here, by: peer) }
        guard !start.isWebOrApp || request.tab != nil else { return .failure("A page or an app is added to a tab: the request named none") }
        // A split of a tab of this Mac, in the place the asker named, which only the machine in control of the tab may ask (ADR 0034). The new
        // pane starts in the split pane's folder and takes the tab's origin: closing the tab on the machine it was made for ends it.
        var split: (tab: ClaudeTab, beside: ClaudeSession, axis: SplitAxis)?
        var origin: String? = peer
        var folder = start.folder
        if let wanted = request.tab.flatMap(UUID.init(uuidString:)) {
            guard let tab = tabs.first(where: { $0.id == wanted && $0.host == nil }) else { return .failure("That tab isn't open on \(here)") }
            guard let axis = request.axis.flatMap(SplitAxis.init(rawValue:)) else { return .failure("A split needs an axis") }
            if let denied = await refusalUnlessControlled(tab, by: peer) { return denied }
            let beside = request.pane.flatMap(UUID.init(uuidString:)).flatMap { id in tab.sessions.first { $0.id == id } } ?? tab.focused
            split = (tab, beside, axis)
            origin = tab.sessions.first(where: \.runsInZmx)?.record.origin
            folder = folder ?? beside.record.directory
        }
        let target = folder ?? HomeFolder.madeAndTrusted()
        guard Self.isFolder(target) else { return .failure("\(target) isn't a folder on \(here)") }
        if start.isWebOrApp, let split { return hostSplitPage(start, id: id, folder: target, in: split, origin: origin, here: here) }
        var record = SessionRecord(id: id, prompt: start.isTerminal ? "" : start.prompt, title: "", directory: target, startedAt: Date(), lastUsed: Date())
        if start.isTerminal {
            record.shell = true
        } else {
            record.agent = start.agent
            record.skipPermissions = start.skipPermissions
        }
        record.origin = origin
        let session = makeSession(record, resuming: false, query: "")
        session.startedFor = peer
        let tab: ClaudeTab
        if let split {
            split.tab.add(session, beside: split.beside, split.axis)
            tab = split.tab
        } else {
            tab = makeTab(PaneNode(session: session))
            appendUnaimed(tab)
        }
        saveSessions()
        session.start()
        return await replyOnceRunning(session, in: target, tab: tab)
    }

    /// A peer's `openTab` (option 07 of `sessions-cant-start-sessions-in-other-projects`): a session on that Mac opened a tab here. As `hostStart`, the session runs in a
    /// background tab of this Mac's strip, labelled for the asker, who controls it; unlike it, this Mac decides first (`RemoteTabOpen.decide`, which the headless relay runs too):
    /// ready for messages, one of its Projects in a fresh scan, the agent, the folder's trust. The record carries the opener's note, so the new session is
    /// told who opened it and `send` to `opener` reaches that Mac's pane. Replies once the session runs.
    func hostOpenTab(_ request: PeerRequest, by peer: String) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        guard Zmx.isAvailable else { return .failure(Zmx.missingForPeers(on: here)) }
        guard let open = request.open, let id = UUID(uuidString: open.id) else { return .failure("The request had no session id") }
        guard !tabs.flatMap(\.sessions).contains(where: { $0.id == id }) else { return .failure("That session already exists on \(here)") }
        let roots = Settings.shared.projectFolders
        let ready = MessagesSetup.shared.hostState
        let hasOpener = open.opener.flatMap { UUID(uuidString: $0.pane) } != nil
        let decision = await Task.detached(priority: .userInitiated) {
            RemoteTabOpen.decide(word: open.project, among: Project.scan(roots: roots), agent: open.agent, ready: ready.ready, notReadyBecause: ready.reason, hasOpener: hasOpener,
                                 agentsIn: { Agent.available(in: $0).map(\.name) }, trusted: { ClaudeTrust.isTrusted($0) })
        }.value
        let project: Project
        switch decision {
        case .failure(let refusal): return .failure(RemoteTabOpen.words(refusal, machine: here))
        case .success(let found): project = found
        }
        guard let opener = open.opener, let openerPane = UUID(uuidString: opener.pane) else { return .failure("The request had no opening session") }
        var record = SessionRecord(id: id, prompt: open.prompt, title: "", directory: project.path, startedAt: Date(), lastUsed: Date())
        if let agent = open.agent?.trimmingCharacters(in: .whitespaces), !agent.isEmpty { record.agent = agent }
        // The asking Mac decided the skip rule from its own setting and its caller; it is kept for the session's restarts, whatever this Mac's setting says.
        record.skipPermissions = open.skipPermissions
        record.origin = peer
        record.opener = OpenerNote(session: nil, name: nil, project: opener.project, tab: opener.tab, pane: openerPane, conversation: opener.conversation,
                                   machine: peer.lowercased(), machineName: opener.macName)
        let session = makeSession(record, resuming: false, query: "")
        session.startedFor = peer
        let tab = makeTab(PaneNode(session: session))
        appendUnaimed(tab)
        saveSessions()
        session.start()
        var reply = await replyOnceRunning(session, in: project.path, tab: tab)
        if reply.ok { reply.project = project.name }
        return reply
    }

    /// A peer's `start` of a file, picked in the tree it shows of this Mac's folders: it opens as a pick in this Mac's own tree does. The file
    /// and the tree's folder must be inside the tab's folders (as `file` reads them) and the file a regular file.
    private func hostOpenFile(_ request: PeerRequest, start: PeerStart, id: UUID, here: String, by peer: String) async -> PeerReply {
        guard let wanted = request.tab.flatMap(UUID.init(uuidString:)), let path = start.file, let folder = start.folder else {
            return .failure("A file is added to a tab: the request named no tab, folder or file")
        }
        guard let tab = tabs.first(where: { $0.id == wanted && $0.host == nil }) else { return .failure("That tab isn't open on \(here)") }
        if let denied = await refusalUnlessControlled(tab, by: peer) { return denied }
        let folders = tab.sessions.map(\.record.directory)
        guard PeerFile.isInside(path, folders: folders), PeerFile.isInside(folder, folders: folders) else {
            return .failure("That file is outside the tab's folders")
        }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard (try? FileManager.default.attributesOfItem(atPath: resolved))?[.type] as? FileAttributeType == .typeRegular else {
            return .failure("That isn't a file on \(here)")
        }
        if tab.sessions.contains(where: { $0.record.file == path }) { return .success() }
        addFilePane(path, directory: folder, to: tab, id: id)
        return .success()
    }

    /// A split of this Mac's tab into a page (an http or https address) or a custom app it runs, for the machine in control: no zmx session of the
    /// tab's, so the reply is at once. The app runs here and the other machine loads it through the port proxy (ADR 0035).
    private func hostSplitPage(_ start: PeerStart, id: UUID, folder: String, in split: (tab: ClaudeTab, beside: ClaudeSession, axis: SplitAxis),
                               origin: String?, here: String) -> PeerReply {
        var record = SessionRecord(id: id, prompt: "", title: "", directory: folder, startedAt: Date(), lastUsed: Date())
        record.origin = origin
        var app: CustomApp?
        if start.kind == .web {
            guard let url = ClaudeSession.httpURL(from: start.url ?? "") else { return .failure("\(here) opens only http and https addresses") }
            record.url = url.absoluteString
        } else {
            guard let name = start.app, let found = CustomApp.find(name, from: folder) else { return .failure("\(here) has no app called \(start.app ?? "that")") }
            app = found
            record.app = found.folderName
            record.splitFrom = split.beside.id
            let port = CustomApp.freePort()
            record.appPort = port
            record.url = CustomApp.serverURL(port: port)
        }
        let session = makeSession(record, resuming: false, query: "")
        session.customApp = app
        split.tab.add(session, beside: split.beside, split.axis)
        saveSessions()
        session.start()
        var reply = PeerReply.success()
        reply.folder = folder
        reply.tab = split.tab.id.uuidString.lowercased()
        return reply
    }

    /// The labels of the tab's running Claude and terminal panes, read off the main actor.
    private func runningLabels(of tab: ClaudeTab, excluding left: ClaudeSession? = nil) async -> [String] {
        let names = tab.sessions.filter { $0.runsInZmx && $0 !== left }.map { Zmx.sessionName($0.id) }
        return await Task.detached { names.compactMap { Zmx.labels(of: $0) } }.value
    }

    /// Who has the keyboard of a tab of this Mac, from the labels of its running panes (`PanelAccess.panes`): `machine` when they all name the same
    /// one that isn't this Mac, `here` when none names another, `mixed` mid take over, `nobody` with nothing running. `excluding` leaves one pane out.
    enum TabController: Equatable {
        case machine(String), here, mixed, nobody
    }

    func controller(of tab: ClaudeTab, excluding left: ClaudeSession? = nil) async -> TabController {
        let labels = await runningLabels(of: tab, excluding: left)
        guard !labels.isEmpty else { return .nobody }
        let controls = labels.map { Zmx.control(in: $0) }
        let others = controls.compactMap { $0 }.filter { !Zmx.sameID($0, PeerIdentity.id) }
        guard !others.isEmpty else { return .here }
        guard others.count == controls.count, let first = others.first, others.allSatisfy({ Zmx.sameID($0, first) }) else { return .mixed }
        return .machine(first)
    }

    /// Nil when the asker is in control of the tab: every running Claude and terminal pane of it names the asker, a tab being one machine's
    /// whole. Only that machine changes its layout (ADR 0034), so the host checks it whatever the asker believes. Else the refusal.
    func refusalUnlessControlled(_ tab: ClaudeTab, by peer: String) async -> PeerReply? {
        let labels = await runningLabels(of: tab)
        guard !labels.isEmpty else { return .failure("Nothing in that tab is running to take: only \(PeerIdentity.name ?? "this Mac") changes it") }
        guard Self.allName(peer, in: labels) else { return .failure("That tab isn't controlled by the machine that asked: take it over") }
        return nil
    }

    /// Whether every one of the labels names `peer` as the machine in control: a tab is one machine's whole.
    private static func allName(_ peer: String, in labels: [String]) -> Bool {
        labels.allSatisfy { Zmx.sameID(Zmx.control(in: $0), peer) }
    }

    /// Nil unless a running pane of the tab is held by someone other than the asker: Start on a lost pane would relabel it for the asker.
    private func refusalIfHeldElsewhere(_ tab: ClaudeTab, by peer: String) async -> PeerReply? {
        let labels = await runningLabels(of: tab)
        return Self.allName(peer, in: labels) ? nil : .failure("That tab is controlled by another machine: take it over first")
    }

    /// A peer's `start` with `resume`: its session isn't running here. The only session this Mac starts
    /// again is one whose pane it restored itself and hasn't started (the zmx session went with a
    /// restart), in place, since a second pane for one session would double it. With no pane here the
    /// session was ended here on purpose (the user closed it and chose End, or claude exited), and the
    /// peer is told `ended` so its pane closes, rather than a session appearing that nobody asked for
    /// now. The pane resumes the conversation it follows (`launchClaude` reads the hook's last report
    /// first, so that is at least as current as the peer's copy), with its own folder, agent and
    /// permissions, labelled for the peer in control and with the origin its record saved (none for a
    /// session this Mac started itself, so closing it on that peer still releases it).
    private func hostResume(id: UUID, by peer: String, existing: ClaudeSession?) async -> PeerReply {
        var tab: String?
        func reply(_ resume: PeerResume, status: PeerSessionStatus? = nil, folder: String? = nil) -> PeerReply {
            var reply = PeerReply.success()
            reply.resume = resume
            reply.status = status
            reply.folder = folder
            reply.tab = tab
            return reply
        }
        guard let existing, existing.runsInZmx, !existing.isOnPeer else { return reply(.ended) }
        tab = tabs.first { $0.contains(existing) }.map { $0.id.uuidString.lowercased() }
        if let held = tabs.first(where: { $0.contains(existing) }), let refusal = await refusalIfHeldElsewhere(held, by: peer) { return refusal }
        // It may be running again already (shown here, or a retry that crossed this one): the peer
        // looks at who controls it.
        let status = await Task.detached { Zmx.status(of: id) }.value
        if status.running { return reply(.running, status: status) }
        guard !existing.started else { return reply(.closing) }
        // A terminal has no conversation to resume: it starts fresh in its folder, as a Claude pane nothing was sent in does. One that lost its
        // transcript is over.
        guard existing.isShell || existing.record.transcriptExists || existing.record.isUntouched else { return reply(.ended) }
        existing.startedFor = peer
        existing.start()
        let started = await replyOnceRunning(existing, in: existing.record.directory)
        guard started.ok else { return started }
        return reply(.started, folder: started.folder)
    }

    /// A peer's `resume`: the user picked an ended session of this Mac in the peer's Recent or search.
    /// A pane here starts `claude --resume` on the conversation, in a background tab like `start`'s,
    /// labelled for the peer. Distinct from `hostResume`, which only restarts a pane this Mac restored
    /// itself: this one is asked for by the user, and starts a session nobody had open. It must not
    /// open a conversation a pane here already holds, which would be a second claude on one transcript.
    func hostResumeConversation(_ request: PeerRequest, by peer: String) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        guard Zmx.isAvailable else { return .failure(Zmx.missingForPeers(on: here)) }
        guard let start = request.start, let id = UUID(uuidString: start.id), let folder = start.folder,
              let conversation = request.conversation?.lowercased(), UUID(uuidString: conversation) != nil else {
            return .failure("The request needs a session id, a folder and a conversation")
        }
        guard !tabs.flatMap(\.sessions).contains(where: { $0.id == id }) else { return .failure("That session already exists on \(here)") }
        guard Self.isFolder(folder) else { return .failure("\(folder) isn't a folder on \(here)") }
        // A tab here that holds the conversation (running, or restored and not started yet) is where it
        // lives: a second claude on one transcript would fight it.
        if let open = tabs.flatMap(\.sessions).first(where: { $0.isClaude && !$0.isOnPeer && $0.record.conversationID == conversation }) {
            return await Task.detached(operation: { Zmx.hasSession(open.id) }).value
                ? .failure("That session is open on \(here): take it over from the list")
                : .failure("That session has a tab on \(here) that isn't started yet: open it there")
        }
        var record = SessionRecord(id: id, prompt: "", title: "", directory: folder, startedAt: Date(), lastUsed: Date())
        record.agent = start.agent
        record.conversation = conversation
        record.skipPermissions = start.skipPermissions
        record.origin = peer
        guard record.transcriptExists else { return .failure("\(here) has no transcript of that conversation") }
        let session = makeSession(record, resuming: true, query: "")
        session.startedFor = peer
        let tab = makeTab(PaneNode(session: session), name: store.tabName(ofSession: conversation))
        appendUnaimed(tab)
        saveSessions()
        session.start()
        return await replyOnceRunning(session, in: folder, tab: tab)
    }

    private static func isFolder(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// Waits for a pane's zmx session to exist, then tells the peer which folder it runs in. A pane
    /// that closes meanwhile means claude exited as it started. A new tab's id goes in the reply, so the asker's tab takes it (ADR 0032).
    /// With `labelled` it waits for the label to name that peer too (a restart), and a session that never shows is left as it is.
    private func replyOnceRunning(_ session: ClaudeSession, in folder: String, tab: ClaudeTab? = nil, labelled peer: String? = nil) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        let id = session.id
        for _ in 0..<80 {
            let running = await Task.detached { () -> Bool in
                guard let peer else { return Zmx.hasSession(id) }
                return Zmx.labels(of: Zmx.sessionName(id)).map { Zmx.isVarnick($0) && Zmx.sameID(Zmx.control(in: $0), peer) } ?? false
            }.value
            if running {
                var reply = PeerReply.success()
                reply.folder = folder
                reply.tab = tab.map { $0.id.uuidString.lowercased() }
                return reply
            }
            try? await Task.sleep(for: .milliseconds(100))
            // Claude exiting as it started closes the pane, and the tab with it.
            if !tabs.contains(where: { $0.contains(session) }) { return .failure("Claude exited as it started on \(here)") }
        }
        if peer == nil { session.endSession() }
        return .failure("The session didn't start on \(here)")
    }

    /// A peer's `end` of a pane (a tab: `hostEndTab`; a page or file: `hostEndPane`). Naming its tab it is ⌘W in a tab it controls: the pane
    /// ends, or the tab does if this Mac finds it is the last. With no tab (the phone's) it ends if its origin names the asker, else is released.
    func hostEnd(_ request: PeerRequest, by peer: String) async -> PeerReply {
        if request.tab != nil, request.pane != nil { return await hostEndPane(request, by: peer) }
        if request.tab != nil, request.session == nil { return await hostEndTab(request, by: peer) }
        guard let name = request.session, let id = Zmx.paneID(name) else { return .failure("Not a Varnick session name") }
        let labels = await Task.detached { Zmx.labels(of: name) }.value
        let pane = tabs.flatMap(\.sessions).first { $0.id == id && $0.runsInZmx && !$0.isOnPeer }
        guard let labels else {
            pane?.endSession()
            return .success()
        }
        guard Zmx.sameID(Zmx.control(in: labels), peer) else {
            return .failure("That session isn't controlled by the machine that asked to end it")
        }
        if request.tab != nil {
            if let pane, let tab = tabs.first(where: { $0.contains(pane) }), tab.sessions.count == 1 { return await hostEndTab(request, by: peer) }
            if let pane, let tab = tabs.first(where: { $0.contains(pane) }), let denied = await refusalUnlessControlled(tab, by: peer) { return denied }
            if let pane { pane.endSession() } else { Zmx.kill(id) }
            return .success()
        }
        if let pane, !Zmx.sameID(Zmx.origin(in: labels), peer) {
            guard await Task.detached(operation: { Zmx.release(name) }).value else { return .failure("zmx wouldn't release the session") }
            // A release proves the other machine had the pane, also when this Mac never saw its client go (a restored pane never shown).
            paneTakenOver(pane)
            pane.goLiveAfterRelease()
            var reply = PeerReply.success()
            reply.released = true
            return reply
        }
        if let pane { pane.endSession() } else { Zmx.kill(id) }
        return .success()
    }

    /// A peer's `restartPane` (protocol 32): the machine in control restarts a Claude pane of its tab (`ClaudeSession.restartForPeer`; where-it-breaks, The tab view on the phone).
    func hostRestartPane(_ request: PeerRequest, by peer: String) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        guard Zmx.isAvailable else { return .failure(Zmx.missingForPeers(on: here)) }
        guard let tabID = request.tab.flatMap(UUID.init(uuidString:)), let paneID = request.pane.flatMap(UUID.init(uuidString:)) else {
            return .failure("Not a Varnick tab or pane id")
        }
        guard let tab = tabs.first(where: { $0.id == tabID && $0.host == nil }), let pane = tab.sessions.first(where: { $0.id == paneID }) else {
            return .failure("That pane isn't open on \(here)")
        }
        guard pane.isClaude else { return .failure("Only a Claude session restarts") }
        if let denied = await refusalUnlessControlled(tab, by: peer) { return denied }
        if let failure = await pane.restartForPeer(peer) { return .failure(failure) }
        return await replyOnceRunning(pane, in: pane.record.directory, tab: tab, labelled: peer)
    }

    /// A peer's `arrange`: the machine in control moved a divider or renamed the tab.
    func hostArrange(_ request: PeerRequest, by peer: String) async -> PeerReply {
        guard let id = request.tab.flatMap(UUID.init(uuidString:)), let layout = request.layout else {
            return .failure("The request needs a tab and a layout")
        }
        guard let tab = tabs.first(where: { $0.id == id && $0.host == nil }) else { return .failure("That tab isn't open on \(PeerIdentity.name ?? "this Mac")") }
        if let denied = await refusalUnlessControlled(tab, by: peer) { return denied }
        // Only a move or a resize: the same panes, each once.
        guard tab.root.layout.peerLayout.accepts(layout) else { return .failure("That layout doesn't hold the tab's panes") }
        let sessions = Dictionary(tab.sessions.map { ($0.id.uuidString.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        tab.rearrange(to: layout, using: sessions)
        let name = request.tabName?.trimmingCharacters(in: .whitespaces)
        tab.name = name?.isEmpty == false ? name : nil
        if let shows = request.showsFiles, tab.showsFiles != shows { tab.showsFiles = shows }
        saveSessions()
        return .success()
    }

    /// A peer's `reopen`: a tab of this Mac that closed comes back whole for the peer.
    func hostReopen(_ request: PeerRequest, by peer: String) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        guard Zmx.isAvailable else { return .failure(Zmx.missingForPeers(on: here)) }
        guard let id = request.tab.flatMap(UUID.init(uuidString:)) else { return .failure("Not a Varnick tab id") }
        if tabs.contains(where: { $0.id == id && $0.host == nil }) { return .failure("That tab is open on \(here): take it over from the list") }
        guard let closed = (recent + ended + completed).first(where: { $0.id == id && $0.host == nil }) else {
            return .failure("That tab isn't in \(here)'s Recent any more")
        }
        // As the launch restores a tab, less a pane that wouldn't restore and a conversation that is open in a pane here already.
        let held = openHere
        guard let layout = closed.layout.droppingForeignMarks().pruned({ $0.restorable && !($0.isClaude && held.contains($0.conversationID)) }) else {
            return .failure("Nothing in that tab can be reopened on \(here)")
        }
        // The tab is made for the asker: its Claude and terminal panes start now, labelled for it, and name it as their origin.
        let root = node(layout.mapping { if $0.isClaude || $0.isShell { $0.origin = peer } })
        let tab = makeTab(root, id: closed.id, focused: root.leaves.first { $0.id == closed.focused }, name: closed.name, history: closed.history ?? [])
        tab.showsFiles = closed.showsFiles ?? false
        appendUnaimed(tab)
        let panes = tab.sessions.filter(\.runsInZmx)
        for pane in panes { pane.startedFor = peer }
        saveSessions()
        for pane in panes { pane.start() }
        // Together, so a tab of several panes answers inside the asker's wait.
        let replies = await withTaskGroup(of: PeerReply.self) { group in
            for pane in panes { group.addTask { @MainActor in await self.replyOnceRunning(pane, in: pane.record.directory, tab: tab) } }
            return await group.reduce(into: [PeerReply]()) { $0.append($1) }
        }
        let failure = replies.first { !$0.ok }
        guard tabs.contains(where: { $0 === tab }) else { return failure ?? .failure("Nothing in that tab started on \(here)") }
        var reply = PeerReply.success()
        reply.tab = id.uuidString.lowercased()
        return reply
    }

    /// A peer's `end` naming a tab and a pane that isn't Claude or a terminal (a page, a file): the machine in control closed it. A Claude or terminal
    /// pane is ended by its session (`end` naming it), where the host decides whether it is released.
    private func hostEndPane(_ request: PeerRequest, by peer: String) async -> PeerReply {
        guard let tabID = request.tab.flatMap(UUID.init(uuidString:)), let paneID = request.pane.flatMap(UUID.init(uuidString:)) else {
            return .failure("Not a Varnick tab or pane id")
        }
        guard let tab = tabs.first(where: { $0.id == tabID && $0.host == nil }), let pane = tab.sessions.first(where: { $0.id == paneID }) else {
            return .success()
        }
        guard !pane.runsInZmx else { return .failure("Close a Claude or terminal pane by its session") }
        if let denied = await refusalUnlessControlled(tab, by: peer) { return denied }
        pane.endSession()
        return .success()
    }

    /// A peer's `end` naming a tab (ADR 0034), when every running pane names the asker: if each one's origin does too the tab ends and goes
    /// to Recent; else every pane is released and the host's cards go live. Nothing is released unless all can be.
    private func hostEndTab(_ request: PeerRequest, by peer: String) async -> PeerReply {
        guard let id = request.tab.flatMap(UUID.init(uuidString:)) else { return .failure("Not a Varnick tab id") }
        // A tab already gone is nothing to end.
        guard let tab = tabs.first(where: { $0.id == id && $0.host == nil }) else { return .success() }
        let panes = tab.sessions.filter(\.runsInZmx)
        let names = panes.map { Zmx.sessionName($0.id) }
        let labels = await Task.detached { names.map { Zmx.labels(of: $0) } }.value
        let labelled = zip(panes, labels).compactMap { pane, labels in labels.map { (pane, $0) } }
        guard !labelled.isEmpty, Self.allName(peer, in: labelled.map(\.1)) else {
            return .failure("That tab isn't controlled by the machine that asked to end it")
        }
        if labelled.allSatisfy({ Zmx.sameID(Zmx.origin(in: $0.1), peer) }) {
            tab.onClosing()
            for pane in tab.sessions { pane.endSession() }
            return .success()
        }
        var refused = 0
        for (pane, _) in labelled {
            let name = Zmx.sessionName(pane.id)
            if await Task.detached(operation: { Zmx.release(name) }).value {
                paneTakenOver(pane)
                pane.goLiveAfterRelease()
            } else { refused += 1 }
        }
        guard refused == 0 else { return .failure("zmx wouldn't release \(refused) of the tab's panes") }
        var reply = PeerReply.success()
        reply.released = true
        return reply
    }

    /// A peer's `done` (ADR 0045). An open tab is closed as its Done closes it and the reply waits until it has left `tabs` and is saved, so the
    /// asker's next listing can't show it running; an ended tab moves into Completed, and with `mark` false a closed tab's mark comes off.
    func hostDone(_ request: PeerRequest) async -> PeerReply {
        guard let id = request.tab.flatMap(UUID.init(uuidString:)) else { return .failure("Not a Varnick tab id") }
        let mark = request.mark ?? true
        let here = PeerIdentity.name ?? "this Mac"
        let inCompleted = completed.contains { $0.id == id && $0.host == nil }
        if let tab = tabs.first(where: { $0.id == id && $0.host == nil }) {
            // An open tab carries no mark: a clear has nothing to take off it.
            if mark {
                guard !tab.claudeSessions.isEmpty else { return .failure("That tab has no Claude session to mark done") }
                // A session's `tab_done` on a tab opened here (option 07 of `sessions-cant-start-sessions-in-other-projects`): the asking Mac read the turns and the control a moment ago,
                // and either can have changed while the request travelled, so both are read again here, right before the tab closes.
                if request.unlessBusy == true, let asker = request.by {
                    let controls = await runningLabels(of: tab).map { Zmx.control(in: $0) }
                    if let refusal = TabDone.hostRefusal(controls: controls, asker: asker, turns: tab.claudeSessions.map { $0.turn?.turn }) {
                        return .failure(refusal.words(machine: here))
                    }
                }
                beginDone(of: tab)
                tab.close(.askedByPeer)
                guard await closed(tab: id, within: 6) else {
                    return .failure("\(here) hasn't closed that tab's panes yet: it is still closing, and may be gone when you look again")
                }
            }
        } else if let record = ended.first(where: { $0.id == id && $0.host == nil }) ?? recent.first(where: { $0.id == id && $0.host == nil }) {
            if mark && !inCompleted { addCompleted(record) }
        } else if !inCompleted {
            return .failure("That tab isn't on \(here)")
        }
        // Taken off a tab that has ended since: it leaves Completed, and stays in Recent.
        if !mark { completed.removeAll { $0.id == id && $0.host == nil } }
        saveSessions()
        if boardShows { board.refresh() }
        return .success()
    }

    /// Whether tab `id` has left `tabs` (and so been saved, in `sessionExited`) within `seconds`; a pane that asks, or asks zmx first, ends later than it is asked to.
    private func closed(tab id: UUID, within seconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while tabs.contains(where: { $0.id == id }) {
            guard Date() < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    /// A peer's and the Phone page's `projects`. The walk takes seconds, so the list of the last scan answers, its last use read again, and
    /// the folders are walked again behind it: a repo cloned since shows at the next ask. With no scan of these folders yet, the ask waits for one.
    func hostProjects() async -> PeerReply {
        scanProjects(Settings.shared.projectFolders)
        // Asked again after each wait, since the folders may have changed under it; the old folders' list never answers.
        while projectsRoots != Settings.shared.projectFolders {
            scanProjects(Settings.shared.projectFolders)
            await projectScan?.value
        }
        let kept = projects
        let listed = await Task.detached(priority: .userInitiated) { PeerProject.listing(of: Project.stillThere(kept)) }.value
        var reply = PeerReply.success()
        reply.projects = listed
        return reply
    }

    /// A peer's `apps`: the custom apps this Mac can run from `folder` (Home when it names none), each with the key its own picker gives it.
    func hostApps(folder: String?) async -> PeerReply {
        let folder = folder ?? HomeFolder.path
        let found = await Task.detached(priority: .userInitiated) { CustomApp.available(from: folder) }.value
        let keys = CustomApp.assignKeys(taken: PaneKind.builtIns.compactMap(\.key), to: found)
        var reply = PeerReply.success()
        reply.folder = folder
        reply.apps = zip(found, keys).map { PeerApp(folder: $0.folderName, name: $0.name, icon: $0.icon, key: $1) }
        return reply
    }

    /// A peer's `agents`: those of `folder`, or of Home when it names none.
    func hostAgents(folder: String?) async -> PeerReply {
        let folder = folder ?? HomeFolder.path
        let found = await Task.detached(priority: .userInitiated) { Agent.available(in: folder) }.value
        var reply = PeerReply.success()
        reply.folder = folder
        reply.agents = found.map { PeerAgent(name: $0.name, description: $0.description, project: $0.project) }
        return reply
    }
}
