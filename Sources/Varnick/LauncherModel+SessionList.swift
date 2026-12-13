import Carbon
import Combine
import VarnickPeer
import SwiftUI

// The session list under an empty prompt: recent tabs, and the open tabs of the paired Macs.
extension LauncherModel {
    /// Empty search lists open and recent sessions so they can be picked with ↑↓ and Return.
    var showsSessionList: Bool { query.isEmpty && !(shownTabs.isEmpty && allRecent.isEmpty && peerOpenRows.isEmpty) }

    var shownRecent: ArraySlice<TabRecord> { allRecent.prefix(Self.recentShown) }

    /// Rebuilds `allRecent` from this Mac's Recent and the paired Macs': newest first, one entry per tab under the host's id. A tab open
    /// here or on a peer, or whose Claude conversations are all open, isn't closed. Runs when its inputs change, and at every save.
    func rebuildRecent() {
        // A Mac that removed this one has nothing here: its prompts and sessions were copied while it listed this Mac.
        let peers = PeerManager.shared.peers.filter { PeerManager.shared.status[$0.id] != .removedThisMac }
        let open = openConversations
        let tabIDs = Set(tabs.map(\.id))
        let listed = listedTabIDs()
        // Recent's rule, and the ended cards': a tab open here or listed open by its host, or whose Claude conversations are all open in a
        // pane here or on a paired Mac, so a session resumed at its own Mac doesn't show live and closed both.
        let openAgain = { (record: TabRecord) in
            tabIDs.contains(record.id) || listed.contains(record.id) || record.claudeRecords.allSatisfy { open.contains($0.conversationID) }
        }
        let pairedIDs = Set(peers.map(\.id))
        let theirs = peers.flatMap { peer in (peerRecent[peer.id] ?? []).compactMap { tab(from: $0, on: peer.id) } }
        var seen: Set<UUID> = []
        let merged = (recent + theirs).enumerated().sorted { ($0.element.lastUsed, -$0.offset) > ($1.element.lastUsed, -$1.offset) }
            .map(\.element)
            .filter { !openAgain($0) && seen.insert($0.id).inserted }
        if merged != allRecent { allRecent = merged }
        if recent.contains(where: openAgain) { recent.removeAll(where: openAgain) }
        // Completed keeps a tab until it is open here again, by its id: a conversation of it resumed from search opens a tab of its own
        // and leaves the Completed one where it is.
        if completed.contains(where: { tabIDs.contains($0.id) }) { completed.removeAll { tabIDs.contains($0.id) } }
        if ended.contains(where: openAgain) { ended.removeAll(where: openAgain) }
        // A remembered tab is forgotten once a tab or a pane of it is open here (its close is this Mac's) or it is marked done, when
        // its Mac is no longer paired, and 30 days after it was last listed.
        let marked = Set(completed.map(\.id))
        let panes = Set(tabs.flatMap(\.sessions).map(\.id))
        let stale = Date().addingTimeInterval(-Self.rememberedLife)
        let forgotten = { (record: TabRecord) in
            tabIDs.contains(record.id) || record.records.contains { panes.contains($0.id) } || marked.contains(record.id)
                || !pairedIDs.contains(record.host ?? "") || record.lastUsed < stale
        }
        if remembered.contains(where: forgotten) { remembered.removeAll(where: forgotten) }
    }

    /// A session open on a paired Mac, as a row of the session list.
    struct PeerOpenRow: Identifiable {
        let peer: Peer
        let info: PeerOpenSession
        var id: String { peer.id + "|" + info.session }
        /// The id the session's pane has here once opened.
        var paneID: UUID? { Zmx.paneID(info.session) }

        /// The record of the pane it opens into, or of its mark in Completed: its Mac, folder, agent,
        /// conversation and title, with the pane's id so the two match.
        var record: SessionRecord? {
            guard let id = paneID else { return nil }
            var record = SessionRecord(id: id, prompt: "", title: info.title, directory: info.folder, startedAt: Date(), lastUsed: Date())
            record.agent = info.agent
            record.conversation = info.conversation
            record.host = peer.id
            return record
        }

        /// Who is in control there. A session with no label is its host's.
        @MainActor var controlNote: String {
            let controller = info.control == nil || Zmx.sameID(info.control, peer.id) ? peer.name : PeerManager.shared.name(of: info.control, reported: info.controlName)
            return Peer.controlledText(on: controller, attached: info.clients != 0)
        }
    }

    /// The paired Macs' open sessions, in the order of the list of peers, without those this Mac
    /// has a pane for (a session started here on that Mac is one of its tabs already).
    var peerOpenRows: [PeerOpenRow] {
        let open = Set(tabs.flatMap(\.sessions).map(\.id))
        return PeerManager.shared.peers.flatMap { peer in
            (peerOpenSessions[peer.id] ?? []).compactMap { info in
                guard let id = Zmx.paneID(info.session), !open.contains(id), !listingPredatesClose(of: id, on: peer.id) else { return nil }
                return PeerOpenRow(peer: peer, info: info)
            }
        }
    }

    /// A paired Mac's open tab that no tab here shows: its listed sessions, in the order the host gave them.
    struct PeerOpenTab: Identifiable {
        let peer: Peer
        let id: UUID
        /// The host's listing of the tab, whole (ADR 0034): what opening it makes.
        let listing: PeerTab
        /// Its running Claude panes. A tab of terminals and pages has none.
        let rows: [PeerOpenRow]
        /// The host's name for the tab; nil when it has none.
        var name: String? { listing.name }
        /// What a row calls it when it has no name: the first running Claude session's title, else the first pane's.
        var title: String { name ?? rows.first?.info.title ?? listing.panes.first?.title ?? "Tab" }
        /// The folder of the first Claude session, else of the first pane.
        var folder: String { rows.first?.info.folder ?? listing.panes.first?.folder ?? "" }
        var agent: String? { rows.first?.info.agent }
        /// What a single-session tab's row says in place of a count: who is in control of its first session, else how many panes it has.
        @MainActor var note: String {
            if let first = rows.first, rows.count == 1 { return first.controlNote }
            let panes = listing.panes.count
            return panes == 1 ? (listing.panes.first?.kind?.rawValue.capitalized ?? "1 pane") : "\(panes) panes"
        }
        /// What a list identifies the row by: two Macs could keep a tab under one id.
        var viewID: String { "peertab|" + peer.id + "|" + id.uuidString }

        /// How many of its sessions wait on the user mid-turn, and how many work, as its host last said.
        var waiting: Int { rows.filter { $0.info.turn?.mark != nil }.count }
        var working: Int { rows.filter { $0.info.turn?.isRunning == true }.count }
    }

    /// The paired Macs' tabs the board shows: those the session list shows (`peerListTabs`) that no tab here has the id of, less those marked
    /// done here or by their host (never a card, even once Completed's cap has dropped the mark).
    var boardPeerTabs: [PeerOpenTab] {
        let done = Set(completed.map(\.id)), mine = Set(tabs.map(\.id))
        return peerListTabs.filter { !$0.rows.isEmpty && !done.contains($0.id) && !mine.contains($0.id) }
    }

    /// The tab a paired Mac's listing puts a session in, as a record: its listed sessions side by side.
    func record(of tab: PeerOpenTab, completedAt: Date? = nil, hostHoldsDone: Bool? = nil, lastUsed: Date = Date()) -> TabRecord? {
        let sessions = tab.rows.compactMap(\.record)
        guard !sessions.isEmpty else { return nil }
        return TabRecord(id: tab.id, sessions: sessions, name: tab.name, completedAt: completedAt, hostHoldsDone: hostHoldsDone, lastUsed: lastUsed)
    }

    /// What the session list shows of the paired Macs' open sessions: one row per tab, under the Mac's name, in the order of the peers and of
    /// the host's listing. A session the host names no tab for is a tab of its own. Without those this Mac has a pane for (`peerOpenRows`).
    var peerListTabs: [PeerOpenTab] {
        let open = Set(tabs.flatMap(\.sessions).map(\.id))
        return PeerManager.shared.peers.flatMap { peer in
            (peerTabs[peer.id] ?? []).compactMap { listing -> PeerOpenTab? in
                guard let id = UUID(uuidString: listing.tab) else { return nil }
                // A tab with a pane open here is open here (a session started here on that Mac is one of its tabs).
                guard !listing.panes.contains(where: { pane in UUID(uuidString: pane.id).map(open.contains) == true }) else { return nil }
                // Nothing running there to open, only a Claude or terminal pane that is gone: a tab it can only start again, from its own pane.
                guard listing.panes.contains(where: { $0.kind?.runsInZmx != true || $0.running == true }) else { return nil }
                let running = listing.openSessions
                let rows = running.compactMap { info -> PeerOpenRow? in
                    guard let pane = Zmx.paneID(info.session), !listingPredatesClose(of: pane, on: peer.id) else { return nil }
                    return PeerOpenRow(peer: peer, info: info)
                }
                // Every Claude session of it was closed here since the listing was asked.
                guard running.isEmpty || !rows.isEmpty else { return nil }
                return PeerOpenTab(peer: peer, id: id, listing: listing, rows: rows)
            }
        }
    }

    /// The session list's rows, in order: this Mac's tabs, then the peers' open tabs, then
    /// Recent. Every index into it (`sessionSelection`, `move`, `openSelected`, the view) comes from
    /// these, so a section can't be miscounted in one place.
    var peerRowsStart: Int { shownTabs.count }

    var recentRowsStart: Int { shownTabs.count + peerListTabs.count }

    var sessionListCount: Int { recentRowsStart + shownRecent.count }

    /// Identifies a row of the session list across updates, so the highlight can follow it.
    func sessionRowID(at index: Int) -> String? {
        let peerTabs = peerListTabs, open = shownTabs
        if open.indices.contains(index) { return "tab|" + open[index].viewID.uuidString }
        if peerTabs.indices.contains(index - peerRowsStart) { return peerTabs[index - peerRowsStart].viewID }
        let recentIndex = index - recentRowsStart
        let shown = shownRecent
        return shown.indices.contains(recentIndex) ? "recent|" + shown[recentIndex].id.uuidString : nil
    }

    func sessionRowIndex(of id: String) -> Int? {
        (0..<sessionListCount).first { sessionRowID(at: $0) == id }
    }
}
