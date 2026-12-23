import AppKit
import VarnickPeer

// Moving a pane of a paired Mac's tab (option 01 of `panes-cant-leave-their-tab`, slice 3): the host moves it, the Mac in control of both tabs asks (`moveOnHost`) and shows the move as
// the same session once the host has answered. Nothing here closes, ends or starts a pane of the host (where-it-breaks, "A pane of a paired Mac's tab moves through its host").

extension LauncherModel {
    // MARK: Asking the host (the viewing Mac)

    /// `moved` of `source`, a tab of a paired Mac, goes into `target` (another of that Mac's tabs, at `place`) or into a tab of its own (`target` nil). Nothing changes here until the host has
    /// answered, and both tabs are held meanwhile (the layout lock; no listing is believed). On success `apply` shows the move (it says whether it could, and is told to show nothing if the
    /// key window or Space changed meanwhile); on a failure the pane says why. Either way the host's next listing is asked for, since a request that timed out may still have been made there.
    func moveOnHost(_ moved: ClaudeSession, from source: ClaudeTab, into target: ClaudeTab?, at place: PaneMove.Place?, apply: @escaping (PeerReply, _ quietly: Bool) -> Bool) {
        guard let host = source.host else { return }
        let ids = [source.id] + (target.map { [$0.id] } ?? [])
        let paneID = moved.id, machine = PeerManager.shared.name(of: host)
        // A place beside a window a page opened here is named to the host as beside the pane behind it.
        var named = place
        if let target, case .beside(let pane, let axis, let first)? = place, let at = target.sessionsByID[pane.lowercased()] {
            named = .beside(target.hostKnown(at).id.uuidString.lowercased(), axis: axis, first: first)
        }
        let ask = PeerMoveAsk(into: target?.id.uuidString, place: named)
        let wantsTarget = target != nil
        let (keyWindow, space) = (keySurface.id, currentSpaceID)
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
                } else if PeerManager.timedOut(refusal) {
                    failure = "\(machine) didn't answer in time. If it made the move, the tabs here follow its next listing."
                } else {
                    failure = refusal.message
                }
            case .success(let reply):
                // The tabs may have changed while it was away (one closed, the pane gone): then nothing is applied here, and the listing says where the pane is.
                var applied = false
                if let source, let moved, tabs.contains(where: { $0 === source }), source.contains(moved), !wantsTarget || target.map({ tab in self.tabs.contains { $0 === tab } && !tab.contains(moved) }) == true {
                    applied = apply(reply, keySurface.id != keyWindow || currentSpaceID != space)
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

    /// A peer's `movePane`: the machine in control of both tabs moves a pane of one to the other, or into a tab of its own. The control check stands in for the layout lock that keeps this Mac's
    /// own user out of them; the move is `performMove` with nothing brought forward, and a tab of its own lands by the landing rule. A request met twice answers as the first did.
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
