import Foundation

// What an ended pane left running (option 03 of `closed-panes-leave-their-processes-running`, ADR 0057): the processes a Claude or an app
// pane started that had left its tree before it ended, so `SessionTree` never saw them, and that go on under launchd. A command a Claude
// session put in the background inside one call is one, and so is everything under a `claude` that exited by itself. All that still ties
// one to its pane is the environment it inherited. `Leftovers` is the rule, pure over plain facts, so `make check-tree` runs it over a
// table of cases; `LeftoverReading` reads the facts. The user chose to have these ended without being asked, knowing that some were meant
// to stay; what the rule spares is what a plain fact shows to be no leftover.

public enum Leftovers {
    /// The pane's zmx session an environment names, when the process it belongs to was started in a Claude or an app pane of this
    /// zmx folder: nil otherwise. The folder (`ZMX_DIR`, which Varnick gives every pane) keeps another Varnick's panes, and a check's
    /// throwaway folder, from being judged by this one's listing. The kind is read from the variable only that kind of pane is given,
    /// the file a Claude pane's hook writes or an app's data folder: a terminal pane's processes carry neither, and what a person kept
    /// past their own shell stays, as `SessionTree.runsScript` leaves a terminal pane's tree alone.
    public static func session(in environment: [String], directory: String) -> String? {
        var name: String?
        var inFolder = false
        var ofKind = false
        for entry in environment {
            if entry.hasPrefix("ZMX_SESSION=") {
                name = String(entry.dropFirst("ZMX_SESSION=".count))
            } else if entry == "ZMX_DIR=" + directory {
                inFolder = true
            } else if entry.hasPrefix("VARNICK_SESSION_FILE=") || entry.hasPrefix("VARNICK_APP_DATA=") {
                ofKind = true
            }
        }
        guard inFolder, ofKind, let name, Zmx.isPaneSession(name) else { return nil }
        return name
    }

    /// The processes to end: each one whose pane's zmx session (`sessions`, by pid) no longer runs, with everything under it as
    /// `SessionTree.members` gives it. A zmx session runs when `listed` names it, or, whatever the listing said, when a zmx process
    /// holds a program for it: a child that is no zmx, named for it by the child's own environment or by the holder's command line
    /// (a zmx daemon runs as `zmx attach … <name> …`). The command line is the sign that holds for every pane: zmx is no program of
    /// the system's, so a Mac shows its arguments, where an app pane's program is the system's shell, whose environment a Mac hides.
    /// A zmx process that holds nothing says nothing: a client, or a daemon that outlived its program, as some do for days with no
    /// socket left. Never one that is, or is under, a zmx, tmux or screen process, one that ignores hangup, or one whose
    /// command line says `nohup`: the same that stay when a pane's tree is ended. And never one of a tree, counted from launchd down,
    /// that holds `own` (the process that asks) or a process `shown` to the user as an app: an app someone can see and quit is in
    /// use, and what launched it and what it launched are left with it.
    public static func members(among processes: [ProcessFact], sessions: [Int32: String], listed: Set<String>, own: Int32 = getpid(),
                               arguments: (ProcessFact) -> [String] = { ProcessList.arguments(of: $0.pid) },
                               shown: (ProcessFact) -> Bool) -> [ProcessFact] {
        let byPid = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let children = Dictionary(grouping: processes.filter { $0.pid != $0.parent }, by: \.parent)
        var running = listed
        for process in processes where process.name != SessionTree.zmxName {
            guard let holder = byPid[process.parent], holder.name == SessionTree.zmxName else { continue }
            if let name = sessions[process.pid] { running.insert(name) }
            running.formUnion(arguments(holder).filter(Zmx.isPaneSession))
        }
        /// The process, then each process it is under, up to the one launchd (or init, or a process not in the table) holds.
        func line(above process: ProcessFact) -> [ProcessFact] {
            var line = [process]
            var seen: Set<Int32> = [process.pid]
            while let parent = byPid[line[line.count - 1].parent], parent.pid > 1, seen.insert(parent.pid).inserted { line.append(parent) }
            return line
        }
        func holdsShown(_ top: ProcessFact) -> Bool {
            var queue = [top]
            var seen: Set<Int32> = [top.pid]
            while let process = queue.popLast() {
                if process.pid == own || shown(process) { return true }
                queue += (children[process.pid] ?? []).filter { seen.insert($0.pid).inserted }
            }
            return false
        }
        var kept: [Int32: Bool] = [:]
        var found: [ProcessFact] = []
        var seen: Set<Int32> = []
        for process in processes {
            guard let name = sessions[process.pid], !running.contains(name) else { continue }
            let above = line(above: process)
            guard !above.contains(where: { $0.pid == own || SessionTree.keepsSessions($0.name) || $0.ignoresHangup || SessionTree.saysNohup(arguments($0)) }),
                  let top = above.last else { continue }
            if kept[top.pid] == nil { kept[top.pid] = holdsShown(top) }
            guard kept[top.pid] == false else { continue }
            for member in [process] + SessionTree.members(under: process.pid, among: processes, own: own, arguments: arguments)
            where seen.insert(member.pid).inserted {
                found.append(member)
            }
        }
        return found
    }
}

/// This account's processes with the pane's zmx session each one's environment names, read together so that a later listing judges
/// processes that were all there before it was asked for.
public struct LeftoverReading: Sendable {
    public let processes: [ProcessFact]
    /// By pid, for the processes `Leftovers.session` gives a name.
    public let sessions: [Int32: String]

    /// Reads the table, then each process's environment, for panes of the zmx folder `directory`.
    public static func read(directory: String) -> LeftoverReading {
        let processes = ProcessList.read()
        var sessions: [Int32: String] = [:]
        for process in processes {
            if let name = Leftovers.session(in: ProcessList.environment(of: process.pid), directory: directory) { sessions[process.pid] = name }
        }
        return LeftoverReading(processes: processes, sessions: sessions)
    }

    /// What to end, given the names of a listing that came back after this reading. Ended as a pane's processes are
    /// (`PaneProcesses.end`): TERM, then KILL after a second, each signal to a pid with the start time read here.
    public func members(listed: Set<String>, shown: (Int32) -> Bool) -> PaneProcesses {
        PaneProcesses(members: Leftovers.members(among: processes, sessions: sessions, listed: listed, shown: { shown($0.pid) }))
    }
}
