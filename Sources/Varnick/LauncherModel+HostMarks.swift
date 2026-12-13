import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Done marks from the hosts (ADR 0032).
extension LauncherModel {
    /// Whether a listing or Recent asked at `sentAt` was asked before this Mac's own Done or open of tab `id`, and so can't know of it.
    private func askPredatesAct(_ id: UUID, _ sentAt: Date) -> Bool {
        actedHereAt[id].map { sentAt <= $0 } ?? false
    }

    func noteActed(on id: UUID) {
        let now = Date()
        actedHereAt = actedHereAt.filter { now.timeIntervalSince($0.value) < Self.closedHereLife }
        actedHereAt[id] = now
    }

    /// `record` into Completed, newest mark first, keeping the newest `completedLimit`; one older than the 20th isn't added.
    /// Returns whether Completed changed.
    @discardableResult
    func insertCompleted(_ record: TabRecord) -> Bool {
        guard record.resumable else { return false }
        var list = completed.filter { $0.id != record.id }
        list.append(record)
        let ordered = list.enumerated().sorted {
            let (a, b) = ($0.element.completedAt ?? $0.element.lastUsed, $1.element.completedAt ?? $1.element.lastUsed)
            return a != b ? a > b : $0.offset < $1.offset
        }.map(\.element)
        let next = Array(ordered.prefix(SessionStore.completedLimit))
        guard next != completed else { return false }
        completed = next
        return true
    }

    /// `record` first in `list`: one entry per tab id, so a tab is never in a list twice.
    static func put(_ record: TabRecord, first list: inout [TabRecord]) {
        guard record.resumable else { return }
        list.removeAll { $0.id == record.id }
        list.insert(record, at: 0)
    }

    /// What one paired Mac's marks may change here: its peer, and the tabs and panes open here.
    private struct HostMarks {
        let host: String
        let peer: Peer
        let tabs: Set<UUID>
        let panes: Set<UUID>
    }

    private func hostMarks(from host: String) -> HostMarks? {
        guard let peer = PeerManager.shared.peers.first(where: { $0.id == host }), PeerManager.shared.status[host] != .removedThisMac else { return nil }
        return HostMarks(host: host, peer: peer, tabs: Set(tabs.map(\.id)), panes: Set(tabs.flatMap(\.sessions).map(\.id)))
    }

    /// One tab its host marks, with no tab or pane of its sessions (`sessions`) here: flagged if Completed has it, else added there,
    /// dated by the host. An ended or remembered card of it goes only once Completed took the mark. Returns whether anything changed.
    private func takeInHostMark(_ id: UUID, sessions: [UUID], at date: Date, _ marks: HostMarks, build: (TabRecord?) -> TabRecord?) -> Bool {
        guard !marks.tabs.contains(id), !sessions.contains(where: marks.panes.contains) else { return false }
        let card = ended.first { $0.id == id } ?? remembered.first { $0.id == id && $0.host == marks.host }
        var changed = false
        if let at = completed.firstIndex(where: { $0.id == id }) {
            if completed[at].hostHoldsDone != true {
                completed[at].hostHoldsDone = true
                changed = true
            }
        } else {
            guard var record = build(card) else { return false }
            record.completedAt = date
            record.hostHoldsDone = true
            guard insertCompleted(record) else { return false }
            changed = true
        }
        if card != nil {
            ended.removeAll { $0.id == id }
            remembered.removeAll { $0.id == id }
            changed = true
        }
        return changed
    }

    /// A tab here on `host` takes the id the host's listing gives its first listed Claude pane's tab (a tab saved before ids were shared,
    /// a session from a multi-pane host tab), unless it is closing or another tab has that id. Returns whether one changed.
    func followHostTabs(_ found: [PeerOpenSession], on host: String) -> Bool {
        var changed = false
        for tab in tabs where tab.host == host && closing[tab.id] == nil {
            let listed = tab.claudeSessions.lazy.compactMap { pane in found.first { $0.session == Zmx.sessionName(pane.id) }?.tabID }.first
            guard let id = listed, id != tab.id, !tabs.contains(where: { $0.id == id }) else { continue }
            tab.take(id)
            changed = true
        }
        return changed
    }

    /// What a paired Mac's `tabs` answer says of the marks this Mac flagged as its host's: a tab it lists open carries none (ADR 0045), so one it was
    /// reopened or marked before protocol 33 leaves Completed here, and that is how a reopen on the host reaches this Mac. Returns whether anything
    /// changed, so an answer that changes nothing saves nothing.
    func takeInListingMarks(_ found: [PeerOpenSession], on host: String, sentAt: Date) -> Bool {
        guard hostMarks(from: host) != nil else { return false }
        var changed = false
        for id in Set(found.compactMap(\.tabID)) where !askPredatesAct(id, sentAt) {
            let before = completed.count
            completed.removeAll { $0.host == host && $0.hostHoldsDone == true && $0.id == id }
            changed = changed || completed.count != before
        }
        return changed
    }

    /// A session in a paired Mac's Recent as the session record it stands for.
    private func session(from entry: PeerRecentSession, on host: String) -> SessionRecord? {
        guard let id = entry.session.flatMap(Zmx.paneID) ?? UUID(uuidString: entry.conversation) else { return nil }
        let last = Date(timeIntervalSince1970: TimeInterval(entry.last))
        var record = SessionRecord(id: id, prompt: "", title: entry.title, directory: entry.folder, startedAt: last, lastUsed: last)
        record.agent = entry.agent
        record.host = host
        record.conversation = record.conversation(reportedAs: entry.conversation)
        return record
    }

    /// A closed tab in a paired Mac's Recent as the tab it stands for: its sessions side by side under the host's id, in this Mac's own
    /// layout until option 03. Nil when none of its sessions can be made into a record.
    func tab(from entry: PeerRecentTab, on host: String) -> TabRecord? {
        let sessions = entry.sessions.compactMap { session(from: $0, on: host) }
        guard let id = entry.tabID, !sessions.isEmpty else { return nil }
        return TabRecord(id: id, sessions: sessions, name: entry.name, completedAt: entry.done.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                         hostHoldsDone: entry.done == nil ? nil : true, lastUsed: Date(timeIntervalSince1970: TimeInterval(entry.last)))
    }

    /// `tab` with each of its sessions that `sessions` has updated from it: what the host says of them now.
    private static func updating(_ tab: TabRecord, from sessions: [SessionRecord]) -> TabRecord {
        var record = tab
        record.layout = tab.layout.mapping { held in
            guard let new = sessions.first(where: { $0.id == held.id }) else { return }
            if !new.title.isEmpty { held.title = new.title }
            held.directory = new.directory
            held.agent = new.agent
            held.conversation = new.conversation
            held.host = new.host
        }
        return record
    }

    /// What a paired Mac's Recent says of its marks. An entry without one changes nothing, so a mark the host's cap or age dropped stays here.
    func takeInRecentMarks(_ found: [PeerRecentTab], from host: String, sentAt: Date) -> Bool {
        guard let marks = hostMarks(from: host) else { return false }
        var changed = false
        for entry in found {
            guard let done = entry.done, let id = entry.tabID, !askPredatesAct(id, sentAt) else { continue }
            let sessions = entry.sessions.compactMap { session(from: $0, on: host) }
            let last = sessions.map(\.lastUsed).max() ?? Date()
            changed = takeInHostMark(id, sessions: sessions.map(\.id), at: Date(timeIntervalSince1970: TimeInterval(done)), marks, build: { card in
                if let card { return Self.updating(card, from: sessions) }
                return sessions.isEmpty ? nil : TabRecord(id: id, sessions: sessions, name: entry.name, lastUsed: last)
            }) || changed
        }
        return changed
    }

    /// The note a Completed card carries: where the tab still runs, and that the Done is this Mac's only.
    func completedNote(for record: TabRecord) -> String? {
        var parts: [String] = []
        if let mac = stillOpenOn(record) { parts.append("Still open on " + mac) }
        if let asking = hostAsk[record.id] { parts.append(asking.text) }
        if record.host != nil, record.hostHoldsDone != true, !pendingDone.contains(record.id) { parts.append("Done on this Mac only") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Tells a closed tab's host this Mac marked it done, or with `mark` false opened it again. A mark the host takes is flagged here;
    /// a failure leaves it this Mac's only, and nothing sends it again. Done on an open tab is `markDoneOnHost`, which waits for the host.
    func sendDone(_ id: UUID, on host: String, mark: Bool = true) {
        if mark { pendingDone.insert(id) }
        noteActed(on: id)
        Task { [weak self] in
            let taken = await PeerManager.shared.done(tab: id, on: host, mark: mark) == nil
            guard let self else { return }
            self.pendingDone.remove(id)
            // Asked before the host answered, a listing can't know of the mark or the clear.
            if taken { self.noteActed(on: id) }
            if mark, taken, let at = self.completed.firstIndex(where: { $0.id == id }) {
                self.completed[at].hostHoldsDone = true
                self.saveSessions()
            }
            if self.boardShows { self.board.refresh() }
        }
    }

    /// Remembers what a Mac's answer lists that the board would show: a tab no tab here has the id of, not in Completed, not closed
    /// here since the ask. Saves only when something but the date changed, or the saved date is `rememberedResaveAfter` old.
    func remember(_ found: [PeerOpenSession], on host: String) {
        guard let peer = PeerManager.shared.peers.first(where: { $0.id == host }) else { return }
        let mine = Set(tabs.map(\.id)), panes = Set(tabs.flatMap(\.sessions).map(\.id))
        let marked = Set(completed.map(\.id))
        var changed = false
        var order: [UUID] = [], grouped: [UUID: [PeerOpenSession]] = [:]
        for info in found {
            guard let id = info.tabID else { continue }
            if grouped[id] == nil { order.append(id) }
            grouped[id, default: []].append(info)
        }
        for id in order {
            guard let infos = grouped[id], !mine.contains(id), !marked.contains(id) else { continue }
            // A session with a pane here belongs to the tab it is in, whatever tab id its host lists it under (an older host's resume made one each).
            let sessions = infos.compactMap { PeerOpenRow(peer: peer, info: $0).record }
                .filter { !panes.contains($0.id) && !listingPredatesClose(of: $0.id, on: host) }
            guard !sessions.isEmpty else { continue }
            let new = TabRecord(id: id, sessions: sessions, name: infos.compactMap(\.tabName).first, lastUsed: Date())
            if let at = remembered.firstIndex(where: { $0.id == id }) {
                let old = remembered[at]
                changed = changed || Self.listedDiffers(old, new)
                    || new.lastUsed.timeIntervalSince(rememberedSaved[id] ?? .distantPast) > Self.rememberedResaveAfter
                remembered[at] = new
            } else {
                remembered.append(new)
                changed = true
            }
        }
        if changed { saveSessions() }
    }

    /// Whether two listings of a tab differ in anything but the time they were made: a listing makes its records anew each time, so
    /// comparing the records whole would save at every ask.
    private static func listedDiffers(_ old: TabRecord, _ new: TabRecord) -> Bool {
        func key(_ tab: TabRecord) -> [[String]] {
            tab.records.map { [$0.id.uuidString, $0.host ?? "", $0.title, $0.directory, $0.agent ?? "", $0.conversation ?? ""] }
        }
        return old.name != new.name || key(old) != key(new)
    }

    /// Makes an ended card of a remembered tab of `host` once its latest listing succeeded without it and its
    /// Recent, asked after the tab was last listed, has an entry naming it. A silent Mac ends nothing.
    func endRememberedTabs(on host: String) {
        guard peerOpenSessions[host] != nil, peerOpenSessionsAnsweredAt[host] != nil,
              let asked = peerRecentSentAt[host], let entries = peerRecent[host] else { return }
        let mine = Set(tabs.map(\.id))
        var changed = false
        for old in remembered where old.host == host && asked > old.lastUsed && !isListed(old, on: host) && !mine.contains(old.id) {
            let sessions = Set(old.records.map { Zmx.sessionName($0.id) })
            let named = entries.filter { $0.tabID == old.id || $0.sessions.contains { $0.session.map(sessions.contains) == true } }
            guard !named.isEmpty else { continue }
            // Marked done there and in Completed here (`takeInRecentMarks`): never an ended card.
            if named.contains(where: { $0.done != nil }), completed.contains(where: { $0.id == old.id }) {
                remembered.removeAll { $0.id == old.id }
                changed = true
                continue
            }
            let end = min(Date(timeIntervalSince1970: TimeInterval(named.map(\.last).max() ?? 0)), Date())
            var record = Self.updating(old, from: named.flatMap(\.sessions).compactMap { session(from: $0, on: host) })
            record.lastUsed = end
            record.completedAt = nil
            Self.put(record, first: &ended)
            ended.sort { $0.lastUsed > $1.lastUsed }
            remembered.removeAll { $0.id == old.id }
            changed = true
        }
        guard changed else { return }
        saveSessions()
        if boardShows { board.refresh() }
    }

    /// A tab waiting for `host`'s Recent (`addClosed`) asks it every 5 s for the minute `hasUnresolvedSessions` covers, even when no listing is being
    /// asked, so its card appears within seconds and not at the board's next open.
    func watchRecent(of host: String) {
        guard recentWatches[host] == nil else { return }
        recentWatches[host] = Task { [weak self] in
            while let self, !Task.isCancelled, self.hasUnresolvedSessions(on: host) {
                if self.peerRecentTasks[host] == nil { self.refreshPeerRecent(only: [host]) }
                try? await Task.sleep(for: .seconds(Self.peerFollowInterval))
            }
            self?.recentWatches[host] = nil
        }
    }

    /// Whether `host` stopped listing a tab within the last minute that its Recent hasn't accounted for yet.
    func hasUnresolvedSessions(on host: String) -> Bool {
        remembered.contains { $0.host == host && !isListed($0, on: host) && Date().timeIntervalSince($0.lastUsed) < Self.recentWatchWindow }
    }

    /// Whether the host's listing still has the tab, by its id or by any of its sessions (a tab saved with another id is still its).
    private func isListed(_ tab: TabRecord, on host: String) -> Bool {
        let names = Set(tab.records.map { Zmx.sessionName($0.id) })
        return listedSessions(on: host).contains { $0.tabID == tab.id || names.contains($0.session) }
    }

    /// What the cached listings have open (of `host` alone, when given), less sessions closed here after the ask
    /// behind that listing was sent. Every reader of a listing that could drop an ended card goes through it.
    func listedSessions(on host: String? = nil) -> [PeerOpenSession] {
        peerOpenSessions.filter { host == nil || $0.key == host }.flatMap { peer, sessions in
            sessions.filter { info in Zmx.paneID(info.session).map { !listingPredatesClose(of: $0, on: peer) } ?? true }
        }
    }

    /// The tabs the cached listings have open.
    func listedTabIDs(on host: String? = nil) -> Set<UUID> {
        Set(listedSessions(on: host).compactMap(\.tabID))
    }

    func listingPredatesClose(of id: UUID, on host: String) -> Bool {
        closedHereAt[id].map { (peerOpenSessionsSentAt[host] ?? .distantPast) <= $0 } ?? false
    }
}
