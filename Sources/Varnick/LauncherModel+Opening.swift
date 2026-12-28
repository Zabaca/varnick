import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Opening and resuming sessions and recent tabs, here or on a paired Mac.
extension LauncherModel {
    /// Resumes one conversation in a new one-pane tab, which holds it from then on (`noteHistories`). One on a paired Mac is resumed there
    /// (`resumeOnPeer`). Only for a conversation that belongs to no tab: otherwise opening it opens its tab (`openTab`).
    func resume(_ record: SessionRecord) {
        claudeError = nil
        if let host = record.host { return resumeOnPeer(conversation: record.conversationID, on: host, folder: record.directory,
                                                       title: record.title, agent: record.agent) }
        addTab(PaneNode(session: makeSession(record, resuming: true, query: "")), name: store.tabName(ofSession: record.conversationID))
    }

    /// Whether a closed tab is marked done, here (it is in Completed) or by its host.
    func isDone(_ tab: TabRecord) -> Bool {
        tab.completedAt != nil || completed.contains { $0.id == tab.id }
    }

    /// ↩ on a closed tab in Recent: it comes back whole, here or on its Mac (`reopen`), and leaves Recent and the ended cards. One still in
    /// Completed is reopened from there (`openCompleted`), and a paired Mac's mark on it comes off.
    func openRecent(_ tab: TabRecord) {
        recent.removeAll { $0.id == tab.id }
        if completed.contains(where: { $0.id == tab.id }) { return openCompleted(tab.id) }
        ended.removeAll { $0.id == tab.id }
        if let host = tab.host, tab.completedAt != nil {
            noteActed(on: tab.id)
            sendDone(tab.id, on: host, mark: false)
        }
        reopen(tab)
        saveSessions()
    }

    /// ↩ on an ended session of a paired Mac, from Recent or from search. If a pane here has the
    /// conversation, that pane is shown; if it is open on the Mac, it opens on the card
    /// (`openPeerSession`); if its tab there hasn't started since that Mac's Varnick restarted, that tab opens
    /// and starts (`wakePeerTab`); else the Mac's Varnick is asked to start `claude --resume` on it, in a
    /// pane here that shows what it answers (the card of any session being started there), and the
    /// user is in control. Always the user's own action: `ClaudeSession.resumesOnPeer` is what tells
    /// the pane to ask for it, and nothing that runs by itself sets it.
    /// `asked` is the second pass, once the Mac's tabs have been asked for.
    func resumeOnPeer(conversation: String, on host: String, folder: String, title: String, agent: String?, asked: Bool = false) {
        for tab in tabs {
            if let pane = tab.sessions.first(where: { $0.isClaude && $0.record.conversationID == conversation }) {
                activate(tab)
                return tab.focus(pane)
            }
        }
        if let row = peerOpenRows.first(where: { Zmx.sameID($0.peer.id, host) && Self.conversation(of: $0.info) == conversation }) {
            return openPeerSession(row)
        }
        if wakePeerTab(holding: conversation, on: host) { return }
        // No listing of that Mac yet (this Varnick just came up, or the last ask failed): only its listing tells of a tab there that hasn't
        // started, so it is asked once first. Never for a session's `find_open`, whose tab would come up after its checks, over what the user is doing.
        if !asked, !sessionIsChangingView, let peer = PeerManager.shared.peers.first(where: { Zmx.sameID($0.id, host) }), peer.info?.headless != true, peerTabs[peer.id] == nil {
            let target = searchTarget
            Task { [weak self] in
                let sentAt = Date()
                let found = await PeerManager.shared.tabs(on: peer.id, timeout: 4)
                guard let self else { return }
                if let found { self.updatePeerTabs(found, for: peer.id, sentAt: sentAt) }
                // The window the user picked from, unless the launcher has since come up over another.
                let restored = self.searchTarget == nil
                if restored { self.searchTarget = target }
                self.resumeOnPeer(conversation: conversation, on: host, folder: folder, title: title, agent: agent, asked: true)
                if restored { self.searchTarget = nil }
            }
            return
        }
        // A fresh id for the pane and its zmx session there, which have nothing to do with the old one.
        var record = SessionRecord(id: UUID(), prompt: "", title: title, directory: folder, startedAt: Date(), lastUsed: Date())
        record.agent = agent
        record.conversation = conversation
        record.host = host
        // A resume later passes it again, as a local one does; this Mac starts it, so this Mac's setting.
        record.skipPermissions = Settings.shared.skipPermissions
        // It is open again: out of the closed tabs the host listed, and a tab left with none is no longer closed.
        peerRecent[host] = peerRecent[host]?.compactMap { entry in
            var entry = entry
            entry.sessions.removeAll { $0.conversation == conversation }
            return entry.sessions.isEmpty ? nil : entry
        }
        let session = makeSession(record, resuming: true, query: "")
        session.resumesOnPeer = true
        addTab(PaneNode(session: session), awaitsHostTab: true).inControl = true
    }

    /// The conversation a session open on a peer is on: its own id until /clear or /resume moves it.
    static func conversation(of info: PeerOpenSession) -> String? {
        info.conversation ?? Zmx.paneID(info.session)?.uuidString.lowercased()
    }

    /// Conversations a pane on this Mac is on now.
    var openHere: Set<String> {
        Set(tabs.flatMap(\.sessions).filter(\.isClaude).map(\.record.conversationID))
    }

    /// Conversations a pane is on now, or a paired Mac has open, which a session row is marked open for.
    var openConversations: Set<String> {
        openHere.union(listedSessions().compactMap(Self.conversation(of:)))
    }

    /// ↩ on a match, a session or the row of its tab: the tab opens (`openTab`). A session no tab is known for is resumed in a new one-pane
    /// tab, which holds it from then on. Says what it did, for a session's `find_open` to report.
    @discardableResult
    func openMatch(_ result: SearchResult) -> FoundOpening {
        claudeError = nil
        if result.isTab {
            // The best match of the tab is the one to resume if the tab has gone.
            guard let tab = result.tab else { return .nothing }
            return openTab(tab, matching: bestMatch(of: result))
        } else if let tab = result.tab {
            return openTab(tab, matching: result)
        } else {
            return resumeSession(result)
        }
    }

    /// Where the session of a pane this Mac knows is, for an app's page (ADR 0062), found without showing anything: its open pane, else the closed tab of this Mac that
    /// held it, else the search row of the conversation the pane began with.
    struct PaneHome {
        var conversation: String
        var pane: ClaudeSession?
        var closed: TabRecord?
        var row: SearchResult?
        /// False for a pane here that views another machine's session.
        @MainActor var runsHere: Bool { pane?.record.host == nil }
    }

    /// Nil for a pane that is no Claude session of the user's (the voice session is none) or one Varnick no longer knows.
    func paneHome(_ id: UUID) -> PaneHome? {
        if let pane = tabs.lazy.flatMap(\.sessions).first(where: { $0.id == id }) {
            guard pane.isClaude, !pane.record.isVoice else { return nil }
            return PaneHome(conversation: pane.record.conversationID, pane: pane)
        }
        func held(_ tab: TabRecord) -> Bool { tab.host == nil && tab.claudeRecords.contains { $0.id == id && !$0.isVoice } }
        if let closed = completed.first(where: held) ?? ended.first(where: held) ?? allRecent.first(where: held),
           let record = closed.claudeRecords.first(where: { $0.id == id }) {
            return PaneHome(conversation: record.conversationID, closed: closed)
        }
        // The voice session is no tab of the user's, closed as open.
        guard !(completed + ended + allRecent).contains(where: { $0.records.contains { $0.id == id && $0.isVoice } }),
              let row = store.sessionRow(conversation: id.uuidString.lowercased()), row.host == nil else { return nil }
        return PaneHome(conversation: row.sessionID, row: row)
    }

    /// The Claude session of a pane of this Mac, for a click in an app's pane here (ADR 0062): its tab is shown if it is open, else the closed tab that held the pane is
    /// reopened whole, else the conversation the pane began with is opened as search opens it.
    func openSession(ofPane id: UUID) -> FoundOpening {
        guard let home = paneHome(id) else { return .nothing }
        if home.pane != nil {
            showPane(id)
            return .broughtUp
        }
        // The pane, or the one its conversation is on now: true only when it is on screen, since a reopened tab leaves out a pane that won't restore or is open elsewhere.
        func shown(_ conversation: String?) -> Bool {
            guard let pane = tabs.lazy.flatMap(\.claudeSessions).first(where: { $0.id == id || $0.record.conversationID == conversation }) else { return false }
            showPane(pane.id)
            return true
        }
        if let row = home.row {
            let how = openMatch(groupedByTab([row]).first { $0.isSession } ?? row)
            // A pane closed on its own is no longer in its tab, open or closed since: search would show that tab, and the user asked for the session.
            if how == .broughtUp || how == .reopened, !shown(row.sessionID) { return resumeSession(row) }
            return how
        }
        guard let closed = home.closed else { return .nothing }
        if shown(home.conversation) { return .broughtUp }
        if completed.contains(where: { $0.id == closed.id }) {
            openCompleted(closed.id)
        } else if ended.contains(where: { $0.id == closed.id }) {
            openEnded(closed.id)
        } else {
            openRecent(closed)
        }
        return shown(home.conversation) ? .reopened : .nothing
    }

    enum HostShow {
        case shown(AppShow.Shown)
        /// Not on screen, or not known to be: the line for the page.
        case not(String)
    }

    /// Brings up here a session of a paired Mac that its app's page asked for with a click made on this Mac (ADR 0062's amendment; the checks are
    /// `AppShowAccess`'s). Only that Mac's sessions, as its tab on the board opens: a pane here, else its open tab, else the closed tab that held it, which that
    /// Mac reopens, else its conversation resumed as search resumes it. A conversation with a pane here or open there is never resumed again. It answers within
    /// `AppShow.viewerWait`, and says it came up only when it did.
    func showSession(_ ask: PeerShowAsk, of host: String) async -> HostShow {
        guard let peer = PeerManager.shared.peers.first(where: { Zmx.sameID($0.id, host) }) else { return .not("That Mac isn't paired with this one. Nothing was opened.") }
        let deadline = Date().addingTimeInterval(AppShow.viewerWait)
        let conversation = ask.conversation.lowercased()
        func isWanted(_ id: String, _ on: String) -> Bool { Zmx.sameID(id, ask.session) || on.lowercased() == conversation }
        func here() -> ClaudeSession? {
            tabs.lazy.flatMap(\.claudeSessions).first { pane in
                pane.record.host.map { Zmx.sameID($0, peer.id) } == true && isWanted(pane.id.uuidString, pane.record.conversationID)
            }
        }
        // Shows the pane that is here for it, nil when none is. A pane can stand on a card for a session its Mac couldn't resume, or is still
        // resuming: that one is shown and not called brought up.
        func bringUp(_ shown: AppShow.Shown) async -> HostShow? {
            guard let first = here() else { return nil }
            showPane(first.id)
            while let pane = here() {
                switch pane.away {
                case .resumeFailed(let why): return .not("Its tab is on screen here, but \(peer.name) couldn't resume the session: \(why)")
                case .resuming:
                    if Date() > deadline { return .not("Its tab is on screen here, but \(peer.name) hasn't resumed the session yet.") }
                    try? await Task.sleep(for: .milliseconds(100))
                default: return .shown(shown)
                }
            }
            return .not("The session was closed here before it came up.")
        }
        if let done = await bringUp(.up) { return done }

        let sentAt = Date()
        guard let found = await PeerManager.shared.tabs(on: peer.id, timeout: 6) else {
            return .not("Varnick on this Mac couldn't read the tabs of \(peer.name). Nothing was opened.")
        }
        updatePeerTabs(found, for: peer.id, sentAt: sentAt)
        if let done = await bringUp(.up) { return done }
        if let listing = found.first(where: { tab in tab.panes.contains { $0.kind == .claude && isWanted($0.id, $0.conversation ?? $0.id) } }) {
            openHostTab(listing, on: peer)
            return await bringUp(.up) ?? .not("Its tab is open on \(peer.name), but the session couldn't be shown here.")
        }

        if let id = ask.closedTab.flatMap(UUID.init(uuidString:)) {
            let askedAt = Date()
            takeInPeerRecent(await PeerManager.shared.recentTabs(on: peer.id, timeout: 4), from: peer.id, sentAt: askedAt)
            func theirs(_ tab: TabRecord) -> Bool { tab.id == id && tab.host.map { Zmx.sameID($0, peer.id) } == true }
            var reopening = true
            if completed.contains(where: theirs) {
                openCompleted(id)
            } else if ended.contains(where: theirs) {
                openEnded(id)
            } else if let closed = allRecent.first(where: theirs) {
                openRecent(closed)
            } else {
                reopening = false
            }
            while reopening {
                if let done = await bringUp(.reopened) { return done }
                if case .failed(let why) = hostAsk[id] { return .not(why) }
                if hostAsk[id] == nil {
                    return .not(tabs.contains { $0.id == id } ? "Its tab was reopened, but the session isn't in it." : "Its tab couldn't be reopened on \(peer.name). Nothing was opened.")
                }
                if Date() > deadline { return .not("Reopening it is taking longer than usual: it may still come up here.") }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }

        guard let row = store.sessionRow(conversation: conversation), row.host.map({ Zmx.sameID($0, peer.id) }) == true else {
            return .not("Varnick on this Mac has no record of that session yet. Open it on \(peer.name), or try again in a minute. Nothing was opened.")
        }
        resumeOnPeer(conversation: row.sessionID, on: peer.id, folder: row.url, title: row.title, agent: store.agent(ofSession: row.sessionID, host: peer.id))
        while let pane = here() {
            // The pane asks the host as it shows, and drops the mark once the host has answered.
            if !pane.resumesOnPeer {
                if case .resumeFailed(let why) = pane.away { return .not("A tab opened here, but \(peer.name) couldn't resume the session: \(why)") }
                showPane(pane.id)
                return .shown(.resumed)
            }
            if Date() > deadline { return .not("A tab opened here, but \(peer.name) hasn't resumed the session yet.") }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return .not("The session couldn't be opened here.")
    }

    /// The tab that holds a match: shown if it is open here, opened as a paired Mac's if it is open there, else reopened from Completed,
    /// Recent or the ended cards. One with no record left resumes the matching session alone, in a new tab.
    private func openTab(_ ref: TabRef, matching result: SearchResult?) -> FoundOpening {
        if let tab = tabs.first(where: { $0.matches(ref) }) {
            activate(tab)
            if let result, let pane = tab.claudeSessions.first(where: { $0.record.conversationID.lowercased() == result.sessionID.lowercased() }) {
                tab.focus(pane)
            }
            return .broughtUp
        }
        if let host = ref.host, let open = peerListTabs.first(where: { $0.peer.id == host && $0.id == ref.id }) {
            // Listed for another pane of it (a page, a running session) while the one picked hasn't started.
            if let result, wakePeerTab(holding: result.sessionID, on: host) { return .resumedOnPeer }
            openPeerTab(open)
            return .openedOnCards
        }
        // An ended or Completed copy has the layout the tab closed with; a paired Mac's Recent entry has only what the host listed.
        if completed.contains(where: { $0.matches(ref) }) {
            openCompleted(ref.id)
            return .reopened
        }
        if ended.contains(where: { $0.matches(ref) }) {
            openEnded(ref.id)
            return .reopened
        }
        if let closed = allRecent.first(where: { $0.matches(ref) }) {
            openRecent(closed)
            return .reopened
        }
        if let result { return resumeSession(result) }
        return .nothing
    }

    /// A session no tab opens: switches to the pane that has it, else resumes it in a new tab from a record made from the search row (its
    /// url is the folder). One on a paired Mac is resumed there.
    private func resumeSession(_ result: SearchResult) -> FoundOpening {
        let id = result.sessionID
        for tab in tabs {
            if let pane = tab.sessions.first(where: { $0.isClaude && $0.record.conversationID == id }) {
                activate(tab)
                tab.focus(pane)
                return .broughtUp
            }
        }
        if let host = result.host {
            resumeOnPeer(conversation: id, on: host, folder: result.url, title: result.title,
                         agent: store.agent(ofSession: id, host: host))
            return .resumedOnPeer
        }
        var record = Self.newRecord(prompt: "", directory: result.url)
        record.title = result.title
        record.agent = store.agent(ofSession: id, directory: result.url)
        record.conversation = id
        // A run's conversation found in search keeps what a run has: its MCP server lists `notify` alone, and its permissions.
        applyRunFields(to: &record)
        resume(record)
        return .resumed
    }
}
