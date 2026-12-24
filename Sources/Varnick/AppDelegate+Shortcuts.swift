import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// Keyboard shortcuts, the global hot keys and the Spaces they reach.
extension AppDelegate {
    /// Runs a shortcut in the tab window the key was pressed in; false lets the key through (e.g. a session action with no session).
    /// Settings, Resources and the board are overlays over the window the key was pressed in.
    func perform(_ action: ShortcutAction, in surface: TabSurface) -> Bool {
        if action.isGlobal { return false }   // registered as hotkeys, not local shortcuts
        let inSession = model.showsTerminal
        switch action {
        case .settings: model.toggleSettings(from: surface)
        case .resources: model.toggleResources(from: surface)
        case .backToSearch: model.askForNewTab(in: surface)
        case .newWindow: model.newWindow()
        case .moveTabToWindow where inSession: model.askMove()
        case .movePane where inSession: model.askMovePane()
        case .closeTabWindow: return model.closeKeyWindow()
        // Swallowed with only one window up, as ⌘⇧[ is with one tab: the key must not reach the pane.
        case .nextWindow: model.focusWindow(by: 1)
        case .previousWindow: model.focusWindow(by: -1)
        // Taken only while there are two or more Spaces: with one the key goes on to the pane, as if unbound.
        case .previousSpace: return stepSpace(-1)
        case .nextSpace: return stepSpace(1)
        case .newTerminalTab: model.newTerminalTab()
        case .renameTab where inSession: model.beginRename()
        // A tab window with no tab has no pane to end: the key closes the window, as its close button does (the keyboard goes where closing a keyed window sends it).
        case .endPane where surface.shown == nil: model.closeWindow(surface)
        case .endPane where inSession: model.endClaude()
        case .doneSession where inSession: return model.requestDoneActive()
        case .restartSession where inSession: return model.requestRestartActive()
        case .paste where inSession && model.activeSession.map({ $0.isClaude || $0.isShell }) == true:
            model.activeSession?.paste()
        case .previousTab: model.cycleSession(-1)
        case .nextTab: model.cycleSession(1)
        // A number with no tab in this window's strip leaves the key to the pane.
        case .goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8, .goToTab9: return model.goToTab(number: action.tabNumber ?? 0)
        case .toggleFiles where inSession: model.toggleFiles()
        // From a window with tabs the board is an overlay over it (`toggleBoard(from:)`), as the launcher is for ⌘N.
        case .sessionBoard: model.toggleBoard(from: surface)
        case .splitSideBySide where inSession: model.askSplit(.sideBySide)
        case .splitStacked where inSession: model.askSplit(.stacked)
        case .focusLeft where inSession: model.moveFocus(.left)
        case .focusDown where inSession: model.moveFocus(.down)
        case .focusUp where inSession: model.moveFocus(.up)
        case .focusRight where inSession: model.moveFocus(.right)
        // No tab on screen (an empty tab window): the window is the pane, and the key crosses to the window that way, else goes on.
        case .focusLeft: return model.focusAcrossWindows(.left)
        case .focusDown: return model.focusAcrossWindows(.down)
        case .focusUp: return model.focusAcrossWindows(.up)
        case .focusRight: return model.focusAcrossWindows(.right)
        case .swapLeft where inSession: model.swapPane(.left)
        case .swapDown where inSession: model.swapPane(.down)
        case .swapUp where inSession: model.swapPane(.up)
        case .swapRight where inSession: model.swapPane(.right)
        // A tab with one pane has nothing to maximize: the key goes on to the pane.
        case .maximizePane where inSession: return model.toggleMaximize()
        case .webAddress: return model.webAction { $0.editingAddress = true }
        case .webReload: return model.webAction(includingRemoteFiles: true) { $0.reload() }
        // In a page pane this Mac shows the text keys zoom the page (`ClaudeSession.zoomPage`); in any other pane they size the text of terminals and files.
        case .fontBigger: if !model.webAction({ $0.zoomPage(.bigger) }) { Settings.shared.adjustFont(0.5) }
        case .fontSmaller: if !model.webAction({ $0.zoomPage(.smaller) }) { Settings.shared.adjustFont(-0.5) }
        case .fontReset: if !model.webAction({ $0.zoomPage(.reset) }) { Settings.shared.fontSize = Settings.defaultFontSize }
        default: return false
        }
        return true
    }

    func registerHotKey() {
        let settings = Settings.shared
        hotKey = nil   // unregister first: the new combo may be the same keys
        listenHotKey = nil
        voiceHotKey = nil
        recordHotKey = nil
        registerSpaceHotKeys()
        guard settings.recording == nil else { return }
        if let combo = settings.combo(.toggleLauncher) {
            // ⌃Space conflicts with "Select previous input source" if that macOS shortcut is on.
            hotKey = HotKey(id: Self.toggleHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                // Once used, the first-launch line under the empty launcher is not shown again (`LauncherModel.showsFirstRunHint`).
                if !settings.hotkeyUsed { settings.hotkeyUsed = true }
                // A global key never reaches the key monitor, so it ends the dropping here (`swallowsLostName`).
                self?.model.lostNameTypedAt = nil
                self?.toggle()
            }
            showItem?.title = "Show Varnick (\(combo.label))"
        }
        // Unavailable (below macOS 26) is set once in `Listener.init`, so there the key is left unregistered.
        if case .unavailable = Listener.shared.state {} else if let combo = settings.combo(.toggleListening) {
            listenHotKey = HotKey(id: Self.listenHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { Listener.shared.toggle() }
        }
        // Registered whatever Listening and Hey Varnick are doing: where voice mode can't start, the key gives the refusal sound.
        if let combo = settings.combo(.toggleVoiceMode) {
            voiceHotKey = HotKey(id: Self.voiceHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                self?.spoken?.toggleVoiceMode(from: .key)
            }
        }
        // Left unregistered below macOS 26, as Listening's is. Without Screen Recording it is registered, and the key beeps while the menu item says why.
        if case .unavailable = Listener.shared.state {} else if let combo = settings.combo(.recordCall) {
            recordHotKey = HotKey(id: Self.recordHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { ScreenRecorder.shared.toggle() }
        }
        showListening(Listener.shared.state)
        showRecording()
    }

    /// ⌃⌥ and a digit for each Space that exists, as bound, and none while there is one Space (`Spaces.registeredKeys`). Off while recording, as the others are.
    func registerSpaceHotKeys() {
        spaceHotKeys = []
        ScreenKeys.registeredSpaceDigits = []
        guard Settings.shared.recording == nil else { return }
        for digit in Spaces.registeredKeys(spaceCount: model.spaces.count) {
            guard let action = ShortcutAction.allCases.first(where: { $0.spaceDigit == digit }), let combo = Settings.shared.combo(action) else { continue }
            spaceHotKeys.append(HotKey(id: Self.spaceHotKeyBase + UInt32(digit), keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                self?.model.lostNameTypedAt = nil
                self?.goToSpace(digit: digit)
            })
            ScreenKeys.registeredSpaceDigits.append(digit)
        }
    }

    /// The Space ⌃⌥`digit` reaches. Pressed while Varnick is hidden it shows Varnick on that Space; the current Space's key brings its windows forward.
    func goToSpace(digit: Int) {
        guard let id = Spaces.space(forDigit: digit, among: model.spaces) else { return }
        goToSpace(id)
    }

    /// ⌘[ (`step` -1) and ⌘] (1): the Space before or after the current one in the list's order, wrapping round (`Spaces.neighbour`), through the same `goToSpace` as ⌃⌥ a digit. False with one Space:
    /// the key is not taken. True with a card up: taken, and nothing done.
    func stepSpace(_ step: Int) -> Bool {
        guard let id = Spaces.neighbour(of: model.currentSpaceID, by: step, among: model.spaces) else { return false }
        goToSpace(id)
        return true
    }

    /// Nothing while the Restart or Quit card is up, as ⌘` does: a switch makes another window key, which cancels the Quit card.
    func goToSpace(_ id: UUID) {
        guard !model.askingRestart, !model.askingQuit else { return }
        if id != model.currentSpaceID { return model.switchSpace(to: id) }
        if VarnickShown.isUp { bringToFront() } else { show() }
    }
}
