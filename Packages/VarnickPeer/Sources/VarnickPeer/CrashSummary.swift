import Foundation

/// The crash report Varnick may offer to open as an issue (vn-report): macOS writes `~/Library/Logs/DiagnosticReports/Varnick-<date>.ips` when Varnick crashes, and at the next
/// launch Varnick may read the newest unseen one and offer a summary of it. Foundation only, so `make check-report` runs it over made-up reports. The summary holds the
/// exception, the crashed thread's top frames and the versions, and is scrubbed of home paths, the user's names and every path that is not inside Varnick.app, whatever the report
/// held (macOS already writes `/Users/USER` for the user's folder in many of them; this does not rely on it).
public enum CrashSummary {
    public struct Summary: Equatable, Sendable {
        /// "EXC_BREAKPOINT (SIGTRAP)".
        public var exception: String
        public var version: String
        public var macOS: String
        public var model: String
        /// The text that goes in the issue's crash field.
        public var text: String
    }

    /// The most the crash field holds. Everything in a summary is plain ASCII (`scrub`), so a character is at most three bytes in the address and the whole stays inside `ProblemReport.urlLimit`.
    public static let limit = 700
    static let factLimit = 60
    static let frameCount = 8
    static let frameLimit = 120

    /// Reports older than this are not offered: a crash from long ago is not "the last run".
    public static let window: TimeInterval = 14 * 24 * 3600

    // MARK: Which report

    public struct Found: Equatable, Sendable {
        public var name: String
        public var modified: Date
        public init(name: String, modified: Date) {
            self.name = name
            self.modified = modified
        }
    }

    /// Varnick's own reports by name: `Varnick-2026-12-13-101530.ips` and its numbered kin. `varnick-peer`, helpers and every other app's are not.
    public static func isOwnReport(name: String) -> Bool {
        name.hasPrefix("Varnick-") && name.hasSuffix(".ips")
    }

    /// The newest of `files` that is Varnick's, not older than the window and newer than `offeredThrough` (the newest one already offered, by its date); nil when none is.
    public static func unseen(in files: [Found], offeredThrough: Date?, now: Date) -> Found? {
        files.filter { isOwnReport(name: $0.name) && now.timeIntervalSince($0.modified) <= window && ($0.modified > (offeredThrough ?? .distantPast)) }
            .max { $0.modified < $1.modified }
    }

    // MARK: The summary

    /// A crash report's summary, or nil when `report` is not a Varnick crash report macOS wrote (not JSON, another process, no crashed thread). `userNames` are the account's
    /// short and full names, the Mac's name and what else names the user; `home` is the home folder's path.
    public static func make(report: Data, userNames: [String], home: String) -> Summary? {
        guard let (header, body) = parse(report), (body["procName"] as? String) == "Varnick" else { return nil }
        let scrub = { (text: String) in Self.scrub(text, userNames: userNames, home: home) }

        var exception = "unknown exception"
        if let e = body["exception"] as? [String: Any], let type = e["type"] as? String {
            exception = type + ((e["signal"] as? String).map { " (\($0))" } ?? "")
        }
        let version = (header["app_version"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? ((body["bundleInfo"] as? [String: Any])?["CFBundleShortVersionString"] as? String) ?? "unknown"
        let build = (header["build_version"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let versionLine = build.map { $0 == version ? version : "\(version) (build \($0))" } ?? version
        let os = osLine(body, header: header)
        let model = (body["modelCode"] as? String) ?? "unknown"

        let thread = crashedThread(body)
        var lines = ["Exception: " + exception]
        if let t = body["termination"] as? [String: Any], let indicator = t["indicator"] as? String { lines.append("Termination: " + indicator) }
        if let thread {
            let images = body["usedImages"] as? [[String: Any]] ?? []
            let frames = (thread["frames"] as? [[String: Any]] ?? []).prefix(frameCount)
            lines.append("Crashed thread \(thread["id"].map { "\($0)" } ?? "?"), top frames:")
            for (index, frame) in frames.enumerated() { lines.append("\(index) " + frameText(frame, images: images)) }
        } else {
            return nil
        }
        let text = fit(lines.map(scrub), to: limit)
        let fact = { (value: String) in cut(scrub(value), to: factLimit) }
        return Summary(exception: fact(exception), version: fact(versionLine), macOS: fact(os), model: fact(model), text: text)
    }

    /// The `.ips` format: one line of JSON describing the report, then the report as JSON. A plain single JSON document is read as the body with an empty header.
    static func parse(_ data: Data) -> ([String: Any], [String: Any])? {
        let object = { (slice: Data) in (try? JSONSerialization.jsonObject(with: slice)) as? [String: Any] }
        if let newline = data.firstIndex(of: 0x0A), let header = object(data[data.startIndex..<newline]), let body = object(data[data.index(after: newline)...]) {
            return (header, body)
        }
        return object(data).map { ([:], $0) }
    }

    static func osLine(_ body: [String: Any], header: [String: Any]) -> String {
        if let os = body["osVersion"] as? [String: Any], let train = os["train"] as? String {
            return train + ((os["build"] as? String).map { " (\($0))" } ?? "")
        }
        return (header["os_version"] as? String) ?? "unknown"
    }

    static func crashedThread(_ body: [String: Any]) -> [String: Any]? {
        let threads = body["threads"] as? [[String: Any]] ?? []
        if let index = body["faultingThread"] as? Int, threads.indices.contains(index) { return threads[index] }
        return threads.first { ($0["triggered"] as? Bool) == true }
    }

    /// "Varnick  LauncherModel.show() + 128", or "libfoo.dylib  +4096" for a frame with no symbol. The image's name, never its path.
    static func frameText(_ frame: [String: Any], images: [[String: Any]]) -> String {
        let image = (frame["imageIndex"] as? Int).flatMap { images.indices.contains($0) ? images[$0]["name"] as? String : nil } ?? "?"
        var text: String
        if let symbol = frame["symbol"] as? String {
            text = "\(image)  \(symbol)" + ((frame["symbolLocation"] as? Int).map { " + \($0)" } ?? "")
        } else {
            text = "\(image)  +\((frame["imageOffset"] as? Int) ?? 0)"
        }
        return cut(text, to: frameLimit)
    }

    // MARK: Scrubbing

    /// `text` with every file path replaced and the user's names taken out: a path inside Varnick.app keeps its part from `Varnick.app` on, any other (the home folder, a
    /// project, a temporary folder, a volume) becomes `<path>`; each of `userNames` becomes `<user>`. A name is replaced as a whole word, case
    /// ignored, and a name under two characters is left, since it would hit other words.
    public static func scrub(_ text: String, userNames: [String], home: String) -> String {
        // Plain ASCII only, one line each: a name or path in another script, or a control character, can't carry anything past the rules below.
        var out = text.unicodeScalars.map { scalar -> String in
            if scalar == "\n" || (scalar.isASCII && scalar.value >= 0x20 && scalar.value < 0x7F) { return String(scalar) }
            return scalar.isASCII ? " " : "?"
        }.joined()
        // The home folder first, as one word, so a folder name with a space in it is not left half behind.
        if home.count > 1 { out = out.replacingOccurrences(of: home, with: "/home") }
        out = replace(#"(?<![A-Za-z0-9_.)\]])(?:~)?/[^\s"'<>(),;\[\]]+"#, in: out) { match in
            if let app = match.range(of: "Varnick.app/") { return String(match[app.lowerBound...]) }
            return "<path>"
        }
        for name in userNames.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where name.count >= 2 {
            out = replace("(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z0-9])", in: out, options: .caseInsensitive) { _ in "<user>" }
        }
        return out
    }

    private static func replace(_ pattern: String, in text: String, options: NSRegularExpression.Options = [], _ with: (String) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        var out = ""
        var last = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            out += text[last..<range.lowerBound] + with(String(text[range]))
            last = range.upperBound
        }
        return out + text[last...]
    }

    static func cut(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 3)) + "..."
    }

    /// The lines that fit `limit` characters together, whole lines from the top (the exception first, then the frames nearest the crash), the last one cut if even the first is too long.
    static func fit(_ lines: [String], to limit: Int) -> String {
        var kept: [String] = []
        var size = 0
        for line in lines {
            let cost = line.count + (kept.isEmpty ? 0 : 1)
            guard size + cost <= limit else { break }
            kept.append(line)
            size += cost
        }
        return kept.isEmpty ? cut(lines.first ?? "", to: limit) : kept.joined(separator: "\n")
    }
}
