import Foundation

// The title Varnick writes for a session that has no name of its own (ADR 0051): a pure rule over plain facts, so `make check-titles` runs it over a table of
// cases. The history sync (`HistorySync`) asks it which sessions want a title now, builds the prompt and reads the reply; what a title is written from is the
// block text of a session's summaries (`SessionSummaries`, ADR 0050), which the sync hands over already cleaned.

public enum SessionTitleRules {
    /// Tokens Text generation may spend on a title.
    public static let maxTokens = 32
    /// A title longer than this is not one line of a few words: it is refused.
    public static let maxWords = 10
    public static let maxCharacters = 70
    /// One block of a session's exchanges (`SessionSummaries.Block`), as the rule needs it.
    public struct Block: Equatable, Sendable {
        public let input: String
        /// It holds a whole block's worth of exchanges, so the next one is the session's latest.
        public let isFull: Bool
        /// Its text is enough to name: the summaries' own test (`SessionSummaries.Block.hasSubstance`), so there is one number for it.
        public let hasSubstance: Bool
        /// Claude's side of an exchange is in `input`.
        public let hasReply: Bool

        public init(input: String, isFull: Bool, hasSubstance: Bool, hasReply: Bool) {
            self.input = input
            self.isFull = isFull
            self.hasSubstance = hasSubstance
            self.hasReply = hasReply
        }
    }

    /// A session the sync lists.
    public struct Listed: Sendable {
        public let id: String
        /// This Mac's own: a paired Mac's session keeps the title its host sent.
        public let own: Bool
        /// A one-pane tab's ⌘⇧R name names it.
        public let tabNamed: Bool
        /// A /rename name or a title of Claude's names it.
        public let transcriptNamed: Bool
        public let blocks: [Block]
        /// Unix seconds of its last prompt.
        public let last: Int64

        public init(id: String, own: Bool, tabNamed: Bool, transcriptNamed: Bool, blocks: [Block], last: Int64) {
            self.id = id
            self.own = own
            self.tabNamed = tabNamed
            self.transcriptNamed = transcriptNamed
            self.blocks = blocks
            self.last = last
        }
    }

    /// What was kept for a session: how many full blocks it had when the title was written, and the title ('' is a try that gave none).
    public struct Kept: Equatable, Sendable {
        public let completed: Int
        public let title: String

        public init(completed: Int, title: String) {
            self.completed = completed
            self.title = title
        }
    }

    /// A title to write.
    public struct Pending: Equatable, Sendable {
        public let id: String
        /// Full blocks the session has now, kept with the title so another block completing writes it again.
        public let completed: Int
        public let prompt: String
    }

    public struct Plan: Equatable, Sendable {
        /// Sessions whose kept title stays: this Mac's own with no /rename name and no title of Claude's. Any other kept title is dropped.
        public var keep: Set<String> = []
        /// Titles to write now, the sessions used last first.
        public var pending: [Pending] = []
    }

    /// Whether a kept title stays. A session named by a tab only keeps it: the name can be cleared, and the title is then what shows.
    public static func keeps(own: Bool, transcriptNamed: Bool) -> Bool { own && !transcriptNamed }

    /// The title a closed tab's saved record should carry for a conversation with a written title, or nil to leave it as saved. The same order as
    /// an open pane. A /rename name stays (`renamed`: the record's own), and so does a name a tab gave the conversation: `tabName` is the tab's,
    /// which a one-pane tab saves as its record's title, and `conversationNamed` is that a tab ever named the conversation (search keeps the
    /// name, so an entry saved under an earlier tab name must not be renamed behind it). A title of Claude's stays too, since the database lists a
    /// written title only for a session whose transcript has none. The rest that was saved (the agent's name, a first prompt, an older written
    /// title) gives way to the written title, but only when the database has read the conversation's transcript as it stands now
    /// (`transcriptRead`): a title of Claude's that came after the last read, a close in the minute before a quit included, is not in it yet,
    /// and a title replaced on that account would stay replaced. `paneOpen` is a pane still open on the conversation in an open tab, whose own
    /// title is what the next save writes back: it is the pane's to show, never the history's to correct.
    public static func closedTitle(saved: String, written: String?, renamed: Bool, tabName: String?, conversationNamed: Bool,
                                   transcriptRead: Bool, paneOpen: Bool) -> String? {
        guard let written, !written.isEmpty, written != saved, !renamed, !conversationNamed, transcriptRead, !paneOpen else { return nil }
        if let tabName, !tabName.isEmpty, saved == tabName { return nil }
        return written
    }

    /// What a title is written from, and how many full blocks the session has: the latest full block, or the first, still open, while none
    /// is full. Nil when that block has too little to name or no reply of Claude's yet (an exchange is a prompt and its reply).
    public static func source(of blocks: [Block]) -> (block: Block, completed: Int)? {
        let completed = blocks.filter(\.isFull).count
        guard let block = completed > 0 ? blocks[completed - 1] : blocks.first, block.hasSubstance, block.hasReply else { return nil }
        return (block, completed)
    }

    /// Which titles the sync writes next, given what is kept per session id. A title is written when a session has none yet and an exchange
    /// to name, and again when more full blocks stand than when it was written; never while a tab, /rename or Claude's title names the
    /// session (a title of Claude's or a rename that appears later wins at once, and the kept title goes with `keep`).
    public static func plan(_ sessions: [Listed], kept: [String: Kept]) -> Plan {
        var plan = Plan()
        for listed in sessions.sorted(by: { $0.last != $1.last ? $0.last > $1.last : $0.id < $1.id }) {
            guard keeps(own: listed.own, transcriptNamed: listed.transcriptNamed) else { continue }
            plan.keep.insert(listed.id)
            guard !listed.tabNamed, let (block, completed) = source(of: listed.blocks) else { continue }
            if let have = kept[listed.id], have.completed >= completed { continue }
            plan.pending.append(Pending(id: listed.id, completed: completed, prompt: prompt(input: block.input)))
        }
        return plan
    }

    /// What Text generation is asked.
    public static func prompt(input: String) -> String {
        """
        Below is one stretch of a conversation between a person and an AI assistant. Write a title for the conversation: three to six words in \
        sentence case, naming what the person is working on, such as "Fix login redirect loop" or "Plan Thanksgiving trip to Joshua Tree". Name the \
        work, not the assistant or the tool. Reply with the title on one line, with no label, quotes, full stop or preamble.

        \(input)
        """
    }

    /// A title from Text generation's reply, or '' when the reply is not one: it must be one short line (a label, quotes and a closing full stop
    /// are taken off first), of at most `maxWords` words and `maxCharacters` characters, with no address and not a refusal or an introduction.
    public static func parse(_ reply: String) -> String {
        let lines = reply.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count == 1 else { return "" }
        var line = lines[0]
        if line.lowercased().hasPrefix("title:") { line = String(line.dropFirst("title:".count)) }
        line = line.trimmingCharacters(in: Self.wrapping)
        while line.hasSuffix(".") { line = String(line.dropLast()) }
        line = line.trimmingCharacters(in: Self.wrapping.union(.whitespaces))
        let lowered = line.lowercased()
        guard !line.isEmpty, line.count <= maxCharacters, line.split(whereSeparator: \.isWhitespace).count <= maxWords,
              !line.contains("://"), !line.contains("\t"),
              !refusals.contains(where: { lowered.hasPrefix($0) }) else { return "" }
        return line
    }

    /// Quotes, backticks and emphasis marks a model wraps a title in.
    private static let wrapping = CharacterSet(charactersIn: " \"'“”‘’`*#_")

    /// What a reply that refuses or introduces begins with: one short line too, so the shape alone doesn't turn it away.
    private static let refusals = ["i'm ", "i’m ", "i am ", "i can", "i cannot", "i don", "i won", "sorry", "unable", "as an ai",
                                   "here is", "here's", "here’s", "sure,", "sure!", "sure.", "certainly", "title for"]
}

/// What a paired Mac's read of this Mac's session rows is stamped with and sent. A row changes when its transcript does and when a title is written
/// for it (ADR 0051); the asker keeps the stamp and next asks for the rows changed at or after it.
public enum PeerRowStamp {
    /// Whether a row is sent to an asker whose stamp is `since` (nil: its first read, which takes every row).
    public static func isSent(changed: Int64, since: Int64?) -> Bool { since.map { changed >= $0 } ?? true }

    /// The stamp to hand back: the newest row's change, but no later than the start of the last pass that read the transcripts (`passStart`, unix
    /// milliseconds; nil when the database holds none) or the newest transcript date read, whichever is later. A title is written after its pass,
    /// so its time is later than a transcript that changed meanwhile and no pass has read; a stamp past that transcript would never ask for it,
    /// and the pass's start holds the stamp back from it. A pass start that stops moving while transcripts are still read (a relay of this build
    /// beside an app from before it) would hold the stamp for good and resend a growing set; the newest transcript date read lets it follow them.
    /// What that leaves is the race the stamp always had: a transcript that changes between its read and a later-dated one's, in one pass.
    public static func stamp(changed: [Int64], modified: [Int64], passStart: Int64?) -> Int64 {
        let newest = changed.max() ?? 0
        guard let passStart else { return newest }
        return min(newest, max(modified.max() ?? 0, passStart))
    }
}

extension SessionTitleRules {
    /// The title the exchanges and summaries of a session are embedded under when the title shown is one Varnick wrote: the first prompt's first line,
    /// which is what a session with no name is embedded under. A written title names the search row and nothing embedded, or every rewrite would embed
    /// the session again. Nil when the title shown is not a written one, so it is embedded as it is. The host, and a paired Mac reading its row (which
    /// carries `PeerSessionRow.titleWritten`), take it the same way, so neither embeds a session again for a title.
    public static func embedTitle(titleWritten: Bool, firstLine: String) -> String? { titleWritten ? firstLine : nil }
}
