import Foundation
import VarnickPeer

// `make check-report`: what "Report a Problem…" and a crash offer open (`ProblemReport`, `CrashSummary`, Packages/VarnickPeer; vn-report) over made-up values, with no Varnick, no
// network and no browser: the address and what it carries, which crash report is offered and when, what the summary holds, and that it holds no home path, no user name and no
// project or session name, whatever the report held. Neither Varnick nor this package has a test target; this is how `check-banners` works. One `error:` line a failed case, exit 1.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-report: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

func query(_ url: URL) -> [String: String] {
    var out: [String: String] = [:]
    for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] { out[item.name] = item.value ?? "" }
    return out
}

// MARK: The menu item's page

let system = ProblemReport.System(version: "2026.12.3 (build 41)", macOS: "macOS 26.5.1", model: "Mac15,14")
let bug = ProblemReport.bug(system)
let bugURL = bug.url
expect("the page is the new-issue page of Zabaca/varnick over https", bugURL.absoluteString.hasPrefix("https://github.com/Zabaca/varnick/issues/new?"), bugURL.absoluteString)
let bugFields = query(bugURL)
expect("it names the bug template", bugFields["template"] == "bug.yml", "\(bugFields)")
expect("it carries the version, macOS and the model, and nothing else", Set(bugFields.keys) == ["template", "varnick_version", "macos_version", "mac_model"], "\(bugFields.keys.sorted())")
expect("the three values arrive as given", bugFields["varnick_version"] == system.version && bugFields["macos_version"] == system.macOS && bugFields["mac_model"] == system.model, "\(bugFields)")
expect("no title and no crash field on a plain report", bugFields["title"] == nil && bugFields["crash_summary"] == nil)

let awkward = ProblemReport.System(version: "a&b=c+d#e f\ng", macOS: "x", model: "y")
expect("a character that would end or bend the address is encoded", query(ProblemReport.bug(awkward).url)["varnick_version"] == awkward.version && !ProblemReport.bug(awkward).url.absoluteString.contains(" "))

expect("a bundle's version line has the build and commit", ProblemReport.versionLine(version: "2026.12.3", build: "41", commit: "4a61de4c0ffee", dirty: false, inBundle: true) == "2026.12.3 (build 41), commit 4a61de4")
expect("a bundle with a build equal to its version says it once", ProblemReport.versionLine(version: "2026.12.3", build: "2026.12.3", commit: nil, dirty: nil, inBundle: true) == "2026.12.3")
expect("a checkout is its commit, and says when it has changes", ProblemReport.versionLine(version: nil, build: nil, commit: "4a61de4c0ffee", dirty: true, inBundle: false) == "checkout 4a61de4, with changes")
expect("a copy with no version and no stamp is unknown", ProblemReport.versionLine(version: nil, build: nil, commit: nil, dirty: nil, inBundle: false) == "unknown")
expect("macOS is its three numbers, the patch only when there is one", ProblemReport.macOSLine(major: 26, minor: 5, patch: 1) == "macOS 26.5.1" && ProblemReport.macOSLine(major: 26, minor: 0, patch: 0) == "macOS 26.0")

// MARK: The templates the address fills

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let templates = root.appendingPathComponent(".github/ISSUE_TEMPLATE")
func template(_ name: String) -> String { (try? String(contentsOf: templates.appendingPathComponent(name), encoding: .utf8)) ?? "" }
let bugForm = template(ProblemReport.bugTemplate)
expect("the bug template exists", !bugForm.isEmpty, templates.path)
for id in [ProblemReport.Field.version, ProblemReport.Field.macOS, ProblemReport.Field.model, ProblemReport.Field.crash] {
    expect("the bug template has a field with id \(id)", bugForm.contains("id: \(id)\n"))
}
let featureForm = template(ProblemReport.featureTemplate)
expect("the feature template exists and has the version field", featureForm.contains("id: \(ProblemReport.Field.version)\n"))
let config = template("config.yml")
expect("the chooser has no blank issue and sends a vulnerability to the private report", config.contains("blank_issues_enabled: false") && config.contains("security/advisories/new"))
expect("no template says anything with an em dash", ![bugForm, featureForm, config].contains { $0.contains("\u{2014}") })

// MARK: Which crash report

let now = Date(timeIntervalSince1970: 1_800_000_000)
func found(_ name: String, daysAgo: Double) -> CrashSummary.Found { CrashSummary.Found(name: name, modified: now.addingTimeInterval(-daysAgo * 86400)) }
expect("Varnick's own reports are Varnick- and .ips", CrashSummary.isOwnReport(name: "Varnick-2026-12-13-101530.ips") && CrashSummary.isOwnReport(name: "Varnick-2026-12-13-101530.0001.ips"))
expect("another app's, the relay's and a retired copy's are not", ![ "bun-2026-12-13-000401.ips", "varnick-peer-2026-12-13.ips", "Varnick.ips", "VarnickHelper-2026.ips", "Varnick-2026-12-13.crash" ].contains { CrashSummary.isOwnReport(name: $0) })
let reports = [found("Varnick-a.ips", daysAgo: 3), found("Varnick-b.ips", daysAgo: 1), found("bun-c.ips", daysAgo: 0.1)]
let longAgo = now.addingTimeInterval(-30 * 86400)
expect("the newest of Varnick's since the last launch is the one offered", CrashSummary.unseen(in: reports, offeredThrough: nil, lastLaunch: longAgo, now: now)?.name == "Varnick-b.ips")
expect("one already offered is not offered again, nor an older one", CrashSummary.unseen(in: reports, offeredThrough: reports[1].modified, lastLaunch: longAgo, now: now) == nil)
expect("a newer one after an offer is offered", CrashSummary.unseen(in: reports, offeredThrough: reports[0].modified, lastLaunch: longAgo, now: now)?.name == "Varnick-b.ips")
expect("a report rewritten by a crash that repeats is offered again", CrashSummary.unseen(in: [CrashSummary.Found(name: "Varnick-b.ips", modified: now.addingTimeInterval(-3600))], offeredThrough: reports[1].modified, lastLaunch: longAgo, now: now)?.name == "Varnick-b.ips")
expect("a report from before the last launch is not offered", CrashSummary.unseen(in: reports, offeredThrough: nil, lastLaunch: now.addingTimeInterval(-0.5 * 86400), now: now) == nil)
expect("one written after the last launch began is", CrashSummary.unseen(in: reports, offeredThrough: nil, lastLaunch: now.addingTimeInterval(-1.5 * 86400), now: now)?.name == "Varnick-b.ips")
expect("the first launch with nothing stored looks back a day, not two weeks", CrashSummary.unseen(in: reports, offeredThrough: nil, lastLaunch: nil, now: now) == nil
       && CrashSummary.unseen(in: [found("Varnick-new.ips", daysAgo: 0.5)], offeredThrough: nil, lastLaunch: nil, now: now)?.name == "Varnick-new.ips")
expect("a report older than the window is not offered", CrashSummary.unseen(in: [found("Varnick-old.ips", daysAgo: 15)], offeredThrough: nil, lastLaunch: longAgo.addingTimeInterval(-86400 * 30), now: now) == nil)
expect("no reports offers nothing", CrashSummary.unseen(in: [], offeredThrough: nil, lastLaunch: nil, now: now) == nil)

// MARK: The summary

let home = "/Users/alexr"
let names = ["alexr", "Alex Rivers", "Alex's Mac Studio"]

/// A report as macOS writes it: a line of JSON for the header, then the report. Frames name images by index.
func report(proc: String = "Varnick", frames: [[String: Any]], images: [[String: Any]], extra: [String: Any] = [:]) -> Data {
    let header: [String: Any] = ["app_name": proc, "app_version": "2026.12.3", "build_version": "41", "os_version": "macOS 26.5.1 (25F80)", "bug_type": "309"]
    var body: [String: Any] = [
        "procName": proc,
        "procPath": "\(home)/Applications/Varnick.app/Contents/MacOS/Varnick",
        "modelCode": "Mac15,14",
        "osVersion": ["train": "macOS 26.5.1", "build": "25F80", "releaseType": "User"],
        "exception": ["type": "EXC_BREAKPOINT", "signal": "SIGTRAP", "codes": "0x1, 0x2"],
        "termination": ["indicator": "Trace/BPT trap: 5", "namespace": "SIGNAL", "byProc": "exc handler", "code": 5],
        "faultingThread": 1,
        "threads": [["id": 100, "frames": [["imageOffset": 1, "imageIndex": 0]]], ["id": 101, "triggered": true, "queue": "com.apple.main-thread", "frames": frames]],
        "usedImages": images,
        "asi": ["libsystem_c.dylib": ["Opening \(home)/Projects/secret-launch/notes.md for Alex Rivers"]],
    ]
    for (key, value) in extra { body[key] = value }
    let head = try! JSONSerialization.data(withJSONObject: header)
    let rest = try! JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted])
    return head + Data("\n".utf8) + rest
}

let images: [[String: Any]] = [
    ["name": "Varnick", "path": "\(home)/Applications/Varnick.app/Contents/MacOS/Varnick", "uuid": "1"],
    ["name": "libswiftCore.dylib", "path": "/usr/lib/swift/libswiftCore.dylib"],
    ["name": "alexr-plugin.dylib", "path": "\(home)/Projects/secret-launch/plugin.dylib"],
]
let frames: [[String: Any]] = [
    ["imageIndex": 1, "imageOffset": 10, "symbol": "_assertionFailure(_:_:file:line:flags:)", "symbolLocation": 304],
    ["imageIndex": 0, "imageOffset": 20, "symbol": "LauncherModel.openProject(_:)", "symbolLocation": 128],
    ["imageIndex": 0, "imageOffset": 4096],
    ["imageIndex": 2, "imageOffset": 8, "symbol": "open(\(home)/Projects/secret-launch/notes.md)", "symbolLocation": 4],
]
let ips = report(frames: frames, images: images)
let summary = CrashSummary.make(report: ips, userNames: names, home: home)
expect("a Varnick report has a summary", summary != nil)
if let summary {
    expect("it names the exception and its signal", summary.exception == "EXC_BREAKPOINT (SIGTRAP)" && summary.text.contains("Exception: EXC_BREAKPOINT (SIGTRAP)"), summary.text)
    expect("it carries the versions of the crashed run", summary.version == "2026.12.3 (build 41)" && summary.macOS == "macOS 26.5.1 (25F80)" && summary.model == "Mac15,14", "\(summary)")
    expect("it holds the crashed thread's frames, not another's, from Varnick's own code", summary.text.contains("Crashed thread 101, from Varnick's own code:") && !summary.text.contains("Crashed thread 100"), summary.text)
    expect("the runtime frame above Varnick's first is skipped, and the rest keep their places", !summary.text.contains("_assertionFailure") && summary.text.contains("\n1 Varnick  LauncherModel.openProject(_:) + 128\n"), summary.text)
    expect("a frame is its image, its symbol and its offset; with no symbol, the image and the offset", summary.text.contains("2 Varnick  +4096"), summary.text)
    expect("the termination line is there", summary.text.contains("Termination: Trace/BPT trap: 5"), summary.text)
    for forbidden in ["alexr", "Alex", "Rivers", "/Users", "secret-launch", "notes.md", "Mac Studio", home] {
        expect("the summary and the facts hold no \(forbidden)", ![summary.text, summary.version, summary.macOS, summary.model, summary.exception].contains { $0.localizedCaseInsensitiveContains(forbidden) }, summary.text)
    }
    expect("the application-specific information is never copied", !summary.text.contains("Opening"), summary.text)
    expect("only plain ASCII goes in", summary.text.unicodeScalars.allSatisfy { $0.isASCII })
    let draft = ProblemReport.crash(summary)
    let fields = query(draft.url)
    expect("the crash page carries the facts, the summary and a title, with the bug template", fields["template"] == "bug.yml" && fields["crash_summary"] == summary.text && fields["varnick_version"] == "2026.12.3 (build 41)" && fields["title"] == "Crash: EXC_BREAKPOINT (SIGTRAP) in Varnick 2026.12.3 (build 41)", "\(fields)")
    expect("and nothing else", Set(fields.keys) == ["template", "title", "varnick_version", "macos_version", "mac_model", "crash_summary"], "\(fields.keys.sorted())")
    expect("what the user is shown is every value the address carries", fields.filter { $0.key != "template" }.values.allSatisfy { draft.preview.contains($0) }, draft.preview)
    expect("the address stays inside the limit", draft.url.absoluteString.utf8.count <= ProblemReport.urlLimit, "\(draft.url.absoluteString.utf8.count)")
}

// The two shapes of a real crash: a Swift trap (the runtime's frames on top of Varnick's) and an uncaught exception (the handler's frames on the crashed thread, the throw in `lastExceptionBacktrace`).
let shapeImages: [[String: Any]] = [
    ["name": "Varnick"], ["name": "libswiftCore.dylib"], ["name": "libsystem_kernel.dylib"], ["name": "CoreFoundation"], ["name": "libobjc.A.dylib"], ["name": "AppKit"],
]
func frame(_ image: Int, _ symbol: String, _ at: Int = 0) -> [String: Any] { ["imageIndex": image, "imageOffset": at, "symbol": symbol, "symbolLocation": at] }
let trap: [[String: Any]] = (0..<4).map { frame(1, "swift_runtime_\($0)", $0) } + (0..<12).map { frame($0 == 11 ? 2 : 0, "Varnick.fn\($0)(_:)", $0) }
if let swiftTrap = CrashSummary.make(report: report(frames: trap, images: shapeImages), userNames: names, home: home) {
    let lines = swiftTrap.text.split(separator: "\n").map(String.init)
    let frameLines = lines.filter { $0.first?.isNumber == true }
    expect("a Swift trap's summary starts at Varnick's first frame, the runtime's four skipped", frameLines.first == "4 Varnick  Varnick.fn0(_:) + 0" && !swiftTrap.text.contains("swift_runtime"), swiftTrap.text)
    expect("and keeps eight frames, as the privacy page says", frameLines.count == 8 && frameLines.last == "11 Varnick  Varnick.fn7(_:) + 7", "\(frameLines)")
    expect("under the limit, none cut", swiftTrap.text.count <= CrashSummary.limit && !swiftTrap.text.contains("..."), "\(swiftTrap.text.count)")
} else { expect("a Swift trap has a summary", false) }

let handler: [[String: Any]] = (0..<10).map { frame(5, "NSApplicationHandler\($0)", $0) }
let thrown: [[String: Any]] = [frame(3, "__exceptionPreprocess"), frame(4, "objc_exception_throw")] + (0..<6).map { frame(0, "Varnick.throwing\($0)()", $0) } + [frame(5, "NSApplicationMain")]
if let uncaught = CrashSummary.make(report: report(frames: handler, images: shapeImages, extra: ["lastExceptionBacktrace": thrown]), userNames: names, home: home) {
    let frameLines = uncaught.text.split(separator: "\n").map(String.init).filter { $0.first?.isNumber == true }
    expect("an uncaught exception's summary is its own backtrace, from Varnick's first frame", uncaught.text.contains("Uncaught exception's backtrace, from Varnick's own code:") && frameLines.first == "2 Varnick  Varnick.throwing0() + 0", uncaught.text)
    expect("the handler's frames and the throw's are not in it", !uncaught.text.contains("NSApplicationHandler") && !uncaught.text.contains("__exceptionPreprocess"), uncaught.text)
    expect("it keeps the seven frames after Varnick's first, no more than there are", frameLines.count == 7 && frameLines.last == "8 AppKit  NSApplicationMain + 0", "\(frameLines)")
} else { expect("an uncaught exception has a summary", false) }
let none = (0..<12).map { frame(1, "swift_only_\($0)", $0) }
if let foreign = CrashSummary.make(report: report(frames: none, images: shapeImages), userNames: names, home: home) {
    expect("a crash with none of Varnick's frames gives the first eight and says so", foreign.text.contains("top frames (none in Varnick's own code):") && foreign.text.contains("0 libswiftCore.dylib  swift_only_0") && foreign.text.contains("7 libswiftCore.dylib  swift_only_7") && !foreign.text.contains("swift_only_8"), foreign.text)
} else { expect("a crash with none of Varnick's frames has a summary", false) }
// Realistic Swift symbols are long: eight of them still fit whole.
let wordy: [[String: Any]] = (0..<8).map { frame(0, "closure #1 in LauncherModel.openProjectNamed(_:inWindowShowing:thenFocusing:) specialized \($0)", $0) }
if let wide = CrashSummary.make(report: report(frames: wordy, images: shapeImages), userNames: names, home: home) {
    expect("eight long symbols all fit", wide.text.split(separator: "\n").filter { $0.first?.isNumber == true }.count == 8 && wide.text.count <= CrashSummary.limit, "\(wide.text.count)")
} else { expect("long symbols have a summary", false) }

// Names go before the reduction to ASCII.
let accented = ["José Müller", "José", "Müller", "alexr"]
let accentText = "owner Jose Muller, JOSÉ MÜLLER, Jose\u{0301} and jose, but Josephine; Müller's"
let accentOut = CrashSummary.scrub(accentText, userNames: accented, home: home)
expect("an accented name is taken out however it is written", accentOut == "owner <user>, <user>, <user> and <user>, but Josephine; <user>'s", accentOut)
expect("no fragment of an accented name is left behind", !CrashSummary.scrub("/x José", userNames: ["José"], home: home).contains("Jos") && CrashSummary.scrub("Zoë wrote", userNames: ["Zoë"], home: home) == "<user> wrote")

// The scrub on its own.
func scrub(_ text: String) -> String { CrashSummary.scrub(text, userNames: names, home: home) }
expect("a path under the home folder is gone, project and all", scrub("at /Users/alexr/Projects/secret-launch/a.swift:12") == "at <path>", scrub("at /Users/alexr/Projects/secret-launch/a.swift:12"))
expect("another user's home, and macOS's own USER, are gone as well", scrub("/Users/other/x and /Users/USER/*/bun") == "<path> and <path>")
expect("a path inside Varnick.app keeps only its own part", scrub("/Users/alexr/Applications/Varnick.app/Contents/MacOS/Varnick") == "Varnick.app/Contents/MacOS/Varnick")
expect("a home with a space in it leaves no half", !CrashSummary.scrub("/Users/Jo Rivers/Projects/x/y", userNames: ["Jo Rivers"], home: "/Users/Jo Rivers").contains("Rivers"))
expect("a temporary folder and a volume are gone", scrub("/private/var/folders/ab/cd/T/x /Volumes/Backup/Users/alexr/z") == "<path> <path>")
expect("a name is replaced as a whole word, any case", scrub("owner ALEXR and Alex Rivers's Mac") == "owner <user> and <user>'s Mac")
expect("a name inside another word is left", scrub("alexrs") == "alexrs")
expect("words with a slash that are not paths are left", scrub("Trace/BPT trap: 5, a / b") == "Trace/BPT trap: 5, a / b")
expect("non-ASCII and controls do not pass", scrub("a\u{00E9}\u{0007}b\tc") == "a? b c", scrub("a\u{00E9}\u{0007}b\tc"))
expect("a frame that is path-like is scrubbed at the frame", !scrub("0 libx  ~/Library/Application Support/Varnick/db + 4").contains("Library"))

// What a report is not.
expect("another process's report gives nothing", CrashSummary.make(report: report(proc: "bun", frames: frames, images: images), userNames: names, home: home) == nil)
expect("not JSON gives nothing", CrashSummary.make(report: Data("Process: Varnick [123]\nException Type: EXC_BAD_ACCESS".utf8), userNames: names, home: home) == nil)
expect("a report with no crashed thread gives nothing", CrashSummary.make(report: report(frames: frames, images: images, extra: ["faultingThread": 9, "threads": []]), userNames: names, home: home) == nil)
expect("a report with nothing to name still has a summary", CrashSummary.make(report: report(frames: [], images: [], extra: ["exception": [:], "termination": [:], "osVersion": [:], "modelCode": "Mac1,1"]), userNames: names, home: home)?.exception == "unknown exception")

// A long, hostile report stays inside the limits.
let many: [[String: Any]] = (0..<400).map { ["imageIndex": 0, "imageOffset": $0, "symbol": String(repeating: "\u{00E9}&+ #", count: 80), "symbolLocation": $0] }
if let long = CrashSummary.make(report: report(frames: many, images: images), userNames: names, home: home) {
    expect("a long report's summary is cut to the limit, at a line", long.text.count <= CrashSummary.limit && !long.text.hasSuffix("\n"), "\(long.text.count)")
    expect("and the address still fits", ProblemReport.crash(long).url.absoluteString.utf8.count <= ProblemReport.urlLimit, "\(ProblemReport.crash(long).url.absoluteString.utf8.count)")
} else {
    expect("a long report has a summary", false)
}

if failures > 0 {
    FileHandle.standardError.write(Data("check-report: \(failures) of \(cases) failed\n".utf8))
    exit(1)
}
print("check-report: \(cases) cases ok")
