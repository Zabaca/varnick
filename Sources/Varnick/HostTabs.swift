import SwiftUI
import VarnickPeer

// Another machine's tab shown here whole, in its host's layout (ADR 0034). The host keeps the tab; this Mac's tab is a view of it, saved with its
// host and brought up to date from the host's `tabs` listing every few seconds while it shows. Only the machine in control of a tab changes its
// layout, and each change it makes here is sent to the host (`start` with the tab for a split, `arrange` for a divider or a name, `end` for a
// pane or the tab).

extension LauncherModel {
    // MARK: Opening

    /// A pane of a host's listed tab as a session here: a card for Claude and terminal, text read from the host for a file, a page at an
    /// outside address loaded here, a page or an app on the host's localhost loaded through its port proxy once the host lists the address
    /// (ADR 0035), and a card saying where the rest run (`SessionRecord.staysOnHost`).
    func hostPane(_ pane: PeerPane, on peer: String) -> ClaudeSession? {
        guard let id = UUID(uuidString: pane.id), let kind = pane.kind else { return nil }
        var record = SessionRecord(id: id, prompt: "", title: pane.title, directory: pane.folder, startedAt: Date(), lastUsed: Date())
        record.host = peer
        record.hostTitleIsPrompt = pane.titleIsPrompt
        switch kind {
        case .claude:
            record.agent = pane.agent
            record.conversation = pane.conversation
        case .terminal: record.shell = true
        case .web: record.url = pane.url ?? ""
        case .app:
            record.app = pane.app
            record.url = pane.url ?? ""
            record.appPort = pane.port
        case .file: record.file = pane.file
        case .transcript: record.liveTranscript = true
        }
        let proxy = trustedProxy(of: pane, on: peer)
        record.proxy = proxy.address
        record.proxyNote = proxy.note
        if let address = proxy.address { record.url = address }
        let share = trustedShare(of: pane, on: peer)
        record.share = share.address
        record.shareNote = share.note
        let session = makeSession(record, resuming: false, query: "")
        session.opensOnCard = kind.runsInZmx
        session.opensUnavailable = kind.runsInZmx && pane.running != true
        session.unavailableNote = pane.note
        return session
    }

    /// The proxied address a listing gives a pane, if it names the host's own proxy (`PeerProxyAddress.accepts`): a host's listing doesn't get to
    /// send this Mac's web view anywhere else. Else the note, which says so.
    private func trustedProxy(of pane: PeerPane, on host: String) -> (address: String?, note: String?) {
        guard let address = pane.proxy else { return (nil, pane.proxyNote) }
        let peerAddress = PeerManager.shared.peers.first { $0.id == host }?.address ?? ""
        TailnetNodes.shared.refreshIfStale()
        if PeerProxyAddress.accepts(address, forPeer: peerAddress, in: TailnetNodes.shared.nodes) { return (address, nil) }
        // Until the tailnet has been read once the address can't be told from another's.
        return (nil, TailnetNodes.shared.nodes.isEmpty ? "Checking the address \(PeerManager.shared.name(of: host)) listed…"
                : "The address \(PeerManager.shared.name(of: host)) listed isn't one of its own.")
    }

    /// Where a listing says a web pane at an outside address is shared (ADR 0064), if it names that pane on the host itself (`PeerProxyAddress.acceptsShare`);
    /// else why it can't be shown. Both nil for every other pane, and for a headless host's, which has no page to share: this Mac loads those itself.
    private func trustedShare(of pane: PeerPane, on host: String) -> (address: String?, note: String?) {
        guard pane.kind == .web, !PeerPane.isLocalAddress(pane.url ?? ""), let peer = PeerManager.shared.peers.first(where: { $0.id == host }),
              peer.info?.headless != true else { return (nil, nil) }
        let name = PeerManager.shared.name(of: host)
        guard let address = pane.share else { return (nil, pane.shareNote.map { "\(name): \($0)" } ?? "\(name) runs an older Varnick, which can't share its pages.") }
        TailnetNodes.shared.refreshIfStale()
        if PeerProxyAddress.acceptsShare(address, pane: pane.id, forPeer: peer.address, in: TailnetNodes.shared.nodes) { return (address, nil) }
        return (nil, TailnetNodes.shared.nodes.isEmpty ? "Checking the address \(name) listed…" : "The address \(name) listed isn't one of its own.")
    }

    /// A listing's layout with the panes this build can show: one it can't is left out, and one the layout has no place for goes beside the last.
    private func hostLayout(_ listing: PeerTab, known: Set<String>) -> PeerLayout? {
        let layout = listing.layout.pruned(keeping: known) ?? PeerLayout.evenRow(known.sorted())
        return layout?.addingMissing(listing.panes.map(\.id).filter(known.contains))
    }

    /// The tab a paired Mac lists, open here in the host's layout and not shown, in `surface` (the window the launcher was brought up for: `searchTarget`) else by `landingWindow`.
    /// One already open here under its id is brought up to date instead.
    @discardableResult
    func openHostTab(_ listing: PeerTab, on peer: Peer, in surface: TabSurface? = nil) -> ClaudeTab? {
        guard let id = UUID(uuidString: listing.tab) else { return nil }
        if let open = tabs.first(where: { $0.id == id && $0.host == peer.id }) {
            applyHostTab(listing, to: open, on: peer, sentAt: Date())
            return open
        }
        var sessions: [String: ClaudeSession] = [:]
        for pane in listing.panes {
            if let session = hostPane(pane, on: peer.id) { sessions[pane.id] = session }
        }
        guard let layout = hostLayout(listing, known: Set(sessions.keys)), let root = PaneNode.build(layout, sessions: sessions) else { return nil }
        // Rows the session list had for its Claude panes are gone at once, before the next listing says they are open here.
        dropPeerRows(Set(listing.panes.compactMap(\.session)), on: peer.id)
        let tab = addTab(root, focused: root.leaves.first { $0.runsInZmx }, name: listing.name, id: id, show: false, in: surface)
        tab.inControl = Zmx.sameID(listing.control, PeerIdentity.id)
        tab.showsFiles = listing.showsFiles == true
        return tab
    }

    /// ↩ on a paired Mac's tab in the session list: it opens here whole, on its cards, and shows.
    func openPeerTab(_ tab: PeerOpenTab) {
        guard openHostTab(tab.listing, on: tab.peer, in: searchTarget) != nil else { return }
        showTab(tab.id)
    }

    /// ↩ on a board card of a paired Mac's tab that no tab here shows, with `pane` focused when it is one of the tab's.
    func openPeerTab(_ id: UUID, focusing pane: UUID? = nil) {
        guard let tab = boardPeerTabs.first(where: { $0.id == id }) else { return showTab(id, focusing: pane) }
        guard openHostTab(tab.listing, on: tab.peer, in: searchTarget) != nil else { return }
        showTab(id, focusing: pane)
    }

    /// ↩ on a session open on a paired Mac: its tab opens whole, with the session focused.
    func openPeerSession(_ row: PeerOpenRow) {
        claudeError = nil
        let pane = row.paneID
        if let pane, let tab = tabs.first(where: { tab in tab.sessions.contains { $0.id == pane } }) {
            activate(tab)
            tab.sessions.first { $0.id == pane }.map(tab.focus)
            return
        }
        guard let listing = peerTabs[row.peer.id]?.first(where: { $0.panes.contains { $0.session == row.info.session } }),
              let tab = openHostTab(listing, on: row.peer, in: searchTarget) else { return }
        showTab(tab.id, focusing: pane)
    }

    /// The user picked a conversation whose tab on a paired Mac was restored there and hasn't started ("Resumes when opened"): that tab opens
    /// here and its pane starts there, as Start on its card does. The Mac refuses a `resume` of it, which would be a second claude on one
    /// transcript. False when no listed tab holds it. Not for a headless host, which resumes a conversation whose session is gone.
    func wakePeerTab(holding conversation: String, on host: String) -> Bool {
        guard let peer = PeerManager.shared.peers.first(where: { Zmx.sameID($0.id, host) }), peer.info?.headless != true else { return false }
        for listing in peerTabs[peer.id] ?? [] {
            guard let asleep = listing.panes.first(where: {
                $0.kind == .claude && $0.running != true && ($0.conversation ?? $0.id).lowercased() == conversation.lowercased()
            }), let id = UUID(uuidString: asleep.id), let tab = openHostTab(listing, on: peer, in: searchTarget) else { continue }
            tab.sessions.first { $0.id == id }?.wakesOnHost = true
            showTab(tab.id, focusing: id)
            return true
        }
        return false
    }

    // MARK: Following the host

    /// A listing of `host`'s tabs came in, asked at `sentAt`: every tab here that shows one of them is brought up to date, and a tab here that
    /// the host no longer lists loses the panes that only the host's listing keeps open.
    func applyHostTabs(_ found: [PeerTab], on host: String, sentAt: Date) {
        guard let peer = PeerManager.shared.peers.first(where: { $0.id == host }) else { return }
        let shown = tabs.filter { $0.host == host && closing[$0.id] == nil }
        // The panes the host moved to another tab leave their old tab here first and join the new one with it, so no pane is in two tabs here at any moment.
        var follow = followMovedPanes(in: shown, found: found, sentAt: sentAt)
        for tab in shown where tabs.contains(where: { $0 === tab }) {
            if let listing = found.first(where: { UUID(uuidString: $0.tab) == tab.id }) {
                let arriving = follow.adopted[tab.id] ?? [:]
                follow.adopted[tab.id] = nil
                applyHostTab(listing, to: tab, on: peer, sentAt: sentAt, adopting: arriving, departed: follow.departed[tab.id] ?? [])
                // A pane the listing found no place for in its new tab is closed, not left in no tab.
                follow.closes += arriving.values.filter { !tab.contains($0) }
            } else {
                hostTabGone(tab, sentAt: sentAt)
            }
        }
        // Closed only now that every tab is rebuilt: a pane still in a tab's tree is that tab's last pane to its exit handler, which would take the tab with it.
        for pane in follow.adopted.values.flatMap(\.values) + follow.closes {
            if tabs.contains(where: { $0.contains(pane) }) {
                NSLog("Varnick: pane \(pane.id.uuidString.lowercased()) moved on its host is still in a tab here and was left open")
            } else {
                pane.hostRemoved()
            }
        }
    }

    /// The panes a host moved between its tabs (`PaneMove.hostMoves`): each leaves its tab here for the other's when that is open here, as the same session, else it is in `closes`.
    /// A tab left with nothing, once arrivals are counted, goes; a tab still waiting for its host id, one with a change of this Mac's own waiting (`layoutAskPredatesChange`) and a
    /// destination in either state are left for the next listing. `departed` is a tab's panes still in its tree for want of another pane to take their place.
    private func followMovedPanes(in shown: [ClaudeTab], found: [PeerTab], sentAt: Date) -> (adopted: [UUID: [String: ClaudeSession]], departed: [UUID: Set<String>], closes: [ClaudeSession]) {
        let current = shown.filter { !$0.awaitsHostTab && !layoutAskPredatesChange($0.id, sentAt) }
        func key(_ tab: ClaudeTab) -> String { tab.id.uuidString.lowercased() }
        let open = current.map { (tab: key($0), panes: $0.sessions.filter(\.runsInZmx).map { $0.id.uuidString.lowercased() }) }
        let moves = PaneMove.hostMoves(open: open, listed: found.map { listing in (tab: listing.tab, panes: listing.panes.map { (id: $0.id, running: $0.running == true) }) })
        var applied: [(move: PaneMove.HostMove, from: ClaudeTab, session: ClaudeSession, to: ClaudeTab?)] = []
        for move in moves {
            guard let from = current.first(where: { key($0) == move.from.lowercased() }),
                  let session = from.sessions.first(where: { $0.id.uuidString.lowercased() == move.pane.lowercased() }) else { continue }
            let to = shown.first { key($0) == move.to.lowercased() }
            // Open here but not to be believed yet: the next listing moves it.
            if let to, !current.contains(where: { $0 === to }) { continue }
            applied.append((move, from, session, to))
        }
        let emptied = Set(PaneMove.hostEmptied(open: current.map { tab in (tab: key(tab), panes: tab.sessions.filter(\.runsInZmx).map { $0.id.uuidString.lowercased() },
                                                                           others: tab.sessions.filter { !$0.runsInZmx && !$0.isHereOnly }.count) },
                                               moves: applied.map(\.move)))
        var adopted: [UUID: [String: ClaudeSession]] = [:]
        var departed: [UUID: Set<String>] = [:]
        // Closed by the caller once no tab holds them, so the exit handler finds no tab and a closed card leaves no ended card or Recent entry.
        var closes: [ClaudeSession] = []
        for item in applied {
            if !item.from.remove(item.session, focusing: false) { departed[item.from.id, default: []].insert(item.move.pane.lowercased()) }
            if let to = item.to { adopted[to.id, default: [:]][item.move.pane.lowercased()] = item.session } else { closes.append(item.session) }
        }
        for tab in current where emptied.contains(key(tab)) { dropMovedOutTab(tab) }
        return (adopted, departed, closes)
    }

    /// Whether a listing asked at `sentAt` can't know of this Mac's own latest change to the tab: one is still waiting on the host, or the
    /// listing was asked before the last finished.
    private func layoutAskPredatesChange(_ id: UUID, _ sentAt: Date) -> Bool {
        (layoutPending[id] ?? 0) > 0 || layoutActedAt[id].map { sentAt <= $0 } ?? false
    }

    /// A change to the tab is on its way to the host; no listing is believed until `endLayoutChange`.
    func beginLayoutChange(of id: UUID) {
        layoutPending[id, default: 0] += 1
    }

    func endLayoutChange(of id: UUID) {
        let left = (layoutPending[id] ?? 1) - 1
        layoutPending[id] = left > 0 ? left : nil
        layoutActedAt[id] = Date()
    }

    /// The host's word on one tab: who is in control, its name, the panes it has and how they are laid out. A listing asked before this Mac's
    /// own change to the tab (a split, a take over, a divider) changes none of that.
    /// `adopting` is the panes the host moved into this tab from another of its tabs here (`followMovedPanes`): they join as the same sessions, in the place the listing gives them.
    /// `departed` is the panes it moved out that are still in the tree: they are left out of the rebuilt one.
    private func applyHostTab(_ listing: PeerTab, to tab: ClaudeTab, on peer: Peer, sentAt: Date, adopting: [String: ClaudeSession] = [:], departed: Set<String> = []) {
        let stale = layoutAskPredatesChange(tab.id, sentAt)
        var changed = false
        var sessions = tab.sessionsByID.merging(adopting) { first, _ in first }
        for id in departed { sessions[id] = nil }
        // A terminal's folder moves as its shell changes directory there.
        for pane in listing.panes {
            guard let session = sessions[pane.id] else { continue }
            if pane.kind == .terminal, session.updateHostFolder(pane.folder) { changed = true }
            if pane.kind?.runsInZmx == true, pane.running == true { session.hostSaysRunning() }
            if pane.kind == .web || pane.kind == .app {
                // The share first: the proxy's address or reason counts only for a pane that isn't shared.
                let share = trustedShare(of: pane, on: peer.id)
                if session.applyHostShare(share.address, note: share.note, at: pane.url) { changed = true }
                let proxy = trustedProxy(of: pane, on: peer.id)
                if session.applyHostProxy(proxy.address, note: proxy.note) { changed = true }
            }
        }
        guard !stale else { return saveIfChanged(changed) }
        tab.inControl = Zmx.sameID(listing.control, PeerIdentity.id)
        // The file tree is the host's: shown as a column when the host shows it, and only then.
        if tab.showsFiles != (listing.showsFiles == true) {
            tab.showsFiles = listing.showsFiles == true
            changed = true
        }
        if tab.name != listing.name {
            tab.name = listing.name
            changed = true
        }
        let listed = Set(listing.panes.map(\.id))
        var rebuilt = !adopting.isEmpty || !departed.isEmpty
        // A pane only the listing keeps open (a page, a file, an app, the Transcript) closes with the host's. A Claude or terminal pane finds out by
        // itself when its session ends there.
        for (id, session) in sessions where !listed.contains(id) && !session.runsInZmx && !session.isHereOnly {
            session.hostRemoved()
            sessions[id] = nil
            rebuilt = true
        }
        guard tabs.contains(where: { $0 === tab }) else { return saveIfChanged(true) }
        for pane in listing.panes where sessions[pane.id] == nil {
            // A pane another tab here still holds (its own listing can't be believed yet, so it hasn't moved) is filled in once it has, never made twice.
            if tabs.contains(where: { $0 !== tab && $0.sessionsByID[pane.id] != nil }) { continue }
            if let session = hostPane(pane, on: peer.id) {
                sessions[pane.id] = session
                rebuilt = true
            }
        }
        // A pane the host has closed but whose session hasn't ended here yet stays where it is, and doesn't count as a change of shape.
        // This Mac's here-only panes are no part of the shape compared, and keep their places in a rebuilt one.
        let here = tab.hereOnlyOpeners
        if let wanted = hostLayout(listing, known: Set(sessions.keys.filter { here[$0] == nil })),
           rebuilt || tab.root.layout.peerLayout.pruned(keeping: Set(wanted.panes)).map({ !$0.sameShape(as: wanted) }) ?? true {
            tab.rearrange(to: wanted.grafting(here, from: tab.root.layout.idLayout), using: sessions)
            changed = true
        }
        saveIfChanged(changed)
    }

    private func saveIfChanged(_ changed: Bool) {
        if changed { saveSessions() }
    }

    /// Ends a tab's here-only panes as its host's last pane leaves it: left alone they would be a tab of this Mac's. Each is out of the tree before it ends, where it can be,
    /// so its exit finds no tab.
    func closeHereOnlyPanes(of tab: ClaudeTab) {
        for pane in tab.hereOnlyPanes {
            _ = tab.remove(pane, focusing: false)
            pane.hostRemoved()
        }
    }

    /// The host answered and doesn't list the tab: it is closed there. Panes that only the listing keeps open close; Claude and terminal panes
    /// find out by themselves.
    private func hostTabGone(_ tab: ClaudeTab, sentAt: Date) {
        guard !layoutAskPredatesChange(tab.id, sentAt) else { return }
        for session in tab.sessions where !session.runsInZmx { session.hostRemoved() }
    }

    /// Asks the host of each tab on screen for its tabs, when it is another machine's: about every 5 s while it shows, and as it is shown. A tab on screen is
    /// any visible tab window's (`isShownInVisibleWindow`), one ask a host.
    func followShownHostTab() async {
        let onScreen = surfaces.compactMap(\.shown).filter { $0.host != nil && isShownInVisibleWindow($0) }
        var hosts: [String] = []
        for host in onScreen.compactMap(\.host) where !hosts.contains(host) { hosts.append(host) }
        for host in hosts {
            let sentAt = Date()
            guard let found = await PeerManager.shared.tabs(on: host) else { continue }
            updatePeerTabs(found, for: host, sentAt: sentAt)
            // The host's tree is read again with the tab's listing, since Claude edits files there while it shows.
            for tab in onScreen where tab.host == host && tab.showsFiles {
                tab.files.refreshRemote(tab.focused.record.directory, RemoteTree(host: host, tab: tab.id))
            }
        }
    }

    // MARK: Changing the layout from here

    /// Why this Mac can't change the tab's layout (split, move a divider, rename), or nil when it can: only the machine in control of a tab
    /// does. On the host that is locked while a card shows another machine in control; elsewhere, a tab with nothing to take is the host's.
    func layoutLockReason(of tab: ClaudeTab) -> String? {
        guard let host = tab.host else { return tab.sessions.contains(where: \.isHeldElsewhere) ? "Take over to change this tab." : nil }
        if movingOnHost.contains(tab.id) { return "A move of a pane of this tab is on its way to \(PeerManager.shared.name(of: host)): wait for it." }
        if tab.inControl { return nil }
        return tab.sessions.contains(where: \.runsInZmx) ? "Take over to change this tab." : "Only \(PeerManager.shared.name(of: host)) changes this tab."
    }

    /// Why a pane can't be closed alone: closing is the layout lock on another machine's tab. On the host a card asks first, which ends it.
    func closeLockReason(of tab: ClaudeTab) -> String? {
        tab.host == nil ? nil : layoutLockReason(of: tab)
    }

    /// A divider moved, the tab renamed or its tree asked shown (`files`) or hidden here, in control of it: the host takes them, checking the
    /// layout holds the same panes. `showing` is told when the host won't; else only the log is.
    func arrangeOnHost(_ tab: ClaudeTab, showing pane: ClaudeSession? = nil, files: Bool? = nil) {
        guard let host = tab.host, tab.inControl else { return }
        // The host takes a layout of its own panes only.
        let known = Set(tab.sessions.filter { !$0.isHereOnly }.map { $0.id.uuidString.lowercased() })
        guard let layout = tab.root.layout.peerLayout.pruned(keeping: known) else { return }
        let id = tab.id, name = tab.name, wanted = files ?? tab.showsFiles
        beginLayoutChange(of: id)
        Task { [weak self] in
            let refusal = await PeerManager.shared.arrange(tab: id, layout: layout, name: name, showsFiles: wanted, on: host)
            guard let self else { return }
            // The tree shows here once the host has taken it, not before.
            if refusal == nil, let files { self.setFiles(files, in: tab) }
            self.endLayoutChange(of: id)
            if let refusal {
                NSLog("Varnick: \(PeerManager.shared.name(of: host)) wouldn't arrange tab \(id.uuidString.lowercased()): \(refusal)")
                pane?.showRefusal(refusal)
            }
        }
    }

    /// A split of another machine's tab, in control of it: the host starts the new pane beside the split one. Claude and terminals attach; a page
    /// (at `address`) or an app of the host's runs there and loads here through its port proxy (ADR 0035).
    func splitOnHost(_ tab: ClaudeTab, _ axis: SplitAxis, kind: PaneKind, address: String? = nil) {
        let target = tab.focused
        guard let host = tab.host else { return }
        if let reason = layoutLockReason(of: tab) { return target.showRefusal(reason) }
        let hostName = PeerManager.shared.name(of: host)
        let id = UUID()
        var ask = PeerStart(id: id.uuidString.lowercased(), prompt: "", skipPermissions: kind == .claude ? Settings.shared.skipPermissions : nil,
                              kind: kind == .terminal ? .terminal : nil)
        var pageURL: String?
        switch kind {
        case .claude, .terminal: break
        case .web:
            guard let address, let url = ClaudeSession.httpURL(from: address) else {
                return target.showRefusal("Pick Browser in the split picker and give an http or https address: it opens on \(hostName).")
            }
            pageURL = url.absoluteString
            ask.kind = .web
            ask.url = pageURL
        case .hostApp(let app):
            ask.kind = .app
            ask.app = app.folder
        case .app:
            return target.showRefusal("An app of this Mac runs here: open \(hostName)'s own from the split picker's tiles for its tab.")
        }
        let start = ask
        // The pane the host splits: with a window a page opened here focused, the one behind it.
        let beside = tab.hostKnown(target)
        askHost(toStart: start, in: tab, beside: target, axis: axis) { [self] reply in
            // The pane may be in the tab already (a listing believed meanwhile); a tab or a pane closed meanwhile has nowhere to put it.
            guard tabs.contains(where: { $0 === tab }), tab.contains(beside), !tab.sessions.contains(where: { $0.id == id }) else { return }
            var record = SessionRecord(id: id, prompt: "", title: "", directory: reply.folder ?? beside.record.directory,
                                       startedAt: Date(), lastUsed: Date())
            record.host = host
            record.shell = kind == .terminal ? true : nil
            record.skipPermissions = start.skipPermissions
            // A page loads from where it is (or waits on its card, if it is at the host's localhost); an app waits on its card for its address.
            if case .web = kind { record.url = pageURL }
            if case .hostApp(let app) = kind {
                record.app = app.folder
                record.url = ""
            }
            // It attaches with take: the host labelled it for this Mac as it made it.
            let session = makeSession(record, resuming: false, query: "")
            tab.add(session, beside: beside, axis)
            tab.focus(session)
            saveSessions()
        }
    }

    /// `start` for another machine's tab, in control of it: the host adds the pane (a split beside `target` along `axis`, or a file where its tree
    /// puts it). A refusal shows in `target`; `added` runs on success, and the listing is asked for at once.
    func askHost(toStart start: PeerStart, in tab: ClaudeTab, beside target: ClaudeSession, axis: SplitAxis? = nil,
                 added: @escaping (PeerReply) -> Void = { _ in }) {
        guard let host = tab.host else { return }
        var request = PeerRequest(.start)
        request.by = PeerIdentity.id
        request.start = start
        let tabID = tab.id
        request.tab = tabID.uuidString.lowercased()
        request.pane = tab.hostKnown(target).id.uuidString.lowercased()
        request.axis = axis?.rawValue
        beginLayoutChange(of: tabID)
        Task { [weak self] in
            let result = await PeerManager.shared.send(request, to: host, timeout: 40)
            guard let self else { return }
            switch result {
            case .failure(let refusal):
                target.showRefusal(refusal.message)
                self.endLayoutChange(of: tabID)
            case .success(let reply):
                added(reply)
                self.endLayoutChange(of: tabID)
                await self.followShownHostTab()
            }
        }
    }
}

/// What a pane of another machine's tab shows when it stays on that machine: a card that says so, with the address there when it has one.
struct RemotePaneCard: View {
    @ObservedObject var session: ClaudeSession
    /// A click focuses the pane: the mouse monitor only knows terminal, web and file views.
    let onClick: () -> Void

    var body: some View {
        if let note = session.remoteNote {
            VStack(spacing: 8) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text(note.title).font(.system(size: 13, weight: .semibold))
                Text(note.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let address = note.address, !address.isEmpty {
                    Text(address)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if session.record.shareNote != nil, session.record.ownCopy != true, session.record.host != nil, session.record.url?.isEmpty == false,
                   !session.isApp, !PeerPane.isLocalAddress(session.record.url ?? "") {
                    Button("Use my own copy") { session.useOwnCopyWithoutShare() }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: NSColor(white: 0.1, alpha: 1)))
            .overlay(alignment: .topTrailing) {
                CloseButton(help: CloseButton.paneHelp) { session.endByHand() }.padding(6)
            }
            // Drawn as in the dark appearance, the × included, as `AppExitedView` is.
            .environment(\.colorScheme, .dark)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded(onClick))
        }
    }
}
