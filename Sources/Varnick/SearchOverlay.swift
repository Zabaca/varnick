import AppKit
import SwiftUI
import VarnickPeer

// The launcher as an overlay (option 01 of `tabs-tied-to-one-window`): ⌘N or a strip's + brings the search up over the window it was
// asked in, in a window of its own, so no window's tabs are hidden by it. The same window holds the session board, Settings, Resources and the Restart, update and Quit cards (slice (c) of
// option 06), one at a time. Where-it-breaks.md, Windows, has the rules a change here must keep.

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

    /// Set while a page is being made under the overlay (`stayingOpen`): the keyboard going to the page's window is not the person leaving, so the Quit card is not cancelled by it
    /// and no overlay closes because a window of the Space became key (`AppDelegate.windowDidResignKey`, `LauncherModel.spaceWindowBecameKey`).
    nonisolated(unsafe) static var keepingKeyboard = false

    /// Runs `work`, and gives the overlay the keyboard back if it had it and `work` took it (making a Chromium page in a window beneath does: where-it-breaks, Chromium). The keyboard is
    /// taken back only while Varnick is active: a window made key would come in front of the app the user is in.
    static func stayingOpen<T>(_ work: () -> T) -> T {
        guard let overlay = NSApp.keyWindow as? SearchOverlayWindow else { return work() }
        let kept = keepingKeyboard
        keepingKeyboard = true
        defer {
            if !overlay.isKeyWindow, overlay.isVisible, NSApp.isActive {
                NSLog("Varnick: the overlay lost the keyboard while a page was made, and took it back")
                overlay.makeKey()
            }
            keepingKeyboard = kept
        }
        return work()
    }
}

extension View {
    /// What the overlay's window shows its content on: the panel's ground, rounded and edged.
    func overlayGround() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

/// The session board in the overlay's window: the board as the panel shows it, on the same ground and rounded.
struct BoardOverlayView: View {
    @ObservedObject var model: LauncherModel

    var body: some View {
        SessionBoardView(board: model.board) { model.closeBoard() }
            .overlayGround()
    }
}

/// Settings, Resources or a card in the overlay's window, as the panel showed them. Which one is `overlayContent`, read when the view is made (a new one each time the overlay comes up).
struct ViewOverlayView: View {
    @ObservedObject var model: LauncherModel

    var body: some View {
        Group {
            switch model.overlayContent {
            case .settings:
                SettingsView(embedder: model.baseEmbedder, localReranker: model.localReranker, textGenerator: model.textGenerator,
                             embeddingServer: model.embeddingServer, textGenerationServer: model.textGeneration.server,
                             claudeCode: model.textGeneration.claude, resources: model.settingsResources,
                             close: { model.toggleSettings() }, askRestart: { model.askRestart() }, openAppFolders: { model.openAppFolders() },
                             launcher: model)
            case .resources:
                ResourcesView(resources: model.resources) { model.closeResources() }
            case .card:
                if model.askingRestart { RestartCard(model: model) } else if model.askingQuit { QuitCard(model: model) }
            case .launcher, .board:
                EmptyView()
            }
        }
        .overlayGround()
    }
}

extension LauncherModel.OverlayContent {
    var rule: Overlays.Content {
        switch self {
        case .launcher: .launcher
        case .board: .board
        case .settings: .settings
        case .resources: .resources
        case .card: .card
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
        guard Overlays.mayOpen(.launcher, whileCardUp: cardIsUp) else { return NSSound.beep() }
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
        guard Overlays.mayOpen(.board, whileCardUp: cardIsUp) else { return NSSound.beep() }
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

    /// The window an overlay with no window of its own to ask goes over: the one that has the keyboard, else the panel (the menu, a notice, Sparkle's installer).
    var overlayAnchor: TabSurface { overlaySurface ?? keySurface }

    /// Settings, Resources or a card, up over `surface`: the panel's views as the overlay, one at a time. Whatever overlay was up closes first (the launcher's search and the board go, a
    /// window ⌘⇧N made with nothing in it with them). A card is never replaced: while one is asked this does nothing, and the user answers it.
    func openViewOverlay(_ content: OverlayContent, over surface: TabSurface) {
        guard Overlays.mayOpen(content.rule, whileCardUp: cardIsUp) else { return NSSound.beep() }
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        searchTarget = nil
        Settings.shared.recording = nil
        // Closing the launcher over a window ⌘⇧N made and left empty closes that window: the view goes over the panel then.
        overlaySurface = keyTarget(surface)
        overlayContent = content
        if content == .resources, SessionBoard.panelIsVisible { resources.appear() }
        presentOverlay(overlaySurface ?? panelSurface)
    }

    /// A card was just asked (`askRestart`, `askQuit`): the overlay over the window that has the keyboard, else the panel. One already up keeps its place and takes the new text.
    func openCardOverlay() {
        guard cardIsUp else { return }
        if overlayCard, let over = overlaySurface { return presentOverlay(over) }
        let over = overlayAnchor
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        searchTarget = nil
        Settings.shared.recording = nil
        overlaySurface = keyTarget(over)
        overlayContent = .card
        presentOverlay(overlaySurface ?? panelSurface)
    }

    /// A Space switch ordered the window a waiting card is over out (or put another in front): the card goes over the window with the keyboard now, or the panel.
    func moveCardOverlay(to surface: TabSurface) {
        guard overlayCard, cardIsUp else { return }
        overlaySurface = keyTarget(surface)
        presentOverlay(overlaySurface ?? panelSurface)
    }

    /// The card was answered (or the Space hid under it): its overlay goes, the keyboard back to the window under it if it had it. Another card still asked keeps it.
    func closeCardOverlay() {
        guard overlayCard, !cardIsUp else { return }
        closeSearchOverlay(keying: overlaySurface)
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

    /// Closes the overlay if it holds the launcher (what the panel's own search replaces); the board's, Settings', Resources' and a card's stay.
    func closeLauncherOverlay(keying surface: TabSurface? = nil) {
        if overlayLauncher { closeSearchOverlay(keying: surface) }
    }

    /// The overlay closes, and the keyboard goes to `surface`'s window if the overlay had it; nil leaves it to whoever shows next. What was typed and `searchTarget` go with it.
    /// A window ⌘⇧N made and left empty closes too (`settleNewWindow`), the keyboard going back to where ⌘⇧N was pressed.
    /// The single way it closes. A card is not closed here while it is asked (`closeCardOverlay` is for its answer): nothing that closes an overlay (a Space switch, a notice, a hide)
    /// may lose it.
    func closeSearchOverlay(keying surface: TabSurface? = nil) {
        guard let over = overlaySurface, Overlays.mayClose(overlayContent.rule, whileCardUp: cardIsUp) else { return }
        let hadKeyboard = overlayHasKeyboard
        overlaySurface = nil
        searchTarget = nil
        let unfilled = WindowTabs.isPendingNew(made: over.isNew, tabs: tabs(in: over).count)
        let heir = unfilled && surface === over ? cameBack(from: over) : surface
        let content = overlayContent
        dismissOverlay(heir)
        overlayContent = .launcher
        switch content {
        case .launcher: reset()
        case .board: board.close()
        // Sampling stops with the overlay, as it did with the view.
        case .resources: resources.close()
        // A shortcut being recorded is dropped with Settings.
        case .settings: Settings.shared.recording = nil
        case .card: break
        }
        settleNewWindow(over, keying: heir)
        // The panel's own search is what the keyboard came back to when the panel has no tab to take it: its field takes focus again.
        if hadKeyboard, content != .launcher, content != .board, let heir, heir.isPanel, !panelShowsTerminal { focusSearchField() }
    }

    /// Esc: an overlay closes and the keyboard goes back to the pane that had it; the panel's own search hides the Space, as it always did. In the `:` list the first press
    /// only clears back to the plain prompt.
    func escapeSearch() {
        // Only the launcher's field calls this: a card or a view of the panel's has its own keys.
        if renamingSpace != nil { return endSpaceRename() }
        if mode == .spaces { return clearSpaceQuery() }
        if let over = overlaySurface { closeSearchOverlay(keying: over) } else { onDismiss() }
    }

    /// A window of the Space took the keyboard while the overlay is up and lacks it (the person came back from another app by clicking the window beneath).
    func spaceWindowBecameKey() {
        if SearchOverlayWindow.keepingKeyboard { return }
        if overlaySurface != nil, !overlayHasKeyboard { closeSearchOverlay() }
    }

}
