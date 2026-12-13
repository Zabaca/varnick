import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Starting a Claude session from the prompt, here or on a paired Mac.
extension LauncherModel {
    /// ↩ in a prompt, with or without ⌘: opens the session the user moved to; else, unless a start on another Mac
    /// is pending, completes the highlighted suggestion while its word is still being typed (unless the word
    /// already spells it), else starts the session.
    func submitPrompt() {
        if let session = promptSession {
            openMatch(session)
            return
        }
        guard peerStarting == nil else { return }
        let shown = suggestions
        if let word = leadingWords.words.last, shown.indices.contains(suggestionSelection),
           token(for: shown[suggestionSelection]).caseInsensitiveCompare(word) != .orderedSame {
            completeSuggestion()
        } else {
            startClaude()
        }
    }

    /// The prompt line has the highlight, unless a session below it has.
    var promptLineSelected: Bool { promptSelection == nil }

    /// ⇥ / ↩ on a suggestion: replaces the word being typed with it, ready for the next word.
    func completeSuggestion() {
        let shown = suggestions
        guard let word = leadingWords.words.last, shown.indices.contains(suggestionSelection) else { return }
        query = String(query.dropLast(word.count)) + token(for: shown[suggestionSelection]) + " "
    }

    /// Starts a new tab for the prompt; existing tabs keep running.
    func startClaude() {
        // A prompt with a peer's word never starts here: a name that fits no peer or several, or a second
        // Mac, is refused, not taken for part of the message.
        guard peerWords.count <= 1 else {
            claudeError = "Name one Mac."
            return
        }
        if let word = peerWords.first {
            guard let peer = claudePeer else {
                claudeError = peers(answeringTo: word).isEmpty
                    ? "No paired peer answers to \(word). Pair one in Settings › Peers."
                    : "\(word) fits more than one peer. Pick one from the suggestions."
                return
            }
            return startOnPeer(peer)
        }
        claudeError = nil
        var record = Self.newRecord(prompt: claudeMessage, directory: claudeFolder)
        record.agent = claudeAgent?.name
        let session = makeSession(record, resuming: false, query: query)
        addTab(PaneNode(session: session))
    }

    /// Why a prompt can't start on `peer` yet: it has a `#project` or `@agent` word that this Mac's
    /// list of the peer's hasn't resolved, and the list is still coming or never came. Starting
    /// anyway would drop the word into the message and use the wrong folder or agent.
    private func peerListsPending(_ peer: Peer) -> String? {
        let words = leadingWords.words
        if words.contains(where: { $0.first == "#" }), claudeProject == nil,
           peerProjectsLoading || peerProjects[peer.id] == nil {
            return peerProjectsLoading ? "Still reading \(peer.name)'s projects. Try again in a moment."
                : claudeError ?? "\(peer.name)'s projects aren't known yet."
        }
        if words.contains(where: { $0.first == "@" }), claudeAgent == nil,
           peerAgentsLoading || peerAgents[agentsKey(for: peer)] == nil {
            return peerAgentsLoading ? "Still reading \(peer.name)'s agents. Try again in a moment."
                : claudeError ?? "\(peer.name)'s agents aren't known yet."
        }
        return nil
    }

    /// `^name …`: asks that Mac's Varnick to start the session and opens a pane here once it
    /// exists. The host's own Varnick runs claude, never an ssh login (ADR 0007). The wait shows on
    /// the prompt line; a refusal (zmx missing there, Varnick not running) shows in it too.
    private func startOnPeer(_ peer: Peer) {
        guard peerStarting == nil else { return }
        if let why = peerListsPending(peer) {
            setClaudeError(why, from: peer)
            return
        }
        claudeError = nil
        let typed = query
        let id = UUID()
        let start = PeerStart(id: id.uuidString.lowercased(), folder: claudeProject?.path, prompt: claudeMessage,
                              agent: claudeAgent?.name, skipPermissions: Settings.shared.skipPermissions, resume: nil)
        var request = PeerRequest(.start)
        request.by = PeerIdentity.id
        request.start = start
        peerStarting = peer.name
        Task { [weak self] in
            let result = await PeerManager.shared.send(request, to: peer.id, timeout: 40)
            guard let self else { return }
            self.peerStarting = nil
            switch result {
            case .failure(let refusal):
                // Only while the prompt still names this peer: it may have moved on while the host answered.
                if self.claudePeer?.id == peer.id { self.setClaudeError(refusal.message, from: peer) }
            case .success(let reply):
                var record = SessionRecord(id: id, prompt: start.prompt, title: "", directory: reply.folder ?? start.folder ?? "",
                                           startedAt: Date(), lastUsed: Date())
                record.agent = start.agent
                record.host = peer.id
                // A resume on the host later passes it again, as a local resume does.
                record.skipPermissions = start.skipPermissions
                // Opens at once unless the prompt moved on while the host was starting it.
                let waiting = self.query == typed && !self.boardShows && !self.showingResources
                // The tab here is the host's tab for it, under the host's id (ADR 0032).
                let tab = self.addTab(PaneNode(session: self.makeSession(record, resuming: false, query: typed)),
                                      id: reply.tab.flatMap(UUID.init(uuidString:)), show: waiting)
                tab.inControl = true
            }
        }
    }
}
