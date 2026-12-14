import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Search: running a query, the results and the prompt-session list.
extension LauncherModel {
    var selected: SearchResult? { results.indices.contains(selection) ? results[selection] : nil }

    /// The best matching session of a tab's row: the first below it.
    func bestMatch(of row: SearchResult) -> SearchResult? {
        results.drop { $0.id != row.id }.dropFirst().first { $0.isSession && $0.tab == row.tab }
    }

    /// What the preview shows: the selected result, or for a tab's row its best matching session.
    var previewed: SearchResult? {
        guard let row = selected, row.isTab else { return selected }
        return bestMatch(of: row)
    }

    /// Three passes, each refining the last:
    /// 1. keyword (instant) → 2. + semantic, fused (~120ms after typing stops)
    /// → 3. relevance filter over the top candidates: right after pass 2 on this Mac, or on TypeSafe
    /// after a 1s typing pause (~300ms more).
    ///
    /// A prompt or a command runs none of them: a prompt lists its sessions (`listPromptSessions`) and never reaches
    /// the relevance filter, a page query or a log.
    func runSearch() {
        semanticTask?.cancel()
        let mode = self.mode
        if mode != .prompt { blurbTask?.cancel(); blurbAsked = nil }
        if mode == .prompt || mode == .command || mode == .spaces {
            commandSelection = 0
            relevantCount = nil
            semanticStatus = .off
            rerankStatus = .off
            if mode == .prompt {
                inRunSearch = true
                defer { inRunSearch = false }
                if !wasPrompt {
                    agentsFolder = nil
                    peerProjectsAsked = nil
                    peerAgentsAsked = nil
                    peerRetryAt = .distantPast
                    scanProjects(Settings.shared.projectFolders)
                }
                wasPrompt = true
                if let id = promptError?.peer, claudePeer?.id != id { claudeError = nil }
                if claudePeer == nil { loadAgents() } else { loadPeerLists() }
                suggestionSelection = 0
                listPromptSessions(keepSelection: false)
            } else {
                wasPrompt = false
                setResults([], sessions: 0, keepSelection: false)
            }
            return
        }
        wasPrompt = false
        let q = searchText
        let search = self.search
        var ranking = search.keyword(q)
        relevantCount = nil
        setRanking(ranking, keepSelection: false)

        semanticStatus = embedder != nil && !q.isEmpty ? .pending : .off
        if semanticStatus == .off, !q.isEmpty, !ranking.hasKeywordMatches {
            NSLog("Varnick: no results, semantic off: store embeddings \(store.hasEmbeddings), model \"\(store.embeddingModel)\", run on \(Settings.shared.activeEmbeddings.runOn.rawValue), this Mac's embedder \(baseEmbedder.state), server \(embeddingServer.status)")
        }
        let judge = search.judge(for: q)
        rerankStatus = judge != nil ? .pending : .off
        guard semanticStatus == .pending || rerankStatus == .pending else { return }

        let typedAt = ContinuousClock.now
        semanticTask = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled, let self else { return }

            if self.semanticStatus == .pending {
                do {
                    let withMeaning = try await search.withMeaning(ranking, for: q)
                    guard !Task.isCancelled else { return }
                    if let meaning = withMeaning.meaning {
                        ranking = withMeaning
                        self.setRanking(ranking, keepSelection: true)
                        self.semanticVia = meaning.source
                        self.semanticStatus = .ok
                        if self.results.isEmpty {
                            NSLog("Varnick: no results: keyword \(withMeaning.keywordPages.count), semantic \(meaning.pages), query dims \(meaning.queryDimensions), store dims \(self.store.dims), embedder \(meaning.source)")
                        }
                    } else {
                        // The server failed and this Mac has no model to fall back on: keyword only, with the help saying why.
                        self.semanticStatus = .off
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    NSLog("Varnick: semantic search failed: \(error)")
                    self.semanticStatus = .failed
                }
            }

            guard let judge, self.rerankStatus == .pending else { return }
            // Any keystroke during this wait cancels the task, so no request is sent.
            if judge.pause > .zero { try? await Task.sleep(until: typedAt + judge.pause, clock: .continuous) }
            guard !Task.isCancelled else { return }
            guard !ranking.pages.isEmpty else { self.rerankStatus = .off; return }
            do {
                let judged = try await search.filtered(ranking, for: q, by: judge)
                guard !Task.isCancelled else { return }
                self.relevantCount = judged.relevantCount
                self.setRanking(judged, keepSelection: true)
                self.rerankedBy = judge.backend
                self.rerankStatus = .ok
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("Varnick: relevance check failed (\(judge.backend.title)): \(error)")
                self.rerankedBy = judge.backend
                self.rerankStatus = .failed
            }
        }
    }

    /// A Mac's, project's or agent's word can resolve after the keystroke, when its list arrives: the sessions
    /// listed are then kept by it.
    func promptWordsResolved() {
        guard mode == .prompt, !inRunSearch else { return }
        listPromptSessions(keepSelection: true)
    }

    /// Up to `promptSessionsShown` sessions matching the message, kept by the leading words, this Mac's open ones first.
    /// Runs only session queries and the chosen embedder: never a page query, a reranker or a log.
    private func listPromptSessions(keepSelection: Bool) {
        semanticTask?.cancel()
        guard suggestions.isEmpty else { return setPromptResults([], keepSelection: keepSelection) }
        let message = String(claudeMessage.prefix(Self.promptMatchLimit))
        let filter = SessionFilter(folder: claudeProject?.path, host: claudePeer?.id, agent: claudeAgent?.name)
        store.refreshIfChanged()
        let promoted = store.rowIDs(ofSessions: openHere)
        guard !message.isEmpty else {
            let rows = filter.isEmpty ? [] : store.sessionRows(filter, limit: Self.promptSessionsShown, promoted: promoted)
            return setPromptResults(rows.compactMap { store.fetch($0) }, keepSelection: keepSelection)
        }
        // The same ranking a session's `find` and a spoken request use, staged: the keyword matches now, the meaning after the pause.
        func matches(_ vector: [Float]?) -> [SearchResult] {
            Array(search.rankedSessions(words: message, filter: filter, vector: vector, limit: Self.promptSessionsShown, fallsBack: false).rows
                .prefix(Self.promptSessionsShown))
        }
        setPromptResults(matches(nil), keepSelection: keepSelection)
        guard embedder != nil else { return }
        semanticTask = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled, let self else { return }
            // A failure is quiet: the keyword matches stay, and nothing about the message is written anywhere.
            guard let (vec, _) = try? await self.embedQuery(message), !Task.isCancelled else { return }
            self.setPromptResults(matches(vec), keepSelection: true)
        }
    }

    /// A new query puts the highlight on the prompt line; a row the user moved to keeps it by id as matches arrive,
    /// and if it drops out the first row takes it, never the prompt line.
    private func setPromptResults(_ matches: [SearchResult], keepSelection: Bool) {
        let held = promptSession?.id
        let new = groupedByTab(matches)
        sessionCount = new.count
        results = new
        promptPills = Dictionary(uniqueKeysWithValues: new.filter(\.isSession).map { r in
            let agent = r.host.map { store.agent(ofSession: r.sessionID, host: $0) } ?? store.agent(ofSession: r.sessionID, directory: r.url)
            return (r.id, pills(folder: r.url, agent: agent, host: r.host))
        })
        promptSelection = keepSelection && promptSelection != nil && !new.isEmpty ? (new.firstIndex { $0.id == held } ?? 0) : nil
        promptStates = Dictionary(uniqueKeysWithValues: new.filter(\.isSession).compactMap { r in promptState(of: r).map { (r.id, $0) } })
        loadBlurbs()
    }

    /// The session row the user moved to under the prompt line.
    var promptSession: SearchResult? { promptSelection.flatMap { results.indices.contains($0) ? results[$0] : nil } }

    /// A `?` search's ranking as rows: the session matches under a row for their tab (`groupedByTab`), then the pages.
    private func setRanking(_ ranking: RelevanceSearch.Ranking, keepSelection: Bool) {
        let sessions = groupedByTab(ranking.sessions)
        setResults(sessions + ranking.pages, sessions: sessions.count, keepSelection: keepSelection)
    }

    private func setResults(_ new: [SearchResult], sessions: Int, keepSelection: Bool) {
        let prev = selected?.id
        if !keepSelection { userPicked = false }
        settingResults = true
        defer { settingResults = false }
        sessionCount = sessions
        results = new
        selection = keepSelection && userPicked ? (new.firstIndex { $0.id == prev } ?? 0) : 0
    }
}
