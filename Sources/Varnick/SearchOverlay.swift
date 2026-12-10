import AppKit
import SwiftUI
import VarnickPeer

// The launcher as an overlay (option 01 of `tabs-tied-to-one-window`): ⌘N or a strip's + brings the search up over the window it was
// asked in, in a window of its own, so no window's tabs are hidden by it. The same window holds the session board, Settings, Resources and the Restart, update and Quit cards (slices (c)
// and (d) of option 06), one at a time. With no window to go over it is over the main display (the stage). Where-it-breaks.md, Windows, has the rules a change here must keep.

/// A floating, non-activating panel one level above the tab windows', so above every window of the Space and the Chromium pages in them. Made once; `AppDelegate.presentOverlay`
/// puts a view in it each time it comes up. Nothing else floats above a tab window, so the overlay is the topmost of Varnick's windows.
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
    /// One above the tab windows' (`.floating`).
    static let overlayLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    /// A standard window to a window manager, as the panel was.
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .standardWindow }

    /// The session board's overlay is dragged by its edges and corners between `least` and `most`, as a tab window is (the same borderless, non-activating panel with `.resizable`: nothing
    /// that closes it or gives it the keyboard changes). Set before the frame is, by `AppDelegate.presentOverlay`, on each content.
    func resizable(from least: NSSize, to most: NSSize) {
        styleMask.insert(.resizable)
        minSize = least
        maxSize = most
    }

    /// Every other content keeps its own size: no edge takes the pointer, and the board's limits no longer hold the next frame (the launcher's height follows its list).
    func fixedSize() {
        styleMask.remove(.resizable)
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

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
                             close: { model.toggleSettings() }, askRestart: { model.askRestart() }, openAppPanes: { model.openAppPanes() },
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
    /// The size the user last dragged the board's overlay to, one for the board (not per Space or display); nil until they have. Cut to the smallest and to a display when it opens
    /// (`Overlays.boardSize`), never rewritten by that.
    var rememberedBoardSize: (width: Double, height: Double)? {
        guard let saved = UserDefaults.standard.array(forKey: Self.boardSizeKey) as? [Double], saved.count == 2 else { return nil }
        return (saved[0], saved[1])
    }

    /// Only the person's drag of an edge saves it (`AppDelegate.windowDidEndLiveResize`): a frame the app sets is not what they chose.
    func rememberBoardSize(_ size: NSSize) {
        UserDefaults.standard.set([Double(size.width), Double(size.height)], forKey: Self.boardSizeKey)
    }

    private static let boardSizeKey = "boardOverlaySize"

    /// The most height the launcher takes on a fresh `?` search (the results and footer); the list shown first can be taller, and the larger is the room kept on the display.
    static let overlayReserve = searchHeight + 1 + resultsHeight + 1 + footerHeight

    /// Whether the keyboard is in the overlay.
    var overlayHasKeyboard: Bool { overlaySurface != nil && NSApp.keyWindow is SearchOverlayWindow }

    /// The launcher comes up over `surface`, or over the main display when that is the stage. A tab started from it opens in `surface` (`searchTarget`; the stage's is nil: it lands by
    /// `landingWindow`). A second ask moves it.
    func openSearchOverlay(over surface: TabSurface) {
        guard Overlays.mayOpen(.launcher, whileCardUp: cardIsUp) else { return NSSound.beep() }
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        searchTarget = surface.isStage ? nil : surface
        overlaySurface = surface
        // The tab on screen under it is the row the list has highlighted.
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
        searchTarget = surface.isStage ? nil : surface
        overlaySurface = surface
        overlayContent = .board
        board.startFilter(on: currentSpaceID, among: spaces)
        board.appear()
        presentOverlay(surface)
    }

    /// The window an overlay with no window of its own to ask goes over: the one that has the keyboard, else the stage (the menu, a notice, Sparkle's installer).
    var overlayAnchor: TabSurface { overlaySurface ?? keySurface }

    /// Settings, Resources or a card, up over `surface`: one at a time. Whatever overlay was up closes first (the launcher's search and the board go, a
    /// window ⌘⇧N made with nothing in it with them). A card is never replaced: while one is asked this does nothing, and the user answers it.
    func openViewOverlay(_ content: OverlayContent, over surface: TabSurface) {
        guard Overlays.mayOpen(content.rule, whileCardUp: cardIsUp) else { return NSSound.beep() }
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        searchTarget = nil
        Settings.shared.recording = nil
        // Closing the launcher over a window ⌘⇧N made and left empty closes that window: the view goes over the window that has the keyboard then.
        overlaySurface = keyTarget(surface)
        overlayContent = content
        if content == .resources, VarnickShown.isUp { resources.appear() }
        presentOverlay(overlaySurface ?? stageSurface)
    }

    /// A card was just asked (`askRestart`, `askQuit`): the overlay over the window that has the keyboard, else the main display. One already up keeps its place and takes the new text.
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
        presentOverlay(overlaySurface ?? stageSurface)
    }

    /// A Space switch ordered the window a waiting card is over out (or put another in front): the card goes over the window with the keyboard now, or the main display.
    func moveCardOverlay(to surface: TabSurface) {
        guard overlayCard, cardIsUp else { return }
        overlaySurface = keyTarget(surface)
        presentOverlay(overlaySurface ?? stageSurface)
    }

    /// The card was answered (or the Space hid under it): its overlay goes, the keyboard back to the window under it if it had it. Another card still asked keeps it.
    func closeCardOverlay() {
        guard overlayCard, !cardIsUp else { return }
        closeSearchOverlay(keying: overlaySurface)
    }

    /// ⌘⇧B in `surface`'s window, or `!kanban` in the launcher's overlay over it. The board's overlay closes; the launcher's overlay is swapped for the board over its window (the
    /// one ⌘⇧N came from, if it was a new window, which closes); else the board's overlay over `surface`.
    func toggleBoard(from surface: TabSurface) {
        if overlayBoard { return closeSearchOverlay(keying: overlaySurface) }
        if let over = overlaySurface, overlayLauncher {
            // A window ⌘⇧N made closes with its launcher; the board goes over the window it was pressed in.
            let target = over.isNew ? cameBack(from: over) : over
            if over.isNew { closeSearchOverlay(keying: target) }
            return openBoardOverlay(over: target)
        }
        openBoardOverlay(over: surface)
    }

    /// The overlay closes, and the keyboard goes to `surface`'s window if the overlay had it; nil leaves it to whoever shows next. What was typed and `searchTarget` go with it.
    /// A window ⌘⇧N made and left empty closes too (`settleNewWindow`), the keyboard going back to where ⌘⇧N was pressed.
    /// The single way it closes. A card is not closed here while it is asked (`closeCardOverlay` is for its answer): nothing that closes an overlay (a Space switch, a notice, a hide)
    /// may lose it.
    func closeSearchOverlay(keying surface: TabSurface? = nil) {
        guard let over = overlaySurface, Overlays.mayClose(overlayContent.rule, whileCardUp: cardIsUp) else { return }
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
        // Closed for good over the stage (the caller keying the stage, as esc and the view's own close do; a swap or a switch names nobody): with no window Varnick has nothing left to
        // show, so it hides, and the show shortcut brings the launcher up again. A card's answer decides for itself (`AppDelegate.cardAnsweredNo`).
        if over.isStage, surface?.isStage == true, content != .card, Stage.hidesWhenClosed(windowsInSpace: currentSpaceWindows.count), VarnickShown.isUp, !cardIsUp { onDismiss() }
        // Windows made quietly while Varnick was shown but not active wait unseen: with none of the Space's visible, closing the stage's launcher would leave Varnick shown with
        // nothing on screen. They come in, and one has the keyboard.
        else if over.isStage, surface?.isStage == true, content != .card, !cardIsUp, VarnickShown.isUp,
                !currentSpaceWindows.isEmpty, !currentSpaceWindows.contains(where: { $0.window?.isVisible == true }) {
            for window in currentSpaceWindows { window.window?.orderFront(nil) }
            showSpace(nil)
        }
    }

    /// Esc: an overlay closes and the keyboard goes back to the pane that had it; closed over the stage it hides Varnick. In the `:` list the first press only clears back to the
    /// plain prompt.
    func escapeSearch() {
        // Only the launcher's field calls this: a card or a view has its own keys.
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
