import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Restart Varnick (status menu).
extension LauncherModel {
    func askRestart() {
        // The Quit card is answered first (the menu's Restart takes its place before it asks: `AppDelegate.restartFromMenu`).
        guard !restarting, !askingQuit else { return }
        // An update waiting is installed by a quit, and a restart that opens a second copy and then exits would let the installer swap the bundle under it: while one waits, a
        // restart is the update's own question.
        if Updates.shared.updateWaiting, let ask = askUpdateRestart { return ask() }
        restartNote = nil
        restartBuildNote = BuildUpgrade.shared.newerBuildNote()
        askingRestart = true
        // The card is an overlay over the window that has the keyboard, and takes every key: whatever overlay was up goes.
        openCardOverlay()
    }

    /// The same card, for the quit that Sparkle's installer asks for once the user chose Install and Relaunch (ADR 0052): the question is the update's,
    /// the list is the restart's (`restartImpact`: that quit ends nothing), and `reply` is given the answer, once. Another quit while the card is up is
    /// answered with it.
    func askRestart(forUpdate reply: @escaping (Bool) -> Void) {
        guard !restarting else { return reply(false) }
        let earlier = updateReply
        updateReply = { go in earlier?(go); reply(go) }
        restartIsForUpdate = true
        restartNote = nil
        restartBuildNote = nil
        askingRestart = true
        openCardOverlay()
    }

    /// Esc, Cancel and the panel hiding: closes the card, and a restart not yet started is dropped. An update's question answers no.
    func cancelRestart() {
        let wasUp = askingRestart
        cardHadKeyboard = wasUp && overlayHasKeyboard
        restartTask?.cancel()
        restartTask = nil
        restarting = false
        askingRestart = false
        restartNote = nil
        restartIsForUpdate = false
        let reply = updateReply
        updateReply = nil
        if wasUp { closeCardOverlay() }
        reply?(false)
    }

    func confirmRestart() {
        guard askingRestart, !restarting else { return }
        // A plain card still open when an update became ready to install.
        if updateReply == nil, Updates.shared.updateWaiting, let ask = askUpdateRestart {
            cancelRestart()
            return ask()
        }
        restarting = true
        restartNote = nil
        if let reply = updateReply {
            updateReply = nil
            reply(true)
            return
        }
        restartTask = Task {
            let refusal = await BuildUpgrade.shared.restartFromMenu(database: store.path)
            guard !Task.isCancelled else { return }
            if let refusal { restarting = false; restartNote = refusal; return }
            // The script ends this Varnick within a few seconds; one still here after that didn't get it.
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            restarting = false
            restartNote = "The restart didn't happen"
        }
    }

    /// Every key while the card shows is used up: esc cancels, ↩ confirms, the rest never reach a pane or a shortcut. The update's question (it comes up on its
    /// own, perhaps while the user types in a pane) never takes ↩ for Restart: both keys answer Not now, and Restart takes a click (`SelfUpdate.cardChoice`).
    func answerRestartKey(_ event: NSEvent) -> Bool {
        guard askingRestart else { return false }
        switch SelfUpdate.cardChoice(keyCode: Int(event.keyCode), hasModifiers: !event.modifierFlags.intersection(KeyCombo.relevant).isEmpty,
                                     forUpdate: restartIsForUpdate) {
        case .cancel: cancelRestart()
        case .restart: confirmRestart()
        case .ignore: break
        }
        return true
    }

    /// What restarting Varnick does to the open panes (the `restart` request's dry run, the Restart card and the update's question), by what the next
    /// launch does (ADR 0004). A started Claude, terminal or app pane in zmx survives: the restart is a SIGTERM whose only handler
    /// (`AppDelegate.onTerminate`) closes saved audio and exits, an update's restart is a quit that ends nothing either, and the launch sweep keeps the
    /// session of every restored pane (`ownsZmxSession`). A pane for a session on a peer and one not yet started whose session may run reconnect. A
    /// started pane outside zmx ends, by its label: there is one only where zmx is missing next to Varnick (a checkout built without `make`).
    func restartImpact() -> (ends: [String], reconnect: Int) {
        var ends: [String] = [], reconnect = 0
        for session in tabs.flatMap(\.sessions) where session.isClaude || session.isShell || session.isApp {
            if session.isOnPeer {
                // A page, a file or an app of another machine's tab is a card or a view: nothing of it ends or reconnects.
                if session.runsInZmx { reconnect += 1 }
            } else if session.started {
                if session.inZmx { reconnect += 1 } else { ends.append(session.label) }
            } else if session.ownsZmxSession {
                reconnect += 1
            }
        }
        return (ends, reconnect)
    }
}
