import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// Quitting, and the Quit and Restart cards.
extension AppDelegate {
    /// Written by the SIGTERM handler, which may call only async-signal-safe functions: `write` to this pipe is one.
    private nonisolated(unsafe) static var terminatePipe: Int32 = -1

    /// The pipe's reader, held for Varnick's life: a dispatch source nothing references is released, and a SIGTERM then only fills the pipe.
    private nonisolated(unsafe) static var terminateSource: DispatchSourceRead?

    /// What a SIGTERM does (`make run`, `scripts/restart.sh` and `make stop` end Varnick with one): saved audio is closed and a screen
    /// recording asked to stop (`SavedAudio.closeAll`), then `_exit(0)`, and nothing else. No `applicationWillTerminate` and nothing that ends a session, so app servers and zmx sessions survive a
    /// restart as `restartImpact` says; anything added here changes that. A handler, not SIG_IGN with a signal source: an ignored
    /// signal stays ignored in every child Varnick execs, a handled one is reset by exec. Set up once, at launch.
    nonisolated static func onTerminate() {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return NSLog("Varnick: no pipe for SIGTERM; a restart may leave saved audio unreadable") }
        for fd in fds { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        _ = fcntl(fds[1], F_SETFL, O_NONBLOCK)
        terminatePipe = fds[1]
        let source = DispatchSource.makeReadSource(fileDescriptor: fds[0], queue: DispatchQueue(label: "com.zabaca.varnick.sigterm"))
        source.setEventHandler {
            SavedAudio.closeAll()
            _exit(0)
        }
        source.resume()
        terminateSource = source
        signal(SIGTERM) { _ in
            var byte: UInt8 = 1
            _ = write(AppDelegate.terminatePipe, &byte, 1)
        }
    }

    /// What a quit does is `SelfUpdate.quitAction`'s to say (where-it-breaks, Quit). Sparkle's installer ending Varnick for an update gets Varnick's own
    /// Restart question; Not now answers it with no, and the update installs the next time Varnick quits. The person's own Quit (the menu's, ⌘Q with the
    /// menu open) gets the Quit card while a session runs: keep the sessions running, or end them. A quit that follows an answer goes through as
    /// answered. Every other quit goes straight through and ends nothing: the system's at logout, restart or shutdown, another app's, a script's.
    ///
    /// A quit that asks is cancelled at once and its card asked in the ordinary run loop; the answer quits again (`quit(answered:)`). Holding the quit with
    /// `.terminateLater` would leave AppKit in its modal run loop while the card waits, perhaps for hours, which stops every timer in the default mode (the
    /// exit watch of a Claude pane, the Chromium engine's), and would hold up a logout. Sparkle's installer stays waiting for Varnick to end, and installs
    /// and relaunches whenever it does.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let answered = quitAnswer
        quitAnswer = nil
        endsSessionsAtQuit = false
        // Read only where it decides (it asks zmx, so never for the system's quit), and the list that made the card ask is the list it shows.
        var counted: [LauncherModel.QuitSession] = []
        func sessionsRun() -> Bool {
            counted = model.quitSessions()
            return !counted.isEmpty
        }
        switch SelfUpdate.quitAction(Updates.shared.currentQuit(), updateWaiting: Updates.shared.updateWaiting, updaterFolder: Updates.shared.updaterFolder,
                                     answered: answered, sessionsRunning: sessionsRun()) {
        case .goThrough:
            return .terminateNow
        case .endSessions:
            endsSessionsAtQuit = true
            return .terminateNow
        case .askUpdateQuestion:
            askUpdateRestart()
            return .terminateCancel
        case .askQuitCard:
            askQuit(counted)
            return .terminateCancel
        }
    }

    /// The update's Restart question, for Sparkle's quit and for the menu's Restart Varnick while an update waits (`LauncherModel.askRestart`).
    func askUpdateRestart() {
        // It takes the Quit card's place when that shows: the installer's quit, or the menu's update line, came meanwhile.
        if model.askingQuit { swapCards { model.answerQuit(.cancel) } }
        raiseForCard()
        model.askRestart(forUpdate: { [weak self] go in
            if go { self?.quit(answered: .installUpdate) } else { self?.cardAnsweredNo() }
        })
    }

    /// The Quit card, for the person's own Quit while sessions run (option 06 of `restart-ends-sessions`). A second Quit while it shows leaves it as it
    /// is, in front. It takes the place of a Restart card or the update's question; an update then still waits for the next quit, which the card says
    /// this one is.
    private func askQuit(_ sessions: [LauncherModel.QuitSession]) {
        guard !model.askingQuit else {
            // A click in another app cancels the Quit card, so it should never wait without the keyboard; if it does, the second Quit brings it forward.
            if overlay?.isKeyWindow != true { bringToFront(keying: model.overlaySurface) }
            return
        }
        if model.askingRestart { swapCards { model.cancelRestart() } }
        raiseForCard()
        model.askQuit(sessions, installsUpdate: Updates.shared.updateWaiting) { [weak self] answer in
            switch answer {
            case .keepRunning: self?.quit(answered: .keepRunning)
            case .endSessions: self?.quit(answered: .endSessions)
            case .cancel: self?.cardAnsweredNo()
            }
        }
    }

    /// Brings Varnick up for a card, in front of every app. The card is an overlay over the window with the keyboard (`openCardOverlay`, asked next), else over the main display (the stage:
    /// there is no window, and nothing is shown behind it). The update's question may wait for hours and is not cancelled by a click elsewhere; a click in another app cancels the
    /// Quit card (`windowDidResignKey`).
    private func raiseForCard() {
        // Whether a window of Varnick's had the keyboard, and which, is kept for an answer of no (`cardAnsweredNo`); a second ask keeps the first's.
        if beforeQuestion == nil {
            let had = VarnickShown.isUp && spaceHasKey
            beforeQuestion = had
            cardCameFrom = had ? model.keySurface : nil
        }
        // With the keyboard in one of its windows Varnick is left as it is; else it is shown, with no launcher under the card.
        if !(VarnickShown.isUp && spaceHasKey) { show(keying: model.stageSurface, launcher: false) }
    }

    func swapCards(_ close: () -> Void) {
        swappingCards = true
        close()
        swappingCards = false
    }

    /// The update's question answered no, or the Quit card cancelled, by key, button or the Space hiding (a click in another app cancels the Quit card alone: `windowDidResignKey`).
    /// What follows is `SelfUpdate.afterNotNow`: someone who was in a window of Varnick's and still had the card's keyboard keeps it, back in the pane that had it; otherwise it hides.
    private func cardAnsweredNo() {
        guard !swappingCards else { return }
        let before = beforeQuestion
        let from = cardCameFrom
        beforeQuestion = nil
        cardCameFrom = nil
        let answer: SelfUpdate.NotNowAnswer = VarnickShown.isUp ? .answered : .panelHidden
        switch SelfUpdate.afterNotNow(answer, panelWasKey: before ?? false, panelIsKeyNow: model.cardHadKeyboard) {
        case .hide:
            hide()
        case .stayUp:
            // After the card has left the view: to the window it was over, else the stage: the launcher over the main display, when no window is up (`Overlays.keyboardAfterNo`).
            let cameFrom: Spaces.Place<ObjectIdentifier>? = from.map { $0.isStage ? .panel : .window(ObjectIdentifier($0)) }
            let place = Overlays.keyboardAfterNo(cameFrom: cameFrom, inCurrentSpace: from.map { model.isInCurrentSpace($0) } ?? false)
            var target = model.stageSurface
            if case .window = place, let from { target = from }
            DispatchQueue.main.async { [weak self] in
                guard let self, VarnickShown.isUp else { return }
                self.model.showSpace(target)
            }
        }
    }

    /// Quits again after an answer that quits, marked so `applicationShouldTerminate` lets it through as answered.
    private func quit(answered answer: SelfUpdate.QuitAnswer) {
        beforeQuestion = nil
        cardCameFrom = nil
        quitAnswer = answer
        NSApp.terminate(nil)
        // Reached only when that quit did not go through: an answer never waits for a later quit, which is asked afresh.
        quitAnswer = nil
        endsSessionsAtQuit = false
    }

    func applicationWillTerminate(_ note: Notification) {
        // Save open tabs as they are. Every pane's process runs in zmx and outlives the app; one outside it (zmx missing) dies with the app.
        PeerManager.shared.stop()
        // End Sessions on the Quit card, and no other quit: what must be on record before the save, then the sessions themselves after it.
        let ending = endsSessionsAtQuit ? model.sessionsToEndAtQuit() : []
        model.saveSessions()
        model.quitting = true
        if !ending.isEmpty {
            // Waits until zmx lists none of them, or the exit would outrun it. `quitting` is set, so a pane whose session ends here closes no tab:
            // the tabs come back at the next launch as after a restart of the Mac.
            let left = Zmx.endConfirmed(all: ending)
            if !left.isEmpty { NSLog("Varnick: zmx still listed \(left.count) of \(ending.count) sessions when Varnick quit after End Sessions") }
        }
        // Saved audio's open files, or the run in progress is unreadable; a screen recording is asked to stop too.
        SavedAudio.closeAll()
        ChromiumEngine.shutdown()
        // Files other machines sent for pages to upload (ADR 0064). A SIGTERM skips this; the next launch removes them then.
        try? FileManager.default.removeItem(at: SharedPages.uploadsFolder)
    }
}
