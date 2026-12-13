import Foundation

/// A GitHub new-issue page for Zabaca/varnick, prefilled (vn-report), kept Foundation only so `make check-report` runs it over made-up values. Varnick sends nothing itself:
/// it opens this address in the user's browser, and the user writes the rest and submits on GitHub. The field ids are those of `.github/ISSUE_TEMPLATE/bug.yml` and
/// `feature.yml`, which GitHub fills from the address; `check-report` reads the templates to keep the two in step.
public enum ProblemReport {
    public static let repository = "Zabaca/varnick"
    public static let bugTemplate = "bug.yml"
    public static let featureTemplate = "feature.yml"

    /// The ids of the template fields Varnick fills. Anything else the template asks is left for the user.
    public enum Field {
        public static let version = "varnick_version"
        public static let macOS = "macos_version"
        public static let model = "mac_model"
        public static let crash = "crash_summary"
    }

    /// What the report says of this Mac: the three facts and nothing else (no user, host, project or session name).
    public struct System: Equatable, Sendable {
        public var version: String
        public var macOS: String
        public var model: String
        public init(version: String, macOS: String, model: String) {
            self.version = version
            self.macOS = macOS
            self.model = model
        }
    }

    /// One filled field, as the user is shown it before a crash report opens.
    public struct Filled: Equatable, Sendable {
        public var id: String
        public var label: String
        public var value: String
    }

    /// A page to open: its title, its fields and the address that carries them. `preview` is built from the same fields, so what is shown is what opens.
    public struct Draft: Equatable, Sendable {
        public var title: String?
        public var fields: [Filled]
        public var template: String

        public var url: URL { ProblemReport.url(template: template, title: title, fields: fields) }

        public var preview: String {
            var lines: [String] = []
            if let title { lines.append("Title: " + title) }
            for field in fields { lines.append(field.label + ":\n" + field.value) }
            return lines.joined(separator: "\n\n")
        }
    }

    // MARK: The facts

    /// "2026.12.3 (build 41)", or for a copy with no version "checkout 4a61de4" ("checkout 4a61de4, with changes" when it was built with uncommitted ones), "unknown" for neither.
    public static func versionLine(version: String?, build: String?, commit: String?, dirty: Bool?, inBundle: Bool) -> String {
        let commitText = commit.flatMap { $0.isEmpty ? nil : String($0.prefix(7)) }
        if inBundle, let version, !version.isEmpty {
            var line = version
            if let build, !build.isEmpty, build != version { line += " (build \(build))" }
            if let commitText { line += ", commit \(commitText)" }
            return line
        }
        guard let commitText else { return "unknown" }
        return "checkout " + commitText + (dirty == true ? ", with changes" : "")
    }

    /// "macOS 26.5.1" from the system's own three numbers.
    public static func macOSLine(major: Int, minor: Int, patch: Int) -> String {
        "macOS \(major).\(minor)" + (patch > 0 ? ".\(patch)" : "")
    }

    // MARK: The pages

    /// "Report a problem…": the bug form with the three facts filled and the rest the user's.
    public static func bug(_ system: System) -> Draft {
        Draft(title: nil, fields: facts(system), template: bugTemplate)
    }

    /// The offer after a crash: the three facts as the crashed run had them, and the summary (`CrashSummary`), under a title naming the exception. Nothing but these.
    public static func crash(_ summary: CrashSummary.Summary) -> Draft {
        let system = System(version: summary.version, macOS: summary.macOS, model: summary.model)
        var fields = facts(system)
        fields.append(Filled(id: Field.crash, label: "Crash summary", value: summary.text))
        return Draft(title: "Crash: \(summary.exception) in Varnick \(summary.version)", fields: fields, template: bugTemplate)
    }

    private static func facts(_ system: System) -> [Filled] {
        [Filled(id: Field.version, label: "Varnick version", value: system.version),
         Filled(id: Field.macOS, label: "macOS version", value: system.macOS),
         Filled(id: Field.model, label: "Mac model", value: system.model)]
    }

    // MARK: The address

    /// Longest the whole address may be: GitHub refuses a longer one with an error page, so the crash summary is cut to fit (`CrashSummary.limit`) well inside it.
    public static let urlLimit = 7000

    static func url(template: String, title: String?, fields: [Filled]) -> URL {
        var pairs = [("template", template)]
        if let title { pairs.append(("title", title)) }
        pairs += fields.map { ($0.id, $0.value) }
        let query = pairs.map { "\($0.0)=\(encode($0.1))" }.joined(separator: "&")
        return URL(string: "https://github.com/\(repository)/issues/new?\(query)")!
    }

    /// Everything but letters, digits and `-._~` is percent-encoded, so a `&`, `+`, `#` or line break in a value can't end or bend it.
    static func encode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
                out.unicodeScalars.append(Unicode.Scalar(byte))
            default:
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }
}
