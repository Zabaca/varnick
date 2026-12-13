import Carbon
import Combine
import VarnickPeer
import SwiftUI

// What the prompt line means: its mode, the commands and suggestions typed after it, and the project, agent and peer a Claude prompt names.
extension LauncherModel {
    /// What the launcher does with a query, read from its first character (and for `:`, from the rest of it): a `?`, `!` or `:` after a space, or
    /// anywhere later, is part of a message.
    enum Mode: Equatable {
        /// Empty: the session list.
        case sessions
        /// Anything else: Enter hands it to Claude Code.
        case prompt
        /// Starts with `?`: searches history, bookmarks and sessions.
        case search
        /// Starts with `!`: lists Varnick's commands.
        case command
        /// Starts with `:` and what follows could be a Space's name (`Spaces.isQuery`): lists the Spaces, to switch to one or make one.
        case spaces
    }

    static func mode(of query: String) -> Mode {
        if query.isEmpty { return .sessions }
        if query.hasPrefix(searchPrefix) { return .search }
        if query.hasPrefix(commandPrefix) { return .command }
        if Spaces.isQuery(query) { return .spaces }
        return .prompt
    }

    var mode: Mode { Self.mode(of: query) }

    /// What a `?` search looks for: the query after the `?` and any spaces.
    var searchText: String { String(query.dropFirst(Self.searchPrefix.count)).trimmingCharacters(in: .whitespaces) }

    /// Commands for what's typed after `!`: the exact name first, then names starting with
    /// it, then names containing it.
    var commands: [LauncherCommand] {
        let typed = query.dropFirst(Self.commandPrefix.count).trimmingCharacters(in: .whitespaces).lowercased()
        func rank(_ command: LauncherCommand) -> Int? {
            command.names.compactMap { name -> Int? in
                if name == typed { return 0 }
                if name.hasPrefix(typed) { return 1 }
                return name.contains(typed) ? 2 : nil
            }.min()
        }
        return LauncherCommand.allCases.enumerated()
            .compactMap { i, command in rank(command).map { (rank: $0, i: i, command: command) } }
            .sorted { ($0.rank, $0.i) < ($1.rank, $1.i) }
            .map(\.command)
    }

    /// The message: the prompt without the leading `^host`, `#project` and `@agent` words that name
    /// a known Mac, project or agent. Any other "^", "#" or "@" word (a file mention) stays in it.
    var claudeMessage: String {
        let (words, rest, _) = leadingWords
        let peer = claudePeer, project = claudeProject, agent = claudeAgent
        var usedPeer = false, usedProject = false, usedAgent = false
        let kept = words.filter { word in
            if !usedPeer, let peer, word.hasPrefix(Self.peerPrefix), matches(peer, word) { usedPeer = true; return false }
            if !usedProject, let project, word.first == "#", matches(project, word) { usedProject = true; return false }
            if !usedAgent, let agent, word.first == "@", matches(agent, word) { usedAgent = true; return false }
            return true
        }
        return (kept.map(String.init) + [String(rest)]).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// `^name …` runs the session on that paired Mac, wherever among the leading words it comes: the projects
    /// and agents are that Mac's. A line naming two Macs names none (`startClaude` refuses it).
    var claudePeer: Peer? {
        guard peerWords.count == 1 else { return nil }
        let found = peers(answeringTo: peerWords[0])
        return found.count == 1 ? found[0] : nil
    }

    /// The leading `^` words: one names the Mac, more are refused.
    var peerWords: [Substring] { leadingWords.words.filter { $0.hasPrefix(Self.peerPrefix) } }

    func peers(answeringTo word: Substring) -> [Peer] {
        PeerManager.shared.peers.filter { $0.handles.contains(MachineWord.handle(word.dropFirst())) }
    }

    /// The projects a `#` word means: this Mac's, or the named peer's as it last said.
    private var activeProjects: [Project] {
        claudePeer.map { peerProjects[$0.id] ?? [] } ?? projects
    }

    private var activeAgents: [Agent] {
        claudePeer.map { peerAgents[agentsKey(for: $0)] ?? [] } ?? agents
    }

    /// Agents depend on the folder the session starts in, so a peer's are kept by Mac and folder.
    func agentsKey(for peer: Peer) -> String { peer.id + "|" + (claudeProject?.path ?? "") }

    /// `#name …` starts the session in that repo instead of Home.
    var claudeProject: Project? {
        for word in leadingWords.words where word.first == "#" {
            if let project = activeProjects.first(where: { matches($0, word) }) { return project }
        }
        return nil
    }

    /// `@name …` runs the session as that agent (one in the folder it starts in).
    var claudeAgent: Agent? {
        for word in leadingWords.words where word.first == "@" {
            if let agent = activeAgents.first(where: { matches($0, word) }) { return agent }
        }
        return nil
    }

    /// Where the session would start.
    var claudeFolder: String { claudeProject?.path ?? HomeFolder.madeAndTrusted() }

    /// The same for code that only reads it, which must not make Home.
    var claudeFolderForDisplay: String { claudeProject?.path ?? HomeFolder.path }

    /// Macs, projects or agents for the `^` / `#` / `@` word being typed (the last leading word, with
    /// nothing after it yet): names starting with it first, then names containing it.
    var suggestions: [Suggestion] {
        let (words, _, typing) = leadingWords
        guard typing, let word = words.last else { return [] }
        let typed = word.dropFirst().lowercased()
        /// Exact names first (so ↩ on a fully typed name starts rather than completes),
        /// then names starting with what's typed, then names containing it.
        func ranked<T>(_ items: [T], _ names: (T) -> [String]) -> [T] {
            func rank(_ item: T) -> Int? {
                let lowered = names(item).map { $0.lowercased() }
                if lowered.contains(typed) { return 0 }
                if lowered.contains(where: { $0.hasPrefix(typed) }) { return 1 }
                if !typed.isEmpty, lowered.contains(where: { $0.contains(typed) }) { return 2 }
                return nil
            }
            return items.enumerated()
                .compactMap { i, item in rank(item).map { (rank: $0, i: i, item: item) } }
                .sorted { ($0.rank, $0.i) < ($1.rank, $1.i) }
                .map(\.item)
        }
        let found: [Suggestion]
        if word.hasPrefix(Self.peerPrefix) {
            found = ranked(PeerManager.shared.peers) { $0.handles }.map(Suggestion.peer)
        } else if word.first == "#" {
            found = ranked(activeProjects) { [$0.name, "\($0.group)/\($0.name)"] }.map(Suggestion.project)
        } else {
            found = ranked(activeAgents) { [$0.name] }.map(Suggestion.agent)
        }
        return Array(found.prefix(Self.suggestionsShown))
    }

    /// What completing a suggestion types: `^name` for a Mac, `#name`, or `#group/name` when
    /// another project has the same name; `@name` for agents.
    func token(for suggestion: Suggestion) -> String {
        switch suggestion {
        case .peer(let peer): token(for: peer)
        case .project(let project): token(for: project)
        case .agent(let agent): "@" + agent.name
        }
    }

    private func token(for project: Project) -> String { token(for: project, among: activeProjects) }

    private func token(for project: Project, among projects: [Project]) -> String {
        let shared = projects.contains { $0.name == project.name && $0.path != project.path }
        return "#" + (shared ? "\(project.group)/\(project.name)" : project.name)
    }

    /// The prompt's words for a session, in its order: `^host` on another Mac, `#project` when its folder
    /// is one of that Mac's projects (a peer's as it last said), `@agent` when it has one.
    func pills(for record: SessionRecord) -> SessionPills {
        pills(folder: record.directory, agent: record.agent, host: record.host)
    }

    func pills(folder: String, agent: String?, host: String?) -> SessionPills {
        let peer = host.flatMap { id in PeerManager.shared.peers.first { $0.id == id } }
        let known = host.map { peerProjects[$0] ?? [] } ?? projects
        let path = folder.withoutTrailingSlash
        return SessionPills(host: peer.map { token(for: $0) },
                            project: known.first { $0.path == path }.map { token(for: $0, among: known) },
                            agent: agent.map { "@" + $0 })
    }

    /// Its shortcut word (`Peer.shortcutHandles`) unless another peer answers to it too, then the whole
    /// name run together.
    private func token(for peer: Peer) -> String {
        let others = PeerManager.shared.peers.filter { $0.id != peer.id }
        let handle = peer.shortcutHandles.first { handle in !others.contains { $0.handles.contains(handle) } }
        return Self.peerPrefix + (handle ?? peer.handles.first ?? peer.id)
    }

    private func matches(_ peer: Peer, _ word: Substring) -> Bool {
        peer.handles.contains(MachineWord.handle(word.dropFirst()))
    }

    /// `#group/name`, or `#name` when no other project has that name (an ambiguous bare
    /// name matches nothing, so it never silently picks one).
    private func matches(_ project: Project, _ word: Substring) -> Bool {
        let name = word.dropFirst()
        return name.caseInsensitiveCompare(token(for: project).dropFirst()) == .orderedSame
            || name.caseInsensitiveCompare("\(project.group)/\(project.name)") == .orderedSame
    }

    private func matches(_ agent: Agent, _ word: Substring) -> Bool {
        word.dropFirst().caseInsensitiveCompare(agent.name) == .orderedSame
    }

    /// The prompt without its leading spaces.
    private var promptText: Substring { query.drop { $0 == " " } }

    /// The prompt split into its leading `^…`, `#…` and `@…` words, in any order, and the
    /// rest; `typing` while the last of those words has nothing after it (not even a space).
    var leadingWords: (words: [Substring], rest: Substring, typing: Bool) {
        var text = promptText
        var words: [Substring] = []
        while let first = text.first, first == "#" || first == "@" || text.hasPrefix(Self.peerPrefix) {
            let word = text.prefix { !$0.isWhitespace }
            words.append(word)
            text = text.dropFirst(word.count)
            if text.isEmpty { return (words, text, true) }
            text = text.drop { $0.isWhitespace }
        }
        return (words, text, false)
    }
}
