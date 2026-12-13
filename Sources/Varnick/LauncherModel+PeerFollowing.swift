import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Following sessions on peers.
extension LauncherModel {
    /// Keeps a follow of each host running every few seconds for as long as a pane here is on it, each on a timer of its own, and the shown
    /// tab's listing alongside; stops what has nothing to ask about. Called on every save, which is every change to the tabs. A host's follow
    /// is also the status request that carries this Mac's presence (`PresenceReader`), so one host that is slow or unreachable must not delay
    /// the others' reports past the page server's 20 s: no round waits on every host.
    func updatePeerFollowing() {
        let hosts = Set(tabs.flatMap(\.sessions).filter { $0.isClaude && $0.isOnPeer }.compactMap(\.record.host))
        for (host, task) in hostFollowTasks where !hosts.contains(host) {
            task.cancel()
            hostFollowTasks[host] = nil
        }
        for host in hosts where hostFollowTasks[host] == nil {
            hostFollowTasks[host] = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.peerFollowInterval))
                    guard !Task.isCancelled, let self else { return }
                    await self.followPeerSessions(on: host)
                }
            }
        }
        guard tabs.flatMap(\.sessions).contains(where: { $0.isOnPeer }) else {
            peerFollowTask?.cancel()
            peerFollowTask = nil
            return
        }
        guard peerFollowTask == nil else { return }
        peerFollowTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.peerFollowInterval))
                guard !Task.isCancelled, let self else { return }
                await self.followShownHostTab()
            }
        }
    }

    /// Asks every host that has a pane of this Mac's now (the panel came up), each on its own.
    func followPeerSessionsNow() {
        let hosts = Set(tabs.flatMap(\.sessions).filter { $0.isClaude && $0.isOnPeer }.compactMap(\.record.host))
        for host in hosts { Task { await followPeerSessions(on: host) } }
    }

    /// Asks one host, for every pane this Mac has on it, which conversation the session is on and what it is called there, and saves what
    /// changed: the hook that follows /clear and /resume writes its file on the host, so this is how the Mac in control learns of them. The SSH
    /// call runs off the main actor; a host that doesn't answer changes nothing. Not while the last ask of the same host is still waiting.
    private func followPeerSessions(on host: String) async {
        guard !followingHosts.contains(host) else { return }
        followingHosts.insert(host)
        defer { followingHosts.remove(host) }
        // The request names at most 50 sessions (`PeerRelay.status`).
        let names = claudePanes(on: host).filter(\.isOnPeer).prefix(50).map { Zmx.sessionName($0.id) }
        guard !names.isEmpty else { return }
        let found = await PeerManager.shared.sessionStatuses(names, on: host)
        guard !Task.isCancelled else { return }
        // A host that doesn't answer leaves its panes' turns unknown rather than stale.
        guard let found else {
            for pane in claudePanes(on: host) { pane.clearHostTurn() }
            return
        }
        var changed = false
        // The panes as they are now: one may have closed or moved while the host answered.
        for pane in claudePanes(on: host) {
            if let status = found[Zmx.sessionName(pane.id)], pane.follow(status) { changed = true }
        }
        if changed { saveSessions() }
    }

    private func claudePanes(on host: String) -> [ClaudeSession] {
        tabs.flatMap(\.sessions).filter { $0.isClaude && $0.record.host == host }
    }

    /// Takes in the tabs a peer said are open on it (nil: nothing, or it didn't answer).
    func updatePeerTabs(_ found: [PeerTab]?, for id: String, sentAt: Date = Date()) {
        // An answer to an ask sent before the one already taken in is older news, whichever came back first.
        if found != nil, let taken = peerOpenSessionsSentAt[id], sentAt < taken { return }
        // The lists read the host's tabs less the runs nobody opened; this Mac's views of its own runs read them whole.
        let listed = listingWithoutRuns(found, for: id)
        if peerTabs[id] != listed { peerTabs[id] = listed }
        updatePeerOpenSessions(listed?.flatMap(\.openSessions), for: id, sentAt: sentAt)
        if let found {
            applyHostTabs(found, on: id, sentAt: sentAt)
            adoptHostRuns(found, on: id)
        }
    }

    /// The session list drops a paired Mac's rows for sessions that were just opened here, before the next listing says so.
    func dropPeerRows(_ sessions: Set<String>, on host: String) {
        peerOpenSessions[host]?.removeAll { sessions.contains($0.session) }
    }

    /// Takes in what a peer said is open on it (nil: nothing, or it didn't answer). Rows arriving
    /// above the highlight would otherwise move it onto another session, so it follows its row.
    private func updatePeerOpenSessions(_ found: [PeerOpenSession]?, for id: String, sentAt: Date = Date()) {
        let highlighted = sessionRowID(at: sessionSelection)
        peerOpenSessionsSentAt[id] = found == nil ? nil : sentAt
        peerOpenSessions[id] = found
        peerOpenSessionsAnsweredAt[id] = found == nil ? nil : Date()
        if let found {
            let followed = followHostTabs(found, on: id)
            if takeInListingMarks(found, on: id, sentAt: sentAt) || followed { saveSessions() }
            remember(found, on: id)
            endRememberedTabs(on: id)
            // The close reaches that Mac's Recent a moment after its session goes, so a Mac that just stopped listing
            // one is asked again alone, with each answer while the minute lasts (every 5 s while the board shows).
            if hasUnresolvedSessions(on: id), peerRecentTasks[id] == nil { refreshPeerRecent(only: [id]) }
        }
        if boardShows { board.refresh() }
        sessionSelection = highlighted.flatMap(sessionRowIndex(of:)) ?? min(sessionSelection, max(0, sessionListCount - 1))
        loadProjectsForRows()
    }
}
