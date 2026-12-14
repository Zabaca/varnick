import Foundation
import VarnickPeer

// The prompt's session list shows each match as a compact row and the selected one opened up: what the session is, the exchanges that hold the words, what it is doing.
// The search row has the title and one snippet; the rest is read here, off the main thread, for the rows shown (`PromptBlurbs`).
extension LauncherModel {
    /// What a session row shows beyond the search's row: its summary, always once read, and its hits only while they were found for the words typed now.
    func promptBlurb(of row: SearchResult) -> (summary: String?, hits: [SessionBlurb.Hit], total: Int) {
        guard let card = promptBlurbs[row.id] else { return (nil, [], 0) }
        guard card.terms == promptTerms else { return (card.summary, [], 0) }
        return (card.summary, card.found.hits, card.found.total)
    }

    /// The rows' heights, the selected one open (`SessionRowLayout`).
    var promptRowHeights: [Double] {
        SessionRowLayout.heights(results.map { row in
            if row.isTab { return .fixed(Double(Self.tabRowHeight)) }
            let blurb = promptBlurb(of: row)
            return .session(summary: blurb.summary, hits: blurb.hits)
        }, selected: promptSelection)
    }

    /// How tall the list under the prompt line is: its rows, up to a cap, past which it scrolls.
    var promptListHeight: CGFloat { CGFloat(SessionRowLayout.listHeight(promptRowHeights)) }

    /// The state of a session row: a pane's turn when it is open on this Mac, else where its tab stands.
    func promptState(of row: SearchResult) -> String? {
        let turn = row.host == nil ? paneOn(row.sessionID)?.turn?.turn : nil
        return SessionBlurb.state(turn: turn, standing: row.tab.map { standing(of: $0).rawValue })
    }

    /// Reads the blurbs of the session rows now listed, for the words typed, and shows them when they are in. A new list or new words cancels the read before; the same ask is
    /// not made again. What was read for a row stays until its new card replaces it, so the line saying what the session is does not blink while typing.
    func loadBlurbs() {
        let rows = results.filter(\.isSession)
        let terms = SessionBlurb.terms(String(claudeMessage.prefix(Self.promptMatchLimit)))
        promptTerms = terms
        let shown = Set(rows.map(\.id))
        if promptBlurbs.keys.contains(where: { !shown.contains($0) }) { promptBlurbs = promptBlurbs.filter { shown.contains($0.key) } }
        guard !rows.isEmpty else { blurbTask?.cancel(); blurbAsked = nil; return }
        let asked = (ids: rows.map(\.id), terms: terms)
        if let had = blurbAsked, had.ids == asked.ids, had.terms == asked.terms { return }
        blurbTask?.cancel()
        blurbAsked = asked
        let path = store.path
        let sources = rows.map { PromptBlurbs.Source(id: $0.id, key: $0.key, sessionID: $0.sessionID, directory: $0.url, host: $0.host, title: $0.title) }
        blurbTask = Task { [weak self] in
            let read = Task.detached(priority: .userInitiated) { PromptBlurbs.cards(databasePath: path, sources: sources, terms: terms, stop: { Task.isCancelled }) }
            let cards = await withTaskCancellationHandler { await read.value } onCancel: { read.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.promptBlurbs.merge(cards) { _, new in new }
        }
    }
}
