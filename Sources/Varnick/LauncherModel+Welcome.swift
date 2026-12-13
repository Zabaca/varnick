import Carbon
import Combine
import VarnickPeer
import SwiftUI

// The first-run welcome card and hint.
extension LauncherModel {
    /// The empty launcher (a bare search field, nothing listed) says how to open it until the global hotkey has been used once, so a stranger who
    /// has only the menu bar icon learns the shortcut (`FirstRun.hint`). It is gone for good after the
    /// first press of the hotkey; the menu bar icon never ends it. Any session, recent tab or typed text shows the usual list instead.
    var showsFirstRunHint: Bool { mode == .sessions && !showsSessionList && !Settings.shared.hotkeyUsed }

    /// The line itself, with the hotkey as it is set now.
    var firstRunHint: String { FirstRun.hint(hotkey: Settings.shared.combo(.toggleLauncher)?.label) }

    /// The card shows under a bare search field, in place of the list and the hint (and the list takes no key meanwhile: `move`, `openSelected`); typing a query shows what it
    /// searches and clearing it brings the card back.
    var showsWelcome: Bool { mode == .sessions && welcomeOpen }

    func showWelcome() {
        welcomeNote = nil
        welcomeOpen = true
    }

    /// One click, for good: the card is gone from every later launch until the menu brings it back.
    func dismissWelcome() {
        welcomeNote = nil
        welcomeOpen = false
        Settings.shared.welcomeDismissed = true
    }

    /// A step's button does the thing and puts the card away until the next launch: it is dismissed for good only by Got it.
    private func closeWelcomeForNow() {
        welcomeNote = nil
        welcomeOpen = false
    }

    func runWelcomeStep(_ step: FirstRun.WelcomeStep) {
        let over = overlaySurface
        closeWelcomeForNow()
        switch step {
        case .claude:
            startClaude()
        case .board:
            toggleBoard(from: overlayAnchor)
        case .split:
            withTabUnder(over) { [weak self] in self?.askSplit(.sideBySide) } failed: { [weak self] in
                // Nothing came up to split: the launcher comes back with the card and says so.
                guard let self, !self.cardIsUp else { return }
                self.welcomeNote = FirstRun.welcomeSplitFailed
                self.welcomeOpen = true
                self.openSearchOverlay(over: self.overlayAnchor)
            }
        case .scratch:
            // Scratch is turned on by its switch in Settings › Apps and not from here: its page says what the first opening fetches (Vite from the npm registry), that an app runs with the
            // user's rights and that Scratch's pages count as the user's own words, which a click on this card must not stand in for.
            UserDefaults.standard.set(SettingsSection.apps.rawValue, forKey: "settingsSection")
            toggleSettings(from: over ?? overlayAnchor)
        }
    }

    /// Runs `then` once a tab is on screen in the window that has the keyboard: the one under the launcher when it shows a tab (the launcher closes over it), else a new Claude pane. A
    /// window made for it takes the keyboard a moment later, so this asks again for up to two seconds, and runs `failed` if none came.
    private func withTabUnder(_ surface: TabSurface?, then: @escaping () -> Void, failed: @escaping () -> Void) {
        if surface?.shown == nil { startClaude() } else { closeSearchOverlay(keying: surface) }
        Task { @MainActor [weak self] in
            for _ in 0..<20 {
                guard let self else { return }
                if self.showsTerminal, self.activeTab != nil { return then() }
                try? await Task.sleep(for: .milliseconds(100))
            }
            failed()
        }
    }
}
