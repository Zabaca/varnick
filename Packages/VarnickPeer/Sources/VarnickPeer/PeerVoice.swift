import Foundation

// Voice mode on the phone (option 05 of `phone-page-is-only-a-browser-tab`; protocols 30 and 31): the relay requests `voiceAudio`, `voiceAsk` and
// `voiceStatus`, and the pure parts of the Mac's side of them. The mechanism (segments, a request that ends at "over", the order, the caps) is in
// docs/agents/where-it-breaks.md, Voice mode on the phone. Only a Mac answers; a headless host refuses them.

/// A voice request's body (`PeerRequest.voice`). Which fields are read depends on the request.
public struct PeerVoiceAsk: Codable, Equatable, Sendable {
    /// The ask's id, a lowercase uuid the Phone page's server chooses. A `voiceAudio` utterance's chunks and its `voiceStatus` polls share it.
    public var id: String
    /// `voiceAsk`: the request, as text.
    public var text: String?
    /// `voiceAudio`: the chunk's audio, base64 of 16-bit little-endian mono samples at `rate`.
    public var audio: String?
    /// `voiceAudio`: the chunk's place in the segment, from 0, and whether it is the last.
    public var seq: Int?
    public var last: Bool?
    public var rate: Int?
    /// `voiceAudio` (protocol 31): the Voice mode run, a lowercase uuid the page chooses at Start. Segments of one device and run make one request.
    public var run: String?
    /// The asker's moment (unix seconds), time zone (an IANA identifier) and units (`us` or `metric`) for the voice hint, on the last chunk or the ask.
    public var moment: Int64?
    public var zone: String?
    public var units: String?
    /// `voiceStatus`: the number of events the asker has already, so a reply carries only the rest.
    public var after: Int?
    /// `voiceStatus` (option 01 of `voice-mode-answers-come-late-after-a-silent-wait`): hold the ask until the request has news or `VoiceLedger.longestWait`
    /// has passed, and say so in the reply (`PeerVoiceReply.waited`). A host that doesn't know it answers at once and says nothing.
    public var wait: Bool?
    /// `voiceStatus` (option 02 of `voice-mode-answers-come-late-after-a-silent-wait`): the page plays the reply's voice in pieces. The Mac remembers it for the
    /// request (`VoiceLedger.markPieces`) and, when the answer is read, sends pieces to a request so marked and the whole WAV to any other. A host that doesn't
    /// know it ignores it, and the page gets the whole WAV.
    public var pieces: Bool?

    public init(id: String, text: String? = nil, audio: String? = nil, seq: Int? = nil, last: Bool? = nil, rate: Int? = nil, run: String? = nil,
                moment: Int64? = nil, zone: String? = nil, units: String? = nil, after: Int? = nil, wait: Bool? = nil, pieces: Bool? = nil) {
        self.id = id
        self.text = text
        self.audio = audio
        self.seq = seq
        self.last = last
        self.rate = rate
        self.run = run
        self.moment = moment
        self.zone = zone
        self.units = units
        self.after = after
        self.wait = wait
        self.pieces = pieces
    }

    /// The moment, zone and units of the ask, each as the host takes it: a moment within two days of `now` (else now), a zone it knows (else its own)
    /// and units it knows (else the host's).
    public func hint(now: Date, hostZone: TimeZone, hostUnits: VoiceHint.Units) -> (moment: Date, zone: TimeZone, units: VoiceHint.Units) {
        let said = moment.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let at = said.flatMap { abs($0.timeIntervalSince(now)) <= 2 * 86_400 ? $0 : nil } ?? now
        let askerZone = zone.flatMap { TimeZone(identifier: $0) } ?? hostZone
        let askerUnits: VoiceHint.Units = units == "us" ? .us : units == "metric" ? .metric : hostUnits
        return (at, askerZone, askerUnits)
    }
}

/// One thing that happened to an ask, as `voiceStatus` lists it. The kind travels as text, so one a build doesn't know is skipped by the page.
public struct PeerVoiceEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// The whole request (`text`, without the "over"); the voice session is asked next.
        case heard
        /// The request collected so far (`text`, empty if none), which replaces what the page showed; `failure` "busy" says an "over" was kept for later.
        case collected
        /// The voice session took the request.
        case taken
        /// Claude is going to the web.
        case lookingUp
        /// A question or plan waits for the user (`session`: the voice session's zmx session, which the page opens with take).
        case needsYou
        /// The answer (`text`), what is said of it (`spoken`) and its audio as a WAV (`audio`, base64; none when it was too long or couldn't be made). With
        /// `inPieces` its audio follows as `piece` events and the answer does not end the ask.
        case answered
        /// One piece of the answer's voice (option 02 of `voice-mode-answers-come-late-after-a-silent-wait`): a small WAV (`audio`, base64), in order. `last` ends
        /// the ask and, with no audio, says there is no more; `failure` ("cut" at the audio cap, "stopped" by a failure) says the voice stopped short.
        case piece
        /// The turn ended and no text was found.
        case noAnswer
        /// It failed (`failure`: a kind; `text`: a line for the user).
        case failed
        /// The phone stops waiting; the turn goes on.
        case deadline
    }

    public var kind: Kind
    public var text: String?
    public var spoken: String?
    public var audio: String?
    public var session: String?
    public var failure: String?
    /// `answered`: the voice follows in `piece` events.
    public var inPieces: Bool?
    /// `piece`: the last of them.
    public var last: Bool?

    public init(_ kind: Kind, text: String? = nil, spoken: String? = nil, audio: String? = nil, session: String? = nil, failure: String? = nil,
                inPieces: Bool? = nil, last: Bool? = nil) {
        self.kind = kind
        self.text = text
        self.spoken = spoken
        self.audio = audio
        self.session = session
        self.failure = failure
        self.inPieces = inPieces
        self.last = last
    }

    /// Whether the ask is over once this has happened. An answer whose voice follows in pieces is not the end: the last piece is.
    public var ends: Bool {
        switch kind {
        case .heard, .collected, .taken, .lookingUp: false
        case .needsYou, .noAnswer, .failed, .deadline: true
        case .answered: inPieces != true
        case .piece: last == true
        }
    }

    /// An event of the voice session as the phone is told it. `answered` is made by the Mac with the audio (`answered(text:audio:)`).
    public static func of(_ event: VoiceWatch.Event, session: String) -> PeerVoiceEvent? {
        switch event {
        case .taken: PeerVoiceEvent(.taken)
        case .lookingUp: PeerVoiceEvent(.lookingUp)
        case .needsYou: PeerVoiceEvent(.needsYou, session: session)
        case .answered: nil
        case .noAnswer: PeerVoiceEvent(.noAnswer)
        case .failed(let failure): PeerVoiceEvent(.failed, text: failure.line, failure: failure.kind)
        case .deadline: PeerVoiceEvent(.deadline)
        }
    }

    /// The answer, the words a voice says of it (`VoiceReply.speakable`, or the line for an answer that cleans to nothing) and the audio if any.
    public static func answered(text: String, audio: Data?) -> PeerVoiceEvent {
        PeerVoiceEvent(.answered, text: String(text.prefix(maxAnswerCharacters)), spoken: VoiceReply.speakable(text) ?? VoiceReply.nothingSpeakable,
                       audio: audio?.base64EncodedString())
    }

    /// The answer and the words a voice says of it, whose voice follows as `piece` events (`piece(_:last:failure:)`); it does not end the ask.
    public static func answeredInPieces(text: String) -> PeerVoiceEvent {
        PeerVoiceEvent(.answered, text: String(text.prefix(maxAnswerCharacters)), spoken: VoiceReply.speakable(text) ?? VoiceReply.nothingSpeakable, inPieces: true)
    }

    /// One piece of the voice as a WAV (none for the last of a reply with no audio left), and whether it is the last. `failure` says why the voice stopped short.
    public static func piece(_ wav: Data?, last: Bool, failure: String? = nil) -> PeerVoiceEvent {
        PeerVoiceEvent(.piece, audio: wav?.base64EncodedString(), failure: failure, last: last ? true : nil)
    }

    /// The most of an answer's text a reply carries: a reply line is 1,000,000 bytes at most, and the audio takes most of it.
    public static let maxAnswerCharacters = 8_000
}

extension VoiceWatch.Failure {
    /// The kind for the log and the wire: never a reason's own words.
    public var kind: String {
        switch self {
        case .notTaken: "not taken"
        case .turnFailed: "turn failed"
        case .sessionGone: "session gone"
        }
    }

    /// The line the phone shows, worded as the Mac's Hey Varnick says it.
    public var line: String {
        switch self {
        case .notTaken: "Claude didn't take that."
        case .turnFailed, .sessionGone: "Claude Code isn't answering."
        }
    }
}

extension VoiceReply {
    /// What a voice says when an answer cleans to nothing.
    public static let nothingSpeakable = "I couldn't answer that."
}

/// A `voiceAsk` or `voiceAudio` reply's and a `voiceStatus` reply's body (`PeerReply.voice`).
public struct PeerVoiceReply: Codable, Equatable, Sendable {
    public var id: String
    /// `voiceStatus`: the events from the request's `after` on, the number to ask `after` next, and whether the ask is over.
    public var events: [PeerVoiceEvent]?
    public var next: Int?
    public var done: Bool?
    /// `voiceStatus`: the host took the ask to wait (`PeerVoiceAsk.wait`), so the page may ask again at once. Absent from a host that doesn't know it.
    public var waited: Bool?

    public init(id: String, events: [PeerVoiceEvent]? = nil, next: Int? = nil, done: Bool? = nil, waited: Bool? = nil) {
        self.id = id
        self.events = events
        self.next = next
        self.done = done
        self.waited = waited
    }
}

// MARK: - Earlier exchanges

/// One earlier exchange of the Voice session, as its Voice mode view on the phone draws it: the request as it was asked (the voice hint taken off) and the last
/// text Claude wrote for it, none when it wrote none.
public struct PeerVoiceExchange: Codable, Equatable, Sendable {
    public var request: String
    public var answer: String?

    public init(request: String, answer: String? = nil) {
        self.request = request
        self.answer = answer
    }
}

/// A `voiceExchanges` reply's body (`PeerReply.voiceExchanges`): the newest exchanges that fit, oldest first, and how many earlier ones were left out.
public struct PeerVoiceExchanges: Codable, Equatable, Sendable {
    public var exchanges: [PeerVoiceExchange]
    public var omitted: Int

    public init(exchanges: [PeerVoiceExchange] = [], omitted: Int = 0) {
        self.exchanges = exchanges
        self.omitted = omitted
    }
}

/// What of a voice session's transcript the phone is shown (option 01 of `voice-mode-forgets-the-exchange`). Pure: the Mac reads the transcript and hands
/// its exchanges here. Nothing is kept anywhere.
public enum VoiceExchanges {
    /// The most the exchanges of a reply may be, as the UTF-8 bytes of their texts: a reply line is 1,000,000 bytes at most, and JSON can double a text.
    public static let replyBytes = 300_000

    /// The request of a prompt in the session's transcript, which is the voice hint, a space and the request (`VoicePaste.line`); nil for a prompt that
    /// does not begin with the hint, which no spoken request was. The hint holds no "]" before its end.
    public static func request(ofPrompt prompt: String) -> String? {
        guard prompt.hasPrefix(VoiceHint.prefix), let end = prompt.range(of: "] ") else { return nil }
        let request = String(prompt[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(request.prefix(VoiceSession.maxRequestCharacters))
    }

    /// The reply for a transcript's exchanges: each spoken request with the last text Claude wrote for it (cut to the `answered` event's limit), the newest
    /// that fit within `limit` bytes of text, the oldest dropped first and counted. `unfinished` says the last turn has not ended: what Claude has written for
    /// it so far is interim ("Let me check."), so that exchange shows its request alone.
    public static func reply(from exchanges: [TranscriptExchange], unfinished: Bool = false, limit: Int = replyBytes) -> PeerVoiceExchanges {
        var spoken: [PeerVoiceExchange] = exchanges.compactMap { exchange in
            guard let request = request(ofPrompt: exchange.prompt) else { return nil }
            let answer = exchange.parts.reversed().lazy.compactMap { part -> String? in
                if case .claude(let text) = part { return text }
                return nil
            }.first.map { String($0.prefix(PeerVoiceEvent.maxAnswerCharacters)) }
            return PeerVoiceExchange(request: request, answer: answer)
        }
        if unfinished, !spoken.isEmpty { spoken[spoken.count - 1].answer = nil }
        var kept = 0
        var bytes = 0
        for exchange in spoken.reversed() {
            bytes += exchange.request.utf8.count + (exchange.answer?.utf8.count ?? 0)
            if bytes > limit { break }
            kept += 1
        }
        return PeerVoiceExchanges(exchanges: Array(spoken.suffix(kept)), omitted: spoken.count - kept)
    }
}

// MARK: - Audio

public enum VoiceAudio {
    /// The rate a phone sends. A page resamples to it; a chunk that says another rate is refused.
    public static let uploadRate = 16_000
    /// The longest utterance (30 s of 16-bit mono) and chunk (1.5 s) the host takes. A chunk is part of a request that the relay gets as one
    /// base64 argument of at most 120,000 bytes (`argumentLimit` in relay.ts), and JSON inside base64 inside base64 is 1.8 times the audio.
    public static let maxUtteranceBytes = 30 * uploadRate * 2
    public static let maxChunkBytes = 48_000
    /// The most of an answer's audio the reply carries, as a WAV (a reply line is 1,000,000 bytes at most, and base64 makes a third more).
    public static let maxReplyBytes = 640_000
    /// The rate the answer's audio is sent at: speech, small enough for about 20 s in a reply.
    public static let replyRate = 16_000
    /// An utterance with no chunk for this long is dropped.
    public static let uploadIdle: TimeInterval = 60

    /// 16-bit little-endian mono PCM as a WAV file.
    public static func wav(pcm16 data: Data, rate: Int) -> Data {
        func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xFF) } }
        func le16(_ value: Int) -> [UInt8] { (0..<2).map { UInt8((value >> (8 * $0)) & 0xFF) } }
        var header = Data("RIFF".utf8)
        header.append(contentsOf: le32(36 + data.count))
        header.append(contentsOf: Data("WAVEfmt ".utf8))
        header.append(contentsOf: le32(16) + le16(1) + le16(1) + le32(rate) + le32(rate * 2) + le16(2) + le16(16))
        header.append(contentsOf: Data("data".utf8))
        header.append(contentsOf: le32(data.count))
        return header + data
    }

    /// Float samples (-1...1) as 16-bit little-endian PCM, clipped.
    public static func pcm16(fromFloats samples: [Float]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let value = Int16((max(-1, min(1, sample)) * 32767).rounded())
            data.append(UInt8(truncatingIfNeeded: value))
            data.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        return data
    }

    /// 16-bit little-endian PCM as float samples. A last odd byte is dropped.
    public static func floats(fromPCM16 data: Data) -> [Float] {
        let bytes = [UInt8](data)
        return (0..<(bytes.count / 2)).map { Float(Int16(bitPattern: UInt16(bytes[2 * $0]) | UInt16(bytes[2 * $0 + 1]) << 8)) / 32768 }
    }

    /// An utterance whose loudest sample is under this (of 1) is silence, and is sent to no transcriber: the phone's mic reads exact zeros when muted.
    public static let silenceFloor: Float = 0.002

    /// The loudest sample of 16-bit PCM, 0 to 1.
    public static func peak(ofPCM16 data: Data) -> Float {
        floats(fromPCM16: data).reduce(0) { max($0, abs($1)) }
    }
}

/// The reply's audio handed out in pieces as it is made (option 02 of `voice-mode-answers-come-late-after-a-silent-wait`): 16-bit mono PCM at
/// `VoiceAudio.replyRate` goes in as the voice makes it, and a piece comes out as a WAV once enough has gathered, the first at `firstBytes` (0.5 s) and each
/// next at `nextBytes` (1 s), a piece being all that has gathered by then. `finish` gives the rest. The audio of all the pieces, with their headers, stays under
/// one reply's cap (`VoiceAudio.maxReplyBytes`); audio past it is dropped, and `isAccepting` is false from then on.
public struct VoicePieces {
    public static let firstBytes = VoiceAudio.replyRate
    public static let nextBytes = 2 * VoiceAudio.replyRate
    /// A WAV's header, counted against the cap once a piece.
    public static let headerBytes = 44
    /// The most pieces the cap allows for: the first is 0.5 s, the rest at least 1 s, and the last may be tiny. The audio's own cap leaves room for this many headers.
    public static let mostPieces = 24
    public static let maxAudioBytes = VoiceAudio.maxReplyBytes - headerBytes * mostPieces

    private var pending = Data()
    private var taken = 0
    /// How many pieces have been handed out, the last included.
    public private(set) var count = 0
    /// Audio went past the cap and was dropped.
    public private(set) var cut = false

    public init() {}

    /// False once the cap was reached: the voice has nothing more to give that is wanted.
    public var isAccepting: Bool { !cut }

    /// Whether any audio has been handed out or is waiting to be.
    public var isEmpty: Bool { count == 0 && pending.isEmpty }

    /// Audio the voice made: a piece as a WAV once enough has gathered. A buffer that would pass the cap is dropped, and so is all after it.
    public mutating func add(_ pcm: Data) -> Data? {
        guard !cut else { return nil }
        guard taken + pcm.count <= Self.maxAudioBytes else {
            cut = true
            return nil
        }
        taken += pcm.count
        pending.append(pcm)
        guard pending.count >= (count == 0 ? Self.firstBytes : Self.nextBytes) else { return nil }
        return take()
    }

    /// The audio that has not gone out, as the last piece; nil when none is left.
    public mutating func finish() -> Data? { pending.isEmpty ? nil : take() }

    private mutating func take() -> Data {
        let wav = VoiceAudio.wav(pcm16: pending, rate: VoiceAudio.replyRate)
        pending = Data()
        count += 1
        return wav
    }
}

/// The utterances being uploaded, by ask id. A chunk is taken only in order from 0, within the size limits, so a request can't make the host hold more
/// than `maxUtteranceBytes` for each of `limit` utterances at once.
public struct VoiceUploads {
    public enum Outcome: Equatable {
        /// Taken; more is to come.
        case more
        /// The last chunk came: the whole utterance.
        case complete(Data)
        /// Not taken, and the utterance is dropped. The reason is for the asker.
        case refused(String)
    }

    private struct Held {
        var bytes = Data()
        var next = 0
        var touched: Date
    }

    public let limit: Int
    private var held: [String: Held] = [:]

    public init(limit: Int = 4) { self.limit = limit }

    public var count: Int { held.count }

    public mutating func add(id: String, seq: Int, last: Bool, rate: Int?, audio: Data, now: Date) -> Outcome {
        prune(now: now)
        guard seq >= 0 else { return refuse(id, "That audio chunk is out of order") }
        guard rate == nil || rate == VoiceAudio.uploadRate else { return refuse(id, "Voice mode sends 16 kHz audio") }
        guard audio.count <= VoiceAudio.maxChunkBytes, audio.count.isMultiple(of: 2) else { return refuse(id, "That audio chunk is the wrong size") }
        var entry = held[id] ?? Held(touched: now)
        if held[id] == nil, held.count >= limit { return .refused("Too many requests are being sent") }
        guard seq == entry.next else { return refuse(id, "That audio chunk is out of order") }
        guard entry.bytes.count + audio.count <= VoiceAudio.maxUtteranceBytes else { return refuse(id, "That request is too long: say less at once") }
        entry.bytes.append(audio)
        entry.next += 1
        entry.touched = now
        if last {
            held[id] = nil
            return .complete(entry.bytes)
        }
        held[id] = entry
        return .more
    }

    private mutating func refuse(_ id: String, _ reason: String) -> Outcome {
        held[id] = nil
        return .refused(reason)
    }

    /// Drops utterances that have had no chunk for `VoiceAudio.uploadIdle`.
    public mutating func prune(now: Date) {
        held = held.filter { now.timeIntervalSince($0.value.touched) < VoiceAudio.uploadIdle }
    }
}

// MARK: - The request being collected

/// The request a phone is saying, put together from its segments and ended only by "over" (`VoiceMode.overStep`), or by the cap, which is the
/// Mac's (`SpokenRequests.maxSeconds`) and ADR 0044's. By device and Voice mode run, in memory.
public struct VoiceCollector {
    public enum Step: Equatable {
        /// The request goes on and reads this (empty if nothing is collected).
        case collected(String)
        /// The request is over and reads this: ask the voice session.
        case take(String)
        /// It is over but cannot be taken now: it is kept, reading this.
        case busy(String)

        /// For the timing line.
        public var kind: String {
            switch self {
            case .collected: "collected"
            case .take: "taken"
            case .busy: "kept, busy"
            }
        }
    }

    /// The Mac's cap, from the first segment: a request this old is taken as it stands when a segment arrives, and by `takeDue` when none does.
    public static let maxSeconds: TimeInterval = 60

    private struct Pending {
        var text: String
        var run: String
        var began: Date
    }

    private var pending: [String: Pending] = [:]

    public init() {}

    /// When the request of `device` began (its first segment), or nil if nothing is collected.
    public func began(of device: String) -> Date? { pending[device]?.began }

    /// Adds a segment's `line` to the request of `device` in `run`. `canTake` is false while the voice session is on another request.
    public mutating func add(_ line: String, device: String, run: String, now: Date, canTake: Bool) -> Step {
        if pending[device]?.run != run { pending[device] = nil }
        let held = pending[device]
        let text: String
        switch VoiceMode.overStep(line: line, collected: held?.text ?? "") {
        case .ignore:
            return .collected(held?.text ?? "")
        case .take(let said):
            text = String(said.prefix(VoiceSession.maxRequestCharacters))
        case .collect(let said):
            text = String(said.prefix(VoiceSession.maxRequestCharacters))
            let began = held?.began ?? now
            guard text.count >= VoiceSession.maxRequestCharacters || now.timeIntervalSince(began) > Self.maxSeconds else {
                pending[device] = Pending(text: text, run: run, began: began)
                return .collected(text)
            }
        }
        return finish(text, device: device, run: run, began: held?.began ?? now, canTake: canTake)
    }

    /// The cap's timer: takes the request of `device` that began at `began`, if it is still collected. Nil if it is gone or another one.
    public mutating func takeDue(device: String, began: Date, canTake: Bool) -> Step? {
        guard let held = pending[device], held.began == began else { return nil }
        return finish(held.text, device: device, run: held.run, began: began, canTake: canTake)
    }

    private mutating func finish(_ text: String, device: String, run: String, began: Date, canTake: Bool) -> Step {
        guard canTake else {
            pending[device] = Pending(text: text, run: run, began: began)
            return .busy(text)
        }
        pending[device] = nil
        return .take(text)
    }
}

// MARK: - The ledger

/// What has happened to each ask or segment, for `voiceStatus` to list: one ask at a time (the voice session's rule), any number of segments (entries
/// that are not `asking`). Finished entries are kept a few minutes, and no more than `limit`.
public struct VoiceLedger {
    private struct Entry {
        var events: [PeerVoiceEvent] = []
        var done = false
        var asking: Bool
        var touched: Date
        /// A status ask for it said the page plays the voice in pieces (`PeerVoiceAsk.pieces`).
        var pieces = false
    }

    /// A finished ask is kept this long after its last event.
    public static let keep: TimeInterval = 300
    /// The longest a status that asked to wait is held (option 01 of `voice-mode-answers-come-late-after-a-silent-wait`). Under the 10 s the relay gives the
    /// running Varnick for an answer, so no limit on the path moves; `voice-check` pins that.
    public static let longestWait: TimeInterval = 8
    public let limit: Int
    private var entries: [String: Entry] = [:]
    /// Counts what the phone could read of any entry change: an event added, an entry closed. A status held for one entry is woken by a change in any, so the page
    /// can ask for the others it has come to follow meanwhile (`VoiceRemote`).
    public private(set) var revision = 0

    public init(limit: Int = 16) { self.limit = limit }

    public var count: Int { entries.count }

    /// Whether an ask is going: begun and not over. A segment that is only being collected is not.
    public func busy() -> Bool { entries.values.contains { $0.asking && !$0.done } }

    /// Opens an ask (`asking`) or a segment. False when an ask is going already and this is one, when the id is in use, or when `limit` entries are all
    /// still open.
    public mutating func begin(_ id: String, asking: Bool = true, now: Date) -> Bool {
        prune(now: now)
        guard entries[id] == nil, !(asking && busy()) else { return false }
        if entries.count >= limit {
            guard let oldest = entries.filter({ $0.value.done }).min(by: { $0.value.touched < $1.value.touched })?.key else { return false }
            entries[oldest] = nil
        }
        entries[id] = Entry(asking: asking, touched: now)
        return true
    }

    /// A segment's request was taken: the entry is an ask now, and the host is busy until it ends.
    public mutating func markAsking(_ id: String) { entries[id]?.asking = true }

    /// A status ask said the page plays the voice in pieces: the answer to this request is sent so.
    public mutating func markPieces(_ id: String) {
        guard entries[id]?.pieces == false else { return }
        entries[id]?.pieces = true
    }

    /// Whether the page following `id` asked for pieces, so the answer's voice goes as pieces and not as one WAV.
    public func wantsPieces(_ id: String) -> Bool { entries[id]?.pieces == true }

    /// Closes an open entry with no event: the phone reads `done` and stops asking.
    public mutating func finish(_ id: String, now: Date) {
        guard var entry = entries[id], !entry.done else { return }
        entry.done = true
        entry.touched = now
        entries[id] = entry
        revision += 1
    }

    /// Adds an event to an open ask; an event after the ask's end (an answer without pieces, the last piece, a failure) is dropped.
    public mutating func add(_ event: PeerVoiceEvent, to id: String, now: Date) {
        guard var entry = entries[id], !entry.done else { return }
        entry.events.append(event)
        entry.done = event.ends
        entry.touched = now
        entries[id] = entry
        revision += 1
    }

    /// The events from `after` on and the number to ask next; nil for an ask the ledger doesn't hold.
    public func read(_ id: String, after: Int) -> PeerVoiceReply? {
        guard let entry = entries[id] else { return nil }
        let from = max(0, min(after, entry.events.count))
        return PeerVoiceReply(id: id, events: Array(entry.events[from...]), next: entry.events.count, done: entry.done)
    }

    /// Whether a status for `id` with `after` events already seen has an answer now: the ask has an event past `after`, is over, or is not held (answered as
    /// "That request is gone"). False is an ask to hold until the next write to it.
    public func hasNews(_ id: String, after: Int) -> Bool {
        guard let entry = entries[id] else { return true }
        return entry.done || entry.events.count > max(0, after)
    }

    public mutating func prune(now: Date) {
        entries = entries.filter { !$0.value.done || now.timeIntervalSince($0.value.touched) < Self.keep }
    }
}
