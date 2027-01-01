import Carbon
import Combine
import VarnickPeer
import SwiftUI

// The project, agent and peer lists the prompt resolves words against, and the project index.
extension LauncherModel {
    /// Agents of the folder the session would start in, read again when that changes.
    func loadAgents() {
        let folder = claudeFolderForDisplay
        guard folder != agentsFolder else { return }
        agentsFolder = folder
        agents = Agent.available(in: folder)
    }

    /// Asks a peer for its projects and keeps them in `peerProjects`; why not, when it can't.
    private func askProjects(of peer: Peer) async -> PeerManager.Refusal? {
        switch await PeerManager.shared.projects(on: peer.id) {
        case .success(let found):
            peerProjects[peer.id] = found.map { Project(path: $0.path, lastUsed: $0.lastUsed) }
            return nil
        case .failure(let refusal): return refusal
        }
    }

    /// Asks each peer for its projects once, the first time a row needs them (an open session, a Recent
    /// entry or a pane on it). A failed ask is quiet and waits out that peer's own `peerRowRetryAt`.
    func loadProjectsForRows() {
        let used = Set(tabs.flatMap(\.sessions).compactMap(\.record.host))
        for peer in PeerManager.shared.peers where PeerManager.shared.status[peer.id] == .answered {
            guard peerProjects[peer.id] == nil, !peerProjectsForRows.contains(peer.id), Date() >= peerRowRetryAt[peer.id] ?? .distantPast,
                  used.contains(peer.id) || !(peerOpenSessions[peer.id] ?? []).isEmpty || !(peerRecent[peer.id] ?? []).isEmpty
            else { continue }
            peerProjectsForRows.insert(peer.id)
            Task { [weak self] in
                let refusal = await self?.askProjects(of: peer)
                guard let self else { return }
                self.peerProjectsForRows.remove(peer.id)
                if refusal != nil {
                    self.peerRowRetryAt[peer.id] = Date().addingTimeInterval(Self.peerRetryDelay)
                } else if self.claudePeer?.id == peer.id {
                    // The prompt skipped its own ask while this one was out; it has its answer now.
                    self.peerProjectsAsked = peer.id
                }
            }
        }
    }

    /// The projects and agents of the peer the prompt names, asked of that Mac once per prompt
    /// (agents again when the project changes), off the main actor. The last answer shows meanwhile.
    func loadPeerLists() {
        guard let peer = claudePeer else { return }
        // A failed ask is forgotten, so the next keystroke asks again, but not before a few seconds
        // have passed: an unreachable Mac would otherwise cost an ssh attempt per key.
        guard Date() >= peerRetryAt else { return }
        // A row's ask of this peer that is out already answers it (see `loadProjectsForRows`).
        if peerProjectsAsked != peer.id, !peerProjectsForRows.contains(peer.id) {
            peerProjectsAsked = peer.id
            claudeError = nil
            peerProjectsTask?.cancel()
            peerProjectsLoading = true
            peerProjectsTask = Task { [weak self] in
                let refusal = await self?.askProjects(of: peer)
                guard !Task.isCancelled, let self else { return }
                self.peerProjectsLoading = false
                if let refusal {
                    // Only while the prompt still names this peer: it may have moved on while the ask was out.
                    if self.claudePeer?.id == peer.id { self.setClaudeError(refusal.message, from: peer) }
                    self.peerProjectsAsked = nil
                    self.peerRetryAt = Date().addingTimeInterval(Self.peerRetryDelay)
                }
            }
        }
        let key = agentsKey(for: peer)
        guard peerAgentsAsked != key else { return }
        peerAgentsAsked = key
        peerAgentsTask?.cancel()
        peerAgentsLoading = true
        var request = PeerRequest(.agents)
        request.folder = claudeProject?.path
        peerAgentsTask = Task { [weak self] in
            let result = await PeerManager.shared.send(request, to: peer.id)
            guard !Task.isCancelled, let self else { return }
            self.peerAgentsLoading = false
            switch result {
            case .success(let reply):
                self.peerAgents[key] = (reply.agents ?? []).map { Agent(name: $0.name, description: $0.description, project: $0.project) }
            case .failure:
                self.peerAgentsAsked = nil
                self.peerRetryAt = Date().addingTimeInterval(Self.peerRetryDelay)
            }
        }
    }

    /// Off the main thread: walking the project folders can take seconds. The last scan's list is used meanwhile.
    /// One walk at a time: asked again for the folders being walked, it is that walk.
    func scanProjects(_ roots: [String]) {
        guard scanningRoots != roots else { return }
        projectScan?.cancel()
        scanningRoots = roots
        projectScan = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { Project.scan(roots: roots) }.value
            guard !Task.isCancelled, let self else { return }
            self.scanningRoots = nil
            self.keepProjects(found, of: roots)
        }
    }

    /// The one writer of `projects`: a scan's list, with the folders it is of.
    func keepProjects(_ found: [Project], of roots: [String]) {
        if found != projects { projects = found }
        projectsRoots = roots
        rebuildProjectIndex()
    }

    /// Returns once the project scan under way and the index built from it are done: `--ask` waits for them, a spoken request in the
    /// app doesn't.
    func projectIndexReady() async {
        await projectScan?.value
        await indexBuild?.value
    }

    func rebuildProjectIndex() {
        let (projects, path) = (self.projects, store.path)
        indexBuild?.cancel()
        indexBuild = Task { [weak self] in
            let built = await Task.detached(priority: .utility) {
                ProjectIndex.build(projects: projects, sessions: FavoritesStore.sessionFolders(databasePath: path))
            }.value
            guard !Task.isCancelled, let self else { return }
            self.projectIndex = built
        }
    }
}
