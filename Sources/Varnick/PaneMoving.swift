import AppKit
import VarnickPeer

// Moving a pane to another tab (option 01 of `panes-cant-leave-their-tab`, slice 1: the picker, `askMovePane`). This is the one place a pane changes tab; the rules that need no tab
// are `PaneMove`, and what a move must keep is in where-it-breaks ("A pane changes tab in one place"). A pane of a paired Mac's tab is moved by that Mac, which makes the same move
// (`moveOnHost` asks it and `hostMovePane` answers, in `PaneMovingPeers.swift`).

extension LauncherModel {
    // MARK: What the checks read

    /// What `PaneMove` needs to know of a tab. Unavailable: its closing has begun (a Done or a × under way), it is a run nobody opened or the voice session's. For a host answering a peer
    /// (`peer`), the layout lock is what it checked already: the tab is controlled by that peer, whom the lock keeps this Mac's own user from moving a pane for.
    func moveFacts(of tab: ClaudeTab, askedBy peer: String? = nil) -> PaneMove.TabFacts<ObjectIdentifier> {
        PaneMove.TabFacts(id: ObjectIdentifier(tab), window: surface(of: tab).id, panes: tab.hostPaneCount, host: tab.host, lock: peer == nil ? layoutLockReason(of: tab) : nil,
                          unavailable: closing[tab.id] != nil || tab.isHiddenRun || tab.sessions.contains { $0.record.isVoice })
    }

    // MARK: The move

    /// Why `moved` of `source` can't go into the tab `target` (nil target: a tab of its own or a window, which only the pane's own tab can refuse). What the picker's choice, a drop and the
    /// drag's ghost all read (`PaneMove.refusal`).
    func moveRefusal(of moved: ClaudeSession, from source: ClaudeTab, into target: ClaudeTab?, askedBy peer: String? = nil) -> String? {
        let facts = moveFacts(of: source, askedBy: peer), machine = source.host.map { PeerManager.shared.name(of: $0) }
        if moved.isHereOnly { return "A window a page opened stays in its tab: only this Mac has it, not \(machine ?? "its host")." }
        guard let target else { return PaneMove.refusal(of: facts, pane: moved.label, machine: machine) }
        return PaneMove.refusal(of: facts, pane: moved.label, machine: machine, joining: moveFacts(of: target, askedBy: peer), targetMachine: target.host.map { PeerManager.shared.name(of: $0) })
    }

    /// Moves `moved` out of `source` into `target`: another tab (beside the tab's focused pane, or below it; or at the place a drop says), a tab of its own in a window (at a place among the
    /// tabs, for a drop), or one in a new window. The checks refuse on the pane before anything changes; the rest is one turn of the main actor. A pane of another machine's tab is moved by
    /// that machine, which is asked first: nothing changes here until it has answered.
    func movePane(_ moved: ClaudeSession, from source: ClaudeTab, to target: MoveTarget, below: Bool) {
        if let reason = performMove(moved, from: source, to: target, below: below, askedBy: nil) { moved.showRefusal(reason) }
    }

    /// `movePane`, returning the refusal, for a host answering a peer (`peer`, whom the control check was made for): nothing is brought forward or closed here. Joins a tab only; a tab of its own is `standAlone`'s.
    func performMove(_ moved: ClaudeSession, from source: ClaudeTab, to target: MoveTarget, below: Bool, askedBy peer: String?) -> String? {
        guard tabs.contains(where: { $0 === source }), source.contains(moved) else { return nil }
        switch target {
        case .tab(let other):
            return moveInto(moved, from: source, into: other, at: .besideFocused(other.focused.id.uuidString.lowercased(), below: below), askedBy: peer)
        case .place(let other, let place):
            return moveInto(moved, from: source, into: other, at: place, askedBy: peer)
        case .newTab(let surface):
            return moveToTabOfItsOwn(moved, from: source) { [self] quietly in windowFor(surface, quietly: quietly) }
        case .newTabAt(let surface, let gap):
            return moveToTabOfItsOwn(moved, from: source, atGap: gap) { [self] quietly in windowFor(surface, quietly: quietly) }
        case .newWindow(let display):
            // The window is made once the move is sure to happen, in the Space it was asked in while that is there.
            let asked = currentSpaceID
            return moveToTabOfItsOwn(moved, from: source) { [self] quietly in openWindow(on: display, in: askedSpace(asked, quietly: quietly), quietly: quietly) }
        case .newWindowAt(let wanted):
            let asked = currentSpaceID
            return moveToTabOfItsOwn(moved, from: source) { [self] quietly in openWindow(wanted: wanted, in: askedSpace(asked, quietly: quietly), quietly: quietly) }
        case .window:
            return nil
        }
    }

    /// The window the move was asked for: when the answer came late (`quietly`), nil if it has closed meanwhile (the landing rule then gives the tab one).
    private func windowFor(_ surface: TabSurface, quietly: Bool) -> TabSurface? {
        guard quietly, !surface.isStage, !windowSurfaces.contains(where: { $0 === surface }) else { return surface }
        return nil
    }

    /// The Space a window made for a late answer (`quietly`) opens in: the one the move was asked in while it exists, else the current one. Nil (the current one) for an answer in time.
    private func askedSpace(_ asked: UUID, quietly: Bool) -> UUID? {
        quietly && spaces.contains { $0.id == asked } ? asked : nil
    }

    private func moveInto(_ moved: ClaudeSession, from source: ClaudeTab, into other: ClaudeTab, at place: PaneMove.Place, askedBy peer: String?) -> String? {
        guard other !== source, tabs.contains(where: { $0 === other }) else { return nil }
        if let reason = moveRefusal(of: moved, from: source, into: other, askedBy: peer) { return reason }
        // A swap would send that window to the pane's tab.
        if case .swap(let with) = place, other.sessionsByID[with.lowercased()]?.isHereOnly == true {
            return "A window a page opened stays in its tab: swap with another pane."
        }
        // A pane of another machine's tab is that machine's to move: it makes the move, and this Mac's view takes it once the machine has answered.
        if source.host != nil {
            // Worked out together: what the host is asked, and what shows here once it has made the move.
            let (sent, here) = PaneMove.hostPlace(place, of: moved.id.uuidString.lowercased(), into: other.root.layout.idLayout, openers: other.hereOnlyOpeners)
            moveOnHost(moved, from: source, into: other, at: sent) { [self] _, quietly in
                // Shown where it was dropped: the host takes the dividers as they are here, or its next listing would put its own back.
                if here != sent, join(moved, from: source, into: other, at: here, askedBy: nil, quietly: quietly) == nil {
                    arrangeOnHost(other)
                    return true
                }
                // The host's place, also when the pane `here` names closed while the host answered: a refused join changes nothing.
                return join(moved, from: source, into: other, at: sent, askedBy: nil, quietly: quietly) == nil
            }
            return nil
        }
        return join(moved, from: source, into: other, at: place, askedBy: peer)
    }

    /// The pane joins `target` at `place`, and `source` closes if that was its last pane. The picker's place is beside the target's focused pane, or below it. At the centre of one of
    /// the target's panes (`.swap`) the two panes trade tabs and places, and neither tab closes. Returns why it couldn't be made, with both tabs as they were. `quietly` shows nothing
    /// (the host's answer came late). A paired Mac's tabs keep no history here: it is that Mac's.
    func join(_ moved: ClaudeSession, from source: ClaudeTab, into target: ClaudeTab, at place: PaneMove.Place, askedBy peer: String?, quietly: Bool = false) -> String? {
        let movedID = moved.id.uuidString.lowercased()
        var sessions = target.sessionsByID, sourceSessions = source.sessionsByID
        sessions[movedID] = moved
        // A swap's other pane leaves the target as the pane joins it and takes the pane's place in the source: the sessions each tab is laid out with.
        var traded: ClaudeSession?
        if case .swap(let with) = place {
            traded = sessions.removeValue(forKey: with.lowercased())
            sourceSessions.removeValue(forKey: movedID)
            if let traded { sourceSessions[with.lowercased()] = traded }
        }
        // With the host's last pane gone, the source is gone too, whatever this Mac added to it.
        let takesAll = traded == nil && source.isLastOnHost(moved)
        // The layouts, worked out and both trees built before anything is touched: a move that can't be made leaves both tabs as they were, and says so.
        guard let arrangement = PaneMove.arrange(movedID, from: takesAll ? .leaf(movedID) : source.root.layout.idLayout, into: target.root.layout.idLayout, at: place),
              PaneNode.build(arrangement.target, sessions: sessions) != nil,
              arrangement.source.map({ PaneNode.build($0, sessions: sourceSessions) != nil }) ?? true else {
            NSLog("Varnick: no layout holds pane \(movedID) in tab \(target.id.uuidString.lowercased()): the move was refused")
            return "That tab's layout couldn't take the pane. Nothing was moved."
        }
        // What this Mac's own user has open (a split picker, a strip's list) is theirs to close: their own move closes it, and one made for a peer, or an answer that came late
        // (`quietly`), closes only what is about the two tabs.
        if peer == nil, !quietly {
            pendingSplit = nil
            surface(of: source).strip.closeList()
            surface(of: target).strip.closeList()
        } else {
            closePickers(about: source)
            closePickers(about: target)
        }
        source.restore()
        target.restore()
        // The origin of the tab it joins (before it joins; a traded pane's own place is no longer there to give one), and the marks a session left on it: a move is the user's act.
        let oldOrigin = moved.record.origin
        let origin = PaneMove.origin(of: oldOrigin, joining: target.sessions.filter { $0 !== traded && $0.runsInZmx }.map(\.record.origin))
        var tradedOrigin: (old: String?, new: String?)?
        if let traded {
            let next = PaneMove.origin(of: traded.record.origin, joining: source.sessions.filter { $0 !== moved && $0.runsInZmx }.map(\.record.origin))
            tradedOrigin = (traded.record.origin, next)
            userTakes(traded, leaving: target, joining: source)
            traded.takeOrigin(next)
        }
        userTakes(moved, leaving: source, joining: target)
        moved.takeOrigin(origin)
        let emptied = arrangement.source == nil
        let sourceLostFocus = source.focused === moved
        if traded != nil, let next = arrangement.source {
            source.rearrange(to: next, using: sourceSessions)
        } else if !emptied {
            _ = source.remove(moved, focusing: false)
        }
        target.rearrange(to: arrangement.target, using: sessions)
        // The strips measure the pane counts.
        target.objectWillChange.send()
        source.objectWillChange.send()
        // Where the pane was, the one that came takes the tab's focus, without the keyboard: that goes with the moved pane. A peer's move leaves the target's focus as it was: nobody
        // here asked for it.
        if let traded, sourceLostFocus { source.select(traded) }
        if peer == nil { target.select(moved) }
        // The conversation is the target's now, and a tab left with nothing hands over what it held, after the target's own (not newest first overall). What the cap of 50 drops is in
        // no tab's history: the source goes with it, and search's `session_tabs` keeps naming that tab.
        let kept = source.host == nil
        if kept, moved.isClaude { hold(moved.record.conversationID, title: moved.record.title, folder: moved.record.directory, in: target) }
        if kept, let traded, traded.isClaude { hold(traded.record.conversationID, title: traded.record.title, folder: traded.record.directory, in: source) }
        if emptied, kept {
            target.history = TabHistory.appending(target.history, source.history)
            for held in source.history where target.history.contains(where: { $0.conversation == held.conversation }) { claim(held.conversation, for: target.id) }
        }
        if emptied { dropMovedOutTab(source, quietly: peer != nil || quietly) }
        settleMove(of: moved, into: target, origin: (oldOrigin, origin), bringing: peer == nil && !quietly, alongside: traded.map { (pane: $0, tab: source, origin: tradedOrigin) })
        return nil
    }

    /// The pane becomes a tab of its own in the window `surface` gives: the tab itself moves when it is the pane's only one. Its origin stays as it was (`PaneMove.origin`). A drop on a strip
    /// puts it at `gap` among all the tabs (`moveTab`).
    /// `surface` gives the window, made now if it is a new one; it is asked `quietly` when the host's answer came late (nil: no window, the landing rule's).
    private func moveToTabOfItsOwn(_ moved: ClaudeSession, from source: ClaudeTab, atGap gap: Int? = nil, in surface: @escaping (_ quietly: Bool) -> TabSurface?) -> String? {
        if let reason = moveRefusal(of: moved, from: source, into: nil) { return reason }
        guard source.hostPaneCount > 1 else {
            // Already a tab of its own: only its window changes, which is this Mac's alone, also for another machine's tab.
            guard let window = surface(false) else { return nil }
            move(source, to: window)
            if let gap { moveTab(source, toGap: gap) }
            return nil
        }
        guard source.host == nil else {
            // Another machine's tab: that machine makes the tab, and this Mac shows it in the window asked for once it has.
            moveOnHost(moved, from: source, into: nil, at: nil) { [self] reply, quietly in
                guard let id = reply.tab.flatMap(UUID.init(uuidString:)), !tabs.contains(where: { $0.id == id }) else { return false }
                standAlone(moved, from: source, in: surface(quietly), atGap: gap, id: id, inControl: source.inControl, quietly: quietly)
                return true
            }
            return nil
        }
        guard let window = surface(false) else { return nil }
        standAlone(moved, from: source, in: window, atGap: gap)
        return nil
    }

    /// `moved` leaves `source` and is a tab of its own: in `surface`, or with none (a host answering a peer, or a window that closed before a late answer) by the landing rule. `id` is the
    /// id the host gave the tab, for the view of it here. `quietly`: nothing is brought forward, and what this Mac's user has open stays unless it is about `source`.
    @discardableResult
    func standAlone(_ moved: ClaudeSession, from source: ClaudeTab, in surface: TabSurface?, atGap gap: Int? = nil, id: UUID? = nil, inControl: Bool = false, quietly: Bool = false) -> ClaudeTab {
        if let surface, !quietly {
            pendingSplit = nil
            surface.strip.closeList()
            self.surface(of: source).strip.closeList()
        } else {
            closePickers(about: source)
        }
        source.restore()
        userTakes(moved, leaving: source, joining: nil)
        // As in `join`: the host's last pane takes the tab with it.
        if source.isLastOnHost(moved) {
            dropMovedOutTab(source, quietly: quietly)
        } else {
            _ = source.remove(moved, focusing: false)
        }
        let tab = makeTab(PaneNode(session: moved), id: id, focused: moved)
        tab.inControl = inControl
        // A listing asked before the host made the tab doesn't list it, and mustn't be read as the host closing it.
        if id != nil { layoutActedAt[tab.id] = Date() }
        if let surface {
            tab.windowID = WindowTabs.landing(surface.id, windows: windowIDs)
            // A window ⌘⇧N made and not yet filled is an ordinary window with a tab in it.
            surface.isNew = false
            tabs.append(tab)
            if let gap { moveTab(tab, toGap: gap) }
            // A late answer brings nothing forward, so a window with nothing on screen shows the tab as it would one nobody aimed.
            if quietly { showIfAlone(tab) }
        } else {
            appendUnaimed(tab)
        }
        settleMove(of: moved, into: tab, origin: nil, bringing: surface != nil && !quietly)
        return tab
    }

    /// A move is the user's act: the pane is theirs, as a focus makes it, and every mark naming it is cleared in both tabs, so it never gives a session the right to end a tab or
    /// close a pane (a `pane_open`'s mark would otherwise read as a `tab_open`'s once its opener leaves the tab).
    private func userTakes(_ moved: ClaudeSession, leaving source: ClaudeTab, joining target: ClaudeTab?) {
        _ = moved.clearOpenedBy()
        for pane in source.sessions + (target?.sessions ?? []) where pane !== moved { _ = pane.clearOpenedBy(naming: moved.id) }
    }

    /// What this Mac's user has open that is about `tab` closes: the move picker over it, the split picker over it while it is the one shown, its rename. `includingStrip` also closes the
    /// list under its window's strip, which lists the window's tabs. What is about other tabs stays.
    func closePickers(about tab: ClaudeTab, includingStrip: Bool = false) {
        let home = surface(of: tab)
        if pendingMove?.tab === tab { pendingMove = nil }
        if pendingSplit != nil, pickerSurface === home, home.shown === tab { pendingSplit = nil }
        if renamingTab === tab { renamingTab = nil }
        if includingStrip { home.strip.closeList() }
    }

    /// A tab whose last pane moved to another tab goes: it ended nothing, so it is in no Recent, ended card or Completed. Nothing points at it, and its window shows the neighbour
    /// the strip gives, else nothing (an empty window; the panel's search). Its history was handed over by the caller. Whatever this Mac's user has open about it closes, and nothing
    /// else does (`quietly`, for a move another machine made). Its tree still holds the pane that left, which the tab it joined shows: the tab is in no window from here, and what
    /// reached it (a picker) is closed above and refused in `move(_:to:)` and `finishMove`, so no view of it is made.
    func dropMovedOutTab(_ tab: ClaudeTab, quietly: Bool = false) {
        let home = surface(of: tab)
        closePickers(about: tab, includingStrip: true)
        // The neighbour in the strip it leaves, worked out before the tab goes (`WindowTabs.shown`), shown the one way, without taking the keyboard.
        let listing = home.strip.tabs
        let next = listing.firstIndex { $0 === tab }.flatMap { WindowTabs.shown(afterRemoving: $0, from: listing) }
        if home.shown === tab {
            if let next { activate(next, keepingBoard: true, bringing: false, keepingPickers: quietly) } else { home.shown = nil }
        }
        closing[tab.id] = nil
        tabs.removeAll { $0 === tab }
        closeHereOnlyPanes(of: tab)
        sessionSelection = min(sessionSelection, max(0, shownTabs.count - 1))
    }

    /// After a move: strips, one save, search's tab of the conversations that moved, the target shown with the pane focused (`bringing`), the zmx label, and a look that the view came across.
    private func settleMove(of moved: ClaudeSession, into target: ClaudeTab, origin: (old: String?, new: String?)?, bringing: Bool,
                            alongside traded: (pane: ClaudeSession, tab: ClaudeTab, origin: (old: String?, new: String?)?)? = nil) {
        refreshStrips()
        saveSessions()
        // At once, as a rename or a close writes them, so a tab closed before the next sync still groups its conversations.
        for tab in [target] + (traded.map { [$0.tab] } ?? []) where tab.host == nil {
            HistorySync.keepTabs(SessionTabs.entries(of: tab.id, name: tab.name, history: tab.history, records: tab.root.layout.records), databasePath: store.path)
        }
        if bringing { activate(target) }
        for (pane, tab, origin) in [(moved, target, origin)] + (traded.map { [($0.pane, $0.tab, $0.origin)] } ?? []) {
            if let origin, pane.runsInZmx, Zmx.isAvailable, PaneMove.relabels(from: origin.old, to: origin.new) { relabel(pane, origin: origin.new) }
            verifyArrival(of: pane, in: tab)
        }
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
