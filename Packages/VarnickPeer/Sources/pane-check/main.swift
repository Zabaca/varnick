import Foundation
import VarnickPeer

// `make check-panes`: what a Claude pane's watch finds changed in its files (`PaneFiles`, Packages/VarnickPeer) in a scratch folder, with no
// Varnick: the session file, the message file, the turn file and the transcript, each written in place, replaced by rename, truncated, deleted
// and made again, and changed with its date kept; what a look leaves unread; a look off the caller's thread; and the tail's lines
// (`TranscriptReader`). `make bench-panes` is the same program with `bench` (Bench.swift).
// Neither Varnick nor this package has a test target; this is how `check-update` works. One `error:` line a failed case, exit 1 if there was any.

if CommandLine.arguments.dropFirst().first == "bench" {
    try MainActor.assumeIsolated { try bench(arguments: Array(CommandLine.arguments.dropFirst(2))) }
    exit(0)
}

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-panes: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("pane-check-\(UUID().uuidString)", isDirectory: true)
defer { try? FileManager.default.removeItem(at: scratch) }
SupportFolder.url = scratch.appendingPathComponent("support", isDirectory: true)
let projects = scratch.appendingPathComponent("projects", isDirectory: true)
try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)

/// Dates a second apart, so a file's date moves or stays only as a case says.
let start = Date(timeIntervalSince1970: 1_800_000_000)
var clock = 0
func later() -> Date {
    clock += 1
    return start.addingTimeInterval(TimeInterval(clock))
}

func date(_ url: URL, _ date: Date) { try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }

/// Written over the file where it is, as a hook's `>` does, and dated.
func write(_ text: String, _ url: URL, at when: Date) {
    if let handle = try? FileHandle(forWritingTo: url) {
        try? handle.truncate(atOffset: 0)
        try? handle.write(contentsOf: Data(text.utf8))
        try? handle.close()
    } else {
        try? Data(text.utf8).write(to: url)
    }
    date(url, when)
}

/// Written beside the file and renamed over it, so the name holds another file, and dated.
func replace(_ text: String, _ url: URL, at when: Date) {
    try? Data(text.utf8).write(to: url, options: .atomic)
    date(url, when)
}

func append(_ text: String, _ url: URL, at when: Date) {
    guard let handle = try? FileHandle(forWritingTo: url) else { return write(text, url, at: when) }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: Data(text.utf8))
    try? handle.close()
    date(url, when)
}

/// Cut to its first `bytes` bytes where it is, and dated.
func truncate(_ url: URL, to bytes: Int, at when: Date) {
    if let handle = try? FileHandle(forWritingTo: url) {
        try? handle.truncate(atOffset: UInt64(bytes))
        try? handle.close()
    }
    date(url, when)
}

func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }

let stamps: ISO8601DateFormatter = {
    let dates = ISO8601DateFormatter()
    dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return dates
}()
func assistant(_ text: String, at when: Date) -> String {
    #"{"type":"assistant","timestamp":"\#(stamps.string(from: when))","message":{"role":"assistant","content":[{"type":"text","text":"\#(text)"}]}}"# + "\n"
}
func interrupt(at when: Date) -> String {
    #"{"type":"user","timestamp":"\#(stamps.string(from: when))","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}"# + "\n"
}
func named(_ name: String) -> String { #"{"type":"custom-title","customTitle":"\#(name)","sessionId":"s"}"# + "\n" }
let claudeTitle = #"{"type":"ai-title","aiTitle":"A title of Claude's","sessionId":"s"}"# + "\n"
func session(_ conversation: String, transcript: URL) -> String { #"{"session_id":"\#(conversation)","transcript_path":"\#(transcript.path)"}"# }
func message(_ text: String) -> String { #"{"tool_name":"PushNotification","tool_input":{"message":"\#(text)"}}"# }

/// A pane as the app keeps one: what it knows, moved on by each look it takes.
final class Pane {
    let id = UUID()
    var known = PaneFiles.Known()
    var sessionFile: URL { PaneFolder.sessionFile(for: id) }
    var turnFile: URL { PaneFolder.turnFile(for: id) }
    var messageFile: URL { PaneFolder.messageFile(for: id) }

    init() { try? FileManager.default.createDirectory(at: PaneFolder.url(for: id), withIntermediateDirectories: true) }

    func take(_ found: PaneFiles.Found) -> PaneFiles.Found {
        known = found.known
        if found.readMessage { known.messageKnown = true }
        return found
    }

    func look(_ parts: PaneFiles.Parts = [.conversation, .turn, .titles]) -> PaneFiles.Found {
        take(PaneFiles.look(at: id, knowing: known, parts: parts))
    }

    func transcript(_ name: String) -> URL { projects.appendingPathComponent(name + ".jsonl") }
}

func nothing(_ found: PaneFiles.Found) -> Bool {
    found.conversation == nil && !found.readMessage && found.turn == nil && found.titles == nil && found.known == found.from
}

// MARK: A file's date

expect("no file has no date", PaneFolder.modificationDate(scratch.appendingPathComponent("none").path) == nil)
#if canImport(Darwin)
// A message's id is its file's date, and a relay of another build reads the same file through Foundation.
let dated = scratch.appendingPathComponent("dated")
FileManager.default.createFile(atPath: dated.path, contents: Data())
var unequal = [String]()
for index in 0 ..< 200 {
    var times = [timespec(tv_sec: 1_600_000_000 + index * 1_234_567, tv_nsec: (index * 7_654_321 + 999_999_000) % 1_000_000_000), timespec()]
    times[1] = times[0]
    utimensat(AT_FDCWD, dated.path, &times, 0)
    let foundation = (try? FileManager.default.attributesOfItem(atPath: dated.path))?[.modificationDate] as? Date
    if PaneFolder.modificationDate(dated.path) != foundation { unequal.append("\(times[0].tv_sec).\(times[0].tv_nsec)") }
}
expect("a file's date is the one Foundation gives, to the nanosecond", unequal.isEmpty, unequal.prefix(3).joined(separator: ", "))
#endif

// MARK: A pane with no files

let empty = Pane()
let first = empty.look()
expect("with no files the first look reads the message as none and nothing else",
       first.readMessage && first.message == nil && first.conversation == nil && first.turn == nil && first.titles == nil)
expect("and the next look reads nothing", nothing(empty.look()))

// MARK: The session file

let pane = Pane()
_ = pane.look()
let one = pane.transcript("one"), two = pane.transcript("two")
write(session("one", transcript: one), pane.sessionFile, at: later())
expect("a session file written is the conversation it reports", pane.look().conversation == "one")
expect("unchanged, it is not read again", nothing(pane.look()))

let halfAt = later()
write(#"{"session_id":"two"]"#, pane.sessionFile, at: halfAt)
expect("a session file that doesn't parse reports nothing", pane.look().conversation == nil)
write(#"{"session_id":"two"}"#, pane.sessionFile, at: halfAt)
expect("and is read again once it does, though its date and length are the same", pane.look().conversation == "two")

replace(session("three", transcript: one), pane.sessionFile, at: later())
expect("a session file replaced by rename is read", pane.look().conversation == "three")
let keptAt = later()
replace(session("four", transcript: one), pane.sessionFile, at: keptAt)
_ = pane.look()
replace(session("fourteen", transcript: one), pane.sessionFile, at: keptAt)
expect("one replaced with its date kept is read by its length", pane.look().conversation == "fourteen")

remove(pane.sessionFile)
expect("a session file deleted reports nothing", pane.look().conversation == nil)
write(session("fourteen", transcript: one), pane.sessionFile, at: later())
expect("made again, it is read", pane.look().conversation == "fourteen")
write("", pane.sessionFile, at: later())
expect("truncated to nothing, it reports nothing", pane.look().conversation == nil)
write(session("one", transcript: one), pane.sessionFile, at: later())
expect("and written again, it is read", pane.look().conversation == "one")

// MARK: The turn file

let turnAt = later()
write("working", pane.turnFile, at: turnAt)
var found = pane.look()
expect("a turn file written is the turn, begun at the file's date", found.turn?.turn == .working && found.turn?.since == turnAt, "\(String(describing: found.turn))")
expect("unchanged, it is not read again", nothing(pane.look()))
write("waiting", pane.turnFile, at: later())
expect("a word written over it, the same length, is read by its date", pane.look().turn?.turn == .waiting)
replace("permission", pane.turnFile, at: later())
expect("a turn file replaced by rename is read", pane.look().turn?.turn == .permission)
let wordAt = later()
write("plan", pane.turnFile, at: wordAt)
_ = pane.look()
write("question", pane.turnFile, at: wordAt)
expect("a word written with the file's date kept is read by its length", pane.look().turn?.turn == .question)
remove(pane.turnFile)
expect("a turn file deleted leaves the turn as it was", pane.look().turn == nil)
write("working", pane.turnFile, at: later())
expect("made again, it is read", pane.look().turn?.turn == .working)
write("", pane.turnFile, at: later())
expect("truncated to nothing, it is no turn", pane.look().turn == nil)
let workingAt = later()
write("working", pane.turnFile, at: workingAt)
expect("and written again, it is read", pane.look().turn?.turn == .working)

// MARK: The transcript, for the turn

write(assistant("On it.", at: later()), one, at: later())
found = pane.look([.conversation, .turn])
expect("an entry in the transcript has the turn read again", found.turn?.turn == .working)
expect("unchanged, neither is read again", nothing(pane.look([.conversation, .turn])))
append(interrupt(at: later()), one, at: later())
found = pane.look([.conversation, .turn])
expect("an Esc appended to the transcript makes the working turn a waiting one", found.turn?.turn == .waiting && found.turn?.interrupted == true,
       "\(String(describing: found.turn))")
let appendedAt = later()
date(one, appendedAt)
_ = pane.look([.conversation, .turn])
append(assistant("Going on.", at: later()), one, at: appendedAt)
expect("an entry appended with the transcript's date kept is read by its length", pane.look([.conversation, .turn]).turn?.turn == .working)
let goingOn = assistant("Still going.", at: later())
write(goingOn + interrupt(at: later()), one, at: later())
expect("(an Esc again)", pane.look([.conversation, .turn]).turn?.turn == .waiting)
truncate(one, to: goingOn.utf8.count, at: later())
expect("a transcript truncated is read again: the Esc it held is gone", pane.look([.conversation, .turn]).turn?.turn == .working)
replace(assistant("On it.", at: later()) + interrupt(at: later()), one, at: later())
expect("a transcript replaced by rename is read", pane.look([.conversation, .turn]).turn?.turn == .waiting)
remove(one)
expect("a transcript deleted leaves the turn file's word", pane.look([.conversation, .turn]).turn?.turn == .working)
write(assistant("On it.", at: later()) + interrupt(at: later()), one, at: later())
expect("made again, it is read", pane.look([.conversation, .turn]).turn?.turn == .waiting)

// MARK: The transcript's names

found = pane.look()
expect("the names are read at the first look that asks for them, and there are none", found.titles != nil && found.titles?.customTitle == nil && found.titles?.hasClaudeTitle == false)
expect("unchanged, the transcript is not searched again", nothing(pane.look()))
append(named("Ledger"), one, at: later())
found = pane.look()
expect("a /rename appended is the name", found.titles?.customTitle == "Ledger" && found.titles?.hasClaudeTitle == false)
append(claudeTitle, one, at: later())
found = pane.look()
expect("a title of Claude's appended is seen, the name still there", found.titles?.customTitle == "Ledger" && found.titles?.hasClaudeTitle == true)
replace(named("Budget"), one, at: later())
expect("a transcript replaced by rename is searched again", pane.look().titles?.customTitle == "Budget")
let nameAt = later()
replace(named("Rent"), one, at: nameAt)
_ = pane.look()
replace(named("Rents"), one, at: nameAt)
expect("one replaced with its date kept is searched by its length", pane.look().titles?.customTitle == "Rents")
replace(goingOn + named("Rents"), one, at: later())
expect("(the name again, after an entry)", pane.look().titles?.customTitle == "Rents")
truncate(one, to: goingOn.utf8.count, at: later())
found = pane.look()
expect("a transcript truncated is searched again: the name it held is gone", found.titles != nil && found.titles?.customTitle == nil)
remove(one)
expect("a transcript deleted is not searched", pane.look().titles == nil)
let sameAt = later()
write(named("First"), one, at: sameAt)
expect("made again, it is searched", pane.look().titles?.customTitle == "First")
// /clear: the session file names another transcript, here one with the first one's date and length.
write(named("Other"), two, at: sameAt)
write(session("two", transcript: two), pane.sessionFile, at: later())
found = pane.look()
expect("another transcript named by the session file is searched, though its date and length are the first one's",
       found.conversation == "two" && found.titles?.customTitle == "Other", "\(String(describing: found.titles))")
expect("and the turn is read again from it", found.turn != nil)

// MARK: A session file replaced under a look

// /resume, with the hook's write landing after a look has read the conversation and before it reads the names: that look has the new
// transcript's names and the old conversation.
let three = pane.transcript("three")
write(named("Resumed"), three, at: later())
_ = pane.look(.conversation)
replace(session("three", transcript: three), pane.sessionFile, at: later())
found = pane.look([.turn, .titles])
expect("a look that read the conversation before the session file was replaced has the new transcript's names and no new conversation",
       found.conversation == nil && found.titles?.customTitle == "Resumed")
found = pane.look()
expect("the next look reports the conversation, and does not search the transcript again by itself", found.conversation == "three" && found.titles == nil)
// What the pane does when its conversation changes.
pane.known.forgetTitles()
found = pane.look()
expect("once the pane forgets the names, the next look searches the transcript again, unchanged as it is", found.titles?.customTitle == "Resumed")
expect("and once only", nothing(pane.look()))
write(session("two", transcript: two), pane.sessionFile, at: later())
_ = pane.look()

// MARK: The message

write(message("Build is green"), pane.messageFile, at: later())
found = pane.look()
expect("a message written is read", found.readMessage && found.message?.title == "Build is green")
expect("unchanged, it is not read again", nothing(pane.look()))
replace(message("Deploy is out"), pane.messageFile, at: later())
expect("a message replaced by rename is read", pane.look().message?.title == "Deploy is out")
remove(pane.messageFile)
found = pane.look()
expect("a message deleted is read as none", found.readMessage && found.message == nil)
write(message("Back"), pane.messageFile, at: later())
expect("made again, it is read", pane.look().message?.title == "Back")

// MARK: What a look is not asked for

write(session("three", transcript: one), pane.sessionFile, at: later())
write("waiting", pane.turnFile, at: later())
append(named("Late"), one, at: later())
found = pane.look(.turn)
expect("a look at the turn alone reads the turn", found.turn?.turn == .waiting)
expect("and leaves the conversation and the names", found.conversation == nil && found.titles == nil)
found = pane.look()
expect("which the next whole look finds", found.conversation == "three" && found.titles?.customTitle == "Late")

// MARK: Off the caller's thread

/// The app drops a look that was out while the pane read its files itself: what the look began from is no longer what the pane knows.
final class Box: @unchecked Sendable { var found: PaneFiles.Found? }
func away(_ pane: Pane, _ parts: PaneFiles.Parts) -> PaneFiles.Found? {
    let box = Box(), done = DispatchSemaphore(value: 0)
    let (id, known) = (pane.id, pane.known)
    Task.detached {
        box.found = await PaneFiles.found(at: id, knowing: known, parts: parts)
        done.signal()
    }
    return done.wait(timeout: .now() + 10) == .success ? box.found : nil
}

write("working", pane.turnFile, at: later())
let out = away(pane, [.conversation, .turn, .titles])
expect("a look off the caller's thread finds what one on it would", out?.turn?.turn == .working && out?.from == pane.known && out?.known != pane.known)
// The pane reads its turn itself before that look comes back.
let own = pane.look(.turn)
expect("the pane's own look meanwhile finds the same", own.turn?.turn == .working)
expect("so the look that was out no longer begins from what the pane knows, and is dropped", out?.from != pane.known)
let quiet = away(pane, [.conversation, .turn, .titles])
expect("a look that finds nothing leaves what the pane knows as it was", quiet.map(nothing) == true)
_ = pane.look(.turn)
expect("so a look out while the pane found nothing itself still stands", quiet?.from == pane.known)

// MARK: A look that never returns

// A transcript that is a FIFO with no writer stands in for a disk that doesn't answer: opening it for reading waits, as a read of a dead network folder does.
let stuck = Pane(), well = Pane()
let fifo = pane.transcript("fifo")
expect("a FIFO is made", mkfifo(fifo.path, 0o600) == 0)
write(session("stuck", transcript: fifo), stuck.sessionFile, at: later())
write(session("well", transcript: one), well.sessionFile, at: later())
let stuckDone = DispatchSemaphore(value: 0)
Task.detached {
    _ = await PaneFiles.found(at: stuck.id, knowing: stuck.known, parts: [.conversation, .turn, .titles])
    stuckDone.signal()
}
Thread.sleep(forTimeInterval: 0.3)
let beside = away(well, [.conversation, .turn, .titles])
expect("a look that never returns holds no other pane's", beside?.conversation == "well")
expect("and is still out", stuckDone.wait(timeout: .now() + 0.2) == .timedOut)
// A writer lets it go.
let release = open(fifo.path, O_WRONLY)
if release >= 0 { close(release) }
expect("it ends when the disk answers", stuckDone.wait(timeout: .now() + 10) == .success)

// MARK: The tail's lines

let tail = pane.transcript("tail")
write(named("Kept") + "\n\n" + assistant("After.", at: later()) + "\n" + String(named("Last").dropLast()), tail, at: later())
expect("empty lines are passed over, and a last line with no newline is read", TranscriptReader.customTitle(path: tail.path) == "Last")
let filler = assistant(String(repeating: "x", count: 1000), at: later())
/// An entry of exactly `bytes` bytes, its newline counted.
func entry(bytes: Int) -> String {
    let at = later()
    return assistant(String(repeating: "x", count: bytes - assistant("", at: at).utf8.count), at: at)
}
let tailSize = 64 * 1024
// The last 64 KB begin at the brace of a name's entry, which is the end of a longer line: read from there it would parse.
write("the line's beginning, before the tail " + named("Cut") + entry(bytes: tailSize - named("Cut").utf8.count), tail, at: later())
expect("a first line that begins before the tail is left out", TranscriptReader.customTitle(path: tail.path) == nil)
write(named("Cut") + entry(bytes: tailSize - named("Cut").utf8.count), tail, at: later())
expect("a first line that begins the file is read", TranscriptReader.customTitle(path: tail.path) == "Cut")
write(named("Far") + String(repeating: filler, count: 70), tail, at: later())
expect("an entry further back than the tail is not found", TranscriptReader.customTitle(path: tail.path) == nil)
write(String(repeating: filler, count: 70) + named("Whole") + String(repeating: filler, count: 30), tail, at: later())
expect("an entry whole in the tail is", TranscriptReader.customTitle(path: tail.path) == "Whole")
expect("no file is no name", TranscriptReader.customTitle(path: pane.transcript("none").path) == nil)

// MARK: The context use

/// Entries shaped as Claude Code writes them (made-up ids, text and numbers); a reply is written one entry a content block, each with the message's usage.
func reply(model: String = "claude-opus-4-5-20251101", input: Int = 6, created: Int = 0, read: Int = 0, sidechain: Bool = false, at when: Date) -> String {
    #"{"parentUuid":"p","isSidechain":\#(sidechain),"type":"assistant","message":{"model":"\#(model)","id":"msg_x","type":"message","role":"assistant","content":[{"type":"text","text":"Done."}],"stop_reason":"end_turn","usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(created),"cache_read_input_tokens":\#(read),"output_tokens":120,"service_tier":"standard"}},"uuid":"u","timestamp":"\#(stamps.string(from: when))"}"# + "\n"
}
let boundary = #"{"parentUuid":null,"isSidechain":false,"type":"system","subtype":"compact_boundary","content":"Conversation compacted","compactMetadata":{"trigger":"auto","preTokens":150000,"durationMs":60000},"uuid":"b"}"# + "\n"
let summary = #"{"type":"user","isSidechain":false,"isCompactSummary":true,"message":{"role":"user","content":"This session is being continued."},"uuid":"s"}"# + "\n"
/// What Claude Code writes within moments of a compaction marker: files and context re-attached, 100 KB to 3 MB of them (measured on real ones), a line each of 50 KB.
func attachments(kilobytes: Int) -> String {
    let one = #"{"type":"attachment","isSidechain":false,"attachment":{"type":"file","content":"\#(String(repeating: "x", count: 50 * 1024))"}}"# + "\n"
    return String(repeating: one, count: kilobytes / 50)
}
func context(_ text: String) -> ContextUse? {
    let file = pane.transcript("context")
    write(text, file, at: later())
    return TranscriptReader.tailFacts(path: file.path)?.context
}
let opus = "claude-opus-4-5-20251101"

var use = context(reply(input: 6, created: 780, read: 45_000, at: later()))
expect("input, cache-creation and cache-read tokens are the context", use?.tokens == 45_786 && use?.model == opus, "\(String(describing: use))")
expect("a 200k model is a percentage of its window", use?.limit == 200_000 && use?.amount == "23%" && use?.text == "Opus 4.5 · 23%", "\(String(describing: use?.text))")
use = context(reply(created: 100, at: later()) + reply(model: "claude-sonnet-4-5", read: 90_000, at: later()))
expect("the last reply is the one that counts, and its model", use?.tokens == 90_006 && use?.modelName == "Sonnet 4.5")
use = context(reply(read: 90_000, at: later()) + reply(read: 5_000, sidechain: true, at: later()))
expect("a subagent's entry is not the session's", use?.tokens == 90_006)
use = context(reply(read: 90_000, at: later()) + reply(model: "<synthetic>", input: 0, at: later()))
expect("a synthetic entry and one with no tokens are passed over", use?.tokens == 90_006)
use = context(reply(read: 250_000, at: later()))
expect("more than a 200k model's window is the long one, shown as tokens", use?.limit == nil && use?.fraction == nil && use?.amount == "250k")
use = context(reply(model: "claude-future-9-1", read: 150_000, at: later()))
expect("a model with no known window shows its tokens and no percentage", use?.limit == nil && use?.amount == "150k" && use?.text == "Future 9.1 · 150k", "\(String(describing: use?.text))")
use = context(named("Only a name") + #"{"type":"user","message":{"role":"user","content":"hi"}}"# + "\n")
expect("a transcript with no reply has no context use", use == nil)
expect("a tail with a line that is being written is passed over", context(reply(read: 90_000, at: later()) + #"{"type":"assistant","message":{"usage":"#)?.tokens == 90_006)

// A compaction: the marker, then attachments and the summary within moments, so the marker is out of the last 64 KB when a look comes.
use = context(reply(read: 150_000, at: later()) + boundary + summary)
expect("a compaction in the tail after the last reply: no count, the tokens it held", use?.tokens == nil && use?.amount == "compacted" && use?.compactedAt == 150_000, "\(String(describing: use))")
for kilobytes in [100, 3 * 1024] {
    use = context(reply(read: 150_000, at: later()) + boundary + attachments(kilobytes: kilobytes) + summary)
    expect("a compaction followed by \(kilobytes) KB of attachments is found past the tail", use?.tokens == nil && use?.compactedAt == 150_000 && use?.amount == "compacted", "\(String(describing: use))")
}
use = context(reply(read: 150_000, at: later()) + boundary + attachments(kilobytes: 3 * 1024) + summary + reply(read: 15_000, at: later()))
expect("a reply after it, the compaction out of the tail: the count, and no compaction found", use?.tokens == 15_006 && use?.compactedAt == nil)
expect("the pane keeps the compaction and the model it had", use?.after(ContextUse(model: "", tokens: nil, compactedAt: 150_000)).compactedAt == 150_000
       && ContextUse(model: "", tokens: nil, compactedAt: 150_000).after(ContextUse(model: opus, tokens: 150_000)).model == opus)
use = context(reply(read: 150_000, at: later()) + boundary + summary + reply(read: 15_000, at: later()))
expect("a reply after it in the tail counts again, with the compaction", use?.tokens == 15_006 && use?.compactedAt == 150_000)
use = context(boundary + summary)
expect("a compaction with no reply has no model", use == ContextUse(model: "", tokens: nil, compactedAt: 150_000) && use?.text == "compacted")
use = context(reply(read: 90_000, at: later()) + attachments(kilobytes: 300))
expect("a reply further back than the tail is found", use?.tokens == 90_006)
use = context(reply(read: 90_000, at: later()) + attachments(kilobytes: 9 * 1024))
expect("one further back than the search goes is not", use == nil)

// The search further back reads each byte once: a step reads only what the steps before it did not, so a transcript with no reply reads its 8 MB and not the sum of every window.
func reads(_ text: String) -> (use: ContextUse?, sizes: [Int]) {
    let file = pane.transcript("context")
    write(text, file, at: later())
    var sizes: [Int] = []
    let use = TranscriptReader.tailFacts(path: file.path, onRead: { sizes.append($0) })?.context
    return (use, sizes)
}
let mebibyte = 1024 * 1024
var read = reads(reply(read: 90_000, at: later()) + attachments(kilobytes: 9 * 1024))
expect("a transcript with no reply in 8 MB reads the 64 KB tail and then each window's earlier bytes", read.use == nil && read.sizes.count == 5 && read.sizes.first == 64 * 1024, "\(read.sizes)")
expect("and no more than 8 MB in all", read.sizes.reduce(0, +) == 8 * mebibyte, "\(read.sizes.reduce(0, +))")
expect("each step reads the bytes the window adds", read.sizes == [64 * 1024, 192 * 1024, 768 * 1024, 3 * mebibyte, 4 * mebibyte], "\(read.sizes)")
read = reads(reply(read: 90_000, at: later()) + attachments(kilobytes: 300))
expect("a reply 300 KB back is found in the second step, which read only the 192 KB before the tail", read.use?.tokens == 90_006 && read.sizes.count >= 2 && read.sizes.reduce(0, +) <= 256 * 1024 + 64 * 1024, "\(read.sizes) \(String(describing: read.use))")
read = reads(reply(read: 90_000, at: later()) + attachments(kilobytes: 3 * 1024))
let fileSize = (try? FileManager.default.attributesOfItem(atPath: pane.transcript("context").path)[.size] as? Int) ?? -1
expect("a reply 3 MB back is found in the fourth step, having read the whole file once and no more", read.use?.tokens == 90_006 && read.sizes.count == 4 && read.sizes.reduce(0, +) == fileSize && fileSize < 4 * mebibyte, "\(read.sizes) \(String(describing: read.use))")
read = reads(reply(read: 90_000, at: later()))
expect("a reply in the tail reads the tail alone", read.use?.tokens == 90_006 && read.sizes.count == 1)
read = reads(reply(read: 150_000, at: later()) + boundary + attachments(kilobytes: 3 * 1024) + summary)
expect("a line cut by a step's edge is read whole: the compaction 3 MB back is found", read.use?.compactedAt == 150_000 && read.use?.tokens == nil, "\(read.sizes) \(String(describing: read.use))")

// A read that begins right at a line, or on the newline that ends the one before it, keeps that line: the reply there is the newest, and an older one is not the count.
/// A user entry of exactly `bytes` bytes with its newline, which says nothing of context.
func filler(bytes: Int) -> String {
    let frame = #"{"type":"user","x":""}"# + "\n"
    return #"{"type":"user","x":""# + String(repeating: "c", count: max(0, bytes - frame.utf8.count)) + #""}"# + "\n"
}
let newest = reply(read: 90_000, at: later())
for (name, window) in [("the tail", 64 * 1024), ("the first step", 256 * 1024), ("the second step", mebibyte), ("the third step", 4 * mebibyte)] {
    for (edge, extra) in [("on the newline before it", 1), ("at its first byte", 0), ("one byte into the line before it", 2)] {
        // The file's last `window` bytes begin `extra` bytes before the newest reply's line: with 1, on the newline that ends the line before it.
        let text = reply(read: 10_000, at: later()) + filler(bytes: 10_000) + newest + filler(bytes: window - newest.utf8.count - extra)
        let found = reads(text)
        expect("a read of \(name) that begins \(edge) of the newest reply finds it, not the one before", found.use?.tokens == 90_006, "\(String(describing: found.use?.tokens)) \(found.sizes)")
    }
}

// What is shown.
expect("a 5.x model shows its tokens, not a share of 1M", ContextUse(model: "claude-opus-5-5", tokens: 312_000).text == "Opus 5.5 · 312k" && ContextUse(model: "claude-opus-5-5", tokens: 312_000).fraction == nil)
expect("and never warms", !ContextUse(model: "claude-opus-5-5", tokens: 990_000).isNearFull && !ContextUse(model: "claude-sonnet-5-5[1m]", tokens: 990_000).isNearFull)
expect("an id with a date and a suffix is the same model", ContextUse(model: "claude-sonnet-5-5-20261101[1m]", tokens: 500_000).text == "Sonnet 5.5 · 500k")
expect("Haiku 4.5 is 200k and a share of it", ContextUse(model: "claude-haiku-4-5-20251001", tokens: 100_000).text == "Haiku 4.5 · 50%")
expect("an id that only starts like a known one is not one", ContextWindow.limit(model: "claude-opus-6-0", tokens: 10) == nil)
expect("a 200k model warms at 80%", ContextUse(model: "claude-opus-4-5", tokens: 160_000).isNearFull && !ContextUse(model: "claude-opus-4-5", tokens: 159_999).isNearFull)
expect("a [1m] 4.5 is not a share of 200k", ContextWindow.limit(model: "claude-opus-4-5[1m]", tokens: 10) == nil)
expect("Bedrock and Vertex ids are the model", ContextUse(model: "us.anthropic.claude-haiku-4-5-20251001-v1:0", tokens: 100_000).text == "Haiku 4.5 · 50%"
       && ContextUse(model: "anthropic.claude-sonnet-5-5-v1:0", tokens: 400_000).text == "Sonnet 5.5 · 400k"
       && ContextUse(model: "claude-haiku-4-5@20251001", tokens: 100_000).text == "Haiku 4.5 · 50%")
expect("the tooltip says where it last compacted", ContextUse(model: opus, tokens: 60_000, compactedAt: 380_000).detail == "60k tokens in context, last compacted at 380k")
expect("model names", ["claude-opus-4-5-20251101", "claude-3-5-sonnet-20241022", "claude-sonnet-5-5", "claude-fable-5-2", "claude-opus-4-5[1m]", ""].map(ContextWindow.name(of:))
       == ["Opus 4.5", "Sonnet 3.5", "Sonnet 5.5", "Fable 5.2", "Opus 4.5", ""])
expect("token text", [850, 1_000, 186_400, 999_600, 1_250_000].map(ContextWindow.tokenText) == ["850", "1k", "186k", "1.0M", "1.2M"])
write(reply(read: 60_000, at: later()), one, at: later())
found = pane.look()
expect("a look finds the context use with the names", found.context?.tokens == 60_006 && found.titles != nil)
expect("and not again unchanged", pane.look().context == nil)

// MARK: The title of a conversation that was left

func titled(_ name: String) -> String { #"{"type":"ai-title","aiTitle":"\#(name)","sessionId":"s"}"# + "\n" }
let old = pane.transcript("old")
let padding = (0..<40).map { assistant("line \($0)", at: start) }.joined()
write(titled("First") + padding + titled("Second") + padding, old, at: later())
let longest = (titled("Second") + padding).split(separator: "\n").map { $0.utf8.count + 1 }.max()!
let size = (try FileManager.default.attributesOfItem(atPath: old.path)[.size] as! NSNumber).intValue
expect("the last title is the one, however the pieces cut the lines", (longest...size + 1).allSatisfy { TranscriptReader.title(path: old.path, piece: $0) == "Second" },
       "\((longest...size + 1).first { TranscriptReader.title(path: old.path, piece: $0) != "Second" } ?? 0)")
write(titled("Far") + padding + assistant(String(repeating: "x", count: 5000), at: start) + padding, old, at: later())
expect("a title further back than many pieces and a line longer than one is found", TranscriptReader.title(path: old.path, piece: 512) == "Far")
write(padding + titled("Unfinished").dropLast(), old, at: later())
expect("a last line with no newline is read", TranscriptReader.title(path: old.path, piece: 512) == "Unfinished")
write(titled("Kept") + #"{"type":"ai-title","aiTit"#, old, at: later())
expect("a line being written is passed over", TranscriptReader.title(path: old.path) == "Kept")
write(padding, old, at: later())
expect("a transcript with no title has none", TranscriptReader.title(path: old.path, piece: 512) == nil)
write("", old, at: later())
expect("an empty transcript has none", TranscriptReader.title(path: old.path) == nil)
remove(old)
expect("nor has one that isn't there", TranscriptReader.title(path: old.path) == nil)

if failures > 0 { exit(1) }
print("check-panes: \(cases) cases passed")
