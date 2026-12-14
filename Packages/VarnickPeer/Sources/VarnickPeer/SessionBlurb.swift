import Foundation

// What a session row of the launcher's list shows of a match beyond its title (option C of the search-results concept): a line of what the session is, the exchanges
// that hold the words with some context, and how tall the row is for them. Pure, so `make check-blurb` runs it over made-up sessions with no database and no screen; the app
// reads the texts (`PromptBlurbs`) and draws (`PromptSessionRow`).

public enum SessionBlurb {
    public enum Speaker: String, Sendable {
        case you, claude

        /// The label on a hit's line.
        public var label: String { self == .you ? "you" : "Claude" }
    }

    /// One exchange's text that holds the words.
    public struct Hit: Equatable, Sendable {
        public var speaker: Speaker
        /// The exchange's number as `session_read` numbers them: the prompt's position, from 1. A prompt and the reply to it share one.
        public var exchange: Int
        /// A window of the text around the first word, whitespace collapsed, cut on word edges and marked with an ellipsis where it is cut.
        public var text: String
        /// The same, cut to a line, for a row that is not open.
        public var brief: String
        /// How many of the words the text holds.
        public var score: Int

        public init(speaker: Speaker, exchange: Int, text: String, brief: String, score: Int) {
            self.speaker = speaker
            self.exchange = exchange
            self.text = text
            self.brief = brief
            self.score = score
        }
    }

    /// The best hits of a session, and how many texts held the words in all.
    public struct Found: Equatable, Sendable {
        public var hits: [Hit]
        public var total: Int

        public init(hits: [Hit] = [], total: Int = 0) {
            self.hits = hits
            self.total = total
        }
    }

    /// Everything a row adds to what search already had, for one session and one query.
    public struct Card: Equatable, Sendable {
        /// The words the hits were found for: a row shows its hits only while they are the prompt's now.
        public var terms: [String]
        public var summary: String?
        public var found: Found

        public init(terms: [String], summary: String?, found: Found) {
            self.terms = terms
            self.summary = summary
            self.found = found
        }
    }

    /// A word shorter than this matches too much to say where a session talked of the query.
    public static let minTermLength = 2
    /// The most words searched for: a long message keeps its longest, which say the most.
    public static let maxTerms = 8
    /// The most characters of one prompt or reply scanned, and the most exchanges: a session of thousands of exchanges costs a bounded read.
    public static let scanTextLimit = 20_000
    public static let scanExchangeLimit = 5_000
    /// The window of a hit's text for a row that is not open: a line.
    public static let briefLength = 90

    /// The words of a query to look for: lowercased, edges stripped of punctuation, no short ones and none twice; at most `maxTerms`, the longest, in the order typed.
    public static func terms(_ query: String) -> [String] {
        let edge = CharacterSet.punctuationCharacters.union(.symbols)
        var seen = Set<String>(), words: [String] = []
        for part in query.lowercased().split(whereSeparator: { $0.isWhitespace }) {
            let word = part.trimmingCharacters(in: edge)
            if word.count >= minTermLength, seen.insert(word).inserted { words.append(word) }
        }
        guard words.count > maxTerms else { return words }
        let keep = Set(words.enumerated().sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .prefix(maxTerms).map(\.offset))
        return words.enumerated().filter { keep.contains($0.offset) }.map(\.element)
    }

    /// How many of the words a text must hold to be a hit: any one of one or two words, and half of more.
    public static func needed(for terms: [String]) -> Int { max(1, terms.count / 2) }

    /// The `limit` best texts among a session's prompts (you) and the replies after them (Claude), most words first, then the earliest; `total` counts every one that
    /// held enough of the words. Stops early, with what it has, once `stop` says so.
    public static func hits(prompts: [String], replies: [String], terms: [String], limit: Int = 3, length: Int = 230,
                            stop: () -> Bool = { false }) -> Found {
        guard !terms.isEmpty, limit > 0 else { return Found() }
        let need = needed(for: terms)
        let needles = terms.map { Array($0.utf8) }
        var found: [(score: Int, exchange: Int, speaker: Speaker, text: String)] = []
        for (i, prompt) in prompts.enumerated().prefix(scanExchangeLimit) {
            if stop() { break }
            for (text, speaker) in [(prompt, Speaker.you), (i < replies.count ? replies[i] : "", Speaker.claude)] where !text.isEmpty {
                var lower = String(text.prefix(scanTextLimit)).lowercased()
                let score = lower.withUTF8 { hay in needles.reduce(0) { holds(hay, $1) ? $0 + 1 : $0 } }
                if score >= need { found.append((score, i + 1, speaker, text)) }
            }
        }
        let best = found.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.exchange != b.exchange { return a.exchange < b.exchange }
            return a.speaker == .you && b.speaker == .claude
        }
        return Found(hits: best.prefix(limit).map { hit in
            let text = String(hit.text.prefix(scanTextLimit))
            return Hit(speaker: hit.speaker, exchange: hit.exchange, text: window(text, terms: terms, length: length),
                       brief: window(text, terms: terms, length: briefLength), score: hit.score)
        }, total: found.count)
    }

    /// Whether the bytes `hay` hold the bytes `needle`: by hand, so a Linux host builds it as a Mac does.
    private static func holds(_ hay: UnsafeBufferPointer<UInt8>, _ needle: [UInt8]) -> Bool {
        guard let first = needle.first, needle.count <= hay.count else { return false }
        var i = 0
        let last = hay.count - needle.count
        while i <= last {
            if hay[i] == first {
                var j = 1
                while j < needle.count, hay[i + j] == needle[j] { j += 1 }
                if j == needle.count { return true }
            }
            i += 1
        }
        return false
    }

    /// `text` with its whitespace collapsed; when longer than `length`, a window of about that many characters that starts a little before the first word, cut on word
    /// edges, with an ellipsis where text was left out.
    public static func window(_ text: String, terms: [String], length: Int) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard flat.count > length else { return flat }
        let first = terms.compactMap { flat.range(of: $0, options: .caseInsensitive)?.lowerBound }.min()
        let at = first.map { flat.distance(from: flat.startIndex, to: $0) } ?? 0
        var start = max(0, at - length * 3 / 10)
        let end = min(flat.count, start + length)
        start = max(0, end - length)
        var lower = flat.index(flat.startIndex, offsetBy: start), upper = flat.index(flat.startIndex, offsetBy: end)
        // Whole words only: the start moves on to the next space and the end back to the last one, unless that would leave nothing.
        if start > 0, let space = flat[lower...].firstIndex(of: " "), space < upper { lower = flat.index(after: space) }
        if end < flat.count, let space = flat[lower..<upper].lastIndex(of: " ") { upper = space }
        return (start > 0 ? "… " : "") + flat[lower..<upper] + (end < flat.count ? " …" : "")
    }

    /// A piece of a text, and whether it is one of the words.
    public struct Segment: Equatable, Sendable {
        public var text: String
        public var isMatch: Bool

        public init(text: String, isMatch: Bool) {
            self.text = text
            self.isMatch = isMatch
        }
    }

    /// `text` cut into the words (any case, longest first where they overlap) and what is between them, in order, for drawing the match emphasised.
    public static func segments(_ text: String, terms: [String]) -> [Segment] {
        guard !terms.isEmpty else { return text.isEmpty ? [] : [Segment(text: text, isMatch: false)] }
        let ordered = terms.sorted { $0.count > $1.count }
        var out: [Segment] = []
        var cursor = text.startIndex
        while cursor < text.endIndex {
            var best: Range<String.Index>?
            for term in ordered {
                guard let range = text.range(of: term, options: .caseInsensitive, range: cursor..<text.endIndex) else { continue }
                if best == nil || range.lowerBound < best!.lowerBound { best = range }
            }
            guard let match = best else { break }
            if match.lowerBound > cursor { out.append(Segment(text: String(text[cursor..<match.lowerBound]), isMatch: false)) }
            out.append(Segment(text: String(text[match]), isMatch: true))
            cursor = match.upperBound
        }
        if cursor < text.endIndex { out.append(Segment(text: String(text[cursor...]), isMatch: false)) }
        return out
    }

    // MARK: What the session is

    /// The longest a first prompt's line is kept as a summary.
    public static let firstLineLimit = 160

    /// The line saying what a session is, under its title: the newest block's summary (written by Text generation, only for sessions it reached), else Claude Code's own title
    /// for the session, else the first prompt's first line; never anything made on the way (no model, no network). A candidate the row already shows as its title is
    /// skipped, so the line never says the same thing twice; nil when none is left.
    public static func summary(block: String?, claudeTitle: String?, firstPrompt: String?, shownTitle: String) -> String? {
        let shown = squash(shownTitle).lowercased()
        let first = firstPrompt?.split(whereSeparator: \.isNewline).lazy.map { squash(String($0)) }.first { !$0.isEmpty }
        let line = first.map { $0.count > firstLineLimit ? String($0.prefix(firstLineLimit)).trimmingCharacters(in: .whitespaces) + "…" : $0 }
        for candidate in [block, claudeTitle, line] {
            guard let text = candidate.map(squash), !text.isEmpty, text.lowercased() != shown else { continue }
            return text
        }
        return nil
    }

    /// The summary of the newest block that has one among `blocks` (block number and text; an empty text is a block tried that gave none).
    public static func newestSummary(_ blocks: [(block: Int, summary: String)]) -> String? {
        blocks.filter { !$0.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.max { $0.block < $1.block }?.summary
    }

    private static func squash(_ text: String) -> String { text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }

    /// What a session row says it is doing: a pane's turn while one runs here, else where its tab stands (`LauncherModel.standing`); nil when neither is known.
    public static func state(turn: Turn?, standing: String?) -> String? {
        if let turn {
            switch turn {
            case .working, .background: return "Working"
            case .waiting: return "Waiting"
            case .permission, .question, .plan, .input: return "Needs you"
            case .failed: return "Stopped"
            }
        }
        return standing
    }
}

/// How tall a session row is: fixed from what it shows, as every row of the launcher is, so the window can follow the list (`LauncherModel.searchPanelHeight`). A line is
/// the 11.5 point text's; a text's lines are counted from its length, so a row is a line too tall at worst, never one that clips.
public enum SessionRowLayout {
    public static let padding = 14.0
    public static let titleLine = 17.0
    public static let textLine = 14.0
    public static let gap = 3.0
    public static let hitGap = 5.0
    /// The row's last line when it is open: how many matches there were, and the key to open it.
    public static let footLine = 18.0
    /// About how many characters of the 11.5 point text fit on a line of the panel's width, after the tile and, for a hit, its label.
    public static let charactersPerLine = 100
    public static let hitLinesMax = 3
    public static let summaryLinesOpen = 2
    /// The hits an open row lists.
    public static let hitsShown = 3
    /// The most the list of rows is tall before it scrolls (`LauncherModel.searchPanelHeight`): about six results, one of them open.
    public static let listMax = 560.0

    /// How many lines `text` takes, at least one and at most `limit`.
    public static func lines(_ text: String, limit: Int) -> Int {
        min(limit, max(1, (text.count + charactersPerLine - 1) / charactersPerLine))
    }

    /// A row that is not the selected one: its title, a line of what the session is when it has one, and a line of the match.
    public static func closed(summary: Bool) -> Double {
        padding + titleLine + (summary ? gap + textLine : 0) + gap + textLine
    }

    /// The selected row: the title, the summary in up to two lines, then each hit in up to three (or, with none, the one line of match that a closed row has), and the foot.
    public static func open(summary: String?, hits: [SessionBlurb.Hit]) -> Double {
        var height = padding + titleLine
        if let summary { height += gap + Double(lines(summary, limit: summaryLinesOpen)) * textLine }
        if hits.isEmpty {
            height += gap + textLine
        } else {
            for hit in hits.prefix(hitsShown) { height += hitGap + Double(lines(hit.text, limit: hitLinesMax)) * textLine }
        }
        return height + gap + footLine
    }

    /// A row of the list for `heights`: one of fixed height (a tab's), or a session with what it shows.
    public enum Row {
        case fixed(Double)
        case session(summary: String?, hits: [SessionBlurb.Hit])
    }

    /// Each row's height with the `selected` one open and the others closed (nil: none open); moving the selection moves which one grows.
    public static func heights(_ rows: [Row], selected: Int?) -> [Double] {
        rows.enumerated().map { i, row in
            switch row {
            case .fixed(let height): height
            case .session(let summary, let hits): i == selected ? open(summary: summary, hits: hits) : closed(summary: summary != nil)
            }
        }
    }

    /// The list's height: the rows' together, until it passes `listMax` and scrolls.
    public static func listHeight(_ heights: [Double]) -> Double { min(listMax, heights.reduce(0, +)) }
}
