import Foundation
import VarnickPeer

// Logins that last "until the browser closes" kept across a restart (ADR 0048, "Session logins are kept for 30 days"). zebkit 0.4.0 has no setting that
// persists session cookies, so while the engine runs Varnick reads Chromium's cookie jar every `interval` seconds and gives each cookie with no expiry an expiry of
// 30 days from now, in-process (`ChromiumAutomation`, no port); Chromium then keeps it in its own encrypted profile like any persistent cookie. A cookie given
// this way is refreshed once a day while Varnick runs, so it lasts 30 days from the last time Varnick ran. Which cookies those are is kept between runs in a file
// of salted digests (`SessionLogins.Record`: no name, site or value). `SessionLogins` has the rules, `make check-cookies` checks them. Nothing is logged but counts.

@MainActor
enum ChromiumSessionLogins {
    /// Seconds between snapshots. Chromium writes a cookie to disk up to 30 s after it is set, and a SIGTERM (a restart) skips `ChromiumEngine.shutdown`, so a
    /// login made less than about `interval` + 30 s before a restart can still be lost; every other one is kept.
    private static let interval: TimeInterval = 30
    /// How long a quit waits for its last snapshot: past it the engine shuts down without it.
    private static let quitWait: TimeInterval = 1.5
    /// The most often a line is logged for work done, so a site that sets its session cookie on every page doesn't fill the log.
    private static let logEvery: TimeInterval = 600
    private static let recordName = "varnick-session-logins.json"

    private static var timer: Timer?
    private static var busy = false
    private static var record: SessionLogins.Record?
    /// Digests of cookies the engine refused this run, left out of later snapshots so a refusal isn't repeated every `interval`.
    private static var refused = Set<String>()
    private static var unlogged = (converted: 0, refreshed: 0, refused: 0)
    private static var lastLogged = Date.distantPast
    private static var readFailureLogged = false

    /// Starts the snapshots; the engine is running. One timer for the process.
    static func begin(_ kit: Zebkit) {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { snapshot(kit) {} }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// At a quit: one last snapshot before the engine shuts down (which writes what Chromium holds to disk), waited for at most `quitWait` seconds.
    static func snapshotAtQuit(_ kit: Zebkit) {
        timer?.invalidate()
        timer = nil
        let deadline = Date().addingTimeInterval(quitWait)
        func spin(until finished: () -> Bool) {
            while !finished(), Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        spin { !busy }
        guard !busy else { return NSLog("Varnick: Chromium session logins: a snapshot was still under way at quit, so none was made") }
        var finished = false
        snapshot(kit) { finished = true }
        spin { finished }
        if !finished { NSLog("Varnick: Chromium session logins: the last snapshot didn't finish within \(quitWait) s of the quit") }
    }

    /// Reads the jar and gives the engine what `SessionLogins.plan` says; `done` is called when it has answered, whatever it did.
    private static func snapshot(_ kit: Zebkit, then done: @escaping @MainActor () -> Void) {
        guard !busy else { return done() }
        busy = true
        func end() {
            busy = false
            done()
        }
        ChromiumAutomation.call(kit, "BrowserContext.cookies", #"{"urls":[]}"#) { json, error in
            guard let json, let jar = SessionLogins.jar(inCookiesAnswer: json) else {
                if !readFailureLogged {
                    readFailureLogged = true
                    NSLog("Varnick: Chromium session logins: couldn't read the cookies Chromium holds (\(error ?? "an answer that wasn't a list of cookies")); trying again every \(Int(interval)) s, this line once")
                }
                return end()
            }
            let current = currentRecord()
            let digest: (CookieCarry.Key) -> String = { ChromiumLogins.digest($0, salt: current.salt) }
            let plan = SessionLogins.plan(jar: jar.filter { !refused.contains(digest($0.key)) }, record: current, digest: digest, now: Date())
            guard !plan.entries.isEmpty else {
                keep(SessionLogins.record(after: plan, accepted: [], salt: current.salt, digest: digest))
                return end()
            }
            give(kit, plan.entries) { accepted in
                let notTaken = plan.entries.count - accepted.count
                for entry in plan.entries where !accepted.contains(entry) { refused.insert(digest(entry.key)) }
                keep(SessionLogins.record(after: plan, accepted: accepted, salt: current.salt, digest: digest))
                // The plan puts the converted session cookies first.
                let converted = Set(plan.entries.prefix(plan.converted).map(\.key))
                let taken = accepted.filter { converted.contains($0.key) }.count
                unlogged.converted += taken
                unlogged.refreshed += accepted.count - taken
                unlogged.refused += notTaken
                logWork(deferred: plan.deferred, skipped: plan.skipped)
                end()
            }
        }
    }

    /// Gives the engine the cookies in one batch; when that fails, one by one, so a cookie it refuses leaves out only itself. `done` gets the ones it took.
    private static func give(_ kit: Zebkit, _ entries: [CookieCarry.Entry], then done: @escaping @MainActor ([CookieCarry.Entry]) -> Void) {
        guard let params = CookieCarry.params(entries) else { return done([]) }
        ChromiumAutomation.call(kit, "BrowserContext.addCookies", params) { _, error in
            if error == nil { return done(entries) }
            final class Tally {
                var answered = 0
                var accepted: [CookieCarry.Entry] = []
            }
            let tally = Tally()
            for entry in entries {
                guard let one = CookieCarry.params([entry]) else {
                    tally.answered += 1
                    continue
                }
                ChromiumAutomation.call(kit, "BrowserContext.addCookies", one) { _, error in
                    tally.answered += 1
                    if error == nil { tally.accepted.append(entry) }
                    if tally.answered == entries.count { done(tally.accepted) }
                }
            }
            if tally.answered == entries.count { done(tally.accepted) }
        }
    }

    private static func logWork(deferred: Int, skipped: Int) {
        let work = unlogged.converted + unlogged.refreshed + unlogged.refused
        guard work > 0, Date().timeIntervalSince(lastLogged) >= logEvery else { return }
        lastLogged = Date()
        NSLog("Varnick: Chromium session logins: kept \(unlogged.converted) session cookies for 30 days and refreshed \(unlogged.refreshed) kept ones since the last line; "
            + "\(unlogged.refused) refused by the engine, \(deferred) waiting for the next snapshot, \(skipped) partitioned ones left as session cookies")
        unlogged = (0, 0, 0)
    }

    // MARK: The record

    private static var recordURL: URL { ChromiumEngine.profileURL.appendingPathComponent(recordName) }

    /// The record of the cookies Varnick gave an expiry, read once and then kept in memory; a new one (and so none held) when there is none or it can't be read.
    private static func currentRecord() -> SessionLogins.Record {
        if let record { return record }
        let read = (try? Data(contentsOf: recordURL)).flatMap { try? JSONDecoder().decode(SessionLogins.Record.self, from: $0) }
        let loaded = read ?? SessionLogins.Record(salt: UUID().uuidString)
        record = loaded
        return loaded
    }

    /// Keeps `new` in memory and writes it when it differs from the last (a snapshot that changed nothing writes nothing).
    private static func keep(_ new: SessionLogins.Record) {
        let old = currentRecord()
        record = new
        guard new != old else { return }
        do {
            try OwnerOnlyFile.replace(recordURL, with: JSONEncoder().encode(new))
        } catch {
            NSLog("Varnick: Chromium session logins: the record couldn't be kept (\(error)); cookies already given stay for their 30 days but won't be refreshed after a restart")
        }
    }
}
