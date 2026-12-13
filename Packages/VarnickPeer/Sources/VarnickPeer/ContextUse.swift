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

/// What the transcript does not say is the window, so it is a table of the model families whose standard one is known, and a session is
/// taken to be on the longer one only when it has used more than the standard.
public enum ContextWindow {
    static let standard = 200_000
    static let long = 1_000_000
    /// Id prefixes with a standard window of `standard` tokens. A model not named here (a new family, or one a proxy renamed) has no known
    /// window: its tokens show with no percentage until a line is added.
    static let known = ["claude-opus-4", "claude-sonnet-4", "claude-haiku-4", "claude-3"]

    public static func size(model: String, tokens: Int) -> Int? {
        let id = model.lowercased()
        if id.contains("[1m]") { return long }
        guard known.contains(where: id.hasPrefix) else { return nil }
        return tokens > standard ? long : standard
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
