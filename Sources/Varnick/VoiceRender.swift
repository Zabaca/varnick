import AVFoundation
import VarnickPeer

// What the phone hears of a reply (option 05 of `phone-page-is-only-a-browser-tab`): the reply's spoken form made into audio on this Mac, in the voice
// the Voice setting chooses (ElevenLabs when chosen and it answers, else the installed voice), recorded instead of played. The phone plays it.
// The audio goes to the phone as one 16 kHz mono WAV (`VoiceAudio.wav`); one that would not fit in a reply line is left out and the phone shows the text alone.
// For a page that plays pieces (option 02 of `voice-mode-answers-come-late-after-a-silent-wait`) it goes as small WAVs as it is made (`VoicePieces`), up to the
// same cap in all.

/// The buffers of one rendering, converted as they arrive to 16-bit mono at `VoiceAudio.replyRate`. Thread-safe: the synthesizer and the ElevenLabs
/// stream call `add` from their own queues. Whole, it gathers the audio for `wav()`; given a stream (`pieces`), it puts a `piece` event on it each time the
/// audio has filled one (`VoicePieces`), and `rest()` gives what is left.
final class VoiceRecording: @unchecked Sendable, SpeechSink {
    private static let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(VoiceAudio.replyRate), channels: 1, interleaved: true)!

    private let lock = NSLock()
    private var pcm = Data()
    private var tooLong = false
    private var ended = false
    private var completed = false
    private var waiting: CheckedContinuation<Void, Never>?
    private var converter: AVAudioConverter?
    private var source: AVAudioFormat?
    private let out: AsyncStream<PeerVoiceEvent>.Continuation?
    private var cutting = VoicePieces()

    init(pieces out: AsyncStream<PeerVoiceEvent>.Continuation? = nil) { self.out = out }

    /// False once the rendering would not fit in a reply: nothing more is wanted (whole, there is no WAV; in pieces, what went out is all there is).
    var isAccepting: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !tooLong
    }

    /// A rendered buffer; an empty one ends the rendering.
    func add(_ buffer: AVAudioBuffer) {
        guard let buffer = buffer as? AVAudioPCMBuffer else { return }
        guard buffer.frameLength > 0 else { return finish(normally: true) }
        lock.lock()
        defer { lock.unlock() }
        guard !ended, !tooLong, let converted = convert(buffer) else { return }
        if let out {
            if let wav = cutting.add(converted) { out.yield(PeerVoiceEvent.piece(wav, last: false)) }
            tooLong = cutting.cut
            return
        }
        // The WAV's 44 byte header counts against what a reply line carries.
        if pcm.count + converted.count + 44 > VoiceAudio.maxReplyBytes {
            tooLong = true
            return
        }
        pcm.append(converted)
    }

    /// With the lock held.
    private func convert(_ buffer: AVAudioPCMBuffer) -> Data? {
        if converter == nil || source != buffer.format {
            guard let made = AVAudioConverter(from: buffer.format, to: Self.target) else { return nil }
            converter = made
            source = buffer.format
        }
        guard let converter, let out = AudioConversion.convert(buffer, using: converter, to: Self.target), let samples = out.int16ChannelData?[0] else { return nil }
        return Data(bytes: samples, count: Int(out.frameLength) * 2)
    }

    /// Returns when the rendering has ended or `timeout` has passed; true if it ended by its own last buffer.
    @discardableResult
    func finished(timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            lock.lock()
            if ended {
                lock.unlock()
                continuation.resume()
                return
            }
            waiting = continuation
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [self] in finish(normally: false) }
        }
        return endedByLastBuffer
    }

    /// Whether the rendering ended by its own empty last buffer, and not by the timeout.
    private var endedByLastBuffer: Bool {
        lock.lock()
        defer { lock.unlock() }
        return completed
    }

    private func finish(normally: Bool) {
        lock.lock()
        ended = true
        if normally { completed = true }
        let waiter = waiting
        waiting = nil
        lock.unlock()
        waiter?.resume()
    }

    /// The rendering as a WAV; nil when nothing was rendered or it was too long for a reply.
    func wav() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard !tooLong, !pcm.isEmpty else { return nil }
        return VoiceAudio.wav(pcm16: pcm, rate: VoiceAudio.replyRate)
    }

    // MARK: In pieces

    /// How the audio stands in pieces: whether any has been made, how many pieces have gone out and whether it was cut at the cap.
    var piecesState: (hasAudio: Bool, sent: Int, cut: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (!cutting.isEmpty, cutting.count, cutting.cut)
    }

    /// The audio that has not gone out, as the last piece's WAV; nil if none is left. Closes the recording: no more is taken.
    func rest() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        ended = true
        return cutting.finish()
    }
}

enum VoiceRender {
    /// The WAV of `text` in the Voice setting's voice, and who made it for the timing line; nil when no audio could be made or it was too long.
    @MainActor
    static func wav(_ text: String) async -> (wav: Data, by: String)? {
        let settings = Settings.shared
        if settings.speaksInElevenLabs, let key = await ElevenLabs.apiKey() {
            let recording = VoiceRecording()
            let outcome = await ElevenLabs.speak(text, voice: settings.elevenLabsVoice, key: key, into: recording)
            if case .played = outcome, let wav = recording.wav() { return (wav, "ElevenLabs") }
            // Too long for a reply in one voice is too long in the other: the phone shows the words.
            if !recording.isAccepting { return nil }
        }
        let recording = VoiceRecording()
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = settings.voice.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: settings.voice)
        synthesizer.write(utterance) { buffer in recording.add(buffer) }
        await recording.finished(timeout: 15)
        withExtendedLifetime(synthesizer) {}
        return recording.wav().map { ($0, "installed voice") }
    }

    /// The voice of `text` in pieces as it is made (the same voices as `wav`): `piece` events in order, the last marked `last` and, when the voice stopped short,
    /// carrying why (`cut` at the audio cap, `stopped` by a failure). Exactly one is last, and the stream ends after it. `by` says who made it, for the timing
    /// line. ElevenLabs falls back to the installed voice only before its first piece has gone: after, starting again would repeat the start.
    @MainActor
    static func pieces(_ text: String) -> (events: AsyncStream<PeerVoiceEvent>, by: Task<String, Never>) {
        let (events, out) = AsyncStream.makeStream(of: PeerVoiceEvent.self)
        let by = Task { @MainActor () -> String in
            let made = await make(text, into: out)
            out.finish()
            return made
        }
        return (events, by)
    }

    @MainActor
    private static func make(_ text: String, into out: AsyncStream<PeerVoiceEvent>.Continuation) async -> String {
        let settings = Settings.shared
        if settings.speaksInElevenLabs, let key = await ElevenLabs.apiKey() {
            let recording = VoiceRecording(pieces: out)
            let outcome = await ElevenLabs.speak(text, voice: settings.elevenLabsVoice, key: key, into: recording)
            var played = false
            if case .played = outcome { played = true }
            let state = recording.piecesState
            // A piece has gone, or the voice finished with audio: it is the reply's voice, whole or stopped where it was. Otherwise nothing has gone out and the
            // installed voice makes the whole reply, as it does when the whole WAV is sent.
            if state.sent > 0 || (played && state.hasAudio) || state.cut {
                let failure = state.cut ? "cut" : (played ? nil : "stopped")
                out.yield(PeerVoiceEvent.piece(recording.rest(), last: true, failure: failure))
                return "ElevenLabs"
            }
            _ = recording.rest()
        }
        let recording = VoiceRecording(pieces: out)
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = settings.voice.isEmpty ? nil : AVSpeechSynthesisVoice(identifier: settings.voice)
        synthesizer.write(utterance) { buffer in recording.add(buffer) }
        let completed = await recording.finished(timeout: 15)
        withExtendedLifetime(synthesizer) {}
        let state = recording.piecesState
        let failure = state.cut ? "cut" : (state.hasAudio && !completed ? "stopped" : nil)
        out.yield(PeerVoiceEvent.piece(recording.rest(), last: true, failure: failure))
        return state.hasAudio ? "installed voice" : "none"
    }
}
