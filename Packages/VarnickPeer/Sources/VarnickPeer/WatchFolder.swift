import Foundation

// A watch's own folder (ADR 0054): `watches/<id>` in the support folder, owner-only. It holds what a stream wrote and the place Varnick has read to, a poll's seen
// lines, the events not yet delivered (the held events of a session that is gone, and of a pane that is restarting), and the files an automation's run is told of.
// Written only by the running Varnick. Checked by `make check-watches`, in a scratch folder.

public struct WatchFolder: Sendable {
    public let url: URL

    public init(watch id: UUID) {
        url = Self.root.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
    }

    /// Every watch's folder is in this one.
    public static var root: URL { SupportFolder.url.appendingPathComponent("watches", isDirectory: true) }

    /// What a stream's command printed, appended to as it runs, never trimmed while the watch runs.
    public var out: URL { url.appendingPathComponent("out.log") }
    /// What it wrote to its error output, and the script's own reasons.
    public var err: URL { url.appendingPathComponent("err.log") }
    /// The command's exit status, written by the stream's script as it ends. Its absence while the zmx session runs is a command still going.
    public var exit: URL { url.appendingPathComponent("exit") }
    /// A poll's seen lines.
    public var seenFile: URL { url.appendingPathComponent("seen.json") }
    /// The events not yet delivered, one file each.
    public var eventsFolder: URL { url.appendingPathComponent("events", isDirectory: true) }
    /// The files an automation's run is told of.
    public var runsFolder: URL { url.appendingPathComponent("for-runs", isDirectory: true) }

    public func make() throws {
        for folder in [url, eventsFolder] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }

    public func destroy() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    // MARK: The events

    /// Adds an event, by rename so a reader never sees half a file. Throws when the file could not be written.
    public func write(_ event: WatchEvent) throws {
        try FileManager.default.createDirectory(at: eventsFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = MessageQueue.nextName(now: event.arrived)
        try OwnerOnlyFile.replace(eventsFolder.appendingPathComponent(name), with: try JSONEncoder().encode(event))
    }

    /// The events in the order they were written, each with the key that removes it. A file that can't be read is dropped, so it never blocks the rest.
    public func events() -> [(key: String, event: WatchEvent)] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: eventsFolder.path)) ?? []).filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted()
        var found: [(String, WatchEvent)] = []
        for name in names {
            let file = eventsFolder.appendingPathComponent(name)
            if let data = try? Data(contentsOf: file), let event = try? JSONDecoder().decode(WatchEvent.self, from: data) {
                found.append((name, event))
            } else {
                try? FileManager.default.removeItem(at: file)
            }
        }
        return found
    }

    public func remove(keys: [String]) {
        for key in keys { try? FileManager.default.removeItem(at: eventsFolder.appendingPathComponent(key)) }
    }

    /// The lines held in events.
    public func heldLines() -> Int { events().reduce(0) { $0 + $1.event.lines.count } }

    /// Keeps the newest `WatchLimits.heldLines` held lines: events past it are removed (a partly kept one is rewritten). Answers how many lines were lost.
    @discardableResult
    public func trimHeld() -> Int {
        let held = events()
        let trimmed = WatchHeld.trimmed(held.map(\.event), keepingLines: WatchLimits.heldLines)
        guard trimmed.dropped > 0 else { return 0 }
        remove(keys: held.map(\.key))
        for event in trimmed.events { try? write(event) }
        return trimmed.dropped
    }

    /// The place a stream has read to: the record's, or further when an event written after it says so (the record was not saved before a restart), so no
    /// line is read twice.
    public func recoveredOffset(recorded: Int) -> Int {
        max(recorded, events().compactMap(\.event.end).max() ?? 0)
    }

    // MARK: A stream's file does not grow without bound

    /// Gives back the disk of what a stream's file holds below the place Varnick has read to and saved, so a watch that runs for months holds only what it has not read.
    /// The command appends with `>>` (a write always lands at the end), so nothing is rewritten, renamed or truncated under it: the bytes below `offset` are deallocated
    /// in place (`F_PUNCHHOLE`, whole filesystem blocks only) and read back as zeros, the file's length and every place in it stay what they were, so the saved place, an event's
    /// `end` and a restart's exactly-once all mean the same as before. The file's apparent size still counts every byte ever written; its size on disk does not.
    /// Answers the place the file is now released to (`releasedTo` when there was nothing to do, or it could not be done), which is aligned to the block size.
    public func releaseRead(upTo offset: Int, releasedTo: Int) -> Int {
        #if canImport(Darwin)
        let fd = open(out.path, O_RDWR)
        guard fd >= 0 else { return releasedTo }
        defer { close(fd) }
        var info = statfs()
        guard fstatfs(fd, &info) == 0 else { return releasedTo }
        guard let range = WatchRelease.range(offset: offset, releasedTo: releasedTo, blockSize: Int(info.f_bsize)) else { return releasedTo }
        var hole = fpunchhole_t(fp_flags: 0, reserved: 0, fp_offset: off_t(range.lowerBound), fp_length: off_t(range.count))
        return fcntl(fd, F_PUNCHHOLE, &hole) == 0 ? range.upperBound : releasedTo
        #else
        return releasedTo
        #endif
    }

    // MARK: The files of a run

    /// A file of events for an automation's run to read, kept with the last few. Answers its path.
    public func writeRunFile(lines: [String], at date: Date) throws -> URL {
        try FileManager.default.createDirectory(at: runsFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = runsFolder.appendingPathComponent(MessageQueue.nextName(now: date).replacingOccurrences(of: ".json", with: ".txt"))
        try OwnerOnlyFile.replace(file, with: Data((lines.joined(separator: "\n") + "\n").utf8))
        let all = ((try? FileManager.default.contentsOfDirectory(atPath: runsFolder.path)) ?? []).filter { $0.hasSuffix(".txt") }.sorted()
        for old in all.dropLast(20) { try? FileManager.default.removeItem(at: runsFolder.appendingPathComponent(old)) }
        return file
    }
}

/// A poll's seen lines, in the watch's folder. Read with the lines of events whose seen file was not written yet (a crash between the two), so a restart
/// sends no line twice.
public enum PollStateFile {
    public static func read(in folder: WatchFolder) -> PollState {
        var state = (try? Data(contentsOf: folder.seenFile)).flatMap { try? JSONDecoder().decode(PollState.self, from: $0) } ?? PollState()
        for held in folder.events() {
            guard let lines = held.event.seen else { continue }
            for line in lines where state.seen[line] == nil { state.seen[line] = held.event.arrived }
            state.ran = true
        }
        return state
    }

    public static func write(_ state: PollState, in folder: WatchFolder) throws {
        try OwnerOnlyFile.replace(folder.seenFile, with: try JSONEncoder().encode(state))
    }

    /// Keeps a run: its event first, when it has one to report (`WatchPoll.Result.eventToKeep`), then its seen lines, so a crash between the two loses nothing and
    /// repeats nothing. A run with nothing to report leaves no event, only what it has seen.
    public static func record(_ result: WatchPoll.Result, at date: Date, in folder: WatchFolder) throws {
        if let event = result.eventToKeep(at: date) { try folder.write(event) }
        let onDisk = (try? Data(contentsOf: folder.seenFile)).flatMap { try? JSONDecoder().decode(PollState.self, from: $0) }
        if onDisk != result.state { try write(result.state, in: folder) }
    }
}

/// A stream's command as zmx runs it: a script that appends the command's lines to a file and writes its exit status to another, so the running Varnick
/// reads both and a Varnick restart cuts nothing (the session is zmx's, as an app's server is).
public enum WatchStream {
    /// `/bin/sh -c <script> watch <arguments>`: the lines' file, the error file, the exit file, the folder, the command, the shell, whether to sweep the session's
    /// terminal, and the shell's own flags. The command runs in the account's login shell as a pane's does, with no input; its errors go to the error file and
    /// never into the lines. The script exits 0 whatever the command did, since the exit file says.
    ///
    /// **Ending it ends everything under it.** An interactive shell gives its jobs process groups of their own, so a signal to the script's group reaches only the
    /// script. Under zmx every process of the watch is on the session's terminal, so with `sweep` on the script ends all of those (except itself), and also walks
    /// the tree under the command (`pgrep -P`) for the one it can find that way: first TERM, then KILL a second later, so a process that ignores the first signal
    /// (or backgrounds itself, or was left behind when the command ended) does not outlive the watch. The sweep is by terminal and only on one that is a pty
    /// (`ttysN`), and `sweep` is off outside zmx, so it never reaches a terminal the user is typing in.
    public static let script = """
    out=$1 err=$2 status_file=$3 dir=$4 command=$5 shell=$6 sweep=$7
    shift 7
    tty=
    if [ "$sweep" = 1 ]; then
      tty=$(ps -o tty= -p $$ 2>/dev/null | tr -d ' ')
      case $tty in ttys[0-9]*) ;; *) tty= ;; esac
    fi
    descend() {
      for c in $(pgrep -P "$1" 2>/dev/null); do echo "$c"; descend "$c"; done
    }
    others() {
      [ -n "$tty" ] && ps -t "$tty" -o pid= 2>/dev/null | tr -d ' ' | grep -v -x "$$"
    }
    reap() {
      snap="$snap $(others)"
      for p in $snap; do kill -"$1" "$p" 2>/dev/null; done
    }
    if ! cd "$dir" 2>>"$err"; then
      printf '%s\\n' "the folder $dir can't be entered" >>"$err"
      printf '%s\\n' 126 >"$status_file.tmp" && mv -f "$status_file.tmp" "$status_file"
      exit 0
    fi
    "$shell" "$@" "$command" </dev/null >>"$out" 2>>"$err" &
    child=$!
    trap 'trap "" TERM HUP INT; snap="$child $(descend "$child")"; reap TERM; sleep 1; reap KILL; exit 0' HUP TERM INT
    wait "$child"
    status=$?
    trap '' TERM HUP INT
    snap=
    if [ -n "$(others)" ]; then reap TERM; sleep 1; reap KILL; fi
    printf '%s\\n' "$status" >"$status_file.tmp" && mv -f "$status_file.tmp" "$status_file"
    exit 0
    """

    public static func arguments(folder: WatchFolder, directory: String, shell: String, shellArguments: [String], command: String, sweepTerminal: Bool = false) -> [String] {
        [folder.out.path, folder.err.path, folder.exit.path, directory, command, shell, sweepTerminal ? "1" : "0"] + shellArguments
    }

    /// The command's exit status; nil while there is no exit file (the command still goes, or the session was killed).
    public static func exitStatus(in folder: WatchFolder) -> Int32? {
        guard let text = try? String(contentsOf: folder.exit, encoding: .utf8) else { return nil }
        return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The end of the error file as one line, for the error event.
    public static func errorTail(in folder: WatchFolder, bytes: Int = 400) -> String {
        guard let handle = try? FileHandle(forReadingFrom: folder.err) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(bytes) ? size - UInt64(bytes) : 0)
        let text = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isNewline).suffix(3).joined(separator: " ")
    }
}

/// A poll's command as Varnick runs it: a script that runs it in its folder through the login shell, in a process group of its own (`set -m`), and, at the limit, ends the whole tree of it (`pgrep -P`),
/// not only the shell. **After each run it ends what the command left behind**, so a command that finishes normally but leaves a process behind (`sleep 600 &`, a `nohup`) leaves
/// nothing, and nothing outlives the run holding the output pipe. The group is signalled only while no process has
/// the command's own number (`kill -0`): a number is not given to a new process while a group of that number has members, so a group that answers then is the command's leftovers,
/// and a number that was given to a new process since is left alone. The script's own
/// standard error is `/dev/null` (`set -m` makes `sh` print job notices such as `[1]- Done(3)` to it), and the command gets the original one on a descriptor of its own, so a
/// failing run's error is the command's words and nothing else. An interactive shell ignores the first signal and the second ends only itself, so a hanging pipeline (`ssh host ... | grep x`) would leave its
/// processes behind every interval for as long as the watch lasted.
public enum WatchPollScript {
    /// The status the script ends with when it had to end the command.
    public static let timedOutStatus: Int32 = 124

    /// `/bin/sh -c <script> watch <arguments>`: the folder, the limit in seconds, the shell, its flags and the command. A folder that can't be entered is 126.
    public static let script = """
    exec 3>&2 2>/dev/null
    set -m
    cd "$1" 2>/dev/null || exit 126
    limit=$2
    shift 2
    marker=$(mktemp "${TMPDIR:-/tmp}/varnick-watch.XXXXXX") || exit 125
    descend() {
      for c in $(pgrep -P "$1" 2>/dev/null); do echo "$c"; descend "$c"; done
    }
    "$@" </dev/null 2>&3 3>&- &
    child=$!
    ( sleep "$limit"; echo 1 >"$marker"; pids="$child $(descend "$child")"; kill -TERM -- "-$child" $pids 2>/dev/null; sleep 1; kill -KILL -- "-$child" $pids 2>/dev/null ) 3>&- &
    dog=$!
    wait "$child"
    status=$?
    if [ -s "$marker" ]; then
      wait "$dog"
      rm -f "$marker"
      exit 124
    fi
    kill $dog $(descend "$dog") 2>/dev/null
    wait "$dog" 2>/dev/null
    rm -f "$marker"
    if ! kill -0 "$child" 2>/dev/null && kill -TERM -- "-$child" 2>/dev/null; then sleep 1; kill -KILL -- "-$child" 2>/dev/null; fi
    exit "$status"
    """

    public static func arguments(directory: String, limit: Int, shell: String, shellArguments: [String], command: String) -> [String] {
        [directory, String(limit), shell] + shellArguments + [command]
    }
}

/// How much of a stream's file is given back, and when.
public enum WatchRelease {
    /// Nothing is given back until at least this many bytes below the saved place are still held: a punch costs a call, so it is made in big steps.
    public static let atLeast = 1 << 20

    /// The bytes to deallocate: from where the last release ended to the last whole block below `offset`, nil when that is less than `atLeast` (or `offset` is not past it).
    public static func range(offset: Int, releasedTo: Int, blockSize: Int, atLeast: Int = WatchRelease.atLeast) -> Range<Int>? {
        guard blockSize > 0, offset > 0, releasedTo >= 0 else { return nil }
        let end = offset / blockSize * blockSize
        let start = (releasedTo + blockSize - 1) / blockSize * blockSize
        guard end - start >= atLeast else { return nil }
        return start..<end
    }
}
