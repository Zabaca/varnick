import Carbon
import Combine
import VarnickPeer
import SwiftUI

// The requests a pane or the keyboard makes of a tab: done, restart, end, take over.
extension LauncherModel {
    /// Done in a Claude pane (its Done button, the Mark tab done key): marks its tab, as on the board. A tab with a session
    /// mid-turn asks first, in the pane, and a second Done closes the tab.
    func requestDone(_ session: ClaudeSession) {
        guard session.isClaude, let tab = tabs.first(where: { $0.contains(session) }) else { return }
        if tab.asksBeforeDone, session.asking != .done {
            session.asking = .done
            return
        }
        session.asking = nil
        // Another machine's Done can be refused, and the panes stay.
        if tab.host == nil { tab.sessions.forEach { $0.closedByHand = true } }
        markDone(tab.id, from: session)
    }

    /// The Claude pane Restart on a card acts on: the tab's only one. A tab with several restarts each from its own pane.
    private func restartablePane(inTab id: UUID) -> ClaudeSession? {
        guard let claude = tabs.first(where: { $0.id == id })?.claudeSessions, claude.count == 1 else { return nil }
        return claude[0]
    }

    /// Restart on a board card: ends the tab's one Claude pane's claude and starts it again in the same pane (`ClaudeSession.restart`).
    /// Nothing for a tab that has none or several, or a pane that can't (`ClaudeSession.canRestart`).
    func restart(_ id: UUID) {
        restartablePane(inTab: id)?.restart()
    }

    /// Whether Restart on this card does anything: its tab has one Claude pane, and that is not a card and not a restored pane not
    /// shown yet.
    func canRestart(_ id: UUID) -> Bool {
        restartablePane(inTab: id)?.canRestart == true
    }

    /// Restart in a Claude pane (its Restart button, the Restart session key): as Done does, a working session asks first, in the
    /// pane, and a second Restart does it.
    func requestRestart(_ session: ClaudeSession) {
        guard session.canRestart else { return }
        if session.asksBeforeDone, session.asking != .restart {
            session.asking = .restart
            return
        }
        session.asking = nil
        session.restart()
    }

    /// The Restart session key. Returns whether the key was used: false when the focused pane isn't Claude, so the key goes on to it.
    func requestRestartActive() -> Bool {
        guard showsTerminal, let session = activeSession, session.isClaude else { return false }
        requestRestart(session)
        return true
    }

    /// The Mark tab done key. Returns whether the key was used: false when the focused pane isn't Claude, so the key goes on to it.
    func requestDoneActive() -> Bool {
        guard showsTerminal, let session = activeSession, session.isClaude else { return false }
        requestDone(session)
        return true
    }

    /// A key pressed while the focused pane asks whether to end or restart its working session: esc keeps it, ↩ does it, and
    /// either is used up so it never reaches the terminal. Returns whether the key was used.
    func answerPaneQuestion(_ event: NSEvent) -> Bool {
        // The card's "End this session?" takes esc alone: ↩ ends nothing there.
        if showsTerminal, let session = activeSession, session.confirmingEnd, Int(event.keyCode) == kVK_Escape,
           event.modifierFlags.intersection(KeyCombo.relevant).isEmpty {
            session.keepSession()
            return true
        }
        if showsTerminal, let session = activeSession, session.askingEnd, event.modifierFlags.intersection(KeyCombo.relevant).isEmpty {
            switch Int(event.keyCode) {
            case kVK_Escape: session.keepTerminal()
            case kVK_Return, kVK_ANSI_KeypadEnter: session.endTerminal()
            default: return false
            }
            return true
        }
        guard showsTerminal, let session = activeSession, let asking = session.asking,
              event.modifierFlags.intersection(KeyCombo.relevant).isEmpty else { return false }
        switch Int(event.keyCode) {
        case kVK_Escape: session.asking = nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if asking == .done { requestDone(session) } else { requestRestart(session) }
        default: return false
        }
        return true
    }

    /// Closing a paired Mac's tab here sends its host one `end` for the tab, in place of one per pane. The host decides: a tab made for this Mac
    /// ends, any other is released, and a tab this Mac isn't in control of is left as it is (the host refuses). Either way the view closes.
    func endOnHost(_ tab: ClaudeTab) {
        guard let host = tab.host else { return }
        for pane in tab.sessions { pane.endsWithTab = true }
        // A tab whose every Claude and terminal pane shows a card is another machine's to end: nothing to tell the host.
        guard tab.inControl || tab.sessions.contains(where: { $0.runsInZmx && $0.away == nil }) else { return }
        let id = tab.id, records = tab.sessions.filter(\.runsInZmx).map(\.record)
        Task { [weak self] in
            if await PeerManager.shared.end(tab: id, on: host) { for record in records { self?.noteReleased(record) } }
        }
    }

    /// Take over on a card: control is the tab's (ADR 0034), so every pane of the tab that shows a card is taken. On a tab of this Mac that is
    /// each pane in turn; on a paired Mac's it is one `take` for the tab, then each pane attaches and finds the label naming this Mac.
    func takeOver(tabOf pane: ClaudeSession) {
        guard let tab = tabs.first(where: { $0.contains(pane) }) else { return pane.performTakeOver() }
        let cards = tab.sessions.filter(\.canTakeOver)
        guard let host = tab.host else {
            for card in cards { card.performTakeOver() }
            // A pane a session just opened for the other machine still has this Mac's client, so it is no card yet: relabel it too, or the tab is mixed.
            for starting in tab.sessions where starting.isStartingForPeer { starting.takeOverWhileStarting() }
            return
        }
        for card in cards { card.beginTakeOver() }
        let id = tab.id
        beginLayoutChange(of: id)
        Task { [weak self] in
            let failure = await PeerManager.shared.take(tab: id, on: host)
            guard let self else { return }
            // This Mac is in control of the tab from here on, whatever a listing asked before the take over says.
            if failure == nil, self.tabs.contains(where: { $0 === tab }) { tab.inControl = true }
            self.endLayoutChange(of: id)
            for card in cards {
                if let failure { card.takeOverFailed(failure) } else { card.performTakeOver(taken: true) }
            }
        }
    }
}
