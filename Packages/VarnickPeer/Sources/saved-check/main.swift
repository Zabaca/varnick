import Foundation
import VarnickPeer
#if canImport(SQLite3)
import SQLite3
#endif

// `make check-saved`: what a launch makes of saved data that is partly or wholly damaged. A saved list decoded entry by entry (`decodeEach`, which
// `SessionStore.State` uses for every list of tabs and sessions in `sessions.json`), so one bad entry is left out and named and the rest load; and a
// damaged search database (`DamagedDatabase`): which files count as damaged, and the move aside that keeps one under a name with the time. Over made-up
// entries and SQLite files in a scratch folder, with no Varnick. Neither Varnick nor this package has a test target; this is how `check-slots` checks the
// slot function. One `error:` line a failed case, exit 1 if there was any.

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

// MARK: A saved list, entry by entry

struct Entry: Codable, Equatable {
    var id: Int
    var when: Date
    var note: String?
}

struct Saved: Decodable {
    enum CodingKeys: String, CodingKey { case entries, absent, empty, notList, nested, one, badOne, noOne }
    var entries: [Entry]?
    var absent: [Entry]?
    var empty: [Entry]?
    var notList: [Entry]?
    var nested: [[Entry]]?
    var one: UUID?
    var badOne: UUID?
    var noOne: UUID?
    var skipped: [SkippedEntry] = []

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = container.decodeEach(Entry.self, forKey: .entries, skipped: &skipped)
        absent = container.decodeEach(Entry.self, forKey: .absent, skipped: &skipped)
        empty = container.decodeEach(Entry.self, forKey: .empty, skipped: &skipped)
        notList = container.decodeEach(Entry.self, forKey: .notList, skipped: &skipped)
        nested = container.decodeEach([Entry].self, forKey: .nested, skipped: &skipped)
        one = container.decodeOne(UUID.self, forKey: .one, skipped: &skipped)
        badOne = container.decodeOne(UUID.self, forKey: .badOne, skipped: &skipped)
        noOne = container.decodeOne(UUID.self, forKey: .noOne, skipped: &skipped)
    }
}

func decode(_ json: String) -> Saved? {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try? decoder.decode(Saved.self, from: Data(json.utf8))
}

let good1 = #"{"id": 1, "when": "2026-12-01T10:00:00Z", "note": "kept"}"#
let good2 = #"{"id": 4, "when": "2026-12-02T10:00:00Z"}"#
let saved = decode("""
    {"entries": [\(good1), {"id": "two", "when": "2026-12-01T10:00:00Z"}, {"when": "2026-12-01T10:00:00Z"}, {"id": 3, "when": "yesterday"}, null, 7, \(good2)],
     "empty": [], "notList": {"id": 1}, "nested": [[\(good1)], [\(good1), {"id": 5}]],
     "one": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "badOne": "not-a-uuid"}
    """)
expect("a file with bad entries still decodes", saved != nil)
if let saved {
    expect("every good entry loads, in order", saved.entries?.map(\.id) == [1, 4], "\(String(describing: saved.entries))")
    expect("a good entry keeps its fields", saved.entries?.first == Entry(id: 1, when: ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z")!, note: "kept"))
    expect("each bad entry is named by its place", saved.skipped.filter { $0.key == "entries" }.map(\.index) == [1, 2, 3, 4, 5],
           "\(saved.skipped)")
    let why = Dictionary(saved.skipped.filter { $0.key == "entries" }.map { ($0.index ?? -1, $0.why) }, uniquingKeysWith: { a, _ in a })
    expect("a wrong type says which field", why[1] == "not a Int at id", why[1] ?? "none")
    expect("a missing field says which", why[2] == "no id", why[2] ?? "none")
    expect("a bad date says only that its value is unreadable, not what the decoder said of it", why[3] == "an unreadable value", why[3] ?? "none")
    expect("the reason quotes no value", !saved.skipped.map(\.description).joined().contains("yesterday") && !saved.skipped.map(\.description).joined().contains("two") && !saved.skipped.map(\.description).joined().contains("not-a-uuid"),
           saved.skipped.map(\.description).joined(separator: "; "))
    expect("no key is nil, and says nothing", saved.absent == nil && !saved.skipped.contains { $0.key == "absent" })
    expect("an empty list is empty", saved.empty == [])
    expect("a value that is no list is nil", saved.notList == nil)
    expect("a value that is no list is named, with no place", saved.skipped.contains { $0.key == "notList" && $0.index == nil })
    expect("a list of lists drops only the list that fails", saved.nested?.map { $0.map(\.id) } == [[1]] && saved.skipped.contains { $0.key == "nested" && $0.index == 1 })
    expect("a single value that decodes is read", saved.one == UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
    expect("a single value that doesn't is none, and named with no place", saved.badOne == nil && saved.skipped.contains { $0.key == "badOne" && $0.index == nil })
    expect("a bad single value's reason quotes no value", saved.skipped.first { $0.key == "badOne" }.map { !$0.why.contains("not-a-uuid") } == true,
           saved.skipped.first { $0.key == "badOne" }?.why ?? "none")
    expect("a single value with no key is none, and says nothing", saved.noOne == nil && !saved.skipped.contains { $0.key == "noOne" })
    expect("a skipped entry reads as key[index]: why", SkippedEntry(key: "tabs", index: 2, why: "no layout").description == "tabs[2]: no layout")
}
let clean = decode(#"{"entries": [\#(good1)], "absent": null}"#)
expect("a clean file skips nothing", clean?.skipped == [] && clean?.entries?.count == 1 && clean?.absent == nil)
expect("a file that is no object still fails", decode("[1, 2]") == nil && decode("not json") == nil)

// MARK: Which sessions a launch may end (`Zmx.sessionsToKill`)

let saved_ = Date(timeIntervalSince1970: 1_000_000.6)
func session(_ n: Int, created: TimeInterval?, labels: String = "varnick=1") -> (name: String, labels: String, created: Date?) {
    ("varnick-00000000-0000-4000-8000-00000000000\(n)", labels, created.map(Date.init(timeIntervalSince1970:)))
}
let listed = [session(1, created: 999_000), session(2, created: 1_000_060), session(3, created: 1_000_000), session(4, created: nil),
              session(5, created: 999_000, labels: ""), session(6, created: 999_000)]
let held: Set<UUID> = [Zmx.paneID(listed[5].name)!]
func ends(savedAt: Date?) -> [String] { Zmx.sessionsToKill(among: listed, keeping: held, sparing: [], savedAt: savedAt).map { String($0.suffix(1)) } }
expect("a launch ends a session older than the saved tabs that no pane has, and no other", ends(savedAt: saved_) == ["1"], "\(ends(savedAt: saved_))")
expect("one started since the write stays", !ends(savedAt: saved_).contains("2"))
expect("one started in the second of the write stays", !ends(savedAt: saved_).contains("3"))
expect("one with no start time stays", !ends(savedAt: saved_).contains("4"))
expect("with no saved file nothing is ended", ends(savedAt: nil).isEmpty)
expect("once the file is written again, an older session no pane has is ended", ends(savedAt: Date(timeIntervalSince1970: 1_000_100)) == ["1", "2", "3"])

// MARK: A record on a zmx session

for length in 0...7 {
    let data = Data((0..<length).map { UInt8(truncatingIfNeeded: 251 - $0 * 37) })
    let value = Zmx.labelValue(data)
    expect("\(length) bytes come back from a label value", length == 0 ? value.isEmpty : Zmx.labelData(value) == data, value)
    expect("a label value of \(length) bytes holds only what zmx takes", value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }, value)
}

// MARK: The aside name

expect("the database's name", DamagedDatabase.asideName(for: "varnick.sqlite", stamp: "20261212-101500") == "varnick.unreadable-20261212-101500.sqlite")
expect("a name with no extension", DamagedDatabase.asideName(for: "history", stamp: "20261212-101500") == "history.unreadable-20261212-101500")
var parts = DateComponents()
(parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second) = (2026, 3, 4, 5, 6, 7)
let moment = Calendar(identifier: .gregorian).date(from: parts)!
expect("the stamp is local, to the second", DamagedDatabase.stamp(moment) == "20260304-050607", DamagedDatabase.stamp(moment))

// MARK: Damaged or not

#if canImport(SQLite3)
func makeDatabase(_ name: String, wal: Bool = false, rows: Int = 200) -> String {
    let path = scratch.appendingPathComponent(name).path
    var db: OpaquePointer?
    sqlite3_open(path, &db)
    defer { sqlite3_close(db) }
    if wal { sqlite3_exec(db, "PRAGMA journal_mode = WAL", nil, nil, nil) }
    sqlite3_exec(db, "CREATE TABLE pages (id INTEGER PRIMARY KEY, title TEXT); CREATE INDEX pages_title ON pages(title)", nil, nil, nil)
    sqlite3_exec(db, "BEGIN", nil, nil, nil)
    for n in 0 ..< rows { sqlite3_exec(db, "INSERT INTO pages (title) VALUES ('page \(n) \(String(repeating: "x", count: 200))')", nil, nil, nil) }
    sqlite3_exec(db, "COMMIT", nil, nil, nil)
    return path
}

let healthy = makeDatabase("healthy.sqlite")
expect("a sound database is not damaged", !DamagedDatabase.isDamaged(at: healthy))
expect("no file is not damaged", !DamagedDatabase.isDamaged(at: scratch.appendingPathComponent("none.sqlite").path))
let empty = scratch.appendingPathComponent("empty.sqlite").path
FileManager.default.createFile(atPath: empty, contents: Data())
expect("an empty file is not damaged (SQLite reads it as a new database)", !DamagedDatabase.isDamaged(at: empty))
let garbage = scratch.appendingPathComponent("garbage.sqlite").path
FileManager.default.createFile(atPath: garbage, contents: Data((0 ..< 8192).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }))
expect("a file that is no database is damaged", DamagedDatabase.isDamaged(at: garbage))
let corrupt = makeDatabase("corrupt.sqlite")
if let handle = FileHandle(forWritingAtPath: corrupt) {
    // Past the header page: the schema still reads, the tables' pages don't.
    handle.seek(toFileOffset: 4096 * 2 + 16)
    handle.write(Data(repeating: 0xA5, count: 4096 * 3))
    handle.closeFile()
}
expect("a database with overwritten pages is damaged", DamagedDatabase.isDamaged(at: corrupt))
let locked = makeDatabase("locked.sqlite")
var holder: OpaquePointer?
sqlite3_open(locked, &holder)
sqlite3_exec(holder, "BEGIN EXCLUSIVE", nil, nil, nil)
expect("a locked database is not damaged", !DamagedDatabase.isDamaged(at: locked, waiting: 0.1))
sqlite3_exec(holder, "ROLLBACK", nil, nil, nil)
sqlite3_close(holder)
let closed = makeDatabase("closed.sqlite")
chmod(closed, 0)
if getuid() != 0 { expect("a database that can't be read is not damaged", !DamagedDatabase.isDamaged(at: closed)) }
chmod(closed, 0o600)
#endif

// MARK: The move aside

func touch(_ path: String, _ text: String) { FileManager.default.createFile(atPath: path, contents: Data(text.utf8)) }
func read(_ path: String) -> String? { FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } }

let database = scratch.appendingPathComponent("varnick.sqlite").path
touch(database, "main"); touch(database + "-wal", "wal"); touch(database + "-shm", "shm")
let kept = try? DamagedDatabase.moveAside(database, now: moment)
let expected = scratch.appendingPathComponent("varnick.unreadable-20260304-050607.sqlite").path
expect("the database is kept under the stamped name", kept == expected && read(expected) == "main", kept ?? "none")
expect("its WAL and index go with it", read(expected + "-wal") == "wal" && read(expected + "-shm") == "shm")
expect("nothing is left at the database's path", !["", "-wal", "-shm"].contains { FileManager.default.fileExists(atPath: database + $0) })

touch(database, "second")
let again = try? DamagedDatabase.moveAside(database, now: moment)
expect("a second move in the same second takes the next name and keeps the first",
       again == scratch.appendingPathComponent("varnick.unreadable-20260304-050607-2.sqlite").path && read(expected) == "main" && read(again ?? "") == "second",
       again ?? "none")
expect("a database with no WAL moves alone", !FileManager.default.fileExists(atPath: (again ?? "") + "-wal"))
expect("no database is an error, and moves nothing", (try? DamagedDatabase.moveAside(database, now: moment)) == nil)

#if canImport(SQLite3)
let walDatabase = makeDatabase("wal.sqlite", wal: true, rows: 20)
let walKept = try? DamagedDatabase.moveAside(walDatabase, now: moment)
expect("a moved database opens where it was kept", walKept.map { !DamagedDatabase.isDamaged(at: $0) } == true)
let fresh = makeDatabase("wal.sqlite", rows: 1)
var count: Int32 = -1
var check: OpaquePointer?
sqlite3_open(fresh, &check)
var statement: OpaquePointer?
sqlite3_prepare_v2(check, "SELECT count(*) FROM pages", -1, &statement, nil)
if sqlite3_step(statement) == SQLITE_ROW { count = sqlite3_column_int(statement, 0) }
sqlite3_finalize(statement)
sqlite3_close(check)
expect("a new database at the path starts empty, with none of the old WAL", count == 1, "\(count) rows")
#endif

print("check-saved: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
