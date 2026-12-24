import Carbon
import Combine
import VarnickPeer
import SwiftUI

// What the panes and tabs show of themselves: summaries, marks, the zmx check, the font size.
extension LauncherModel {
    /// A Claude pane of any tab, by its id.
    func claudePane(_ id: UUID) -> ClaudeSession? {
        tabs.lazy.flatMap(\.sessions).first { $0.id == id && $0.isClaude }
    }

    /// Whether the user is looking at `pane`: the session board's Sessions tab is up with the keyboard (as the overlay), or a key tab window shows a tab whose focused pane this is. A
    /// window behind another app isn't key.
    func isOnScreen(_ pane: ClaudeSession) -> Bool {
        // Settings, Resources, a card or the launcher with the keyboard: the user is not looking at a pane.
        if NSApp.keyWindow is SearchOverlayWindow { return overlayBoard && board.tab == .sessions }
        if let window = NSApp.keyWindow as? TabWindow, window.isVisible { return window.surface?.shown?.focused === pane }
        return false
    }

    /// Reads the turn files of the panes on this Mac that haven't started since a restart, which a zmx session may still be running Claude for, as
    /// the board does. Started panes read their own and a pane on a peer takes its host's.
    func readDormantTurns() {
        for tab in tabs {
            for pane in tab.claudeSessions where !pane.readsOwnTurn && !pane.isOnPeer && turnIsLive(pane) { pane.checkTurn() }
        }
    }

    /// Reads each tab's Claude panes' turns (one stat a pane, none for a pane that reads its own) and publishes what changed.
    func refreshTabSummaries() {
        var summaries: [UUID: [String]] = [:]
        var marks: [UUID: String] = [:]
        for tab in tabs {
            let claude = tab.claudeSessions
            for pane in claude where !pane.readsOwnTurn { pane.checkTurn() }
            if let mark = claude.lazy.filter(turnIsLive).compactMap({ $0.turn?.turn.mark }).first { marks[tab.viewID] = mark }
            guard claude.count > 1 else { continue }
            summaries[tab.viewID] = TabSummary.parts(sessions: claude.count, waiting: claude.filter { turnIsLive($0) && $0.turn?.turn.mark != nil }.count,
                                                     working: claude.filter { $0.turn?.turn.isRunning == true }.count)
        }
        if summaries != tabSummaries { tabSummaries = summaries }
        if marks != tabMarks { tabMarks = marks }
    }

    /// Whether a pane not started yet has a zmx session. Before zmx has answered, or when it couldn't be asked, it is taken to have one: only an
    /// answer may say a session is gone, and with zmx missing none is there.
    func hasZmxSession(_ pane: ClaudeSession) -> Bool {
        guard Zmx.isAvailable else { return false }
        return zmxSessions?.contains(Zmx.sessionName(pane.id)) ?? true
    }

    /// Whether a pane's turn file can be believed: a session a reboot ended leaves one that still says it waits, and a restored pane not opened
    /// since shows only what zmx still lists.
    private func turnIsLive(_ pane: ClaudeSession) -> Bool { pane.started || pane.isOnPeer || hasZmxSession(pane) }

    /// Which restored panes still have a zmx session, asked off the main actor.
    func checkZmx() {
        guard Zmx.isAvailable, tabs.contains(where: { $0.sessions.contains { $0.isClaude && !$0.started } }) else { return }
        zmxCheck?.cancel()
        zmxCheck = Task { [weak self] in
            let listed = await Task.detached(priority: .userInitiated) { Zmx.listedSessions() }.value
            guard !Task.isCancelled, let self else { return }
            self.zmxSessions = listed
            self.refreshTabSummaries()
            if self.boardShows { self.board.refresh() }
        }
    }

    /// Reads the summaries now, and once a second while the search shows or a tab does and `TabStrip.needsMarks`. When it runs and stops
    /// is stated once, in docs/agents/where-it-breaks.md (the +N chip's entry).
    func startSummaryTicker(reading: Bool = true) {
        if reading { refreshTabSummaries() }
        guard summaryTicker == nil else { return }
        checkZmx()
        summaryTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let searching = VarnickShown.isUp && self.overlayLauncher
                let windowWants = self.windowSurfaces.contains { $0.window?.isVisible == true && $0.strip.needsMarks }
                guard searching || windowWants else {
                    self.summaryTicker = nil
                    return
                }
                if windowWants || self.showsSessionList { self.refreshTabSummaries() }
            }
        }
    }

    /// New text size for every terminal (⌘= / ⌘- / ⌘0 and Settings).
    func applyFontSize(_ size: Double) {
        for tab in tabs { for session in tab.sessions { session.setFontSize(size) } }
    }

    /// The user focused, clicked or typed in `pane`: if a session opened it, it is theirs now and that session can't close it. Called whether or not
    /// focus moved, since a pane focused by a session's `show` or by a closing neighbour is not the user's until they use it.
    func userTook(_ pane: ClaudeSession) {
        guard !sessionIsChangingView, pane.clearOpenedBy() else { return }
        saveSessions()
    }

    /// Another Mac or the phone took this Mac's pane (it now shows their card, or `hostEnd` and `hostEndTab` hand it back, which proves it had the pane):
    /// a mark naming a pane outside its tab, which only `tab_open` sets, is cleared. Typing there reaches no key handler here, so without this a tab the user worked in on the phone would still be its opener's to end
    /// (`tab_done`). A mark naming a pane of the tab is `pane_open`'s and stays, so `pane_close` in a controlled tab keeps its rules.
    func paneTakenOver(_ pane: ClaudeSession) {
        guard let tab = tabs.first(where: { $0.contains(pane) }), let mark = pane.record.openedBy,
              !tab.sessions.contains(where: { $0.id == mark }), pane.clearOpenedBy() else { return }
        saveSessions()
    }

    /// ⌘W: ends the focused pane; its exit handler picks what to show next.
    func endClaude() {
        activeSession?.endByHand()
    }
}
