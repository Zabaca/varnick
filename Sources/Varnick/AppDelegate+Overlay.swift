import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// The launcher's overlay window.
extension AppDelegate {
    /// Brings the overlay up over `surface` with the keyboard in it, or over the main display when `surface` is the stage: the launcher's, its top where `SearchOverlay.topLeft` puts it (it
    /// stays there: `resizeOverlay`), or the board's, centred on the window.
    func presentOverlay(over surface: TabSurface) {
        let window: SearchOverlayWindow
        if let overlay { window = overlay } else {
            window = SearchOverlayWindow()
            window.delegate = self
            // The person let go of the board's edge: that size is the board's from now on. A frame the app sets, in `presentOverlay`, tells nothing.
            window.boardResized = { [weak self] size in self?.model.rememberBoardSize(size) }
            overlay = window
        }
        // A new view each time: its `onAppear` puts the keyboard in the field, and a view left in the hidden window would answer the model's changes meanwhile.
        let root: AnyView
        switch model.overlayContent {
        case .board: root = AnyView(BoardOverlayView(model: model))
        case .settings, .resources, .card: root = AnyView(ViewOverlayView(model: model))
        case .launcher: root = AnyView(LauncherView(model: model))
        }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.wantsLayer = true
        host.layer?.cornerRadius = Theme.corner
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        window.contentView = host
        // The stage has no window: its place is the main display (the one with the menu bar), whole.
        let under: NSWindow? = surface.window
        let screen = under?.screen ?? NSScreen.screens.first ?? NSScreen.main
        let over: NSRect? = under?.frame ?? screen?.visibleFrame
        if model.overlayContent != .launcher {
            // The board, Settings, Resources or a card: its own size, centred on the window it was asked in, cut down to that window's display (`BoardOverlay.frame`). The board's is the
            // one the user dragged it to (`Overlays.boardSize`), cut to that display for this opening only; its edges take the pointer between today's size and the display's. The display
            // is the window's, or the main one's for the stage, never the window's own size: a small tab window does not make a small board.
            var size = model.overlayViewSize
            if model.overlayBoard {
                let visible = screen.map { WindowRect($0.visibleFrame) }
                let least = Overlays.boardSize(remembered: nil, smallest: size, within: visible)
                size = Overlays.boardSize(remembered: model.rememberedBoardSize, smallest: size, within: visible)
                window.showBand(least: NSSize(width: least.width, height: least.height), within: screen?.visibleFrame)
            } else {
                window.hideBand()
            }
            var frame = NSRect(x: window.frame.minX, y: window.frame.minY, width: size.width, height: size.height)
            if let over, let screen {
                frame = CGRect(BoardOverlay.frame(over: WindowRect(over), size: size, within: WindowRect(screen.visibleFrame)))
            }
            window.setFrame(frame, display: true)
            CursorTrace.boardFrame(window, "as opened")
            window.invalidateShadow()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            // A card is in front of every app each time it is asked, even where Varnick's activation has not taken.
            if model.overlayContent == .card { window.orderFrontRegardless() }
            return
        }
        window.hideBand()
        var top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        var height = model.searchPanelHeight
        if let over, let screen {
            // The list shown first (the tabs, recent sessions) can be taller than a search's results: room is kept for the taller.
            let place = SearchOverlay.topLeft(over: WindowRect(over), width: LauncherModel.panelWidth, field: LauncherModel.searchHeight,
                                              reserve: max(LauncherModel.overlayReserve, height), within: WindowRect(screen.visibleFrame))
            top = NSPoint(x: place.x, y: place.top)
            height = SearchOverlay.height(wanted: height, top: place.top, within: WindowRect(screen.visibleFrame))
        }
        window.setFrame(NSRect(x: top.x, y: top.y - height, width: LauncherModel.panelWidth, height: height), display: true)
        window.invalidateShadow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Takes the overlay down. The keyboard goes to `surface`'s window and its tab's pane if the overlay had it; nil leaves it to whoever shows next.
    func dismissOverlay(keying surface: TabSurface?) {
        guard let overlay, overlay.isVisible else { return }
        let hadKey = overlay.isKeyWindow
        overlay.orderOut(nil)
        // The search view goes a turn later: this may run inside one of its own key handlers.
        DispatchQueue.main.async { [weak overlay] in
            if let overlay, !overlay.isVisible { overlay.contentView = NSView() }
        }
        guard hadKey, let surface else { return }
        guard let window = surface.window, window.isVisible else { return }
        window.makeKey()
        if let tab = surface.shown { tab.focus(tab.focused) }
    }

    /// Follows the search's height down, its top where it was put, and a card's to its list.
    func resizeOverlay() {
        guard let overlay, overlay.isVisible, model.overlaySurface != nil else { return }
        // A card is as tall as its list: what it lists may change while it shows. It keeps its middle.
        if model.overlayCard {
            var frame = overlay.frame
            let height = min(CGFloat(model.overlayViewSize.height), (overlay.screen ?? NSScreen.main)?.visibleFrame.height ?? .greatestFiniteMagnitude)
            guard frame.height != height else { return }
            frame.origin.y += (frame.height - height) / 2
            frame.size.height = height
            overlay.setFrame(frame, display: true)
            overlay.invalidateShadow()
            return
        }
        guard model.overlayLauncher else { return }
        var frame = overlay.frame
        var height = model.searchPanelHeight
        if let screen = overlay.screen ?? NSScreen.main {
            height = SearchOverlay.height(wanted: height, top: frame.maxY, within: WindowRect(screen.visibleFrame))
        }
        guard frame.height != height else { return }
        frame.origin.y += frame.height - height
        frame.size.height = height
        overlay.setFrame(frame, display: true)
        overlay.invalidateShadow()
    }

    /// The overlay lost the keyboard: to another window of the Space (a click beneath) it closes, to another app it stays. Settled a turn later, when the new key window is known.
    func overlayResignedKey() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.model.overlaySurface != nil, self.overlay?.isKeyWindow != true, self.spaceHasKey else { return }
            self.model.closeSearchOverlay()
        }
    }
}
