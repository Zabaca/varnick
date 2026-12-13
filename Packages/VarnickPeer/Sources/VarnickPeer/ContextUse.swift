import Foundation

/// How much context a Claude session holds after its last reply, and the model that gave it, as the transcript says
/// (`TranscriptReader.tailFacts`): the board card's one small line. Taken from the file Claude Code already writes, never by asking the session.
public struct ContextUse: Equatable, Sendable {
    /// The model id of the last assistant entry that used the context (`claude-opus-4-5-20251101`); empty when a compaction is all the search found.
    public var model: String
    /// The input, cache-creation and cache-read tokens of that entry, which is the conversation Claude was sent. Nil from a compaction until
    /// the next reply: the entry before it counts the context as it was, which is no longer true.
    public var tokens: Int?
    /// The tokens the session held when Claude last compacted it (`compactMetadata.preTokens` of the `compact_boundary` entry), when the tail
    /// holds that entry or the pane saw it earlier. Where it fires is Claude Code's own, never a threshold of ours.
    public var compactedAt: Int?

    public init(model: String, tokens: Int?, compactedAt: Int? = nil) {
        self.model = model
        self.tokens = tokens
        self.compactedAt = compactedAt
    }

    /// What a pane keeps after a new reading: a compaction's reading has no model or none of its own, and a reply's has no compaction, so each
    /// keeps what `old` had (the same conversation; a conversation change clears `old` first).
    public func after(_ old: ContextUse?) -> ContextUse {
        ContextUse(model: model.isEmpty ? old?.model ?? "" : model, tokens: tokens, compactedAt: compactedAt ?? old?.compactedAt)
    }

    /// The window the tokens are a share of, only where it is the real limit: a 200k model's (`ContextWindow.limit`). Nil for a 1M model,
    /// whose sessions were compacted at 200k to 414k here, and for a model not in the table.
    public var limit: Int? { tokens.flatMap { ContextWindow.limit(model: model, tokens: $0) } }

    /// 0 to 1; nil without a limit or without tokens.
    public var fraction: Double? {
        guard let tokens, let limit, limit > 0 else { return nil }
        return min(1, Double(tokens) / Double(limit))
    }

    /// "Opus 4.5"; empty for no model.
    public var modelName: String { ContextWindow.name(of: model) }

    /// "62%" where the window is the limit, else the tokens ("312k"), "compacted" until the first reply after a compaction.
    public var amount: String {
        guard let tokens else { return "compacted" }
        return fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? ContextWindow.tokenText(tokens)
    }

    /// The line's text: the model and the amount, "Opus 4.5 · 62%".
    public var text: String { [modelName, amount].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// The tooltip: the tokens, and where the session was last compacted.
    public var detail: String {
        let held = tokens.map { "\(ContextWindow.tokenText($0)) tokens in context" } ?? "Compacted: counted again after the next reply"
        return compactedAt.map { held + ", last compacted at " + ContextWindow.tokenText($0) } ?? held
    }

    /// Near the end of a real limit, where the board warms the bar. Never for a 1M model: nothing says where Claude Code compacts it.
    public var isNearFull: Bool { (fraction ?? 0) >= 0.8 }
}

/// The window is not in the transcript (no entry of it carries a window or a limit, checked 2026-12-13) and Varnick starts no status line to
/// ask Claude Code for it, so it comes from a table of model ids, Anthropic's model table (cached 2026-11-03). Should a transcript or the
/// session's settings ever carry the effective window, read it ahead of the table (`limit`).
///
/// What the card shows follows from what the table can say. A 200k model's window is its limit, so the card shows a percentage and warms at
/// 80%. A 1M model's is not: the last 40 auto compactions of the 5.x models here fired at 200k to 414k tokens, and Claude Code may run one at a
/// smaller effective window by account or settings, so a percentage of 1M read 20 to 41% right up to the compaction. It shows the token count only.
public enum ContextWindow {
    static let standard = 200_000
    static let long = 1_000_000
    /// Id prefixes and their windows, so a date stamp or a `[1m]` after the id still matches; the longest prefix that matches wins. A model not
    /// named here (a new family, or one a proxy renamed) has no known window: its tokens show with no percentage.
    static let known: [(prefix: String, window: Int)] = [
        ("claude-fable-5", long), ("claude-mythos-5", long),
        ("claude-opus-5", long), ("claude-opus-4-8", long), ("claude-opus-4-7", long), ("claude-opus-4-6", long),
        ("claude-sonnet-5", long), ("claude-sonnet-4-6", long),
        ("claude-haiku-5", long), ("claude-haiku-4-5", standard),
        // Older families, whose standard window is 200k: more tokens than that proves the long one.
        ("claude-opus-4", standard), ("claude-sonnet-4", standard), ("claude-haiku-4", standard), ("claude-3", standard),
    ]

    /// The id as Claude Code writes it: Bedrock's (`us.anthropic.claude-opus-4-5-20251101-v1:0`) and Vertex's (`claude-opus-4-5@20251101`)
    /// ids lose what comes before `claude-` and after the version, and a `[1m]` suffix is cut.
    static func normalized(_ model: String) -> String {
        var id = model.lowercased()
        if let start = id.range(of: "claude-") { id = String(id[start.lowerBound...]) }
        if let cut = id.firstIndex(where: { "@:[".contains($0) }) { id = String(id[..<cut]) }
        return id
    }

    /// The window the tokens are a share of, when it is the real limit; nil otherwise (see the type's comment).
    public static func limit(model: String, tokens: Int) -> Int? {
        guard !model.lowercased().contains("[1m]") else { return nil }
        let id = normalized(model)
        guard let base = known.filter({ id.hasPrefix($0.prefix) }).max(by: { $0.prefix.count < $1.prefix.count })?.window,
              base == standard, tokens <= standard else { return nil }
        return standard
    }

    /// "claude-opus-4-5-20251101" is "Opus 4.5"; "claude-3-5-sonnet-20241022" is "Sonnet 3.5". Words are capitalised, the numbers join as a
    /// version, a date stamp, a Bedrock `-v1` and a `[1m]` suffix are left out.
    public static func name(of model: String) -> String {
        var id = normalized(model)
        if id.hasPrefix("claude-") { id = String(id.dropFirst("claude-".count)) }
        var words = [String](), version = [String]()
        for part in id.split(separator: "-") {
            if part.count == 8, part.allSatisfy(\.isNumber) { continue }
            if part.count > 1, part.hasPrefix("v"), part.dropFirst().allSatisfy(\.isNumber) { continue }
            if part.allSatisfy(\.isNumber) { version.append(String(part)) } else { words.append(part.prefix(1).uppercased() + part.dropFirst()) }
        }
        return (words + (version.isEmpty ? [] : [version.joined(separator: ".")])).joined(separator: " ")
    }

    /// "850", "186k", "1.2M".
    public static func tokenText(_ tokens: Int) -> String {
        if tokens < 1000 { return "\(tokens)" }
        if tokens < 999_500 { return "\((tokens + 500) / 1000)k" }
        return String(format: "%.1fM", Double(tokens) / 1_000_000)
    }
}
