import Foundation
import VarnickPeer

// `make check-tree`: what ends with a pane (`SessionTree`, `PaneProcesses`, `ProcessList`; option 01 of `closed-panes-leave-their-processes-running`,
// ADR 0056). First the rule over made-up process tables, then the rule run for real: the check starts a tree of its own processes in a scratch folder,
// under a copy of itself named zmx (a pane's program is zmx's child), ends the program as zmx would and asserts which processes are gone and which
// are left. No Varnick, no zmx, no claude and no network. It signals only processes it started, by the pid each wrote. One `error:` line a failed
// case, exit 1 if there was any. With `--zmx` (`make check-tree-zmx`) it then ends real zmx sessions in a throwaway zmx folder, each way a pane's is ended.

// The check's own two helpers, which the tree's script runs: a process that leads a session of its own, as each of Claude Code's commands does, and
// one that holds a child, as zmx holds a pane's program.
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--setsid" {
    _ = setsid()
    let command = Array(CommandLine.arguments.dropFirst(2))
    var argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
    execv(command[0], &argv)
    exit(127)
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

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-tree: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

// MARK: The rule, over a made-up table

func process(_ pid: Int32, under parent: Int32, _ name: String = "node", started: UInt64? = nil, ignoresHangup: Bool = false) -> ProcessFact {
    ProcessFact(pid: pid, parent: parent, started: started ?? UInt64(pid) * 10, name: name, ignoresHangup: ignoresHangup)
}
func pids(_ processes: [ProcessFact]) -> [Int32] { processes.map(\.pid) }

// A Claude pane: zmx's daemon (50) holds claude (100), whose kernel name is its version. Its commands' shells (101, 110) each lead a session.
let table: [ProcessFact] = [
    process(0, under: 0, "kernel_task"),
    process(1, under: 0, "launchd"),
    process(50, under: 1, "zmx"),
    process(100, under: 50, "2.1.322"),
    process(101, under: 100, "zsh"),
    process(102, under: 101, "node"),
    process(103, under: 102, "esbuild"),
    process(110, under: 100, "zsh"),
    // A zmx session started from inside the pane: the client (120) and, under it, its daemon and that session's program.
    process(120, under: 101, "zmx"),
    process(121, under: 120, "zmx"),
    process(122, under: 121, "cloudflared"),
    // Started with nohup, and what it started.
    process(130, under: 110, "sleep", ignoresHangup: true),
    process(131, under: 130, "python3"),
    // Nothing of the pane's: a daemon first started from it long ago, and another pane with a command of its own.
    process(200, under: 1, "keyboxd"),
    process(201, under: 200, "node"),
    process(51, under: 1, "zmx"),
    process(300, under: 51, "2.1.322"),
    process(301, under: 300, "zsh"),
]

let members = SessionTree.members(under: 100, among: table)
expect("everything under the program ends with the pane, at any depth", Set(pids(members)) == [101, 102, 103, 110], "\(pids(members))")
expect("parents come before their children", pids(members) == [101, 110, 102, 103], "\(pids(members))")
expect("the program itself is zmx's to end", !pids(members).contains(100))
expect("a zmx process started in the pane stays, with the session under it", Set(pids(members)).isDisjoint(with: [120, 121, 122]))
expect("a process that ignores hangup stays, with what it started", Set(pids(members)).isDisjoint(with: [130, 131]))
expect("a daemon that left the tree is not the pane's", Set(pids(members)).isDisjoint(with: [200, 201]))
expect("another pane's processes are not this pane's", Set(pids(members)).isDisjoint(with: [300, 301]))
expect("a pane with nothing under its program has no members", SessionTree.members(under: 300, among: table.filter { $0.pid != 301 }).isEmpty)
expect("a pid that is not in the table has no members", SessionTree.members(under: 999, among: table).isEmpty)
expect("the kernel's own entry, its own parent, is walked once", pids(SessionTree.members(under: 0, among: [process(0, under: 0), process(1, under: 0), process(2, under: 1)])) == [1, 2])
expect("two processes that name each other as parent end the walk", pids(SessionTree.members(under: 7, among: [process(7, under: 8), process(8, under: 7)])) == [8])

expect("a Claude pane's command runs a script", SessionTree.runsScript(#"/bin/zsh -l -i -c 'exec claude "$@"' claude --mcp-config {"mcpServers":{}}"#))
expect("an app pane's command runs a script", SessionTree.runsScript("/bin/zsh -l -i -c '{ if [ -f package.json ]; then bun install; fi; }' varnick-app"))
expect("a headless host's Claude pane does too, whatever the shell", SessionTree.runsScript("/usr/bin/fish -l -i -c 'exec claude \"$@\"' claude"))
expect("a terminal pane's command is a shell with no script", !SessionTree.runsScript("/bin/zsh -l"))
expect("a shell alone runs no script", !SessionTree.runsScript("/bin/bash"))
expect("a -c that is the program's own argument is not the shell's", !SessionTree.runsScript("/bin/sh tree.sh -c"))
expect("a command that could not be read counts as a terminal's", !SessionTree.runsScript(nil) && !SessionTree.runsScript(""))

expect("a program is a process zmx holds", SessionTree.isProgram(100, among: table))
expect("a process under the program is not a program", !SessionTree.isProgram(101, among: table))
expect("a process launchd holds is not a program", !SessionTree.isProgram(200, among: table))
expect("a pid that is gone is not a program", !SessionTree.isProgram(999, among: table))
expect("a parent whose name only starts like zmx does not make a program", !SessionTree.isProgram(100, among: table.map { $0.pid == 50 ? process(50, under: 1, "zmxd") : $0 }))
expect("the reading of a program has its members", pids(PaneProcesses.read(under: 100, among: table).members) == [101, 110, 102, 103])
expect("the reading of a pid that is not a program is empty", PaneProcesses.read(under: 200, among: table).members.isEmpty)
expect("several panes' readings join into one", pids(PaneProcesses.joined([PaneProcesses.read(under: 100, among: table), PaneProcesses.read(under: 300, among: table)]).members) == [101, 110, 102, 103, 301])

// A later reading, after zmx ended the program: its children are launchd's now.
func after(_ change: (ProcessFact) -> ProcessFact?) -> [ProcessFact] {
    table.filter { $0.pid != 100 }.compactMap { $0.parent == 100 ? process($0.pid, under: 1, $0.name) : $0 }.compactMap(change)
}
expect("with the program gone, every member still running is left", pids(SessionTree.left(of: members, among: after { $0 })) == [101, 102, 103, 110], "\(pids(SessionTree.left(of: members, among: after { $0 })))")
expect("a member that has ended is not left, and what it started still is",
       pids(SessionTree.left(of: members, among: after { $0.pid == 102 ? nil : $0.pid == 103 ? process(103, under: 1, "esbuild") : $0 })) == [101, 110, 103])
expect("a pid the system gave to another process is not left, nor what is under it",
       pids(SessionTree.left(of: members, among: after { $0.pid == 110 ? process(110, under: 1, "Finder", started: 9_999) : $0 } + [process(111, under: 110)])) == [101, 102, 103])
expect("what a member started since the first reading is left with it",
       pids(SessionTree.left(of: members, among: after { $0 } + [process(140, under: 103, "workerd"), process(141, under: 140)])) == [101, 102, 103, 140, 141, 110])
expect("a zmx or a nohup started since stays",
       pids(SessionTree.left(of: members, among: after { $0 } + [process(150, under: 110, "zmx"), process(151, under: 150), process(152, under: 110, "sleep", ignoresHangup: true)])) == [101, 102, 103, 110])
expect("a member is left once, though its parent is a member too", Set(pids(SessionTree.left(of: members, among: after { $0 }))).count == 4)
expect("nothing is left of no members", SessionTree.left(of: [], among: table).isEmpty)
expect("nothing is left when all have ended", SessionTree.left(of: members, among: table.filter { $0.pid < 100 }).isEmpty)

// MARK: Linux's /proc lines

let stat = "4242 (tmux: server (1)) S 1 4242 4242 0 -1 4194368 120 0 0 0 3 1 0 0 20 0 1 0 88123 8192000 300 18446744073709551615 1 1 0 0 0 0 0 1 134217728 0 0 0 17 2 0 0 0 0 0"
let status = "Name:\ttmux: server\nUmask:\t0022\nState:\tS (sleeping)\nPid:\t4242\nPPid:\t1\nUid:\t1000\t1000\t1000\t1000\nGid:\t1000\t1000\t1000\t1000\nSigIgn:\t0000000000000001\nSigCgt:\t0000000000014002\n"
let read = ProcessList.fact(pid: 4242, stat: stat, status: status, account: "1000")
expect("a /proc entry reads: the name with its brackets and spaces, the parent, the start time", read?.name == "tmux: server (1)" && read?.parent == 1 && read?.started == 88123, "\(String(describing: read))")
expect("a /proc entry that ignores hangup says so", read?.ignoresHangup == true)
expect("a /proc entry that ignores only other signals does not", ProcessList.fact(pid: 4242, stat: stat, status: status.replacingOccurrences(of: "SigIgn:\t0000000000000001", with: "SigIgn:\t0000000000001006"), account: "1000")?.ignoresHangup == false)
expect("a /proc entry of another account is not read", ProcessList.fact(pid: 4242, stat: stat, status: status, account: "1001") == nil)
expect("a zombie is not read", ProcessList.fact(pid: 4242, stat: stat.replacingOccurrences(of: ") S 1 ", with: ") Z 1 "), status: status, account: "1000") == nil)
expect("a cut line is not read", ProcessList.fact(pid: 4242, stat: "4242 (sh) S 1 4242", status: status, account: "1000") == nil)

// MARK: The rule run for real, on processes the check starts

let scratch = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("check-tree-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

func pid(_ file: String, in folder: URL) -> Int32? {
    (try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
}
func isRunning(_ pid: Int32) -> Bool { ProcessList.read().contains { $0.pid == pid } }
/// Whether `pid` is gone within `seconds`: an ended process is listed until its parent has taken its status.
func isGone(_ pid: Int32, within seconds: TimeInterval = 1) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while isRunning(pid) {
        guard Date() < deadline else { return false }
        usleep(20_000)
    }
    return true
}

/// Starts `script` as a pane's program would hang: under a copy of this check named zmx. Returns the pids its script wrote, by file, once all of
/// `files` are there; nil when they never were.
func startTree(_ name: String, script: String, files: [String]) -> (folder: URL, pids: [String: Int32])? {
    let folder = scratch.appendingPathComponent(name)
    guard let own = Bundle.main.executablePath,
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
          (try? FileManager.default.copyItem(atPath: own, toPath: folder.appendingPathComponent("zmx").path)) != nil,
          (try? Data(script.utf8).write(to: folder.appendingPathComponent("tree.sh"))) != nil else { return nil }
    let holder = Process()
    holder.executableURL = folder.appendingPathComponent("zmx")
    holder.arguments = ["--hold", folder.appendingPathComponent("program.pid").path, "/bin/sh", folder.appendingPathComponent("tree.sh").path, folder.path, own]
    holder.standardOutput = FileHandle.nullDevice
    holder.standardError = FileHandle.nullDevice
    guard (try? holder.run()) != nil else { return nil }
    let deadline = Date().addingTimeInterval(10)
    var found: [String: Int32] = ["holder": holder.processIdentifier]
    while Date() < deadline {
        for file in files + ["program"] { found[file] = pid(file + ".pid", in: folder) }
        if found.count == files.count + 2 { return (folder, found) }
        usleep(50_000)
    }
    endAll(found)
    return nil
}

/// Ends, by exact pid, whatever of a tree the check left running.
func endAll(_ pids: [String: Int32]) {
    for pid in pids.values where isRunning(pid) { kill(pid, SIGKILL) }
}

// Each command leads a session of its own with no terminal, as Claude Code's do, so nothing of a hangup would reach it, nor zmx's own
// end of the program's process group (which is why the last one, in the program's group, is never left by zmx itself).
let treeScript = """
cd "$1" || exit 1
"$2" --setsid /bin/sh -c 'echo $$ > shell.pid; sleep 600 & echo $! > job.pid; wait' &
"$2" --setsid /bin/sh -c 'trap "" TERM; echo $$ > stubborn.pid; sleep 601 & echo $! > stubborn-job.pid; wait' &
"$2" --setsid /usr/bin/nohup sleep 602 > /dev/null 2>&1 &
echo $! > nohup.pid
"$2" --setsid ./zmx --hold "$1/nested-job.pid" /bin/sleep 603 &
echo $! > nested.pid
sleep 604 &
echo $! > plain.pid
wait
"""

if let tree = startTree("pane", script: treeScript, files: ["shell", "job", "stubborn", "stubborn-job", "nohup", "nested", "nested-job", "plain"]) {
    let at = tree.pids
    let ending: Set<Int32> = [at["shell"]!, at["job"]!, at["stubborn"]!, at["stubborn-job"]!, at["plain"]!]
    let staying: Set<Int32> = [at["nohup"]!, at["nested"]!, at["nested-job"]!]
    let facts = ProcessList.read()
    expect("real: the reader lists every process of the tree", (ending.union(staying).union([at["program"]!, at["holder"]!])).isSubset(of: Set(facts.map(\.pid))))
    expect("real: the copy named zmx reads as zmx", facts.first { $0.pid == at["holder"]! }?.name == "zmx", "\(String(describing: facts.first { $0.pid == at["holder"]! }?.name))")
    expect("real: nohup reads as ignoring hangup, and a plain command as not", facts.first { $0.pid == at["nohup"]! }?.ignoresHangup == true && facts.first { $0.pid == at["plain"]! }?.ignoresHangup == false)
    expect("real: a process reads with its parent", facts.first { $0.pid == at["job"]! }?.parent == at["shell"]! && facts.first { $0.pid == at["shell"]! }?.parent == at["program"]!)

    let processes = PaneProcesses.read(under: at["program"]!)
    expect("real: the members are the commands and what they started", Set(processes.members.map(\.pid)) == ending, "\(processes.members)")
    expect("real: a pid zmx does not hold reads as no pane's program", PaneProcesses.read(under: at["shell"]!).members.isEmpty)

    // zmx ends the program and nothing else.
    kill(at["program"]!, SIGKILL)
    expect("real: the program is gone", isGone(at["program"]!))
    usleep(200_000)
    expect("real: with the program ended, everything it started is still running (the leak)", ending.union(staying).allSatisfy(isRunning))

    let began = Date()
    processes.end()
    let took = Date().timeIntervalSince(began)
    expect("real: a command's shell and its job are ended", isGone(at["shell"]!) && isGone(at["job"]!) && isGone(at["plain"]!))
    expect("real: a command that ignores TERM is killed, with its job", isGone(at["stubborn"]!) && isGone(at["stubborn-job"]!))
    expect("real: ending waited out the grace for the one that ignores TERM, and no longer", took >= PaneProcesses.grace && took < PaneProcesses.grace + 2, "\(took) s")
    expect("real: what was started with nohup is left running", isRunning(at["nohup"]!))
    expect("real: a zmx started in the pane is left running, with what is under it", isRunning(at["nested"]!) && isRunning(at["nested-job"]!))
    endAll(at)
    expect("real: the check left nothing of its own running", at.values.allSatisfy { isGone($0) })
} else {
    expect("real: the tree started", false, "its processes never wrote their pids")
}

// A tree that ends at TERM is not waited for.
let quickScript = """
cd "$1" || exit 1
"$2" --setsid /bin/sh -c 'echo $$ > shell.pid; sleep 610 & echo $! > job.pid; wait' &
sleep 611 &
echo $! > plain.pid
wait
"""
if let tree = startTree("quick", script: quickScript, files: ["shell", "job", "plain"]) {
    let at = tree.pids
    let processes = PaneProcesses.read(under: at["program"]!)
    kill(at["program"]!, SIGKILL)
    _ = isGone(at["program"]!)
    let began = Date()
    processes.end()
    let took = Date().timeIntervalSince(began)
    expect("real: a tree that ends at TERM is gone", isGone(at["shell"]!) && isGone(at["job"]!) && isGone(at["plain"]!))
    expect("real: and is not waited for", took < PaneProcesses.grace / 2, "\(took) s")
    endAll(at)
} else {
    expect("real: the quick tree started", false, "its processes never wrote their pids")
}

// Nothing is read, so nothing is ended, for a process that is not zmx's child.
let loose = Process()
loose.executableURL = URL(fileURLWithPath: "/bin/sh")
loose.arguments = ["-c", "sleep 620 & echo $! > \"$0/loose-job.pid\"; wait", scratch.path]
loose.standardOutput = FileHandle.nullDevice
loose.standardError = FileHandle.nullDevice
if (try? loose.run()) != nil {
    let deadline = Date().addingTimeInterval(5)
    while pid("loose-job.pid", in: scratch) == nil, Date() < deadline { usleep(50_000) }
    let job = pid("loose-job.pid", in: scratch)
    PaneProcesses.read(under: loose.processIdentifier).end()
    expect("real: a process tree that is not under zmx is never ended", job.map(isRunning) == true && loose.isRunning)
    if let job, isRunning(job) { kill(job, SIGKILL) }
    loose.terminate()
    loose.waitUntilExit()
} else {
    expect("real: the loose tree started", false)
}

// MARK: The same through zmx itself (`make check-tree-zmx`)

/// A pane's session in the throwaway zmx folder, its program the tree's script: run by `sh -c` as a Claude or an app pane's is, or, for a
/// terminal's shape, by a shell given no script of its own. Returns the pane's id, the pids the script wrote and the client, once zmx lists
/// the session and all of `files` are there; nil when that never came.
func startSession(_ name: String, files: [String], asTerminal: Bool = false) -> (id: UUID, pids: [String: Int32], client: PtyClient)? {
    let folder = scratch.appendingPathComponent(name)
    let id = UUID()
    guard let own = Bundle.main.executablePath,
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
          (try? FileManager.default.copyItem(atPath: own, toPath: folder.appendingPathComponent("zmx").path)) != nil,
          (try? Data(treeScript.utf8).write(to: folder.appendingPathComponent("tree.sh"))) != nil,
          let command = Zmx.attachCommand(id, running: "/bin/sh", (asTerminal ? [] : ["-c", #"exec /bin/sh "$0" "$@""#])
                                          + [folder.appendingPathComponent("tree.sh").path, folder.path, own]) else { return nil }
    // Nothing of the session this check may itself run in: ZMX_SESSION would name that one.
    let environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ZMX_") }.map { "\($0.key)=\($0.value)" } + Zmx.paneEnvironment
    guard let client = PtyClient.spawn(command.executable, command.arguments, environment: environment, directory: folder.path, cols: 80, rows: 24) else { return nil }
    let deadline = Date().addingTimeInterval(10)
    var found: [String: Int32] = [:]
    while Date() < deadline {
        client.drain(for: 50)
        for file in files { found[file] = pid(file + ".pid", in: folder) }
        if found.count == files.count, Zmx.hasSession(id) { return (id, found, client) }
    }
    Zmx.killNow(id)
    client.finish(waiting: 500)
    endAll(found)
    return nil
}

if CommandLine.arguments.dropFirst().first == "--zmx" {
    let files = ["shell", "job", "stubborn", "stubborn-job", "nohup", "nested", "nested-job", "plain"]
    func ending(_ at: [String: Int32]) -> [Int32] { ["shell", "job", "stubborn", "stubborn-job", "plain"].compactMap { at[$0] } }
    func staying(_ at: [String: Int32]) -> [Int32] { ["nohup", "nested", "nested-job"].compactMap { at[$0] } }
    /// One way of ending a pane's session, over a session of its own.
    func ends(_ way: String, _ end: (UUID) -> Bool) {
        guard let session = startSession(way.replacingOccurrences(of: " ", with: "-"), files: files) else {
            return expect("zmx: \(way): the session started", false)
        }
        let at = session.pids
        expect("zmx: \(way): the session ended", end(session.id) && Zmx.listedSessions(timeout: 5)?.contains(Zmx.sessionName(session.id)) == false)
        expect("zmx: \(way): what the program started is ended", ending(at).allSatisfy { isGone($0, within: 3) }, "\(ending(at).filter(isRunning))")
        expect("zmx: \(way): what was started with nohup, and a zmx with what is under it, are left", staying(at).allSatisfy(isRunning), "gone: \(at.filter { staying(at).contains($0.value) && !isRunning($0.value) }.keys.sorted())")
        session.client.finish(waiting: 2000)
        endAll(at)
        expect("zmx: \(way): the check left nothing of its own running", at.values.allSatisfy { isGone($0) })
    }

    if Zmx.overriddenDirectory == nil || !Zmx.isAvailable {
        expect("zmx: a throwaway VARNICK_ZMX_DIR and a zmx beside the check", false, "run it with make check-tree-zmx")
    } else {
        ends("the kill that waits") { Zmx.killNow($0); return true }
        ends("the confirmed end") { Zmx.endConfirmed($0) == nil }
        ends("the confirmed end of many") { Zmx.endConfirmed(all: [$0]).isEmpty }
        ends("the kill that does not wait") { id in
            Zmx.kill(id)
            let deadline = Date().addingTimeInterval(5)
            while Zmx.hasSession(id), Date() < deadline { usleep(50_000) }
            return !Zmx.hasSession(id)
        }
        // A terminal's session is ended as it always was: zmx ends the program and its group, and what leads a session of its own stays.
        if let session = startSession("terminal", files: files, asTerminal: true) {
            let at = session.pids
            Zmx.killNow(session.id)
            expect("zmx: a terminal: the session ended", Zmx.listedSessions(timeout: 5)?.contains(Zmx.sessionName(session.id)) == false)
            usleep(300_000)
            expect("zmx: a terminal: nothing under its shell is ended by Varnick", (ending(at).filter { $0 != at["plain"] } + staying(at)).allSatisfy(isRunning),
                   "gone: \(at.filter { $0.key != "plain" && !isRunning($0.value) }.keys.sorted())")
            session.client.finish(waiting: 2000)
            endAll(at)
            expect("zmx: a terminal: the check left nothing of its own running", at.values.allSatisfy { isGone($0) })
        } else {
            expect("zmx: a terminal: the session started", false)
        }
        expect("zmx: no session is left in the throwaway folder", Zmx.listedSessions(timeout: 5)?.isEmpty == true)
    }
}

try? FileManager.default.removeItem(at: scratch)
print("check-tree: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
