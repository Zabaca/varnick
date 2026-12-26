import Foundation
import VarnickPeer
#if canImport(SQLite3)
import SQLite3
#endif

// `make check-saved`: that no work is lost: saved tabs, sessions, automations and the search database read back after damage, a file of a newer build or of Claude
// Code's left as it was, panes and tabs kept when they move between tabs, windows and Macs, and transcripts copied between Macs whole. Made-up data in a scratch
// folder, no Varnick. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-saved: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("saved-check-\(getpid())", isDirectory: true)
try? FileManager.default.removeItem(at: scratch)
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: scratch) }

func put(_ text: String, _ path: String) {
    let url = scratch.appendingPathComponent(path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? Data(text.utf8).write(to: url)
}
func read(_ path: String) -> String? { (try? Data(contentsOf: scratch.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) } }
func url(_ path: String) -> URL { scratch.appendingPathComponent(path) }

// MARK: Saved tabs, entry by entry

struct Entry: Codable, Equatable { var id: Int }
struct Saved: Decodable {
    enum CodingKeys: String, CodingKey { case entries, notList }
    var entries: [Entry]?, notList: [Entry]?, skipped: [SkippedEntry] = []
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = container.decodeEach(Entry.self, forKey: .entries, skipped: &skipped)
        notList = container.decodeEach(Entry.self, forKey: .notList, skipped: &skipped)
    }
}
let saved = try? JSONDecoder().decode(Saved.self, from: Data(#"{"entries": [{"id": 1}, {"id": "two"}, null, {"id": 4}], "notList": 7}"#.utf8))
expect("a bad entry is left out and named, and every other one loads", saved?.entries?.map(\.id) == [1, 4] && saved?.skipped.filter { $0.key == "entries" }.map(\.index) == [1, 2])
expect("a list that is no list costs nothing else", saved != nil && saved?.notList == nil)

// MARK: Which sessions a launch may end

let ids = (1...5).map { UUID(uuidString: "00000000-0000-4000-8000-00000000000\($0)")! }
func session(_ n: Int, _ created: TimeInterval?, labels: String = "varnick=1") -> (name: String, labels: String, created: Date?) {
    (Zmx.sessionName(ids[n - 1]), labels, created.map(Date.init(timeIntervalSince1970:)))
}
let listed = [session(1, 1000), session(2, 3000), session(3, nil), session(4, 1000, labels: ""), session(5, 1000)]
func ends(savedAt: TimeInterval?) -> [String] { Zmx.sessionsToKill(among: listed, keeping: [ids[4]], sparing: [], savedAt: savedAt.map(Date.init(timeIntervalSince1970:))) }
expect("a launch ends only a session older than the saved tabs that no tab has", ends(savedAt: 2000) == [listed[0].name], "\(ends(savedAt: 2000))")
expect("with no saved tabs it ends none", ends(savedAt: nil).isEmpty)
func lost(_ status: Int32? = nil, endedByUser: Bool = false, hasTranscript: Bool = false, turn: Turn? = .working) -> Bool {
    ClaudeCommand.lostPrompt(status: status, endedByUser: endedByUser, quitByHand: false, turnDone: false, hasTranscript: hasTranscript, turn: turn)
}
expect("a session that died before it kept its first message has that message sent again", lost() && lost(1))
expect("one that ended well, was closed, or kept or answered it does not", !lost(0) && !lost(endedByUser: true) && !lost(hasTranscript: true) && !lost(turn: .waiting))

// MARK: The search database

func touch(_ path: String, _ text: String) { FileManager.default.createFile(atPath: path, contents: Data(text.utf8)) }
let database = url("varnick.sqlite").path
touch(database, "main"); touch(database + "-wal", "wal")
let kept = try? DamagedDatabase.moveAside(database, now: Date(timeIntervalSince1970: 0))
expect("a damaged database is kept aside with its last writes", kept.map { FileManager.default.contents(atPath: $0) == Data("main".utf8) && FileManager.default.contents(atPath: $0 + "-wal") == Data("wal".utf8) } == true
       && !FileManager.default.fileExists(atPath: database))
touch(database, "second")
let second = try? DamagedDatabase.moveAside(database, now: Date(timeIntervalSince1970: 0))
expect("a second one in the same second does not replace the first", second != nil && second != kept && kept.map { FileManager.default.contents(atPath: $0) == Data("main".utf8) } == true)
#if canImport(SQLite3)
func makeDatabase(_ name: String) -> String {
    let path = url(name).path
    var db: OpaquePointer?
    sqlite3_open(path, &db)
    sqlite3_exec(db, "CREATE TABLE pages (title TEXT); BEGIN", nil, nil, nil)
    for _ in 0 ..< 200 { sqlite3_exec(db, "INSERT INTO pages VALUES ('\(String(repeating: "x", count: 200))')", nil, nil, nil) }
    sqlite3_exec(db, "COMMIT", nil, nil, nil)
    sqlite3_close(db)
    return path
}
let healthy = makeDatabase("healthy.sqlite"), corrupt = makeDatabase("corrupt.sqlite")
if let handle = FileHandle(forWritingAtPath: corrupt) {
    handle.seek(toFileOffset: 4096 * 2 + 16)
    handle.write(Data(repeating: 0xA5, count: 4096 * 3))
    handle.closeFile()
}
expect("a database with overwritten pages is damaged, a sound one is not", DamagedDatabase.isDamaged(at: corrupt) && !DamagedDatabase.isDamaged(at: healthy))
var holder: OpaquePointer?
sqlite3_open(healthy, &holder)
sqlite3_exec(holder, "BEGIN EXCLUSIVE", nil, nil, nil)
expect("one another program is using is not taken for damaged", !DamagedDatabase.isDamaged(at: healthy, waiting: 0.1))
sqlite3_close(holder)
#endif

// MARK: Automations and their runs

let sample = Automation(name: "Morning", prompt: "Say hello", folder: "/work/x", cadence: .daily(hour: 9, minute: 0), timeZone: "UTC", lastSlot: Date(timeIntervalSince1970: 1000), createdAt: Date(timeIntervalSince1970: 1000))
try AutomationFile.write([sample], to: url("automations.json"))
expect("an automation reads back", AutomationFile.read(at: url("automations.json")) == .loaded([sample]))
for (what, text) in [("a newer build's", #"{"version": 3, "automations": [], "runs": [], "next": 1, "watches": []}"#), ("a damaged", "not json")] {
    put(text, "automations.json")
    put(text, "runs.json")
    // A `problem` is what keeps Varnick from writing over the file.
    expect("\(what) automations, runs and watches files are not written over", AutomationFile.read(at: url("automations.json")).problem != nil && TaskRunFile.read(at: url("runs.json")).problem != nil
           && WatchFile.read(at: url("runs.json")).problem != nil)
    let moved = AutomationFile.giveFolder("/old", toThoseWithout: url("automations.json"))
    expect("nor by the old Default folder's move", { if case .kept = moved { read("automations.json") == text } else { false } }(), "\(moved)")
}
let versionOne = #"{"version": 1, "automations": [{"id": "5E1A6C0E-4A0B-4F43-9A0B-6B8A0C2D9E01", "name": "Old", "prompt": "Say hello", "folder": "/work/x", "cadence": {"kind": "daily", "hour": 9, "minute": 0}, "timeZone": "UTC", "allowedTools": [], "workingLimitMinutes": 30, "enabled": true, "createdAt": "2026-10-01T09:00:00Z", "lastSlot": "2026-10-14T09:00:00Z", "runs": []}]}"#
put(versionOne, "automations.json")
expect("an older build's automations still load", AutomationFile.read(at: url("automations.json")).automations.map(\.prompt) == ["Say hello"], "\(AutomationFile.read(at: url("automations.json")))")

// MARK: Claude Code's own config, where Varnick marks Home trusted

let home = "/Users/x/Home", config = "{\n  \"count\": 1.50e2,\n  \"projects\": {\n    \"/a\": {\"allowedTools\": []}\n  },\n  \"after\": [1]\n}\n"
put(config, "claude.json")
expect("the mark is added", ClaudeTrust.writeTrust(for: home, file: url("claude.json")) == .trusted && ClaudeTrust.isTrusted(home, in: (try? Data(contentsOf: url("claude.json"))) ?? Data()) == true)
expect("and every other byte is as it was", read("claude.json")?.replacingOccurrences(of: "\"\(home)\":{\"hasTrustDialogAccepted\":true},", with: "") == config, read("claude.json") ?? "none")
for text in ["oops", "", #"{"projects": {"/a": {"#, #"{"projects": []}"#, #"{"projects":{},"projects":{}}"#] {
    put(text, "odd.json")
    _ = ClaudeTrust.writeTrust(for: home, file: url("odd.json"))
    expect("a config that reads oddly is left alone: \(text)", read("odd.json") == text)
}
put(config, "claude.json")
try FileManager.default.createDirectory(at: url("claude.json.lock"), withIntermediateDirectories: false)
_ = ClaudeTrust.writeTrust(for: home, file: url("claude.json"))
expect("one Claude Code is writing is left alone", read("claude.json") == config)
put("{ nope", "settings.json")
_ = UserSettingsEdit.write(to: url("settings.json"), set: ["A": "0"], remove: [])
expect("nor is a settings file that isn't JSON written over", read("settings.json") == "{ nope")
put(#"{"model": "opus", "env": {"A": "1", "B": "2"}}"#, "settings.json")
_ = UserSettingsEdit.write(to: url("settings.json"), set: ["A": "0"], remove: [])
expect("a change to Claude Code's settings keeps every other one", read("settings.json") == #"{"model": "opus", "env": {"A": "0", "B": "2"}}"#, read("settings.json") ?? "none")

// MARK: Tabs in windows and Spaces

let w1 = UUID(), w2 = UUID(), goneWindow = UUID()
let tabs: [(id: Int, window: UUID?)] = [(1, nil), (2, w1), (3, w2), (4, goneWindow)]
let strips = [nil, w1, w2].flatMap { WindowTabs.listed(tabs, in: $0, windows: [w1, w2]) }
expect("every tab shows in exactly one place, one whose window is gone included", strips.sorted() == [1, 2, 3, 4], "\(strips)")
expect("tabs saved with no window, or one that is gone, are found again", Stage.strays(tabs: tabs, windows: [w1, w2]) == [1, 4])
expect("a tab aimed at a window that is gone still lands in one", Stage.landing(wanted: "gone", all: ["a"], key: "a", inSpace: ["a"]) == .window("a")
       && Stage.landing(wanted: nil, all: [String](), key: nil, inSpace: []) == .newWindow)
expect("a Space's last window can't be closed while it holds tabs", Stage.closeRefusal(order: [w1], closing: w1, holdsTabs: true) != nil && Stage.closeRefusal(order: [w1], closing: w1, holdsTabs: false) == nil)
let writing = Space(id: w1, name: "Writing"), ops = Space(id: w2, name: "Ops")
let spaceList = try? JSONDecoder().decode(SpaceList.self, from: Data(#"[{"id":"\#(w1)","name":"Writing"},{"id":"nope","name":"X"},{"id":"\#(w2)","name":"Ops"}]"#.utf8))
expect("a bad Space is left out and the rest load", spaceList?.spaces == [writing, ops])
let resolved = Spaces.resolve(spaces: [writing, ops], current: w2, windows: [(id: "a", space: w1), (id: "b", space: nil), (id: "c", space: goneWindow)])
expect("every window has a Space, one whose Space is gone included", resolved.windowSpace == ["a": w1, "b": w2, "c": w2], "\(resolved)")
expect("a Space with a window is never removed", Spaces.pruning([writing, ops], current: w2, occupied: [w1], considering: [w1]).removed.isEmpty)

// MARK: Panes that move between tabs

typealias Layout = PeerLayout
let row = Layout.sideBySide, col = Layout.stacked
let a = "aaaaaaaa-0000-0000-0000-000000000001", b = "bbbbbbbb-0000-0000-0000-000000000002", c = "cccccccc-0000-0000-0000-000000000003", d = "dddddddd-0000-0000-0000-000000000004"
func pair(_ first: String, _ second: String) -> Layout { .split(axis: row, fraction: 0.3, .leaf(first), .leaf(second)) }
for (what, place) in [("beside a pane", PaneMove.Place.beside(c, axis: col, first: false)), ("along a side", .band(axis: row, first: true)), ("swapped with a pane", .swap(with: c))] {
    let moved = PaneMove.arrange(a, from: pair(a, b), into: pair(c, d), at: place)
    expect("a pane put \(what): every pane is in one tab, once", moved?.target.panes.contains(a) == true
           && ((moved?.target.panes ?? []) + (moved?.source?.panes ?? [])).sorted() == [a, b, c, d], "\(String(describing: moved))")
}
expect("a tab closes only when its last pane leaves", PaneMove.arrange(a, from: .leaf(a), into: pair(c, d), at: .band(axis: row, first: true)).map { $0.source == nil } == true
       && PaneMove.arrange(a, from: .leaf(a), into: pair(c, d), at: .swap(with: c))?.source == .leaf(c))
expect("a move that names a pane that is not there is refused whole", PaneMove.arrange(a, from: pair(b, c), into: .leaf(d), at: .band(axis: row, first: true)) == nil
       && PaneMove.arrange(a, from: pair(a, b), into: .leaf(d), at: .swap(with: c)) == nil)

// What a Mac that shows a host's tabs makes of a pane moved there.
func moves(_ listed: [(tab: String, panes: [(id: String, running: Bool)])]) -> [PaneMove.HostMove] { PaneMove.hostMoves(open: [(tab: "T1", panes: [a, b]), (tab: "T2", panes: [c])], listed: listed) }
let went = moves([(tab: "T1", panes: [(a, true)]), (tab: "T2", panes: [(c, true), (b, true)])])
expect("a pane running in another tab there has moved", went == [PaneMove.HostMove(pane: b, from: "T1", to: "T2")], "\(went)")
expect("one listed nowhere, or not running there, has not", moves([(tab: "T1", panes: [(a, true)]), (tab: "T2", panes: [(c, true)])]).isEmpty
       && moves([(tab: "T1", panes: [(a, true)]), (tab: "T2", panes: [(c, true), (b, false)])]).isEmpty)
let one = [PaneMove.HostMove(pane: a, from: "T1", to: "T2")]
expect("a tab is closed here only when it has nothing left", PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 0)], moves: one) == ["T1"]
       && PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 1)], moves: one).isEmpty && PaneMove.hostEmptied(open: [(tab: "T1", panes: [a, b], others: 0)], moves: one).isEmpty
       && PaneMove.hostEmptied(open: [(tab: "T1", panes: [a], others: 0), (tab: "T2", panes: [c], others: 0)], moves: one + [PaneMove.HostMove(pane: c, from: "T2", to: "T1")]).isEmpty)
let withOwn = Layout.split(axis: row, fraction: 0.7, pair(a, d), .leaf(b))
for (what, theirs) in [("as it was", pair(a, b)), ("with a pane added", .split(axis: row, fraction: 0.5, pair(a, b), .leaf(c))), ("with its opener gone", pair(b, c))] {
    let rebuilt = theirs.grafting([d: a], from: withOwn)
    expect("a page this Mac opened in a host's tab stays, the tab \(what)", rebuilt.panes.sorted() == (theirs.panes + [d]).sorted(), "\(rebuilt)")
}

// What a headless host writes when a pane moves there.
func record(_ id: String, _ tab: String, open: Bool = true) -> PaneMove.HostRecord { .init(id: id, tab: tab, origin: nil, open: open, apart: false) }
func rehome(_ pane: String, _ source: Layout, _ records: [PaneMove.HostRecord]) -> PaneMove.Rehomed {
    PaneMove.rehome(pane, from: .init(id: "s", layout: source), plan: .join(tab: "t", place: .band(axis: row, first: false)), among: [.init(id: "s", layout: source), .init(id: "t", layout: .leaf(c))],
                    records: records, newTab: "n")
}
if case .done(let made) = rehome(a, pair(a, b), [record(a, "s"), record(b, "s"), record(c, "t")]) {
    expect("the moved pane's record goes with it and the others stay", made.records.map { $0.id + $0.tab } == [a + "t", b + "s", c + "t"] && made.source == .leaf(b), "\(made)")
} else { expect("a host moves a pane", false) }
if case .done(let made) = rehome(a, .leaf(a), [record(a, "s"), record(d, "s", open: false), record(c, "t")]) {
    expect("a tab whose last pane left hands its ended panes on", made.source == nil && made.records.allSatisfy { $0.tab == "t" } && made.records.count == 3, "\(made)")
} else { expect("a host moves a tab's last pane", false) }

// MARK: Transcripts copied between Macs

let peer = "aaaaaaaa-0000-4000-8000-000000000001", day = "2026-12-01", first = "09:00:01 [mic] caf\u{e9}\n"
/// One minute's exchange: what `source` sends of what `copy` lacks, applied.
func sync(_ source: String, _ copy: String, budget: Int = 100_000) -> (sent: [PeerTranscriptDay], more: Bool) {
    guard case .days(let sent, let more) = TranscriptDays.answer(folder: url(source), held: TranscriptFolders.held(in: url(copy)), budget: budget) else { return ([], false) }
    _ = TranscriptFolders.apply(sent, to: url(copy), peer: peer)
    return (sent, more)
}
put(first, "source/\(day).md")
_ = sync("source", "copies/Mac")
expect("a day is copied", read("copies/Mac/\(day).md") == first)
put(first + "09:00:02 [mic] two\n09:00:03 [mic] thr", "source/\(day).md")
let growth = sync("source", "copies/Mac").sent
expect("then only its new whole lines, added once", growth.first?.text == "09:00:02 [mic] two\n" && read("copies/Mac/\(day).md") == first + "09:00:02 [mic] two\n")
_ = TranscriptFolders.apply(growth, to: url("copies/Mac"), peer: peer)
expect("the same answer again adds nothing", read("copies/Mac/\(day).md") == first + "09:00:02 [mic] two\n")
put(first, "source/\(day).md")
_ = sync("source", "copies/Mac")
expect("a day cut short at its source is cut short here", read("copies/Mac/\(day).md") == first)
let long = (0..<200).map { "09:00:01 [mic] caf\u{e9} \($0)\n" }.joined()
put(long, "long/\(day).md")
var minutes = 0
while minutes < 60, sync("long", "copies/Long", budget: 1_000).more { minutes += 1 }
expect("a long day copied over many minutes ends byte for byte the same", minutes > 1 && read("copies/Long/\(day).md") == long, "\(minutes) minutes")
put("x\n", "afile")
expect("a folder that can't be read is a failure, never an empty list that would delete the copies", { if case .failure = TranscriptDays.answer(folder: url("afile"), held: [:]) { true } else { false } }())
put("mine\n", "copies/Mac/notes.md")
_ = TranscriptFolders.apply([PeerTranscriptDay(day: "../escape", size: 2, from: 0, text: "x\n")], to: url("copies/Mac"), peer: peer)
expect("a Mac's answer writes and deletes nothing but its own days", read("copies/escape.md") == nil && read("copies/escape") == nil && read("copies/Mac/notes.md") == "mine\n")

let other = "aaaaaaaa-0000-4000-8000-000000000002"
for (name, id) in [("Alpha", peer), ("Beta", other)] { put(id, "tree/\(name)/\(TranscriptFolders.idFile)"); put("\(name)\n", "tree/\(name)/\(day).md") }
put("own\n", "tree/\(day).md")
put("mine\n", "tree/Mine/notes.md")
_ = TranscriptFolders.reconcile(url("tree"), peers: [(id: peer, name: "Beta"), (id: other, name: "Alpha")])
expect("two Macs that swap names keep their own copies", read("tree/Beta/\(day).md") == "Alpha\n" && read("tree/Alpha/\(day).md") == "Beta\n")
let dotted = TranscriptFolders.reconcile(url("tree"), peers: [(id: peer, name: ". ."), (id: other, name: "Mine")])
for (id, folder) in dotted { _ = TranscriptFolders.apply([], to: folder, peer: id) }
expect("no name a Mac has reaches this Mac's own days or the user's own folder", dotted.count == 2 && read("tree/\(day).md") == "own\n" && read("tree/Mine/notes.md") == "mine\n")

print("check-saved: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
