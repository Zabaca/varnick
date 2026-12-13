import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Asking the paired Macs for their open tabs and recent tabs.
extension LauncherModel {
    /// The panel came up: each reachable paired Mac is asked what is open on it, off the main actor.
    /// A Mac that doesn't answer loses its rows. (A card's live screen follows its view being shown, not this.)
    func panelDidShow() {
        startSummaryTicker()
        refreshPeerOpenSessions()
        refreshPeerRecent()
        loadProjectsForRows()
        followPeerSessionsNow()
        if overlayBoard { board.appear() }
        if showingResources { resources.appear() }
        settingsResources.panelDidShow()
    }

    /// `minInterval` skips the ask when one started that recently: the list shows again whenever a
    /// session ends or the user goes back to search, and each ask is an ssh call to every peer.
    func refreshPeerOpenSessions(minInterval: TimeInterval = 0) {
        guard Date().timeIntervalSince(peerOpenSessionsAskedAt) >= minInterval else { return }
        let sentAt = Date()
        peerOpenSessionsAskedAt = sentAt
        let peers = PeerManager.shared.peers.filter { PeerManager.shared.status[$0.id] == .answered }
        // A Mac that isn't asked (it stopped answering, or was never reached) shows nothing.
        let asked = Set(peers.map(\.id))
        for id in peerOpenSessions.keys where !asked.contains(id) { updatePeerTabs(nil, for: id) }
        // With the board showing a silent Mac is dropped after `boardAskTimeout`, not the usual 15 s.
        let timeout: TimeInterval? = boardShows ? Self.boardAskTimeout : nil
        peerOpenSessionsGeneration += 1
        let generation = peerOpenSessionsGeneration
        peerOpenSessionsRunning = true
        peerOpenSessionsPending = asked
        peerOpenSessionsTask?.cancel()
        peerOpenSessionsTask = Task { [weak self] in
            await withTaskGroup(of: (String, [PeerTab]?).self) { group in
                for peer in peers { group.addTask { (peer.id, await PeerManager.shared.tabs(on: peer.id, timeout: timeout)) } }
                for await (id, found) in group {
                    guard !Task.isCancelled, let self else { return }
                    self.peerOpenSessionsPending.remove(id)
                    if found == nil { self.peerOpenSessionsFailed.insert(id) } else { self.peerOpenSessionsFailed.remove(id) }
                    self.updatePeerTabs(found, for: id, sentAt: sentAt)
                }
            }
            // A newer ask replaced this one (and cancelled it): the newer one says when it is done.
            if generation == self?.peerOpenSessionsGeneration { self?.peerOpenSessionsRunning = false }
        }
    }

    /// For a session that asks (`board_read`, a `send` that cannot find its pane): the paired Macs' open tabs are asked first unless they were asked within
    /// `maxAge`, so the answer does not depend on what the panel last showed. An ask that is out is joined, never doubled; the ask is the panel's own
    /// (`refreshPeerOpenSessions`), so a Mac that answers is taken in as it is there. Waits at most `PeerListRefresh.wait` and answers with the names of the
    /// machines that were not reached (not answering, not heard from in time, or failed); a late answer still lands in the lists. Nothing runs in the
    /// background: a call that finds the lists current asks nothing.
    func bringPeerListsUpToDate(maxAge: TimeInterval = PeerListRefresh.maxAge) async -> [String] {
        guard !PeerManager.shared.peers.isEmpty else { return [] }
        let plan = PeerListRefresh.plan(now: Date(), askedAt: peerOpenSessionsAskedAt, running: peerOpenSessionsRunning, maxAge: maxAge)
        if plan == .ask { refreshPeerOpenSessions() }
        if plan != .held {
            // The flag, not the task: an ask replaced by a newer one is followed to the newer. Checks local state every 0.1 s, never a machine.
            let deadline = Date().addingTimeInterval(PeerListRefresh.wait)
            while peerOpenSessionsRunning, Date() < deadline, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        }
        let machines = PeerManager.shared.peers.map { PeerListRefresh.Machine(id: $0.id, name: $0.name, answering: PeerManager.shared.status[$0.id] == .answered) }
        return PeerListRefresh.unreached(machines: machines, pending: peerOpenSessionsPending, failed: peerOpenSessionsFailed)
    }

    /// While the board shows, on opening and on each tick: the paired Macs' open sessions, every 5 s.
    /// A pane on a peer already follows its host every 5 s, so the board needs no faster refresh.
    func refreshPeersForBoard() { refreshPeerOpenSessions(minInterval: Self.peerFollowInterval) }

    /// Each reachable paired Mac's Recent, off the main actor. One that doesn't answer keeps what it
    /// last sent: its sessions are still there to resume once it is back.
    func refreshPeerRecent(minInterval: TimeInterval = 0, only hosts: Set<String>? = nil) {
        if hosts == nil {
            guard Date().timeIntervalSince(peerRecentAskedAt) >= minInterval else { return }
            peerRecentAskedAt = Date()
        }
        for peer in PeerManager.shared.peers where PeerManager.shared.status[peer.id] == .answered && hosts?.contains(peer.id) != false {
            let id = peer.id, sentAt = Date()
            peerRecentTasks[id]?.cancel()
            peerRecentTasks[id] = Task { [weak self] in
                let found = await PeerManager.shared.recentTabs(on: id)
                guard !Task.isCancelled, let self else { return }
                self.peerRecentTasks[id] = nil
                self.takeInPeerRecent(found, from: id, sentAt: sentAt)
            }
        }
    }

    /// The board opening asks every Mac that answers for its Recent, at most every 5 s: it is where an end
    /// on a paired Mac is found.
    func refreshPeerRecentForBoard() { refreshPeerRecent(minInterval: Self.peerFollowInterval) }

    private func takeInPeerRecent(_ found: [PeerRecentTab]?, from id: String, sentAt: Date) {
        guard let found else { return }
        peerRecentSentAt[id] = sentAt
        if found != peerRecent[id] {
            // Rows arriving above the highlight would move it onto another session, so it follows its row.
            let highlighted = sessionRowID(at: sessionSelection)
            peerRecent[id] = found
            loadProjectsForRows()
            sessionSelection = highlighted.flatMap(sessionRowIndex(of:)) ?? min(sessionSelection, max(0, sessionListCount - 1))
        }
        if takeInRecentMarks(found, from: id, sentAt: sentAt) {
            saveSessions()
            if boardShows { board.refresh() }
        }
        endRememberedTabs(on: id)
    }
}
