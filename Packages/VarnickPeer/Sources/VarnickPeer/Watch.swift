import Foundation

// Watches (option 01 of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens`, slice f; ADR 0054): the parts with no Varnick in them, so
// `make check-watches` runs them over a table of cases. A watch is a command a Claude session asked Varnick to keep, whose lines Varnick drops onto that
// session's channel as information. This file is the record (`Watch`, `WatchFile`), the words, the limits and a request's arguments; the rules of reading,
// folding, routing and starting again are `WatchRules.swift`, and the folder a watch keeps its files in is `WatchFolder.swift`. The running Varnick's half is
// `Watches.swift`; the rules are in docs/agents/where-it-breaks.md, Watches.

public enum WatchLimits {
    /// A poll runs at most this often, and at least this seldom.
    public static let minPoll = 30
    public static let defaultPoll = 180
    public static let maxPoll = 86_400
    /// How long one run of a poll's command may take before it is ended and told as an error.
    public static let pollTimeout: TimeInterval = 120

    /// Lines that arrive within this many seconds of each other go as one message.
    public static let foldWindow: TimeInterval = 2
    /// A stream that never pauses still sends: once its oldest held line is this old, what is held goes.
    public static let longestWait: TimeInterval = 10
    /// At most this many messages a minute from one watch; lines that come while it is full are folded into the next.
    public static let perMinute = 10
    /// A message holds at most this many bytes, as any message on the channel does (`SessionMessage.longestText`); lines past it are counted, not sent.
    public static let longestText = SessionMessage.longestText
    /// A line over this many bytes is cut.
    public static let longestLine = 4_000
    /// A command, in characters.
    public static let longestCommand = 4_000
    /// A name, in characters.
    public static let longestName = 40
    /// While its session is gone a watch holds its newest events, this many lines.
    public static let heldLines = 200
    /// A pane that is not running, or cannot take an event, for this long is gone.
    public static let goneAfter: TimeInterval = 600
    /// How many watches a session may have, and how many this Mac keeps.
    public static let perSession = 10
    public static let all = 30
    /// A poll remembers at most this many lines it has seen.
    public static let seenLimit = 50_000
    /// A stream that has been started this long before it exits starts its backoff again.
    public static let healthyAfter: TimeInterval = 60
    /// A stop at a time is at most this far away.
    public static let furthestStop: TimeInterval = 366 * 24 * 3600
    /// Once a stream's first event has come, its watch goes on this long so the lines right after it join it, then stops (`Stop.afterFirst`).
    public static let finishAfter: TimeInterval = 3
}

/// A watch as the file holds it: what was asked for, where its events go, and what has happened since.
public struct Watch: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A command that holds its own connection and prints one line per event.
        case stream
        /// A command Varnick runs every so often, whose new lines are the events.
        case poll
    }

    /// When the watch ends by itself.
    public enum Stop: Codable, Equatable, Sendable {
        /// After its first event (and the lines that come with it).
        case afterFirst
        /// At this time.
        case at(Date)
        /// Never: until it is stopped.
        case never

        private enum CodingKeys: String, CodingKey { case kind, at }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            switch try values.decode(String.self, forKey: .kind) {
            case "first": self = .afterFirst
            case "at": self = .at(try values.decode(Date.self, forKey: .at))
            case "never": self = .never
            default: throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "unknown stop rule")
            }
        }

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .afterFirst: try values.encode("first", forKey: .kind)
            case .at(let date):
                try values.encode("at", forKey: .kind)
                try values.encode(date, forKey: .at)
            case .never: try values.encode("never", forKey: .kind)
            }
        }
    }

    /// What to do with events while the session is gone: hold them (the notice is raised either way), or also start an automation's run per batch.
    public enum WhenGone: Codable, Equatable, Sendable {
        case hold
        case automation(UUID)

        private enum CodingKeys: String, CodingKey { case kind, automation }

        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            switch try values.decode(String.self, forKey: .kind) {
            case "hold": self = .hold
            case "automation": self = .automation(try values.decode(UUID.self, forKey: .automation))
            default: throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "unknown gone action")
            }
        }

        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .hold: try values.encode("hold", forKey: .kind)
            case .automation(let id):
                try values.encode("automation", forKey: .kind)
                try values.encode(id, forKey: .automation)
            }
        }
    }

    public var id: UUID
    /// The short number a session names it by (`w3`), from the file's counter so a number is not used twice.
    public var number: Int
    public var name: String
    public var kind: Kind
    public var command: String
    /// A poll's seconds between runs.
    public var every: Int?
    /// The pattern a line must match to be an event.
    public var filter: String?
    /// The folder the command runs in: the one the session named, else its own.
    public var folder: String
    public var stop: Stop
    public var whenGone: WhenGone
    /// The route: the pane and the conversation it held when the watch was made (nil: not known, so it holds for the pane), as `tab_open`'s opener is.
    public var pane: UUID
    public var conversation: String?
    /// The session's title and its project as they were when it was made or taken over: for the list and for `from_project`.
    public var sessionTitle: String
    public var project: String
    public var createdAt: Date

    // What has happened since. Written by the running Varnick only.
    /// A stream's place in its file: the bytes already read into events.
    public var offset: Int = 0
    public var lastEvent: Date?
    /// How many lines have been delivered or taken by an automation.
    public var delivered: Int = 0
    /// Held events lost to the limit.
    public var dropped: Int = 0
    /// How many times in a row a stream exited early, for the backoff.
    public var failures: Int = 0
    /// When a stream was last started, for "ran for a minute".
    public var startedAt: Date?
    /// When a stream that exited is started again.
    public var nextStart: Date?
    public var lastError: String?
    /// Since when the pane could not take an event (not running, channel not up).
    public var unusableSince: Date?
    /// Since when the session has been gone; nil while it is not.
    public var goneSince: Date?
    /// When the source stopped (the stop rule, or a stop), while events may still be held.
    public var endedAt: Date?
    public var endedWhy: String?
    /// After a stream's first event: when to stop it.
    public var finishAt: Date?

    public init(id: UUID = UUID(), number: Int, name: String, kind: Kind, command: String, every: Int?, filter: String?, folder: String, stop: Stop,
                whenGone: WhenGone, pane: UUID, conversation: String?, sessionTitle: String, project: String, createdAt: Date) {
        self.id = id
        self.number = number
        self.name = name
        self.kind = kind
        self.command = command
        self.every = every
        self.filter = filter
        self.folder = folder
        self.stop = stop
        self.whenGone = whenGone
        self.pane = pane
        self.conversation = conversation
        self.sessionTitle = sessionTitle
        self.project = project
        self.createdAt = createdAt
    }

    /// The number as a session is told it.
    public var label: String { "w\(number)" }

    /// The source has stopped; only held events remain to go.
    public var isEnded: Bool { endedAt != nil }

    /// The zmx session a stream runs in: never a pane's name (`Zmx.attachCommand(named:)` refuses one), so no sweep of panes' sessions touches it.
    public var sessionName: String { Self.sessionName(id) }
    public static func sessionName(_ id: UUID) -> String { sessionPrefix + id.uuidString.lowercased() }
    public static let sessionPrefix = "varnick-watch-"
}

/// The watches' file as it is read and written: a counter for numbers, and the list.
public struct WatchDocument: Codable, Equatable, Sendable {
    public var next: Int
    public var watches: [Watch]

    public init(next: Int = 1, watches: [Watch] = []) {
        self.next = next
        self.watches = watches
    }
}

/// The watches' file: one per Mac, read and written by that Mac's running Varnick alone (ADR 0030's rule, written for the Outline, as the automations' file has): a
/// file that can't be read, or is from a newer build, runs nothing and is never written over.
public enum WatchFile {
    public static let name = "watches.json"
    public static let currentVersion = 1

    public enum ReadResult: Equatable, Sendable {
        case loaded(WatchDocument)
        case missing
        /// Not JSON, or it doesn't decode. Never written over.
        case unreadable(String)
        /// From a newer build, which would lose the fields this one doesn't know. Never written over.
        case newer(Int)

        public var document: WatchDocument {
            if case .loaded(let document) = self { document } else { WatchDocument() }
        }

        /// Why nothing runs and nothing is saved, nil when the file reads (or is not there yet).
        public var problem: String? {
            switch self {
            case .loaded, .missing: nil
            case .unreadable(let why): "The watches file can't be read (\(why)), so no watch runs or is saved until it is fixed or moved aside."
            case .newer: "The watches file is from a newer Varnick, so no watch runs or is saved."
            }
        }
    }

    private struct Versioned: Codable {
        var version: Int
        var next: Int
        var watches: [Watch]
    }

    public static func url(in folder: URL) -> URL { folder.appendingPathComponent(name) }

    public static func read(at url: URL) -> ReadResult {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .unreadable("the file couldn't be opened") : .missing
        }
        guard let object = try? JSONSerialization.jsonObject(with: data), let dictionary = object as? [String: Any] else { return .unreadable("not a JSON object") }
        guard let version = dictionary["version"] as? Int, version >= 1 else { return .unreadable("no version") }
        if version > currentVersion { return .newer(version) }
        guard let found = try? decoder.decode(Versioned.self, from: data) else { return .unreadable("it doesn't match the format") }
        return .loaded(WatchDocument(next: found.next, watches: found.watches))
    }

    public static func encoded(_ document: WatchDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Versioned(version: currentVersion, next: document.next, watches: document.watches)) + Data("\n".utf8)
    }

    /// Atomic and owner-only, as the automations' file is (`OwnerOnlyFile`).
    public static func write(_ document: WatchDocument, to url: URL) throws {
        try OwnerOnlyFile.replace(url, with: try encoded(document))
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// A refusal in the words the session reads. Nothing was started.
public struct WatchRefusal: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}

/// The arguments of `watch_start`, read and checked before anything is made.
public enum WatchRequest {
    public static let known: Set<String> = ["name", "stream", "poll", "every", "filter", "folder", "stop", "automation"]

    public struct Parsed: Equatable, Sendable {
        public var name: String
        public var kind: Watch.Kind
        public var command: String
        public var every: Int?
        public var filter: String?
        public var folder: String?
        public var stop: Watch.Stop
        /// The automation to start when the session is gone: its id, or its name, as the session gave it.
        public var automation: String?
    }

    /// In order: arguments the tool does not take, the name, the source (exactly one), the interval, the filter, the stop rule. The first fault is the
    /// answer.
    public static func parse(_ args: [String: String], now: Date) -> Result<Parsed, WatchRefusal> {
        if let extra = args.keys.sorted().first(where: { !known.contains($0) }) {
            return .failure(WatchRefusal("\(extra) is not an argument: the arguments are " + known.sorted().joined(separator: ", ") + ". Nothing was started."))
        }
        func text(_ key: String) -> String? {
            let value = (args[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        guard let rawName = text("name") else { return .failure(WatchRefusal("name is needed: a few words, the prefix every event of this watch carries. Nothing was started.")) }
        let name = SessionMessage.watchWord(rawName)

        let stream = text("stream"), poll = text("poll")
        if stream != nil, poll != nil {
            return .failure(WatchRefusal("Give stream or poll, not both: a stream is a command that prints one line per event and keeps running; a poll is a command run every so often whose new lines are the events. Nothing was started."))
        }
        guard let command = stream ?? poll else {
            return .failure(WatchRefusal("Give stream (a command that keeps running and prints one line per event) or poll (a command run every so often, whose new lines are the events). Nothing was started."))
        }
        guard !command.contains("\u{0}") else { return .failure(WatchRefusal("The command has a NUL byte in it. Nothing was started.")) }
        guard command.count <= WatchLimits.longestCommand else {
            return .failure(WatchRefusal("The command is longer than \(WatchLimits.longestCommand) characters: put it in a script and name the script. Nothing was started."))
        }
        let kind: Watch.Kind = stream != nil ? .stream : .poll

        var every: Int?
        if let raw = text("every") {
            guard kind == .poll else { return .failure(WatchRefusal("every is for a poll: a stream keeps its own connection. Nothing was started.")) }
            guard let seconds = Int(raw), (WatchLimits.minPoll...WatchLimits.maxPoll).contains(seconds) else {
                return .failure(WatchRefusal("every is a number of seconds from \(WatchLimits.minPoll) (a remote source should not be asked more often) to \(WatchLimits.maxPoll). Nothing was started."))
            }
            every = seconds
        } else if kind == .poll {
            every = WatchLimits.defaultPoll
        }

        let filter = text("filter")
        if let filter, let problem = WatchFilter.problem(with: filter) {
            return .failure(WatchRefusal("filter is not a regular expression that compiles (\(problem)). Nothing was started."))
        }

        var stop = Watch.Stop.afterFirst
        if let raw = text("stop") {
            switch raw.lowercased() {
            case "first": stop = .afterFirst
            case "never": stop = .never
            default:
                guard let date = parseTime(raw) else {
                    return .failure(WatchRefusal("stop is first (after the first event, the default), never, or a time as ISO 8601 with its zone, such as 2026-12-06T09:00:00-08:00. Nothing was started."))
                }
                guard date > now else { return .failure(WatchRefusal("stop is a time that has already passed. Nothing was started.")) }
                guard date.timeIntervalSince(now) <= WatchLimits.furthestStop else {
                    return .failure(WatchRefusal("stop is more than a year away: use never and stop the watch when it is done. Nothing was started."))
                }
                stop = .at(date)
            }
        }
        return .success(Parsed(name: name, kind: kind, command: command, every: every, filter: filter, folder: text("folder"), stop: stop, automation: text("automation")))
    }

    private static func parseTime(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}

/// The words a session reads about watches that more than one place says.
public enum WatchWords {
    public static let restartPane = "This session was started before Varnick could give it a watch's events (its channel does not know them). Restart this pane, then start the watch again. Nothing was started."
    public static let switchOff = "Messages between sessions are off in Settings, and a watch's events travel on that channel. Nothing was started."
    /// What `watch_list` says of a "last event" time, so it is never read as when the session read the lines.
    public static let lastEventNote = "A last event time is when Varnick put the lines on the session's channel, rounded to the nearest minute. A session in the middle of a turn reads them when the turn ends, so its own log may show them later."
    public static let noSession = "This session can't take a watch's events: the voice session and an automation's run don't receive messages. Nothing was started."
}
