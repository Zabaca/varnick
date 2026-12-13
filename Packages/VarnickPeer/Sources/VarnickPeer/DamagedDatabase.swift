import Foundation
#if canImport(SQLite3)
import SQLite3
#endif

/// The app's start with a search database it can't open (`AppDelegate.makeModel`): a damaged one is moved aside, kept under a name with
/// the time, so a new one can start; anything else (a full disk, a lock, no permission) is not damage and moves nothing. `make check-saved`.
public enum DamagedDatabase {
    #if canImport(SQLite3)
    /// Whether SQLite says the file at `path` is no database or a corrupt one, asked read-only. No file is not damage, and neither is an
    /// error that says nothing about the file's contents (busy, locked, I/O, permission). A lock held elsewhere is waited for up to `waiting` seconds.
    public static func isDamaged(at path: String, waiting: TimeInterval = 5) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        let damage = [SQLITE_CORRUPT, SQLITE_NOTADB]
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return damage.contains(sqlite3_errcode(db) & 0xff)
        }
        sqlite3_busy_timeout(db, Int32(waiting * 1000))
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "PRAGMA quick_check(1)", -1, &statement, nil) == SQLITE_OK else {
            return damage.contains(sqlite3_errcode(db) & 0xff)
        }
        let step = sqlite3_step(statement)
        guard step == SQLITE_ROW else { return damage.contains(sqlite3_errcode(db) & 0xff) }
        return sqlite3_column_text(statement, 0).map { String(cString: $0) } != "ok"
    }
    #endif

    /// `varnick.sqlite` kept as `varnick.unreadable-<stamp>.sqlite`, the name `sessions.json`'s unreadable copy follows.
    public static func asideName(for fileName: String, stamp: String) -> String {
        let name = fileName as NSString
        let ext = name.pathExtension
        return name.deletingPathExtension + ".unreadable-" + stamp + (ext.isEmpty ? "" : "." + ext)
    }

    /// The time in a kept file's name: local, to the second, in Gregorian digits whatever the Mac's calendar.
    public static func stamp(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.timeZone = .current
        format.dateFormat = "yyyyMMdd-HHmmss"
        return format.string(from: date)
    }

    /// Moves the database at `path` and its `-wal` and `-shm` files aside, under a name no file has (`asideName`, then `-2`, `-3` and on),
    /// and returns the kept database's path. The WAL goes with it or not at all: a WAL left behind would be replayed into the new database,
    /// so when it can't be moved the database is moved back and the move fails.
    @discardableResult
    public static func moveAside(_ path: String, now: Date = Date()) throws -> String {
        let manager = FileManager.default
        let url = URL(fileURLWithPath: path)
        let folder = url.deletingLastPathComponent()
        let base = asideName(for: url.lastPathComponent, stamp: stamp(now))
        var aside = folder.appendingPathComponent(base)
        var n = 2
        func taken(_ candidate: URL) -> Bool {
            ["", "-wal", "-shm"].contains { manager.fileExists(atPath: candidate.path + $0) }
        }
        while taken(aside) {
            aside = folder.appendingPathComponent(asideName(for: url.lastPathComponent, stamp: stamp(now) + "-\(n)"))
            n += 1
        }
        try manager.moveItem(atPath: path, toPath: aside.path)
        if manager.fileExists(atPath: path + "-wal") {
            do { try manager.moveItem(atPath: path + "-wal", toPath: aside.path + "-wal") } catch {
                try? manager.moveItem(atPath: aside.path, toPath: path)
                throw error
            }
        }
        // The shared-memory index is rebuilt from the WAL: one that can't be moved is removed instead.
        if manager.fileExists(atPath: path + "-shm"), (try? manager.moveItem(atPath: path + "-shm", toPath: aside.path + "-shm")) == nil {
            try? manager.removeItem(atPath: path + "-shm")
        }
        return aside.path
    }
}
