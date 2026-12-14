import Foundation

// A download in a page pane that the engine's own hook never hears of: a session driving the page over CDP (Playwright, Puppeteer, a devtools MCP) has set
// `Browser.setDownloadBehavior`, whose scope goes ahead of the hook (zebkit's hooks.h), so the download is saved where that client chose and the pane said
// nothing. Varnick's own watcher on the CDP endpoint tells every download either way (a client of behavior "default" with events on hears them all, and
// leaves the hook in charge when nothing overrides it), and this is its reading: the events, and which downloads the hook has already put a note over, so
// that only the others get one from here. `make check-download` runs it over a table of cases. The watcher itself, which holds the socket, is `DownloadWatch`.

public enum PageDownloadEvents {
    public enum State: String, Sendable {
        case inProgress
        case completed
        case canceled
    }

    public enum Event: Equatable, Sendable {
        case began(guid: String, url: String, name: String, frame: String)
        case progress(guid: String, received: Int64, total: Int64, state: State, file: String?)
    }

    /// One CDP message as a download event, nil for anything else (a reply, another domain's event, text that is not JSON).
    public static func parse(_ text: String) -> Event? {
        guard let data = text.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = message["method"] as? String,
              let params = message["params"] as? [String: Any],
              let guid = params["guid"] as? String else { return nil }
        switch method {
        case "Browser.downloadWillBegin":
            return .began(guid: guid, url: params["url"] as? String ?? "", name: params["suggestedFilename"] as? String ?? "",
                          frame: params["frameId"] as? String ?? "")
        case "Browser.downloadProgress":
            guard let state = (params["state"] as? String).flatMap(State.init(rawValue:)) else { return nil }
            return .progress(guid: guid, received: (params["receivedBytes"] as? NSNumber)?.int64Value ?? 0,
                             total: (params["totalBytes"] as? NSNumber)?.int64Value ?? 0, state: state, file: params["filePath"] as? String)
        default:
            return nil
        }
    }

    /// What the pane's note for a download says now.
    public struct Note: Equatable, Sendable {
        public enum Stage: Sendable { case started, receiving, ended }
        public var guid: String
        /// The page's main frame, which is its CDP target's id: the pane to tell. A download of a frame inside a page names that frame instead.
        public var frame: String
        public var stage: Stage
        public var line: String
        public var fraction: Double?
        /// The saved file, once it is.
        public var file: String?
    }

    /// Bytes as the notes say them, the same as the hook's.
    static func bytes(_ count: Int64) -> String { ByteCountFormatter.string(fromByteCount: count, countStyle: .file) }
}

/// Which downloads get a note from the watcher, and what each says. Values only: every call is given the time.
public struct PageDownloadLedger {
    /// How long a begun download waits for the hook to claim it before the watcher puts a note over it (the two hear it from the engine on different paths).
    public static let grace: TimeInterval = 0.5
    /// How long a download the hook was asked about is remembered, for a CDP event that comes after it.
    public static let hookMemory: TimeInterval = 30
    /// The least time between two progress notes of one download, as the hook's.
    public static let progressInterval: TimeInterval = 0.5

    private enum Decision { case waiting, hook, shown }

    private struct Entry {
        var frame: String
        var url: String
        var name: String
        var begun: Date
        var decision = Decision.waiting
        var received: Int64 = 0
        var total: Int64 = 0
        var state = PageDownloadEvents.State.inProgress
        var file: String?
        var told = false
        var lastTold = Date.distantPast
    }

    private var hooked: [(url: String, at: Date)] = []
    private var entries: [String: Entry] = [:]

    public init() {}

    /// Whether anything waits for its grace to end, so the caller knows to settle later.
    public var hasWaiting: Bool { entries.values.contains { $0.decision == .waiting } }

    /// The hook was asked about a download of `url`: it puts a note over that one itself.
    public mutating func hookSaw(url: String, now: Date) {
        hooked.removeAll { now.timeIntervalSince($0.at) > Self.hookMemory }
        hooked.append((url, now))
        // One that began a moment ago and was waiting is the hook's now.
        for (guid, entry) in entries where entry.decision == .waiting && entry.url == url && claim(url) {
            entries[guid]?.decision = .hook
        }
    }

    /// A CDP event; the notes to show.
    public mutating func feed(_ event: PageDownloadEvents.Event, now: Date) -> [PageDownloadEvents.Note] {
        switch event {
        case .began(let guid, let url, let name, let frame):
            var entry = Entry(frame: frame, url: url, name: name, begun: now)
            hooked.removeAll { now.timeIntervalSince($0.at) > Self.hookMemory }
            if claim(url) { entry.decision = .hook }
            entries[guid] = entry
            return []
        case .progress(let guid, let received, let total, let state, let file):
            guard var entry = entries[guid] else { return [] }
            entry.received = received
            entry.total = max(total, 0)
            entry.state = state
            entry.file = file ?? entry.file
            entries[guid] = entry
            return told(guid, now: now)
        }
    }

    /// Downloads whose grace is over and that the hook never claimed get their first note, and an end that came meanwhile its own.
    public mutating func settle(now: Date) -> [PageDownloadEvents.Note] {
        var notes: [PageDownloadEvents.Note] = []
        for guid in entries.keys.sorted() {
            guard var entry = entries[guid], entry.decision == .waiting, now.timeIntervalSince(entry.begun) >= Self.grace else { continue }
            if claim(entry.url) {
                entry.decision = .hook
            } else {
                entry.decision = .shown
            }
            entries[guid] = entry
            notes += told(guid, now: now)
        }
        return notes
    }

    /// The hook's claim on `url`, taken once: the same address asked twice is two downloads.
    private mutating func claim(_ url: String) -> Bool {
        guard let index = hooked.firstIndex(where: { $0.url == url }) else { return false }
        hooked.remove(at: index)
        return true
    }

    private mutating func told(_ guid: String, now: Date) -> [PageDownloadEvents.Note] {
        guard var entry = entries[guid] else { return [] }
        let ended = entry.state != .inProgress
        if entry.decision == .hook {
            if ended { entries[guid] = nil }
            return []
        }
        guard entry.decision == .shown else { return [] }
        if !ended, entry.told, now.timeIntervalSince(entry.lastTold) < Self.progressInterval { return [] }
        let stage: PageDownloadEvents.Note.Stage = ended ? .ended : entry.told ? .receiving : .started
        let note = Self.note(guid, entry, stage)
        entry.told = true
        entry.lastTold = now
        entries[guid] = ended ? nil : entry
        return [note]
    }

    private static func note(_ guid: String, _ entry: Entry, _ stage: PageDownloadEvents.Note.Stage) -> PageDownloadEvents.Note {
        let file = entry.file.map { URL(fileURLWithPath: $0) }
        let name = file?.lastPathComponent ?? (entry.name.isEmpty ? "the download" : entry.name)
        var note = PageDownloadEvents.Note(guid: guid, frame: entry.frame, stage: stage, line: "", fraction: nil, file: nil)
        switch (stage, entry.state) {
        case (_, .completed):
            let folder = file?.deletingLastPathComponent().lastPathComponent
            note.line = "Saved \(name)" + (folder.map { " in \($0)." } ?? ".")
            note.file = entry.file
        case (_, .canceled):
            note.line = "Didn't save \(name): the download was cancelled or didn't finish."
        case (.started, .inProgress):
            note.line = "Downloading \(name)" + (entry.total > 0 ? ", " + PageDownloadEvents.bytes(entry.total) : "")
            note.fraction = entry.total > 0 ? 0 : nil
        case (_, .inProgress):
            if entry.total > 0 {
                let fraction = min(1, Double(entry.received) / Double(entry.total))
                note.line = "Downloading \(name), \(PageDownloadEvents.bytes(entry.received)) of \(PageDownloadEvents.bytes(entry.total)) (\(Int(fraction * 100))%)"
                note.fraction = fraction
            } else {
                note.line = "Downloading \(name), \(PageDownloadEvents.bytes(entry.received)) so far"
            }
        }
        return note
    }
}
