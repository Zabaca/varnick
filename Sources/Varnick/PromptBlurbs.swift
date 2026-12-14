import Foundation
import SQLite3
import VarnickPeer

/// What the rows of the prompt's session list read beyond the search's own row: each session's line of what it is (the newest block summary, else Claude Code's title, else
/// its first prompt, `SessionBlurb.summary`) and the exchanges that hold the words (`SessionBlurb.hits`). Read on a connection of its own, off the main thread, for the rows
/// shown only; nothing is made on the way, so no model and no network.
enum PromptBlurbs {
    /// A row's identity in the index.
    struct Source: Sendable {
        let id: Int64
        /// `favorite_key`: `session:<id>`.
        let key: String
        let sessionID: String
        let directory: String
        let host: String?
        let title: String
    }

    /// The card of each source for `terms`. Stops, with the cards it has, once `stop` says so; a source it could not read gets none. Another connection reading the same file
    /// as the sync writes it is what WAL allows.
    static func cards(databasePath: String, sources: [Source], terms: [String], stop: () -> Bool = { false }) -> [Int64: SessionBlurb.Card] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(databasePath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return [:] }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)
        var cards: [Int64: SessionBlurb.Card] = [:]
        for source in sources {
            if stop() { break }
            let block = newestBlockSummary(db, key: source.key)
            let title = claudeTitle(db, source)
            // The texts are the large read: taken only for words to find, or when nothing else says what the session is.
            let wantsTexts = !terms.isEmpty || (block == nil && title == nil)
            let texts = wantsTexts ? self.texts(db, source) : nil
            let found = texts.map { SessionBlurb.hits(prompts: $0.prompts, replies: $0.replies, terms: terms, stop: stop) } ?? SessionBlurb.Found()
            cards[source.id] = SessionBlurb.Card(terms: terms,
                                                 summary: SessionBlurb.summary(block: block, claudeTitle: title, firstPrompt: texts?.prompts.first, shownTitle: source.title),
                                                 found: found)
        }
        return cards
    }

    /// The summary of the session's newest block that has one, from `session_summaries` (keys `session:<id>~<block>`); nil when there is none or the table is not there yet.
    private static func newestBlockSummary(_ db: OpaquePointer?, key: String) -> String? {
        let prefix = key + SessionSummaries.separator
        let rows = query(db, "SELECT key, summary FROM session_summaries WHERE key > ? AND key < ?", [prefix, prefix + "\u{7f}"]) { (text($0, 0), text($0, 1)) }
        return SessionBlurb.newestSummary(rows.compactMap { row in Int(row.0.dropFirst(prefix.count)).map { ($0, row.1) } })
    }

    /// Claude Code's own title for the session: this Mac's `sessions.title`, a paired Mac's unless it is the title Varnick wrote there.
    private static func claudeTitle(_ db: OpaquePointer?, _ source: Source) -> String? {
        let rows: [String]
        if let host = source.host {
            rows = query(db, "SELECT title FROM peer_sessions WHERE peer_id = ? AND session_id = ? AND title_written = 0", [host, source.sessionID]) { text($0, 0) }
        } else {
            rows = query(db, "SELECT title FROM sessions WHERE directory = ? AND session_id = ? ORDER BY modified DESC LIMIT 1", [source.directory, source.sessionID]) { text($0, 0) }
        }
        return rows.first.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The session's prompts and the reply after each, as `sessionTexts` reads them.
    private static func texts(_ db: OpaquePointer?, _ source: Source) -> (prompts: [String], replies: [String])? {
        let (sql, binds) = FavoritesStore.textsQuery(host: source.host, directory: source.directory, sessionID: source.sessionID)
        return query(db, sql, binds) { stmt in
            (records(stmt, 0), sqlite3_column_type(stmt, 1) == SQLITE_TEXT ? records(stmt, 1) : [])
        }.first
    }

    /// A column of record-separator-joined texts, split on the one byte (`components(separatedBy:)` takes a third of a second to the megabyte).
    private static func records(_ stmt: OpaquePointer?, _ column: Int32) -> [String] {
        guard let bytes = sqlite3_column_blob(stmt, column) else { return [] }
        let all = UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: Int(sqlite3_column_bytes(stmt, column)))
        guard let separator = TranscriptReader.recordSeparator.asciiValue else { return [] }
        return all.split(separator: separator, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Prepares `sql`, binds `values` as text in order and maps each row; nothing when it does not prepare (a table an older database has not got).
    private static func query<T>(_ db: OpaquePointer?, _ sql: String, _ values: [String], _ row: (OpaquePointer?) -> T) -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() { sqlite3_bind_text(stmt, Int32(i + 1), value, -1, transient) }
        var out: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW { out.append(row(stmt)) }
        return out
    }

    private static func text(_ stmt: OpaquePointer?, _ column: Int32) -> String {
        sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
    }
}
