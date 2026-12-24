import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Making sessions, restoring the saved ones and saving them.
extension LauncherModel {
    /// A pane closed here whose host released its session instead of ending it: it runs on, so it isn't in an ended card. Its ended tab goes, or
    /// the session leaves an ended tab that held others too.
    func noteReleased(_ record: SessionRecord) {
        ended = ended.compactMap { held in
            guard held.records.contains(where: { $0.id == record.id }) else { return held }
            guard let layout = held.layout.pruned({ $0.id != record.id }) else { return nil }
            var rest = held
            rest.layout = layout
            return rest.claudeRecords.isEmpty ? nil : rest
        }
        saveSessions()
    }

    func makeSession(_ record: SessionRecord, resuming: Bool, query prompt: String) -> ClaudeSession {
        weak var ref: ClaudeSession?   // weak: the session owns these closures
        let session = ClaudeSession(record: record, resuming: resuming) { [weak self] code in
            guard let self, let ended = ref else { return }
            self.sessionExited(ended, code: code, query: prompt)
        }
        session.onRecordChange = { [weak self] in self?.saveSessions() }
        session.onOpenPageWindow = { [weak self] page in
            guard let self, let opener = ref else { return page.close() }
            self.openPageWindow(page, from: opener)
        }
        session.onLabelChange = { [weak self] in
            self?.refreshStrips()
            self?.saveSessions()
        }
        // A pane of another machine's tab closes alone only for the machine in control of the tab. One only this Mac has is its own to close.
        session.closeGate = { [weak self] in
            guard let self, let pane = ref, !pane.isHereOnly, let tab = self.tabs.first(where: { $0.contains(pane) }) else { return nil }
            return self.closeLockReason(of: tab)
        }
        session.layoutChange = { [weak self] in
            guard let self, let pane = ref, let tab = self.tabs.first(where: { $0.contains(pane) }), tab.host != nil else { return {} }
            self.beginLayoutChange(of: tab.id)
            return { [weak self] in self?.endLayoutChange(of: tab.id) }
        }
        session.hostTab = { [weak self] in
            guard let self, let pane = ref, let tab = self.tabs.first(where: { $0.contains(pane) }), tab.host != nil else { return nil }
            return tab.id
        }
        // Closed on this Mac, but the host released the session and it runs on: not an ended session, and no ended card.
        session.onReleased = { [weak self] record in self?.noteReleased(record) }
        session.onConversationChange = { [weak self] left, now in self?.conversationChanged(in: ref, left: left, now: now) }
        session.onTurnWordChange = { [weak self] old, new in
            guard let self, let pane = ref else { return }
            self.notifier.turnChanged(in: pane, from: old, to: new)
        }
        session.onMessageChange = { [weak self] old, new, first in
            guard let self, let pane = ref else { return }
            self.notifier.messageChanged(in: pane, from: old, to: new, first: first)
        }
        // A close that doesn't happen (the question answered No, the pane taken over): the tab isn't closing any more, Done or ×.
        session.onKept = { [weak self] in
            guard let self, let kept = ref, let tab = self.tabs.first(where: { $0.contains(kept) }) else { return }
            self.closing[tab.id] = nil
        }
        session.onControlled = { [weak self] in
            guard let self, let pane = ref else { return }
            self.paneTakenOver(pane)
        }
        session.tabAsksBeforeDone = { [weak self] in
            guard let self, let pane = ref else { return false }
            return self.tabs.first(where: { $0.contains(pane) })?.asksBeforeDone ?? false
        }
        session.onHostTab = { [weak self] id in
            guard let self, let pane = ref, let tab = self.tabs.first(where: { $0.contains(pane) }) else { return }
            tab.adopt(id)
            self.saveSessions()
        }
        session.onDone = { [weak self] in
            guard let self, let pane = ref else { return }
            self.requestDone(pane)
        }
        session.onTakeOver = { [weak self] in
            guard let self, let pane = ref else { return }
            self.takeOver(tabOf: pane)
        }
        session.onRestart = { [weak self] in
            guard let self, let pane = ref else { return }
            self.requestRestart(pane)
        }
        session.onNeedsConfirmation = { [weak self] in
            guard let self, let ended = ref, let tab = self.tabs.first(where: { $0.contains(ended) }) else { return }
            self.activate(tab)
            // A close from Settings › Resources asks on the pane's own card, so Settings closes over it, as Resources does.
            if self.settingsResources.isShown { self.toggleSettings() }
            tab.focus(ended)
        }
        session.fileViewer?.onOpenFile = { [weak self] path in self?.openFile(path) }
        // The title Varnick wrote for its conversation, so a restored or resumed pane doesn't show the agent's name for the minute until a sync.
        if record.isClaude, record.host == nil,
           let found = HistorySync.writtenTitles(databasePath: store.path, ofSessions: [record.conversationID]) {
            session.takeWrittenTitle(found.titles[record.conversationID.lowercased()], announcing: false)
        }
        ref = session
        return session
    }

    /// Gives every Claude pane on this Mac the title Varnick wrote for its conversation, after a sync (`HistorySync.titleSessions`) has written some,
    /// and corrects the title saved with the closed tabs of this Mac the same way (`correctClosedTitles`). Read off the main thread; a pane whose
    /// conversation has none, or has been named since, loses it. A read that failed changes nothing.
    func applyWrittenTitles() {
        let panes = tabs.flatMap(\.claudeSessions).filter { !$0.isOnPeer }
        let paneIDs = Set(panes.map { $0.record.conversationID })
        let (ids, path) = (Array(paneIDs) + closedConversations, store.path)
        guard !ids.isEmpty else { return }
        let readAt = Date()
        Task { [weak self] in
            let found = await Task.detached(priority: .utility) {
                HistorySync.writtenTitles(databasePath: path, ofSessions: ids, checkingRead: true)
            }.value
            guard let self, let found else { return }
            // Only the panes the read was for: one made meanwhile took its own, and one moved to another conversation is read at the next sync.
            for pane in self.tabs.flatMap(\.claudeSessions) where !pane.isOnPeer && paneIDs.contains(pane.record.conversationID) {
                pane.takeWrittenTitle(found.titles[pane.record.conversationID.lowercased()])
            }
            self.correctClosedTitles(found, readAt: readAt)
        }
    }

    /// The conversations the closed tabs of this Mac, and the histories of the open ones, hold.
    private var closedConversations: [String] {
        let closed = (recent + completed + ended).filter { $0.host == nil }
        return closed.flatMap { $0.claudeRecords.map(\.conversationID) + ($0.history ?? []).map(\.conversation) }
            + tabs.filter { $0.host == nil }.flatMap { $0.history.map(\.conversation) }
    }

    /// A tab closes with the title its pane showed, which for a session started with an agent is the agent's name until a title has been written,
    /// and the cards, Recent, a search's tab rows and the lists served to paired Macs and the phone all read what was saved. So the saved title is
    /// corrected here, once a sync has written one (`TabRecord.retitled`, `SessionTitleRules.closedTitle`: a tab's name, a /rename name and a title
    /// of Claude's stay, and only a conversation whose transcript the database has read as it stands, so a title of Claude's the last sync has not
    /// seen is never replaced). A tab reopened takes the same title from the database (`makeSession`), so it comes back as it was shown. `readAt` is
    /// when the database was read: a tab closed since is for the next sync. Nothing is saved unless a title changed.
    private func correctClosedTitles(_ written: HistorySync.WrittenTitles, readAt: Date) {
        guard !written.titles.isEmpty else { return }
        var changed = false
        func corrected(_ list: [TabRecord]) -> [TabRecord]? {
            var any = false
            let next = list.map { tab -> TabRecord in
                guard tab.lastUsed < readAt, let retitled = tab.retitled(with: written) else { return tab }
                any = true
                return retitled
            }
            return any ? next : nil
        }
        if let next = corrected(recent) { recent = next; changed = true }
        if let next = corrected(completed) { completed = next; changed = true }
        if let next = corrected(ended) { ended = next; changed = true }
        // An open tab's past conversations only: a pane's own entry is written back at every save (`noteHistories`), so correcting it would save again
        // at every sync.
        for tab in tabs where tab.host == nil {
            let open = Set(tab.claudeSessions.map { $0.record.conversationID.lowercased() })
            if let next = TabHistory.retitling(tab.history, written: written, tabName: tab.name, open: open) {
                tab.history = next
                changed = true
            }
        }
        guard changed else { return }
        saveSessions()
        if boardShows { board.refresh() }
    }

    func node(_ layout: PaneLayout) -> PaneNode {
        switch layout {
        case .leaf(let record):
            let session = makeSession(record, resuming: true, query: "")
            // An app pane of another machine's tab runs on that machine: this Mac never starts its own copy.
            if record.host == nil, let app = record.app { session.customApp = CustomApp.find(app, from: record.directory) }
            return PaneNode(session: session)
        case .split(let axis, let fraction, let a, let b):
            return PaneNode(axis: axis, fraction: fraction, first: node(a), second: node(b))
        }
    }

    /// Tabs open at the last quit come back, splits included, dormant: each pane
    /// resumes when first shown.
    func restoreSessions() {
        var report = SessionStore.LoadReport()
        let loaded = sessionStore.load(report: &report)
        savedStateFailed = report.lostOpenTabs
        savedTabsNotice = report.notice
        savedAt = report.savedAt
        savedFileUnread = report.readFailure?.localizedDescription
        let state = loaded ?? SessionStore.State()
        // The windows first, so each tab finds its own. A tab naming a window that isn't saved, or none (an older build's panel's), is homed below.
        restoreWindows(state.windows ?? [], spaces: state.spaces?.spaces, current: state.currentSpace)
        // A pane whose zmx session runs comes back whatever the disk says of it: a Claude pane with no transcript (a full disk writes none)
        // would otherwise be dropped here and its session ended by a later launch. With no answer from zmx every pane is kept.
        let running: Set<String>? = Zmx.isAvailable ? Zmx.namedSessions(timeout: 2) : []
        tabs = state.openTabs.compactMap { saved in
            guard let layout = saved.layout.pruned({ $0.restorable || running?.contains(Zmx.sessionName($0.id)) != false }) else { return nil }
            let root = node(layout)
            let tab = makeTab(root, id: saved.resolvedID, focused: root.leaves.first { $0.id == saved.focused }, name: saved.name,
                              history: saved.history ?? [])
            tab.showsFiles = saved.showsFiles ?? false
            tab.inControl = saved.inControl ?? false
            tab.windowID = WindowTabs.owner(of: saved.window, windows: windowIDs)
            return tab
        }
        writtenPanes = Set(state.openTabs.flatMap(\.layout.records).map(\.id))
        tabs += unsavedTabs()
        homeSavedStrays()
        restoreShownTabs(state.windows ?? [])
        // Before Recent, whose change drops what is open here from Completed. A file saved before marks were the tab's has them as
        // one-pane tabs under the record's id (`State.completedList`).
        completed = state.completedList.filter(\.resumable)
        ended = state.endedList.filter(\.resumable)
        remembered = state.rememberedList
        rememberedSaved = Dictionary(remembered.map { ($0.id, $0.lastUsed) }, uniquingKeysWith: { first, _ in first })
        // The old key's sessions are tabs of this Mac's (`State.recentList`); a session that ran on a paired Mac has its transcript there.
        // One whose tab is open is not closed: its conversations go into that tab's history, or `rebuildRecent` would drop them unseen. Not
        // those another open tab holds, which is the later holder, and the rest are taken out of the closed tabs' histories (`claim`).
        let open = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var folded: [(conversation: String, tab: UUID)] = []
        let closedTabs = state.recentList.filter { closed in
            guard let tab = open[closed.id], tab.host == nil else { return true }
            let free = (closed.history ?? []).filter { past in !tabs.contains { $0.id != tab.id && $0.holds(past.conversation) } }
            tab.history = TabHistory.appending(tab.history, free)
            folded += free.map { ($0.conversation, tab.id) }
            return false
        }
        recent = Array(closedTabs.filter(\.resumable).prefix(SessionStore.recentLimit))
        for (conversation, tab) in folded { claim(conversation, for: tab) }
        updatePeerFollowing()
        // Tabs that came back from their zmx sessions are written now; on a disk still full, or over a file not read, this says so.
        if recoveredTabsNotice != nil || savedFileUnread != nil { saveSessions() }
    }

    /// Launch cleanup, once tabs are restored: kills the zmx sessions that no restored pane owns, then ends what ended panes left running
    /// (`Zmx.sweep`).
    /// No zmx sweep when the saved tabs failed to load, since every open pane would look orphaned.
    func cleanUpAfterLastRun() {
        let owning = tabs.flatMap(\.sessions).filter(\.ownsZmxSession)
        CustomApp.clearLogs(keeping: Set(owning.filter(\.isApp).map(\.id)))
        guard Zmx.isAvailable, !savedStateFailed else { return }
        // A device in control may be typing into a session whose pane here was closed, as a peer may.
        Zmx.sweep(keeping: Set(owning.map(\.id)), sparing: Set(PeerManager.shared.peers.map(\.id) + PeerManager.shared.devices.map(\.id)),
                  savedAt: savedAt)
    }

    /// How many open panes run each app, by folder name, a restored pane not yet shown included. A project's app counts as a user's of
    /// the same name, which errs on the safe side for turning a catalog app off, and over-counts at a refresh's log line.
    func openAppPanes() -> [String: Int] {
        tabs.flatMap(\.sessions).filter { !$0.isOnPeer }.compactMap(\.record.app).reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    func saveSessions() {
        guard !quitting else { return }
        noteHistories()
        rebuildRecent()   // first: it drops open conversations from Completed, which is saved below
        // The old keys (`completed`, `ended`, `remembered`) are read once at launch and saved absent. `recent` is saved as sessions too, so a
        // build before Recent held tabs still lists them, and a later one migrates them again.
        // Another machine's tabs are saved apart from this Mac's own, with the order of all of them, so an older build restores none of their panes.
        let hosted = tabs.filter { $0.host != nil }
        let local = tabs.filter { $0.host == nil }.map(\.saved)
        let state = SessionStore.State(
            windows: savedWindows,
            spaces: SpaceList(spaces),
            currentSpace: currentSpaceID,
            tabs: local,
            hostTabs: hosted.isEmpty ? nil : hosted.map(\.saved),
            tabOrder: hosted.isEmpty ? nil : tabs.map(\.id),
            recent: SessionStore.State.flatRecent(recent),
            recentTabs: recent.isEmpty ? nil : recent,
            completedTabs: completed.isEmpty ? nil : completed,
            endedTabs: ended.isEmpty ? nil : ended,
            rememberedTabs: remembered.isEmpty ? nil : remembered)
        do {
            if let savedFileUnread { throw SavedTabsUnread(why: savedFileUnread) }
            try sessionStore.save(state)
            noteSaved(Set((local + hosted.map(\.saved)).flatMap(\.layout.records).map(\.id)))
        } catch {
            noteUnsaved(error)
        }
        rememberedSaved = Dictionary(remembered.map { ($0.id, $0.lastUsed) }, uniquingKeysWith: { first, _ in first })
        updatePeerFollowing()
    }
}
