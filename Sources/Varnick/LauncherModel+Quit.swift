import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Quit (status menu).
extension LauncherModel {
    /// A session that counts at Quit (`quitSessions`): its pane, and the line the Quit card lists it by.
    struct QuitSession: Equatable {
        let pane: UUID
        let line: String
    }

    enum QuitCardAnswer {
        case keepRunning, endSessions, cancel
    }

    private static let quitListingLimit: TimeInterval = 2

    static let endedAtQuitDetail = "Ended when Varnick quit"

    /// The sessions on this Mac that go on running after Varnick quits, each with the line the Quit card lists it by (option 06 of `restart-ends-sessions`):
    /// every Claude, terminal or app pane whose zmx session runs, started or restored and not yet shown. A run of an automation nobody has opened, the
    /// voice session and a session another Mac or the phone has open are among them, since each has a pane here. A pane for a session on another machine
    /// doesn't count (quitting here doesn't touch it), and the Phone page's server is no pane (only its own setting ends it). This is the one function
    /// behind whether Quit asks, what its card lists and what End Sessions ends, so the three can't disagree.
    ///
    /// It asks zmx which sessions run, with a time limit, so it blocks for a moment: never inside a view update. When zmx doesn't answer, a pane that
    /// owns a session (`ownsZmxSession`) is taken to have one, since only an answer may say a session is gone.
    func quitSessions() -> [QuitSession] {
        guard Zmx.isAvailable else { return [] }
        let listed = Zmx.listedSessions(timeout: Self.quitListingLimit)
        return tabs.flatMap(\.sessions).compactMap { session in
            guard !session.isOnPeer, session.isClaude || session.isShell || session.isApp,
                  listed?.contains(Zmx.sessionName(session.id)) ?? session.ownsZmxSession else { return nil }
            return QuitSession(pane: session.id, line: quitLine(of: session))
        }
    }

    /// A pane by its label, as the Restart card lists panes; a run nobody has opened by its automation's name; the voice session nobody has opened by what it is.
    private func quitLine(of session: ClaudeSession) -> String {
        let record = session.record
        guard record.runUnopened == true else { return session.label }
        if record.isVoice { return "Voice session" }
        if let automation = record.automation { return (automations.automation(automation)?.name ?? session.label) + " (automation)" }
        return session.label
    }

    /// Shows the Quit card with the sessions it lists. `reply` is given the answer, once. A second Quit while the card shows leaves it as it is.
    func askQuit(_ sessions: [QuitSession], installsUpdate: Bool, reply: @escaping (QuitCardAnswer) -> Void) {
        guard !askingQuit else { return }
        quitLines = sessions.map(\.line)
        quitInstallsUpdate = installsUpdate
        quitReply = reply
        askingQuit = true
        openCardOverlay()
    }

    /// The card's answer, by a button or a key (`answerQuitKey`); the panel hiding under the card is Cancel. Closes the card and tells whoever asked.
    func answerQuit(_ answer: QuitCardAnswer) {
        guard askingQuit else { return }
        cardHadKeyboard = overlayHasKeyboard
        askingQuit = false
        let reply = quitReply
        quitReply = nil
        closeCardOverlay()
        reply?(answer)
    }

    /// Every key while the Quit card shows is used up: ↩ and enter keep the sessions running and quit, esc cancels, and the rest never reach a pane or a
    /// shortcut. No key ends the sessions: End Sessions takes a click (`SelfUpdate.quitCardChoice`).
    func answerQuitKey(_ event: NSEvent) -> Bool {
        guard askingQuit else { return false }
        switch SelfUpdate.quitCardChoice(keyCode: Int(event.keyCode), hasModifiers: !event.modifierFlags.intersection(KeyCombo.relevant).isEmpty) {
        case .keepRunning: answerQuit(.keepRunning)
        case .cancel: answerQuit(.cancel)
        case .ignore: break
        }
        return true
    }

    /// End Sessions on the Quit card, before the last save: which sessions to end (`quitSessions`, read again, since one may have started or ended while
    /// the card showed), with what must be on record first: each run of an automation still going is recorded as ended. One nobody has opened also leaves
    /// the saved tabs for its run list, as one a limit ended does (`endRun`); left among them, the next launch would find its session gone and record that instead. Every
    /// other tab stays saved: at the next launch a Claude pane resumes its conversation when first shown, a terminal starts a fresh shell and an app
    /// starts its server again, as after a restart of the Mac. The caller ends the sessions after the save (`Zmx.endConfirmed(all:)`).
    func sessionsToEndAtQuit(now: Date = Date()) -> [UUID] {
        let ending = Set(quitSessions().map(\.pane))
        // A run nobody has opened is the one pane of a tab of its own (`startRun`).
        for tab in tabs where tab.isHiddenRun && tab.sessions.count == 1 {
            let pane = tab.sessions[0]
            guard ending.contains(pane.id), pane.record.automation != nil, !pane.record.isVoice, let run = taskRuns.run(pane: pane.id) else { continue }
            if !pane.readsOwnTurn { pane.checkTurn() }
            // One still working or waiting on the person is ended by this quit; one that had finished keeps what it finished as.
            let live = liveState(of: pane)
            let recorded = taskRuns.update(run.id) {
                $0.state = live.state.isGoing ? .done : live.state
                $0.detail = live.state.isGoing ? Self.endedAtQuitDetail : live.detail
                $0.conversation = pane.record.conversation
                $0.endedAt = $0.endedAt ?? now
            }
            // A run that couldn't be written keeps its tab: the next launch tends it from there.
            guard recorded else { continue }
            closing[tab.id] = nil
            tabs.removeAll { $0 === tab }
        }
        // A run someone opened is an ordinary tab and stays one. One still going is recorded as ended too, which is what the run list (and anything
        // reading the runs file while Varnick is quit) then says; its end is not dated, since the next launch tends it from its restored pane again,
        // as after a restart of the Mac.
        for pane in tabs.filter({ !$0.isHiddenRun }).flatMap(\.sessions) {
            guard ending.contains(pane.id), pane.record.automation != nil, !pane.record.isVoice, let run = taskRuns.run(pane: pane.id) else { continue }
            if !pane.readsOwnTurn { pane.checkTurn() }
            guard liveState(of: pane).state.isGoing else { continue }
            taskRuns.update(run.id) {
                $0.state = .done
                $0.detail = Self.endedAtQuitDetail
                $0.conversation = pane.record.conversation
            }
        }
        return Array(ending)
    }
}
