import Foundation

// What ends with a pane (option 01 of `closed-panes-leave-their-processes-running`, ADR 0057): the processes still under the pane's program
// when its zmx session is ended. `SessionTree` is the rule, pure over plain facts and the command lines it is handed a reader for, so
// `make check-tree` runs it over a table of cases; `ProcessList` reads the facts and `PaneProcesses` signals, and the same check runs
// those on a tree of its own processes.

/// One process of this account as `ProcessList.read` gives it.
public struct ProcessFact: Equatable, Sendable {
    public let pid: Int32
    public let parent: Int32
    /// When it started, as the kernel counts it. With the pid it names one process: the system reuses pids.
    public let started: UInt64
    /// The kernel's name for it, from the file it runs (cut to 15 or 16 bytes).
    public let name: String
    /// It ignores a hangup, which is what `nohup` sets. A program that sets its signals back as it starts (Node does) loses it:
    /// `SessionTree.saysNohup` is the other sign.
    public let ignoresHangup: Bool

    public init(pid: Int32, parent: Int32, started: UInt64, name: String, ignoresHangup: Bool = false) {
        self.pid = pid
        self.parent = parent
        self.started = started
        self.name = name
        self.ignoresHangup = ignoresHangup
    }
}

public enum SessionTree {
    /// A zmx process, Varnick's copy or the user's own. One started from inside a pane is a zmx session of its own.
    static let zmxName = "zmx"

    /// Whether a process of this kernel name keeps sessions of its own, made to outlive what started them: zmx, tmux (its server
    /// names itself `tmux: server` on Linux) and screen. One started from inside a pane stays, with everything under it. A tmux or
    /// screen server leaves the pane's tree as it starts, so the names matter to what an ended pane left running (`Leftovers`),
    /// which would otherwise end every window of a tmux first started from a Claude pane.
    static func keepsSessions(_ name: String) -> Bool {
        name == zmxName || name == "tmux" || name.hasPrefix("tmux:") || name == "screen"
    }

    /// Whether a command line holds the word `nohup`: the sign of it that is left when the hangup is not ignored. Node sets every
    /// signal back to its default as it starts, so nothing under `nohup node …` or `nohup npm run dev` ignores a hangup. What still
    /// says it is the command line of the process that ran the `nohup` and waits on it: the shell Claude Code runs each command in,
    /// which holds the command's text as an argument, or a `timeout 60 nohup …`. Read as a word of any argument, with no shell
    /// grammar, so a command that only mentions it (`echo nohup`) is kept too: keeping too much is the lesser mistake. `nohup.out`
    /// is not the word. A `nohup` inside a script file, in front of a program that sets its signals back, leaves nothing to read.
    public static func saysNohup(_ arguments: [String]) -> Bool {
        func inWord(_ character: Character?) -> Bool { character.map { $0.isLetter || $0.isNumber || "_-.".contains($0) } ?? false }
        return arguments.contains { argument in
            var from = argument.startIndex
            while let found = argument.range(of: "nohup", range: from..<argument.endIndex) {
                let before = found.lowerBound > argument.startIndex ? argument[argument.index(before: found.lowerBound)] : nil
                let after = found.upperBound < argument.endIndex ? argument[found.upperBound] : nil
                if !inWord(before), !inWord(after) { return true }
                from = found.upperBound
            }
            return false
        }
    }

    /// Whether a pane's command, as zmx lists it, runs a script: `<shell> -l -i -c …`, which is how a Claude pane and an app pane
    /// start. Only those have their processes ended with them. A terminal pane is a person's own shell with no script (`<shell> -l`):
    /// closing it hangs up its jobs as closing any terminal does, and what the person kept past it (`disown`, `setsid`, a shell told
    /// not to hang up its jobs) is theirs to keep. A command that can't be read counts as a terminal's.
    public static func runsScript(_ command: String?) -> Bool {
        guard let words = command?.split(separator: " ").dropFirst() else { return false }
        return words.prefix { $0.hasPrefix("-") }.contains("-c")
    }

    /// Whether `root` is a pane's program: a process whose parent is zmx, which is how zmx holds one. A pid that zmx listed and the
    /// system has since given to another process fails this, so that process's tree is never taken for a pane's.
    public static func isProgram(_ root: Int32, among processes: [ProcessFact]) -> Bool {
        guard let program = processes.first(where: { $0.pid == root }) else { return false }
        return processes.contains { $0.pid == program.parent && $0.name == zmxName }
    }

    /// The processes that end with the pane whose program is `root`: everything under it at any depth, whatever its process group or
    /// process session, and never `root` itself, which zmx ends. Three kinds stay, each with everything under it: a zmx, tmux or
    /// screen process (`keepsSessions`), which is a session of its own kind; a process that ignores hangup or whose command line says `nohup` (`arguments` reads one's, and only
    /// those of processes under `root` are asked for), which was asked to outlive its terminal; and `own`, the process that is
    /// asking: a Varnick built and run from a Claude pane does not end itself with that pane. A process `own` is itself under is
    /// not ended either, though the rest of what is under it is. Parents come before children.
    public static func members(under root: Int32, among processes: [ProcessFact], own: Int32 = getpid(),
                               arguments: (ProcessFact) -> [String] = { ProcessList.arguments(of: $0.pid) }) -> [ProcessFact] {
        let children = Dictionary(grouping: processes.filter { $0.pid != $0.parent }, by: \.parent)
        let parents = Dictionary(processes.map { ($0.pid, $0.parent) }, uniquingKeysWith: { first, _ in first })
        var above: Set<Int32> = []
        var next = parents[own]
        while let pid = next, above.insert(pid).inserted { next = parents[pid] }
        var found: [ProcessFact] = []
        var seen: Set<Int32> = [root]
        var queue = [root]
        while !queue.isEmpty {
            let parent = queue.removeFirst()
            for child in children[parent] ?? [] where !seen.contains(child.pid) {
                seen.insert(child.pid)
                guard child.pid != own, !keepsSessions(child.name), !child.ignoresHangup, !saysNohup(arguments(child)) else { continue }
                if !above.contains(child.pid) { found.append(child) }
                queue.append(child.pid)
            }
        }
        return found
    }

    /// What is left of `members` in a later reading: each one still running (the same pid started at the same time, so never a pid
    /// the system gave to another process) with what it has started since, less what `members(under:)` spares. A member stays one
    /// whatever it has done since: who ends was settled at the first reading.
    public static func left(of members: [ProcessFact], among processes: [ProcessFact], own: Int32 = getpid(),
                            arguments: (ProcessFact) -> [String] = { ProcessList.arguments(of: $0.pid) }) -> [ProcessFact] {
        let running = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var found: [ProcessFact] = []
        var seen: Set<Int32> = []
        for member in members {
            guard let now = running[member.pid], now.started == member.started, !seen.contains(now.pid) else { continue }
            seen.insert(now.pid)
            found.append(now)
            for child in self.members(under: now.pid, among: processes, own: own, arguments: arguments) where !seen.contains(child.pid) {
                seen.insert(child.pid)
                found.append(child)
            }
        }
        return found
    }
}

/// A pane's processes, read before its zmx session is ended and ended after it (`Zmx.kill` and the other ends of a pane's zmx session).
/// Ending it hands the program's children to launchd (or init), and nothing in the process table says whose they were, so the
/// reading has to come first.
public struct PaneProcesses: Sendable {
    public let members: [ProcessFact]

    public static let none = PaneProcesses(members: [])

    /// How long a process has to end at TERM before it is killed: a watch's cleanup gives its command's tree the same second.
    public static let grace: TimeInterval = 1

    /// What is under `root` now. Empty when `root` is not a pane's program (`SessionTree.isProgram`).
    public static func read(under root: Int32, among processes: [ProcessFact] = ProcessList.read(), own: Int32 = getpid(),
                            arguments: (ProcessFact) -> [String] = { ProcessList.arguments(of: $0.pid) }) -> PaneProcesses {
        guard SessionTree.isProgram(root, among: processes) else { return .none }
        return PaneProcesses(members: SessionTree.members(under: root, among: processes, own: own, arguments: arguments))
    }

    /// Several panes' processes ended as one, so many zmx sessions ended together wait one `grace`, not one each.
    public static func joined(_ all: [PaneProcesses]) -> PaneProcesses {
        PaneProcesses(members: all.flatMap(\.members))
    }

    /// Ends every member still running: TERM, then KILL for what is left after `grace`. Each signal goes to a pid read a moment
    /// before, with the start time it was first read with. Only for a pane whose zmx session is known to be gone. It blocks for up to
    /// `grace` when something ignores TERM, and for a few readings of the process table otherwise.
    public func end(grace: TimeInterval = PaneProcesses.grace) {
        guard !members.isEmpty else { return }
        var left = SessionTree.left(of: members, among: ProcessList.read())
        guard !left.isEmpty else { return }
        for process in left { kill(process.pid, SIGTERM) }
        let deadline = Date().addingTimeInterval(grace)
        repeat {
            usleep(50_000)
            // From the last reading, not the first: what a member started since is a member too.
            left = SessionTree.left(of: left, among: ProcessList.read())
        } while !left.isEmpty && Date() < deadline
        for process in left { kill(process.pid, SIGKILL) }
    }
}

/// This account's processes, from the kernel with no subprocess: one `sysctl` on a Mac, `/proc` on Linux.
public enum ProcessList {
    /// Every process of this account. A process another account owns is not listed, so nothing under one is found.
    public static func read() -> [ProcessFact] {
        #if canImport(Darwin)
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        let stride = MemoryLayout<kinfo_proc>.stride
        // The table can grow between the size and the read, which then fails with ENOMEM: asked again, with room to spare.
        for _ in 0..<3 {
            var size = 0
            guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
            var table = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
            size = table.count * stride
            guard sysctl(&mib, UInt32(mib.count), &table, &size, nil, 0) == 0 else { continue }
            return table.prefix(size / stride).compactMap { entry in
                let process = entry.kp_proc
                // A zombie is no longer running, and would be waited on for the whole grace.
                guard process.p_pid > 0, Int32(process.p_stat) != SZOMB else { return nil }
                let started = UInt64(process.p_starttime.tv_sec) * 1_000_000 + UInt64(process.p_starttime.tv_usec)
                let name = withUnsafePointer(to: process.p_comm) {
                    $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: process.p_comm)) { String(cString: $0) }
                }
                return ProcessFact(pid: process.p_pid, parent: entry.kp_eproc.e_ppid, started: started, name: name,
                                   ignoresHangup: process.p_sigignore & hangupBit != 0)
            }
        }
        return []
        #else
        let own = String(getuid())
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? []
        return entries.compactMap { entry in
            guard let pid = Int32(entry), pid > 0,
                  let stat = try? String(contentsOfFile: "/proc/\(entry)/stat", encoding: .utf8),
                  let status = try? String(contentsOfFile: "/proc/\(entry)/status", encoding: .utf8) else { return nil }
            return fact(pid: pid, stat: stat, status: status, account: own)
        }
        #endif
    }

    /// One process's command line as it stands now, each argument whole; empty when it can't be read (another account's process, or
    /// one that just ended). Asked for by pid a moment after the table was read, and only for the few processes under a pane's program.
    public static func arguments(of pid: Int32) -> [String] {
        #if canImport(Darwin)
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &size, nil, 0) == 0 else { return [] }
        return arguments(kernel: Array(buffer.prefix(size)))
        #else
        guard let line = FileManager.default.contents(atPath: "/proc/\(pid)/cmdline") else { return [] }
        return line.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        #endif
    }

    /// The environment one process was started with, as `NAME=value` entries; empty when it can't be read (another account's
    /// process, or one that just ended). It holds secrets: the only caller takes Varnick's own variables from it and keeps, shows
    /// and logs nothing else (`Leftovers.session`).
    public static func environment(of pid: Int32) -> [String] {
        #if canImport(Darwin)
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &size, nil, 0) == 0 else { return [] }
        return environment(kernel: Array(buffer.prefix(size)))
        #else
        guard let entries = FileManager.default.contents(atPath: "/proc/\(pid)/environ") else { return [] }
        return entries.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        #endif
    }

    /// The arguments in what a Mac's kernel gives for one process: how many there are, the path of the file it runs, that path's
    /// padding, then each argument ended by a zero byte, and the environment after them.
    public static func arguments(kernel bytes: [UInt8]) -> [String] { strings(kernel: bytes).arguments }

    /// The environment in the same bytes: the entries after the arguments, up to the first empty one.
    public static func environment(kernel bytes: [UInt8]) -> [String] { strings(kernel: bytes).environment }

    private static func strings(kernel bytes: [UInt8]) -> (arguments: [String], environment: [String]) {
        guard bytes.count > 4 else { return ([], []) }
        let count = Int(bytes[0]) | Int(bytes[1]) << 8 | Int(bytes[2]) << 16 | Int(bytes[3]) << 24
        var at = 4
        while at < bytes.count, bytes[at] != 0 { at += 1 }
        while at < bytes.count, bytes[at] == 0 { at += 1 }
        var arguments: [String] = []
        var environment: [String] = []
        while at < bytes.count, bytes[at] != 0 || arguments.count < count {
            let end = bytes[at...].firstIndex(of: 0) ?? bytes.count
            let entry = String(decoding: bytes[at..<end], as: UTF8.self)
            if arguments.count < count { arguments.append(entry) } else { environment.append(entry) }
            at = end + 1
        }
        return (arguments, environment)
    }

    /// Signal n is bit n - 1 of a signal mask, on a Mac and on Linux alike.
    private static let hangupBit: UInt32 = 1 << UInt32(SIGHUP - 1)

    /// One process from Linux's `/proc/<pid>/stat` and `/proc/<pid>/status`; nil when it is another account's or a line is not as
    /// expected. The name sits in brackets and may hold brackets and spaces itself, so the fields after it are counted from the last `)`.
    public static func fact(pid: Int32, stat: String, status: String, account: String) -> ProcessFact? {
        guard let open = stat.firstIndex(of: "("), let close = stat.lastIndex(of: ")"), open < close else { return nil }
        let fields = stat[stat.index(after: close)...].split(separator: " ")
        // After the name: state, parent, then 18 more fields to the start time, the 22nd of the line.
        // A zombie (state Z) is no longer running, and would be waited on for the whole grace.
        guard fields.count > 19, fields[0] != "Z", let parent = Int32(fields[1]), let started = UInt64(fields[19]) else { return nil }
        func value(_ key: String) -> Substring? {
            status.split(separator: "\n").first { $0.hasPrefix(key + ":") }?.dropFirst(key.count + 1)
        }
        guard let owner = value("Uid")?.split(whereSeparator: \.isWhitespace).first, owner == account else { return nil }
        let ignored = value("SigIgn").flatMap { UInt64($0.trimmingCharacters(in: .whitespaces), radix: 16) } ?? 0
        return ProcessFact(pid: pid, parent: parent, started: started, name: String(stat[stat.index(after: open)..<close]),
                           ignoresHangup: ignored & UInt64(hangupBit) != 0)
    }
}
