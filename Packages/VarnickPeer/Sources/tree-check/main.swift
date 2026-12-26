import Foundation
import VarnickPeer
#if canImport(AppKit)
import AppKit
#endif

// `make check-tree`: that ending a pane ends that pane's processes and nothing else: not another pane's, not what was started with nohup or under a zmx or tmux of
// its own, not an app the user sees (`SessionTree`, `PaneProcesses`, `Leftovers`, ADR 0057). First over a made-up process table, then for real on two trees this
// check starts in a scratch folder. It signals only processes it started. No Varnick, no zmx and no claude. One `error:` line a failed case, exit 1 if there was
// any. `--leftovers` (`make leftovers`) only lists what Varnick would end on this machine, and ends nothing.

// The check's own helpers, which the trees' script runs: a process that leads a process session of its own, as each of Claude Code's commands does, one that only
// waits, and one that holds a child, as zmx holds a pane's program. The last two stay this check's own program, since a Mac hides the environment of its own.
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--setsid" {
    _ = setsid()
    let command = Array(CommandLine.arguments.dropFirst(2))
    var argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
    execv(command[0], &argv)
    exit(127)
}
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--idle" {
    sleep(UInt32(CommandLine.arguments[2]) ?? 600)
    exit(0)
}
if CommandLine.arguments.count > 3, CommandLine.arguments[1] == "--hold" {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[3])
    child.arguments = Array(CommandLine.arguments.dropFirst(4))
    do { try child.run() } catch { exit(127) }
    try? Data("\(child.processIdentifier)\n".utf8).write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
    child.waitUntilExit()
    exit(0)
}

// `make leftovers`: what this machine's Varnick would end now as left by ended panes, from the zmx beside the check and the user's own zmx folder.
// It reads and prints, and ends nothing.
if CommandLine.arguments.dropFirst().first == "--leftovers" {
    let shown: (Int32) -> Bool
    #if canImport(AppKit)
    shown = { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }
    #else
    shown = { _ in false }
    #endif
    guard Zmx.overriddenDirectory == nil, let found = Zmx.leftovers(shown: shown)?.members else {
        print("leftovers: no zmx beside the check, or it did not answer (run it with make leftovers)")
        exit(1)
    }
    let now = UInt64(Date().timeIntervalSince1970 * 1_000_000)
    for process in found {
        #if canImport(Darwin)
        let age = now > process.started ? "\((now - process.started) / 3_600_000_000) h" : "?"
        #else
        let age = "?"
        #endif
        print("\(process.pid)\t\(age)\t\(process.name)\t\(ProcessList.arguments(of: process.pid).prefix(3).joined(separator: " ").prefix(100))")
    }
    print("leftovers: \(found.count) processes would be ended, none was")
    exit(0)
}

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-tree: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

// MARK: What ends with a pane, over a made-up table

func process(_ pid: Int32, under parent: Int32, _ name: String = "node", started: UInt64? = nil, ignoresHangup: Bool = false) -> ProcessFact {
    ProcessFact(pid: pid, parent: parent, started: started ?? UInt64(pid) * 10, name: name, ignoresHangup: ignoresHangup)
}
let lines: [Int32: [String]] = [160: ["/bin/zsh", "-c", "eval 'nohup npm run dev'"]]
func arguments(_ process: ProcessFact) -> [String] { lines[process.pid] ?? [] }
let table: [ProcessFact] = [
    process(1, under: 0, "launchd"),
    process(50, under: 1, "zmx"),                                   // this pane: zmx, its program, a command and what it started
    process(100, under: 50, "claude"),
    process(101, under: 100, "zsh"),
    process(102, under: 101),
    process(120, under: 101, "zmx"),                                // a zmx session started from inside the pane
    process(121, under: 120, "cloudflared"),
    process(130, under: 101, "sleep", ignoresHangup: true),         // started with nohup
    process(131, under: 130, "python3"),
    process(160, under: 100, "zsh"),                                // nohup on the command line alone: Node sets its hangup back
    process(161, under: 160),
    process(200, under: 1, "keyboxd"),                              // a daemon, and another pane
    process(51, under: 1, "zmx"),
    process(300, under: 51, "claude"),
    process(301, under: 300, "zsh"),
]
let members = SessionTree.members(under: 100, among: table, own: -1, arguments: arguments)
expect("only what the pane started ends: not nohup's, a zmx's, a daemon or another pane's", members.map(\.pid) == [101, 102], "\(members.map(\.pid))")
expect("a Varnick run from inside the pane does not end itself", SessionTree.members(under: 100, among: table, own: 102, arguments: arguments).isEmpty)
expect("only a process zmx holds is a pane's program", SessionTree.isProgram(100, among: table) && !SessionTree.isProgram(101, among: table) && !SessionTree.isProgram(200, among: table))
let later = [process(1, under: 0, "launchd"), process(101, under: 1, "Finder", started: 9_999), process(102, under: 1), process(103, under: 101)]
expect("a pid the system gave to another process since is left alone", SessionTree.left(of: members, among: later, own: -1, arguments: arguments).map(\.pid) == [102])

// MARK: What an ended pane left running, over a made-up table

let paneA = Zmx.sessionName(UUID()), paneB = Zmx.sessionName(UUID()), paneC = Zmx.sessionName(UUID())
let environment = ["ZMX_DIR=/tmp/zmx-here", "VARNICK_SESSION_FILE=/x/session", "ZMX_SESSION=" + paneA]
expect("a process is a pane's by the names it was started with", Leftovers.session(in: environment, directory: "/tmp/zmx-here") == paneA)
expect("not by another Varnick's folder, a session of the user's own, or a terminal pane's", Leftovers.session(in: environment, directory: "/tmp/other") == nil
       && Leftovers.session(in: environment.dropLast() + ["ZMX_SESSION=work"], directory: "/tmp/zmx-here") == nil
       && Leftovers.session(in: ["ZMX_DIR=/tmp/zmx-here", "ZMX_SESSION=" + paneA], directory: "/tmp/zmx-here") == nil)
// Pane A runs. B ended. C is one zmx lists, though its program is not in the table.
let left: [ProcessFact] = [
    process(1, under: 0, "launchd"),
    process(50, under: 1, "zmx"), process(100, under: 50, "claude"), process(110, under: 1),
    process(200, under: 1, "zsh"), process(201, under: 200),
    process(210, under: 1, "python3", ignoresHangup: true),
    process(230, under: 1, "zmx"), process(231, under: 230, "cloudflared"),
    process(240, under: 1, "tmux"), process(241, under: 240, "zsh"),
    process(250, under: 1, "npm"), process(251, under: 250, "Electron"),
    process(260, under: 1, "make"), process(261, under: 260, "Varnick"),
    process(400, under: 1),
    process(500, under: 1, "ruby"),
]
let named = [100: paneA, 110: paneA, 400: paneC, 231: "tunnel"].merging(Dictionary(uniqueKeysWithValues: [200, 201, 210, 230, 240, 241, 250, 251, 260, 261].map { (Int32($0), paneB) })) { first, _ in first }
let leftovers = Leftovers.members(among: left, sessions: named, listed: [paneC], own: 261, arguments: { _ in [] }, shown: { $0.pid == 251 }).map(\.pid)
expect("only an ended pane's own processes end: not a running or listed pane's, nohup's, a zmx's, a tmux's, an app the user sees, or this Varnick", leftovers == [200, 201], "\(leftovers)")

let stat = "4242 (sleep) S 1 4242 4242 0 -1 4194368 120 0 0 0 3 1 0 0 20 0 1 0 88123 8192000 300 18446744073709551615 1 1 0 0 0 0 0 1 134217728 0 0 0 17 2 0 0 0 0 0"
let status = "Name:\tsleep\nPid:\t4242\nPPid:\t1\nUid:\t1000\t1000\t1000\t1000\nSigIgn:\t0000000000000001\n"
expect("on Linux, what was started with nohup reads so, and another account's is never read", ProcessList.fact(pid: 4242, stat: stat, status: status, account: "1000")?.ignoresHangup == true
       && ProcessList.fact(pid: 4242, stat: stat, status: status, account: "1001") == nil)

// MARK: The same for real, on processes the check starts

let scratch = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("check-tree-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

func isRunning(_ pid: Int32) -> Bool { ProcessList.read().contains { $0.pid == pid } }
/// Whether `pid` is gone within a second: an ended process is listed until its parent has taken its status.
func isGone(_ pid: Int32) -> Bool {
    let deadline = Date().addingTimeInterval(1)
    while isRunning(pid) {
        guard Date() < deadline else { return false }
        usleep(20_000)
    }
    return true
}

// A command in a process session of its own with a job, one that ignores TERM, one under nohup, a zmx with what it holds, and two that left the tree as they started.
let files = ["shell", "job", "stubborn", "nohup", "nested", "nested-job", "detached", "detached-nohup"]
let script = """
cd "$1" || exit 1
"$2" --setsid /bin/sh -c 'echo $$ > shell.pid; sleep 600 & echo $! > job.pid; wait' &
"$2" --setsid /bin/sh -c 'trap "" TERM; echo $$ > stubborn.pid; while :; do sleep 1; done' &
"$2" --setsid /usr/bin/nohup sleep 602 > /dev/null 2>&1 &
echo $! > nohup.pid
ZMX_SESSION=nested "$2" --setsid ./zmx --hold "$1/nested-job.pid" /bin/sleep 603 &
echo $! > nested.pid
"$2" --setsid /bin/sh -c '"$0" --idle 607 & echo $! > detached.pid' "$2"
"$2" --setsid /bin/sh -c 'nohup "$0" --idle 608 > /dev/null 2>&1 & echo $! > detached-nohup.pid' "$2"
wait
"""

/// Starts the script as a pane's program would hang: under a copy of this check named zmx, with what a pane's environment says, in the scratch folder as its zmx
/// folder. The pids by file, `holder` (the zmx), `program` and `script` too; nil when they never came.
func startTree(_ name: String) -> [String: Int32]? {
    let folder = scratch.appendingPathComponent(name)
    guard let own = Bundle.main.executablePath,
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
          (try? FileManager.default.copyItem(atPath: own, toPath: folder.appendingPathComponent("zmx").path)) != nil,
          (try? Data(script.utf8).write(to: folder.appendingPathComponent("tree.sh"))) != nil else { return nil }
    func file(_ name: String) -> String { folder.appendingPathComponent(name + ".pid").path }
    let holder = Process()
    holder.executableURL = folder.appendingPathComponent("zmx")
    holder.arguments = ["--hold", file("program"), own, "--hold", file("script"), "/bin/sh", folder.appendingPathComponent("tree.sh").path, folder.path, own]
    // Nothing of the pane this check may itself run in: its names would make the check's processes that pane's.
    holder.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ZMX_") && !$0.key.hasPrefix("VARNICK_") }
        .merging(["ZMX_SESSION": Zmx.sessionName(UUID()), "ZMX_DIR": scratch.path, "VARNICK_SESSION_FILE": folder.appendingPathComponent("session").path]) { _, new in new }
    holder.standardOutput = FileHandle.nullDevice
    holder.standardError = FileHandle.nullDevice
    guard (try? holder.run()) != nil else { return nil }
    var found: [String: Int32] = ["holder": holder.processIdentifier]
    let deadline = Date().addingTimeInterval(10)
    while Date() < deadline {
        for name in files + ["program", "script"] {
            found[name] = (try? String(contentsOfFile: file(name), encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        // `detached` has a name to be found by once it is this check's own program.
        if found.count == files.count + 3, let detached = found["detached"], ProcessList.arguments(of: detached).contains("--idle") { return found }
        usleep(50_000)
    }
    endAll(found)
    return nil
}
/// Ends, by exact pid, whatever of a tree is still running.
func endAll(_ pids: [String: Int32]) {
    for pid in pids.values where isRunning(pid) { kill(pid, SIGKILL) }
}

if let ended = startTree("ended"), let other = startTree("other") {
    let own = Set(ended.values).union(other.values)
    let processes = PaneProcesses.read(under: ended["program"]!)
    kill(ended["program"]!, SIGKILL)   // as zmx ends a pane's program, and nothing else
    _ = isGone(ended["program"]!)
    // Nothing is signalled unless every process read is one the check started (the `sleep` of `stubborn` aside, which is its child).
    let theirs = processes.members.filter { !own.contains($0.pid) && $0.parent != ended["stubborn"]! }
    expect("real: only the check's own processes are read as the pane's", theirs.isEmpty, "\(theirs)")
    if theirs.isEmpty { processes.end() }
    expect("real: the pane's commands end, one that ignores TERM too", ["script", "shell", "job", "stubborn"].allSatisfy { isGone(ended[$0]!) })
    expect("real: what was started with nohup, and a zmx with what it holds, are left running", ["nohup", "nested", "nested-job"].allSatisfy { isRunning(ended[$0]!) })
    let found = LeftoverReading.read(directory: scratch.path).members(listed: [], shown: { _ in false })
    expect("real: what the pane left outside its tree is found, and nothing else on this machine", found.members.map(\.pid) == [ended["detached"]!], "\(found.members)")
    if Set(found.members.map(\.pid)).isSubset(of: own) { found.end() }
    expect("real: it ends, and one started with nohup does not", isGone(ended["detached"]!) && isRunning(ended["detached-nohup"]!))
    expect("real: nothing of the other pane ended", other.values.allSatisfy(isRunning), "gone: \(other.filter { !isRunning($0.value) }.keys.sorted())")
    PaneProcesses.read(under: other["shell"]!).end()
    expect("real: nothing ends for a process that is no pane's program", isRunning(other["shell"]!) && isRunning(other["job"]!))
    endAll(ended)
    endAll(other)
} else {
    expect("real: two trees started", false, "their processes never wrote their pids")
}

try? FileManager.default.removeItem(at: scratch)
print("check-tree: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
