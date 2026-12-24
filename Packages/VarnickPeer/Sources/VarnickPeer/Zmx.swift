import Foundation

/// zmx keeps each Claude, terminal and app pane's process in a daemon of its own, so it outlives
/// Varnick (ADR 0004). A pane's session is named after its record id and labelled `varnick=1`.
public enum Zmx {
    private static let label = "varnick=1"
    private static let namePrefix = "varnick-"
    /// Which Mac's keyboard reaches a session: the peer id, set with `zmx set` and surviving
    /// either Varnick restarting. A session without it is controlled on its host.
    private static let controlKey = "varnick-control"
    /// The peer that asked for a session to be started here, set as it is created from the record's
    /// `origin`, and the live source for `hostEnd`: closing the session on that Mac ends it, and closing
    /// it on any other Mac that has control only releases it. A session this Mac started for itself has none.
    private static let originKey = "varnick-origin"
    /// The pane's saved record (`labelValue`), on a session the saved tabs don't have because they couldn't be written: the daemon keeps it in
    /// memory, so a launch can give the session its tab back with nothing on disk. Removed once the saved tabs have the pane.
    private static let unsavedKey = "varnick-record"

    /// The copy `make build` puts next to Varnick's binary. Never one from PATH: a release that
    /// changes zmx's protocol would end every running session.
    static var binary: URL? {
        guard let dir = installFolder else { return nil }
        let url = dir.appending(path: "zmx")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    /// The folder this process's binary is in, with links resolved: where zmx is found, and on a headless
    /// host the install root, so a copy of the relay elsewhere has its own zmx, config and state.
    public static var installFolder: URL? {
        Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
    }

    public static var isAvailable: Bool { binary != nil }

    /// Under launchd zmx would pick `$TMPDIR/zmx-<uid>` while a terminal picks `/tmp/zmx-<uid>`,
    /// so every command sets this one, which is also the user's own zmx's directory. `VARNICK_ZMX_DIR`
    /// (absolute only: zmx 0.8.1 panics on a relative one) swaps in a throwaway folder for checks.
    static var directory: String { overriddenDirectory ?? "/tmp/zmx-\(getuid())" }

    /// The throwaway folder a check set with `VARNICK_ZMX_DIR`, nil otherwise. A process Varnick starts that runs its own
    /// relay (the phone page's server) is given it too.
    public static var overriddenDirectory: String? {
        ProcessInfo.processInfo.environment["VARNICK_ZMX_DIR"].flatMap { $0.hasPrefix("/") ? $0 : nil }
    }

    /// Added to a pane client's environment, which zmx hands on to the pane's command.
    /// ZMX_NO_DETACH_KEY turns off ctrl+\, since a detach would look like the pane ending.
    public static var paneEnvironment: [String] { ["ZMX_DIR=\(directory)", "ZMX_NO_DETACH_KEY=1"] }

    public static func sessionName(_ id: UUID) -> String { namePrefix + id.uuidString.lowercased() }

    /// The command that runs `executable` in the pane's zmx session: zmx creates the session
    /// with it, or reconnects to the running one and ignores it.
    /// `control` is the peer a session is created for, and `origin` the peer it came from (the record's
    /// `origin`, nil for a session this Mac started itself), so both are labelled in the same attach.
    public static func attachCommand(_ id: UUID, running executable: String, _ arguments: [String],
                              control: String? = nil, origin: String? = nil) -> (executable: String, arguments: [String])? {
        guard let binary else { return nil }
        let pairs = [(controlKey, control), (originKey, origin)].compactMap { key, value in value.map { "\(key)=\($0)" } }
        let labels = ([label] + pairs).joined(separator: " ")
        return (binary.path, ["attach", "--labels", labels, sessionName(id), executable] + arguments)
    }

    /// The command that runs `executable` in a session that isn't a pane's, such as the phone page's server (the app's
    /// `PhonePageServer`): named by its caller, labelled as it is created. Nil without zmx, or for a name a pane could
    /// have, which the launch sweep and the relay's `tabs` would take for theirs.
    public static func attachCommand(named name: String, labels: String, running executable: String,
                                     _ arguments: [String]) -> (executable: String, arguments: [String])? {
        guard let binary, !isPaneSession(name) else { return nil }
        return (binary.path, ["attach", "--labels", labels, name, executable] + arguments)
    }

    /// The bundled zmx's release ("0.8.1"), nil without it. Blocks on zmx, so never on the main thread.
    public static func version() -> String? {
        run(["version"])?.split(whereSeparator: \.isNewline).first?.split(whereSeparator: \.isWhitespace).last.map(String.init)
    }

    /// Whether the pane's session is running. Blocks on zmx, so only for a decision made once,
    /// never inside a SwiftUI view update.
    public static func hasSession(_ id: UUID) -> Bool { run(["get", sessionName(id)]) != nil }

    /// The pane's session as zmx reports it, clients included. Blocks on zmx, so only for a decision
    /// made once, never inside a SwiftUI view update.
    public static func status(of id: UUID) -> PeerSessionStatus {
        let name = sessionName(id)
        return statuses(of: [name])[name] ?? PeerSessionStatus(running: false)
    }

    /// Ends the pane's zmx session and its process, then what is still under that process (`endPane`) and what ended panes left
    /// running (`endLeftovers`). Not found is fine: the process already ended.
    public static func kill(_ id: UUID) {
        Task.detached(priority: .utility) {
            endPane(sessionName(id))
            endLeftovers()
        }
    }

    /// Ends a pane's zmx session and, for a Claude or an app pane, every process still under its program (`PaneProcesses`; option 01 of
    /// `closed-panes-leave-their-processes-running`, ADR 0057): what a Claude session's commands started is in process sessions of its own, which
    /// zmx's hangup never reaches. The processes are read first, and ended only once zmx has ended the zmx session or a listing that
    /// came back no longer names it; when zmx can't say, nothing under the program is touched. The reading's listing has a time
    /// limit, since a listing that never answered would otherwise keep this pane's kill from ever being sent: a
    /// listing that fails or runs out leaves the kill as it always was, with nothing ended after it. Blocks on zmx, then for up to
    /// `PaneProcesses.grace`.
    private static func endPane(_ name: String) {
        let processes = paneProcesses(of: [name], timeout: 2)[name] ?? .none
        if run(["kill", name]) != nil || (!processes.members.isEmpty && listedSessions(timeout: 2)?.contains(name) == false) {
            processes.end()
        }
    }

    /// Whether a process shows to the user as an app, which only AppKit can say. The Mac app sets it once as it starts, and setting
    /// it is what turns on the ending of what ended panes left running (`endLeftovers`): a tree that holds an app someone can see
    /// and quit is in use, and is never ended as a leftover. Nil in the relay on a headless host and in a check, which end none.
    public static var showsAsApp: ((Int32) -> Bool)?

    /// What ended panes left running, to end: the processes a Claude or an app pane of this zmx folder started that are under no
    /// pane any more and whose zmx session no longer runs (`Leftovers`; option 03 of `closed-panes-leave-their-processes-running`,
    /// ADR 0057). Reads only. Nil when zmx is missing or its listing didn't come back in 2 s: only a listing that came back, after
    /// the processes were read, may say a zmx session is gone. It is the long listing, which also names a zmx session whose daemon
    /// missed zmx's probe (`status=unreachable`); the short one leaves that one out, as if it had ended. Blocks on zmx.
    public static func leftovers(shown: (Int32) -> Bool) -> PaneProcesses? {
        guard binary != nil else { return nil }
        let reading = LeftoverReading.read(directory: directory)
        guard let listing = listing(timeout: 2) else { return nil }
        return reading.members(listed: Set(listing.map(\.name)), shown: shown)
    }

    /// Ends them, after every end of a pane's zmx session and once at launch (`sweep`): TERM, then KILL after
    /// `PaneProcesses.grace`. The user chose this over being shown a list, knowing some are things that were meant to stay.
    /// Nothing is ended where the app has not turned it on (`showsAsApp`) or zmx didn't answer. Blocks on zmx, then for up to the grace.
    private static func endLeftovers() {
        guard let showsAsApp else { return }
        leftovers(shown: showsAsApp)?.end()
    }

    /// What is under each named zmx session's program now, for those zmx lists: read before one is ended, since ending it leaves
    /// nothing to find them by. Empty when zmx can't be asked or doesn't answer in `timeout`. A terminal pane's has none
    /// (`SessionTree.runsScript`).
    private static func paneProcesses(of names: [String], timeout: TimeInterval) -> [String: PaneProcesses] {
        guard let listing = listing(timeout: timeout) else { return [:] }
        let roots = listing.filter { names.contains($0.name) && SessionTree.runsScript($0["cmd"]) }.compactMap { line in
            line["pid"].flatMap { Int32($0) }.map { (name: line.name, pid: $0) }
        }
        guard !roots.isEmpty else { return [:] }
        let processes = ProcessList.read()
        return Dictionary(roots.map { ($0.name, PaneProcesses.read(under: $0.pid, among: processes)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Ends the pane's session and waits until zmx no longer lists it, for a restart that starts a session of the same name. Nil once
    /// it is gone; otherwise why that couldn't be confirmed: zmx missing, not answering, or still listing it. Every call to zmx has
    /// a time limit. Once it is gone, what was under its program is ended too (`endPane` has why), before this returns, so a zmx
    /// session started next under the same name shares nothing with it; what ended panes left running goes then too (`endLeftovers`),
    /// while the name is still unused. Blocks, so never on the main thread.
    public static func endConfirmed(_ id: UUID, within seconds: TimeInterval = 5) -> String? {
        guard binary != nil else { return "zmx isn't installed next to Varnick" }
        let name = sessionName(id)
        let deadline = Date().addingTimeInterval(seconds)
        let processes = paneProcesses(of: [name], timeout: max(0.5, deadline.timeIntervalSinceNow))[name] ?? .none
        var answered = false
        repeat {
            _ = run(["kill", name], timeout: max(0.5, deadline.timeIntervalSinceNow))
            if let listing = run(["ls", "--short"], timeout: max(0.5, deadline.timeIntervalSinceNow)) {
                if !listing.split(separator: "\n").contains(where: { $0 == name }) {
                    processes.end()
                    endLeftovers()
                    return nil
                }
                answered = true
            }
            usleep(100_000)
        } while Date() < deadline
        return answered ? "zmx still lists the session" : "zmx didn't answer"
    }

    /// Same, waiting for zmx to finish and for what was under the program to end: for a caller that goes on, or exits, right after it.
    public static func killNow(_ id: UUID) {
        endPane(sessionName(id))
        endLeftovers()
    }

    /// Ends every one of these panes' sessions and waits until zmx lists none of them: for End Sessions at Quit (the app's
    /// `LauncherModel.endSessionsAtQuit`), which would otherwise exit first. Returns the ones still listed when the time ran out, or all
    /// that were left when zmx stopped answering; empty once every one is gone, and without zmx, where there is nothing to end. Every
    /// call to zmx has a time limit. What was under the programs of the zmx sessions that are gone is ended together before this returns
    /// (`endPane` has why), which the exit would otherwise outrun too, and then what ended panes left running (`endLeftovers`).
    /// Blocks until then.
    public static func endConfirmed(all ids: [UUID], within seconds: TimeInterval = 10) -> [UUID] {
        guard binary != nil else { return [] }
        let deadline = Date().addingTimeInterval(seconds)
        let processes = paneProcesses(of: ids.map(sessionName), timeout: max(0.5, deadline.timeIntervalSinceNow))
        var left = ids
        while !left.isEmpty {
            for id in left where Date() < deadline { _ = run(["kill", sessionName(id)], timeout: max(0.5, deadline.timeIntervalSinceNow)) }
            if let listing = run(["ls", "--short"], timeout: max(0.5, deadline.timeIntervalSinceNow)) {
                let listed = Set(listing.split(separator: "\n").map(String.init))
                left = left.filter { listed.contains(sessionName($0)) }
            }
            guard !left.isEmpty, Date() < deadline else { break }
            usleep(100_000)
        }
        // A zmx session still in `left` was never listed as gone: nothing under it is touched.
        let listed = Set(left.map(sessionName))
        PaneProcesses.joined(processes.filter { !listed.contains($0.key) }.map(\.value)).end()
        if !ids.isEmpty { endLeftovers() }
        return left
    }

    /// Ends a session that isn't a pane's (`attachCommand(named:…)`), waiting for zmx. Never a pane's: its own code ends those.
    public static func killNow(named name: String) {
        guard !isPaneSession(name) else { return }
        _ = run(["kill", name])
    }

    /// Kills Varnick's sessions that no pane in `keep` points to, except those a paired peer is in
    /// control of (`peers`: their ids) and those the saved tabs are too old to know (`savedAt`, when the file this launch read was
    /// written; nil when there was none). A peer may be typing into one whose pane here was closed,
    /// and only it or the host's own confirmed close ends it. Then ends what ended panes left running (`endLeftovers`). Off the
    /// main thread.
    public static func sweep(keeping keep: Set<UUID>, sparing peers: Set<String>, savedAt: Date?) {
        Task.detached(priority: .utility) {
            // The short listing is names only: the long one prints each command, and a Claude
            // pane's carries a system prompt spanning lines.
            guard let names = run(["ls", "--short"]) else { return }
            let started = Dictionary((listing() ?? []).compactMap { session in
                session["created"].flatMap(TimeInterval.init).map { (session.name, Date(timeIntervalSince1970: $0)) }
            }, uniquingKeysWith: { first, _ in first })
            let labelled = names.split(separator: "\n").map(String.init)
                .filter { paneID($0) != nil }
                .map { (name: $0, labels: run(["get", $0]) ?? "", created: started[$0]) }
            for name in sessionsToKill(among: labelled, keeping: keep, sparing: peers, savedAt: savedAt) { endPane(name) }
            // Once per launch, whether or not a zmx session was ended: what panes ended earlier left running.
            endLeftovers()
        }
    }

    /// The listed sessions to kill: named for a pane, labelled as Varnick's, not in `keep`, not
    /// controlled by a peer in `peers`, and started before the saved tabs were written (`savedAt`). One started since, or whose start or
    /// whose file's time is unknown, may be a pane the file never got (a full disk, a crash before the write), so its not being there says
    /// nothing. zmx gives a start in whole seconds: one started in the second of the write counts as since.
    public static func sessionsToKill(among sessions: [(name: String, labels: String, created: Date?)], keeping keep: Set<UUID>,
                                      sparing peers: Set<String>, savedAt: Date?) -> [String] {
        guard let savedAt else { return [] }
        return sessions.filter { session in
            guard let id = paneID(session.name), !keep.contains(id) else { return false }
            guard let created = session.created, created.timeIntervalSince1970 < savedAt.timeIntervalSince1970.rounded(.down) else { return false }
            if let controller = control(in: session.labels), peers.contains(where: { sameID($0, controller) }) { return false }
            return isVarnick(session.labels)
        }.map(\.name)
    }

    /// The longest record a session takes. zmx 0.8.1 sets a longer line of labels without complaint and can then give none of them back
    /// (seen past 4,063 characters), the one that says the session is Varnick's among them; this leaves room for the others.
    public static let unsavedValueLimit = 3000

    /// Writes the pane's record on its session and reads it back, or takes it off with nil. False, leaving no record, when it is too long,
    /// zmx has no such session (a pane whose program has not started) or what comes back isn't what was written. Blocks on zmx.
    @discardableResult
    public static func setUnsavedRecord(_ id: UUID, _ record: Data?) -> Bool {
        let name = sessionName(id), encoded = record.map(labelValue) ?? ""
        guard encoded.count <= unsavedValueLimit, run(["set", name, "\(unsavedKey)=\(encoded)"], timeout: 2) != nil else { return false }
        if encoded.isEmpty || run(["get", name], timeout: 2).flatMap({ value(of: unsavedKey, in: $0) }) == encoded { return true }
        _ = run(["set", name, "\(unsavedKey)="], timeout: 2)
        return false
    }

    /// The records written on running sessions of Varnick's whose pane is not in `known`. Blocks on zmx, so only at launch.
    public static func unsavedRecords(except known: Set<UUID>) -> [(id: UUID, record: Data)] {
        guard let names = run(["ls", "--short"], timeout: 2) else { return [] }
        return names.split(separator: "\n").map(String.init).compactMap { name in
            guard let id = paneID(name), !known.contains(id), let labels = run(["get", name], timeout: 2), isVarnick(labels),
                  let record = value(of: unsavedKey, in: labels).flatMap(labelData) else { return nil }
            return (id, record)
        }
    }

    /// Bytes as a label value: zmx takes only letters, digits, `-`, `_` and `.`, so base64 for URLs with no padding.
    public static func labelValue(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The bytes of `labelValue`; nil for a value that isn't one.
    public static func labelData(_ value: String) -> Data? {
        let plain = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }

    /// The names of every session zmx lists. Nil when zmx couldn't be asked (or didn't answer within `timeout`, when one is given), which
    /// is no evidence that none runs: only a listing that came back may say a session is gone.
    public static func listedSessions(timeout: TimeInterval? = nil) -> Set<String>? {
        run(["ls", "--short"], timeout: timeout).map { Set($0.split(separator: "\n").map(String.init)) }
    }

    /// The names from the long listing, which also has a session whose daemon missed zmx's probe (the short one leaves it out). Nil when
    /// zmx couldn't be asked.
    public static func namedSessions(timeout: TimeInterval? = nil) -> Set<String>? {
        listing(timeout: timeout).map { Set($0.map(\.name)) }
    }

    /// Whether `name` is a pane's session name, the only kind a peer may name.
    public static func isPaneSession(_ name: String) -> Bool { paneID(name) != nil }

    /// A session's labels on one line; nil when it doesn't exist.
    public static func labels(of name: String) -> String? {
        run(["get", name]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Whether a label line marks the session as Varnick's. `zmx get` succeeds before `attach --labels` has
    /// set them, so a session just created isn't Varnick's until this says so.
    public static func isVarnick(_ labels: String) -> Bool {
        labels.split(whereSeparator: \.isWhitespace).contains(Substring(label))
    }

    /// Whether two ids (a peer's, a device's, the host's, or one in a label) are the same one: UUIDs compare without
    /// case, so a hand-written uppercase id can't differ from the label made from it. Nil is nobody. Every comparison
    /// of a control, origin or `by` id goes through this.
    public static func sameID(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        return a.caseInsensitiveCompare(b) == .orderedSame
    }

    /// The peer in a label line's `varnick-control`.
    public static func control(in labels: String) -> String? { value(of: controlKey, in: labels) }

    /// The peer in a label line's `varnick-origin`: who asked for the session to be started here.
    public static func origin(in labels: String) -> String? { value(of: originKey, in: labels) }

    private static func value(of key: String, in labels: String) -> String? {
        let prefix = key + "="
        return labels.split(whereSeparator: \.isWhitespace).first { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Running, clients and control for each named session. One listing gives the clients, less the live
    /// screen readers (`ReaderRegistry`): zmx counts them as clients, but they are nobody's keyboard, so
    /// every client count that decides "Controlled on" or "Last controlled on" comes through here.
    public static func statuses(of names: [String]) -> [String: PeerSessionStatus] {
        var clients: [String: Int]?
        var readers: [String: Int] = [:]
        var found: [String: PeerSessionStatus] = [:]
        for name in names {
            guard let labels = labels(of: name) else { found[name] = PeerSessionStatus(running: false); continue }
            if clients == nil {
                clients = clientCounts()
                readers = ReaderRegistry.liveCounts()
            }
            found[name] = PeerSessionStatus(running: true, clients: ReaderRegistry.clients(listed: clients?[name], readers: readers[name] ?? 0),
                                            control: control(in: labels))
        }
        return found
    }

    /// Clients per session from the long listing.
    private static func clientCounts() -> [String: Int]? {
        listing()?.reduce(into: [:]) { counts, line in
            if let clients = line["clients"].flatMap({ Int($0) }) { counts[line.name] = clients }
        }
    }

    /// One session's line of the long listing, `name=… pid=… clients=N …`.
    private struct ListedSession {
        let name: String
        let fields: [Substring]

        subscript(key: String) -> String? {
            fields.first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
        }
    }

    /// The long listing. A Claude pane's command line spans lines, so only a line that starts with
    /// `name=` counts.
    private static func listing(timeout: TimeInterval? = nil) -> [ListedSession]? {
        guard let listing = run(["ls"], timeout: timeout) else { return nil }
        return listing.split(separator: "\n").compactMap { line in
            let fields = line.drop { $0 == " " || $0 == "→" }.split(separator: "\t")
            guard let name = fields.first, name.hasPrefix("name=") else { return nil }
            return ListedSession(name: String(name.dropFirst("name=".count)), fields: Array(fields))
        }
    }

    /// The session's last screen, ready for a pane that isn't its client (`FrozenScreen.prepare`), with the
    /// grid it was drawn on. Nil when zmx has no such session. Blocks on zmx.
    ///
    /// The window size is read before and after the history; if a resize came between them the history
    /// is taken once more, and a grid still moving is left out, so a screen never goes with the wrong grid.
    /// `seconds`, when given, is the time all of zmx's answers together may take; a zmx that has not answered by then gives nil.
    static func screen(of name: String, within seconds: TimeInterval? = nil) -> PeerScreen? {
        let left = timeLeft(in: seconds)
        return history(of: name, terminal: terminalPath(of: name, timeout: left()), left: left)
    }

    /// What is left of `seconds` when asked (never under 0.05), or nil for no limit.
    private static func timeLeft(in seconds: TimeInterval?) -> () -> TimeInterval? {
        let deadline = seconds.map { Date().addingTimeInterval($0) }
        return { deadline.map { max(0.05, $0.timeIntervalSinceNow) } }
    }

    /// `screen(of:)` from the history on: `terminal` is the device whose size gives the grid (nil when it could not be found), `left` the time zmx may still take.
    private static func history(of name: String, terminal path: String?, left: () -> TimeInterval?) -> PeerScreen? {
        var before = path.flatMap(windowSize)
        var screen: PeerScreen?
        for _ in 0..<2 {
            guard let vt = run(["history", name, "--vt"], timeout: left()) else { return nil }
            let after = path.flatMap(windowSize)
            screen = PeerScreen(text: FrozenScreen.prepare(vt), grid: after)
            if after == before { return screen }
            before = after
        }
        return screen.map { PeerScreen(text: $0.text, grid: nil) }
    }

    /// What a read of a pane's session for the board's quick view found.
    public enum ScreenRead: Equatable, Sendable {
        case screen(PeerScreen)
        /// zmx answered `ls` and lists no such session: it has ended.
        case notListed
        /// zmx is missing, did not answer within the time, or failed: nothing is known of the session.
        case failed
    }

    /// A pane's session's screen as `zmx history --vt` prints it, with the grid the session's terminal holds, for the board's quick view of a pane that has no
    /// terminal attached yet (ADR 0055's amendments of 2026-12-10, fifth and sixth). It attaches nothing and writes nothing: `zmx ls` (the session's pid, for its
    /// terminal), one `zmx history` (two when a resize came between) and a read of the terminal's window size. It is no client, so it takes no control, moves
    /// nobody else's and never resizes the session. `.notListed` only when `zmx ls` came back without the session. Blocks: never on the main thread.
    public static func readScreen(ofPane id: UUID, within seconds: TimeInterval) -> ScreenRead {
        guard isAvailable else { return .failed }
        let name = sessionName(id)
        let left = timeLeft(in: seconds)
        guard let listed = listing(timeout: left()) else { return .failed }
        guard let session = listed.first(where: { $0.name == name }) else { return .notListed }
        let path = session["pid"].flatMap { Int32($0) }.flatMap(controllingTerminalPath)
        return history(of: name, terminal: path, left: left).map(ScreenRead.screen) ?? .failed
    }

    /// The pid `zmx ls` gives for a running session: its program (the Phone page server's Bun, which its shell execs). Read only; nil when zmx can't be asked
    /// or has no such session. Blocks on zmx.
    public static func programPid(ofSession name: String) -> Int32? {
        listing()?.first { $0.name == name }?["pid"].flatMap { Int32($0) }
    }

    /// The device of the session's terminal, through the pid `zmx ls` gives. Blocks on zmx.
    static func terminalPath(of name: String, timeout: TimeInterval? = nil) -> String? {
        let pid = listing(timeout: timeout)?.first { $0.name == name }?["pid"].flatMap { Int32($0) }
        return pid.flatMap(controllingTerminalPath)
    }

    /// The columns and rows of the terminal at `path`, nil when any step fails.
    static func windowSize(of path: String) -> PeerGrid? {
        // O_NOCTTY: this process must not take the terminal. O_CLOEXEC: a pane forked meanwhile must not inherit it.
        let descriptor = open(path, O_RDONLY | O_NOCTTY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var size = winsize()
        guard ioctl(descriptor, UInt(TIOCGWINSZ), &size) == 0, size.ws_col > 0, size.ws_row > 0 else { return nil }
        return PeerGrid(cols: Int(size.ws_col), rows: Int(size.ws_row))
    }

    #if os(Linux)
    /// The session's program has the terminal as its standard input, which `/proc` opens as it is.
    private static func controllingTerminalPath(of pid: Int32) -> String? { "/proc/\(pid)/fd/0" }
    #else
    /// The device `pid` has as its controlling terminal. The one macOS-only step of reading the grid
    /// (on Linux it is `/proc/<pid>/fd/0`, above).
    private static func controllingTerminalPath(of pid: Int32) -> String? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.e_tdev != UInt32.max else { return nil }
        var name = [CChar](repeating: 0, count: 64)
        guard devname_r(dev_t(bitPattern: info.e_tdev), S_IFCHR, &name, Int32(name.count)) != nil else { return nil }
        return "/dev/" + String(cString: name)
    }
    #endif

    /// Labels the session for a peer. False when zmx refused, as when the session is gone.
    public static func setControl(_ name: String, to peer: String) -> Bool {
        run(["set", name, "\(controlKey)=\(peer)"]) != nil
    }

    /// Labels the session with the peer it came from (`varnick-origin`), or with none (`k=` removes a label): a pane moved into another tab takes that tab's origin
    /// (`PaneMove.origin`). False when zmx refused, as when the session is gone.
    public static func setOrigin(_ name: String, to peer: String?) -> Bool {
        run(["set", name, "\(originKey)=\(peer ?? "")"]) != nil
    }

    /// Gives control back to the session's host: no label names a Mac (`k=` removes a label), then every
    /// client is detached, in that order like a take over, so a client that sees its exit finds the
    /// session labelled for nobody else. False when zmx refused the label, as when the session is gone.
    public static func release(_ name: String) -> Bool {
        guard run(["set", name, "\(controlKey)="]) != nil else { return false }
        detachClients(of: name)
        return true
    }

    /// Types `text` into the pane's session as a bracketed paste and then presses Return, which is how a voice session takes a later request
    /// (option 09 of `listening-never-answers`). The Return is a call of its own after `pause`, as the spike sent it: a Return inside the paste
    /// would be part of it. `text` must hold no control byte (`VoicePaste.line`). It needs no client and no view. Blocks, so never on the main
    /// thread. False when zmx refused, as when the session is gone.
    public static func paste(_ text: String, into id: UUID, pause: TimeInterval = 0.4) -> Bool {
        let name = sessionName(id)
        guard run(["send", name, "\u{1b}[200~" + text + "\u{1b}[201~"]) != nil else { return false }
        Thread.sleep(forTimeInterval: pause)
        return run(["send", name, "\r"]) != nil
    }

    /// Detaches every client of the session. zmx detaches only from inside a session, so the
    /// command runs with the session's name in its environment.
    public static func detachClients(of name: String) {
        _ = run(["detach"], environment: ["ZMX_SESSION": name])
    }

    /// What the relay execs `zmx attach` with for a peer's pane: the incoming environment without
    /// the variables that change which session a command acts on, and with the two a Varnick
    /// pane sets (no detach key: a detach would look like the pane ending).
    static func relayAttachEnvironment(from environment: [String: String]) -> [String: String] {
        var result = environment
        result["ZMX_SESSION"] = nil
        result["ZMX_SESSION_PREFIX"] = nil
        result["ZMX_DIR"] = directory
        result["ZMX_NO_DETACH_KEY"] = "1"
        return result
    }

    /// The pane id a session name spells; nil for any other name.
    public static func paneID(_ name: String) -> UUID? {
        guard name.hasPrefix(namePrefix), let id = UUID(uuidString: String(name.dropFirst(namePrefix.count))),
              sessionName(id) == name else { return nil }
        return id
    }

    /// Varnick's own zmx commands get an environment built here, not the inherited one: a Varnick
    /// restarted from inside a pane inherits ZMX_SESSION, and the user's shell may set
    /// ZMX_SESSION_PREFIX, and both change which session a command acts on.
    private static var toolEnvironment: [String: String] {
        ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "ZMX_DIR": directory]
    }

    /// Standard output of a zmx command, nil when it failed.
    /// `timeout` ends zmx if it hasn't finished by then, and the result is nil.
    private static func run(_ arguments: [String], environment extra: [String: String] = [:], timeout: TimeInterval? = nil) -> String? {
        guard let binary else { return nil }
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.environment = toolEnvironment.merging(extra) { _, new in new }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Not waitUntilExit: it spins the calling thread's run loop, and on the main thread that
        // re-enters SwiftUI mid-update.
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { return nil }
        if let timeout {
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if process.isRunning { process.terminate() } }
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        ended.wait()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
