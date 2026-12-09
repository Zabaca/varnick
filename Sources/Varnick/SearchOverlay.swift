import AppKit
import SwiftUI
import VarnickPeer

// The launcher as an overlay (option 01 of `tabs-tied-to-one-window`): ⌘N or a strip's + brings the search up over the window it was
// asked in, in a window of its own, so no window's tabs are hidden by it. Where-it-breaks.md, Windows, has the rules a change here must keep.

/// A floating, non-activating panel one level above the launcher's, so above every window of the Space and the Chromium pages in them. Made once; `AppDelegate.presentOverlay`
/// puts a search view in it each time it comes up.
final class SearchOverlayWindow: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: LauncherModel.panelWidth, height: LauncherModel.searchHeight),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = Self.overlayLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        // Held by the app delegate for the life of Varnick, never freed by its own close.
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// One above the panel's (`LauncherPanel.floatingLevel`), which is one above the tab windows'.
    static let overlayLevel = NSWindow.Level(rawValue: LauncherPanel.floatingLevel.rawValue + 1)
    /// A standard window to a window manager, as the panel is.
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .standardWindow }
}

/// The session board in the overlay's window: the board as the panel shows it, on the same ground and rounded.
struct BoardOverlayView: View {
    @ObservedObject var model: LauncherModel

    var body: some View {
        SessionBoardView(board: model.board) { model.closeBoard() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background {
                ZStack {
                    VisualEffect()
                    Color(nsColor: .windowBackgroundColor).opacity(0.72)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            }
    }
}

extension LauncherModel {
    /// The most height the launcher takes on a fresh `?` search (the results and footer); the list shown first can be taller, and the larger is the room kept on the display.
    static let overlayReserve = searchHeight + 1 + resultsHeight + 1 + footerHeight

    /// Whether the keyboard is in the overlay.
    var overlayHasKeyboard: Bool { overlaySurface != nil && NSApp.keyWindow is SearchOverlayWindow }

    /// The launcher comes up over `surface`. A tab started from it opens in `surface` (`searchTarget`; the panel's is nil). A second ask moves it.
    func openSearchOverlay(over surface: TabSurface) {
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        searchTarget = surface.isPanel ? nil : surface
        overlaySurface = surface
        // The tab on screen under it is the row the list has highlighted, as the panel's search has it.
        if let active = surface.shown, let i = shownTabs.firstIndex(where: { $0 === active }) { sessionSelection = i }
        reset()
        startSummaryTicker()
        refreshPeerOpenSessions(minInterval: 5)
        refreshPeerRecent(minInterval: 5)
        presentOverlay(surface)
    }

    /// The session board's overlay over `surface`: the launcher's, with the board in it, centred on the window. A tab it starts opens in `surface` (`searchTarget`).
    func openBoardOverlay(over surface: TabSurface) {
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        searchTarget = surface.isPanel ? nil : surface
        overlaySurface = surface
        overlayContent = .board
        board.appear()
        presentOverlay(surface)
    }

    /// ⌘⇧B in `surface`'s window, or `!kanban` in the launcher's overlay over it. The board's overlay closes; the panel's own board closes or takes the keyboard; the launcher's
    /// overlay is swapped for the board over its window (the one ⌘⇧N came from, if it was a new window, which closes); else the overlay over `surface`, but the panel's own board
    /// where the panel has no tab to hide.
    func toggleBoard(from surface: TabSurface) {
        if overlayBoard { return closeSearchOverlay(keying: overlaySurface) }
        if showingBoard {
            if overlaySurface != nil { return closeSearchOverlay(keying: panelSurface) }
            return surface.isPanel ? toggleBoard() : showSpace(panelSurface, false)
        }
        if let over = overlaySurface {
            let target = over.isNew ? cameBack(from: over) : over
            closeSearchOverlay(keying: target)
            return toggleBoard(from: target)
        }
        if surface.isPanel, panelTab == nil || coversTabs { return toggleBoard() }
        openBoardOverlay(over: surface)
    }

    /// Closes the overlay if it holds the launcher (what the panel's own search replaces); the board's stays.
    func closeLauncherOverlay(keying surface: TabSurface? = nil) {
        if !overlayBoard { closeSearchOverlay(keying: surface) }
    }

    /// The overlay closes, and the keyboard goes to `surface`'s window if the overlay had it; nil leaves it to whoever shows next. What was typed and `searchTarget` go with it.
    /// A window ⌘⇧N made and left empty closes too (`settleNewWindow`), the keyboard going back to where ⌘⇧N was pressed.
    func closeSearchOverlay(keying surface: TabSurface? = nil) {
        guard let over = overlaySurface else { return }
        overlaySurface = nil
        searchTarget = nil
        let unfilled = WindowTabs.isPendingNew(made: over.isNew, tabs: tabs(in: over).count)
        let heir = unfilled && surface === over ? cameBack(from: over) : surface
        dismissOverlay(heir)
        if overlayContent == .board {
            overlayContent = .launcher
            board.close()
        } else {
            reset()
        }
        settleNewWindow(over, keying: heir)
    }

    /// Esc: an overlay closes and the keyboard goes back to the pane that had it; the panel's own search hides the Space, as it always did. In the `:` list the first press
    /// only clears back to the plain prompt.
    func escapeSearch() {
        if renamingSpace != nil { return endSpaceRename() }
        if mode == .spaces { return clearSpaceQuery() }
        if let over = overlaySurface { closeSearchOverlay(keying: over) } else { onDismiss() }
    }

    /// A window of the Space took the keyboard while the overlay is up and lacks it (the person came back from another app by clicking the window beneath).
    func spaceWindowBecameKey() {
        if overlaySurface != nil, !overlayHasKeyboard { closeSearchOverlay() }
    }
}
