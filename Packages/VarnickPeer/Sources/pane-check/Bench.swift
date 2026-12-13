import Foundation
import VarnickPeer

// `make bench-panes`: what the twice-a-second checks of their files cost the main thread with 30 working Claude panes, over made-up panes in a
// scratch folder with no Varnick. A writer thread appends entries to each pane's transcript; the main thread runs a 0.5 s timer a pane, all
// started together as a launch's restored panes are, with the checks in its body, and its own CPU time is read each half second.

/// One pane's checks as `ClaudeSession` runs them in its timer's body (`checkConversation`, `checkTurn` with `checkMessage`, `checkRename`):
/// the same stats, reads and parses in the same order, less what the pane does with what they find.
final class InlinePane {
    let id: UUID
    private var conversationStamp: Date?
    private var recordedTurn: PaneTurn?
    private var transcriptStamp: Date?
    private var messageKnown = false
    private var messageStamp: Date?
    private var renameStamp: Date?
    private var transcriptPath: (path: String, sessionFileDate: Date?)?
    private(set) var turn: PaneTurn?
    /// The checks that found the transcript changed.
    private(set) var entriesRead = 0

    init(id: UUID) { self.id = id }

    func tick() {
        checkConversation()
        checkTurn()
        checkRename()
    }

    private func checkConversation() {
        let file = PaneFolder.sessionFile(for: id)
        guard let stamp = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
              stamp != conversationStamp,
              let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["session_id"] as? String != nil else { return }
        conversationStamp = stamp
    }

    private func checkTurn() {
        checkMessage()
        guard let stamp = PaneFolder.modificationDate(PaneFolder.turnFile(for: id).path) else { return }
        let fileChanged = stamp != recordedTurn?.since
        let transcriptPath = currentTranscriptPath()
        let transcriptDate = transcriptPath.flatMap(PaneFolder.modificationDate)
        guard fileChanged || transcriptDate != transcriptStamp,
              let recorded = fileChanged ? PaneFolder.recordedTurn(for: id) : recordedTurn else { return }
        recordedTurn = recorded
        transcriptStamp = transcriptDate
        turn = PaneFolder.corrected(recorded, for: id, transcriptPath: transcriptPath)
    }

    private func checkMessage() {
        let stamp = PaneFolder.modificationDate(PaneFolder.messageFile(for: id).path)
        guard !messageKnown || stamp != messageStamp else { return }
        messageStamp = stamp
        messageKnown = true
        _ = stamp == nil ? nil : PaneFolder.message(for: id)
    }

    private func checkRename() {
        guard let path = currentTranscriptPath(), let date = PaneFolder.modificationDate(path), date != renameStamp else { return }
        renameStamp = date
        guard TranscriptReader.tailTitles(path: path) != nil else { return }
        entriesRead += 1
    }

    private func currentTranscriptPath() -> String? {
        let date = PaneFolder.modificationDate(PaneFolder.sessionFile(for: id).path)
        if let cached = transcriptPath, cached.sessionFileDate == date { return cached.path }
        guard let path = PaneFolder.transcriptPath(for: id) else { return nil }
        transcriptPath = (path, date)
        return path
    }
}

/// Transcript entries shaped and sized like Claude Code's: by length, about 55% under 500 bytes, 20% under 2 KB, 20% under 8 KB, 4% under
/// 32 KB and 1% above (counted over the last 2 MB of four working sessions' transcripts, 2026-12).
struct EntryMaker {
    private var seed: UInt64
    private let stamps: ISO8601DateFormatter = {
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return dates
    }()
    private static let prose = "The build finished and the checks are clean; the next step reads the file again and compares it.\\n"

    init(seed: UInt64) { self.seed = seed }

    mutating func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed >> 33
    }

    mutating func line(at date: Date = Date()) -> Data {
        let roll = next() % 100
        let size = roll < 55 ? 80 + Int(next() % 400) : roll < 75 ? 500 + Int(next() % 1500) : roll < 95 ? 2000 + Int(next() % 6000)
            : roll < 99 ? 8000 + Int(next() % 24000) : 32000 + Int(next() % 30000)
        let text = String(repeating: Self.prose, count: max(1, size / (Self.prose.utf8.count - 1)))
        let common = #""parentUuid":"\#(UUID().uuidString)","isSidechain":false,"userType":"external","cwd":"/work/project","sessionId":"s","version":"2.1.300","gitBranch":"main","uuid":"\#(UUID().uuidString)","timestamp":"\#(stamps.string(from: date))""#
        let entry: String
        switch next() % 20 {
        case 0 ..< 9:
            entry = #"{\#(common),"type":"assistant","message":{"role":"assistant","model":"m","content":[{"type":"text","text":"\#(text)"}]}}"#
        case 9 ..< 17:
            entry = #"{\#(common),"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"\#(text)"}]}}"#
        default:
            entry = #"{\#(common),"type":"system","subtype":"note","content":"\#(text)"}"#
        }
        return Data((entry + "\n").utf8)
    }
}

/// The scratch panes of a run: each with a session file, a turn file saying working and a transcript of about 1 MB.
struct BenchPanes {
    let folder: URL
    let ids: [UUID]
    let transcripts: [URL]

    init(count: Int) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pane-bench-\(UUID().uuidString)", isDirectory: true)
        SupportFolder.url = folder
        let transcriptFolder = folder.appendingPathComponent("transcripts", isDirectory: true)
        try FileManager.default.createDirectory(at: transcriptFolder, withIntermediateDirectories: true)
        var maker = EntryMaker(seed: 7)
        var body = Data()
        while body.count < 1_000_000 { body.append(maker.line(at: Date().addingTimeInterval(-600))) }
        ids = (0 ..< count).map { _ in UUID() }
        transcripts = ids.map { transcriptFolder.appendingPathComponent($0.uuidString.lowercased() + ".jsonl") }
        for (id, transcript) in zip(ids, transcripts) {
            try FileManager.default.createDirectory(at: PaneFolder.url(for: id), withIntermediateDirectories: true)
            try body.write(to: transcript)
            let session = ["session_id": id.uuidString.lowercased(), "transcript_path": transcript.path]
            try JSONSerialization.data(withJSONObject: session).write(to: PaneFolder.sessionFile(for: id))
            PaneFolder.writeTurn(.working, for: id)
        }
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

/// Appends entries to every transcript until stopped: each pane on its own clock, `everyTick` at four bursts a second (every check finds a
/// change, the worst case), otherwise a burst about every 3.5 s (about one check in seven finds one, as counted on working sessions).
final class BenchWriter: @unchecked Sendable {
    private let transcripts: [URL]
    private let everyTick: Bool
    private let lock = NSLock()
    private var stopped = false
    private let done = DispatchSemaphore(value: 0)

    init(transcripts: [URL], everyTick: Bool) {
        self.transcripts = transcripts
        self.everyTick = everyTick
    }

    func start() {
        Thread.detachNewThread { [self] in
            var maker = EntryMaker(seed: 11)
            let handles = transcripts.compactMap { try? FileHandle(forWritingTo: $0) }
            for handle in handles { _ = try? handle.seekToEnd() }
            var due = handles.map { _ in Date().addingTimeInterval(Double(maker.next() % 1000) / 1000) }
            while !isStopped {
                let now = Date()
                for (index, handle) in handles.enumerated() where due[index] <= now {
                    for _ in 0 ..< 1 + Int(maker.next() % 3) { try? handle.write(contentsOf: maker.line()) }
                    due[index] = now.addingTimeInterval(everyTick ? 0.25 : 1 + Double(maker.next() % 5000) / 1000)
                }
                Thread.sleep(forTimeInterval: 0.01)
            }
            for handle in handles { try? handle.close() }
            done.signal()
        }
    }

    private var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
        done.wait()
    }
}

/// The calling thread's own CPU time.
func threadNanoseconds() -> UInt64 {
    var time = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
    return UInt64(time.tv_sec) * 1_000_000_000 + UInt64(time.tv_nsec)
}

func nanoseconds() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

/// What the main thread spent over a run, in ms: each second, and in the half second it spent most.
struct MainThreadCost {
    var aSecond: Double
    var worstHalfSecond: Double
}

/// Runs `count` 0.5 s timers on the main run loop, each calling `tick` with its pane's number, for a second unmeasured (the first looks read
/// every file, as a launch does) and then `seconds` measured. A half second is from one firing of the first pane's timer to the next.
@MainActor
func run(panes count: Int, seconds: Double, tick: @escaping @MainActor (Int) -> Void) -> MainThreadCost {
    var measuredFrom: UInt64?
    var roundFrom: UInt64 = 0
    var worst: UInt64 = 0
    let warm = Date().addingTimeInterval(1)
    let timers = (0 ..< count).map { index in
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                if index == 0, Date() >= warm {
                    let now = threadNanoseconds()
                    if measuredFrom == nil { measuredFrom = now } else { worst = max(worst, now - roundFrom) }
                    roundFrom = now
                }
                tick(index)
            }
        }
    }
    RunLoop.main.run(until: warm.addingTimeInterval(seconds + 0.25))
    timers.forEach { $0.invalidate() }
    let spent = roundFrom - (measuredFrom ?? roundFrom)
    return MainThreadCost(aSecond: Double(spent) / 1e6 / seconds, worstHalfSecond: Double(worst) / 1e6)
}

@MainActor
func bench(arguments: [String]) throws {
    func value(_ flag: String, _ fallback: Double) -> Double {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil } ?? fallback
    }
    let count = Int(value("--panes", 30)), seconds = value("--seconds", 10)
    func line(_ name: String, _ cost: MainThreadCost, _ note: String = "") -> String {
        "    " + name.padding(toLength: 26, withPad: " ", startingAt: 0)
            + String(format: "main thread %6.2f ms a second, %6.2f ms in its worst half second", cost.aSecond, cost.worstHalfSecond) + note
    }
    print("pane-bench: \(count) working panes, a 0.5 s timer each on the main thread, \(Int(seconds)) s a run")
    print(line("the timers alone:", run(panes: count, seconds: min(seconds, 3)) { _ in }))
    for everyCheck in [false, true] {
        print(everyCheck ? "  an entry before every check:" : "  a working session's pace, an entry before about one check in seven:")
        let panes = try BenchPanes(count: count)
        defer { panes.remove() }
        let inline = panes.ids.map(InlinePane.init)
        let writer = BenchWriter(transcripts: panes.transcripts, everyTick: everyCheck)
        writer.start()
        let cost = run(panes: count, seconds: seconds) { index in inline[index].tick() }
        writer.stop()
        print(line("checks in the timer:", cost, ", \(inline.reduce(0) { $0 + $1.entriesRead }) checks read an entry"))
    }
    let panes = try BenchPanes(count: 1)
    defer { panes.remove() }
    let pane = InlinePane(id: panes.ids[0])
    pane.tick()
    var started = nanoseconds()
    for _ in 0 ..< 2000 { pane.tick() }
    let quiet = Double(nanoseconds() - started) / 1e3 / 2000
    var maker = EntryMaker(seed: 13)
    var reading: UInt64 = 0
    if let handle = try? FileHandle(forWritingTo: panes.transcripts[0]) {
        _ = try? handle.seekToEnd()
        for _ in 0 ..< 300 {
            try? handle.write(contentsOf: maker.line())
            started = nanoseconds()
            pane.tick()
            reading += nanoseconds() - started
        }
        try? handle.close()
    }
    print(String(format: "  one pane's checks: %.0f us with nothing changed, %.0f us after an entry", quiet, Double(reading) / 1e3 / 300))
}
