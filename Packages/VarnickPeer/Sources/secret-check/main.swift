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

/// A value no test line may ever show: odd characters included, since it travels as hexadecimal and on a pipe.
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
expect("no request has a field a value could be in", Set(((try? JSONSerialization.jsonObject(with: Data(PeerJSON.line(AppSecret.Request(pane: "p", step: .end, dest: "d", port: 1, address: "a", guest: true, ticket: "t", stored: true)).utf8))) as? [String: Any] ?? [:]).keys)
    == ["appSecret", "pane", "step", "dest", "port", "address", "guest", "ticket", "stored"])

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

let keychainFile = scratch.appendingPathComponent("throwaway.keychain-db").path
if security(["create-keychain", "-p", "check-secrets", keychainFile]).status != 0 {
    expect("a throwaway keychain file can be made", false)
} else {
    defer { _ = security(["delete-keychain", keychainFile]) }
    expect("the throwaway keychain is no keychain the user's searches read", !security(["list-keychains"]).output.contains(keychainFile))

    let kept = AppSecret.storeInKeychain(name: "check-item", value: value, keychain: keychainFile)
    expect("the Keychain takes a value", kept.stored && kept.line.contains("\"check-item\"") && !kept.line.contains("tok en"), "\(kept)")
    let found = security(["find-generic-password", "-s", AppSecret.keychainService, "-a", "check-item", keychainFile])
    expect("the item is under Varnick's service and the name asked for", found.status == 0 && found.output.contains("\"svce\"<blob>=\"\(AppSecret.keychainService)\""))
    expect("the item trusts no application to read it", trustedReaders(of: "check-item", in: keychainFile) == 0, "\(String(describing: trustedReaders(of: "check-item", in: keychainFile)))")

    // No question may be put on anyone's screen from here on: a read that would need one fails instead.
    SecKeychainSetUserInteractionAllowed(false)
    var opened: SecKeychain?
    if SecKeychainOpen(keychainFile, &opened) == errSecSuccess, let opened {
        let silent = readSilently(account: "check-item", in: opened)
        expect("a read with no question allowed returns nothing", silent.status != errSecSuccess && silent.data == nil, "status \(silent.status)")

        // The control: an item that trusts this very program is read with no question, and has the value whole. Without it the refusal above would prove little.
        let own = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let hex = value.utf8.map { String(format: "%02x", $0) }.joined()
        let control = security(["add-generic-password", "-s", AppSecret.keychainService, "-a", "control-item", "-T", own, "-X", hex, keychainFile])
        let read = readSilently(account: "control-item", in: opened)
        expect("the control: an item that trusts this program is read with no question", control.status == 0 && read.status == errSecSuccess && read.data == Data(value.utf8),
               "add \(control.status), read \(read.status)")
        expect("the control's item lists one reader", trustedReaders(of: "control-item", in: keychainFile) == 1)

        // What `security` makes by default, which the Keychain destination must never be: an item its maker reads with no question.
        _ = security(["add-generic-password", "-s", AppSecret.keychainService, "-a", "default-item", "-X", hex, keychainFile])
        expect("an item made the default way trusts its maker, which is why the destination does not make one so", trustedReaders(of: "default-item", in: keychainFile) == 1)

        let again = AppSecret.storeInKeychain(name: "check-item", value: "a-second-value", keychain: keychainFile)
        expect("a second store replaces the item", again.stored && security(["find-generic-password", "-s", AppSecret.keychainService, "-a", "check-item", keychainFile]).status == 0)
        expect("the replaced item still trusts no application", trustedReaders(of: "check-item", in: keychainFile) == 0)
        expect("and is still not read with no question", readSilently(account: "check-item", in: opened).data == nil)
        // The control item is replaced by the destination's own store, and with that loses its reader.
        let closed = AppSecret.storeInKeychain(name: "control-item", value: value, keychain: keychainFile)
        expect("a store over an item that trusted a program leaves one that trusts none", closed.stored && trustedReaders(of: "control-item", in: keychainFile) == 0
            && readSilently(account: "control-item", in: opened).data == nil)
    } else {
        expect("the throwaway keychain opens", false)
    }
    expect("the value is nowhere in what the keychain lists without a question", !security(["dump-keychain", "-a", keychainFile]).output.contains("tok en"))
    expect("a name that is none stores nothing", !AppSecret.storeInKeychain(name: "a b", value: value, keychain: keychainFile).stored
        && !AppSecret.storeInKeychain(name: "x\" -A \"", value: value, keychain: keychainFile).stored)
    expect("the words a session reads an item back by name the service and the item", AppSecret.readBackArguments(name: "check-item") == ["find-generic-password", "-s", "varnick-secret", "-a", "check-item", "-w"])
}
#else
expect("the Keychain is a Mac's", !AppSecret.storeInKeychain(name: "check-item", value: value).stored)
#endif

try? fm.removeItem(at: scratch)
print("check-secrets: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
