import Foundation
import VarnickPeer

// `make check-transcripts`: Listening's transcripts between paired Macs (`TranscriptDays`, `TranscriptFolders`, `TranscriptNote`, the `transcripts` request;
// option 01 of `transcripts-stay-on-one-mac`) over a scratch folder, with no Varnick, no peer and no network. What the answering Mac sends, how the asking Mac
// applies it, and how the folders are named. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-transcripts: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("transcripts-check-\(getpid())", isDirectory: true)
try? FileManager.default.removeItem(at: scratch)
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: scratch) }

func folder(_ name: String) -> URL {
    let url = scratch.appendingPathComponent(name, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func put(_ text: String, _ name: String, in folder: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
}

func read(_ name: String, in folder: URL) -> String? {
    (try? Data(contentsOf: folder.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) }
}

func exists(_ name: String, in folder: URL) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }

func mode(_ url: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }

func days(_ answer: TranscriptDays.Answer) -> [PeerTranscriptDay] {
    if case .days(let found, _) = answer { return found }
    return []
}

func more(_ answer: TranscriptDays.Answer) -> Bool {
    if case .days(_, let more) = answer { return more }
    return false
}

func failed(_ answer: TranscriptDays.Answer) -> Bool {
    if case .failure = answer { return true }
    return false
}

// MARK: Which names are days

expect("a day is yyyy-MM-dd", TranscriptDays.isDay("2026-12-01"))
expect("a name with a suffix is no day", !TranscriptDays.isDay("2026-12-01.md") && !TranscriptDays.isDay("2026-12-01 ") && !TranscriptDays.isDay("2026-12-011"))
expect("a path is no day", !TranscriptDays.isDay("../../2026-12") && !TranscriptDays.isDay("2026/12/01x") && !TranscriptDays.isDay(""))
expect("letters and the wrong dashes are no day", !TranscriptDays.isDay("2026-1a-01") && !TranscriptDays.isDay("2026_12_01"))

// MARK: The answering Mac

let none = scratch.appendingPathComponent("never-listened", isDirectory: true)
expect("a Mac that never listened has no days", TranscriptDays.answer(folder: none, held: [:]) == .days([], more: false))

put("not a folder", "afile", in: scratch)
expect("a transcripts folder that is a file is a failure, never an empty list", failed(TranscriptDays.answer(folder: scratch.appendingPathComponent("afile"), held: [:])))

let locked = folder("locked")
put("x\n", "2026-12-01.md", in: locked)
chmod(locked.path, 0o000)
expect("a folder that exists and can't be listed is a failure, never an empty list", failed(TranscriptDays.answer(folder: locked, held: [:])) || geteuid() == 0)
chmod(locked.path, 0o700)

let source = folder("source")
let one = "09:00:01 [mic] hello\n09:00:05 [system] hi there\n09:00:09 [mic] how are you\n"
let two = "10:00:00 [mic] second day\n"
put(one, "2026-12-01.md", in: source)
put(two, "2026-11-30.md", in: source)
put("scratch", "notes.md", in: source)
put("scratch", "2026-12-01.md.bak", in: source)
put("scratch", "2026-12-01.txt", in: source)
put("scratch", "20261201.md", in: source)
put("a third Mac's day\n", "2026-12-02.md", in: folder("source/Office Mac"))
put("a link's target\n", "target.txt", in: scratch)
try? FileManager.default.createSymbolicLink(at: source.appendingPathComponent("2026-12-05.md"), withDestinationURL: scratch.appendingPathComponent("target.txt"))
try? FileManager.default.createDirectory(at: source.appendingPathComponent("2026-12-06.md"), withIntermediateDirectories: true)

let all = days(TranscriptDays.answer(folder: source, held: [:]))
expect("only date-named files at the top of the folder are listed, newest first", all.map(\.day) == ["2026-12-01", "2026-11-30"], "\(all.map(\.day))")
expect("a subfolder, a link, a folder named like a day and other files never travel", !all.contains { $0.day == "2026-12-02" || $0.day == "2026-12-05" || $0.day == "2026-12-06" })
expect("a day lists its size in bytes", all.first?.size == Int64(one.utf8.count) && all.last?.size == Int64(two.utf8.count))
expect("a day not held goes whole, from 0", all.first?.from == 0 && all.first?.text == one && all.last?.from == 0 && all.last?.text == two)

let held = days(TranscriptDays.answer(folder: source, held: ["2026-12-01": Int64(one.utf8.count), "2026-11-30": 0]))
expect("a day held in full is listed with no text", held.first?.text == nil && held.first?.from == nil && held.first?.size == Int64(one.utf8.count))
expect("a day with nothing held is sent while another is held", held.last?.text == two)

let firstLine = "09:00:01 [mic] hello\n"
let rest = days(TranscriptDays.answer(folder: source, held: ["2026-12-01": Int64(firstLine.utf8.count)])).first
expect("a day held in part sends the lines after the held bytes", rest?.from == Int64(firstLine.utf8.count) && rest?.text == String(one.dropFirst(firstLine.count)))

let middle = days(TranscriptDays.answer(folder: source, held: ["2026-12-01": 5])).first
expect("a held offset in the middle of a line sends nothing, since the copy was edited", middle?.text == nil && middle?.size == Int64(one.utf8.count))

let shorter = days(TranscriptDays.answer(folder: source, held: ["2026-12-01": 10_000])).first
expect("a day shorter than what is held goes whole, from 0", shorter?.from == 0 && shorter?.text == one)

let beyond = days(TranscriptDays.answer(folder: source, held: ["2026-12-01": -5])).first
expect("a negative held count is read as 0", beyond?.from == 0 && beyond?.text == one)

// A call going on: the file ends in the middle of a line.
let live = folder("live")
put("09:00:01 [mic] one\n09:00:02 [mic] tw", "2026-12-01.md", in: live)
let partial = days(TranscriptDays.answer(folder: live, held: [:])).first
expect("a line still being written is left for the next minute", partial?.text == "09:00:01 [mic] one\n", "\(String(describing: partial))")
expect("the size still counts the whole file", partial?.size == Int64("09:00:01 [mic] one\n09:00:02 [mic] tw".utf8.count))
let noBreak = folder("no-break")
put("09:00:01 [mic] no newline yet", "2026-12-01.md", in: noBreak)
let waiting = TranscriptDays.answer(folder: noBreak, held: [:])
expect("a file with no whole line sends no text and isn't cut", days(waiting).first?.text == nil && !more(waiting))
let empty = folder("empty-day")
put("", "2026-12-01.md", in: empty)
expect("an empty day is listed, with no text", days(TranscriptDays.answer(folder: empty, held: [:])) == [PeerTranscriptDay(day: "2026-12-01", size: 0)])

// A day cut to nothing on the source empties its copy.
let cutDown = folder("cut-down")
put("", "2026-12-01.md", in: cutDown)
let emptied = days(TranscriptDays.answer(folder: cutDown, held: ["2026-12-01": 19])).first
expect("a source cut to 0 bytes is sent as empty text from 0", emptied?.from == 0 && emptied?.text == "" && emptied?.size == 0)
let hold = folder("hold")
put("09:00:01 [mic] old\n", "2026-12-01.md", in: hold)
expect("and it empties the copy", TranscriptFolders.apply(days(TranscriptDays.answer(folder: cutDown, held: ["2026-12-01": 19])), to: hold, peer: "aaaaaaaa-0000-4000-8000-000000000002") == nil
       && read("2026-12-01.md", in: hold) == "")
let fresh = folder("fresh")
expect("an empty day with no copy creates nothing", TranscriptFolders.apply(days(TranscriptDays.answer(folder: cutDown, held: [:])), to: fresh, peer: "aaaaaaaa-0000-4000-8000-000000000002") == nil
       && !exists("2026-12-01.md", in: fresh))

// The budget: newest day first, the rest waits.
let big = folder("big")
let newest = (0..<10).map { "12:00:0\($0) [mic] newest line \($0)\n" }.joined()
let older = (0..<10).map { "11:00:0\($0) [mic] older line \($0)\n" }.joined()
put(newest, "2026-12-03.md", in: big)
put(older, "2026-12-02.md", in: big)
let budgeted = TranscriptDays.answer(folder: big, held: [:], budget: newest.utf8.count)
expect("the budget is spent on the newest day first", days(budgeted).first?.text == newest && days(budgeted).last?.text == nil && more(budgeted))
expect("every day is listed even when its text waits", days(budgeted).map(\.day) == ["2026-12-03", "2026-12-02"] && days(budgeted).last?.size == Int64(older.utf8.count))
let within = TranscriptDays.answer(folder: big, held: [:], budget: 10_000)
expect("a budget that holds everything says no more", days(within).allSatisfy { $0.text != nil } && !more(within))
let cut = TranscriptDays.answer(folder: big, held: [:], budget: 100)
let cutText = days(cut).first?.text ?? ""
expect("a day longer than the budget is cut at a line break", cutText.hasSuffix("\n") && newest.hasPrefix(cutText) && cutText.utf8.count <= 100 && !cutText.isEmpty && more(cut))

// UTF-8: a cut never lands inside a character.
let accents = folder("accents")
let accented = (0..<30).map { "09:00:\(String(format: "%02d", $0)) [mic] caf\u{e9} na\u{ef}ve \u{1F600} \($0)\n" }.joined()
put(accented, "2026-12-01.md", in: accents)
var allCuts = true
for budget in stride(from: 1, to: accented.utf8.count + 20, by: 7) {
    let answer = TranscriptDays.answer(folder: accents, held: [:], budget: budget)
    let text = days(answer).first?.text ?? ""
    if !(text.isEmpty || (accented.hasPrefix(text) && text.hasSuffix("\n"))) { allCuts = false }
}
expect("every cut of a multi-byte transcript is whole lines of valid text", allCuts)

// MARK: Applying a reply

let copies = scratch.appendingPathComponent("copies", isDirectory: true)
let studio = copies.appendingPathComponent("Office Mac", isDirectory: true)
let peerID = "aaaaaaaa-0000-4000-8000-000000000001"
expect("a first reply makes the folder and the copies", TranscriptFolders.apply(all, to: studio, peer: peerID) == nil
       && read("2026-12-01.md", in: studio) == one && read("2026-11-30.md", in: studio) == two)
expect("the folder names the peer by its id file", read(TranscriptFolders.idFile, in: studio) == peerID)
expect("the copies are owner-only", mode(studio) == 0o700 && mode(studio.appendingPathComponent("2026-12-01.md")) == 0o600, "\(String(describing: mode(studio))) \(String(describing: mode(studio.appendingPathComponent("2026-12-01.md"))))")
expect("what the Mac holds is the size of each copy", TranscriptFolders.held(in: studio) == ["2026-12-01": Int64(one.utf8.count), "2026-11-30": Int64(two.utf8.count)])

// The source grows; the copy takes only the new lines.
let grown = one + "09:00:15 [system] and then some\n"
put(grown, "2026-12-01.md", in: source)
let growth = days(TranscriptDays.answer(folder: source, held: TranscriptFolders.held(in: studio)))
expect("only the new lines are sent", growth.first?.text == "09:00:15 [system] and then some\n" && growth.last?.text == nil)
expect("they are appended", TranscriptFolders.apply(growth, to: studio, peer: peerID) == nil && read("2026-12-01.md", in: studio) == grown)
expect("the same reply again changes nothing", TranscriptFolders.apply(growth, to: studio, peer: peerID) == nil && read("2026-12-01.md", in: studio) == grown)

// A day that was cut or replaced on the source.
put("09:00:01 [mic] hello\n", "2026-12-01.md", in: source)
let shortened = days(TranscriptDays.answer(folder: source, held: TranscriptFolders.held(in: studio)))
expect("a source shorter than the copy is sent whole", shortened.first?.from == 0 && shortened.first?.text == "09:00:01 [mic] hello\n")
expect("and replaces the copy whole", TranscriptFolders.apply(shortened, to: studio, peer: peerID) == nil && read("2026-12-01.md", in: studio) == "09:00:01 [mic] hello\n"
       && mode(studio.appendingPathComponent("2026-12-01.md")) == 0o600)

// Replies that don't fit what is held change nothing.
let before = read("2026-12-01.md", in: studio)
expect("text from an offset the copy isn't at changes nothing", TranscriptFolders.apply([PeerTranscriptDay(day: "2026-12-01", size: 99, from: 3, text: "x\n")], to: studio, peer: peerID) == nil
       && read("2026-12-01.md", in: studio) == before)
expect("text from 0 for a copy no longer than the day changes nothing", TranscriptFolders.apply([PeerTranscriptDay(day: "2026-12-01", size: 99, from: 0, text: "x\n")], to: studio, peer: peerID) == nil
       && read("2026-12-01.md", in: studio) == before)

// Names that aren't days never reach the disk, and what isn't a day file is never deleted.
put("mine\n", "notes.md", in: studio)
let hostile = [PeerTranscriptDay(day: "2026-12-01", size: 21), PeerTranscriptDay(day: "../escape", size: 1, from: 0, text: "x\n"),
               PeerTranscriptDay(day: "notes", size: 1, from: 0, text: "x\n"), PeerTranscriptDay(day: "2026-12-09/../x", size: 1, from: 0, text: "x\n")]
expect("a reply naming something that isn't a day writes nothing", TranscriptFolders.apply(hostile, to: studio, peer: peerID) == nil && !exists("escape", in: copies)
       && !exists("escape.md", in: copies) && !exists("notes", in: studio) && !exists("x", in: studio))
expect("a day the Mac no longer lists is deleted from the copies, and nothing else is", !exists("2026-11-30.md", in: studio) && exists("2026-12-01.md", in: studio)
       && exists("notes.md", in: studio) && exists(TranscriptFolders.idFile, in: studio))

// The Mac that never listened, or deleted every day: an empty list empties the copies.
expect("an empty list deletes every copy", TranscriptFolders.apply([], to: studio, peer: peerID) == nil && !exists("2026-12-01.md", in: studio) && exists("notes.md", in: studio))

// Converging: a small budget, a minute at a time, ends with the source byte for byte.
let long = folder("long")
let longText = (0..<400).map { String(format: "%02d:%02d:%02d", $0 / 3600, $0 / 60 % 60, $0 % 60) + " [system] line \($0) caf\u{e9}\n" }.joined()
put(longText, "2026-12-04.md", in: long)
put(older, "2026-12-03.md", in: long)
let mirror = copies.appendingPathComponent("Mirror", isDirectory: true)
var minutes = 0
var finished = false
while minutes < 60, !finished {
    let answer = TranscriptDays.answer(folder: long, held: TranscriptFolders.held(in: mirror), budget: 1_500)
    if TranscriptFolders.apply(days(answer), to: mirror, peer: peerID) != nil { break }
    finished = !more(answer)
    minutes += 1
}
expect("a catch-up of several replies ends with the source byte for byte", finished && read("2026-12-04.md", in: mirror) == longText && read("2026-12-03.md", in: mirror) == older, "after \(minutes) replies")
expect("and it took more than one reply", minutes > 1)

// MARK: Folder names

expect("a name is used as it is", TranscriptFolders.clean("Office Mac") == "Office Mac")
expect("a slash and a colon are replaced", TranscriptFolders.clean("James's Mac: office/desk") == "James's Mac- office-desk")
expect("leading dots are dropped, so a folder is never hidden or a path up", TranscriptFolders.clean("..hidden") == "hidden" && TranscriptFolders.clean("..") == "Mac" && TranscriptFolders.clean(".") == "Mac")
expect("a name of dots and spaces is a Mac, never this folder or its parent",
       [". .", ". ..", " . . ", ".. ..", "..."].allSatisfy { TranscriptFolders.clean($0) == "Mac" }, "\([". .", ". ..", " . . "].map(TranscriptFolders.clean))")
expect("a name is trimmed, and control characters are dropped", TranscriptFolders.clean("  Studio\n\t ") == "Studio" && TranscriptFolders.clean("a\u{0}b") == "ab")
expect("an empty name is a Mac", TranscriptFolders.clean("") == "Mac" && TranscriptFolders.clean("   ") == "Mac")

let twoStudios = TranscriptFolders.assign(peers: [(id: "a", name: "Studio"), (id: "b", name: "studio"), (id: "c", name: "Studio")], existing: [:], taken: [])
expect("a second Mac with the same name gets 2, a third 3, whatever the case", twoStudios == ["a": "Studio", "b": "studio 2", "c": "Studio 3"], "\(twoStudios)")
let keeps = TranscriptFolders.assign(peers: [(id: "b", name: "Studio"), (id: "a", name: "Studio")], existing: ["a": "Studio", "b": "Studio 2"], taken: [])
expect("an order that changes moves no folder", keeps == ["a": "Studio", "b": "Studio 2"], "\(keeps)")
let renamed = TranscriptFolders.assign(peers: [(id: "a", name: "Studio Pro")], existing: ["a": "Studio"], taken: [])
expect("a Mac that was renamed takes its new name", renamed == ["a": "Studio Pro"])
let beside = TranscriptFolders.assign(peers: [(id: "a", name: "2026-12-01.md"), (id: "b", name: "Notes")], existing: [:], taken: ["2026-12-01.md", "notes"])
expect("a name never takes one the transcripts folder already holds", beside == ["a": "2026-12-01.md 2", "b": "Notes 2"], "\(beside)")

let tree = folder("tree")
put("a day\n", "2026-12-01.md", in: tree)
put("mine\n", "notes.md", in: folder("tree/Mine"))
for (name, id) in [("Studio", "11111111-0000-4000-8000-000000000001"), ("Gone", "11111111-0000-4000-8000-000000000002"), ("Old Name", "11111111-0000-4000-8000-000000000003")] {
    put(id, TranscriptFolders.idFile, in: folder("tree/\(name)"))
    put("a copy\n", "2026-12-01.md", in: folder("tree/\(name)"))
}
let now = TranscriptFolders.reconcile(tree, peers: [(id: "11111111-0000-4000-8000-000000000001", name: "Studio"), (id: "11111111-0000-4000-8000-000000000003", name: "Laptop"),
                                                    (id: "11111111-0000-4000-8000-000000000004", name: "Mine")])
expect("the folder of a Mac no longer paired is deleted", !exists("Gone", in: tree))
expect("a folder whose Mac was renamed is renamed, with its copies", !exists("Old Name", in: tree) && read("2026-12-01.md", in: tree.appendingPathComponent("Laptop")) == "a copy\n"
       && now["11111111-0000-4000-8000-000000000003"]?.lastPathComponent == "Laptop")
expect("a folder that has an id file and a paired Mac keeps its copies", read("2026-12-01.md", in: tree.appendingPathComponent("Studio")) == "a copy\n")
expect("a folder without an id file is the user's own: kept, and its name never taken", read("notes.md", in: tree.appendingPathComponent("Mine")) == "mine\n"
       && now["11111111-0000-4000-8000-000000000004"]?.lastPathComponent == "Mine 2" && !exists("Mine 2", in: tree))
expect("this Mac's own day files stay where they are", read("2026-12-01.md", in: tree) == "a day\n")

// A Mac named with dots never reaches this Mac's own files, whatever its reply says.
put("own day\n", "2026-11-30.md", in: tree)
let dottedID = "11111111-0000-4000-8000-000000000009"
let dotted = TranscriptFolders.reconcile(tree, peers: [(id: dottedID, name: ". .")])
expect("a Mac named with dots gets a folder directly inside the transcripts folder", dotted[dottedID]?.deletingLastPathComponent().standardizedFileURL.path == tree.standardizedFileURL.path
       && dotted[dottedID]?.lastPathComponent == "Mac", "\(String(describing: dotted))")
if let target = dotted[dottedID] { _ = TranscriptFolders.apply([], to: target, peer: dottedID) }
expect("an empty reply for it deletes none of this Mac's own days", read("2026-11-30.md", in: tree) == "own day\n" && read("2026-12-01.md", in: tree) == "a day\n")

// Two Macs that swap names swap their folders, with their copies.
let swap = folder("swap")
let swapA = "22222222-0000-4000-8000-00000000000a", swapB = "22222222-0000-4000-8000-00000000000b"
put(swapA, TranscriptFolders.idFile, in: folder("swap/Alpha"))
put("alpha copy\n", "2026-12-01.md", in: folder("swap/Alpha"))
put(swapB, TranscriptFolders.idFile, in: folder("swap/Beta"))
put("beta copy\n", "2026-12-01.md", in: folder("swap/Beta"))
let swapped = TranscriptFolders.reconcile(swap, peers: [(id: swapA, name: "Beta"), (id: swapB, name: "Alpha")])
expect("two Macs that swapped names each take the other's name, keeping their own copies",
       read("2026-12-01.md", in: swap.appendingPathComponent("Beta")) == "alpha copy\n" && read("2026-12-01.md", in: swap.appendingPathComponent("Alpha")) == "beta copy\n"
       && swapped[swapA]?.lastPathComponent == "Beta" && swapped[swapB]?.lastPathComponent == "Alpha", "\(swapped)")
expect("and no folder is left aside", (try? FileManager.default.contentsOfDirectory(atPath: swap.path).sorted()) == ["Alpha", "Beta"])
expect("a copy is never passed on: a Mac's folder inside the answering folder is not read", !days(TranscriptDays.answer(folder: tree, held: [:])).contains { $0.size == 7 })

// MARK: The request and the sessions' note

expect("transcripts is a Mac's request: a device is refused, and it needs this build's protocol like the rest",
       PeerProtocol.isMacsOnly(.transcripts) && !PeerProtocol.isDeviceOnly(.transcripts) && !PeerProtocol.answersAnyVersion(.transcripts))
expect("a build that has no such request reads its name as unknown", PeerOp(rawValue: "transcripts") == .transcripts && PeerOp(rawValue: "transcript") == nil)
var request = PeerRequest(.transcripts)
request.by = peerID
request.held = ["2026-12-01": 120, "2026-11-30": 0]
let decodedRequest = PeerJSON.decode(PeerRequest.self, from: PeerJSON.line(request))
expect("the request carries the bytes held of each day", decodedRequest?.op == .transcripts && decodedRequest?.held == request.held && decodedRequest?.by == peerID)
expect("an older line with no held bytes decodes with none", PeerJSON.decode(PeerRequest.self, from: #"{"v":35,"op":"transcripts","by":"\#(peerID)"}"#)?.held == nil)
var reply = PeerReply.success()
reply.days = all
reply.more = true
let decodedReply = PeerJSON.decode(PeerReply.self, from: PeerJSON.line(reply))
expect("the reply carries each day's size, offset and text", decodedReply?.days == all && decodedReply?.more == true)
expect("a reply of an older build has no days", PeerJSON.decode(PeerReply.self, from: PeerJSON.line(PeerReply.success()))?.days == nil)
expect("the protocol is unchanged by a new request", PeerProtocol.version == 35)

let note = TranscriptNote.instructions(folder: "/Users/someone/Library/Application Support/Varnick/transcripts")
expect("the note names the folder", note.contains("/Users/someone/Library/Application Support/Varnick/transcripts."))
expect("the note says where each Mac's days are and how late", note.contains("folder named for that Mac") && note.contains("about a minute behind") && note.contains("same file names"))
expect("the note says what each source means and whose clock", note.contains("`mic`") && note.contains("`system`") && note.contains("`varnick`") && note.contains("time zone of the Mac that heard"))
expect("the note is one paragraph with no em dash", !note.contains("\n") && !note.contains("\u{2014}"))

print("check-transcripts: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
