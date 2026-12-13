import Foundation

/// A Claude pane's files as its own watch reads them twice a second: the session file the SessionStart hook writes, the message file, the turn
/// file, and the transcript the session file names. One `look` is every stat, read and parse of a tick and nothing of the app's, so the pane
/// runs it off the main thread (`found`) and takes what it returns; a caller that needs the answer at once calls `look` itself. It still asks
/// twice a second and is told nothing by the disk: a hook replaces its file, a transcript's path moves with /clear, and a network or iCloud
/// folder may send no events, while asking costs seven `lstat`s a pane (`make bench-panes`).
public enum PaneFiles {
    /// A file's date and length at a look. Either moving is a change: on a disk that dates files to the second (a network folder), an entry
    /// appended within the second of the last look moves only the length.
    struct Stamp: Equatable, Sendable {
        var modified: Date
        var size: Int64
    }

    public struct Parts: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// The conversation the session file reports, which /clear and /resume move.
        public static let conversation = Parts(rawValue: 1)
        /// The message, then the turn: a Done in this look is folded into a message the same look holds.
        public static let turn = Parts(rawValue: 2)
        /// The /rename name, whether Claude has titled the conversation, and the context use, from the transcript's last 64 KB.
        public static let titles = Parts(rawValue: 4)
    }

    /// What a pane has taken from its files so far: each file's stamp when it was last read. A new pane knows nothing.
    public struct Known: Equatable, Sendable {
        /// Whether a reading of the message has been taken yet (the first is a starting point and raises nothing). The pane sets it, as it
        /// does for a session on a peer, whose message its host sends.
        public var messageKnown = false
        var conversation: Stamp?
        var message: Stamp?
        var turnFile: Stamp?
        /// What the turn file held when it was last read, before the transcript's correction, and the transcript then.
        var recordedTurn: PaneTurn?
        var turnTranscript: Transcript?
        /// `transcript_path` from the session file, read again when that file changes.
        var transcript: Transcript?
        /// The transcript when its tail was last searched for its names.
        var titles: Transcript?

        public init() {}

        /// When the conversation's transcript was last written, as the last look that found a turn file stamped it; nil before one has.
        public var transcriptWrittenAt: Date? { turnTranscript?.stamp?.modified }

        /// Has the next look search the transcript's tail for its names again, whatever its stamp. For the pane when it moves to another
        /// conversation: a look whose session file was replaced between its reads has the new transcript's names before the pane knows of
        /// the move, and the pane keeps them under the conversation it is leaving.
        public mutating func forgetTitles() { titles = nil }
    }

    /// A transcript as a look left it. Another path is another conversation's, whatever its stamp.
    struct Transcript: Equatable, Sendable {
        var path: String
        /// The transcript's own; for `Known.transcript`, the session file's when it named `path`.
        var stamp: Stamp?
    }

    /// What a look found changed, and what the pane knows once it has taken it.
    public struct Found: Sendable {
        /// What the pane knew when the look began. A look that ran off the main thread is dropped if the pane knows something else by the time
        /// it comes back (it read its files itself meanwhile): the next look finds the change again.
        public var from: Known
        public var known: Known
        /// The session id the session file reports, when that file has changed and could be read.
        public var conversation: String?
        /// Whether the message was read, and what it is now (nil for none).
        public var readMessage = false
        public var message: PaneMessage?
        /// The turn, corrected from the transcript, when the turn file or the transcript has changed.
        public var turn: PaneTurn?
        /// What the transcript's tail holds of its names, when the transcript has changed and could be read.
        public var titles: (customTitle: String?, hasClaudeTitle: Bool)?
        /// What the same read found of the context use (`TranscriptReader.context`); nil when the tail held none, which leaves the pane's as it was.
        public var context: ContextUse?
    }

    public static func look(at id: UUID, knowing known: Known, parts: Parts) -> Found {
        var found = Found(from: known, known: known)
        if parts.contains(.conversation) { lookAtConversation(id, &found) }
        if parts.contains(.turn) {
            lookAtMessage(id, &found)
            lookAtTurn(id, &found)
        }
        if parts.contains(.titles) { lookAtTitles(id, &found) }
        return found
    }

    /// Concurrent, and not the tasks' shared threads: a disk that doesn't answer holds the one thread of the look that is waiting on it, so
    /// the panes on other disks go on. A pane asks for one look at a time (`ClaudeSession.lookingAtFiles`), so a stuck disk holds one thread
    /// a pane that reads it, and no more. (A shared serial queue let one look that never returned freeze every pane's status dots.)
    private static let queue = DispatchQueue(label: "com.zabaca.varnick.pane-files", qos: .userInitiated, attributes: .concurrent)

    /// `look`, off the caller's thread. It stays on the caller's actor up to the queue and back (`isolation`), so a pane's look never waits
    /// for one of the tasks' threads either.
    public static func found(at id: UUID, knowing known: Known, parts: Parts, isolation: isolated (any Actor)? = #isolation) async -> Found {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: look(at: id, knowing: known, parts: parts)) }
        }
    }

    /// `transcript_path` from the session file, parsed only when that file has changed since the path was read, so a look costs a stat.
    public static func transcriptPath(for id: UUID, knowing known: inout Known) -> String? {
        let stamp = PaneFolder.stamp(PaneFolder.sessionFile(for: id).path)
        if let cached = known.transcript, cached.stamp == stamp { return cached.path }
        // Only kept once read: a half-written file is read again at the next look.
        guard let path = PaneFolder.transcriptPath(for: id) else { return nil }
        known.transcript = Transcript(path: path, stamp: stamp)
        return path
    }

    private static func lookAtConversation(_ id: UUID, _ found: inout Found) {
        let file = PaneFolder.sessionFile(for: id)
        guard let stamp = PaneFolder.stamp(file.path), stamp != found.known.conversation,
              let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let reported = json["session_id"] as? String else { return }
        // Only stamped once parsed: a half-written file is read again at the next look.
        found.known.conversation = stamp
        found.conversation = reported
    }

    private static func lookAtMessage(_ id: UUID, _ found: inout Found) {
        let stamp = PaneFolder.stamp(PaneFolder.messageFile(for: id).path)
        guard !found.known.messageKnown || stamp != found.known.message else { return }
        found.known.message = stamp
        found.readMessage = true
        found.message = stamp == nil ? nil : PaneFolder.message(for: id)
    }

    /// The turn file when it has changed, and the transcript's correction when either has, whatever the word (`PaneFolder.corrected`).
    /// Without a turn file nothing is read, and a word that can't be read yet is read again at the next look.
    private static func lookAtTurn(_ id: UUID, _ found: inout Found) {
        guard let stamp = PaneFolder.stamp(PaneFolder.turnFile(for: id).path) else { return }
        let fileChanged = stamp != found.known.turnFile
        let path = transcriptPath(for: id, knowing: &found.known)
        let transcript = path.map { Transcript(path: $0, stamp: PaneFolder.stamp($0)) }
        guard fileChanged || transcript != found.known.turnTranscript,
              let recorded = fileChanged ? PaneFolder.recordedTurn(for: id) : found.known.recordedTurn else { return }
        // The stamp taken before the word was read: a hook writing in between is read again, never missed.
        found.known.turnFile = stamp
        found.known.recordedTurn = recorded
        found.known.turnTranscript = transcript
        found.turn = PaneFolder.corrected(recorded, for: id, transcriptPath: path)
    }

    private static func lookAtTitles(_ id: UUID, _ found: inout Found) {
        guard let path = transcriptPath(for: id, knowing: &found.known), let stamp = PaneFolder.stamp(path) else { return }
        let transcript = Transcript(path: path, stamp: stamp)
        guard transcript != found.known.titles else { return }
        found.known.titles = transcript
        guard let facts = TranscriptReader.tailFacts(path: path) else { return }
        found.titles = (facts.customTitle, facts.hasClaudeTitle)
        found.context = facts.context
    }
}
