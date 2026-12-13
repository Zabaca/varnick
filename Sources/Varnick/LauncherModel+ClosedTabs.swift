import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Marking and reopening the tabs that ended or completed.
extension LauncherModel {
    /// Done on a paired Mac's open tab that has no tab here (ADR 0045): its host closes it, whoever controls or started it, and the card goes
    /// into Completed flagged as the host's mark. A host that refuses, or can't be reached, leaves the card where it was, saying why.
    func markPeerDone(_ id: UUID) {
        guard let tab = boardPeerTabs.first(where: { $0.id == id }), var record = record(of: tab) else { return }
        if case .inFlight = hostAsk[id] { return }
        let host = tab.peer.id
        record.hostHoldsDone = true
        Task { [weak self] in
            guard let self, await self.askHostDone(id, on: host) else { return }
            self.addCompleted(record)
            self.saveSessions()
        }
    }

    /// Done on an ended card: Completed, with no question, since there is nothing left to end.
    func markEndedDone(_ id: UUID) {
        guard let record = ended.first(where: { $0.id == id }) else { return }
        addDone(record)
        saveSessions()
    }

    /// ↩ on an ended card: the tab comes back whole (`reopen`), and the card goes at once.
    func openEnded(_ id: UUID) {
        guard let record = ended.first(where: { $0.id == id }) else { return }
        ended.removeAll { $0.id == id }
        reopen(record, keepOnFailure: true)
        saveSessions()
    }

    /// ↩ on a Completed card: the tab comes back whole, here or on its Mac (`reopen`), and out of Completed.
    func openCompleted(_ id: UUID) {
        guard var record = completed.first(where: { $0.id == id }) else { return }
        completed.removeAll { $0.id == id }
        record.completedAt = nil
        if let host = record.host {
            // The mark comes off at the host when it holds one or the tab is open there, or the next Recent it sends would put the tab
            // back in Completed here.
            noteActed(on: id)
            if record.hostHoldsDone == true || listedTabIDs(on: host).contains(id) { sendDone(id, on: host, mark: false) }
        }
        record.hostHoldsDone = nil
        reopen(record, keepOnFailure: true)
        saveSessions()
    }

    /// A closed tab comes back whole under its id, as the launch restores tabs; a pane that wouldn't restore, or whose conversation is open
    /// elsewhere here, is left out, and with none left the tab holding that conversation is shown. A paired Mac's comes back there.
    func reopen(_ record: TabRecord, keepOnFailure: Bool = false) {
        claudeError = nil
        if let host = record.host { return reopenOnPeer(record, on: host, keepOnFailure: keepOnFailure) }
        let held = openHere
        // A reopened tab is the user's: a session that opened it with `tab_open` cannot mark it Done again.
        guard let layout = record.layout.droppingForeignMarks().pruned({ $0.restorable && !($0.isClaude && held.contains($0.conversationID)) }) else {
            if let holder = tabs.first(where: { tab in
                tab.claudeSessions.contains { pane in record.claudeRecords.contains { $0.conversationID == pane.record.conversationID } }
            }) { activate(holder) }
            return
        }
        let root = node(layout)
        let tab = makeTab(root, id: record.id, focused: root.leaves.first { $0.id == record.focused }, name: record.name,
                          history: record.history ?? [])
        tab.showsFiles = record.showsFiles ?? false
        // Where a new tab shown lands (`addTab`): the window the launcher was brought up for, else by the landing rule (`landingWindow`).
        tab.windowID = landingWindow(wanted: searchTarget).id
        searchTarget = nil
        tabs.append(tab)
        activate(tab)
        saveSessions()
    }

    /// A paired Mac's tab: open there, it opens here whole; closed there, the host reopens it whole in its layout, its Claude panes resumed and
    /// its terminals fresh, labelled for this Mac (`reopen`, ADR 0034), and it opens here when the host has it.
    private func reopenOnPeer(_ record: TabRecord, on host: String, keepOnFailure: Bool) {
        guard let peer = PeerManager.shared.peers.first(where: { $0.id == host }) else { return }
        // The window the launcher was brought up for, as it is now: the reply may come after the launcher has closed (a window gone by then lands the tab by `landingWindow`).
        let target = searchTarget
        if let listing = peerTabs[host]?.first(where: { UUID(uuidString: $0.tab) == record.id }) {
            if openHostTab(listing, on: peer, in: target) != nil { showTab(record.id) }
            return
        }
        if case .inFlight = hostAsk[record.id] { return }
        hostAsk[record.id] = .inFlight("Reopening on \(peer.name)…")
        let id = record.id
        Task { [weak self] in
            let result = await PeerManager.shared.reopen(tab: id, on: host)
            guard let self else { return }
            switch result {
            case .failure(let refusal):
                // A card the user opened from Completed or Stopped is not lost: it goes back to Stopped, saying why.
                if keepOnFailure {
                    Self.put(record, first: &self.ended)
                    self.saveSessions()
                }
                await self.showFailure("Couldn't reopen on \(peer.name): \(refusal.message)", of: id, for: 10)
            case .success(let reply):
                let opened = reply.tab.flatMap(UUID.init(uuidString:)) ?? id
                let sentAt = Date()
                let found = await PeerManager.shared.tabs(on: host)
                if let found { self.updatePeerTabs(found, for: host, sentAt: sentAt) }
                self.hostAsk[id] = nil
                if let listing = self.peerTabs[host]?.first(where: { UUID(uuidString: $0.tab) == opened }), self.openHostTab(listing, on: peer, in: target) != nil {
                    self.showTab(opened)
                }
            }
        }
    }

    /// The Mac a Completed tab still runs on, when it is open there.
    func stillOpenOn(_ record: TabRecord) -> String? {
        guard let host = record.host, listedTabIDs(on: host).contains(record.id) else { return nil }
        return PeerManager.shared.name(of: host)
    }
}
