import Foundation

/// How much of a Claude session's context window the last reply used, and the model that gave it, as the transcript says
/// (`TranscriptReader.tailContext`): the board card's one small line. Taken from the file Claude Code already writes, never by asking the session.
public struct ContextUse: Equatable, Sendable {
    /// The model id of the last assistant entry that used the context (`claude-opus-4-5-20251101`); empty when a compaction is all the tail holds.
    public var model: String
    /// The input, cache-creation and cache-read tokens of that entry, which is the conversation Claude was sent. Nil from a compaction until
    /// the next reply: the entry before it counts the context as it was, which is no longer true.
    public var tokens: Int?

    public init(model: String, tokens: Int?) {
        self.model = model
        self.tokens = tokens
    }

    /// The window the tokens are counted against; nil for a model whose window isn't known (`ContextWindow`), where only the tokens show.
    public var window: Int? { tokens.flatMap { ContextWindow.size(model: model, tokens: $0) } }

    /// 0 to 1; nil without a window or without tokens.
    public var fraction: Double? {
        guard let tokens, let window, window > 0 else { return nil }
        return min(1, Double(tokens) / Double(window))
    }

    /// "Opus 4.5"; empty for no model.
    public var modelName: String { ContextWindow.name(of: model) }

    /// "62%", "186k" when the window isn't known, "compacted" until the first reply after one.
    public var amount: String {
        guard let tokens else { return "compacted" }
        return fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? ContextWindow.tokenText(tokens)
    }

    /// The line's text: the model and the amount, "Opus 4.5 · 62%".
    public var text: String { [modelName, amount].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// Near the end of the window, where the board warms the bar: Claude Code compacts on its own around here.
    public var isNearFull: Bool { (fraction ?? 0) >= 0.8 }
}

/// The window is not in the transcript (no entry of it carries a window or a limit, checked 2026-12-13) and Varnick starts no status line to
/// ask Claude Code for it, so it comes from a table of model ids, Anthropic's model table (cached 2026-11-03). The table is the maximum: Claude
/// Code may run a 1M model at a smaller effective window when the account or its settings say so, and a percentage then reads low. Should a
/// transcript or the session's settings ever carry the effective window, read it ahead of the table (`size`).
public enum ContextWindow {
    static let standard = 200_000
    static let long = 1_000_000
    /// Id prefixes and their windows, so a date stamp or a `[1m]` after the id still matches; the longest prefix that matches wins. A model not named
    /// here (a new family, or one a proxy renamed) has no known window: its tokens show with no percentage until a line is added.
    static let known: [(prefix: String, window: Int)] = [
        ("claude-fable-5", long), ("claude-mythos-5", long),
        ("claude-opus-5", long), ("claude-opus-4-8", long), ("claude-opus-4-7", long), ("claude-opus-4-6", long),
        ("claude-sonnet-5", long), ("claude-sonnet-4-6", long),
        ("claude-haiku-5", long), ("claude-haiku-4-5", standard),
        // Older families, whose standard window is 200k: more tokens than that proves the long one.
        ("claude-opus-4", standard), ("claude-sonnet-4", standard), ("claude-haiku-4", standard), ("claude-3", standard),
    ]

    public static func size(model: String, tokens: Int) -> Int? {
        let id = model.lowercased()
        if id.contains("[1m]") { return long }
        guard let base = known.filter({ id.hasPrefix($0.prefix) }).max(by: { $0.prefix.count < $1.prefix.count })?.window else { return nil }
        return tokens > base ? long : base
    }

    /// "claude-opus-4-5-20251101" is "Opus 4.5"; "claude-3-5-sonnet-20241022" is "Sonnet 3.5". Words are capitalised, the numbers join as a
    /// version, a date stamp and a `[1m]` suffix are left out.
    public static func name(of model: String) -> String {
        var id = model
        if let bracket = id.firstIndex(of: "[") { id = String(id[..<bracket]) }
        if id.hasPrefix("claude-") { id = String(id.dropFirst("claude-".count)) }
        var words = [String](), version = [String]()
        for part in id.split(separator: "-") {
            if part.count == 8, part.allSatisfy(\.isNumber) { continue }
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
