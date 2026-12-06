import AppKit
import Combine
import VarnickPeer

// Watches (slice f of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens`; ADR 0054): a command a session asked Varnick to keep, whose printed lines
// Varnick drops onto that session's channel as events. A stream runs in a zmx session of its own (`varnick-watch-<id>`), appending to a file in the watch's folder,
// so a Varnick restart cuts nothing and loses no line; a poll is run by Varnick every so often. The rules (lines, filter, baseline, folding, the cap, the route,
// the backoff) are `VarnickPeer`'s Watch*.swift, checked by `make check-watches`; this file is the running Varnick's half: the file of watches, the one-second tick,
// the reads and starts that block (off the main actor), delivery onto the pane's queue, the gone session and what it raises. The tools are `WatchMCP` (relay) and
// `WatchAccess` (here); the rules for a reader are in docs/agents/where-it-breaks.md, Watches, and ADR 0054.

/// What a tick asks of the blocking work, and what it brings back. Sendable values only: the work runs off the main actor.
private struct StreamStart: Sendable {
    var name: String
    var labels: String
    var folder: WatchFolder
    var directory: String
    var command: String
    var shell: String
    var shellArguments: [String]
    var environment: [String]
}

private struct StreamJob: Sendable {
    var id: UUID
    var folder: WatchFolder
    var offset: Int
    var filter: String?
    /// The session is known gone (a listing taken after it started lacks it) and left no exit file: report its end as one the watch did not see.
    var declareExit: Bool
    var start: StreamStart?
    /// The place already read and saved, below which the file's disk is given back, and the place it is given back to so far (`WatchFolder.releaseRead`).
    var saved: Int
    var releasedTo: Int
}

private struct StreamOutcome: Sendable {
    var lines: [String] = []
    var end: Int
    /// The command ended: its status when the exit file said, and the end of its error output.
    var exited: (status: Int32?, tail: String)?
    var startAttempted = false
    /// Why a start did not make a running session, nil when it did (or none was tried).
    var startFailure: String?
    var releasedTo = 0
}

private struct PollJob: Sendable {
    var id: UUID
    var folder: WatchFolder
    var directory: String
    var command: String
    var shell: String
    var environment: [String: String]
    var filter: String?
}

private struct PollOutcome: Sendable {
    var result: WatchPoll.Result
    var hits: Int
    /// The lines of the event the run left held, 0 when it had nothing to report.
    var eventLines = 0
    /// Why the run could not be kept (its event and seen lines are written in the job, off the main actor), nil when it was.
    var recordFailure: String?
}

/// What a watch's held events need done, off the main actor: read them, trim them to the limit and, when the route takes events, send what the fold says.
private struct DeliverJob: Sendable {
    var id: UUID
    var folder: WatchFolder
    var pane: UUID
    var name: String
    var project: String
    var sendNow: Bool
    var sentAt: [Date]
    var now: Date
}

private struct HeldEvent: Sendable {
    var key: String
    var event: WatchEvent
}

private struct DeliverOutcome: Sendable {
    /// Nothing was held at all.
    var empty = false
    var lost = 0
    /// Lines still held after the pass.
    var remaining = 0
    /// Lines put on the pane's channel, nil when nothing was sent.
    var sentLines: Int?
    var queueFailed = false
    /// What is held, for an automation's run (only when the route says the session is gone).
    var held: [HeldEvent] = []
}

/// The two marks of a pane's channel server, read together off the main actor once a tick.
private struct PaneMarks: Sendable {
    var channelUp: Bool
    var knowsEvents: Bool
    var at: Date
}

/// The blocking work, run off the main actor.
private enum WatchWork {
    /// The most one read takes of a stream's file, so one burst never holds a tick.
    static let readLimit = 4 << 20

    static func readNew(folder: WatchFolder, offset: Int, filter: String?) -> (lines: [String], end: Int) {
        guard let handle = try? FileHandle(forReadingFrom: folder.out) else { return ([], offset) }
        defer { try? handle.close() }
        let size = Int((try? handle.seekToEnd()) ?? 0)
        let start = offset > size || offset < 0 ? 0 : offset
        guard size > start else { return ([], start) }
        let take = min(size - start, readLimit)
        guard (try? handle.seek(toOffset: UInt64(start))) != nil, let data = try? handle.read(upToCount: take) else { return ([], start) }
        var read = WatchLines.complete(in: data, from: 0)
        // A line with no end in a whole read is taken as it is, so nothing waits for ever on one that never ends.
        if read.end == 0, take == readLimit {
            read = WatchLines.Read(lines: [WatchLines.cut(String(decoding: data, as: UTF8.self))], end: data.count)
        }
        let expression = filter.flatMap { try? NSRegularExpression(pattern: $0) }
        let kept = read.lines.filter { line in
            guard let expression else { return true }
            return expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
        }
        return (kept, start + read.end)
    }

    @concurrent static func deliver(_ job: DeliverJob) async -> DeliverOutcome {
        let folder = job.folder
        var held = folder.events()
        // An event with no lines says nothing: it is dropped, never sent and never counted.
        let empty = held.filter { $0.event.lines.isEmpty }
        if !empty.isEmpty {
            folder.remove(keys: empty.map(\.key))
            held = held.filter { !$0.event.lines.isEmpty }
        }
        var outcome = DeliverOutcome()
        guard !held.isEmpty else {
            outcome.empty = true
            return outcome
        }
        outcome.lost = folder.trimHeld()
        let kept = outcome.lost > 0 ? folder.events() : held
        outcome.remaining = kept.reduce(0) { $0 + $1.event.lines.count }
        guard job.sendNow else {
            outcome.held = kept.map { HeldEvent(key: $0.key, event: $0.event) }
            return outcome
        }
        guard case .send(let message) = WatchFold.plan(held: kept.map(\.event), sentAt: job.sentAt, now: job.now) else { return outcome }
        do {
            try MessageQueue.enqueue(SessionMessage.Queued(fromWatch: job.name, fromProject: job.project, text: message.text), for: job.pane)
        } catch {
            outcome.queueFailed = true
            return outcome
        }
        folder.remove(keys: kept.map(\.key))
        outcome.sentLines = message.lines
        outcome.remaining = 0
        return outcome
    }

    @concurrent static func marks(of panes: [UUID], at now: Date) async -> [UUID: PaneMarks] {
        var found: [UUID: PaneMarks] = [:]
        for pane in panes {
            found[pane] = PaneMarks(channelUp: MessageQueue.receives(pane, now: now), knowsEvents: MessageQueue.receivesWatchEvents(pane, now: now), at: now)
        }
        return found
    }

    @concurrent static func stream(_ job: StreamJob) async -> StreamOutcome {
        let folder = job.folder
        // What was read and saved earlier is given back on disk first, so a watch that runs for months holds only what it has not read.
        let released = folder.releaseRead(upTo: job.saved, releasedTo: job.releasedTo)
        // The exit file first: a command that ended has written all it will, so the read after it is the last.
        let status = WatchStream.exitStatus(in: folder)
        let exitFilePresent = FileManager.default.fileExists(atPath: folder.exit.path)
        let read = readNew(folder: folder, offset: job.offset, filter: job.filter)
        var outcome = StreamOutcome(lines: read.lines, end: read.end)
        outcome.releasedTo = released
        if exitFilePresent || job.declareExit {
            outcome.exited = (status, WatchStream.errorTail(in: folder))
            try? FileManager.default.removeItem(at: folder.exit)
            return outcome
        }
        guard let start = job.start else { return outcome }
        outcome.startAttempted = true
        try? FileManager.default.removeItem(at: folder.exit)
        // Each run's error output starts empty, so an exit's words are this run's and the file never grows past one run's.
        try? Data().write(to: folder.err)
        guard let command = Zmx.attachCommand(named: start.name, labels: start.labels, running: "/bin/sh",
                                              ["-c", WatchStream.script, "watch"] + WatchStream.arguments(folder: start.folder, directory: start.directory, shell: start.shell,
                                                                                                          shellArguments: start.shellArguments, command: start.command,
                                                                                                          sweepTerminal: true)) else {
            outcome.startFailure = "zmx isn't next to Varnick: build with make"
            return outcome
        }
        switch ZmxDetached.start(command, named: start.name, environment: start.environment, directory: start.folder.url.path, ready: { $0.contains(start.labels) }) {
        case .running: break
        case .notStarted: outcome.startFailure = "zmx couldn't be started"
        case .timedOut: outcome.startFailure = "the watch's zmx session didn't start"
        case .clientExited: outcome.startFailure = "the watch's zmx session ended as it started"
        }
        return outcome
    }

    @concurrent static func poll(_ job: PollJob) async -> PollOutcome {
        let state = PollStateFile.read(in: job.folder)
        // The script ends the command's whole tree at the limit; the process timeout is only the backstop for a script that did not.
        let result = await Subprocess.run("/bin/sh", ["-c", WatchPollScript.script, "watch"] + WatchPollScript.arguments(directory: job.directory, limit: Int(WatchLimits.pollTimeout), shell: job.shell,
                                                                                                                       shellArguments: ["-l", "-i", "-c"], command: job.command),
                                          environment: job.environment, timeout: WatchLimits.pollTimeout + 30)
        let expression = job.filter.flatMap { try? NSRegularExpression(pattern: $0) }
        let matching: (String) -> Bool = { line in
            guard let expression else { return true }
            return expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
        }
        if result.launchFailed || result.timedOut || result.status != 0 {
            let output = result.error.isEmpty ? result.output : result.error
            let message = WatchPoll.failureMessage(status: result.status, output: output, timedOut: result.timedOut || result.status == WatchPollScript.timedOutStatus,
                                                   launchFailed: result.launchFailed)
            return recorded(PollOutcome(result: WatchPoll.failed(message, state: state), hits: 0), job)
        }
        let recovering = state.lastError != nil
        let done = WatchPoll.succeeded(output: result.output, state: state, now: Date(), matching: matching)
        return recorded(PollOutcome(result: done, hits: done.events.count - (recovering ? 1 : 0)), job)
    }

    /// The event (when the run has something to report) and the seen lines go first, then the record: a restart between them loses nothing and repeats nothing. It reads
    /// the seen file, so it is done here, off the main actor.
    private static func recorded(_ outcome: PollOutcome, _ job: PollJob) -> PollOutcome {
        var outcome = outcome
        let at = Date()
        do { try PollStateFile.record(outcome.result, at: at, in: job.folder) } catch {
            outcome.recordFailure = "Varnick couldn't keep the poll's run: \(error.localizedDescription)"
            return outcome
        }
        outcome.eventLines = outcome.result.eventToKeep(at: at)?.lines.count ?? 0
        return outcome
    }
}

@MainActor
final class WatchManager: ObservableObject {
    static let shared = WatchManager()

    /// The watches, in the order they were made.
    @Published private(set) var watches: [Watch] = []
    /// Why nothing runs or is saved, nil when the file reads (or is not there yet).
    @Published private(set) var problem: String?
    /// The last write that failed, shown beside the list.
    @Published private(set) var writeError: String?

    private var counter = 1
    private let url: URL
    private weak var model: LauncherModel?
    private var ticker: Task<Void, Never>?
    private var dirty = false
    /// Watches with a blocking job running, so a tick never starts a second.
    private var busy: Set<UUID> = []
    /// When each watch's messages went in the last minute (`WatchFold.plan`), in memory only: a restart starts the count again.
    private var sent: [UUID: [Date]] = [:]
    private var goneReasons: [UUID: WatchRoute.GoneReason] = [:]
    private var lastRunStart: [UUID: Date] = [:]
    /// The held lines each watch has, as last counted (`WatchTally`), and the watches a pass over them is running for.
    @Published private(set) var held: [UUID: WatchTally] = [:]
    private var delivering: Set<UUID> = []
    private var lastPass: [UUID: Date] = [:]
    /// The panes' channel marks, read off the main actor once a tick.
    private var marks: [UUID: PaneMarks] = [:]
    private var marksInFlight = false
    /// How far each stream's file has been given back on disk, in memory only (a restart gives back from the start again, which costs nothing where it already is).
    private var released: [UUID: Int] = [:]
    /// A pass over a quiet watch's held events, which only trims and decides about an automation, is made this seldom.
    private static let quietPass: TimeInterval = 5
    private static let marksFresh: TimeInterval = 10
    /// The names zmx lists, and when they were listed.
    private var listing: (names: Set<String>, at: Date)?
    private var listingInFlight = false
    private var lastSweep = Date.distantPast
    private static let listingEvery: TimeInterval = 5
    private static let sweepEvery: TimeInterval = 60

    init(url: URL = WatchFile.url(in: SupportFolder.url)) {
        self.url = url
        load()
    }

    // MARK: The file

    func load() {
        let result = WatchFile.read(at: url)
        problem = result.problem
        guard problem == nil else {
            watches = []
            return
        }
        var document = result.document
        for index in document.watches.indices where document.watches[index].kind == .stream {
            // An event written after the record was saved says the stream was read past it: no line is read twice.
            let folder = WatchFolder(watch: document.watches[index].id)
            document.watches[index].offset = folder.recoveredOffset(recorded: document.watches[index].offset)
        }
        watches = document.watches
        counter = max(document.next, (document.watches.map(\.number).max() ?? 0) + 1)
    }

    @discardableResult
    private func save() -> Bool {
        guard problem == nil else { return false }
        dirty = false
        do {
            try WatchFile.write(WatchDocument(next: counter, watches: watches), to: url)
            writeError = nil
            return true
        } catch {
            writeError = "The watches file couldn't be written: \(error.localizedDescription)"
            return false
        }
    }

    func watch(_ id: UUID) -> Watch? { watches.first { $0.id == id } }

    func watch(label: String) -> Watch? {
        let wanted = label.trimmingCharacters(in: .whitespaces).lowercased()
        return watches.first { $0.label == wanted }
    }

    /// Changes one watch and marks the file to be written at the end of the tick.
    private func update(_ id: UUID, _ change: (inout Watch) -> Void) {
        guard let index = watches.firstIndex(where: { $0.id == id }) else { return }
        var copy = watches[index]
        change(&copy)
        guard copy != watches[index] else { return }
        watches[index] = copy
        dirty = true
    }

    // MARK: Making and ending

    /// The next number, taken for a watch about to be added.
    func takeNumber() -> Int {
        defer { counter += 1 }
        return counter
    }

    /// Adds a watch and writes the file. Nil when it was kept, else why not (nothing was started: the folder is made after the file, and a failed write is undone).
    func add(_ watch: Watch) -> String? {
        if let problem { return problem }
        let before = watches
        watches.append(watch)
        guard save() else {
            watches = before
            return writeError ?? "The watches file couldn't be written. Nothing was started."
        }
        do {
            try WatchFolder(watch: watch.id).make()
        } catch {
            watches = before
            save()
            return "The watch's folder couldn't be made: \(error.localizedDescription). Nothing was started."
        }
        held[watch.id] = WatchTally(known: true)
        // The first look comes at once rather than at the next tick.
        tick()
        return nil
    }

    /// The lines a watch holds, as last counted: what `watch_list`, `watch_stop` and Settings say, with no read of the folder.
    func heldLines(of id: UUID) -> Int { held[id]?.lines ?? 0 }

    /// Lines the main actor wrote to a watch's events, which the count and the next pass must know of.
    private func noteHeld(_ id: UUID, adding lines: Int) {
        var tally = held[id] ?? WatchTally()
        tally.added(lines)
        if held[id] != tally { held[id] = tally }
    }

    /// Ends a watch's command, drops what it holds and forgets it: a stop, or an ended watch whose events have all gone.
    func remove(_ id: UUID) {
        guard let found = watch(id) else { return }
        watches.removeAll { $0.id == id }
        save()
        sent[id] = nil
        goneReasons[id] = nil
        lastRunStart[id] = nil
        held[id] = nil
        lastPass[id] = nil
        released[id] = nil
        delivering.remove(id)
        busy.remove(id)
        model?.notifier.clearWatchNotice(id)
        let name = found.sessionName, folder = WatchFolder(watch: id)
        Task.detached(priority: .utility) {
            Zmx.killNow(named: name)
            try? folder.destroy()
        }
    }

    /// The source stops (its command ended or no more polls); events that are held still go.
    private func end(_ id: UUID, why: String, now: Date) {
        guard let found = watch(id), !found.isEnded else { return }
        update(id) {
            $0.endedAt = now
            $0.endedWhy = why
        }
        if found.kind == .stream {
            let name = found.sessionName
            Task.detached(priority: .utility) { Zmx.killNow(named: name) }
        }
    }

    /// A session takes over a watch whose session is gone: its held events and its events from now on come to the taker.
    func retarget(_ id: UUID, to pane: UUID, conversation: String?, title: String, project: String) {
        update(id) {
            $0.pane = pane
            $0.conversation = conversation
            $0.sessionTitle = title
            $0.project = project
            $0.goneSince = nil
            $0.unusableSince = nil
        }
        goneReasons[id] = nil
        model?.notifier.clearWatchNotice(id)
        save()
    }

    func goneReason(of id: UUID) -> WatchRoute.GoneReason? { goneReasons[id] }

    // MARK: The tick

    func start(model: LauncherModel) {
        self.model = model
        guard ticker == nil else { return }
        // What a notice and the "not usable" clock know is not kept across a restart: a pane that is not back yet gets its 10 minutes from now, and a session still gone is
        // told again.
        for watch in watches where watch.goneSince != nil || watch.unusableSince != nil {
            update(watch.id) {
                $0.goneSince = nil
                $0.unusableSince = nil
            }
        }
        if dirty { save() }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    private func tick() {
        guard let model, problem == nil else { return }
        let now = Date()
        refreshListing(now)
        refreshMarks(now)
        for id in watches.map(\.id) { step(id, now: now, model: model) }
        if dirty { save() }
        sweep(now)
    }

    private func step(_ id: UUID, now: Date, model: LauncherModel) {
        guard let w = watch(id) else { return }
        let pane = model.claudePane(w.pane).flatMap { $0.record.host == nil ? $0 : nil }
        // The channel's marks are files: they are read off the main actor (`refreshMarks`), and one not read lately says the channel is not up, which holds events (the
        // decision to call a session gone waits 10 minutes of it).
        let mark = marks[w.pane].flatMap { now.timeIntervalSince($0.at) < Self.marksFresh ? $0 : nil }
        let info = pane.map { WatchRoute.Pane(conversation: $0.record.conversationID, runs: $0.runs(channelLive: mark?.channelUp ?? false), channelUp: mark?.channelUp ?? false,
                                              knowsEvents: mark?.knowsEvents ?? false) }
        let unusable = WatchRoute.unusableSince(previous: w.unusableSince, pane: info, now: now)
        let decision = WatchRoute.decide(saved: w.conversation, pane: info, unusableSince: unusable, now: now)
        update(id) { $0.unusableSince = unusable }
        noteRoute(w, decision, now: now)

        if !w.isEnded {
            if case .at(let date) = w.stop, now >= date { end(id, why: "its stop time came", now: now) }
            else if let finish = w.finishAt, now >= finish { end(id, why: "its first event came", now: now) }
        }
        if let current = watch(id), !current.isEnded {
            switch current.kind {
            case .stream: stepStream(current, now: now)
            case .poll: stepPoll(current, now: now, model: model)
            }
        }
        if let current = watch(id) { deliver(current, decision, now: now, model: model) }
    }

    private func refreshMarks(_ now: Date) {
        guard !marksInFlight else { return }
        let panes = Array(Set(watches.map(\.pane)))
        guard !panes.isEmpty else { return }
        marksInFlight = true
        Task { [weak self] in
            let found = await WatchWork.marks(of: panes, at: now)
            guard let self else { return }
            self.marksInFlight = false
            self.marks = found
        }
    }

    // MARK: The route

    private func noteRoute(_ w: Watch, _ decision: WatchRoute.Decision, now: Date) {
        switch decision {
        case .gone(let reason):
            guard w.goneSince == nil else { return }
            update(w.id) { $0.goneSince = now }
            goneReasons[w.id] = reason
            let line = "Watch \"\(w.name)\" (\(w.label)) has no session: \(reason.words). It holds its newest lines; a session can take it with watch_take, or stop it in Settings › Automations."
            model?.notifier.raiseWatchNotice(w.id, line: line)
        case .deliver, .hold:
            guard w.goneSince != nil else { return }
            update(w.id) { $0.goneSince = nil }
            goneReasons[w.id] = nil
            model?.notifier.clearWatchNotice(w.id)
        }
    }

    // MARK: Delivery

    /// The pass over a watch's held events: the reads, the trim, the sending and the removing are made off the main actor (`WatchWork.deliver`); this decides whether one is
    /// needed (a watch with nothing held costs no read at all) and takes in what it did.
    private func deliver(_ w: Watch, _ decision: WatchRoute.Decision, now: Date, model: LauncherModel) {
        let tally = held[w.id] ?? WatchTally()
        guard tally.needsPass || w.isEnded, !delivering.contains(w.id) else { return }
        var sendNow = false
        if case .deliver = decision { sendNow = true }
        // A pass that cannot send only trims and may start an automation: no need to read every second.
        if !sendNow, tally.known, now.timeIntervalSince(lastPass[w.id] ?? .distantPast) < Self.quietPass { return }
        lastPass[w.id] = now
        let recent = (sent[w.id] ?? []).filter { now.timeIntervalSince($0) < 60 }
        sent[w.id] = recent
        var started = tally
        started.beginPass()
        if held[w.id] != started { held[w.id] = started }
        delivering.insert(w.id)
        let job = DeliverJob(id: w.id, folder: WatchFolder(watch: w.id), pane: w.pane, name: w.name, project: w.project, sendNow: sendNow, sentAt: recent, now: now)
        Task { [weak self] in
            let outcome = await WatchWork.deliver(job)
            self?.applyDelivery(job, decision, outcome, model: model)
        }
    }

    private func applyDelivery(_ job: DeliverJob, _ decision: WatchRoute.Decision, _ outcome: DeliverOutcome, model: LauncherModel) {
        delivering.remove(job.id)
        guard let w = watch(job.id) else { return }
        let now = Date()
        var tally = held[job.id] ?? WatchTally()
        tally.finishPass(remaining: outcome.remaining)
        if held[job.id] != tally { held[job.id] = tally }
        // Nothing is held and the source has stopped: the watch is done.
        if outcome.empty {
            if w.isEnded { remove(w.id) }
            return
        }
        if outcome.lost > 0 { update(w.id) { $0.dropped += outcome.lost } }
        if outcome.queueFailed {
            update(w.id) { $0.lastError = "Varnick couldn't queue an event for the session" }
            return
        }
        if let lines = outcome.sentLines {
            sent[w.id] = ((sent[w.id] ?? []).filter { now.timeIntervalSince($0) < 60 }) + [now]
            update(w.id) {
                $0.delivered += lines
                $0.lastEvent = now
                if $0.lastError == "Varnick couldn't queue an event for the session" { $0.lastError = nil }
            }
            return
        }
        if case .gone = decision { startAutomation(for: w, held: outcome.held, now: now, model: model) }
    }

    /// A watch whose session is gone starts the automation it names, once per batch of held events, which are put in a file the run is told of (never in its prompt).
    /// Refused unless the user turned it on, the automation is there and its run would not skip permission checks; a refusal is said on the watch and its events stay held.
    private func startAutomation(for w: Watch, held: [HeldEvent], now: Date, model: LauncherModel) {
        guard case .automation(let automationID) = w.whenGone else { return }
        guard now.timeIntervalSince(lastRunStart[w.id] ?? .distantPast) >= 60 else { return }
        let automation = model.automations.automation(automationID)
        let refusal = WatchAutomation.refusal(switchOn: Settings.shared.watchesStartAutomations, exists: automation != nil, enabled: automation?.enabled ?? true,
                                              skipsPermissions: automation.map { LauncherModel.permissions(for: $0).skip } ?? false)
        if let refusal {
            update(w.id) { $0.lastError = "Its automation was not started: " + refusal.words }
            return
        }
        guard let automation, model.runNowRefusal(of: automationID) == nil else { return }
        let lines = held.flatMap(\.event.lines)
        guard !lines.isEmpty else { return }
        let folder = WatchFolder(watch: w.id)
        guard let file = try? folder.writeRunFile(lines: lines, at: now) else {
            update(w.id) { $0.lastError = "The events couldn't be written for the automation's run" }
            return
        }
        let run = model.startRun(of: automation, slot: now, late: false, manual: true, now: now, addingToPrompt: WatchAutomation.addedLine(file: file.path))
        model.taskRuns.record([run])
        lastRunStart[w.id] = now
        if run.state == .couldntStart {
            update(w.id) { $0.lastError = "Its automation's run couldn't start" + (run.detail.map { ": \($0)" } ?? "") }
            try? FileManager.default.removeItem(at: file)
            return
        }
        folder.remove(keys: held.map(\.key))
        if var tally = self.held[w.id] {
            tally.removed(lines.count)
            self.held[w.id] = tally
        }
        update(w.id) {
            $0.delivered += lines.count
            $0.lastEvent = now
            $0.lastError = nil
        }
    }

    // MARK: A stream

    private func shell() -> String { ClaudeSession.claudeShell }

    private func stepStream(_ w: Watch, now: Date) {
        guard !busy.contains(w.id) else { return }
        let named = w.sessionName
        let running = listing?.names.contains(named)
        var declareExit = false
        var start: StreamStart?
        if let startedAt = w.startedAt {
            // A listing taken after the start that lacks the session, and no exit file: it was ended without saying how.
            if let listing, listing.at > startedAt.addingTimeInterval(1), running == false,
               !FileManager.default.fileExists(atPath: WatchFolder(watch: w.id).exit.path) {
                declareExit = true
            }
        } else if now >= (w.nextStart ?? .distantPast) {
            guard Zmx.isAvailable else {
                update(w.id) { $0.lastError = "zmx isn't next to Varnick, so a stream can't be kept: build with make" }
                return
            }
            let folder = WatchFolder(watch: w.id)
            let shell = self.shell()
            start = StreamStart(name: named, labels: "varnick-watch=\(w.id.uuidString.lowercased())", folder: folder, directory: w.folder, command: w.command, shell: shell,
                                shellArguments: ["-l", "-i", "-c"], environment: ClaudeSession.paneStart(shell: shell) + Zmx.paneEnvironment)
        } else {
            // Waiting out the backoff after an exit: the exit's last lines were read with it.
            return
        }
        busy.insert(w.id)
        // What was read is given back on disk only once the place is saved: a failed save leaves it all to be read again after a restart.
        let job = StreamJob(id: w.id, folder: WatchFolder(watch: w.id), offset: w.offset, filter: w.filter, declareExit: declareExit, start: start,
                            saved: writeError == nil ? w.offset : 0, releasedTo: released[w.id] ?? 0)
        Task { [weak self] in
            let outcome = await WatchWork.stream(job)
            self?.applyStream(job, outcome)
        }
    }

    private func applyStream(_ job: StreamJob, _ outcome: StreamOutcome) {
        busy.remove(job.id)
        guard let w = watch(job.id), !w.isEnded else { return }
        if outcome.releasedTo != (released[w.id] ?? 0) { released[w.id] = outcome.releasedTo }
        let now = Date()
        var changed = false
        var gotLines = false
        if outcome.end != w.offset || !outcome.lines.isEmpty {
            // The event goes first, with the place it ends at, so a Varnick that stops before the record is saved still moves on past it.
            if !outcome.lines.isEmpty {
                do {
                    try job.folder.write(WatchEvent(lines: outcome.lines, arrived: now, end: outcome.end))
                } catch {
                    update(w.id) { $0.lastError = "Varnick couldn't keep an event: \(error.localizedDescription)" }
                    return
                }
                gotLines = true
                noteHeld(w.id, adding: outcome.lines.count)
            }
            update(w.id) {
                $0.offset = outcome.end
                if gotLines {
                    $0.lastError = nil
                    if case .afterFirst = $0.stop, $0.finishAt == nil { $0.finishAt = now.addingTimeInterval(WatchLimits.finishAfter) }
                }
            }
            changed = true
        }
        if let exited = outcome.exited {
            let ranFor = w.startedAt.map { now.timeIntervalSince($0) } ?? 0
            let failures = WatchBackoff.failures(previous: w.failures, ranFor: ranFor)
            let words = exited.status.map { "exit \($0)" } ?? "the command ended and Varnick did not see how"
            let message = words + (exited.tail.isEmpty ? "" : ": " + exited.tail)
            // Each exit is one error event, even the same one again: a stream that keeps dying never looks quiet (the rate caps and the backoff bound how many).
            if (try? job.folder.write(WatchEvent(lines: ["WATCH ERROR: \(message)"], arrived: now, end: outcome.end))) != nil { noteHeld(w.id, adding: 1) }
            update(w.id) {
                $0.startedAt = nil
                $0.failures = failures
                $0.nextStart = now.addingTimeInterval(WatchBackoff.wait(afterFailures: failures))
                $0.lastError = message
            }
            changed = true
        }
        if outcome.startAttempted {
            if let failure = outcome.startFailure {
                let failures = w.failures + 1
                if (try? job.folder.write(WatchEvent(lines: ["WATCH ERROR: \(failure)"], arrived: now, end: outcome.end))) != nil { noteHeld(w.id, adding: 1) }
                update(w.id) {
                    $0.failures = failures
                    $0.nextStart = now.addingTimeInterval(WatchBackoff.wait(afterFailures: failures))
                    $0.lastError = failure
                }
            } else {
                update(w.id) {
                    $0.startedAt = now
                    $0.nextStart = nil
                }
            }
            changed = true
        }
        if changed { save() }
    }

    // MARK: A poll

    private func stepPoll(_ w: Watch, now: Date, model: LauncherModel) {
        guard !busy.contains(w.id), now >= (w.nextStart ?? .distantPast) else { return }
        busy.insert(w.id)
        let shell = self.shell()
        let environment = Dictionary(ClaudeSession.paneStart(shell: shell).compactMap { entry -> (String, String)? in
            guard let equals = entry.firstIndex(of: "=") else { return nil }
            return (String(entry[..<equals]), String(entry[entry.index(after: equals)...]))
        }, uniquingKeysWith: { _, last in last })
        let job = PollJob(id: w.id, folder: WatchFolder(watch: w.id), directory: w.folder, command: w.command, shell: shell, environment: environment, filter: w.filter)
        Task { [weak self] in
            let outcome = await WatchWork.poll(job)
            self?.applyPoll(job, outcome)
        }
    }

    private func applyPoll(_ job: PollJob, _ outcome: PollOutcome) {
        busy.remove(job.id)
        guard let w = watch(job.id), !w.isEnded else { return }
        let now = Date()
        let result = outcome.result
        // The event (when the run had something to report) and the seen lines were written by the job, before this record: a restart between them loses nothing and repeats nothing.
        if let failure = outcome.recordFailure {
            update(w.id) { $0.lastError = failure }
            return
        }
        if outcome.eventLines > 0 { noteHeld(w.id, adding: outcome.eventLines) }
        update(w.id) {
            $0.nextStart = now.addingTimeInterval(TimeInterval($0.every ?? WatchLimits.defaultPoll))
            $0.lastError = result.state.lastError
            if outcome.hits > 0, case .afterFirst = $0.stop, $0.finishAt == nil { $0.finishAt = now.addingTimeInterval(WatchLimits.finishAfter) }
        }
        save()
    }

    // MARK: What zmx lists, and what no watch owns

    private func refreshListing(_ now: Date) {
        guard !listingInFlight, now.timeIntervalSince(listing?.at ?? .distantPast) >= Self.listingEvery,
              watches.contains(where: { $0.kind == .stream }) || now.timeIntervalSince(lastSweep) >= Self.sweepEvery, Zmx.isAvailable else { return }
        listingInFlight = true
        Task { [weak self] in
            let names = await Self.list()
            guard let self else { return }
            self.listingInFlight = false
            if let names { self.listing = (names, Date()) }
        }
    }

    @concurrent private static func list() async -> Set<String>? { Zmx.listedSessions(timeout: 5) }

    /// A watch's zmx session that no watch in the file owns is ended (a stop whose kill was lost, a start that raced a stop), and a folder no watch owns is removed.
    /// Only while the file reads: with it unreadable nothing is known to be orphaned.
    private func sweep(_ now: Date) {
        guard now.timeIntervalSince(lastSweep) >= Self.sweepEvery, let listing, problem == nil else { return }
        lastSweep = now
        let owned = Set(watches.map(\.sessionName))
        let orphans = listing.names.filter { $0.hasPrefix(Watch.sessionPrefix) && !owned.contains($0) }
        let ids = Set(watches.map { $0.id.uuidString.lowercased() })
        Task.detached(priority: .utility) {
            for name in orphans { Zmx.killNow(named: name) }
            let folders = (try? FileManager.default.contentsOfDirectory(atPath: WatchFolder.root.path)) ?? []
            for name in folders where UUID(uuidString: name) != nil && !ids.contains(name.lowercased()) {
                let folder = WatchFolder.root.appendingPathComponent(name)
                // One made after this look at the list is not an orphan.
                let made = (try? FileManager.default.attributesOfItem(atPath: folder.path)[.creationDate] as? Date) ?? .distantPast
                guard now.timeIntervalSince(made) > 300 else { continue }
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }
}
