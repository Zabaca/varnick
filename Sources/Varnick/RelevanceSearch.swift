import Foundation

/// The ranking rules of a `?` search and of a spoken request (ADR 0017), as three passes that each take the last ranking and give
/// the next. It sets no status, waits for nothing and logs nothing; each caller does those its own way.
@MainActor
struct RelevanceSearch {
    typealias KeywordMatch = (id: Int64, snippet: String, score: Double)

    /// Where the pages and sessions are.
    let store: FavoritesStore
    /// This Mac's relevance model, the judge when the filter is On this Mac.
    let localReranker: LocalReranker
    /// The query embedding the panel uses, with its server-or-this-Mac rules; nil when no embedder can answer.
    let embedQuery: (String) async throws -> (vector: [Float], source: ModelPlace)?
    /// The conversations a pane on this Mac is on, whose sessions rank first among the matches.
    let openHere: () -> Set<String>

    nonisolated static let resultLimit = 40
    static let candidateLimit = 60   // per list, before fusion
    static let rrfK = 60.0
    /// How many pages the filter judges, from the top of the fused ranking.
    nonisolated static let judgedPages = 20
    nonisolated static let sessionsShown = 3
    /// A session matched only by meaning shows when its best similarity (its best vector's: an exchange's or a block summary's, ADR 0050)
    /// is within `sessionSimilarityMargin` of the best session's for the query, and at least `sessionSimilarityMinimum`, since nearest
    /// neighbours always exist; keyword matches always show. Relative, because the scale moves with the query: the right session, "Joshua Tree
    /// lodging prices", scored 0.39 for "thanksgiving vacation", 0.40 for "vacation", 0.45 for "planning thanks giving vacation", 0.49 for
    /// "hotel booking near national park" and 0.55 for "family trip planning", while unrelated sessions scored 0.31 to 0.41 for the same queries
    /// (2026-11-25), so no one floor (0.48 was one) shows it for the vague queries and also hides the unrelated for the others. Tuned by hand
    /// with `Varnick --search`, which prints the cutoff it used.
    static let sessionSimilarityMargin: Float = 0.10
    static let sessionSimilarityMinimum: Float = 0.38
    /// Words shorter than this aren't filtered.
    static let minFilteredLength = 3
    /// A page judged at least this relevant leads.
    static let threshold = 0.5

    struct Ranking {
        /// The matching Claude sessions, never judged.
        var sessions: [SearchResult] = []
        var pages: [SearchResult] = []
        /// After `filtered`: how many of `pages` lead as relevant, best first; the rest keep their fused order below.
        var relevantCount: Int?
        /// After `withMeaning` when an embedder answered.
        var meaning: Meaning?
        fileprivate(set) var keywordPages: [KeywordMatch] = []
        fileprivate(set) var keywordSessions: [KeywordMatch] = []

        struct Meaning {
            let source: ModelPlace
            let queryDimensions: Int
            let pages: Int
        }

        var hasKeywordMatches: Bool { !keywordPages.isEmpty || !keywordSessions.isEmpty }
        var rows: [SearchResult] { sessions + pages }
    }

    /// 1. Keyword matches, fused apart (pages and sessions never take each other's place).
    func keyword(_ words: String) -> Ranking {
        store.refreshIfChanged()
        let pages = store.keyword(words, limit: Self.candidateLimit)
        let sessions = store.keyword(words, limit: Self.candidateLimit, sessions: true)
        return fused(keywordPages: pages, keywordSessions: sessions, semantic: nil)
    }

    /// 2. The same with the words' meaning fused in. `ranking` comes back as it was when no embedder can answer; throws what the
    /// embedding throws.
    func withMeaning(_ ranking: Ranking, for words: String) async throws -> Ranking {
        guard let (vector, source) = try await embedQuery(words) else { return ranking }
        let semantic = store.semantic(vector, limit: Self.candidateLimit)
        var next = fused(keywordPages: ranking.keywordPages, keywordSessions: ranking.keywordSessions, semantic: semantic)
        next.meaning = Ranking.Meaning(source: source, queryDimensions: vector.count, pages: semantic.pages.count)
        return next
    }

    /// A spoken request's sessions (listening-never-answers, option 07), searched apart from the pages since the folder a request
    /// names and the time it names are inputs a typed search doesn't take. `filter` keeps the sessions of the named folders on any Mac,
    /// and, when no words are left, the sessions in a time window. Returns at most `limit` sessions (`sessionsShown` unless a caller will drop some).
    /// - With no words: the sessions the filter keeps, most recently used first.
    /// - With words: ranked as the panel ranks a project's sessions (`rankedSessions`): keyword and meaning fused, with the similarity cutoff.
    ///   A named project or a filtering window always shows its sessions, so when the words match none the most recently used come first. Sessions in `boost` go ahead of the others found, before the cut; the boost adds none.
    func spokenSessions(words: String, filter: SessionFilter, boost: DateInterval?, limit: Int = RelevanceSearch.sessionsShown) async throws -> [SearchResult] {
        store.refreshIfChanged()
        guard !words.isEmpty else {
            return store.sessionRows(filter, limit: limit, promoted: []).compactMap { store.fetch($0) }
        }
        var vector: [Float]?
        do {
            vector = try await embedQuery(words)?.vector
        } catch {
            // A failure costs the meaning pass only: the keyword matches stay.
            try Task.checkCancellation()
        }
        var found = rankedSessions(words: words, filter: filter, vector: vector, limit: limit, fallsBack: filter.choosesSessions).rows
        if let boost {
            var window = filter
            window.window = boost
            let inside = store.sessionRowIDs(window)
            found = found.filter { inside.contains($0.id) } + found.filter { !inside.contains($0.id) }
        }
        return Array(found.prefix(limit))
    }

    /// The sessions `filter` keeps ranked for `words`: keyword and meaning (`vector`) fused, this Mac's open ones first, cut by the caller. The
    /// prompt line, the spoken request and `find` share it. A session matched by meaning alone needs the similarity cutoff (`sessionFloor`), whoever chose the
    /// sessions. `fallsBack` (a project or time chose them): when nothing clears it, the most recently used come back instead (`fellBack`).
    func rankedSessions(words: String, filter: SessionFilter, vector: [Float]?, limit: Int, fallsBack: Bool) -> (rows: [SearchResult], fellBack: Bool) {
        let keyword = store.keyword(words, limit: Self.candidateLimit, filter: filter)
        let semantic = vector.map { store.semanticSessions($0, limit: Self.candidateLimit, filter: filter) } ?? []
        let promoted = store.rowIDs(ofSessions: openHere())
        let found = fuse(keyword: keyword, semantic: semantic, limit: Self.candidateLimit,
                         semanticOnlyFloor: Self.sessionFloor(semantic, promoted: promoted), promoted: promoted)
        guard found.isEmpty, fallsBack else { return (found, false) }
        return (store.sessionRows(filter, limit: limit, promoted: []).compactMap { store.fetch($0) }, true)
    }

    /// The similarity a session matched by meaning alone needs for `semantic`'s sessions (best first, one entry per session): the best
    /// session's less `sessionSimilarityMargin`, and at least `sessionSimilarityMinimum`. The best is of the sessions not in `promoted`
    /// (open in a pane here), since those go first whatever they score and are often what the words were typed about: counted, an open
    /// session that matches its own talk of the query would hide every other. With every session promoted, the best of them.
    static func sessionFloor(_ semantic: [(id: Int64, score: Float)], promoted: Set<Int64>) -> Float {
        let others = semantic.filter { !promoted.contains($0.id) }
        guard let best = (others.isEmpty ? semantic : others).map(\.score).max() else { return Self.sessionSimilarityMinimum }
        return max(Self.sessionSimilarityMinimum, best - Self.sessionSimilarityMargin)
    }

    /// Why `words` get no judge.
    enum Unjudged: Error {
        case off, tooShort, noKey, notReady

        var label: String {
            switch self {
            case .off: "off"
            case .tooShort: "words too short"
            case .noKey: "no TypeSafe key"
            case .notReady: "On this Mac not ready"
            }
        }
    }

    /// The judge Settings picks for `words`, or why there is none. On this Mac never falls back to TypeSafe.
    func judging(for words: String) -> Result<any RelevanceJudge, Unjudged> {
        guard let backend = Settings.shared.activeRelevanceFilter else { return .failure(.off) }
        guard words.count >= Self.minFilteredLength else { return .failure(.tooShort) }
        switch backend {
        case .typesafe:
            guard let key = Settings.shared.typesafeKey else { return .failure(.noKey) }
            return .success(Reranker(apiKey: key))
        case .local:
            return localReranker.isReady ? .success(localReranker) : .failure(.notReady)
        }
    }

    func judge(for words: String) -> (any RelevanceJudge)? { try? judging(for: words).get() }

    /// 3. The first `judgedPages` pages go to `judge`. Those at `threshold` or more move to the top, best first, and everything
    /// else keeps its fused order below: nothing is dropped, only demoted. Sessions are never judged. Throws what the judge throws,
    /// and `ranking` is then still the fused order.
    func filtered(_ ranking: Ranking, for words: String, by judge: any RelevanceJudge) async throws -> Ranking {
        let candidates = Array(ranking.pages.prefix(Self.judgedPages))
        guard !candidates.isEmpty else { return ranking }
        let scores = try await judge.relevance(query: words, candidates: candidates)
        var judged = candidates
        for i in judged.indices { judged[i].relevance = scores[i] }
        let relevant = judged.filter { ($0.relevance ?? 0) >= Self.threshold }
            .sorted { ($0.relevance ?? 0) > ($1.relevance ?? 0) }
        let rest = judged.filter { ($0.relevance ?? 0) < Self.threshold } + ranking.pages.dropFirst(candidates.count)
        var next = ranking
        next.pages = relevant + rest
        next.relevantCount = relevant.count
        return next
    }

    private func fused(keywordPages: [KeywordMatch], keywordSessions: [KeywordMatch],
                       semantic: (pages: [(id: Int64, score: Float)], sessions: [(id: Int64, score: Float)])?) -> Ranking {
        var ranking = Ranking()
        let promoted = store.rowIDs(ofSessions: openHere())
        ranking.sessions = fuse(keyword: keywordSessions, semantic: semantic?.sessions ?? [], limit: Self.sessionsShown,
                                semanticOnlyFloor: Self.sessionFloor(semantic?.sessions ?? [], promoted: promoted), promoted: promoted)
        ranking.pages = fuse(keyword: keywordPages, semantic: semantic?.pages ?? [], limit: Self.resultLimit)
        ranking.keywordPages = keywordPages
        ranking.keywordSessions = keywordSessions
        return ranking
    }

    /// Reciprocal rank fusion: score = Σ 1 / (k + rank). No score normalization needed. A result
    /// only the semantic list has needs a similarity of `semanticOnlyFloor`; one the keyword list
    /// also has keeps its semantic rank whatever its similarity. Rows in `promoted` go first.
    func fuse(keyword: [KeywordMatch], semantic: [(id: Int64, score: Float)], limit: Int,
              semanticOnlyFloor: Float = -1, promoted: Set<Int64> = []) -> [SearchResult] {
        var fused: [Int64: (score: Double, kind: MatchKind, snippet: String?, similarity: Float?)] = [:]
        for (rank, k) in keyword.enumerated() {
            fused[k.id] = (1 / (Self.rrfK + Double(rank + 1)), .keyword, k.snippet, nil)
        }
        for (rank, s) in semantic.enumerated() {
            let add = 1 / (Self.rrfK + Double(rank + 1))
            if let cur = fused[s.id] {
                fused[s.id] = (cur.score + add, .both, cur.snippet, s.score)
            } else if s.score >= semanticOnlyFloor {
                fused[s.id] = (add, .semantic, nil, s.score)
            }
        }
        let ranked = fused.sorted { $0.value.score > $1.value.score }
        return (ranked.filter { promoted.contains($0.key) } + ranked.filter { !promoted.contains($0.key) })
            .prefix(limit)
            .compactMap { id, v in
                guard var r = store.fetch(id) else { return nil }
                if let snip = v.snippet { r = r.with(snippet: snip) }
                r.match = v.kind
                r.score = v.score
                r.similarity = v.similarity
                return r
            }
    }
}

private extension SearchResult {
    func with(snippet: String) -> SearchResult {
        SearchResult(id: id, key: key, source: source, title: title, snippet: snippet, description: description,
                     url: url, tags: tags, createdAt: createdAt, match: match, score: score, similarity: similarity,
                     relevance: relevance, host: host)
    }
}

