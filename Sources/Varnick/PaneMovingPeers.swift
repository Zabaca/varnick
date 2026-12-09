import AppKit
import VarnickPeer

// Moving a pane of a paired Mac's tab (option 01 of `panes-cant-leave-their-tab`, slice 3). The machine that hosts the tabs moves the pane, with the same `movePane` path and `PaneMove`
// rules as its own user's move; the Mac in control of both tabs asks (`moveOnHost`, the request `movePane`) and shows the move once the host has made it, as the same session: nothing here
// closes, ends or starts a pane of the host. A pane never crosses machines (`PaneMove.refusal`).

extension LauncherModel {
    // MARK: Asking the host (the viewing Mac)

    /// `moved` of `source`, a tab of a paired Mac, goes into `target` (another of that Mac's tabs, at `place`) or into a tab of its own (`target` nil). The checks were made by the caller; the
    /// host makes them again. Nothing changes here until the host has answered: both tabs are held (the layout lock, and no listing is believed), so no other change is asked of the host
    /// about them meanwhile. On success `apply` shows the move here (it says whether it could); on a failure the pane says why, and either way the host's next listing, asked at once,
    /// is what the tabs end up following: a request that timed out may still have been made there.
    func moveOnHost(_ moved: ClaudeSession, from source: ClaudeTab, into target: ClaudeTab?, at place: PaneMove.Place?, apply: @escaping (PeerReply) -> Bool) {
        guard let host = source.host else { return }
        let ids = [source.id] + (target.map { [$0.id] } ?? [])
        let paneID = moved.id, machine = PeerManager.shared.name(of: host)
        let ask = PeerMoveAsk(into: target?.id.uuidString, place: place)
        let wantsTarget = target != nil
        for id in ids {
            movingOnHost.insert(id)
            beginLayoutChange(of: id)
        }
        Task { [weak self, weak source, weak target, weak moved] in
            let result = await PeerManager.shared.movePane(paneID, in: ids[0], ask, on: host)
            guard let self else { return }
            var failure: String?
            switch result {
            case .failure(let refusal):
                NSLog("Varnick: \(machine) wouldn't move pane \(paneID.uuidString.lowercased()): \(refusal.message)")
                if PeerManager.unknownRequest(refusal) {
                    failure = "\(machine) runs an older Varnick that can't move panes. Update it from its row in Settings › Peers."
                } else if refusal.message == "Didn't answer in time" {
                    failure = "\(machine) didn't answer in time. If it made the move, the tabs here follow its next listing."
                } else {
                    failure = refusal.message
                }
            case .success(let reply):
                // The tabs may have changed while it was away (one closed, the pane gone): then nothing is applied here, and the listing says where the pane is.
                var applied = false
                if let source, let moved, tabs.contains(where: { $0 === source }), source.contains(moved), !wantsTarget || target.map({ tab in self.tabs.contains { $0 === tab } && !tab.contains(moved) }) == true {
                    applied = apply(reply)
                }
                if !applied { NSLog("Varnick: \(machine) moved pane \(paneID.uuidString.lowercased()); this Mac's tabs left it to the next listing") }
            }
            for id in ids {
                movingOnHost.remove(id)
                endLayoutChange(of: id)
            }
            if let failure { moved?.showRefusal(failure, seconds: 12) }
            await followShownHostTab()
        }
    }

    // MARK: Answering a peer (the host)

    /// A peer's `movePane`: the machine in control of a tab of this Mac asks for a pane of it to move to another tab of this Mac, or into a tab of its own. The asker must control both tabs, as
    /// for `arrange`; this Mac's own user could not move a pane of either (the layout lock), so the control check stands in for it. The move is `performMove`, with nothing brought forward,
    /// no picker or list of this Mac's user's closed and no focus changed, and a tab of its own lands by the landing rule (`appendUnaimed`): this Mac's windows and Spaces are this Mac's alone.
    /// A request met twice answers as the first did. Only a Mac in the list reaches this (`PeerProtocol.isMacsOnly`), and nothing a session can call does.
    func hostMovePane(_ request: PeerRequest, by peer: String) async -> PeerReply {
        let here = PeerIdentity.name ?? "this Mac"
        guard let sourceID = request.tab.flatMap(UUID.init(uuidString:)), let paneID = request.pane.flatMap(UUID.init(uuidString:)), let plan = request.move?.plan else {
            return .failure("The request needs a tab, a pane and where it goes")
        }
        var intoID: UUID?
        var place: PaneMove.Place?
        if case .join(let tab, let at) = plan { (intoID, place) = (UUID(uuidString: tab), at) }
        /// A pane the first request already moved, met again: the same success.
        func settled() -> PeerReply? {
            guard let now = tabs.first(where: { $0.host == nil && $0.sessions.contains { $0.id == paneID } }),
                  PaneMove.alreadyMoved(into: request.move?.into, now: now.id.uuidString, panes: now.sessions.count) else { return nil }
            var reply = PeerReply.success()
            if request.move?.into == nil { reply.tab = now.id.uuidString.lowercased() }
            return reply
        }
        guard let source = tabs.first(where: { $0.id == sourceID && $0.host == nil }), let moved = source.sessions.first(where: { $0.id == paneID }) else {
            return settled() ?? .failure("That pane isn't in that tab on \(here) any more")
        }
        var target: ClaudeTab?
        if let intoID {
            guard intoID != sourceID else { return .failure("That is the pane's own tab") }
            guard let found = tabs.first(where: { $0.id == intoID && $0.host == nil }) else { return settled() ?? .failure("That tab isn't open on \(here)") }
            guard !found.contains(moved) else { return settled() ?? .failure("That pane is in that tab already") }
            target = found
        }
        if let denied = await refusalUnlessControlled(source, by: peer) { return denied }
        if let target, let denied = await refusalUnlessControlled(target, by: peer) { return denied }
        // The checks awaited the labels: the tabs and the pane are looked at again before anything is changed.
        guard tabs.contains(where: { $0 === source }), source.contains(moved), target.map({ tab in tabs.contains { $0 === tab } && !tab.contains(moved) }) ?? true else {
            return settled() ?? .failure("The tabs changed on \(here) while the move was being checked: ask again")
        }
        if let reason = moveRefusal(of: moved, from: source, into: target, askedBy: peer) { return .failure(reason) }
        if let target, let place {
            if let reason = performMove(moved, from: source, to: .place(target, place), below: false, askedBy: peer) { return .failure(reason) }
            return .success()
        }
        // A tab of its own: a pane alone in its tab is one already.
        guard source.sessions.count > 1 else { return settled() ?? .failure("That pane is alone in its tab: it is a tab of its own") }
        var reply = PeerReply.success()
        reply.tab = standAlone(moved, from: source, in: nil).id.uuidString.lowercased()
        return reply
    }
}
