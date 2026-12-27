import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Splitting a tab, and moving, swapping and focusing its panes.
extension LauncherModel {
    /// The new pane is fresh, in the focused pane's folder; a web pane starts with its
    /// address bar focused.
    func split(_ axis: SplitAxis, kind: PaneKind, address: String? = nil) {
        guard let tab = activeTab else { return }
        // The tab of another machine splits on that machine, when this Mac is in control of it; this Mac's own, unless another machine is.
        if tab.host != nil { return splitOnHost(tab, axis, kind: kind, address: address) }
        if let reason = layoutLockReason(of: tab) { return tab.focused.showRefusal(reason) }
        var record = Self.newRecord(prompt: "", directory: tab.focused.record.directory)
        switch kind {
        case .claude: break
        case .terminal: record.shell = true
        case .web: record.url = ""
        case .hostApp: return
        case .app(let app):
            record.app = app.folderName
            record.splitFrom = tab.focused.id
            let port = CustomApp.freePort()
            record.appPort = port
            record.url = CustomApp.serverURL(port: port)
        }
        let session = makeSession(record, resuming: false, query: "")
        if case .app(let app) = kind { session.customApp = app }
        tab.split(axis, adding: session)
        saveSessions()
    }

    /// A window a Chromium page opened becomes a Browser pane beside the page's own, focused only if that pane was; the window goes into it as it
    /// is, still linked to its page where it was, which a site's sign-in needs. A tab that can't take a pane, or one with no room, says so on the page's pane.
    func openPageWindow(_ page: ChromiumPage, from opener: ClaudeSession) {
        guard let tab = tabs.first(where: { $0.contains(opener) }) else { return page.close() }
        // Another machine is driving the page that opened it (ADR 0064): the window, a sign-in's say, is its doing, so neither the lock nor the room holds it back.
        let driven = tab.host == nil && SharedPages.shared.isDriven(opener.id)
        if let reason = layoutLockReason(of: tab), !driven {
            opener.showRefusal("A page tried to open a window, which this tab can't show: \(reason)")
            return page.close()
        }
        // Each one halves the page's pane beside it, so past the minimum there is no room for another. The tab's width less the tree
        // and the panes' 2 pt of padding (`ClaudePane`) is what the panes share.
        let home = surface(of: tab)
        let panes = home.paneWidth
            - (tab.showsFiles ? FileTreeView.width + 1 : 0) - 2
        if !driven, let leaf = tab.root.leaf(for: opener), (leaf.width(in: panes) - PaneView.divider) / 2 < PaneView.minPane.width {
            opener.showRefusal("A page tried to open another window, but there is no room beside it: close a pane first.")
            return page.close()
        }
        var record = Self.newRecord(prompt: "", directory: opener.record.directory)
        record.url = ""
        let session = makeSession(record, resuming: false, query: "")
        session.adopt(page, openedBy: opener)
        // The window is loading here and can't be handed to the host, so in another machine's tab the pane is this Mac's alone.
        if tab.host != nil { session.hereOnlyOpener = opener.hereOnlyOpener ?? opener.id }
        tab.add(session, beside: opener, .sideBySide)
        // The keyboard moves only from the page's own pane while the tab is on screen: a page a session drives must not take what the user types. Nor
        // while a field has it (the tab's name, an address): a page may open its window seconds after the click that asked for it.
        if tab.focused === opener, isShownInVisibleWindow(tab), !opener.keyboardIsInAField() { tab.focus(session) }
        saveSessions()
    }

    /// ⌘L / ⌘R in a web pane. False when the focused pane isn't one (the key goes on).
    func webAction(includingRemoteFiles: Bool = false, _ action: (ClaudeSession) -> Void) -> Bool {
        // A page that stays on its host has no address bar here; a file of another machine is read again by the reload key.
        guard showsTerminal, let session = activeSession,
              (session.isWeb && !session.staysOnHost) || (includingRemoteFiles && session.fileViewer?.remote != nil) else { return false }
        action(session)
        return true
    }

    /// ⌘⇧H/J/K/L: focus the pane to the left / below / above / right; with none that way in the window, the nearest window's (`focusAcrossWindows`).
    func moveFocus(_ direction: PaneDirection) {
        guard let tab = activeTab else { return }
        guard let next = tab.neighbor(direction) else { focusAcrossWindows(direction); return }
        tab.focus(next)
    }

    /// ⌘⇧↩: the focused pane fills the pane area, or the split comes back. False, so the key goes on, in a tab with one pane. It is view state of
    /// the tab (`ClaudeTab.maximized`): no layout changes, so the layout lock doesn't apply, and nothing is saved or told to a host.
    func toggleMaximize() -> Bool {
        guard let tab = activeTab else { return false }
        guard tab.toggleMaximize() else { return false }
        tab.focus(tab.focused)
        return true
    }

    /// ⌃⌘⇧H/J/K/L: the focused pane trades places with the pane ⌘⇧H/J/K/L would focus, the splits and so the sizes staying. Focus stays on it.
    func swapPane(_ direction: PaneDirection) {
        guard let tab = activeTab, let other = tab.neighbor(direction) else { return }
        let moved = tab.focused
        movePane(moved, in: tab) { tab.swap(moved, other) }
    }

    /// Runs `change`, a move of `moved` that says whether it moved anything, as a divider's end does: lock, save, `arrange` on the host.
    func movePane(_ moved: ClaudeSession, in tab: ClaudeTab, _ change: () -> Bool) {
        if let reason = layoutLockReason(of: tab) { return moved.showRefusal(reason) }
        guard change() else { return }
        saveSessions()
        arrangeOnHost(tab, showing: moved)
    }

    /// Esc while a pane is being dragged: the drag goes on to its end and drops nothing. False when there is no drag to cancel.
    func cancelPaneDrag(_ event: NSEvent) -> Bool {
        // Any tab's: the drag may be over another window, and the key window isn't known to be the one it began in.
        guard Int(event.keyCode) == kVK_Escape, event.modifierFlags.intersection(KeyCombo.relevant).isEmpty,
              let drag = tabs.lazy.map(\.paneDrag).first(where: \.isActive) else { return false }
        drag.cancel()
        return true
    }

    /// The mouse in a window of Varnick's (the window the event is for, key or not), for the dividers of the tab on screen there (`DividerGrab`): nil when a divider's
    /// zone took the event. Nothing is taken while the tabs are covered, a picker, the Restart card, the Quit card or a list under the strip shows: they sit over the panes.
    func grabDivider(_ event: NSEvent) -> NSEvent? {
        guard let surface = surface(for: event.window) else { return event }
        guard surface.shown != nil, pendingSplit == nil, pendingMove == nil, !askingRestart, !askingQuit,
              surface.strip.openList == nil, let tab = surface.shown else {
            surface.shown?.dividers.release()
            return event
        }
        return tab.dividers.handle(event)
    }

    /// A click in a pane's terminal focuses that pane, in the tab on screen in the window the click is in (which may not be key yet: the click makes it key).
    func focusPane(showing view: NSView, in surface: TabSurface) {
        guard let tab = surface.shown, let session = tab.sessions.first(where: { $0.content === view }) else { return }
        tab.focus(session, clicked: true)
        userTook(session)
        if session.isApp { AppShowAccess.shared.noteClick(session.id) }
    }
}
