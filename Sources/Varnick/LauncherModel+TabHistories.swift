import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Tab histories (option 02 of work-is-tracked-by-session-not-tab).
extension LauncherModel {
    /// `conversation` in `tab`'s history, titled when there is a title. One new to the tab is claimed for it (`claim`) unless `claiming` is off.
    func hold(_ conversation: String, title: String?, folder: String, in tab: ClaudeTab, claiming: Bool = true) {
        guard let next = TabHistory.holding(tab.history, conversation, title: title, folder: folder) else { return }
        let isNew = !tab.history.contains { $0.conversation == conversation.lowercased() }
        tab.history = next
        if isNew, claiming { claim(conversation, for: tab.id) }
    }

    /// A conversation belongs to the latest tab that held it: it leaves the history of every other tab, open or closed.
    func claim(_ conversation: String, for tab: UUID) {
        for other in tabs where other.id != tab {
            if let next = TabHistory.releasing(other.history, conversation) { other.history = next }
        }
        func released(_ list: [TabRecord]) -> [TabRecord]? {
            var changed = false
            let next = list.map { held -> TabRecord in
                guard held.id != tab, let history = held.history, let rest = TabHistory.releasing(history, conversation) else { return held }
                var held = held
                held.history = rest
                changed = true
                return held
            }
            return changed ? next : nil
        }
        if let next = released(recent) { recent = next }
        if let next = released(ended) { ended = next }
        if let next = released(completed) { completed = next }
    }

    /// Claude's title of a conversation a pane has left is in its transcript, which is read away from the main thread. It lands in the history of
    /// the tab holding the conversation by then, open or closed, unless what is held there has changed since the read began: that is newer.
    func takeTranscriptTitle(of left: SessionRecord) {
        let id = left.conversationID.lowercased()
        let histories = tabs.map(\.history) + (recent + ended + completed).compactMap(\.history)
        let before = histories.joined().first { $0.conversation == id }?.title
        let began = ContinuousClock.now
        Task { [weak self] in
            let found = await left.transcriptTitle()
            NSLog("Varnick: title of a conversation a pane left %@ [%.2f s]", found == nil ? "not found" : "read", began.duration(to: .now).seconds)
            // A pane back on it under a /rename name has the newer one.
            guard let title = found, let self,
                  !tabs.flatMap(\.claudeSessions).contains(where: { $0.record.conversationID.lowercased() == id && $0.record.currentTitleRecord?.name != nil })
            else { return }
            var changed = false
            func retitled(_ history: [HeldConversation]) -> [HeldConversation]? {
                guard let next = TabHistory.retitling(history, id, from: before, to: title) else { return nil }
                changed = true
                return next
            }
            for tab in tabs { if let next = retitled(tab.history) { tab.history = next } }
            func records(_ list: [TabRecord]) -> [TabRecord]? {
                var any = false
                let next = list.map { record -> TabRecord in
                    guard let history = record.history.flatMap(retitled) else { return record }
                    var record = record
                    record.history = history
                    any = true
                    return record
                }
                return any ? next : nil
            }
            if let next = records(recent) { recent = next }
            if let next = records(ended) { ended = next }
            if let next = records(completed) { completed = next }
            if changed { saveSessions() }
        }
    }

    /// Every Claude pane here is on a conversation its tab holds. A pane just started, and a tab saved before histories, put theirs first;
    /// a tab on a paired Mac keeps none here, since its host does.
    func noteHistories() {
        for tab in tabs where tab.host == nil {
            for pane in tab.claudeSessions where !pane.isOnPeer {
                hold(pane.record.conversationID, title: pane.record.title, folder: pane.record.directory, in: tab)
            }
        }
    }

    /// A tab of this Mac that closed, first in Recent, which keeps the newest `SessionStore.recentLimit`. Only one a session of it can be resumed from.
    func addRecent(_ record: TabRecord) {
        guard record.resumable else { return }
        recent.removeAll { $0.id == record.id }
        recent.insert(record, at: 0)
        if recent.count > SessionStore.recentLimit { recent = Array(recent.prefix(SessionStore.recentLimit)) }
    }

    /// A tab closed without Done. A tab on a peer whose card its own check found gone may only have lost a Mac to a
    /// restart, which restores the session: it waits in `remembered` for that Mac's Recent.
    func addClosed(_ record: TabRecord, waitsForRecent: Bool) {
        if let host = record.host, waitsForRecent {
            remembered.removeAll { $0.id == record.id }
            remembered.append(record)
            watchRecent(of: host)
        } else {
            addEnded(record)
        }
    }

    /// A pane here closed: that Mac's cached listing of it is stale, and one asked before now can't know.
    func noteClosed(_ record: SessionRecord, on host: String) {
        let now = Date()
        closedHereAt = closedHereAt.filter { now.timeIntervalSince($0.value) < Self.closedHereLife }
        closedHereAt[record.id] = now
        peerOpenSessions[host]?.removeAll { Zmx.paneID($0.session) == record.id }
    }

    /// An ended card, added once the last pane is out of its tab and only from the exit handler, never with Done.
    private func addEnded(_ record: TabRecord) {
        Self.put(record, first: &ended)
        if boardShows { board.refresh() }
    }

    /// Called once the last pane is out of the tab, so the rebuild doesn't take it for an open one.
    func addCompleted(_ record: TabRecord) {
        ended.removeAll { $0.id == record.id }
        var done = record
        // A tab marked while it was open keeps its mark's date.
        done.completedAt = record.completedAt ?? Date()
        if done.host != nil { noteActed(on: done.id) }
        insertCompleted(done)
        if boardShows { board.refresh() }
    }

    /// A Done on another Mac's tab, once this Mac's Completed has it: its host is told, unless it marked it itself.
    func addDone(_ record: TabRecord) {
        addCompleted(record)
        if let host = record.host, record.hostHoldsDone != true { sendDone(record.id, on: host) }
    }

    /// Done on a tab (a board card, a pane's Done button or key): closes every pane as its × does, and the tab goes into Completed once
    /// its last pane has closed. Another machine's tab is closed by its host first (`markDoneOnHost`); `pane` is where a refusal is shown.
    func markDone(_ id: UUID, from pane: ClaudeSession? = nil) {
        guard let tab = tabs.first(where: { $0.id == id && !$0.claudeSessions.isEmpty }) else { return }
        if let host = tab.host { return markDoneOnHost(tab, host: host, from: pane) }
        beginDone(of: tab)
        tab.close()
    }

    /// The tab is closing as a Done. A close already under way (the tab's ×, a question waiting) keeps the tab as it was before it began.
    func beginDone(of tab: ClaudeTab, hostHoldsDone: Bool = false) {
        if closing[tab.id] != nil {
            closing[tab.id]?.done = true
            closing[tab.id]?.hostHoldsDone = hostHoldsDone
        } else {
            closing[tab.id] = ClosingTab(saved: tab.saved, done: true, hostHoldsDone: hostHoldsDone)
        }
    }

    /// Done on another machine's tab shown here (ADR 0045): its host closes it, then the copy here closes as a Done flagged as the host's mark.
    private func markDoneOnHost(_ tab: ClaudeTab, host: String, from pane: ClaudeSession?) {
        let id = tab.id
        if case .inFlight = hostAsk[id] { return }
        Task { [weak self] in
            guard let self, await self.askHostDone(id, on: host, from: pane) else { return }
            // The host's sessions went with the tab, so a pane here may have closed already: it waits for the host's Recent, which has the mark.
            guard let copy = self.tabs.first(where: { $0.id == id && $0.host == host }) else { return self.refreshPeerRecent(only: [host]) }
            self.beginDone(of: copy, hostHoldsDone: true)
            copy.close(.hostTookDone)
        }
    }

    /// A session's `tab_done` on a tab another machine hosts (option 07 of `sessions-cant-start-sessions-in-other-projects`): the host is asked to close it, refusing unless this Mac
    /// still controls every running pane and none is mid-turn, and the view here closes as a Done flagged as the host's mark when it answers. Nil once done, else the host's words.
    func markDoneOnHost(_ tab: ClaudeTab, host: String) async -> String? {
        let id = tab.id
        if case .inFlight = hostAsk[id] { return "A Done on that tab is already under way. Nothing was ended." }
        let name = PeerManager.shared.name(of: host)
        hostAsk[id] = .inFlight("Marking done on \(name)…")
        if boardShows { board.refresh() }
        noteActed(on: id)
        let refusal = await PeerManager.shared.done(tab: id, on: host, mark: true, unlessBusy: true)
        if refusal == nil { noteActed(on: id) }
        hostAsk[id] = nil
        if boardShows { board.refresh() }
        if let refusal { return refusal }
        // The host's sessions went with the tab, so a pane here may have closed already: it waits for the host's Recent, which has the mark.
        guard let copy = tabs.first(where: { $0.id == id && $0.host == host }) else {
            refreshPeerRecent(only: [host])
            return nil
        }
        beginDone(of: copy, hostHoldsDone: true)
        copy.close(.hostTookDone)
        return nil
    }

    /// Sends the host a Done for its tab and waits (ADR 0045); the card says so meanwhile and, when the host refuses, why (and over `pane`). Whether it took it.
    func askHostDone(_ id: UUID, on host: String, from pane: ClaudeSession? = nil) async -> Bool {
        let name = PeerManager.shared.name(of: host)
        hostAsk[id] = .inFlight("Marking done on \(name)…")
        if boardShows { board.refresh() }
        noteActed(on: id)
        let refusal = await PeerManager.shared.done(tab: id, on: host, mark: true)
        // Asked before the host answered, a listing can't know of the close.
        if refusal == nil { noteActed(on: id) }
        guard let refusal else {
            hostAsk[id] = nil
            if boardShows { board.refresh() }
            return true
        }
        let text = "Couldn't mark done on \(name): \(refusal)"
        pane?.showRefusal(text)
        await showFailure(text, of: id, for: 8)
        return false
    }

    /// Says why a request about tab `id` failed, on its row or card, for `seconds`, unless another request about the tab began meanwhile.
    func showFailure(_ text: String, of id: UUID, for seconds: Double) async {
        hostAsk[id] = .failed(text)
        if boardShows { board.refresh() }
        try? await Task.sleep(for: .seconds(seconds))
        if case .failed = hostAsk[id] {
            hostAsk[id] = nil
            if boardShows { board.refresh() }
        }
    }
}
