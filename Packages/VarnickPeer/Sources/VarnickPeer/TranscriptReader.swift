import Foundation

/// What the search index keeps of one Claude Code transcript (`~/.claude/projects/<folder>/<id>.jsonl`)
/// that holds a conversation the user typed into.
public struct TranscriptSession: Equatable, Sendable {
    /// Claude's `ai-title`; empty when it never gave one.
    public var title = ""
    /// The name the user gave it with `/rename` (the last `custom-title`); empty when never renamed.
    public var customTitle = ""
    /// The `--agent` it was started with.
    public var agent = ""
    /// The `cwd` that encodes to the transcript's own folder, so resuming there finds this transcript.
    public var directory = ""
    /// What the user typed, oldest first, each cut at `maxPrompt` characters.
    public var prompts: [String] = []
    /// What Claude last wrote in answer to each prompt, by position (empty when it wrote no text), each cut at `maxReply` characters.
    public var replies: [String] = []
    /// Unix seconds of the first and last prompt.
    public var firstPrompt: Int64 = 0
    public var lastPrompt: Int64 = 0

    public init() {}
}

/// How many background agents, teammates, workflows and shells a turn ended with still running. A teammate counts
/// only while it is busy: Claude Code lists an idle one as running until its team shuts down.
public struct BackgroundWork: Equatable, Sendable {
    public var agents = 0
    public var teammates = 0
    public var workflows = 0
    public var shells = 0

    public init(agents: Int = 0, teammates: Int = 0, workflows: Int = 0, shells: Int = 0) {
        self.agents = agents
        self.teammates = teammates
        self.workflows = workflows
        self.shells = shells
    }

    public var isEmpty: Bool { agents == 0 && teammates == 0 && workflows == 0 && shells == 0 }
}

/// Claude Code's transcript format is undocumented; this reads the few fields the index needs and
/// returns nil for anything that isn't a session the user typed into (tools running Claude Code
/// headless, subagents). Only lines carrying one of the markers are parsed, since a transcript is
/// mostly tool output.
public enum TranscriptReader {
    public static let maxPrompt = 2000
    /// The most of a reply an exchange can hold (`SessionExchanges`).
    public static let maxReply = 1000
    /// Joins a session's prompts, and its replies, in the archive; a prompt can hold any other character.
    public static let recordSeparator: Character = "\u{1e}"

    /// Where Claude Code keeps the conversation's transcript, for a session run in `directory`.
    public static func path(directory: String, conversation: String) -> String {
        "\(NSHomeDirectory())/.claude/projects/\(Project.claudeFolder(directory))/\(conversation).jsonl"
    }

    /// Whether the conversation has a transcript with something in it: an empty file, which Claude Code can leave, holds none (`--resume`
    /// finds nothing, `--session-id` refuses the id).
    public static func hasConversation(directory: String, conversation: String) -> Bool {
        hasContent(atPath: path(directory: directory, conversation: conversation))
    }

    /// Whether the file is there and not empty.
    public static func hasContent(atPath file: String) -> Bool {
        size(ofFile: file).map { $0 > 0 } ?? false
    }

    private static func size(ofFile file: String) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: file))?[.size] as? NSNumber)?.intValue
    }

    /// Removes the conversation's transcript if it is empty, so a session can start again under its id. Only a uuid names one.
    public static func removeEmpty(directory: String, conversation: String) {
        guard UUID(uuidString: conversation) != nil else { return }
        let file = path(directory: directory, conversation: conversation)
        guard size(ofFile: file) == 0 else { return }
        try? FileManager.default.removeItem(atPath: file)
    }

    /// The name Claude Code last gave the conversation (its `ai-title` entries), for a
    /// conversation that is no longer on screen to take its terminal title from.
    /// A transcript can be hundreds of megabytes: off the main thread only.
    public static func title(directory: String, conversation: String) -> String? {
        title(path: path(directory: directory, conversation: conversation))
    }

    /// Read from the end a `piece` at a time, so a long transcript takes no more memory than a short one. A line longer than a piece is passed
    /// over: a title's is a few hundred bytes.
    public static func title(path: String, piece: Int = 1 << 20) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path), var end = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        while end > 0 {
            let start = end > UInt64(piece) ? end - UInt64(piece) : 0
            var title: String?
            autoreleasepool {
                guard let (data, midLine) = read(handle, from: start, to: end) else { return end = 0 }
                title = lines(of: data, startsMidLine: midLine).reversed().lazy
                    .compactMap { line in line.withUnsafeBytes { has($0, "\"ai-title\"") ? object($0)?["aiTitle"] as? String : nil } }
                    .first
                // The line this piece begins inside is read whole as the last of the next one, further back.
                let cut = midLine ? data.firstIndex(of: 0x0A).map { start + UInt64($0 - data.startIndex) + 1 } : nil
                end = cut.flatMap { $0 < end ? $0 : nil } ?? start
            }
            if let title { return title }
        }
        return nil
    }

    /// `folder` is the transcript's folder name under `~/.claude/projects`.
    public static func read(_ data: Data, folder: String) -> TranscriptSession? {
        var session = TranscriptSession()
        var directory: String?
        let dates = dateParser()
        var reply = ""
        // The next typed prompt, or the end, closes the exchange before it with the last reply seen.
        func closeExchange() {
            if session.replies.count < session.prompts.count { session.replies.append(reply) }
            reply = ""
        }

        data.withUnsafeBytes { (all: UnsafeRawBufferPointer) in
            forEachLine(in: all) { line in
                if directory == nil, let cwd = cwd(in: line), Project.claudeFolder(cwd) == folder { directory = cwd }
                if has(line, "\"type\":\"user\""), has(line, "\"kind\":\"human\"") {
                    guard let json = object(line), json["type"] as? String == "user",
                          (json["origin"] as? [String: Any])?["kind"] as? String == "human",
                          json["isSidechain"] as? Bool != true,
                          let text = promptText(json["message"]) else { return }
                    closeExchange()
                    session.prompts.append(text)
                    if let stamp = (json["timestamp"] as? String).flatMap(dates.date(from:)) {
                        let seconds = Int64(stamp.timeIntervalSince1970)
                        session.firstPrompt = session.firstPrompt == 0 ? seconds : min(session.firstPrompt, seconds)
                        session.lastPrompt = max(session.lastPrompt, seconds)
                    }
                } else if has(line, "\"type\":\"ai-title\""), let json = object(line), json["type"] as? String == "ai-title",
                          let title = json["aiTitle"] as? String {
                    session.title = title
                } else if has(line, "\"type\":\"custom-title\""), let json = object(line), json["type"] as? String == "custom-title",
                          let name = json["customTitle"] as? String {
                    session.customTitle = name
                } else if !session.prompts.isEmpty, has(line, "\"type\":\"assistant\""), has(line, "\"type\":\"text\""),
                          let text = replyText(object(line)) {
                    reply = text
                } else if has(line, "\"type\":\"agent-setting\""), let json = object(line), json["type"] as? String == "agent-setting",
                          let agent = json["agentSetting"] as? String {
                    session.agent = agent
                }
            }
        }
        closeExchange()
        guard !session.prompts.isEmpty, let directory else { return nil }
        session.directory = directory
        return session
    }

    /// The string, or the text blocks of a list (images left out). A slash command, which the
    /// transcript wraps in tags, reads `/name args`.
    private static func promptText(_ message: Any?, limit: Int = maxPrompt) -> String? {
        let content = (message as? [String: Any])?["content"]
        var text = ""
        if let string = content as? String {
            text = string
        } else if let blocks = content as? [[String: Any]] {
            text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
        }
        if let name = between(text, "<command-name>", "</command-name>") {
            let args = between(text, "<command-args>", "</command-args>") ?? ""
            text = (name.hasPrefix("/") ? name : "/" + name) + " " + args
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(limit))
    }

    /// The text blocks of an assistant entry; nil for a subagent's, for one Claude Code wrote itself (its model is
    /// `<synthetic>`: API errors and the like) and for one with no text, so the reply stays the last text Claude wrote.
    private static func replyText(_ entry: [String: Any]?, limit: Int = maxReply) -> String? {
        guard let entry, entry["type"] as? String == "assistant", entry["isSidechain"] as? Bool != true,
              let message = entry["message"] as? [String: Any], message["model"] as? String != "<synthetic>",
              let blocks = message["content"] as? [[String: Any]] else { return nil }
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            .replacingOccurrences(of: String(recordSeparator), with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(limit))
    }

    private static func between(_ text: String, _ open: String, _ close: String) -> String? {
        guard let a = text.range(of: open), let b = text.range(of: close, range: a.upperBound ..< text.endIndex) else { return nil }
        return String(text[a.upperBound ..< b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Calls `body` with each line of `all`; the last may end without a newline.
    private static func forEachLine(in all: UnsafeRawBufferPointer, _ body: (UnsafeRawBufferPointer) -> Void) {
        var start = 0
        while start < all.count {
            let newline = memchr(all.baseAddress! + start, 0x0A, all.count - start)
            let end = newline.map { all.baseAddress!.distance(to: UnsafeRawPointer($0)) } ?? all.count
            body(UnsafeRawBufferPointer(rebasing: all[start ..< end]))
            start = end + 1
        }
    }

    private static func dateParser() -> ISO8601DateFormatter {
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return dates
    }

    private static func object(_ line: UnsafeRawBufferPointer) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any]
    }

    private static func has(_ line: UnsafeRawBufferPointer, _ marker: StaticString) -> Bool {
        guard let base = line.baseAddress, line.count >= marker.utf8CodeUnitCount else { return false }
        return memmem(base, line.count, marker.utf8Start, marker.utf8CodeUnitCount) != nil
    }

    /// The first `"cwd":"…"` on the line. A path with an escape in it goes through the JSON parser.
    private static func cwd(in line: UnsafeRawBufferPointer) -> String? {
        let marker: StaticString = "\"cwd\":\""
        guard let base = line.baseAddress,
              let found = memmem(base, line.count, marker.utf8Start, marker.utf8CodeUnitCount) else { return nil }
        let from = base.distance(to: UnsafeRawPointer(found)) + marker.utf8CodeUnitCount
        var i = from
        while i < line.count, line[i] != 0x22 {
            if line[i] == 0x5C { i += 1 }
            i += 1
        }
        guard i < line.count else { return nil }
        let raw = Data(line[from ..< i])
        if !raw.contains(0x5C) { return String(decoding: raw, as: UTF8.self) }
        return (try? JSONSerialization.jsonObject(with: Data("\"".utf8) + raw + Data("\"".utf8), options: .fragmentsAllowed)) as? String
    }
}

/// One exchange of a conversation as a reader sees it (`TranscriptReader.exchanges`): a typed prompt and everything Claude wrote before the next.
public struct TranscriptExchange: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        /// One text block Claude wrote.
        case claude(String)
        /// A one-line note of an entry that is neither a typed prompt nor Claude's text: a task notification, a teammate's message, an interruption.
        case marker(String)
    }

    /// From 1, in the order the index counts typed prompts.
    public var number: Int
    /// When the prompt was typed.
    public var at: Date?
    public var prompt: String
    public var parts: [Part]

    public init(number: Int, at: Date?, prompt: String, parts: [Part] = []) {
        self.number = number
        self.at = at
        self.prompt = prompt
        self.parts = parts
    }
}

extension TranscriptReader {
    /// A conversation as exchanges for a session to read: each typed prompt in full and every text Claude wrote before the next, in order. Tool
    /// calls and output, thinking, sidechains and synthetic entries are left out; notifications and interruptions are one-line markers.
    /// An exchange starts at a prompt by `read`'s rule, so the count matches the index.
    public static func exchanges(_ data: Data) -> [TranscriptExchange] {
        var found: [TranscriptExchange] = []
        let dates = dateParser()
        data.withUnsafeBytes { (all: UnsafeRawBufferPointer) in
            forEachLine(in: all) { line in
                // Most user lines are tool results: only those with an origin, or the interrupt's text, are parsed.
                if has(line, "\"type\":\"user\""), has(line, "\"origin\"") || has(line, "[Request interrupted") {
                    guard let json = object(line), json["type"] as? String == "user", json["isSidechain"] as? Bool != true else { return }
                    let kind = (json["origin"] as? [String: Any])?["kind"] as? String
                    if kind == "human" {
                        guard let text = promptText(json["message"], limit: .max) else { return }
                        found.append(TranscriptExchange(number: found.count + 1, at: (json["timestamp"] as? String).flatMap(dates.date(from:)), prompt: text))
                    } else if !found.isEmpty, let marker = marker(of: json, kind: kind) {
                        found[found.count - 1].parts.append(.marker(marker))
                    }
                } else if !found.isEmpty, has(line, "\"type\":\"assistant\""), has(line, "\"type\":\"text\""),
                          let text = replyText(object(line), limit: .max) {
                    found[found.count - 1].parts.append(.claude(text))
                }
            }
        }
        return found
    }

    /// The note an entry that is not a typed prompt leaves in a read; nil for the entries that leave none (tool results, Claude Code's context).
    private static func marker(of entry: [String: Any], kind: String?) -> String? {
        switch kind {
        case "task-notification": return "[a background task reported]"
        case "peer": return "[a message from a teammate]"
        case "auto-continuation": return "[Claude continued by itself]"
        case .some: return nil
        case .none:
            guard let blocks = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return nil }
            let interrupted = blocks.contains { $0["type"] as? String == "text" && ($0["text"] as? String)?.hasPrefix(interruptMarker) == true }
            return interrupted ? "[the user interrupted]" : nil
        }
    }
}

/// How a transcript ends, for a turn Claude Code fired no hook to end (`PaneFolder.corrected`, ADR 0010).
extension TranscriptReader {
    private static let tailSize = 64 * 1024
    /// An entry written this much before the marker can't have been stamped out of order around it.
    private static let reorderWindow: TimeInterval = 10
    private static let interruptMarker = "[Request interrupted by user"
    private static let denialText = "STOP what you are doing and wait for the user"

    /// When the user stopped Claude with Esc or a plain Deny, if that is how the last 64 KB of the transcript
    /// ends: a marker entry that no conversation entry follows or is stamped after.
    public static func stoppedAt(path: String) -> Date? {
        guard let (tail, startsMidLine) = readTail(path) else { return nil }
        return stoppedAt(tail: tail, startsMidLine: startsMidLine)
    }

    /// The name the user gave the conversation with `/rename` (the last `custom-title` in the last 64 KB), if the
    /// tail holds one. Claude Code's undocumented format: a renamed entry type finds nothing, with no error.
    public static func customTitle(path: String) -> String? {
        guard let (tail, startsMidLine) = readTail(path) else { return nil }
        return customTitle(tail: tail, startsMidLine: startsMidLine)
    }

    static func customTitle(tail: Data, startsMidLine: Bool) -> String? {
        let lines = lines(of: tail, startsMidLine: startsMidLine)
        for line in lines.reversed() {
            guard line.withUnsafeBytes({ has($0, "\"type\":\"custom-title\"") }),
                  let entry = line.withUnsafeBytes({ object($0) }), entry["type"] as? String == "custom-title",
                  let name = entry["customTitle"] as? String else { continue }
            return name
        }
        return nil
    }

    /// What one read of the last 64 KB of the transcript finds, for a pane's watch: its names, the /rename name (`customTitle`) and whether a title of
    /// Claude's (an `ai-title` entry) is there, which a pane shows ahead of a title Varnick wrote (`SessionTitleRules`), and its context use
    /// (`context`, which reads further back when the tail holds no reply). Nil when the file can't be read. Claude Code's undocumented format: a
    /// renamed entry type finds nothing, with no error. Off the main thread only (`PaneFiles.found`): the longer reads are megabytes.
    /// `onRead` is told the size of each read the file takes, the tail's first: what a check counts to show the search reads each byte once.
    public static func tailFacts(path: String, onRead: ((Int) -> Void)? = nil) -> (customTitle: String?, hasClaudeTitle: Bool, context: ContextUse?)? {
        // One handle for the tail and every step further back: a transcript replaced meanwhile is never read half from one file and half from another.
        guard let handle = FileHandle(forReadingAtPath: path), let end = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        let start = end > UInt64(tailSize) ? end - UInt64(tailSize) : 0
        guard let (tail, mid) = read(handle, from: start, to: end) else { return nil }
        onRead?(tail.count)
        return (customTitle(tail: tail, startsMidLine: mid), hasClaudeTitle(tail: tail, startsMidLine: mid),
                context(handle: handle, firstTail: tail, firstStart: start, firstMidLine: mid, onRead: onRead))
    }

    /// How far back a search for the last reply or compaction goes: Claude Code writes 100 KB to 3 MB of attachments and the summary right after a
    /// compaction marker (measured on 161 real ones), so the marker leaves the 64 KB tail before a look sees it.
    static let contextSearchSizes = [256 * 1024, 1024 * 1024, 4 * 1024 * 1024, 8 * 1024 * 1024]

    /// `context(tail:)` of the 64 KB tail, then of the bytes before it while it finds neither a reply nor a compaction, up to the last of
    /// `contextSearchSizes` back from the tail's end. A transcript that has neither that far back leaves the pane's context as it was.
    /// Each step reads only what the steps before did not: they found nothing, so what they saw changes nothing. The line a step cuts in two is read whole by joining the
    /// piece the step before left (`carry`: the first line of what it read, which it did not look at; none when that read began at a line's start, and so looked at all of it).
    /// `firstStart` is where in the file the tail began, `firstMidLine` whether that was inside a line.
    static func context(handle: FileHandle, firstTail: Data, firstStart: UInt64, firstMidLine: Bool, onRead: ((Int) -> Void)? = nil) -> ContextUse? {
        if let found = context(tail: firstTail, startsMidLine: firstMidLine) { return found }
        guard firstStart > 0 else { return nil }
        let end = firstStart + UInt64(firstTail.count)
        var from = firstStart
        var carry = firstMidLine ? Data(firstTail.prefix { $0 != 0x0A }) : Data()
        for size in contextSearchSizes {
            let start = end > UInt64(size) ? end - UInt64(size) : 0
            guard start < from else { continue }
            guard let (earlier, mid) = read(handle, from: start, to: from) else { return nil }
            onRead?(earlier.count)
            let chunk = earlier + carry
            if let found = context(tail: chunk, startsMidLine: mid) { return found }
            if start == 0 { return nil }
            carry = mid ? Data(chunk.prefix { $0 != 0x0A }) : Data()
            from = start
        }
        return nil
    }

    /// The `usage` of the last assistant entry in the tail that has one, as the context the session holds: input plus cache-creation plus
    /// cache-read tokens, with that entry's model. The entries that don't count are a subagent's (`isSidechain`), the `<synthetic>` ones Claude
    /// Code writes for an error, and any with no tokens. A `compact_boundary` entry after it means the count is stale: the tokens are nil until
    /// the next reply. The tokens before the last compaction in the tail (`compactMetadata.preTokens`) are `compactedAt`. Nil when the tail holds
    /// neither a reply nor a compaction.
    static func context(tail: Data, startsMidLine: Bool) -> ContextUse? {
        var use: ContextUse?
        for line in lines(of: tail, startsMidLine: startsMidLine).reversed() {
            // Only a line that says so is parsed: most of a transcript is tool output.
            let boundary = line.withUnsafeBytes { has($0, "\"compact_boundary\"") }
            let usage = use == nil && line.withUnsafeBytes { has($0, "\"type\":\"assistant\"") && has($0, "\"usage\":") }
            guard boundary || usage, let entry = line.withUnsafeBytes({ object($0) }) else { continue }
            if entry["type"] as? String == "system", entry["subtype"] as? String == "compact_boundary" {
                // The last one: a reply after it is the context now, none leaves the count stale.
                let before = ((entry["compactMetadata"] as? [String: Any])?["preTokens"] as? NSNumber)?.intValue
                return ContextUse(model: use?.model ?? "", tokens: use?.tokens, compactedAt: before.flatMap { $0 > 0 ? $0 : nil })
            }
            guard use == nil, entry["type"] as? String == "assistant", entry["isSidechain"] as? Bool != true,
                  let message = entry["message"] as? [String: Any], let model = message["model"] as? String, model != "<synthetic>",
                  let used = message["usage"] as? [String: Any] else { continue }
            let tokens = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + ((used[$1] as? NSNumber)?.intValue ?? 0) }
            guard tokens > 0 else { continue }
            use = ContextUse(model: model, tokens: tokens)
        }
        return use
    }

    static func hasClaudeTitle(tail: Data, startsMidLine: Bool) -> Bool {
        let lines = lines(of: tail, startsMidLine: startsMidLine)
        return lines.reversed().contains { line in
            line.withUnsafeBytes { has($0, "\"type\":\"ai-title\"") }
                && line.withUnsafeBytes({ object($0) })?["type"] as? String == "ai-title"
        }
    }

    /// The tail's lines, without the empty ones and without a first one that begins before the tail does. `Data.split` gives the same a byte
    /// at a time, which was most of what a read of the tail cost (`make bench-panes`).
    private static func lines(of tail: Data, startsMidLine: Bool) -> [Data] {
        var lines = [Data]()
        tail.withUnsafeBytes { (all: UnsafeRawBufferPointer) in
            forEachLine(in: all) { line in
                guard !line.isEmpty, let base = all.baseAddress, let start = line.baseAddress.map({ base.distance(to: $0) }) else { return }
                lines.append(tail[tail.startIndex + start ..< tail.startIndex + start + line.count])
            }
        }
        // The first line is cut unless the read begins with the newline that ended it: then there is no piece of it, and the next line is whole.
        if startsMidLine, tail.first != 0x0A, !lines.isEmpty { lines.removeFirst() }
        return lines
    }

    /// The last `bytes` (64 KB) of the file, and whether it starts in the middle of a line.
    private static func readTail(_ path: String, size bytes: Int = tailSize) -> (Data, startsMidLine: Bool)? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        return read(handle, from: size > UInt64(bytes) ? size - UInt64(bytes) : 0, to: size).map { ($0.0, $0.midLine) }
    }

    /// The bytes `start` to `end` of an open file, and whether they begin inside a line. The byte before `start` is looked at too: when it is a newline the first line is whole
    /// and kept, where a read cut anywhere else drops its first (partial) line (`lines(of:startsMidLine:)`).
    private static func read(_ handle: FileHandle, from start: UInt64, to end: UInt64) -> (Data, midLine: Bool)? {
        let before: UInt64 = start > 0 ? 1 : 0
        guard end >= start, (try? handle.seek(toOffset: start - before)) != nil,
              let data = try? handle.read(upToCount: Int(end - start + before)) else { return nil }
        guard before == 1 else { return (data, false) }
        guard let first = data.first else { return (Data(), true) }
        return (Data(data.dropFirst()), first != 0x0A)
    }

    /// The text of the last assistant message in the last 64 KB of the transcript that is dated no earlier than `since`: the answer of a voice
    /// session's turn when the Stop input has no `last_assistant_message` (an older Claude Code). Nil when there is none.
    public static func lastAssistantText(path: String, since: Date) -> String? {
        guard let (tail, startsMidLine) = readTail(path) else { return nil }
        return lastAssistantText(tail: tail, startsMidLine: startsMidLine, since: since)
    }

    static func lastAssistantText(tail: Data, startsMidLine: Bool, since: Date) -> String? {
        let lines = lines(of: tail, startsMidLine: startsMidLine)
        let dates = dateParser()
        for line in lines.reversed() {
            // A line that doesn't parse may be one being written.
            guard let entry = line.withUnsafeBytes({ object($0) }) else { continue }
            guard entry["type"] as? String == "assistant", entry["isSidechain"] as? Bool != true,
                  let at = (entry["timestamp"] as? String).flatMap(dates.date(from:)) else { continue }
            if at < since { return nil }
            let blocks = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    static func stoppedAt(tail: Data, startsMidLine: Bool) -> Date? {
        let lines = lines(of: tail, startsMidLine: startsMidLine)
        let dates = dateParser()
        var stop: Date?
        for line in lines.reversed() {
            // A line that doesn't parse may be one being written, so the end isn't known.
            guard let entry = line.withUnsafeBytes({ object($0) }) else { return stop }
            guard let type = entry["type"] as? String, type == "user" || type == "assistant",
                  entry["isSidechain"] as? Bool != true, !isLocalOrMeta(entry) else { continue }
            let at = (entry["timestamp"] as? String).flatMap(dates.date(from:))
            if let marker = stop {
                // Agent teams write a teammate's message before an automatic marker stamped a moment earlier,
                // and Claude goes on working.
                guard let at else { continue }
                if at > marker { return nil }
                if at < marker - reorderWindow { return marker }
            } else {
                guard type == "user", stops(entry), let at else { return nil }
                stop = at
            }
        }
        return stop
    }

    /// The kind of API error if the tail's last conversation entry is Claude Code's API-error entry, dated no more than
    /// `PaneFolder.staleWindow` before `since` (the hook writes the turn file just after the entry).
    static func apiFailure(tail: Data, startsMidLine: Bool, since: Date) -> TurnFailure? {
        let lines = lines(of: tail, startsMidLine: startsMidLine)
        let dates = dateParser()
        for line in lines.reversed() {
            // A line that doesn't parse may be one being written, so the end isn't known.
            guard let entry = line.withUnsafeBytes({ object($0) }) else { return nil }
            guard let type = entry["type"] as? String, type == "user" || type == "assistant",
                  entry["isSidechain"] as? Bool != true, !isLocalOrMeta(entry) else { continue }
            guard type == "assistant", entry["isApiErrorMessage"] as? Bool == true,
                  let at = (entry["timestamp"] as? String).flatMap(dates.date(from:)), at >= since - PaneFolder.staleWindow
            else { return nil }
            return TurnFailure(error: entry["error"] as? String)
        }
        return nil
    }

    /// Entries the transcript keeps for context, not for Claude: a skill's text, and a slash or `!` command
    /// the user ran (typing it is no new turn, so an Esc before it still stands).
    private static func isLocalOrMeta(_ entry: [String: Any]) -> Bool {
        if entry["isMeta"] as? Bool == true { return true }
        guard (entry["origin"] as? [String: Any])?["kind"] as? String != "human",
              let text = (entry["message"] as? [String: Any])?["content"] as? String else { return false }
        return ["<command-name>", "<local-command-", "<bash-input>", "<bash-std"].contains { text.hasPrefix($0) }
    }

    /// Claude Code's text for an interrupt is the one text block of a user entry with no `origin`
    /// ("[Request interrupted by user]" for Esc, "… for tool use]" after a Deny or over a tool), or a tool
    /// result's. A plain Deny's tool result also says to stop; one with feedback doesn't, and Claude goes on.
    private static func stops(_ entry: [String: Any]) -> Bool {
        guard (entry["origin"] as? [String: Any])?["kind"] as? String != "human",
              let blocks = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return false }
        return blocks.contains { block in
            switch block["type"] as? String {
            case "text":
                return (block["text"] as? String)?.hasPrefix(interruptMarker) == true
            case "tool_result":
                guard block["is_error"] as? Bool == true else { return false }
                let text = text(of: block["content"])
                return text.hasPrefix(interruptMarker)
                    || (entry["toolDenialKind"] as? String == "user-rejected" && text.contains(denialText))
            default:
                return false
            }
        }
    }

    /// A tool result's content is a string, or text blocks.
    private static func text(of content: Any?) -> String {
        if let string = content as? String { return string }
        return (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
}

/// A task the `Stop` input lists as running (`PaneFolder.runningTasks`).
struct RunningTask: Equatable {
    enum Kind: String {
        case shell, subagent, teammate, workflow

        /// A subagent or teammate runs again when sent a message; a shell or workflow does not (a resumed workflow gets a new id).
        var neverRunsAgain: Bool { self == .shell || self == .workflow }
    }

    var id: String
    var kind: Kind
    var description: String
}

/// The tasks the `Stop` input lists as running, and when the input was saved.
struct StopInput {
    var tasks: [RunningTask]
    var savedAt: Date
}

/// Background agents, teammates, workflows and shells still running when a turn ended (ADR 0010).
extension TranscriptReader {
    private static let endedStatuses: Set<String> = ["completed", "failed", "killed", "stopped"]

    /// The Stop input's tasks, less those notified ended in the 64 KB tail; a teammate counts only while it is busy
    /// (`busyTeammates`), which reads the pane's `earlier` conversations too. With no Stop input, workflows come from
    /// `turn_duration` (`pendingBackground`).
    /// The same tail read gives the API error (`apiFailure`), which counts only with no background work.
    static func endOfWaitingTurn(path: String, since: Date, input: StopInput, earlier: [String]) -> (work: BackgroundWork, failure: TurnFailure?) {
        guard let (tail, startsMidLine) = readTail(path) else { return (BackgroundWork(), nil) }
        var (work, teammates) = pendingBackground(tail: tail, startsMidLine: startsMidLine, since: since, input: input)
        if !teammates.isEmpty { work.teammates = busyTeammates(path: path, earlier: earlier, among: teammates) }
        return (work, work.isEmpty ? apiFailure(tail: tail, startsMidLine: startsMidLine, since: since) : nil)
    }

    /// The count without teammates, which need the rest of the transcript, and the teammates not notified ended. A shell's
    /// or workflow's end counts whenever it came (`RunningTask.Kind.neverRunsAgain`); a subagent's only after the input was saved.
    /// With no tasks in the input, only the workflows the last `turn_duration` counts (`workflowsPending`).
    static func pendingBackground(tail: Data, startsMidLine: Bool, since: Date, input: StopInput)
        -> (work: BackgroundWork, teammates: [RunningTask]) {
        let lines = lines(of: tail, startsMidLine: startsMidLine)
        if input.tasks.isEmpty { return (BackgroundWork(workflows: workflowsPending(lines: lines, since: since)), []) }
        let dates = dateParser()
        let saved = input.savedAt - PaneFolder.staleWindow
        // The ids of every task a notification says ended (a shell, an agent, a workflow, or a Monitor's stream).
        var ended = Set<String>(), endedSinceSaved = Set<String>(), stoppedByUser = [String]()
        for line in lines.reversed() {
            guard line.withUnsafeBytes({ has($0, "\"kind\":\"task-notification\"") || has($0, "\"commandMode\":\"task-notification\"") }),
                  let entry = line.withUnsafeBytes({ object($0) }), entry["isSidechain"] as? Bool != true,
                  let text = notificationText(entry) else { continue }
            let afterSaved = (entry["timestamp"] as? String).flatMap(dates.date(from:)).map { $0 >= saved } ?? true
            // A stop by the user is plain text with the agents' descriptions, not their ids.
            if afterSaved { stoppedByUser += stoppedDescriptions(in: text) }
            guard let status = between(text, "<status>", "</status>"), endedStatuses.contains(status),
                  let id = between(text, "<task-id>", "</task-id>") else { continue }
            ended.insert(id)
            if afterSaved { endedSinceSaved.insert(id) }
        }
        // A stop names a description, so it removes the tasks with that description only if no more are running than it
        // names: otherwise it can't be told which was stopped, and showing Running is the cheaper mistake.
        var stopped = Set<String>()
        for (description, count) in Dictionary(stoppedByUser.map { ($0, 1) }, uniquingKeysWith: +) {
            let named = input.tasks.filter { !$0.kind.neverRunsAgain && $0.description == description }
            if named.count <= count { stopped.formUnion(named.map(\.id)) }
        }
        let live = input.tasks.filter { task in
            task.kind.neverRunsAgain ? !ended.contains(task.id) : !endedSinceSaved.contains(task.id) && !stopped.contains(task.id)
        }
        func count(_ kind: RunningTask.Kind) -> Int { live.filter { $0.kind == kind }.count }
        return (BackgroundWork(agents: count(.subagent), workflows: count(.workflow), shells: count(.shell)), live.filter { $0.kind == .teammate })
    }

    /// The fallback for a turn with no Stop input (an Esc fires no `Stop`, and a workflow goes on running): the last
    /// `turn_duration`'s `pendingWorkflowCount`, if it is dated no earlier than `PaneFolder.staleWindow` before `since`,
    /// less the workflows whose end was notified after it (by `<task-id>`, from the summary's English start). Claude Code
    /// 2.1.295 writes no `turn_duration` once a session has started a named agent, so this covers only sessions that haven't.
    private static func workflowsPending(lines: [Data], since: Date) -> Int {
        let dates = dateParser()
        var ended = Set<String>()
        for line in lines.reversed() {
            let isEnd = line.withUnsafeBytes { has($0, "\"subtype\":\"turn_duration\"") }
            guard isEnd || line.withUnsafeBytes({ has($0, "\"kind\":\"task-notification\"") || has($0, "\"commandMode\":\"task-notification\"") }),
                  let entry = line.withUnsafeBytes({ object($0) }), entry["isSidechain"] as? Bool != true else { continue }
            if isEnd {
                guard entry["type"] as? String == "system", entry["subtype"] as? String == "turn_duration" else { continue }
                guard let at = (entry["timestamp"] as? String).flatMap(dates.date(from:)), at >= since - PaneFolder.staleWindow else { return 0 }
                return max(0, (entry["pendingWorkflowCount"] as? Int ?? 0) - ended.count)
            }
            guard let text = notificationText(entry), let status = between(text, "<status>", "</status>"), endedStatuses.contains(status),
                  let id = between(text, "<task-id>", "</task-id>"), let summary = between(text, "<summary>", "</summary>"),
                  summary.hasPrefix("Dynamic workflow") || summary.hasPrefix("Background workflow") else { continue }
            ended.insert(id)
        }
        return 0
    }

    /// The descriptions a stop by the user names, as Claude Code words it (2.1.295): `Background agent "…" was stopped
    /// by the user.`, or `N background agents were stopped by the user: "…", "…".` Each is the task's own description,
    /// which Claude Code cut at 50 characters and "..." if it made it from the prompt, so it matches whole.
    private static func stoppedDescriptions(in text: String) -> [String] {
        if text.hasPrefix("Background agent \""), text.hasSuffix("\" was stopped by the user.") {
            return [String(text.dropFirst("Background agent \"".count).dropLast("\" was stopped by the user.".count))]
        }
        guard let list = text.range(of: " background agents were stopped by the user: \""), text.hasSuffix("\".") else { return [] }
        return text[list.upperBound...].dropLast(2).components(separatedBy: "\", \"")
    }

    /// A task notification's text: a user entry, which starts a turn, or an `attachment` (`queued_command`), which is how
    /// an end in mid-turn arrives.
    private static func notificationText(_ entry: [String: Any]) -> String? {
        switch entry["type"] as? String {
        case "user":
            guard (entry["origin"] as? [String: Any])?["kind"] as? String == "task-notification",
                  let content = (entry["message"] as? [String: Any])?["content"] else { return nil }
            return text(of: content)
        case "attachment":
            guard let attachment = entry["attachment"] as? [String: Any], attachment["type"] as? String == "queued_command",
                  attachment["commandMode"] as? String == "task-notification" else { return nil }
            return attachment["prompt"] as? String
        default:
            return nil
        }
    }
}

/// What the transcript says of one named teammate. `busyAt` is when the lead spawned it or last sent it a message,
/// `idleAt` when it last told the lead it was idle (the notification's own stamp, since the lead reads it much later).
private struct Teammate: Codable {
    var description: String?
    var busyAt = Date.distantPast
    var idleAt = Date.distantPast

    var isBusy: Bool { busyAt >= idleAt }
}

/// The teammates of each transcript read so far and how far into it, so a transcript is read once and then only what
/// was added to it: in memory by the app, and by a relay, which is a new process for each ask, from the file the last one
/// left in `teams/` (`keepSaved`). Relays write over each other's files freely: a lost write costs a longer read.
private final class TeamLedgers: @unchecked Sendable {
    static let shared = TeamLedgers()
    private static let limit = 64
    /// Raise it when what `absorb` takes from a transcript changes, or a saved ledger keeps the old reading.
    private static let version = 1
    /// How many of the bytes before `offset` a ledger keeps, to see that the file still holds what was read.
    private static let markSize = 64
    /// A saved ledger not written for this long is removed; its transcript is read whole if asked about again.
    private static let keptFor: TimeInterval = 30 * 24 * 60 * 60

    private struct Ledger: Codable {
        var version = TeamLedgers.version
        var path = ""
        var inode: UInt64 = 0
        var offset = 0
        var mark = Data()
        var team = [String: Teammate]()
        var used = Date()

        private enum CodingKeys: String, CodingKey { case version, path, inode, offset, mark, team }

        /// Whether the file now holding `data` is the one this read: the same file, no shorter, what was read last still in place.
        func fits(_ data: Data, inode: UInt64) -> Bool {
            self.inode == inode && offset >= 0 && offset <= data.count && mark == Self.mark(of: data, before: offset)
        }

        static func mark(of data: Data, before offset: Int) -> Data { Data(data.prefix(offset).suffix(TeamLedgers.markSize)) }
    }

    private let lock = NSLock()
    private var ledgers = [String: Ledger]()
    private var saves = false

    /// For a process that is gone after one ask. The app doesn't: it keeps its ledgers itself, and `teams` can be on its main thread.
    func keepSaved() {
        lock.lock()
        defer { lock.unlock() }
        saves = true
    }

    /// The teammates of the transcript at `path`, then of each of the `earlier` ones (oldest first, as given) from the
    /// newest, whichever can be read; nil if `path` can't be read.
    func teams(at path: String, earlier: [String]) -> [[String: Teammate]]? {
        lock.lock()
        defer { lock.unlock() }
        guard let current = read(path) else { return nil }
        return [current] + earlier.reversed().compactMap { read($0) }
    }

    /// The teammates up to the last complete line now in the file; nil if it can't be read. The caller holds the lock.
    private func read(_ path: String) -> [String: Teammate]? {
        // Before the read: a file replaced in between is kept under the old one's number, and read whole next time.
        var info = stat()
        guard stat(path, &info) == 0,
              let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return nil }
        let inode = UInt64(info.st_ino)
        var ledger = ledgers[path] ?? saved(path) ?? Ledger()
        // A transcript only grows; one that no longer fits is another file.
        if !ledger.fits(data, inode: inode) { ledger = Ledger() }
        let read = ledger.offset
        let added = data.dropFirst(ledger.offset)
        if let last = added.lastIndex(of: 0x0A) {
            TranscriptReader.absorb(added[added.startIndex ... last], into: &ledger.team)
            ledger.offset += added.distance(from: added.startIndex, to: last) + 1
        }
        ledger.path = path
        ledger.inode = inode
        ledger.mark = Ledger.mark(of: data, before: ledger.offset)
        ledger.used = Date()
        ledgers[path] = ledger
        if ledgers.count > Self.limit, let oldest = ledgers.min(by: { $0.value.used < $1.value.used })?.key { ledgers[oldest] = nil }
        if ledger.offset != read { save(ledger) }
        return ledger.team
    }

    private static var folder: URL { SupportFolder.url.appendingPathComponent("teams", isDirectory: true) }

    /// Named by an FNV-1a hash of the transcript's path, since Swift's own hash differs in every process.
    private static func file(for path: String) -> URL {
        let hash = path.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return folder.appendingPathComponent(String(hash, radix: 16) + ".json")
    }

    /// Nil for none, and for one that can't be read or decoded, is another version's or another transcript's.
    private func saved(_ path: String) -> Ledger? {
        guard saves, let data = try? Data(contentsOf: Self.file(for: path)),
              let ledger = try? JSONDecoder().decode(Ledger.self, from: data),
              ledger.version == Self.version, ledger.path == path, ledger.offset > 0 else { return nil }
        return ledger
    }

    private func save(_ ledger: Ledger) {
        guard saves, let data = try? JSONEncoder().encode(ledger) else { return }
        let file = Self.file(for: ledger.path)
        if !FileManager.default.fileExists(atPath: file.path) { Self.removeOld() }
        try? OwnerOnlyFile.replace(file, with: data)
    }

    /// Run when a transcript is saved for the first time: ledgers, and what an interrupted write left, older than `keptFor`.
    private static func removeOld() {
        let before = Date() - keptFor
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where PaneFolder.modificationDate(file.path).map({ $0 < before }) == true {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// Which teammates are busy. The Stop input lists a teammate as running until its team shuts down, idle or not, with a
/// task id and a description but no name; the lead's transcript has the rest (Claude Code 2.1.295).
extension TranscriptReader {
    /// A relay calls this as it starts: the teammates it reads of a transcript are saved, and the next relay reads only what was added.
    public static func keepTeamLedgers() { TeamLedgers.shared.keepSaved() }

    /// How many of the running `teammates` are busy: a teammate is matched to its name by its description, which is the
    /// `description` of the `Agent` call that spawned it. The spawn may be in a conversation the pane left, which
    /// `earlier` names (`PaneFolder.earlierTranscripts`; docs/agents/where-it-breaks.md says why). A description is
    /// matched against the newest conversation with a spawn carrying it, so an old spawn of a teammate that finished
    /// doesn't count, while a name's busy and idle times come from all of them: its idle notification may be in a later
    /// conversation than its spawn. One with no spawn in any, or whose description names more or fewer spawns than are
    /// running, counts busy.
    static func busyTeammates(path: String, earlier: [String], among teammates: [RunningTask]) -> Int {
        guard let teams = TeamLedgers.shared.teams(at: path, earlier: earlier) else { return teammates.count }
        return busyTeammates(in: teams, among: teammates)
    }

    /// The same for transcript text read whole.
    static func busyTeammates(in data: Data, among teammates: [RunningTask]) -> Int {
        var team = [String: Teammate]()
        absorb(data[...], into: &team)
        return busyTeammates(in: [team], among: teammates)
    }

    /// `teams` are the conversations' teammates, newest first.
    private static func busyTeammates(in teams: [[String: Teammate]], among teammates: [RunningTask]) -> Int {
        Dictionary(grouping: teammates, by: \.description).reduce(0) { busy, group in
            let names = teams.first { $0.values.contains { $0.description == group.key } }?
                .filter { $0.value.description == group.key }.map(\.key) ?? []
            let spawned = names.map { name in
                teams.compactMap { $0[name] }.reduce(Teammate()) {
                    Teammate(description: group.key, busyAt: max($0.busyAt, $1.busyAt), idleAt: max($0.idleAt, $1.idleAt))
                }
            }
            return busy + (spawned.count == group.value.count ? spawned.filter(\.isBusy).count : group.value.count)
        }
    }

    fileprivate static func absorb(_ data: Data.SubSequence, into team: inout [String: Teammate]) {
        let dates = dateParser()
        data.withUnsafeBytes { all in
            forEachLine(in: all) { line in
                if has(line, "\"type\":\"tool_use\""), has(line, "\"name\":\"Agent\"") || has(line, "\"name\":\"SendMessage\"") {
                    guard let entry = object(line), entry["isSidechain"] as? Bool != true,
                          let at = (entry["timestamp"] as? String).flatMap(dates.date(from:)),
                          let blocks = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return }
                    for block in blocks where block["type"] as? String == "tool_use" {
                        let input = block["input"] as? [String: Any] ?? [:]
                        switch block["name"] as? String {
                        case "Agent":
                            guard let name = input["name"] as? String, !name.isEmpty else { continue }
                            team[name, default: Teammate()].description = input["description"] as? String
                            team[name, default: Teammate()].busyAt = max(team[name, default: Teammate()].busyAt, at)
                        case "SendMessage":
                            // A name may carry the ref a listing shows: "worker [3fa9c1]".
                            guard let to = input["to"] as? String, let name = to.components(separatedBy: " [").first else { continue }
                            team[name, default: Teammate()].busyAt = max(team[name, default: Teammate()].busyAt, at)
                        default:
                            continue
                        }
                    }
                } else if has(line, "idle_notification"), has(line, "<teammate-message ") {
                    guard let entry = object(line), entry["type"] as? String == "user", entry["isSidechain"] as? Bool != true,
                          let text = (entry["message"] as? [String: Any])?["content"] as? String else { return }
                    for (name, at) in idleNotifications(in: text, dates) {
                        team[name, default: Teammate()].idleAt = max(team[name, default: Teammate()].idleAt, at)
                    }
                }
            }
        }
    }

    /// The `idle_notification` messages in a user entry's text, each `<teammate-message …>` holding one JSON object, with
    /// the name it names as `from` and the time it carries.
    private static func idleNotifications(in text: String, _ dates: ISO8601DateFormatter) -> [(name: String, at: Date)] {
        text.components(separatedBy: "<teammate-message ").dropFirst().compactMap { message in
            guard let open = message.range(of: ">\n{\"type\":\"idle_notification\""),
                  let body = message[open.upperBound...].components(separatedBy: "\n</teammate-message>").first,
                  let json = (try? JSONSerialization.jsonObject(with: Data(("{\"type\":\"idle_notification\"" + body).utf8))) as? [String: Any],
                  let name = json["from"] as? String, let at = (json["timestamp"] as? String).flatMap(dates.date(from:))
            else { return nil }
            return (name, at)
        }
    }
}

#if !canImport(Darwin)
/// Linux's Foundation has no autorelease pool, and nothing there waits for one.
private func autoreleasepool<Result>(_ body: () throws -> Result) rethrows -> Result { try body() }
#endif
