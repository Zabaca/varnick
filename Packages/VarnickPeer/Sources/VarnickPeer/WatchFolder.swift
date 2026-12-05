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
}

/// A stream's command as zmx runs it: a script that appends the command's lines to a file and writes its exit status to another, so the running Varnick
/// reads both and a Varnick restart cuts nothing (the session is zmx's, as an app's server is).
public enum WatchStream {
    /// `/bin/sh -c <script> watch <arguments>`: the lines' file, the error file, the exit file, the folder, the command, the shell and the shell's own flags.
    /// The command runs in the account's login shell as a pane's does, with no input; its errors go to the error file and never into the lines. The script
    /// exits 0 whatever the command did, since the exit file says. A signal ends the command's whole group.
    public static let script = """
    out=$1 err=$2 status_file=$3 dir=$4 command=$5 shell=$6
    shift 6
    if ! cd "$dir" 2>>"$err"; then
      printf '%s\\n' "the folder $dir can't be entered" >>"$err"
      printf '%s\\n' 126 >"$status_file.tmp" && mv -f "$status_file.tmp" "$status_file"
      exit 0
    fi
    "$shell" "$@" "$command" </dev/null >>"$out" 2>>"$err" &
    child=$!
    trap 'trap "" TERM; kill -TERM 0 2>/dev/null; wait "$child" 2>/dev/null; exit 0' HUP TERM INT
    wait "$child"
    status=$?
    printf '%s\\n' "$status" >"$status_file.tmp" && mv -f "$status_file.tmp" "$status_file"
    exit 0
    """

    public static func arguments(folder: WatchFolder, directory: String, shell: String, shellArguments: [String], command: String) -> [String] {
        [folder.out.path, folder.err.path, folder.exit.path, directory, command, shell] + shellArguments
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
