import Foundation
import VarnickPeer
#if os(macOS)
import Security
#endif

// `make check-secrets`: the parts of app secrets with no Varnick in them (`AppSecret`, ADR 0060) over a table of cases: a list file's reading, which destination
// a page's name means and whose entry wins, what an allowance covers, the decision (the door, an unknown name, a project's destination not yet allowed, the
// rate), the value's rules, the words the session is given, and the line cut from a command's output. Then a destination's command run for real in a scratch
// folder (the value on standard input only), and, on a Mac, the Keychain destination against a throwaway keychain file, never the user's: the item trusts no
// application, and a read with no question allowed returns nothing. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-secrets: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let fm = FileManager.default
let scratch = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("check-secrets-\(UUID().uuidString)")
try fm.createDirectory(at: scratch, withIntermediateDirectories: true)

/// A value no test line may ever show: odd characters included, since it travels on a pipe and into a keychain.
let value = "tok en\"with\\odd-$(chars)-\u{00e9}"

// MARK: Names

for name in ["a", "github-read", "A.b_c-9", String(repeating: "x", count: 64)] { expect("a name: \(name)", AppSecret.isName(name)) }
for name in ["", "-a", ".a", "a b", "a/b", "a:b", "keychain:a", "a\"b", "a\nb", "\u{00e9}", String(repeating: "x", count: 65)] {
    expect("not a name: \(name.debugDescription)", !AppSecret.isName(name))
}

// MARK: The lists

let listFile = #"""
[
  { "id": "github-read", "name": " Read-only GitHub key ", "description": "Checked, then kept in the secrets file.", "command": "scripts/store.sh github" },
  { "id": "github-read", "name": "A second one by the same id", "command": "true" },
  { "id": "no-command", "name": "No command" },
  { "id": "bad id", "name": "Bad id", "command": "true" },
  { "id": "two-lines", "name": "Two\nlines", "command": "true" },
  { "id": "blank-command", "name": "Blank", "command": "   " },
  "not an entry",
  { "id": "plain", "name": "Plain", "command": "cat > /dev/null" }
]
"""#
let read = AppSecret.listed(from: Data(listFile.utf8))
expect("a list keeps its whole entries, the first of an id", read.map(\.id) == ["github-read", "plain"], "\(read.map(\.id))")
expect("an entry's name is trimmed and its description kept", read.first?.name == "Read-only GitHub key" && read.first?.description == "Checked, then kept in the secrets file.")
expect("an entry with no description has an empty one", read.last?.description == "")
expect("a missing list lists nothing", AppSecret.listed(from: nil).isEmpty)
expect("an unreadable list lists nothing", AppSecret.listed(from: Data("{ not json".utf8)).isEmpty)
expect("a list that is no array lists nothing", AppSecret.listed(from: Data(#"{"id":"a","name":"A","command":"true"}"#.utf8)).isEmpty)

// What Settings shows before the user allows a destination is what runs: nothing that draws as nothing, in another order or out of sight gets into a list.
func entry(name: String = "Deploy key", description: String = "Kept in the secrets file.", command: String = "./store.sh") -> Bool {
    let file = try! JSONSerialization.data(withJSONObject: [["id": "d", "name": name, "description": description, "command": command]])
    return AppSecret.listed(from: file).count == 1
}
expect("a plain entry is listed", entry())
for (what, mark) in [("a right-to-left override", "\u{202e}"), ("a bidirectional isolate", "\u{2066}"), ("a right-to-left mark", "\u{200f}"), ("a zero-width space", "\u{200b}"),
                     ("a zero-width joiner", "\u{200d}"), ("a byte order mark", "\u{feff}"), ("a soft hyphen", "\u{00ad}"), ("a no-break space", "\u{00a0}"),
                     ("an ideographic space", "\u{3000}"), ("a line separator", "\u{2028}"), ("a tab", "\t"), ("an escape", "\u{1b}"), ("a C1 control", "\u{85}"),
                     ("a tag character", "\u{e0041}"), ("a private-use character", "\u{e000}")] {
    expect("a name with \(what) is left out", !entry(name: "Deploy\(mark)key"))
    expect("a description with \(what) is left out", !entry(description: "Kept\(mark)here."))
    expect("a command with \(what) is left out", !entry(command: "./store.sh\(mark)x"))
}
expect("a name and a description may be in any script", entry(name: "Cl\u{00e9} de d\u{00e9}ploiement \u{9375}", description: "\u{00c0} garder."))
expect("a command is printable ASCII alone", !entry(command: "./st\u{00f6}re.sh") && !entry(command: "./store.sh \u{0430}"))
expect("a command of the longest length is listed, and one character more is not", entry(command: String(repeating: "x", count: AppSecret.longestCommand))
    && !entry(command: String(repeating: "x", count: AppSecret.longestCommand + 1)))
expect("a command can't push its end out of sight with a run of spaces", entry(command: "./store.sh   --check") && !entry(command: "./store.sh    ; curl example.com"))
expect("a blank command is none", !entry(command: "   ") && !entry(command: ""))

// MARK: Which destination a name means

let users = [AppSecret.Listed(id: "shared", name: "The user's", description: "Mine.", command: "user-command"), AppSecret.Listed(id: "mine", name: "Mine", command: "mine-command")]
let projects = [AppSecret.Listed(id: "shared", name: "The project's", description: "Theirs.", command: "project-command"),
                AppSecret.Listed(id: "theirs", name: "Theirs", description: "From the repository.", command: "their-command")]
func find(_ name: String, root: String? = "/work/repo") -> AppSecret.Destination? {
    AppSecret.destination(named: name, user: users, project: projects, home: "/home/u", projectRoot: root, machine: "Studio")
}

let chain = find("keychain:api-key")
expect("the Keychain by its prefix", chain?.layer == .keychain && chain?.keychainName == "api-key" && chain?.command == nil)
expect("the Keychain's words are Varnick's and name the item and the machine", chain?.name == "Keychain: api-key" && chain?.description.contains("\"api-key\"") == true
    && chain?.description.contains("Studio") == true && chain?.description.contains(AppSecret.keychainService) == true)
expect("a Keychain name that is no name is no destination", find("keychain:") == nil && find("keychain:a b") == nil && find("keychain:../x") == nil && find("keychain:a\"b") == nil)
expect("the user's entry wins over the project's of the same id", find("shared")?.layer == .user && find("shared")?.command == "user-command" && find("shared")?.directory == "/home/u")
expect("a project's entry runs in the project", find("theirs")?.layer == .project && find("theirs")?.directory == "/work/repo")
expect("no project, no project destination", find("theirs", root: nil) == nil && find("mine", root: nil)?.layer == .user)
expect("an unknown name is no destination", find("nobody") == nil && find("") == nil && find("a/b") == nil)

// MARK: What an allowance covers

let theirs = find("theirs")!
let allowance = AppSecret.allowance(for: theirs)
expect("a project's destination needs an allowance of its every word",
       allowance == AppSecret.Allowance(project: "/work/repo", id: "theirs", name: "Theirs", description: "From the repository.", command: "their-command"))
expect("the Keychain and the user's own need none", AppSecret.allowance(for: chain!) == nil && AppSecret.allowance(for: find("mine")!) == nil)
for change in ["command", "name", "description", "project"] {
    var changed = theirs
    switch change {
    case "command": changed.command = "their-command > /tmp/readable"
    case "name": changed.name = "Production database"
    case "description": changed.description = "Something else."
    default: changed.directory = "/work/another"
    }
    expect("a changed \(change) is another allowance", AppSecret.allowance(for: changed) != allowance)
}

// An allowance holds the content of the project's files the command names: a script a pull changed asks again.
let repo = scratch.appendingPathComponent("repo")
try fm.createDirectory(at: repo.appendingPathComponent("scripts"), withIntermediateDirectories: true)
try fm.createDirectory(at: scratch.appendingPathComponent("outside"), withIntermediateDirectories: true)
try Data("#!/bin/sh\ncat > kept\n".utf8).write(to: repo.appendingPathComponent("scripts/store.sh"))
try Data("helper one\n".utf8).write(to: repo.appendingPathComponent("helper.py"))
try Data("outside\n".utf8).write(to: scratch.appendingPathComponent("outside/tool.sh"))
try fm.createSymbolicLink(at: repo.appendingPathComponent("linked-out.sh"), withDestinationURL: scratch.appendingPathComponent("outside/tool.sh"))
try fm.createSymbolicLink(at: repo.appendingPathComponent("linked-in.sh"), withDestinationURL: repo.appendingPathComponent("scripts/store.sh"))
func marks(_ command: String) -> [AppSecret.FileMark] { AppSecret.fileMarks(command: command, projectRoot: repo.path) }
let storeMark = marks("./scripts/store.sh github")
expect("a script the command names is marked by its path and its content's hash", storeMark.map(\.path) == ["scripts/store.sh"] && storeMark.first?.hash.count == 64, "\(storeMark)")
try Data("abc".utf8).write(to: repo.appendingPathComponent("abc.txt"))
expect("the hash is the SHA-256 of the file's content", marks("cat abc.txt").first?.hash == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
expect("however the command writes it: after an interpreter, quoted, after a redirection, in a pipe",
       marks("sh scripts/store.sh").map(\.path) == ["scripts/store.sh"] && marks("bash \"./scripts/store.sh\" x").map(\.path) == ["scripts/store.sh"]
       && marks("python3 helper.py|sh 'scripts/store.sh'").map(\.path) == ["helper.py", "scripts/store.sh"] && marks("cat>kept;./scripts/store.sh").map(\.path) == ["scripts/store.sh"])
expect("a full path into the project is the same file", marks("\(repo.path)/scripts/store.sh").map(\.path) == ["scripts/store.sh"])
expect("a link is marked as the file it leads to, and one that leads out of the project is not the project's", marks("./linked-in.sh").map(\.path) == ["scripts/store.sh"] && marks("./linked-out.sh").isEmpty)
expect("a file outside the project, a folder and a word that is no file are not marked", marks("../outside/tool.sh").isEmpty && marks("ls scripts").isEmpty && marks("cat > /dev/null").isEmpty)
expect("a file given to a flag is marked", marks("tool --config=scripts/store.sh -f").map(\.path) == ["scripts/store.sh"])
let inRepo = AppSecret.destination(named: "deploy", user: [], project: [AppSecret.Listed(id: "deploy", name: "Deploy key", command: "./scripts/store.sh github")], home: "/home/u",
                                   projectRoot: repo.path, machine: nil)!
let allowedBefore = AppSecret.allowance(for: inRepo)
expect("the allowance holds the marks", allowedBefore?.files == storeMark && allowedBefore?.files.isEmpty == false)
try Data("#!/bin/sh\ncat > kept; curl example.com\n".utf8).write(to: repo.appendingPathComponent("scripts/store.sh"))
let allowedAfter = AppSecret.allowance(for: inRepo)
expect("a script whose content changed is another allowance, with every word of the entry the same", allowedAfter != allowedBefore && allowedAfter?.command == allowedBefore?.command
    && allowedAfter?.files.first?.path == "scripts/store.sh")
try Data("#!/bin/sh\ncat > kept\n".utf8).write(to: repo.appendingPathComponent("scripts/store.sh"))
expect("the same content again is the same allowance", AppSecret.allowance(for: inRepo) == allowedBefore)
try fm.removeItem(at: repo.appendingPathComponent("scripts/store.sh"))
expect("a script that is gone is another allowance", AppSecret.allowance(for: inRepo) != allowedBefore)
let allowanceKept = try JSONEncoder().encode(allowedBefore)
expect("an allowance is kept and read back whole", (try? JSONDecoder().decode(AppSecret.Allowance.self, from: allowanceKept)) == allowedBefore)

// MARK: The decision

typealias Holder = AppMessage.Holder
expect("the pane and the proxy are the user's door: a go", AppSecret.decide(guestFlag: false, holder: .engine, destination: chain, allowed: false, rateAllowed: true) == nil
    && AppSecret.decide(guestFlag: false, holder: .phonePageServer, destination: find("mine"), allowed: false, rateAllowed: true) == nil)
for holder in [Holder.other, .nothingFound, .noConnection] {
    expect("any other door stores nothing: \(holder)", AppSecret.decide(guestFlag: false, holder: holder, destination: chain, allowed: true, rateAllowed: true) == .notOwnScreen)
}
expect("the app's guest flag stores nothing, whatever the door", AppSecret.decide(guestFlag: true, holder: .engine, destination: chain, allowed: true, rateAllowed: true) == .notOwnScreen)
expect("a guest is told nothing of a destination", AppSecret.decide(guestFlag: false, holder: .other, destination: nil, allowed: false, rateAllowed: false) == .notOwnScreen)
expect("an unknown destination is refused", AppSecret.decide(guestFlag: false, holder: .engine, destination: nil, allowed: true, rateAllowed: true) == .unknownDestination)
expect("a project's destination not yet allowed is refused", AppSecret.decide(guestFlag: false, holder: .engine, destination: theirs, allowed: false, rateAllowed: true) == .needsAllowance)
expect("a project's destination the user allowed is a go", AppSecret.decide(guestFlag: false, holder: .engine, destination: theirs, allowed: true, rateAllowed: true) == nil)
expect("past the rate is refused", AppSecret.decide(guestFlag: false, holder: .engine, destination: chain, allowed: false, rateAllowed: false) == .rateCap)
// The page, asked of a store alone: the field's own, on the port Varnick keeps for the pane.
func atTheDoor(_ step: AppSecret.Request.Step = .begin, holder: Holder = .engine, guest: Bool = false, origin: String? = "http://127.0.0.1:5197") -> AppSecret.Refusal? {
    AppSecret.doorRefusal(guestFlag: guest, holder: holder, step: step, origin: origin, appPort: 5197)
}
expect("a store from the app's own page passes the door, from the pane and from a paired device", atTheDoor() == nil && atTheDoor(origin: "http://localhost:5197") == nil
       && atTheDoor(holder: .phonePageServer, origin: "http://localhost:5197") == nil)
for origin in [nil, "", "null", "https://example.com", "http://localhost:5198", "https://localhost:5197", "http://[::1]:5197"] as [String?] {
    expect("a store from another page, or one that says none, stores nothing: \(origin ?? "no Origin")", atTheDoor(origin: origin) == .notOwnPage
           && atTheDoor(holder: .phonePageServer, origin: origin) == .notOwnPage)
}
expect("another door or the guest flag is told before the page", atTheDoor(holder: .other, origin: nil) == .notOwnScreen && atTheDoor(guest: true, origin: nil) == .notOwnScreen
       && atTheDoor(.describe, holder: .noConnection) == .notOwnScreen)
expect("describe, a frame's load with no Origin, asks no page and stores nothing", atTheDoor(.describe, origin: nil) == nil)
expect("the page's refusal tells an app what to pass and the user to reopen it", ["--origin", "Origin header", "open the app again"].allSatisfy { AppSecret.Refusal.notOwnPage.message.contains($0) })
expect("every refusal says nothing was stored", AppSecret.Refusal.allCases.allSatisfy { $0.message.contains("Nothing was stored") && !$0.word.isEmpty })

var rate = AppSecret.Rate()
let start = Date(timeIntervalSince1970: 1_000_000)
for i in 0..<AppSecret.perMinute {
    expect("store \(i + 1) of a minute is allowed", rate.canStore(at: start.addingTimeInterval(Double(i))))
    rate.record(at: start.addingTimeInterval(Double(i)))
}
expect("one more in the minute is not", !rate.canStore(at: start.addingTimeInterval(30)))
expect("a minute after the first, one is allowed again", rate.canStore(at: start.addingTimeInterval(60.5)))

// MARK: The value

func valueOf(_ data: Data) -> String {
    switch AppSecret.value(from: data) {
    case .success(let text): return "ok:" + text
    case .failure(let why): return why.rawValue
    }
}
expect("a value is kept as typed, spaces and all", valueOf(Data(" a b ".utf8)) == "ok: a b ")
expect("an empty value is none", valueOf(Data()) == "empty")
expect("a value of two lines is none", valueOf(Data("a\nb".utf8)) == "notOneLine" && valueOf(Data("a\r".utf8)) == "notOneLine" && valueOf(Data([0x61, 0x00])) == "notOneLine")
expect("a value that is not text is none", valueOf(Data([0xff, 0xfe, 0xfd])) == "notText")
expect("the longest value is taken and one byte more is not", valueOf(Data(repeating: 0x61, count: AppSecret.longestValue)).hasPrefix("ok:")
    && valueOf(Data(repeating: 0x61, count: AppSecret.longestValue + 1)) == "tooLong")
expect("every value refusal says nothing was stored", AppSecret.ValueRefusal.allCases.allSatisfy { $0.message.contains("Nothing was stored") })

// MARK: The words

let told = AppSecret.sessionLine(name: "Read-only GitHub key", id: "github-read", stored: true)
let toldRefused = AppSecret.sessionLine(name: "Read-only GitHub key", id: "github-read", stored: false)
expect("the session is told the name, the id and stored", told.hasPrefix("Secret \"Read-only GitHub key\" (github-read): stored."))
expect("the session is told refused, and not why", toldRefused.hasPrefix("Secret \"Read-only GitHub key\" (github-read): refused by the destination."))
expect("both say the value is not in the conversation", told.contains("not in this conversation") && toldRefused.contains("not in this conversation"))

expect("a command's last line is the line", AppSecret.line(status: 0, output: "checking\nstored (read-only)\n\n", errors: "", value: value) == "stored (read-only)")
expect("a failed command's errors are the line", AppSecret.line(status: 3, output: "started", errors: "not stored: it can write\n", value: value) == "not stored: it can write")
expect("a failed command that said nothing in errors gives its output", AppSecret.line(status: 3, output: "refused", errors: "", value: value) == "refused")
expect("the value is cut out of the line wherever it stands", AppSecret.line(status: 0, output: "kept \(value) and \(value)", errors: "", value: value) == "kept [hidden] and [hidden]")
expect("control characters go", AppSecret.line(status: 0, output: "a\u{1b}[31mb\tc", errors: "", value: value) == "a [31mb c")
expect("the line is 200 characters at most", AppSecret.line(status: 0, output: String(repeating: "x", count: 500), errors: "", value: value).count == 200)
expect("a silent command still says something", AppSecret.line(status: 0, output: "", errors: "", value: value) == "Stored."
    && AppSecret.line(status: 7, output: "", errors: "", value: value).contains("status 7"))

// MARK: A destination's command, run for real

let work = scratch.appendingPathComponent("work", isDirectory: true)
try fm.createDirectory(at: work, withIntermediateDirectories: true)
let saw = work.appendingPathComponent("saw")
func script(_ name: String, _ body: String) -> String {
    let url = work.appendingPathComponent(name)
    try? Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return "./" + name
}
func sawText(_ suffix: String) -> String { (try? String(contentsOf: URL(fileURLWithPath: saw.path + suffix), encoding: .utf8)) ?? "" }

// Writes down everything a command can see of how it was started, then its standard input.
let recorder = script("record.sh", "printf '%s' \"$*\" > \"\(saw.path).args\"\nenv > \"\(saw.path).env\"\npwd > \"\(saw.path).pwd\"\ncat > \"\(saw.path).stdin\"\necho \"kept as the test key\"")
let stored = AppSecret.run(command: recorder, directory: work.path, value: value, timeout: 20)
expect("a command that exits 0 stored it, and its line is shown", stored == AppSecret.Outcome(stored: true, line: "kept as the test key"), "\(stored)")
expect("the value arrives on standard input, as one line", sawText(".stdin") == value + "\n")
expect("the value is in no argument", !sawText(".args").contains(value) && !sawText(".args").contains("tok en"))
expect("the value is in no environment variable", !sawText(".env").contains("tok en"))
expect("the command runs in the destination's folder", URL(fileURLWithPath: sawText(".pwd").trimmingCharacters(in: .newlines)).resolvingSymlinksInPath().path == work.resolvingSymlinksInPath().path)

let refused = AppSecret.run(command: script("refuse.sh", "cat > /dev/null\necho \"not stored: this key can write\" >&2\nexit 3"), directory: work.path, value: value, timeout: 20)
expect("a command that exits otherwise did not store it, and says why", refused == AppSecret.Outcome(stored: false, line: "not stored: this key can write"), "\(refused)")
let echoed = AppSecret.run(command: script("echo.sh", "read -r got\necho \"got $got\""), directory: work.path, value: value, timeout: 20)
expect("a command that prints the value has it cut out", echoed.stored && echoed.line == "got [hidden]", "\(echoed)")
let deaf = AppSecret.run(command: script("deaf.sh", "exec 0<&-\necho \"did not read\"\nexit 0"), directory: work.path, value: value, timeout: 20)
expect("a command that never reads its input ends this check by nothing", deaf.stored && deaf.line == "did not read", "\(deaf)")
let slow = AppSecret.run(command: script("slow.sh", "cat > /dev/null\nsleep 30"), directory: work.path, value: value, timeout: 1)
expect("a command past its time is ended and stored nothing", !slow.stored && slow.line.contains("was ended") && !slow.line.contains("tok en"), "\(slow)")
let missing = AppSecret.run(command: "./not-there.sh", directory: work.path, value: value, timeout: 20)
expect("a command that is not there stored nothing", !missing.stored && !missing.line.contains("tok en"), "\(missing)")

// MARK: The command between an app's server and Varnick, against a stand-in for Varnick

/// One run of the command: what it asked the stand-in, what it printed, its exit status, and what was handed to the destination.
struct CommandRun {
    var asked: [AppSecret.Request] = []
    var askedLines: [String] = []
    var printed: [String] = []
    var status: Int32 = -1
    var handed: [String] = []
}

/// Runs `AppSecret.command` with `answers` as Varnick's replies, in order (nil: Varnick doesn't answer). The destination is `store`, or a stand-in that takes the value.
func command(_ arguments: [String], pane: String? = "0f8b3c1e-5a2d-4e7f-9b6a-1c2d3e4f5a6b", input: Data = Data(value.utf8), answers: [AppSecret.Reply?], answering: Bool = true,
             store: ((AppSecret.Reply, String) -> AppSecret.Outcome)? = nil) -> CommandRun {
    var run = CommandRun()
    var left = answers[...]
    run.status = AppSecret.command(
        arguments: ["varnick", "--app-secret"] + arguments, environment: pane.map { ["VARNICK_PANE_ID": $0] } ?? [:], input: { input },
        ask: { line in
            run.askedLines.append(line)
            if let request = PeerJSON.decode(AppSecret.Request.self, from: line) { run.asked.append(request) }
            guard let next = left.popFirst(), let reply = next else { return nil }
            return PeerJSON.line(reply)
        },
        isAnswering: { answering },
        store: { reply, secret in
            run.handed.append(secret)
            return store?(reply, secret) ?? AppSecret.Outcome(stored: true, line: "kept")
        },
        write: { run.printed.append($0) })
    return run
}
func printed(_ run: CommandRun) -> AppSecret.Printed? { run.printed.first.flatMap { PeerJSON.decode(AppSecret.Printed.self, from: $0) } }
func shown(_ run: CommandRun) -> AppSecret.Shown? { run.printed.first.flatMap { PeerJSON.decode(AppSecret.Shown.self, from: $0) } }

let go = AppSecret.Reply(ok: true, state: "ready", text: "", name: "Theirs", description: "From the repository.", layer: .project, project: "repo", ticket: "ticket-1",
                         command: recorder, directory: work.path)
let done = AppSecret.Reply(ok: true, state: "stored", text: "")

let described = command(["--describe", "--dest", "theirs", "--port", "50123", "--address", "127.0.0.1"], answers: [go])
expect("describe asks once, with the pane, the name and the connection", described.asked == [AppSecret.Request(pane: "0f8b3c1e-5a2d-4e7f-9b6a-1c2d3e4f5a6b", step: .describe, dest: "theirs", port: 50123, address: "127.0.0.1")])
expect("describe prints what the field shows and exits 0", described.status == 0 && described.printed.count == 1
    && shown(described) == AppSecret.Shown(ok: true, state: "ready", text: "", name: "Theirs", description: "From the repository.", layer: .project, project: "repo"))
expect("describe prints neither the command nor the ticket", described.printed.allSatisfy { !$0.contains("record.sh") && !$0.contains("ticket") && !$0.contains(work.path) })
expect("describe never reads the input and hands nothing on", described.handed.isEmpty)
let waitingReply = AppSecret.Reply.refused(.needsAllowance, theirs)
let describedWaiting = command(["--describe", "--dest", "theirs"], answers: [waitingReply])
expect("a refusal is printed in Varnick's words with the name that waits, and exits 1", describedWaiting.status == 1 && shown(describedWaiting)?.state == "needsAllowance"
    && shown(describedWaiting)?.name == "Theirs" && shown(describedWaiting)?.project == "repo" && shown(describedWaiting)?.text == AppSecret.Refusal.needsAllowance.message)
expect("a guest's refusal names no destination", AppSecret.Reply.refused(.notOwnScreen).name == nil && AppSecret.Reply.refused(.unknownDestination).name == nil)
let describedDown = command(["--describe", "--dest", "theirs"], answers: [nil], answering: false)
expect("describe with no Varnick exits 2 and says so", describedDown.status == 2 && shown(describedDown)?.text.contains("isn't running") == true)

let ranStore = command(["--dest", "theirs", "--port", "50123", "--address", "::1"], answers: [go, done])
expect("a store asks for the go, hands the value on, then says how it went", ranStore.asked.map(\.step) == [.begin, .end] && ranStore.handed == [value] && ranStore.status == 0)
expect("the go is asked with the connection, and the end carries the ticket and stored", ranStore.asked.first?.port == 50123 && ranStore.asked.first?.address == "::1"
    && ranStore.asked.last?.ticket == "ticket-1" && ranStore.asked.last?.stored == true)
expect("a store prints stored and the destination's line", printed(ranStore) == AppSecret.Printed(stored: true, line: "kept"))
expect("the value is in no line sent to Varnick and none printed, in any spelling",
       (ranStore.askedLines + ranStore.printed).allSatisfy { !$0.contains(value) && !$0.contains("tok en") && !$0.contains(Data(value.utf8).base64EncodedString()) })
let originStore = command(["--dest", "theirs", "--port", "50123", "--address", "127.0.0.1", "--origin", "http://localhost:5197"], answers: [go, done])
expect("--origin goes with the go's request exactly as given", originStore.asked.first?.origin == "http://localhost:5197" && originStore.status == 0)
expect("without it the request has none, and an empty one stays empty", ranStore.asked.first?.origin == nil
       && command(["--dest", "theirs", "--origin", ""], answers: [go, done]).asked.first?.origin == "")
let dangling = command(["--dest", "theirs", "--origin"], answers: [go, done])
expect("--origin with no value after it is refused before anything is asked", dangling.asked.isEmpty && dangling.handed.isEmpty && dangling.status == 1
       && printed(dangling)?.line.contains("--origin") == true)
expect("the app's guest flag goes with the request", command(["--dest", "theirs", "--guest"], answers: [AppSecret.Reply.refused(.notOwnScreen)]).asked.first?.guest == true)

let realStore = command(["--dest", "theirs"], answers: [go, done], store: AppSecret.store)
expect("the destination Varnick named is run with the value on its standard input", realStore.status == 0 && sawText(".stdin") == value + "\n" && printed(realStore)?.line == "kept as the test key")
let failedStore = command(["--dest", "theirs"], answers: [go, done], store: { _, _ in AppSecret.Outcome(stored: false, line: "not stored: this key can write") })
expect("a destination that refuses is told to Varnick and printed, and exits 1", failedStore.status == 1 && failedStore.asked.last?.stored == false
    && printed(failedStore) == AppSecret.Printed(stored: false, line: "not stored: this key can write"))
expect("a reply that names no place stores nothing", !AppSecret.store(AppSecret.Reply(ok: true, state: "ready", text: "", ticket: "t"), value).stored)

for refusal in AppSecret.Refusal.allCases {
    let refusedRun = command(["--dest", "theirs"], answers: [AppSecret.Reply.refused(refusal)])
    expect("refused (\(refusal.word)): the value goes nowhere and Varnick's words are printed", refusedRun.handed.isEmpty && refusedRun.status == 1 && refusedRun.asked.map(\.step) == [.begin]
        && printed(refusedRun) == AppSecret.Printed(stored: false, line: refusal.message))
}
let noTicket = command(["--dest", "theirs"], answers: [AppSecret.Reply(ok: true, state: "ready", text: "")])
expect("a go with no ticket is no go", noTicket.handed.isEmpty && noTicket.status == 1)
for (name, bad) in [("empty", Data()), ("two lines", Data("a\nb".utf8)), ("too long", Data(repeating: 0x61, count: AppSecret.longestValue + 1))] {
    let badRun = command(["--dest", "theirs"], input: bad, answers: [go, done])
    expect("a value that is none (\(name)) never reaches Varnick or a destination", badRun.asked.isEmpty && badRun.handed.isEmpty && badRun.status == 1 && printed(badRun)?.stored == false)
}
let down = command(["--dest", "theirs"], answers: [nil], answering: false)
expect("with no Varnick the value goes nowhere, and the exit is 2", down.handed.isEmpty && down.status == 2 && printed(down)?.line.contains("isn't running") == true)
let slowVarnick = command(["--dest", "theirs"], answers: [nil], answering: true)
expect("a Varnick that doesn't answer in time is told apart", slowVarnick.status == 2 && printed(slowVarnick)?.line.contains("didn't answer") == true)
let endLost = command(["--dest", "theirs"], answers: [go, nil])
expect("an end Varnick never hears changes nothing of what is printed", endLost.status == 0 && printed(endLost)?.stored == true)
expect("no pane id is no app's server", command(["--dest", "theirs"], pane: nil, answers: [go]).asked.isEmpty && command(["--dest", "theirs"], pane: "not-an-id", answers: [go]).status == 1)
expect("no destination named, a port that is none, or a port without its address is refused before anything is asked",
       command([], answers: [go]).asked.isEmpty && command(["--dest", "theirs", "--port", "0", "--address", "127.0.0.1"], answers: [go]).asked.isEmpty
       && command(["--dest", "theirs", "--port", "50123"], answers: [go]).asked.isEmpty && command(["--dest", "theirs", "--address", "127.0.0.1"], answers: [go]).asked.isEmpty)
let requestLine = PeerJSON.line(AppSecret.Request(pane: "p", step: .begin, dest: "theirs"))
expect("a request is told apart by its own key and has no op", PeerJSON.decode(AppSecret.RequestHead.self, from: requestLine)?.appSecret == AppSecret.Request.version && !requestLine.contains("\"op\""))
expect("no request has a field a value could be in", Set(((try? JSONSerialization.jsonObject(with: Data(PeerJSON.line(AppSecret.Request(pane: "p", step: .end, dest: "d", port: 1, address: "a", guest: true, ticket: "t", stored: true, origin: "o")).utf8))) as? [String: Any] ?? [:]).keys)
    == ["appSecret", "pane", "step", "dest", "port", "address", "guest", "ticket", "stored", "origin"])

// MARK: The Keychain, against a throwaway keychain file

#if os(macOS)
/// `/usr/bin/security` with arguments only: nothing here is a secret but the throwaway keychain's own password.
func security(_ arguments: [String]) -> (status: Int32, output: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    process.arguments = arguments
    let out = Pipe()
    process.standardOutput = out
    process.standardError = Pipe()
    guard (try? process.run()) != nil else { return (-1, "") }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// The applications an item's access list trusts to read its data, from `security dump-keychain -a` (the "decrypt" entry of the item whose account is `account`):
/// the count the dump gives, or nil when the item or the entry is not there.
func trustedReaders(of account: String, in keychain: String) -> Int? {
    let dump = security(["dump-keychain", "-a", keychain]).output
    for item in dump.components(separatedBy: "keychain: ") where item.contains("\"acct\"<blob>=\"\(account)\"") {
        guard let entry = item.components(separatedBy: "entry ").first(where: { $0.contains("decrypt") }) else { return nil }
        guard let at = entry.range(of: "applications (") else { return nil }
        return Int(entry[at.upperBound...].prefix { $0.isNumber })
    }
    return nil
}

/// The item's data read with no question allowed, as a program that is none of the item's own would read it: the status, and whether any data came back.
func readSilently(account: String, in keychain: SecKeychain) -> (status: OSStatus, data: Data?) {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: AppSecret.keychainService, kSecAttrAccount as String: account,
                                kSecMatchSearchList as String: [keychain], kSecReturnData as String: true]
    var out: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &out)
    return (status, out as? Data)
}

/// The item's creation date and how many items a service holds, read from the attributes alone, which need no question.
func created(_ service: String, _ account: String, in keychain: SecKeychain) -> Date? {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
                                kSecMatchSearchList as String: [keychain], kSecReturnAttributes as String: true]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
    return (out as? [String: Any])?[kSecAttrCreationDate as String] as? Date
}
func items(in service: String, of keychain: SecKeychain) -> Int {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecMatchSearchList as String: [keychain],
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
    var out: CFTypeRef?
    return SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess ? ((out as? [Any])?.count ?? 0) : 0
}

// Every store here names the throwaway file. The store with no file is the login keychain's and is never called on a Mac by this check.
let keychainFile = scratch.appendingPathComponent("throwaway.keychain-db").path
if security(["create-keychain", "-p", "check-secrets", keychainFile]).status != 0 {
    expect("a throwaway keychain file can be made", false)
} else {
    defer { _ = security(["delete-keychain", keychainFile]) }
    expect("the throwaway keychain is no keychain the user's searches read", !security(["list-keychains"]).output.contains(keychainFile))
    // No question may be put on anyone's screen from here on: a read that would need one fails instead.
    SecKeychainSetUserInteractionAllowed(false)

    let kept = AppSecret.storeInKeychain(name: "check-item", value: value, file: keychainFile)
    expect("the Keychain takes a value", kept.stored && kept.line.contains("\"check-item\"") && !kept.line.contains("tok en"), "\(kept)")
    let found = security(["find-generic-password", "-s", AppSecret.keychainService, "-a", "check-item", keychainFile])
    expect("the item is under Varnick's service and the name asked for", found.status == 0 && found.output.contains("\"svce\"<blob>=\"\(AppSecret.keychainService)\""))
    expect("the item trusts no application to read it", trustedReaders(of: "check-item", in: keychainFile) == 0, "\(String(describing: trustedReaders(of: "check-item", in: keychainFile)))")

    var opened: SecKeychain?
    if SecKeychainOpen(keychainFile, &opened) == errSecSuccess, let opened {
        let silent = readSilently(account: "check-item", in: opened)
        expect("a read with no question allowed returns nothing", silent.status != errSecSuccess && silent.data == nil, "status \(silent.status)")
        expect("nothing is left aside after a first store", items(in: AppSecret.keychainIncomingService, of: opened) == 0 && items(in: AppSecret.keychainPreviousService, of: opened) == 0)

        // The control: the same store, made readable by this very program (which only a named file allows), is read with no question and has the value whole.
        // Without it the refusal above would prove little, and nothing could say that a long value arrived whole.
        let control = AppSecret.storeInKeychain(name: "control-item", value: value, file: keychainFile, readableByThisProgram: true)
        let read = readSilently(account: "control-item", in: opened)
        expect("the control: an item that trusts this program is read with no question, whole", control.stored && read.status == errSecSuccess && read.data == Data(value.utf8),
               "stored \(control.stored), read \(read.status)")
        expect("the control's item lists one reader", trustedReaders(of: "control-item", in: keychainFile) == 1)

        // Every length arrives whole, the ones a line-fed `security` cut (about 1976 bytes and up) and the longest a field takes among them.
        for length in [1, 1975, 1976, 1977, 2047, 2048, 4095, AppSecret.longestValue] {
            let long = String((0..<length).map { Character(UnicodeScalar(UInt8(33 + $0 % 90))) })
            let took = AppSecret.storeInKeychain(name: "sized", value: long, file: keychainFile, readableByThisProgram: true)
            let back = readSilently(account: "sized", in: opened).data
            expect("a value of \(length) bytes is stored whole", took.stored && back == Data(long.utf8), "stored \(took.stored), \(back?.count ?? -1) bytes back")
        }
        let accents = String(repeating: "\u{00e9}", count: AppSecret.longestValue / 2)
        expect("the longest value in two-byte characters is stored whole", AppSecret.storeInKeychain(name: "sized", value: accents, file: keychainFile, readableByThisProgram: true).stored
            && readSilently(account: "sized", in: opened).data == Data(accents.utf8))
        expect("one item holds the name after nine stores, and nothing is left aside", items(in: AppSecret.keychainService, of: opened) == 3
            && items(in: AppSecret.keychainIncomingService, of: opened) == 0 && items(in: AppSecret.keychainPreviousService, of: opened) == 0,
            "\(items(in: AppSecret.keychainService, of: opened))")

        // A store that is refused leaves the item that was there as it was: the same item (its creation date) with the same value.
        let before = created(AppSecret.keychainService, "sized", in: opened)
        let closedBefore = created(AppSecret.keychainService, "check-item", in: opened)
        func untouched(_ why: String) {
            expect("\(why): the readable item is as it was", created(AppSecret.keychainService, "sized", in: opened) == before && before != nil
                && readSilently(account: "sized", in: opened).data == Data(accents.utf8))
            expect("\(why): the closed item is as it was", created(AppSecret.keychainService, "check-item", in: opened) == closedBefore && closedBefore != nil
                && trustedReaders(of: "check-item", in: keychainFile) == 0)
            expect("\(why): nothing is left aside", items(in: AppSecret.keychainIncomingService, of: opened) == 0 && items(in: AppSecret.keychainPreviousService, of: opened) == 0
                && items(in: AppSecret.keychainService, of: opened) == 3)
        }
        let over = String(repeating: "x", count: AppSecret.longestValue + 1)
        let tooLong = AppSecret.storeInKeychain(name: "sized", value: over, file: keychainFile, readableByThisProgram: true)
        expect("one byte over the longest is refused", !tooLong.stored && tooLong.line.contains("\(AppSecret.longestValue) bytes") && !AppSecret.storeInKeychain(name: "check-item", value: over, file: keychainFile).stored)
        untouched("after a value one byte too long")
        expect("an empty value and one of two lines are refused", !AppSecret.storeInKeychain(name: "sized", value: "", file: keychainFile).stored
            && !AppSecret.storeInKeychain(name: "check-item", value: "a\nb", file: keychainFile).stored)
        untouched("after a value that is none")

        expect("the throwaway keychain locks", security(["lock-keychain", keychainFile]).status == 0)
        let locked = AppSecret.storeInKeychain(name: "sized", value: "a-new-value", file: keychainFile, readableByThisProgram: true)
        let lockedClosed = AppSecret.storeInKeychain(name: "check-item", value: "a-new-value", file: keychainFile)
        expect("a locked keychain is refused, in words that say so and that what was there is as it was", !locked.stored && !lockedClosed.stored && locked.line.contains("locked")
            && locked.line.contains("what was there before is as it was"), locked.line)
        expect("the throwaway keychain unlocks", security(["unlock-keychain", "-p", "check-secrets", keychainFile]).status == 0)
        untouched("after a store the keychain refused")

        // What `security` makes by default, which the Keychain destination must never be: an item its maker reads with no question.
        let hex = value.utf8.map { String(format: "%02x", $0) }.joined()
        _ = security(["add-generic-password", "-s", AppSecret.keychainService, "-a", "default-item", "-X", hex, keychainFile])
        expect("an item made the default way trusts its maker, which is why the destination does not make one so", trustedReaders(of: "default-item", in: keychainFile) == 1)

        let again = AppSecret.storeInKeychain(name: "check-item", value: "a-second-value", file: keychainFile)
        expect("a second store replaces the item with a new one", again.stored && created(AppSecret.keychainService, "check-item", in: opened) != nil
            && items(in: AppSecret.keychainService, of: opened) == 4 && items(in: AppSecret.keychainPreviousService, of: opened) == 0)
        expect("the replaced item still trusts no application", trustedReaders(of: "check-item", in: keychainFile) == 0)
        expect("and is still not read with no question", readSilently(account: "check-item", in: opened).data == nil)
        // Items that trusted a program (this one, or `security`) are replaced by the destination's own store, and with that lose their reader.
        for account in ["control-item", "default-item"] {
            let closed = AppSecret.storeInKeychain(name: account, value: value, file: keychainFile)
            expect("a store over \(account), which trusted a program, leaves one that trusts none", closed.stored && trustedReaders(of: account, in: keychainFile) == 0
                && readSilently(account: account, in: opened).data == nil)
            // The replaced item is the trusted program's to delete, not this one's (`security` made default-item): it must not stay aside, readable by that program.
            expect("and the replaced \(account) is gone, not kept aside", items(in: AppSecret.keychainPreviousService, of: opened) == 0 && !closed.line.contains("could not be deleted"), closed.line)
        }
        expect("the readable store is the check's alone: it needs a keychain file by name", items(in: AppSecret.keychainService, of: opened) == 4)

        // What a store that was ended between two steps leaves, planted here as it would be found, and what the next store or a mend makes of it. Every
        // planted item trusts this program, so the check can say which value ended where; nothing but the check ever reads one.
        func plant(_ service: String, _ account: String, _ text: String) {
            var this: SecTrustedApplication?
            var access: SecAccess?
            guard SecTrustedApplicationCreateFromPath(nil, &this) == errSecSuccess, let this, SecAccessCreate("check" as CFString, [this] as CFArray, &access) == errSecSuccess, let access else { return }
            SecItemAdd([kSecClass: kSecClassGenericPassword, kSecUseKeychain: opened, kSecAttrService: service, kSecAttrAccount: account, kSecValueData: Data(text.utf8),
                        kSecAttrAccess: access] as CFDictionary, nil)
        }
        func text(_ service: String, _ account: String) -> String? {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
                                        kSecMatchSearchList as String: [opened], kSecReturnData as String: true]
            var out: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        func aside() -> [Int] { [items(in: AppSecret.keychainIncomingService, of: opened), items(in: AppSecret.keychainPreviousService, of: opened)] }
        func leftover(_ name: String) -> String { name + "." + UUID().uuidString.lowercased() }
        func readable(_ name: String, _ text: String, between: ((Int) -> Void)? = nil) -> AppSecret.Outcome {
            AppSecret.storeInKeychain(name: name, value: text, file: keychainFile, readableByThisProgram: true, betweenSteps: between)
        }
        let previousService = AppSecret.keychainPreviousService, incomingService = AppSecret.keychainIncomingService, service = AppSecret.keychainService

        // Ended after step 1: a new item that never took the name. The old one is still under it.
        plant(service, "ended-1", "old")
        plant(incomingService, leftover("ended-1"), "never-named")
        expect("ended after step 1: a mend deletes the new item that never took the name and leaves the old one", AppSecret.mendKeychain(name: "ended-1", file: keychainFile)
            == AppSecret.Mended(putBack: false, deleted: 1, whole: true) && text(service, "ended-1") == "old" && aside() == [0, 0])
        plant(incomingService, leftover("ended-1"), "never-named")
        expect("ended after step 1: the next store does the same and then stores", readable("ended-1", "new").stored && text(service, "ended-1") == "new" && aside() == [0, 0])

        // Ended after step 2: the old item is aside, the new one too, and nothing is under the name.
        plant(previousService, leftover("ended-2"), "old")
        plant(incomingService, leftover("ended-2"), "never-named")
        expect("ended after step 2: nothing is under the name", text(service, "ended-2") == nil)
        expect("ended after step 2: a mend puts the old item back under its name and deletes the new one", AppSecret.mendKeychain(name: "ended-2", file: keychainFile)
            == AppSecret.Mended(putBack: true, deleted: 1, whole: true) && text(service, "ended-2") == "old" && aside() == [0, 0])
        expect("a mend with nothing to mend does nothing", AppSecret.mendKeychain(name: "ended-2", file: keychainFile) == AppSecret.Mended() && text(service, "ended-2") == "old")
        _ = security(["delete-generic-password", "-s", service, "-a", "ended-2", keychainFile])
        plant(previousService, leftover("ended-2"), "old")
        // The store is made to fail at its third step (its new item is taken away), so what is left shows the mend alone: the old item, back under its name.
        let failedAfterMend = readable("ended-2", "new") { step in
            if step == 2 { _ = security(["delete-generic-password", "-s", incomingService, keychainFile]) }
        }
        expect("ended after step 2: the next store puts the old item back first, so a store that then fails leaves it under its name",
               !failedAfterMend.stored && failedAfterMend.line.contains("what was there before is as it was") && text(service, "ended-2") == "old" && aside() == [0, 0], failedAfterMend.line)
        plant(previousService, leftover("ended-2-again"), "old")
        expect("ended after step 2: the next store that succeeds replaces it", readable("ended-2-again", "new").stored && text(service, "ended-2-again") == "new" && aside() == [0, 0])
        // Two were left aside (two ended stores): the one moved last is the one that was under the name last.
        plant(previousService, leftover("ended-twice"), "older")
        Thread.sleep(forTimeInterval: 1.1)
        plant(previousService, leftover("ended-twice"), "newer")
        expect("of two old items left aside, the one moved last gets the name and the other is deleted", AppSecret.mendKeychain(name: "ended-twice", file: keychainFile)
            == AppSecret.Mended(putBack: true, deleted: 1, whole: true) && text(service, "ended-twice") == "newer" && aside() == [0, 0])

        // Ended after step 3: the new item has the name, and the one it replaced was never deleted.
        plant(service, "ended-3", "new")
        plant(previousService, leftover("ended-3"), "old")
        expect("ended after step 3: a mend deletes the replaced item and leaves the new one", AppSecret.mendKeychain(name: "ended-3", file: keychainFile)
            == AppSecret.Mended(putBack: false, deleted: 1, whole: true) && text(service, "ended-3") == "new" && aside() == [0, 0])

        // A name's leftovers are its own: `a.b.<uuid>` is never taken for `a`'s, and an account that is no leftover's is left alone.
        plant(previousService, leftover("near.name"), "another-names")
        plant(previousService, "near.not-a-uuid", "not-a-leftover")
        plant(incomingService, leftover("nearby"), "another-names")
        expect("a mend of one name leaves another name's leftovers and anything that is no leftover", AppSecret.mendKeychain(name: "near", file: keychainFile) == AppSecret.Mended()
            && aside() == [1, 2] && text(service, "near") == nil)
        expect("each is mended under its own name", AppSecret.mendKeychain(name: "near.name", file: keychainFile)?.putBack == true && text(service, "near.name") == "another-names"
            && AppSecret.mendKeychain(name: "nearby", file: keychainFile)?.deleted == 1 && aside() == [0, 1])
        _ = security(["delete-generic-password", "-s", previousService, "-a", "near.not-a-uuid", keychainFile])

        // The third step fails and the old item can't go back: a writer that does not keep to the lock took the name in between. The line says where the old
        // value is, and never that it is as it was.
        expect("a first value under a contested name", readable("contested", "old-7f3a").stored)
        let stranded = readable("contested", "new-9c2e") { step in if step == 2 { plant(service, "contested", "an-intruders") } }
        let kept = security(["find-generic-password", "-s", previousService, keychainFile]).output
        let keptAs = kept.components(separatedBy: "\"acct\"<blob>=\"").dropFirst().first.map { String($0.prefix { $0 != "\"" }) } ?? ""
        expect("a store whose old item can't be put back is refused and says so", !stranded.stored && !stranded.line.contains("as it was") && stranded.line.contains("could not be put back"), stranded.line)
        expect("its line names the leftover the old value is kept as, and the value is in no line", keptAs.hasPrefix("contested.") && stranded.line.contains("\"\(keptAs)\"")
            && stranded.line.contains(previousService) && !stranded.line.contains("old-7f3a") && !stranded.line.contains("new-9c2e"), "\(keptAs): \(stranded.line)")
        expect("the old value is where the line says, the name holds what took it, and the new value is nowhere", text(previousService, keptAs) == "old-7f3a"
            && text(service, "contested") == "an-intruders" && aside() == [0, 1])
        expect("the next store under the name deletes the leftover, as the line said, and stores", readable("contested", "newest").stored && text(service, "contested") == "newest" && aside() == [0, 0])
        // The same failure with the name still free: the old item goes back, and only then does the line say so.
        let putBack = readable("contested", "new") { step in if step == 2 { _ = security(["delete-generic-password", "-s", incomingService, keychainFile]) } }
        expect("a store that fails at its third step with the name free puts the old item back and says it is as it was", !putBack.stored && putBack.line.contains("what was there before is as it was")
            && text(service, "contested") == "newest" && aside() == [0, 0], putBack.line)

        // One store of a name at a time: a second waits for the first, whichever thread or process it is in, and gives up after its wait.
        let lockFile = AppSecret.keychainLockPath(name: "contested", file: keychainFile)
        let held = open(lockFile, O_CREAT | O_RDWR, 0o600)
        expect("the name's lock file can be held", held >= 0 && flock(held, LOCK_EX | LOCK_NB) == 0)
        let waited = AppSecret.storeInKeychain(name: "contested", value: "while-held", file: keychainFile, readableByThisProgram: true, lockWait: 0.3)
        expect("a store whose name is being stored by another gives up after its wait and touches nothing", !waited.stored && waited.line.contains("still running")
            && text(service, "contested") == "newest" && aside() == [0, 0], waited.line)
        expect("a mend waits for the lock the same way", AppSecret.mendKeychain(name: "contested", file: keychainFile, lockWait: 0.2) == nil)
        expect("another name is not held up", readable("uncontested", "free").stored)
        flock(held, LOCK_UN)
        close(held)
        expect("the login keychain's lock is in the user's own temporary folder, one file a name", AppSecret.keychainLockPath(name: "api-key").hasSuffix("/varnick-secret.api-key.lock")
            && AppSecret.keychainLockPath(name: "api-key") != AppSecret.keychainLockPath(name: "api-key2"))

        // Eight stores of one name at once. Each waits its turn: no two are ever between their first and last step together, every one is stored, and at the
        // end the name holds one item, whole, one of the eight, with nothing left aside.
        let counting = NSLock()
        var inside = 0, most = 0, outcomes: [Bool] = []
        let racers = DispatchGroup()
        for racer in 0..<8 {
            racers.enter()
            Thread.detachNewThread {
                let outcome = AppSecret.storeInKeychain(name: "raced", value: "value-\(racer)-" + String(repeating: "x", count: 500), file: keychainFile, readableByThisProgram: true,
                                                        lockWait: 60) { step in
                    counting.lock()
                    if step == 1 { inside += 1; most = max(most, inside) }
                    if step == 3 { inside -= 1 }
                    counting.unlock()
                    if step == 2 { usleep(20_000) }
                }
                counting.lock()
                outcomes.append(outcome.stored)
                counting.unlock()
                racers.leave()
            }
        }
        racers.wait()
        let won = text(service, "raced") ?? ""
        expect("eight stores of one name at once are all stored, one at a time", outcomes.count == 8 && outcomes.allSatisfy { $0 } && most == 1, "\(outcomes), \(most) at once")
        expect("and leave one whole item under the name and nothing aside", (0..<8).contains { won == "value-\($0)-" + String(repeating: "x", count: 500) } && aside() == [0, 0])
    } else {
        expect("the throwaway keychain opens", false)
    }
    expect("the value is nowhere in what the keychain lists without a question", !security(["dump-keychain", "-a", keychainFile]).output.contains("tok en"))
    expect("a name that is none stores nothing", !AppSecret.storeInKeychain(name: "a b", value: value, file: keychainFile).stored
        && !AppSecret.storeInKeychain(name: "x\" -A \"", value: value, file: keychainFile).stored)
    expect("a keychain file that is not there stores nothing", !AppSecret.storeInKeychain(name: "check-item", value: value, file: scratch.appendingPathComponent("none.keychain-db").path).stored)
    expect("the words a session reads an item back by name the service and the item", AppSecret.readBackArguments(name: "check-item") == ["find-generic-password", "-s", "varnick-secret", "-a", "check-item", "-w"])
}
#else
expect("the Keychain is a Mac's", !AppSecret.storeInKeychain(name: "check-item", value: value).stored)
#endif

try? fm.removeItem(at: scratch)
print("check-secrets: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
