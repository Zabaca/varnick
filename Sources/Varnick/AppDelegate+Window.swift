import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// Showing, hiding and focusing the launcher window.
extension AppDelegate {
    /// Whether one of Varnick's windows has the keyboard.
    var spaceHasKey: Bool {
        guard let key = NSApp.keyWindow else { return false }
        return key is TabWindow || key is SearchOverlayWindow
    }

    /// A visible Varnick that has no key window (the person is in another app) comes to the front rather than hiding.
    func toggle() {
        if !VarnickShown.isUp { show() }
        else if !spaceHasKey { bringToFront() }
        else { hide() }
    }

    /// Shows every window of the Space, each where it was, or, with none, the launcher over the main display (the stage), which is what the show shortcut brings up with no window and
    /// where a first launch's hint is. The keyboard goes to `surface`, else to the window that had it when the Space last hid, else the Space's first. `launcher` false is for a caller
    /// about to put its own overlay over the stage (a card, Settings).
    func show(keying surface: TabSurface? = nil, launcher: Bool = true) {
        // The window the launcher was brought up for (⌘N in a tab window) keeps its claim only while that launcher is up: any other way of showing Varnick clears it.
        if model.overlaySurface == nil { model.searchTarget = nil }
        bringToFront(keying: surface, launcher: launcher)
    }

    /// The whole Space in front. `spaceWasUp` is a tab shown or a window keyed in a Space that is already up: only the window that takes the keyboard is raised, and the others stay as
    /// they are.
    func bringToFront(keying requested: TabSurface? = nil, spaceWasUp: Bool = false, launcher: Bool = true) {
        CursorTrace.grip("space brought to front spaceWasUp=\(spaceWasUp ? "yes" : "no") \(CursorTrace.focusFields())")
        NSApp.activate(ignoringOtherApps: true)
        VarnickShown.isUp = true
        let key = model.keyTarget(requested)
        // The current Space's windows only: those of the others stay ordered out (`LauncherModel.switchSpace`).
        if !spaceWasUp { for surface in model.currentSpaceWindows where surface !== key { surface.window?.orderFrontRegardless() } }
        if model.overlaySurface != nil, let overlay, overlay.isVisible {
            // An overlay is up (the person came back to Varnick, or a window came forward under it): the keyboard is in it, not in a window beneath.
            overlay.makeKeyAndOrderFront(nil)
            model.focusToken += 1
        } else if Stage.showBrings(windowsInSpace: model.currentSpaceWindows.count) == .launcher {
            // No window in the Space: the launcher over the main display. It never makes a second one over a card.
            if launcher, !model.cardIsUp { model.openSearchOverlay(over: model.stageSurface) }
        } else {
            key.window?.makeKeyAndOrderFront(nil)
            if let tab = key.shown { tab.focus(tab.focused) }
        }
        if !spaceWasUp { model.panelDidShow() }
    }

    /// Orders every window of the Space out. Which window had the keyboard is kept: AppKit hands it to another window as one goes, which must not become the one a show
    /// gives it back to.
    private func orderOutSpace() {
        let keyed = model.lastKeyed
        CursorTrace.grip("space ordered out \(CursorTrace.focusFields())")
        // A tab being dragged ends with the Space: its ghost would stay up with nothing to drop on.
        model.tabDrag.cancel()
        // The launcher's overlay goes with the Space, and no window is given the keyboard on its way out. A name being typed into a Space's row is dropped.
        model.closeSearchOverlay()
        model.endSpaceRename(refocusing: false)
        VarnickShown.isUp = false
        for surface in model.windowSurfaces { surface.window?.orderOut(nil) }
        model.lastKeyed = keyed
    }

    /// The Space goes only when the person says so: the show/hide shortcut, esc in the launcher over the main display (over a window esc only closes it), a result opened in another app, or
    /// a card answered with Varnick not theirs (`cardAnsweredNo`). The keyboard leaving Varnick for another app hides nothing.
    /// What Varnick was before a quit's card is forgotten first, so the card's cancel (`windowDidResignKey` runs inside `orderOut`) has nothing to put back.
    func hide() {
        model.searchTarget = nil
        beforeQuestion = nil
        cardCameFrom = nil
        orderOutSpace()
        model.cancelRestart()
        model.answerQuit(.cancel)
    }

    /// The overlay is the one window the delegate serves: it comes up over any app, and the keyboard going to it makes Varnick the active app so the Edit menu shortcuts reach its fields.
    func windowDidBecomeKey(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    /// An overlay's card, the Quit card, goes with its keyboard: a click in another app is Cancel, so the card is not left waiting with nobody to answer it. Only the card goes; the windows
    /// and the keyboard stay as the person left them.
    func windowDidResignKey(_ notification: Notification) {
        guard let overlay, notification.object as? NSWindow === overlay else { return }
        // The Quit card is the person's alone while they look at it: the keyboard leaving it for another app, or another window of Varnick's, is Cancel. Only the card goes. An
        // overlay that is not the card (one a card is replacing) resigning is no cancel: `Overlays.resignCancels`.
        // A page being made under it takes the keyboard for a moment and hands it back (`SearchOverlayWindow.stayingOpen`): that is not the person leaving either.
        if SearchOverlayWindow.keepingKeyboard { return }
        if Overlays.resignCancels(model.overlayContent.rule, quitAsked: model.askingQuit), model.overlaySurface != nil, !swappingCards {
            beforeQuestion = nil
            cardCameFrom = nil
            swapCards { model.answerQuit(.cancel) }
            return
        }
        overlayResignedKey()
    }

    /// The board's overlay was dragged out or in by its band: the new shape's shadow (the window is clear and rounded, and caches it).
    func windowDidResize(_ notification: Notification) {
        guard let overlay, notification.object as? NSWindow === overlay else { return }
        overlay.invalidateShadow()
    }
}
