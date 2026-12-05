import Foundation
import VarnickPeer

// Voice mode on the phone, on this Mac (option 05 of `phone-page-is-only-a-browser-tab`; protocols 30 and 31): answers `voiceAudio`, `voiceAsk` and
// `voiceStatus` on the main actor. The mechanism (segments, a request that ends at "over", the order, the cap) is in docs/agents/where-it-breaks.md, Voice
// mode on the phone; the deciding is in the shared package (`PeerVoice.swift`) and this file is the adapter. Nothing of the audio, the words or the answer
// is logged: the timing lines hold durations and kinds.

@MainActor
final class VoiceRemote {
    static let shared = VoiceRemote()

    private var uploads = VoiceUploads()
    /// Every write the phone could read (an event added, an entry closed: `VoiceLedger.revision`) wakes the held status asks (`waiters`): this is the one place
    /// that does, so no write can leave one asleep. All of them, not only the entry written: a segment whose words land while the page's ask is held on another
    /// is news to the page (it follows both now), and the ask comes back at once to be asked again, instead of up to `VoiceLedger.longestWait` late.
    private var ledger = VoiceLedger() { didSet { if ledger.revision != oldValue.revision { wakeWaiters() } } }
    /// The status asks held for news (`PeerVoiceAsk.wait`), by a token of their own. Each is resumed once: by a write that brings it news, or by its timer.
    private var waiters: [UUID: Waiter] = [:]

    private struct Waiter {
        let id: String
        let after: Int
        let resume: CheckedContinuation<Void, Never>
        let timer: Task<Void, Never>
    }
    private var collector = VoiceCollector()
    /// Per device, the turn of its last segment to be added to its request: each waits for the one before it.
    private var applied: [String: Task<Void, Never>] = [:]
    /// Per device, the newest segment of its request, whose ledger entry stays open so the cap's timer can take the request on it, with its `text`.
    private var holders: [String: (id: String, ask: PeerVoiceAsk, text: String)] = [:]

    func answer(_ request: PeerRequest, by: String, model: LauncherModel) async -> PeerReply {
        guard let ask = request.voice, let id = Self.lowercaseUUID(ask.id) else { return .failure("That isn't a voice request") }
        let now = Date()
        switch request.op {
        case .voiceStatus:
            ledger.prune(now: now)
            let after = ask.after ?? 0
            // The page plays the voice in pieces: remembered for the request, so its answer is sent so (and the whole WAV to a page that never said it).
            if ask.pieces == true, !ledger.wantsPieces(id) { ledger.markPieces(id) }
            // An ask to wait is held until the request has news or `VoiceLedger.longestWait` has passed, then read as an ask that didn't wait is.
            if ask.wait == true, !ledger.hasNews(id, after: after) { await holdForNews(id, after: after) }
            guard var found = ledger.read(id, after: after) else { return .failure("That request is gone") }
            if ask.wait == true { found.waited = true }
            var reply = PeerReply.success()
            reply.voice = found
            return reply
        case .voiceAsk:
            let text = VoicePaste.sanitized(ask.text ?? "")
            guard !text.isEmpty else { return .failure("There was nothing to ask") }
            if let refusal = refusal(model, forAsk: true) { return .failure(refusal) }
            guard ledger.begin(id, now: now) else { return .failure(VoiceLines.busy) }
            Task { await self.ask(id, words: text, ask: ask, model: model, began: now) }
            return accepted(id)
        case .voiceAudio:
            guard let run = ask.run.flatMap(Self.lowercaseUUID) else { return .failure("Voice mode's page is out of date: reload it") }
            guard let seq = ask.seq, let audio = Data(base64Encoded: ask.audio ?? "") else { return .failure("That audio chunk wasn't readable") }
            // The first chunk finds out what would refuse the segment, before the phone sends the rest. A busy voice session does not: the words go on
            // the next request.
            if seq == 0, let refusal = refusal(model, forAsk: false) { return .failure(refusal) }
            // The segment may go to Scribe (this Mac's switch): the connection is opened while the rest of it is still being said.
            if seq == 0, Settings.shared.transcribesInElevenLabs { Speaker.shared.warmUp() }
            switch uploads.add(id: id, seq: seq, last: ask.last == true, rate: ask.rate, audio: audio, now: now) {
            case .refused(let why):
                return .failure(why)
            case .more:
                return accepted(id)
            case .complete(let pcm):
                if let refusal = refusal(model, forAsk: false) { return .failure(refusal) }
                guard ledger.begin(id, asking: false, now: now) else { return .failure("Voice mode has too many requests open: try again in a moment") }
                segment(id, ask: ask, run: run, device: by, pcm: pcm, model: model)
                return accepted(id)
            }
        default:
            return .failure("Unknown request")
        }
    }

    /// Holds the caller until a write to the ledger gives `id` news past `after`, or `VoiceLedger.longestWait` has passed. Ends once.
    private func holdForNews(_ id: String, after: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let token = UUID()
            let timer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(VoiceLedger.longestWait))
                self?.release(token)
            }
            waiters[token] = Waiter(id: id, after: after, resume: continuation, timer: timer)
        }
    }

    private func release(_ token: UUID) {
        guard let waiter = waiters.removeValue(forKey: token) else { return }
        waiter.timer.cancel()
        waiter.resume.resume()
    }

    private func wakeWaiters() {
        for token in Array(waiters.keys) { release(token) }
    }

    /// An ask stopped before the voice session: `kind` is for the timing line, `line` for the user.
    struct Failure: Error {
        let kind: String
        let line: String

        static func transcriber(_ kind: String) -> Failure { Failure(kind: kind, line: "I couldn't make out the audio.") }
    }

    private static func transcribe(_ pcm: Data) async throws -> String {
        guard #available(macOS 26, *) else { throw Failure(kind: "needs macOS 26", line: "Voice mode needs macOS 26 on this Mac.") }
        do { return try await VoiceTranscriber.transcribe(pcm16: pcm) } catch {
            throw Failure.transcriber((error as? VoiceTranscriber.Failure)?.kind ?? "transcriber")
        }
    }

    /// A segment's words, and the timing line's account of which transcriber's they are.
    private struct Heard {
        let result: Result<String, Error>
        let how: String
    }

    /// Apple's pass and Scribe's, started together by `segment`, and the choice between them: Scribe is waited for past the deadline only if Apple failed.
    private static func words(apple: Task<String, Error>, scribe: ScribeRun.Run?, whyNot: String, began: Date) async -> Heard {
        let appleResult = await apple.result
        let appleTook = Date().timeIntervalSince(began)
        let appleAttempt: Transcription.Attempt
        var waiting = max(0, Transcription.deadline - appleTook)
        switch appleResult {
        case .success(let text): appleAttempt = .text(text, took: appleTook)
        case .failure(let error):
            appleAttempt = .failed(kind: (error as? Failure)?.kind ?? "transcriber")
            waiting = ScribeRun.patience
        }
        let decided = await ScribeRun.decide(apple: appleAttempt, scribe: scribe, whyNot: whyNot, within: waiting)
        switch decided.choice {
        case .scribe(let text), .apple(let text, _): return Heard(result: .success(text), how: ", " + decided.log)
        case .failed: return Heard(result: appleResult, how: ", " + decided.log)
        }
    }

    /// Why a new ask or segment can't begin, in words for the user; nil when it can. What would refuse the voice session itself is asked of it, before
    /// anything is uploaded or transcribed. Only an ask is refused for another request in flight.
    private func refusal(_ model: LauncherModel, forAsk: Bool) -> String? {
        if let why = model.voiceSession.preflight(model) {
            return why == .off ? why.spoken + " Turn off Answer with Varnick's own steps in Settings › Experimental on this Mac." : why.spoken
        }
        if forAsk, !canTake(model) { return VoiceLines.busy }
        return nil
    }

    /// Whether the voice session can take a request now: none is being answered, here or at the Mac.
    private func canTake(_ model: LauncherModel) -> Bool { !ledger.busy() && !model.voiceSession.requestInFlight }

    private func accepted(_ id: String) -> PeerReply {
        var reply = PeerReply.success()
        reply.voice = PeerVoiceReply(id: id)
        return reply
    }

    /// A segment is on its way: its words are made at once, and added to its device's request in the order the segments came.
    private func segment(_ id: String, ask: PeerVoiceAsk, run: String, device: String, pcm: Data, model: LauncherModel) {
        let began = Date()
        // Apple's pass and, with this Mac's switch on, Scribe's start together (ADR 0047).
        let apple = Task { try await Self.transcribe(pcm) }
        let scribe = ScribeRun.start { pcm }
        let whyNot = ScribeRun.whyNot
        let transcription = Task { await Self.words(apple: apple, scribe: scribe, whyNot: whyNot, began: began) }
        let before = applied[device]
        applied[device] = Task {
            let heard = await transcription.value
            await before?.value
            guard !Task.isCancelled else { return ledger.finish(id, now: Date()) }
            addToRequest(id, words: heard.result, how: heard.how, ask: ask, run: run, device: device, model: model, began: began)
        }
    }

    /// A segment's words, or why there are none, added to the request being collected for `device`. The newest segment of a request is left open, so the
    /// cap's timer can take the request on it; the one before it is closed.
    private func addToRequest(_ id: String, words: Result<String, Error>, how: String, ask: PeerVoiceAsk, run: String, device: String, model: LauncherModel,
                              began: Date) {
        func add(_ event: PeerVoiceEvent) { ledger.add(event, to: id, now: Date()) }
        let text: String
        switch words {
        case .success(let heard):
            text = heard
        case .failure(let error):
            let failure = error as? Failure ?? .transcriber("transcriber")
            NSLog("Varnick: voice mode segment timing: failed, \(failure.kind) after \(Date().timeIntervalSince(began).secondsText)\(how)")
            return add(PeerVoiceEvent(.failed, text: failure.line, failure: failure.kind))
        }
        let beganBefore = collector.began(of: device)
        let step = collector.add(text, device: device, run: run, now: Date(), canTake: canTake(model))
        let unchanged = collector.began(of: device) == beganBefore
        NSLog("Varnick: voice mode segment timing: \(step.kind) after \(Date().timeIntervalSince(began).secondsText)\(how)")
        let previous = holders[device]?.id
        func hold(_ request: String, _ event: PeerVoiceEvent) {
            if let previous, previous != id { ledger.finish(previous, now: Date()) }
            holders[device] = (id, ask, request)
            add(event)
            if let started = collector.began(of: device), started != beganBefore { watchCap(device: device, began: started, model: model) }
        }
        switch step {
        case .collected(let request) where request.isEmpty:
            // Nothing is collected (a blank segment, or "over" alone): the request there was, if any, belonged to another run.
            if let previous { ledger.finish(previous, now: Date()) }
            holders[device] = nil
            add(PeerVoiceEvent(.collected, text: ""))
            ledger.finish(id, now: Date())
        case .collected(let request) where unchanged && request == holders[device]?.text:
            // A segment that added nothing: told what there is, and closed.
            add(PeerVoiceEvent(.collected, text: request))
            ledger.finish(id, now: Date())
        case .collected(let request):
            hold(request, PeerVoiceEvent(.collected, text: request))
        case .busy(let request):
            hold(request, PeerVoiceEvent(.collected, text: request, spoken: VoiceLines.busy, failure: "busy"))
        case .take(let request):
            if let previous { ledger.finish(previous, now: Date()) }
            holders[device] = nil
            ledger.markAsking(id)
            add(PeerVoiceEvent(.heard, text: request))
            Task { await self.ask(id, words: request, ask: ask, model: model, began: began) }
        }
    }

    /// The cap: a request is taken as it stands `VoiceCollector.maxSeconds` after its first segment, even if no segment comes (and later if the voice
    /// session is busy, until it is not).
    private func watchCap(device: String, began: Date, model: LauncherModel) {
        Task {
            try? await Task.sleep(for: .seconds(max(0, VoiceCollector.maxSeconds - Date().timeIntervalSince(began))))
            while !Task.isCancelled {
                switch collector.takeDue(device: device, began: began, canTake: canTake(model)) {
                case nil:
                    return
                case .take(let request)?:
                    guard let held = holders.removeValue(forKey: device) else { return }
                    ledger.markAsking(held.id)
                    ledger.add(PeerVoiceEvent(.heard, text: request), to: held.id, now: Date())
                    return await ask(held.id, words: request, ask: held.ask, model: model, began: Date())
                default:
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    /// The request is over (or typed): the voice session is asked, and the ledger entry follows it to its end.
    private func ask(_ id: String, words: String, ask: PeerVoiceAsk, model: LauncherModel, began: Date) async {
        func add(_ event: PeerVoiceEvent) { ledger.add(event, to: id, now: Date()) }
        var ending = "-"
        defer {
            // However it ended, the phone reads an end.
            if ledger.read(id, after: Int.max)?.done == false {
                add(PeerVoiceEvent(.failed, text: "The request ended.", failure: "ended"))
                ending = "ended"
            }
            NSLog("Varnick: voice mode request timing: ended \(ending) after \(Date().timeIntervalSince(began).secondsText)")
        }
        let asker = ask.hint(now: Date(), hostZone: .current, hostUnits: .host)
        for await update in model.voiceSession.ask(words, device: .phone, moment: asker.moment, zone: asker.zone, units: asker.units) {
            switch update {
            case .began:
                break
            case .refused(let refusal):
                ending = "refused, \(refusal.logKind)"
                add(PeerVoiceEvent(.failed, text: refusal.spoken, failure: refusal.logKind))
            case .event(let event):
                if case .answered(let answer) = event {
                    let renderStarted = Date()
                    let speakable = VoiceReply.speakable(answer) ?? VoiceReply.nothingSpeakable
                    if ledger.wantsPieces(id) {
                        // The words go at once and the voice follows in pieces as it is made; the last piece ends the request (option 02 of
                        // `voice-mode-answers-come-late-after-a-silent-wait`). The gap from this line to the page server's access line of the status that carried the
                        // first piece is what pieces cut.
                        add(PeerVoiceEvent.answeredInPieces(text: answer))
                        NSLog("Varnick: voice mode answer timing: words written \(Date().timeIntervalSince(began).secondsText) after the request began, voice in pieces")
                        let rendering = VoiceRender.pieces(speakable)
                        var count = 0
                        var first: TimeInterval?
                        var last: TimeInterval = 0
                        for await piece in rendering.events {
                            last = Date().timeIntervalSince(renderStarted)
                            if first == nil { first = last }
                            count += 1
                            add(piece)
                        }
                        let by = await rendering.by.value
                        ending = "answered, voice \(by)"
                        NSLog("Varnick: voice mode answer pieces timing: first \(first?.secondsText ?? "none") after the answer was read, last \(last.secondsText), \(count) pieces, voice \(by)")
                    } else {
                        let rendered = await VoiceRender.wav(speakable)
                        let made = Date().timeIntervalSince(renderStarted)
                        ending = "answered, voice \(rendered?.by ?? "none")"
                        add(PeerVoiceEvent.answered(text: answer, audio: rendered?.wav))
                        // Written now: the gap to the page server's access line of the status that carried it is what the held ask cuts.
                        NSLog("Varnick: voice mode answer timing: written \(Date().timeIntervalSince(began).secondsText) after the request began, audio took \(made.secondsText), voice \(rendered?.by ?? "none")")
                    }
                } else {
                    let session = model.voiceSession.requestPane.map { Zmx.sessionName($0) } ?? ""
                    if let sent = PeerVoiceEvent.of(event, session: session) {
                        add(sent)
                        if sent.ends { ending = sent.kind.rawValue }
                    }
                }
            }
        }
    }

    /// The Voice session's earlier exchanges for the Voice mode view (`voiceExchanges`; ADR 0043's amendment of 2026-10-31): the session the next request
    /// continues, read from its own transcript off the main actor. No such session is an empty list, not an error. Counts and timing are logged, never a word.
    func exchanges(model: LauncherModel) async -> PeerReply {
        let began = Date()
        var reply = PeerReply.success()
        guard let source = model.voiceSession.exchangesSource() else {
            NSLog("Varnick: voice exchanges phone: no session to continue [%.2f s]", Date().timeIntervalSince(began))
            reply.voiceExchanges = PeerVoiceExchanges()
            return reply
        }
        let read = await Task.detached(priority: .userInitiated) { () -> (PeerVoiceExchanges, Int)? in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: source.path), options: .mappedIfSafe) else { return nil }
            let all = TranscriptReader.exchanges(data)
            return (VoiceExchanges.reply(from: all, unfinished: source.unfinished), all.count)
        }.value
        guard let (found, total) = read else {
            // The hook reported a transcript Claude Code hasn't written yet (the first prompt is still being taken): nothing to show.
            NSLog("Varnick: voice exchanges phone: no transcript yet [%.2f s]", Date().timeIntervalSince(began))
            reply.voiceExchanges = PeerVoiceExchanges()
            return reply
        }
        NSLog("Varnick: voice exchanges phone: %d prompts, %d sent, %d left out [%.2f s]", total, found.exchanges.count, found.omitted, Date().timeIntervalSince(began))
        reply.voiceExchanges = found
        return reply
    }

    private static func lowercaseUUID(_ text: String) -> String? {
        UUID(uuidString: text) == nil ? nil : text.lowercased()
    }
}
