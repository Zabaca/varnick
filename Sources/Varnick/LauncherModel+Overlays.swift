import Carbon
import Combine
import VarnickPeer
import SwiftUI

// The settings, board and resources overlays.
extension LauncherModel {
    /// ⌘,: Settings as an overlay over the window the key was pressed in (else the one that has the keyboard); again (or esc) closes it and the keyboard goes back there.
    func toggleSettings(from surface: TabSurface? = nil) {
        if showingSettings { return closeSearchOverlay(keying: overlaySurface) }
        openViewOverlay(.settings, over: surface ?? overlayAnchor)
    }

    /// The search field takes focus.
    func focusSearchField() {
        focusToken += 1
        if overlayLauncher { startSummaryTicker() }
    }

    /// Back to the window under the board, with the keyboard where it was.
    func closeBoard() {
        if overlayBoard { closeSearchOverlay(keying: overlaySurface) }
    }

    /// ⌘⇧M: Resources as an overlay over the window the key was pressed in; again (or esc) closes it. From Settings it replaces Settings.
    func toggleResources(from surface: TabSurface? = nil) {
        if showingResources { return closeResources() }
        showResources(over: surface)
    }

    /// Resources, over `surface` or the window that has the keyboard. The board's overlay closes: they never show together.
    func showResources(over surface: TabSurface? = nil) {
        openViewOverlay(.resources, over: surface ?? overlayAnchor)
    }

    /// Back to the window under it, with the keyboard where it was.
    func closeResources() {
        guard showingResources else { return }
        closeSearchOverlay(keying: overlaySurface)
    }

    /// Closes Resources without moving focus, for a caller that is about to focus a pane or the search itself.
    func hideResources() {
        guard showingResources else { return }
        closeSearchOverlay()
    }
}
