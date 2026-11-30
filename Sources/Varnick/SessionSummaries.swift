import Foundation

/// A session's block summaries (ADR 0050): the session's exchanges (`SessionExchanges.groups`) in consecutive blocks of `blockSize`, each
/// block with a short summary of its topic written by Text generation and embedded as a vector of its own, `session:<id>~<block>`. A session
/// is searched by its best vector, so a search for what the session is about (a trip, a bug, a client) reaches it when no one exchange's table
/// of prices or log excerpt would. Pure, so this Mac's sessions and a paired Mac's are built the same way.
enum SessionSummaries {
    /// Between a session's key and a block's number in its summary's embedding key: `session:<id>~<block>`.
    static let separator = "~"
    /// Exchanges (`SessionExchanges.groups`) in a block.
    static let blockSize = 6
    /// A block still open at its session's end is written once its transcript has not changed for this long (unix milliseconds), or when it fills.
    static let idleAfter: Int64 = 5 * 60 * 1000
    /// A block whose cleaned text is shorter than this has nothing to summarize.
    static let minimumInput = 60
    /// What one exchange adds to the text a summary is written from, and the whole of it, after `clean`.
    static let promptLimit = 500
    static let replyLimit = 400
    static let inputLimit = 3500
    /// Tokens Text generation may spend on one summary, and the characters a summary keeps.
    static let maxTokens = 120
    static let summaryLimit = 300

    /// What a prompt and a reply begin with in a block's text.
    static let personLabel = "Person: "
    static let assistantLabel = "Assistant: "

    static func key(session: String, block: Int) -> String { session + separator + String(block) }

    // The one rule for a summary key: a session key (no `#` and no separator), the separator, then a block number of digits only. The same rule
    // in Swift and in SQL, as for an exchange key (`SessionExchanges`), and a summary key is never an exchange key, nor the other way round.

    /// The session key a summary key belongs to; nil for any other key.
    static func session(ofSummary key: String) -> String? {
        guard let (session, _) = parts(of: key) else { return nil }
        return session
    }

    /// The block number of a summary key; nil for any other key.
    static func block(ofSummary key: String) -> Int? { parts(of: key)?.block }

    private static func parts(of key: String) -> (session: String, block: Int)? {
        guard key.hasPrefix(FavoritesStore.sessionKeyPrefix), let at = key.firstIndex(of: Character(separator)),
              key[..<at].count > FavoritesStore.sessionKeyPrefix.count, !key[..<at].contains(SessionExchanges.separator) else { return nil }
        let number = key[key.index(after: at)...]
        guard !number.isEmpty, number.allSatisfy({ $0.isASCII && $0.isNumber }), let block = Int(number) else { return nil }
        return (String(key[..<at]), block)
    }

    /// SQL true for a summary key in `column`.
    static func isSummaryKeySQL(_ column: String) -> String {
        """
        (\(column) GLOB '\(FavoritesStore.sessionKeyPrefix)[^\(SessionExchanges.separator)\(separator)]*\(separator)[0-9]*' \
        AND substr(\(column), instr(\(column), '\(separator)') + 1) GLOB '[0-9]*' \
        AND substr(\(column), instr(\(column), '\(separator)') + 1) NOT GLOB '*[^0-9]*')
        """
    }

    /// SQL for the session key of the summary key in `column`.
    static func sessionKeySQL(_ column: String) -> String {
        "substr(\(column), 1, instr(\(column), '\(separator)') - 1)"
    }

    /// One block: `blockSize` exchanges, the last block of a session fewer.
    struct Block {
        let index: Int
        /// The position (`SessionExchanges.groups`) of the block's first exchange, which a summary that wins a search is reported as.
        let firstExchange: Int
        /// The exchanges in it.
        let count: Int
        /// What the summary is written from: the prompts and replies, cleaned and cut.
        let input: String
        /// Changes when `input` does: a block with the same hash keeps its summary.
        let hash: String
        /// A later block exists, so this one will never change.
        let closed: Bool

        var isFull: Bool { count == SessionSummaries.blockSize }
        var hasSubstance: Bool { input.count >= SessionSummaries.minimumInput }
        /// A reply of Claude's is in `input`: the block holds an exchange, not only a prompt.
        var hasReply: Bool { input.hasPrefix(SessionSummaries.assistantLabel) || input.contains("\n" + SessionSummaries.assistantLabel) }
    }

    /// The session's blocks, oldest first.
    static func blocks(prompts: [String], replies: [String]) -> [Block] {
        let groups = SessionExchanges.groups(prompts: prompts, replies: replies)
        let starts = Array(stride(from: 0, to: groups.count, by: blockSize))
        return starts.enumerated().map { index, start in
            let chunk = groups[start ..< min(start + blockSize, groups.count)]
            let lines = chunk.flatMap { $0 }.flatMap { i -> [String] in
                let prompt = String(clean(prompts[i]).prefix(promptLimit))
                let reply = String(clean(i < replies.count ? replies[i] : "").prefix(replyLimit))
                return [prompt.isEmpty ? "" : personLabel + prompt, reply.isEmpty ? "" : assistantLabel + reply]
            }.filter { !$0.isEmpty }
            let input = String(lines.joined(separator: "\n").prefix(inputLimit))
            return Block(index: index, firstExchange: start, count: chunk.count, input: input, hash: HistorySync.digest([input]),
                         closed: index < starts.count - 1)
        }
    }

    /// `text` without what makes a summary about the wrong thing: fenced code, markdown tables and rules, web addresses, long numbers
    /// (prices, ids, timestamps) and markdown marks, on one line.
    static func clean(_ text: String) -> String {
        var kept: [String] = []
        var fenced = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { fenced.toggle(); continue }
            if fenced || trimmed.hasPrefix("|") || trimmed.filter({ $0 == "|" }).count >= 2 { continue }
            if !trimmed.isEmpty, trimmed.allSatisfy({ "-=_*: ".contains($0) }) { continue }
            kept.append(trimmed)
        }
        return kept.joined(separator: " ")
            .replacingOccurrences(of: #"[a-zA-Z][a-zA-Z0-9+.-]*://\S+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\d[\d,.:/-]{4,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[#*_`>]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// What Text generation is asked. `title` is a hint and not part of what a cached summary is keyed by.
    static func prompt(title: String, input: String) -> String {
        """
        Below is one stretch of a conversation between a person and an AI assistant\(title.isEmpty ? "" : " titled \"\(title)\""). \
        Write one or two plain sentences, at most 40 words, saying what the person was working on: the real-world subject and the main things \
        they asked about, in the words someone would search with. Name the subject, not the tool. Example: planning a Thanksgiving weekend family \
        trip to Joshua Tree: lodging prices, itinerary, park pass. Start with the subject, never with \"the person\" or \"the user\". Reply with the sentences only, with no label, quotes, list or preamble.

        \(input)
        """
    }

    /// A summary from Text generation's reply: the first non-empty line, without a label or quotes, cut to `summaryLimit`. Empty when none.
    static func parse(_ reply: String) -> String {
        guard var line = reply.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty })
        else { return "" }
        line = clean(line)
        for label in ["summary:", "topic:"] where line.lowercased().hasPrefix(label) { line = String(line.dropFirst(label.count)) }
        line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"'“”"))
        return String(line.prefix(summaryLimit))
    }

    /// The text a summary is embedded from: the session's title and folder's name as an exchange's text has them, then the summary.
    static func embedText(title: String, folder: String, summary: String) -> String {
        [title, folder, summary].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// A session the sync lists, for its blocks.
    struct Listed {
        let key: String
        let title: String
        let folder: String
        let prompts: [String]
        let replies: [String]
        /// Unix seconds of its last prompt.
        let last: Int64
        /// Unix milliseconds its transcript last changed.
        let modified: Int64
    }

    /// A summary kept, and the hash of the block text it was written from. An empty summary is a block tried that gave none.
    struct Cached {
        let hash: String
        let summary: String
    }

    /// A block to write a summary for.
    struct Pending {
        let key: String
        let hash: String
        let prompt: String
    }

    struct Plan {
        /// Every block key of every session listed, written or not: a kept summary of any other key is dropped.
        var wanted: Set<String> = []
        /// The embedding text of each block with a summary, its stale one too until the block's new one is written.
        var texts: [String: String] = [:]
        /// The keys of `texts`, the sessions used last first.
        var order: [String] = []
        /// Blocks to write now, the sessions used last first, each session's oldest block first.
        var pending: [Pending] = []
    }

    /// What the sync counts as current and what it writes next, from `cache` (key to the summary kept), as of `now` (unix milliseconds).
    /// A block is written when it is closed, full, or its session has been idle for `idleAfter`, and not already written from this text.
    static func plan(_ sessions: [Listed], cache: [String: Cached], now: Int64) -> Plan {
        var plan = Plan()
        for listed in sessions.sorted(by: { $0.last != $1.last ? $0.last > $1.last : $0.key < $1.key }) {
            let idle = now - listed.modified >= idleAfter
            for block in blocks(prompts: listed.prompts, replies: listed.replies) {
                let key = key(session: listed.key, block: block.index)
                plan.wanted.insert(key)
                if let kept = cache[key], !kept.summary.isEmpty {
                    plan.texts[key] = embedText(title: listed.title, folder: listed.folder, summary: kept.summary)
                    plan.order.append(key)
                }
                guard cache[key]?.hash != block.hash, block.hasSubstance, block.closed || block.isFull || idle else { continue }
                plan.pending.append(Pending(key: key, hash: block.hash, prompt: prompt(title: listed.title, input: block.input)))
            }
        }
        return plan
    }
}
