import Foundation
import VarnickPeer
#if canImport(AppKit)
import AppKit
#endif

// `make check-tree`: what ends with a pane (`SessionTree`, `PaneProcesses`, `ProcessList`; option 01 of `closed-panes-leave-their-processes-running`,
// ADR 0057). First the rule over made-up process tables, then the rule run for real: the check starts a tree of its own processes in a scratch folder,
// under a copy of itself named zmx (a pane's program is zmx's child), ends the program as zmx would and asserts which processes are gone and which
// are left. No Varnick, no zmx, no claude and no network. It signals only processes it started, by the pid each wrote. One `error:` line a failed
// case, exit 1 if there was any. With `--zmx` (`make check-tree-zmx`) it then ends real zmx sessions in a throwaway zmx folder, each way a pane's is ended.
// It covers what ended panes left running as well (`Leftovers`, `LeftoverReading`, `Zmx.leftovers`; option 03 of the same problem): the processes it
// starts name a made-up zmx session in a zmx folder of the check's own, so nothing else on the machine can read as a leftover of it, and the check
// refuses to end a leftover it did not start. `--leftovers` (`make leftovers`) only lists what Varnick would end on this machine, and ends nothing.

// The check's own helpers, which the tree's script runs: a process that leads a process session of its own, as each of Claude Code's commands does,
// one that sets its hangup back to the default before it becomes its command, as Node does to every signal when it starts, one that holds a child, as
// zmx holds a pane's program, and one that only waits. The last two stay this check's own program, whose environment a Mac lets another process
// read: it hides that of the system's own programs (`/bin/sh`, `sleep`), so a tree of those alone has no name to be found by.
if CommandLine.arguments.count > 2, ["--setsid", "--default-hangup"].contains(CommandLine.arguments[1]) {
    if CommandLine.arguments[1] == "--setsid" { _ = setsid() } else { signal(SIGHUP, SIG_DFL) }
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

// MARK: The rule, over a made-up table

func process(_ pid: Int32, under parent: Int32, _ name: String = "node", started: UInt64? = nil, ignoresHangup: Bool = false) -> ProcessFact {
    ProcessFact(pid: pid, parent: parent, started: started ?? UInt64(pid) * 10, name: name, ignoresHangup: ignoresHangup)
}
func pids(_ processes: [ProcessFact]) -> [Int32] { processes.map(\.pid) }

// A made-up table's command lines are the ones given here, never a running process's, and none of its processes is this check unless a case says so.
let commandLines: [Int32: [String]] = [160: ["/bin/zsh", "-c", "source snapshot.sh && eval 'nohup npm run dev' < /dev/null && pwd -P >| cwd"]]
func tableMembers(under root: Int32, among processes: [ProcessFact], own: Int32 = -1) -> [ProcessFact] {
    SessionTree.members(under: root, among: processes, own: own, arguments: { commandLines[$0.pid] ?? [] })
}
func tableLeft(of members: [ProcessFact], among processes: [ProcessFact]) -> [ProcessFact] {
    SessionTree.left(of: members, among: processes, own: -1, arguments: { commandLines[$0.pid] ?? [] })
}
func tableReading(under root: Int32, among processes: [ProcessFact]) -> PaneProcesses {
    PaneProcesses.read(under: root, among: processes, own: -1, arguments: { commandLines[$0.pid] ?? [] })
}

// A Claude pane: zmx's daemon (50) holds claude (100), whose kernel name is its version. Its commands' shells (101, 110) each lead a process session.
let table: [ProcessFact] = [
    process(0, under: 0, "kernel_task"),
    process(1, under: 0, "launchd"),
    process(50, under: 1, "zmx"),
    process(100, under: 50, "2.1.322"),
    process(101, under: 100, "zsh"),
    process(102, under: 101, "node"),
    process(103, under: 102, "esbuild"),
    process(110, under: 100, "zsh"),
    // A zmx session started from inside the pane: the client (120) and, under it, its daemon and that zmx session's program.
    process(120, under: 101, "zmx"),
    process(121, under: 120, "zmx"),
    process(122, under: 121, "cloudflared"),
    // Started with nohup, and what it started.
    process(130, under: 110, "sleep", ignoresHangup: true),
    process(131, under: 130, "python3"),
    // `nohup npm run dev`: Node set its hangup back, and what still says nohup is the command line of the shell that ran it (160).
    process(160, under: 100, "zsh"),
    process(161, under: 160, "node"),
    process(162, under: 161, "node"),
    // Nothing of the pane's: a daemon first started from it long ago, and another pane with a command of its own.
    process(200, under: 1, "keyboxd"),
    process(201, under: 200, "node"),
    process(51, under: 1, "zmx"),
    process(300, under: 51, "2.1.322"),
    process(301, under: 300, "zsh"),
]

let members = tableMembers(under: 100, among: table)
expect("everything under the program ends with the pane, at any depth", Set(pids(members)) == [101, 102, 103, 110], "\(pids(members))")
expect("parents come before their children", pids(members) == [101, 110, 102, 103], "\(pids(members))")
expect("the program itself is zmx's to end", !pids(members).contains(100))
expect("a zmx process started in the pane stays, with the zmx session under it", Set(pids(members)).isDisjoint(with: [120, 121, 122]))
expect("a process that ignores hangup stays, with what it started", Set(pids(members)).isDisjoint(with: [130, 131]))
expect("what a command line that says nohup started stays, with the shell that ran it, though nothing there ignores hangup", Set(pids(members)).isDisjoint(with: [160, 161, 162]))
expect("a daemon that left the tree is not the pane's", Set(pids(members)).isDisjoint(with: [200, 201]))
expect("another pane's processes are not this pane's", Set(pids(members)).isDisjoint(with: [300, 301]))
expect("a pane with nothing under its program has no members", tableMembers(under: 300, among: table.filter { $0.pid != 301 }).isEmpty)
expect("a pid that is not in the table has no members", tableMembers(under: 999, among: table).isEmpty)
expect("the kernel's own entry, its own parent, is walked once", pids(tableMembers(under: 0, among: [process(0, under: 0), process(1, under: 0), process(2, under: 1)])) == [1, 2])
expect("two processes that name each other as parent end the walk", pids(tableMembers(under: 7, among: [process(7, under: 8), process(8, under: 7)])) == [8])

// A Varnick built and run from a Claude pane: the command's shell (101), make (102), Varnick (103) with a helper of its own (104), and another job of make's (105).
let built = [process(50, under: 1, "zmx"), process(100, under: 50, "2.1.322"), process(101, under: 100, "zsh"), process(102, under: 101, "make"),
             process(103, under: 102, "Varnick"), process(104, under: 103, "git"), process(105, under: 102, "swift-build")]
expect("the process that asks does not end itself, what it is under or what is under it, and the rest of the tree ends", pids(tableMembers(under: 100, among: built, own: 103)) == [105])
expect("asked from outside the tree, all of it ends", pids(tableMembers(under: 100, among: built, own: 999)) == [101, 102, 103, 105, 104])

expect("nohup as a command says nohup", SessionTree.saysNohup(["nohup", "node", "server.js"]) && SessionTree.saysNohup(["/usr/bin/nohup", "sleep", "1"]))
expect("the shell Claude Code runs a command in says it, in the command's text", SessionTree.saysNohup(commandLines[160]!))
expect("a command that runs nohup for another says it", SessionTree.saysNohup(["timeout", "60", "nohup", "node", "x.js"]) && SessionTree.saysNohup(["sh", "-c", "(nohup\tnode x.js)&"]))
expect("nohup's output file is not the word", !SessionTree.saysNohup(["tail", "-f", "nohup.out"]))
expect("a longer word that holds it is not the word", !SessionTree.saysNohup(["node", "nohupper.js"]) && !SessionTree.saysNohup(["./run-nohup"]) && !SessionTree.saysNohup(["x_nohup"]))
expect("a command line without it, or none, does not say it", !SessionTree.saysNohup(["/bin/zsh", "-c", "npm run dev"]) && !SessionTree.saysNohup([]))

// How many arguments, the path of the file with its padding, the arguments, then the environment.
var kernel: [UInt8] = [3, 0, 0, 0]
kernel += Array("/bin/zsh\0\0\0\0zsh\0-c\0nohup npm run dev\0PATH=/bin\0ZMX_SESSION=work\0\0executable_path=/bin/zsh\0".utf8)
expect("the same bytes read as the environment, up to its end", ProcessList.environment(kernel: kernel) == ["PATH=/bin", "ZMX_SESSION=work"], "\(ProcessList.environment(kernel: kernel))")
expect("bytes cut inside the arguments read as no environment", ProcessList.environment(kernel: Array(kernel.prefix(22))).isEmpty)
expect("a Mac's kernel bytes read as the arguments, without the path before them or the environment after", ProcessList.arguments(kernel: kernel) == ["zsh", "-c", "nohup npm run dev"], "\(ProcessList.arguments(kernel: kernel))")
expect("cut bytes read as what is there, and too few as nothing", ProcessList.arguments(kernel: Array(kernel.prefix(22))) == ["zsh", "-c"] && ProcessList.arguments(kernel: [3, 0, 0]).isEmpty, "\(ProcessList.arguments(kernel: Array(kernel.prefix(22))))")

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
expect("the reading of a program has its members", pids(tableReading(under: 100, among: table).members) == [101, 110, 102, 103])
expect("the reading of a pid that is not a program is empty", tableReading(under: 200, among: table).members.isEmpty)
expect("several panes' readings join into one", pids(PaneProcesses.joined([tableReading(under: 100, among: table), tableReading(under: 300, among: table)]).members) == [101, 110, 102, 103, 301])

// A later reading, after zmx ended the program: its children are launchd's now.
func after(_ change: (ProcessFact) -> ProcessFact?) -> [ProcessFact] {
    table.filter { $0.pid != 100 }.compactMap { $0.parent == 100 ? process($0.pid, under: 1, $0.name) : $0 }.compactMap(change)
}
expect("with the program gone, every member still running is left", pids(tableLeft(of: members, among: after { $0 })) == [101, 102, 103, 110], "\(pids(tableLeft(of: members, among: after { $0 })))")
expect("a member that has ended is not left, and what it started still is",
       pids(tableLeft(of: members, among: after { $0.pid == 102 ? nil : $0.pid == 103 ? process(103, under: 1, "esbuild") : $0 })) == [101, 110, 103])
expect("a pid the system gave to another process is not left, nor what is under it",
       pids(tableLeft(of: members, among: after { $0.pid == 110 ? process(110, under: 1, "Finder", started: 9_999) : $0 } + [process(111, under: 110)])) == [101, 102, 103])
expect("what a member started since the first reading is left with it",
       pids(tableLeft(of: members, among: after { $0 } + [process(140, under: 103, "workerd"), process(141, under: 140)])) == [101, 102, 103, 140, 141, 110])
expect("a zmx or a nohup started since stays",
       pids(tableLeft(of: members, among: after { $0 } + [process(150, under: 110, "zmx"), process(151, under: 150), process(152, under: 110, "sleep", ignoresHangup: true)])) == [101, 102, 103, 110])
expect("a member is left once, though its parent is a member too", Set(pids(tableLeft(of: members, among: after { $0 }))).count == 4)
expect("nothing is left of no members", tableLeft(of: [], among: table).isEmpty)
expect("nothing is left when all have ended", tableLeft(of: members, among: table.filter { $0.pid < 100 }).isEmpty)

// MARK: What ended panes left running, over a made-up table

let paneA = Zmx.sessionName(UUID()), paneB = Zmx.sessionName(UUID()), paneD = Zmx.sessionName(UUID()), paneE = Zmx.sessionName(UUID())
let claudeEnvironment = ["HOME=/home/someone", "ZMX_DIR=/tmp/zmx-here", "ZMX_NO_DETACH_KEY=1", "VARNICK_SESSION_FILE=/x/session", "ZMX_SESSION=" + paneA]
expect("a Claude pane's process reads with its pane's zmx session", Leftovers.session(in: claudeEnvironment, directory: "/tmp/zmx-here") == paneA)
expect("an app pane's process does too", Leftovers.session(in: ["ZMX_SESSION=" + paneA, "VARNICK_APP_DATA=/x/data", "ZMX_DIR=/tmp/zmx-here"], directory: "/tmp/zmx-here") == paneA)
expect("a terminal pane's process reads with none: it is given neither variable", Leftovers.session(in: ["ZMX_SESSION=" + paneA, "ZMX_DIR=/tmp/zmx-here", "VARNICK_PANE_ID=x"], directory: "/tmp/zmx-here") == nil)
expect("a pane of another zmx folder reads with none", Leftovers.session(in: claudeEnvironment, directory: "/tmp/zmx-check") == nil)
expect("a process that names no zmx folder reads with none", Leftovers.session(in: claudeEnvironment.filter { !$0.hasPrefix("ZMX_DIR=") }, directory: "/tmp/zmx-here") == nil)
expect("a zmx session that is not a pane's reads with none", ["varnick-phone-page", "varnick-watch-" + UUID().uuidString.lowercased(), "work"].allSatisfy { name in
    Leftovers.session(in: claudeEnvironment.dropLast() + ["ZMX_SESSION=" + name], directory: "/tmp/zmx-here") == nil
})
expect("an environment that can't be read reads with none", Leftovers.session(in: [], directory: "/tmp/zmx-here") == nil)

// Pane A runs: zmx (50) holds its program (100). Pane B ended, and D is one zmx lists though its program is not in the table. E is an app's
// pane that runs and that no listing names: its program is the system's shell, which reads with no name on a Mac, and all that says it runs
// is the command line of its zmx daemon (60).
let left: [ProcessFact] = [
    process(1, under: 0, "launchd"),
    process(50, under: 1, "zmx"),
    process(100, under: 50, "2.1.322"),
    process(101, under: 100, "zsh"),
    process(110, under: 1, "node"),                       // A's, detached
    process(200, under: 1, "zsh"),                        // B's: a command's shell, a server and what it started
    process(201, under: 200, "node"),
    process(202, under: 201, "esbuild"),
    process(210, under: 1, "python3", ignoresHangup: true), // B's, started with nohup
    process(211, under: 210, "python3"),
    process(220, under: 1, "zsh"),                        // B's: its command line says nohup
    process(221, under: 220, "node"),
    process(230, under: 1, "zmx"),                        // B's: a zmx session started there, with its daemon and that one's program
    process(231, under: 230, "zmx"),
    process(232, under: 231, "cloudflared"),
    process(240, under: 1, "tmux"),                       // B's: a tmux server first started there, and a window's shell
    process(241, under: 240, "zsh"),
    process(250, under: 1, "npm"),                        // B's: what launched an app the user sees, the app, and its helper
    process(251, under: 250, "Electron"),
    process(252, under: 251, "Electron Helper"),
    process(260, under: 1, "make"),                       // B's: the Varnick that asks was built and run there
    process(261, under: 260, "Varnick"),
    process(262, under: 261, "git"),
    process(300, under: 1, "ruby"),                       // a terminal pane's, kept past its shell: no name is read for it
    process(400, under: 1, "node"),                       // D's, detached
    process(500, under: 77, "node"),                      // B's, under a process that is not this account's
    process(60, under: 1, "zmx"),                         // E's daemon, its program (no name is read for it) and the app's server
    process(600, under: 60, "zsh"),
    process(601, under: 600, "bun"),
    process(610, under: 1, "bun"),                        // E's, detached
]
let named: [Int32: String] = [100: paneA, 101: paneA, 110: paneA, 400: paneD, 232: "tunnel", 601: paneE, 610: paneE]
    .merging(Dictionary(uniqueKeysWithValues: [200, 201, 210, 211, 220, 221, 230, 231, 240, 241, 250, 251, 252, 260, 261, 262, 500].map { ($0, paneB) })) { first, _ in first }
let leftLines: [Int32: [String]] = [220: ["/bin/zsh", "-c", "eval 'nohup npm start'"], 60: ["zmx", "attach", "--labels", "varnick=1", paneE, "/bin/zsh", "-c", "bun server.ts | tee log"]]
func leftovers(among processes: [ProcessFact] = left, sessions: [Int32: String] = named, listed: Set<String> = [paneD], own: Int32 = 261, shown: Set<Int32> = [251],
               lines: [Int32: [String]] = leftLines) -> [Int32] {
    pids(Leftovers.members(among: processes, sessions: sessions, listed: listed, own: own, arguments: { lines[$0.pid] ?? [] }, shown: { shown.contains($0.pid) }))
}
expect("what an ended pane left running ends, with what is under it though that reads with no name; the rest stays", leftovers() == [200, 201, 202, 500], "\(leftovers())")
expect("a pane whose program zmx holds is running, though the listing does not name it", !leftovers().contains(110))
expect("with its program gone and no listing naming it, that pane's leftover ends too", leftovers(among: left.filter { ![100, 101].contains($0.pid) }).contains(110))
expect("a pane the listing names has no leftovers, with or without its program", !leftovers().contains(400) && leftovers(listed: [paneB, paneD]).isEmpty)
expect("a pane no listing names, whose program reads with no name, is running by its zmx daemon's command line: nothing of it ends", Set(leftovers()).isDisjoint(with: [600, 601, 610]))
expect("with no zmx process naming it, what that pane left outside its tree ends, and what zmx still holds does not", leftovers(lines: leftLines.filter { $0.key != 60 }) == [200, 201, 202, 500, 610], "\(leftovers(lines: leftLines.filter { $0.key != 60 }))")
expect("a zmx process that holds nothing keeps no zmx session running: a client, or a daemon that outlived its program", leftovers(among: left.filter { ![600, 601].contains($0.pid) }).contains(610))
expect("what was started with nohup stays by either sign, with what is under it", Set(leftovers()).isDisjoint(with: [210, 211, 220, 221]))
expect("a zmx or tmux first started in the pane stays, with what is under it", Set(leftovers()).isDisjoint(with: [230, 231, 232, 240, 241]))
expect("a tmux server under its Linux name stays too", !leftovers(among: left.map { $0.pid == 240 ? process(240, under: 1, "tmux: server") : $0 }).contains(241))
expect("a tree that holds an app the user sees is left whole", Set(leftovers()).isDisjoint(with: [250, 251, 252]))
expect("the same tree ends when nothing in it is shown", leftovers(shown: []) == [200, 201, 202, 250, 251, 252, 500], "\(leftovers(shown: []))")
expect("the tree that holds the process that asks is left whole", Set(leftovers()).isDisjoint(with: [260, 261, 262]))
expect("asked from elsewhere, that tree ends", Set(leftovers(own: 999)).isSuperset(of: [260, 261, 262]))
expect("a process with no name is never a leftover by itself", !leftovers().contains(300))
expect("no names, no leftovers", leftovers(sessions: [:]).isEmpty)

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
/// Node, when this machine has one on its PATH: the program whose `nohup` the hangup does not show.
let node = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/node" }.first { FileManager.default.isExecutableFile(atPath: $0) }
if node == nil { print("check-tree: no node on the PATH, so the cases of a real node under nohup were not run") }
/// The pid files of the tree's script, by what becomes of each when the pane ends.
let endingFiles = ["shell", "job", "stubborn", "stubborn-job", "plain", "hidden-shell", "hidden"]
let stayingFiles = ["nohup", "nested", "nested-job", "reset-shell", "reset"] + (node == nil ? [] : ["node-shell", "node"])
/// Three commands that left the tree as they started, as one a Claude session put in the background inside one call does. The first ends once its
/// pane has ended and the second, started with nohup, stays. The third is one of the system's own programs: a Mac hides its environment, so it is
/// not found there and stays; Linux shows it, and it ends. A Mac with System Integrity Protection off (a CI runner) shows it too, so this machine is
/// asked: a `/bin/sleep` started with a variable, read back as `Leftovers` reads one.
let leftFiles = ["detached"]
let keptLeftFiles = ["detached-nohup"]
let systemLeftFile = "detached-system"
let systemEnvironmentReads: Bool = {
    #if canImport(Darwin)
    let probe = Process()
    probe.executableURL = URL(fileURLWithPath: "/bin/sleep")
    probe.arguments = ["30"]
    probe.environment = ["VARNICK_TREE_PROBE": "1"]
    guard (try? probe.run()) != nil else { return false }
    defer { probe.terminate(); probe.waitUntilExit() }
    return ProcessList.environment(of: probe.processIdentifier).contains("VARNICK_TREE_PROBE=1")
    #else
    true
    #endif
}()
let treeFiles = endingFiles + stayingFiles + leftFiles + keptLeftFiles + [systemLeftFile]
/// Waits until each process the script started through `nohup` or a helper of the check's has become its command: until then its command
/// line is still the one that started it, which says nohup.
func settle(_ pids: [String: Int32]) {
    let deadline = Date().addingTimeInterval(5)
    while Date() < deadline {
        let unsettled = ["nohup", "reset", "hidden", "node", "detached-nohup"].compactMap { pids[$0] }.map { ProcessList.arguments(of: $0) }
            .contains { $0.isEmpty || SessionTree.saysNohup($0) || $0.contains("--default-hangup") || $0.contains("--setsid") }
        if !unsettled { return }
        usleep(20_000)
    }
}
/// Whether `pid` is gone within `seconds`: an ended process is listed until its parent has taken its status.
func isGone(_ pid: Int32, within seconds: TimeInterval = 1) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while isRunning(pid) {
        guard Date() < deadline else { return false }
        usleep(20_000)
    }
    return true
}

/// Starts `script` as a pane's program would hang: under a copy of this check named zmx, with what a Claude pane's environment says of its
/// pane: a made-up zmx session, in the scratch folder as its zmx folder. The program is this check holding the script's shell (`script`), as
/// claude holds its commands, so its environment reads on a Mac. Returns the pids the script wrote, by file, once all of `files` are there,
/// and that name; nil when they never were.
func startTree(_ name: String, script: String, files: [String]) -> (folder: URL, pids: [String: Int32], session: String)? {
    let folder = scratch.appendingPathComponent(name)
    let session = Zmx.sessionName(UUID())
    guard let own = Bundle.main.executablePath,
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
          (try? FileManager.default.copyItem(atPath: own, toPath: folder.appendingPathComponent("zmx").path)) != nil,
          (try? Data(script.utf8).write(to: folder.appendingPathComponent("tree.sh"))) != nil else { return nil }
    let holder = Process()
    holder.executableURL = folder.appendingPathComponent("zmx")
    holder.arguments = ["--hold", folder.appendingPathComponent("program.pid").path, own, "--hold", folder.appendingPathComponent("script.pid").path,
                        "/bin/sh", folder.appendingPathComponent("tree.sh").path, folder.path, own, node ?? ""]
    // Nothing of the pane this check may itself run in: its names would make the check's processes that pane's.
    holder.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ZMX_") && !$0.key.hasPrefix("VARNICK_") }
        .merging(["ZMX_SESSION": session, "ZMX_DIR": scratch.path, "VARNICK_SESSION_FILE": folder.appendingPathComponent("session").path]) { _, new in new }
    holder.standardOutput = FileHandle.nullDevice
    holder.standardError = FileHandle.nullDevice
    guard (try? holder.run()) != nil else { return nil }
    let deadline = Date().addingTimeInterval(10)
    var found: [String: Int32] = ["holder": holder.processIdentifier]
    while Date() < deadline {
        for file in files + ["program", "script"] { found[file] = pid(file + ".pid", in: folder) }
        if found.count == files.count + 3 {
            settle(found)
            return (folder, found, session)
        }
        usleep(50_000)
    }
    endAll(found)
    return nil
}

/// Ends, by exact pid, whatever of a tree the check left running.
func endAll(_ pids: [String: Int32]) {
    for pid in pids.values where isRunning(pid) { kill(pid, SIGKILL) }
}

// Each command leads a process session of its own with no terminal, as Claude Code's do, so nothing of a hangup would reach it, nor zmx's own
// end of the program's process group (which is why `plain`, in the program's group, is never left by zmx itself). The nested zmx names its own
// zmx session to what it holds, as zmx does. Three of them start a
// program that sets its hangup back under nohup: from a command line (`reset`, and `node` where there is one), which the shell that ran it
// still says, and from inside a script file (`hidden`), which nothing says.
let treeScript = """
cd "$1" || exit 1
"$2" --setsid /bin/sh -c 'echo $$ > shell.pid; sleep 600 & echo $! > job.pid; wait' &
"$2" --setsid /bin/sh -c 'trap "" TERM; echo $$ > stubborn.pid; sleep 601 & echo $! > stubborn-job.pid; wait' &
"$2" --setsid /usr/bin/nohup sleep 602 > /dev/null 2>&1 &
echo $! > nohup.pid
ZMX_SESSION=nested "$2" --setsid ./zmx --hold "$1/nested-job.pid" /bin/sleep 603 &
echo $! > nested.pid
"$2" --setsid /bin/sh -c 'echo $$ > reset-shell.pid; nohup "$0" --default-hangup /bin/sleep 605 > /dev/null 2>&1 & echo $! > reset.pid; wait' "$2" &
printf '%s\\n' 'echo $$ > hidden-shell.pid; nohup "$1" --default-hangup /bin/sleep 606 > /dev/null 2>&1 & echo $! > hidden.pid; wait' > hidden.sh
"$2" --setsid /bin/sh hidden.sh "$2" &
if [ -n "$3" ]; then
  "$2" --setsid /bin/sh -c 'echo $$ > node-shell.pid; nohup "$0" -e "setInterval(function () {}, 1000)" > /dev/null 2>&1 & echo $! > node.pid; wait' "$3" &
fi
"$2" --setsid /bin/sh -c '"$0" --idle 607 & echo $! > detached.pid' "$2"
"$2" --setsid /bin/sh -c 'nohup "$0" --idle 608 > /dev/null 2>&1 & echo $! > detached-nohup.pid' "$2"
"$2" --setsid /bin/sh -c 'sleep 609 & echo $! > detached-system.pid'
sleep 604 &
echo $! > plain.pid
wait
"""

expect("real: a process's command line reads whole", ProcessList.arguments(of: getpid()) == CommandLine.arguments, "\(ProcessList.arguments(of: getpid()))")

if let tree = startTree("pane", script: treeScript, files: treeFiles) {
    let at = tree.pids
    let ending = Set((endingFiles + ["script"]).map { at[$0]! })
    let staying = Set(stayingFiles.map { at[$0]! })
    let facts = ProcessList.read()
    expect("real: the reader lists every process of the tree", (ending.union(staying).union([at["program"]!, at["holder"]!])).isSubset(of: Set(facts.map(\.pid))))
    expect("real: the copy named zmx reads as zmx", facts.first { $0.pid == at["holder"]! }?.name == "zmx", "\(String(describing: facts.first { $0.pid == at["holder"]! }?.name))")
    expect("real: nohup reads as ignoring hangup, and a plain command as not", facts.first { $0.pid == at["nohup"]! }?.ignoresHangup == true && facts.first { $0.pid == at["plain"]! }?.ignoresHangup == false)
    expect("real: a program that set its hangup back under nohup reads as not ignoring it", ["reset", "hidden"].allSatisfy { file in facts.first { $0.pid == at[file]! }?.ignoresHangup == false })
    expect("real: the shell that ran nohup on its command line still says so, and the one that ran a script file does not",
           SessionTree.saysNohup(ProcessList.arguments(of: at["reset-shell"]!)) && !SessionTree.saysNohup(ProcessList.arguments(of: at["hidden-shell"]!)))
    expect("real: a process reads with its parent", facts.first { $0.pid == at["job"]! }?.parent == at["shell"]! && facts.first { $0.pid == at["shell"]! }?.parent == at["script"]! && facts.first { $0.pid == at["script"]! }?.parent == at["program"]!)

    let processes = PaneProcesses.read(under: at["program"]!)
    expect("real: the members are the commands and what they started", Set(processes.members.map(\.pid)) == ending, "\(processes.members)")
    expect("real: a pid zmx does not hold reads as no pane's program", PaneProcesses.read(under: at["shell"]!).members.isEmpty)

    let before = LeftoverReading.read(directory: scratch.path)
    expect("real: a process reads with the zmx session its environment names, one that left the tree too",
           ["holder", "program", "detached", "detached-nohup"].allSatisfy { before.sessions[at[$0]!] == tree.session }, "not named: \(at.filter { before.sessions[$0.value] == nil }.keys.sorted())")
    expect("real: one of the system's own programs reads with its name where the system shows its environment, which a Mac does not",
           [at["shell"]!, at["job"]!, at[systemLeftFile]!].allSatisfy { (before.sessions[$0] == tree.session) == systemEnvironmentReads })
    expect("real: every process named for the scratch folder is one the check started", Set(before.sessions.keys).isSubset(of: Set(at.values)))
    expect("real: read for another zmx folder, no process on this machine has a name", LeftoverReading.read(directory: scratch.path + "-other").sessions.isEmpty)
    expect("real: while zmx holds the pane's program nothing is a leftover, whatever a listing says", before.members(listed: [], shown: { _ in false }).members.isEmpty)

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
    expect("real: what a command line started with nohup is left running, with its shell, though the program set its hangup back", isRunning(at["reset-shell"]!) && isRunning(at["reset"]!))
    if node != nil {
        expect("real: a node started with nohup on a command line is left running, with its shell", isRunning(at["node-shell"]!) && isRunning(at["node"]!))
    }
    expect("real: the known limit: a nohup inside a script file, in front of a program that set its hangup back, is ended", isGone(at["hidden-shell"]!) && isGone(at["hidden"]!))

    expect("real: what had left the tree is not the tree's to end", (leftFiles + keptLeftFiles + [systemLeftFile]).allSatisfy { isRunning(at[$0]!) })
    let after = LeftoverReading.read(directory: scratch.path)
    expect("real: a pane zmx still lists has no leftovers", after.members(listed: [tree.session], shown: { _ in false }).members.isEmpty)
    expect("real: a tree that holds an app the user sees is left whole", !after.members(listed: [], shown: { $0 == at["detached"]! }).members.contains { $0.pid == at["detached"]! })
    let leftovers = after.members(listed: [], shown: { _ in false })
    expect("real: once its zmx session is gone, what the pane left running is the command that left its tree, and nothing started with nohup or under a zmx",
           Set(leftovers.members.map(\.pid)) == Set([at["detached"]!] + (systemEnvironmentReads ? [at[systemLeftFile]!] : [])), "\(leftovers.members)")
    // Never a process the check did not start: nothing is signalled then.
    if Set(leftovers.members.map(\.pid)).isSubset(of: Set(at.values)) {
        leftovers.end()
        expect("real: the leftover is ended", isGone(at["detached"]!))
        expect("real: a leftover started with nohup is left running", isRunning(at["detached-nohup"]!))
        expect("real: one of the system's own programs is ended only where its environment reads", isRunning(at[systemLeftFile]!) != systemEnvironmentReads)
    } else {
        expect("real: only the check's own processes are leftovers of its folder", false, "\(leftovers.members)")
    }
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

/// A pane's zmx session in the throwaway zmx folder, its program the tree's script: run by `sh -c` as a Claude or an app pane's is, or, for a
/// terminal's shape, by a shell given no script of its own. Returns the pane's id, the pids the script wrote and the client, once zmx lists
/// the zmx session and all of `files` are there; nil when that never came.
func startSession(_ name: String, files: [String], asTerminal: Bool = false) -> (id: UUID, pids: [String: Int32], client: PtyClient)? {
    let folder = scratch.appendingPathComponent(name)
    let id = UUID()
    guard let own = Bundle.main.executablePath,
          (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
          (try? FileManager.default.copyItem(atPath: own, toPath: folder.appendingPathComponent("zmx").path)) != nil,
          (try? Data(treeScript.utf8).write(to: folder.appendingPathComponent("tree.sh"))) != nil,
          let command = Zmx.attachCommand(id, running: "/bin/sh", (asTerminal ? [] : ["-c", #"exec /bin/sh "$0" "$@""#])
                                          + [folder.appendingPathComponent("tree.sh").path, folder.path, own, node ?? ""]) else { return nil }
    // Nothing of the pane this check may itself run in: ZMX_SESSION would name that one. A Claude pane's file variable, or none for a terminal's.
    let environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("ZMX_") && !$0.key.hasPrefix("VARNICK_") }.map { "\($0.key)=\($0.value)" }
        + Zmx.paneEnvironment + (asTerminal ? [] : ["VARNICK_SESSION_FILE=" + folder.appendingPathComponent("session").path])
    guard let client = PtyClient.spawn(command.executable, command.arguments, environment: environment, directory: folder.path, cols: 80, rows: 24) else { return nil }
    let deadline = Date().addingTimeInterval(10)
    var found: [String: Int32] = [:]
    while Date() < deadline {
        client.drain(for: 50)
        for file in files { found[file] = pid(file + ".pid", in: folder) }
        if found.count == files.count, Zmx.hasSession(id) {
            settle(found)
            return (id, found, client)
        }
    }
    Zmx.killNow(id)
    client.finish(waiting: 500)
    endAll(found)
    return nil
}

if CommandLine.arguments.dropFirst().first == "--zmx" {
    let files = treeFiles
    func ending(_ at: [String: Int32]) -> [Int32] { (endingFiles + leftFiles + (systemEnvironmentReads ? [systemLeftFile] : [])).compactMap { at[$0] } }
    func staying(_ at: [String: Int32]) -> [Int32] { (stayingFiles + keptLeftFiles + (systemEnvironmentReads ? [] : [systemLeftFile])).compactMap { at[$0] } }
    /// One way of ending a pane's zmx session, over a zmx session started for it.
    func ends(_ way: String, _ end: (UUID) -> Bool) {
        guard let session = startSession(way.replacingOccurrences(of: " ", with: "-"), files: files) else {
            return expect("zmx: \(way): the zmx session started", false)
        }
        let at = session.pids
        expect("zmx: \(way): the zmx session ended", end(session.id) && Zmx.listedSessions(timeout: 5)?.contains(Zmx.sessionName(session.id)) == false)
        expect("zmx: \(way): what the program started is ended, what left its tree too", ending(at).allSatisfy { isGone($0, within: 3) }, "\(ending(at).filter(isRunning))")
        expect("zmx: \(way): what was started with nohup (a node too, where there is one), and a zmx with what is under it, are left", staying(at).allSatisfy(isRunning), "gone: \(at.filter { staying(at).contains($0.value) && !isRunning($0.value) }.keys.sorted())")
        session.client.finish(waiting: 2000)
        endAll(at)
        expect("zmx: \(way): the check left nothing of its own running", at.values.allSatisfy { isGone($0) })
    }

    if Zmx.overriddenDirectory == nil || !Zmx.isAvailable {
        expect("zmx: a throwaway VARNICK_ZMX_DIR and a zmx beside the check", false, "run it with make check-tree-zmx")
    } else if Zmx.leftovers(shown: { _ in false })?.members.isEmpty != true {
        // Read before the check starts or ends anything: what the user's own panes left running names the user's zmx folder, never this one.
        expect("zmx: nothing on this machine reads as a leftover of the throwaway folder", false, "\(String(describing: Zmx.leftovers(shown: { _ in false })?.members)); nothing was started or ended")
    } else {
        expect("zmx: nothing on this machine reads as a leftover of the throwaway folder", true)
        // As the Mac app does at launch: without it no leftover is ended.
        Zmx.showsAsApp = { _ in false }
        ends("the kill that waits") { Zmx.killNow($0); return true }
        ends("the confirmed end") { Zmx.endConfirmed($0) == nil }
        ends("the confirmed end of many") { Zmx.endConfirmed(all: [$0]).isEmpty }
        ends("the kill that does not wait") { id in
            Zmx.kill(id)
            let deadline = Date().addingTimeInterval(5)
            while Zmx.hasSession(id), Date() < deadline { usleep(50_000) }
            return !Zmx.hasSession(id)
        }
        // Two panes, each with a command that left its tree: ending one ends its leftover and nothing of the other's.
        if let ended = startSession("ended", files: files) {
            if let live = startSession("live", files: files) {
                Zmx.killNow(ended.id)
                expect("zmx: what an ended pane left running is ended", isGone(ended.pids["detached"]!, within: 3))
                expect("zmx: what a live pane's command left running is not, nor anything under its program", (ending(live.pids) + staying(live.pids)).allSatisfy(isRunning),
                       "gone: \(live.pids.filter { !isRunning($0.value) }.keys.sorted())")
                expect("zmx: nothing of a live pane reads as a leftover", Zmx.leftovers(shown: { _ in false })?.members.isEmpty == true)
                Zmx.killNow(live.id)
                expect("zmx: and it is ended once its own pane has ended", isGone(live.pids["detached"]!, within: 3))
                live.client.finish(waiting: 2000)
                endAll(live.pids)
            } else {
                expect("zmx: two panes: the second zmx session started", false)
                Zmx.killNow(ended.id)
            }
            ended.client.finish(waiting: 2000)
            endAll(ended.pids)
            expect("zmx: two panes: the check left nothing of its own running", ended.pids.values.allSatisfy { isGone($0) })
        } else {
            expect("zmx: two panes: the first zmx session started", false)
        }
        // A terminal pane's zmx session is ended as it always was: zmx ends the program and its group, and what leads a process session of its own stays,
        // what left its tree included: no name is read for a terminal pane's processes.
        if let session = startSession("terminal", files: files, asTerminal: true) {
            let at = session.pids
            Zmx.killNow(session.id)
            expect("zmx: a terminal: the zmx session ended", Zmx.listedSessions(timeout: 5)?.contains(Zmx.sessionName(session.id)) == false)
            usleep(300_000)
            expect("zmx: a terminal: nothing under its shell is ended by Varnick", (ending(at).filter { $0 != at["plain"] } + staying(at)).allSatisfy(isRunning),
                   "gone: \(at.filter { $0.key != "plain" && !isRunning($0.value) }.keys.sorted())")
            session.client.finish(waiting: 2000)
            endAll(at)
            expect("zmx: a terminal: the check left nothing of its own running", at.values.allSatisfy { isGone($0) })
        } else {
            expect("zmx: a terminal: the zmx session started", false)
        }
        expect("zmx: no zmx session is left in the throwaway folder", Zmx.listedSessions(timeout: 5)?.isEmpty == true)
    }
}

try? FileManager.default.removeItem(at: scratch)
print("check-tree: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
