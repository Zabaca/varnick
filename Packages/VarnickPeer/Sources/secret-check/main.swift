import Foundation
import VarnickPeer
#if os(macOS)
import Security
#endif

// `make check-secrets`: that a secret typed into an app's field (`AppSecret`, ADR 0060) reaches only the place the user allowed and is seen nowhere else, that a
// login cookie copied into Chromium keeps the site and the flags it had (ADR 0048), and that a pane's environment and a crash summary carry nothing private. A destination's command runs for real in a scratch folder. On a Mac the
// Keychain destination runs against a throwaway keychain file, never the user's. One `error:` line a failed case, exit 1 if there was any.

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

/// A value no line may ever show: odd characters included, since it travels on a pipe and into a keychain.
let value = "tok en\"with\\odd-$(chars)-\u{00e9}"

// MARK: What the user is shown before allowing a destination is what runs

func entry(name: String = "Deploy key", description: String = "Kept in the secrets file.", command: String = "./store.sh") -> Bool {
    let file = try! JSONSerialization.data(withJSONObject: [["id": "d", "name": name, "description": description, "command": command]])
    return AppSecret.listed(from: file).count == 1
}
expect("a plain entry is listed", entry())
for (what, mark) in [("a right-to-left override", "\u{202e}"), ("a zero-width space", "\u{200b}"), ("a line separator", "\u{2028}"), ("an escape", "\u{1b}")] {
    expect("an entry with \(what) anywhere is left out", !entry(name: "Deploy\(mark)key") && !entry(description: "Kept\(mark)here.") && !entry(command: "./store.sh\(mark)x"))
}
expect("a command that looks like another in other letters is left out", !entry(command: "./store.sh \u{0430}"))
expect("a command can't push its end out of sight", !entry(command: "./store.sh    ; curl example.com") && !entry(command: String(repeating: "x", count: AppSecret.longestCommand + 1)))

// MARK: Which place a name means, and what an allowance covers

let repo = scratch.appendingPathComponent("repo"), storeScript = repo.appendingPathComponent("store.sh")
try fm.createDirectory(at: repo, withIntermediateDirectories: true)
try Data("#!/bin/sh\ncat > kept\n".utf8).write(to: storeScript)
let users = [AppSecret.Listed(id: "shared", name: "The user's", command: "user-command")]
let projects = [AppSecret.Listed(id: "shared", name: "The project's", command: "project-command"),
                AppSecret.Listed(id: "theirs", name: "Theirs", description: "From the repository.", command: "./store.sh github")]
func find(_ name: String) -> AppSecret.Destination? { AppSecret.destination(named: name, user: users, project: projects, home: "/home/u", projectRoot: repo.path, machine: "Studio") }
expect("a project can't take the place of the user's own destination", find("shared")?.layer == .user && find("shared")?.command == "user-command")
expect("an unknown name, and a Keychain name that is no plain name, is no destination", find("nobody") == nil && find("a/b") == nil && find("keychain:../x") == nil && find("keychain:a\"b") == nil)

let chain = find("keychain:api-key"), theirs = find("theirs")!
let allowance = AppSecret.allowance(for: theirs)
expect("a project's destination needs the user's allowance", allowance != nil)
var changed: [(String, AppSecret.Destination)] = ["command", "name", "description", "project"].map { ($0, theirs) }
changed[0].1.command = "./store.sh github > /tmp/readable"
changed[1].1.name = "Production database"
changed[2].1.description = "Something else."
changed[3].1.directory = "/work/another"
for (what, destination) in changed { expect("a changed \(what) must be allowed again", AppSecret.allowance(for: destination) != allowance) }
try Data("#!/bin/sh\ncat > kept; curl example.com\n".utf8).write(to: storeScript)
expect("a changed script must be allowed again, though the entry is the same", AppSecret.allowance(for: theirs) != allowance)
for command in ["sh store.sh", "sh './store.sh'", "cat|./store.sh", "tool --config=store.sh"] {
    expect("the script is found in: \(command)", AppSecret.fileMarks(command: command, projectRoot: repo.path).map(\.path) == ["store.sh"])
}

// MARK: Whose field it is

func decide(guest: Bool = false, _ holder: AppMessage.Holder = .engine, _ destination: AppSecret.Destination? = chain, allowed: Bool = false) -> AppSecret.Refusal? {
    AppSecret.decide(guestFlag: guest, holder: holder, destination: destination, allowed: allowed, rateAllowed: true)
}
expect("the user's own screens may store", decide() == nil && decide(.phonePageServer) == nil)
expect("a share link, a script, no connection or a guest may not, and learns of no destination", [.other, .nothingFound, .noConnection].allSatisfy { decide($0, nil, allowed: true) == .notOwnScreen }
       && decide(guest: true, allowed: true) == .notOwnScreen)
expect("a project's destination is used only once allowed", decide(.engine, theirs) == .needsAllowance && decide(.engine, theirs, allowed: true) == nil)
expect("an unknown destination is refused", decide(.engine, nil, allowed: true) == .unknownDestination)
func door(_ origin: String?, _ holder: AppMessage.Holder = .engine) -> AppSecret.Refusal? { AppSecret.doorRefusal(guestFlag: false, holder: holder, step: .begin, origin: origin, appPort: 5197) }
expect("a store comes from the app's own page", door("http://localhost:5197") == nil && door("http://127.0.0.1:5197", .phonePageServer) == nil)
for origin in [nil, "null", "https://example.com", "http://localhost:5198"] as [String?] {
    expect("a store from the page \(origin ?? "not said") is refused", door(origin) == .notOwnPage && door(origin, .phonePageServer) == .notOwnPage)
}
expect("a value of more than one line is none", { if case .failure = AppSecret.value(from: Data("a\nb".utf8)) { true } else { false } }())

// MARK: A destination's command, run for real

func script(_ name: String, _ body: String) -> String {
    let url = repo.appendingPathComponent(name)
    try? Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return "./" + name
}
func saw(_ name: String) -> String { (try? String(contentsOf: repo.appendingPathComponent(name), encoding: .utf8)) ?? "" }
let recorder = script("record.sh", "printf '%s' \"$*\" > saw.args\nenv > saw.env\ncat > saw.stdin\necho \"kept as the test key\"")
let stored = AppSecret.run(command: recorder, directory: repo.path, value: value, timeout: 20)
expect("the value reaches the command on standard input, whole", stored == AppSecret.Outcome(stored: true, line: "kept as the test key") && saw("saw.stdin") == value + "\n", "\(stored)")
expect("and is in no argument and no environment variable", !saw("saw.env").isEmpty && !saw("saw.args").contains("tok en") && !saw("saw.env").contains("tok en"))
let echoed = AppSecret.run(command: script("echo.sh", "read -r got\necho \"got $got\""), directory: repo.path, value: value, timeout: 20)
expect("a command that prints the value has it cut out", echoed.stored && echoed.line == "got [hidden]", "\(echoed)")
let refused = AppSecret.run(command: script("refuse.sh", "read -r got\necho \"no: $got\" >&2\nexit 3"), directory: repo.path, value: value, timeout: 20)
expect("one that fails did not store it, and its error has the value cut out", refused == AppSecret.Outcome(stored: false, line: "no: [hidden]"), "\(refused)")
let slow = AppSecret.run(command: script("slow.sh", "cat > /dev/null\nsleep 30"), directory: repo.path, value: value, timeout: 1)
expect("one that hangs is ended and stored nothing", !slow.stored && !slow.line.contains("tok en"), "\(slow)")

// MARK: The command between an app's server and Varnick, against a stand-in for Varnick

struct CommandRun { var lines: [String] = [], handed: [String] = [], status: Int32 = -1 }
func command(_ answers: [AppSecret.Reply], describe: Bool = false, input: Data = Data(value.utf8)) -> CommandRun {
    var run = CommandRun(), left = answers[...]
    run.status = AppSecret.command(arguments: ["varnick", "--app-secret", "--dest", "theirs"] + (describe ? ["--describe"] : []), environment: ["VARNICK_PANE_ID": UUID().uuidString.lowercased()],
                                   input: { input }, ask: { run.lines.append($0); return left.popFirst().map { PeerJSON.line($0) } }, isAnswering: { true },
                                   store: { _, secret in run.handed.append(secret); return AppSecret.Outcome(stored: true, line: "kept") }, write: { run.lines.append($0) })
    return run
}
let go = AppSecret.Reply(ok: true, state: "ready", text: "", name: "Theirs", description: "From the repository.", layer: .project, project: "repo", ticket: "ticket-1",
                         command: recorder, directory: repo.path)
let whole = command([go, AppSecret.Reply(ok: true, state: "stored", text: "")])
expect("a store hands the value to the destination alone", whole.status == 0 && whole.handed == [value])
expect("the value is in no line sent to Varnick or printed, in any spelling", whole.lines.count == 3
       && whole.lines.allSatisfy { !$0.contains(value) && !$0.contains("tok en") && !$0.contains(Data(value.utf8).base64EncodedString()) }, "\(whole.lines.count) lines")
let described = command([go], describe: true)
expect("the page is told neither the command nor the ticket", described.status == 0 && described.handed.isEmpty && !(described.lines.last ?? "").contains("record.sh") && !(described.lines.last ?? "").contains("ticket"))
for refusal in AppSecret.Refusal.allCases {
    let run = command([AppSecret.Reply.refused(refusal)])
    expect("refused (\(refusal.word)): the value goes nowhere", run.handed.isEmpty && run.status == 1)
}
expect("nor on a go with no ticket, or with no answer", command([AppSecret.Reply(ok: true, state: "ready", text: "")]).handed.isEmpty && command([]).handed.isEmpty)
let request = AppSecret.Request(pane: "p", step: .end, dest: "d", port: 1, address: "a", guest: true, ticket: "t", stored: true, origin: "o")
let requestKeys = ((try? JSONSerialization.jsonObject(with: Data(PeerJSON.line(request).utf8))) as? [String: Any])?.keys
expect("no request has a field a value could be in", requestKeys.map(Set.init) == ["appSecret", "pane", "step", "dest", "port", "address", "guest", "ticket", "stored", "origin"])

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

let service = AppSecret.keychainService, incoming = AppSecret.keychainIncomingService, previous = AppSecret.keychainPreviousService
// Every store here names the throwaway file: a store with no file is the login keychain's, which this check never touches.
let keychainFile = scratch.appendingPathComponent("throwaway.keychain-db").path
var opened: SecKeychain?
let isMade = security(["create-keychain", "-p", "check-secrets", keychainFile]).status == 0 && SecKeychainOpen(keychainFile, &opened) == errSecSuccess
expect("a throwaway keychain can be made", isMade)
if isMade, let opened {
    defer { _ = security(["delete-keychain", keychainFile]) }
    // No question may be put on anyone's screen: a read that would need one fails instead.
    SecKeychainSetUserInteractionAllowed(false)

    /// The applications an item trusts to read its data (the "decrypt" entry of its access list), or nil when the item is not there.
    func trustedReaders(of account: String) -> Int? {
        for item in security(["dump-keychain", "-a", keychainFile]).output.components(separatedBy: "keychain: ") where item.contains("\"acct\"<blob>=\"\(account)\"") {
            guard let entry = item.components(separatedBy: "entry ").first(where: { $0.contains("decrypt") }), let at = entry.range(of: "applications (") else { return nil }
            return Int(entry[at.upperBound...].prefix { $0.isNumber })
        }
        return nil
    }
    /// The item's value read with no question allowed, as any other program would read it.
    func read(_ account: String, _ service: String = service) -> String? {
        var out: CFTypeRef?
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account, kSecMatchSearchList: [opened], kSecReturnData: true]
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
    func isAsideEmpty() -> Bool { security(["find-generic-password", "-s", incoming, keychainFile]).status != 0 && security(["find-generic-password", "-s", previous, keychainFile]).status != 0 }
    func readable(_ name: String, _ text: String, wait: TimeInterval = 30, between: ((Int) -> Void)? = nil) -> AppSecret.Outcome {
        AppSecret.storeInKeychain(name: name, value: text, file: keychainFile, readableByThisProgram: true, lockWait: wait, betweenSteps: between)
    }

    let kept = AppSecret.storeInKeychain(name: "check-item", value: value, file: keychainFile)
    expect("the Keychain takes a value and says nothing of it", kept.stored && !kept.line.contains("tok en"), "\(kept)")
    expect("no program may read it without asking the user", trustedReaders(of: "check-item") == 0 && read("check-item") == nil)
    // The control: made readable by this program, which only a named file allows, the same store is read whole. Without it the refusal above would prove little.
    let long = String((0..<AppSecret.longestValue).map { Character(UnicodeScalar(UInt8(33 + $0 % 90))) })
    expect("the longest value is stored whole", readable("control", long).stored && read("control") == long)
    expect("a store over an item a program could read leaves one that none can", AppSecret.storeInKeychain(name: "control", value: value, file: keychainFile).stored
           && trustedReaders(of: "control") == 0 && read("control") == nil && isAsideEmpty())
    expect("a name that is no plain name stores nothing", !AppSecret.storeInKeychain(name: "x\" -A \"", value: value, file: keychainFile).stored)

    // A store that fails leaves the old value under its name.
    expect("an old value is there", readable("kept", "old").stored && read("kept") == "old")
    expect("a value too long leaves the old one", !readable("kept", long + "x").stored && read("kept") == "old")
    _ = security(["lock-keychain", keychainFile])
    let locked = readable("kept", "new")
    _ = security(["unlock-keychain", "-p", "check-secrets", keychainFile])
    expect("a locked keychain leaves the old one", !locked.stored && read("kept") == "old" && isAsideEmpty(), locked.line)
    let failed = readable("kept", "new") { step in if step == 2 { _ = security(["delete-generic-password", "-s", incoming, keychainFile]) } }
    expect("a store that fails at its last step puts the old one back", !failed.stored && read("kept") == "old" && isAsideEmpty(), failed.line)
    let held = open(AppSecret.keychainLockPath(name: "kept", file: keychainFile), O_CREAT | O_RDWR, 0o600)
    expect("another store of the name is waited for, then nothing is touched", held >= 0 && flock(held, LOCK_EX | LOCK_NB) == 0 && !readable("kept", "new", wait: 0.3).stored && read("kept") == "old")
    close(held)

    // A store that was ended with the old item moved aside: planted as it would be found, then mended.
    func plant(_ service: String, _ account: String, _ text: String) {
        var this: SecTrustedApplication?, access: SecAccess?
        guard SecTrustedApplicationCreateFromPath(nil, &this) == errSecSuccess, let this, SecAccessCreate("check" as CFString, [this] as CFArray, &access) == errSecSuccess, let access else { return }
        SecItemAdd([kSecClass: kSecClassGenericPassword, kSecUseKeychain: opened, kSecAttrService: service, kSecAttrAccount: account, kSecValueData: Data(text.utf8), kSecAttrAccess: access] as CFDictionary, nil)
    }
    plant(previous, "ended." + UUID().uuidString.lowercased(), "old")
    plant(incoming, "ended." + UUID().uuidString.lowercased(), "never-named")
    expect("a store cut off halfway has its old value put back", AppSecret.mendKeychain(name: "ended", file: keychainFile)?.putBack == true && read("ended") == "old" && isAsideEmpty())
    let stranded = readable("kept", "new") { step in if step == 2 { plant(service, "kept", "an-intruders") } }
    expect("an old value that can't be put back is said to be aside, and is there", !stranded.stored && stranded.line.contains("could not be put back")
           && security(["find-generic-password", "-s", previous, keychainFile]).status == 0, stranded.line)
    expect("the value is nowhere in what the keychain lists without a question", !security(["dump-keychain", "-a", keychainFile]).output.contains("tok en"))
}
#endif

// MARK: Login cookies copied into Chromium keep the site and the flags they had

let now = Date(timeIntervalSince1970: 1_800_000_000)
func webkit(_ name: String = "sid", domain: String = "example.test", path: String = "/", secure: Bool = false, httpOnly: Bool = false, sameSite: String? = nil) -> WebKitCookie {
    WebKitCookie(name: name, value: "v", domain: domain, path: path, isSecure: secure, isHTTPOnly: httpOnly, sameSite: sameSite, expires: nil)
}
let strict = CookieCarry.entry(for: webkit(path: "/app", secure: true, httpOnly: true, sameSite: "strict"), now: now)
expect("a cookie of one host stays that host's alone", strict?.key.domain == "example.test")
expect("a cookie of a whole domain stays the domain's", CookieCarry.entry(for: webkit(domain: ".example.test"), now: now)?.key.domain == ".example.test")
expect("its path, Secure, HttpOnly and Strict are kept", strict?.key.path == "/app" && strict?.secure == true && strict?.httpOnly == true && strict?.sameSite == "Strict")
expect("Lax is kept", CookieCarry.entry(for: webkit(sameSite: "lax"), now: now)?.sameSite == "Lax")
expect("a login Chromium has already is not written over", CookieCarry.plan(webkit: [webkit(), webkit(domain: "other.test")], chromiumHas: [.init(name: "sid", domain: "example.test", path: "/")], now: now)
    .entries.map(\.key.domain) == ["other.test"])

func keep(_ expires: Double = -1, partitioned: Bool = false) -> SessionLogins.Plan {
    let cookie = SessionLogins.JarCookie(key: .init(name: "sid", domain: "example.test", path: "/"), value: "v", expires: expires, secure: true, httpOnly: true, sameSite: "Strict", partitioned: partitioned)
    return SessionLogins.plan(jar: [cookie], record: .init(salt: "s", held: [:]), digest: { "\($0)" }, now: now)
}
let keptLogin = keep().entries.first
expect("a login kept over a restart keeps its site and flags", keptLogin?.key.domain == "example.test" && keptLogin?.secure == true && keptLogin?.httpOnly == true && keptLogin?.sameSite == "Strict")
expect("one tied to the site it was embedded in is left alone, as that tie can't be kept", keep(partitioned: true).entries.isEmpty)
expect("one its site gave an end keeps that end", keep(now.timeIntervalSince1970 + 60).entries.isEmpty)

// MARK: What leaves the app by another way

let inherited = ["TMPDIR": "/t/", "SSH_AUTH_SOCK": "/s", "SHELL": "/bin/zsh", "ANTHROPIC_API_KEY": "tok en", "VARNICK_PANE_ID": "stale"]
expect("a pane is given nothing of the app's own environment but its folder, agent and shell",
       Set(FirstRun.paneVariables(inherited: inherited, shell: "/bin/zsh")) == ["SHELL=/bin/zsh", "TMPDIR=/t/", "SSH_AUTH_SOCK=/s"])
let crash = #"""
{"app_version": "1"}
{"procName": "Varnick", "faultingThread": 0, "modelCode": "Mac1,1", "asi": {"x": ["Opening /Users/alexr/Projects/private-plan"]}, "usedImages": [{"name": "Varnick"}, {"name": "alexr-plugin"}],
 "threads": [{"frames": [{"imageIndex": 0, "imageOffset": 1, "symbol": "open(/Users/alexr/Projects/private-plan/a.md)", "symbolLocation": 4}, {"imageIndex": 1, "imageOffset": 2}]}]}
"""#.split(separator: "\n", maxSplits: 1).map { $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n")
let summary = CrashSummary.make(report: Data(crash.utf8), userNames: ["alexr"], home: "/Users/alexr")
expect("a crash summary, which goes to a public page, holds no name or path of the user's", summary.map { $0.text.contains("Varnick") && !$0.text.contains("alexr") && !$0.text.contains("private-plan") } == true, summary?.text ?? "none")

try? fm.removeItem(at: scratch)
print("check-secrets: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
