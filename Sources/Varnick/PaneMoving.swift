import AppKit
import VarnickPeer

// Moving a pane to another tab (option 01 of `panes-cant-leave-their-tab`, slice 1: the picker, `askMovePane`). The pane carries on as it was: nothing is started, ended or resumed,
// and its view is the one its session holds, which the new tab's container takes (where-it-breaks, Windows). The rules that need no tab are `PaneMove` (Packages/VarnickPeer,
// `make check-move`); this is the one place a pane changes tab.

extension LauncherModel {
    // MARK: What the checks read

    /// What `PaneMove` needs to know of a tab. Unavailable: its closing has begun (a Done or a × under way), it is a run nobody opened or the voice session's.
    func moveFacts(of tab: ClaudeTab) -> PaneMove.TabFacts<ObjectIdentifier> {
        PaneMove.TabFacts(id: ObjectIdentifier(tab), window: surface(of: tab).id, panes: tab.sessions.count, host: tab.host, lock: layoutLockReason(of: tab),
                          unavailable: closing[tab.id] != nil || tab.isHiddenRun || tab.sessions.contains { $0.record.isVoice })
    }

    // MARK: The move

    /// Moves `moved` out of `source` into `target`: another tab (beside the tab's focused pane, or below it), a tab of its own in a window, or a tab of its own in a new window. The one
    /// way a pane changes tab. The checks come first and refuse on the pane, so nothing has changed when one does; then, in this one turn of the main actor, maximize lets go in both
    /// tabs, the source is laid out without the pane and the target with it, the target is shown through `activate` with the pane focused, and the model saves once.
    func movePane(_ moved: ClaudeSession, from source: ClaudeTab, to target: MoveTarget, below: Bool) {
        guard tabs.contains(where: { $0 === source }), source.contains(moved) else { return }
        var facts = moveFacts(of: source)
        // A tab of one pane that goes to a tab of its own is the tab moving, which a lock on its layout doesn't stop (Move tab refuses nothing).
        if source.sessions.count == 1 {
            switch target {
            case .newTab, .newWindow: facts.lock = nil
            default: break
            }
        }
        if let reason = PaneMove.refusal(of: facts, pane: moved.label, machine: source.host.map { PeerManager.shared.name(of: $0) }) { return moved.showRefusal(reason) }
        switch target {
        case .tab(let into):
            guard into !== source, tabs.contains(where: { $0 === into }) else { return }
            let other = moveFacts(of: into)
            guard other.host == facts.host else { return moved.showRefusal("\(moved.label) runs on this Mac: it can join only this Mac's tabs.") }
            if let reason = PaneMove.refusal(of: other, pane: moved.label, machine: into.host.map { PeerManager.shared.name(of: $0) }) { return moved.showRefusal(reason) }
            join(moved, from: source, into: into, below: below)
        case .newTab(let surface):
            intoTabOfItsOwn(moved, from: source, in: surface)
        case .newWindow(let display):
            // The window is made once the move is sure to happen.
            intoTabOfItsOwn(moved, from: source, in: openWindow(on: display))
        case .window, .panel:
            return
        }
    }

    /// The pane joins `target` beside its focused pane, or below it, and `source` closes if that was its last pane.
    private func join(_ moved: ClaudeSession, from source: ClaudeTab, into target: ClaudeTab, below: Bool) {
        let movedID = moved.id.uuidString.lowercased()
        var sessions = target.sessionsByID
        sessions[movedID] = moved
        // The layouts, worked out and the target's tree built before anything is touched: a move that can't be made leaves both tabs as they were, and says so.
        guard let arrangement = PaneMove.arrange(movedID, from: source.root.layout.idLayout, into: target.root.layout.idLayout,
                                                 at: .besideFocused(target.focused.id.uuidString.lowercased(), below: below)),
              PaneNode.build(arrangement.target, sessions: sessions) != nil else {
            NSLog("Varnick: no layout holds pane \(movedID) in tab \(target.id.uuidString.lowercased()): the move was refused")
            return moved.showRefusal("That tab's layout couldn't take the pane. Nothing was moved.")
        }
        pendingSplit = nil
        surface(of: source).strip.closeList()
        surface(of: target).strip.closeList()
        source.restore()
        target.restore()
        // The origin of the tab it joins (before it joins), and the marks a session left on it: a move is the user's act.
        let oldOrigin = moved.record.origin
        let origin = PaneMove.origin(of: oldOrigin, joining: target.sessions.filter(\.runsInZmx).map(\.record.origin))
        userTakes(moved, leaving: source, joining: target)
        moved.takeOrigin(origin)
        let emptied = arrangement.source == nil
        if !emptied { _ = source.remove(moved, focusing: false) }
        target.rearrange(to: arrangement.target, using: sessions)
        target.objectWillChange.send()   // the strip measures the pane count
        target.select(moved)
        // The conversation is the target's now, and a tab left with nothing hands over what it held, after it (newest first, at most 50).
        if moved.isClaude { hold(moved.record.conversationID, title: moved.record.title, folder: moved.record.directory, in: target) }
        if emptied {
            target.history = TabHistory.appending(target.history, source.history)
            for held in source.history { claim(held.conversation, for: target.id) }
            dropMovedOutTab(source)
        }
        settleMove(of: moved, into: target, origin: (oldOrigin, origin))
    }

    /// The pane becomes a tab of its own in `surface`: the tab itself moves when it is the pane's only one.
    private func intoTabOfItsOwn(_ moved: ClaudeSession, from source: ClaudeTab, in surface: TabSurface) {
        guard source.sessions.count > 1 else { return move(source, to: surface) }
        pendingSplit = nil
        surface.strip.closeList()
        self.surface(of: source).strip.closeList()
        source.restore()
        userTakes(moved, leaving: source, joining: nil)
        _ = source.remove(moved, focusing: false)
        let tab = makeTab(PaneNode(session: moved), focused: moved)
        tab.windowID = WindowTabs.landing(surface.id, windows: windowIDs)
        // A window ⌘⇧N made and not yet filled is an ordinary window with a tab in it.
        surface.isNew = false
        tabs.append(tab)
        settleMove(of: moved, into: tab, origin: nil)
    }

    /// A move is the user's act: the pane is theirs, as a focus makes it, and every mark naming it is cleared in both tabs, so it never gives a session the right to end a tab or
    /// close a pane (a `pane_open`'s mark would otherwise read as a `tab_open`'s once its opener leaves the tab).
    private func userTakes(_ moved: ClaudeSession, leaving source: ClaudeTab, joining target: ClaudeTab?) {
        _ = moved.clearOpenedBy()
        for pane in source.sessions + (target?.sessions ?? []) where pane !== moved { _ = pane.clearOpenedBy(naming: moved.id) }
    }

    /// A tab whose last pane moved to another tab goes: it ended nothing, so it is in no Recent, ended card or Completed. Nothing points at it, and its window shows the neighbour
    /// the strip gives, else nothing (an empty window; the panel's search). Its history was handed over by the caller.
    func dropMovedOutTab(_ tab: ClaudeTab) {
        let home = surface(of: tab)
        home.strip.closeList()
        if renamingTab === tab { renamingTab = nil }
        // The neighbour in the strip it leaves, worked out before the tab goes (`WindowTabs.shown`), shown the one way, without taking the keyboard.
        let listing = home.strip.tabs
        let next = listing.firstIndex { $0 === tab }.flatMap { WindowTabs.shown(afterRemoving: $0, from: listing) }
        if home.shown === tab {
            if let next { activate(next, keepingBoard: true, bringing: false) } else { home.shown = nil }
        }
        closing[tab.id] = nil
        tabs.removeAll { $0 === tab }
        sessionSelection = min(sessionSelection, max(0, shownTabs.count - 1))
    }

    /// After a move: strips, one save, search's tab of the conversations that moved, the target shown with the pane focused, the zmx label, and a look a moment later that the pane's
    /// view came across.
    private func settleMove(of moved: ClaudeSession, into target: ClaudeTab, origin: (old: String?, new: String?)?) {
        refreshStrips()
        saveSessions()
        // At once, as a rename or a close writes them, so a tab closed before the next sync still groups its conversations.
        HistorySync.keepTabs(SessionTabs.entries(of: target.id, name: target.name, history: target.history, records: target.root.layout.records), databasePath: store.path)
        activate(target)
        if surface(of: target).isPanel { showSpace(panelSurface, false) }
        if let origin, moved.runsInZmx, Zmx.isAvailable, PaneMove.relabels(from: origin.old, to: origin.new) { relabel(moved, origin: origin.new) }
        verifyArrival(of: moved, in: target)
    }

    /// Writes the new tab's origin on the pane's zmx session. A failure is said on the pane, since a tab made for another machine then wouldn't end whole when that machine closes it.
    /// A session zmx has no label for is not running: its label is written when it starts, from the record.
    private func relabel(_ moved: ClaudeSession, origin: String?) {
        let name = Zmx.sessionName(moved.id)
        Task { [weak moved] in
            let done = await Task.detached { Zmx.labels(of: name) == nil || Zmx.setOrigin(name, to: origin) }.value
            guard !done else { return }
            NSLog("Varnick: zmx wouldn't relabel session \(name) with the origin of the tab it moved to")
            moved?.showRefusal("Moved, but zmx wouldn't relabel this session for its new tab. If another Mac asked for that tab, its Close may release this pane instead of ending it.", seconds: 20)
        }
    }

    /// A second after the move: a pane shown in a window that is up has its view in a window. A page or terminal that didn't come across (a Chromium page in another window is unproven by
    /// running) says so on the pane and in the log, rather than sitting blank.
    private func verifyArrival(of moved: ClaudeSession, in tab: ClaudeTab) {
        Task { [weak self, weak moved, weak tab] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, let moved, let tab, tab.contains(moved), self.isShownInVisibleWindow(tab), self.isOnScreen(moved, in: tab),
                  moved.content.window == nil else { return }
            NSLog("Varnick: pane \(moved.id.uuidString.lowercased()) (\(moved.kind)) has no window a second after it moved to another tab")
            moved.showRefusal("This pane didn't come across with the move: its view isn't in the window. Close it and open it again, or move it back.", seconds: 20)
        }
    }

    /// The pane is one the tab draws (a maximized pane hides the others, and a pane showing a card or an exited app has no view of its own in it).
    private func isOnScreen(_ pane: ClaudeSession, in tab: ClaudeTab) -> Bool {
        (tab.maximizedPane.map { $0 === pane } ?? true) && !pane.appExited && !pane.staysOnHost && pane.awayNote == nil
    }
}
