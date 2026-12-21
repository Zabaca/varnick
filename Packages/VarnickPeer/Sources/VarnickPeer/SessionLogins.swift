import Foundation

/// Logins that last until the browser closes (a cookie with no expiry) kept across a Varnick restart, for `lifetime` since Varnick last ran (ADR 0048, "Session
/// logins are kept for 30 days"). zebkit 0.4.0 has no setting that persists session cookies, so Varnick gives each one an expiry of its own through the engine, which
/// then keeps it in its own encrypted profile like any persistent cookie. This is the rule only: which cookies of the jar to give again and with what expiry, and
/// which of them are Varnick's to keep refreshing. Kept free of the engine, so a check can use made-up cookies.
public enum SessionLogins {
    /// How long a kept login lasts from the last time Varnick ran, refreshed while it runs.
    public static let lifetime: TimeInterval = 30 * 86_400
    /// A kept login is refreshed once less than this is left of it, so each is written about once a day, not at every snapshot.
    public static let refreshBelow: TimeInterval = 29 * 86_400
    /// Cookies given to the engine in one snapshot; the rest wait for the next, sessions first.
    public static let maxPerSnapshot = 100

    /// One cookie of Chromium's jar, as `BrowserContext.cookies` answers it.
    public struct JarCookie: Equatable, Sendable {
        public var key: CookieCarry.Key
        public var value: String
        /// Unix seconds; the engine says -1 for a session cookie, so anything at or below 0 is one.
        public var expires: Double
        public var secure: Bool
        public var httpOnly: Bool
        /// As the engine reports it: "Lax", "Strict" or "None" (it reports an unset policy as "Lax"); nil when it says none.
        public var sameSite: String?
        /// The cookie has a partition key (a third-party cookie in a partitioned jar): it can't be given back as it is, since the answer carries a flag the call doesn't take.
        public var partitioned: Bool

        public init(key: CookieCarry.Key, value: String, expires: Double, secure: Bool = false, httpOnly: Bool = false, sameSite: String? = nil, partitioned: Bool = false) {
            self.key = key
            self.value = value
            self.expires = expires
            self.secure = secure
            self.httpOnly = httpOnly
            self.sameSite = sameSite
            self.partitioned = partitioned
        }

        public var isSession: Bool { expires <= 0 }
    }

    /// The cookies in the answer of `BrowserContext.cookies`; nil when it isn't `{"cookies": [{name, value, domain, ...}]}`, and then nothing is known of the jar.
    public static func jar(inCookiesAnswer json: String) -> [JarCookie]? {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              let cookies = object["cookies"] as? [[String: Any]] else { return nil }
        var jar: [JarCookie] = []
        for cookie in cookies {
            guard let name = cookie["name"] as? String, let domain = cookie["domain"] as? String else { return nil }
            jar.append(JarCookie(key: CookieCarry.Key(name: name, domain: domain, path: cookie["path"] as? String ?? "/"), value: cookie["value"] as? String ?? "",
                                 expires: (cookie["expires"] as? NSNumber)?.doubleValue ?? -1, secure: cookie["secure"] as? Bool ?? false,
                                 httpOnly: cookie["httpOnly"] as? Bool ?? false, sameSite: cookie["sameSite"] as? String,
                                 partitioned: cookie["partitionKey"] != nil))
        }
        return jar
    }

    /// What Varnick gave a cookie, kept between runs by a salted digest of its key (never a name or a site): the expiry it was given, in Unix seconds. A cookie
    /// is Varnick's to refresh only while the jar still holds exactly that expiry, so a cookie whose site has since set an expiry of its own is left to the site.
    public struct Record: Codable, Equatable, Sendable {
        public var salt: String
        public var held: [String: Int]
        public init(salt: String, held: [String: Int] = [:]) {
            self.salt = salt
            self.held = held
        }
    }

    public struct Plan: Equatable, Sendable {
        /// What to give the engine, at most `maxPerSnapshot`: session cookies first, then refreshes, the oldest first.
        public var entries: [CookieCarry.Entry] = []
        public var converted = 0
        public var refreshed = 0
        /// Session cookies and due refreshes past the cap, for the next snapshot.
        public var deferred = 0
        /// Session cookies left as they are: partitioned ones.
        public var skipped = 0
        /// Kept logins the record lets go of: gone from the jar, or given an expiry of the site's own since.
        public var released = 0
        /// The record's entries that stay as they are: still in the jar with the expiry Varnick gave and not due for a refresh, and those deferred past the cap.
        public var kept: [String: Int] = [:]
    }

    /// What to give the engine now. A session cookie gets an expiry of `lifetime` from now. A cookie the record holds, with the expiry the record says, has
    /// less than `refreshBelow` left and is given `lifetime` again; one with another expiry is the site's own and is let go of. `digest` names a key in the record.
    public static func plan(jar: [JarCookie], record: Record, digest: (CookieCarry.Key) -> String, now: Date) -> Plan {
        var plan = Plan()
        let nowSeconds = now.timeIntervalSince1970
        let expiry = Int(nowSeconds + lifetime)
        func entry(_ cookie: JarCookie) -> CookieCarry.Entry {
            CookieCarry.Entry(key: cookie.key, value: cookie.value, expires: expiry, secure: cookie.secure, httpOnly: cookie.httpOnly,
                              sameSite: cookie.sameSite.flatMap { ["lax": "Lax", "strict": "Strict", "none": "None"][$0.lowercased()] })
        }
        var sessions: [CookieCarry.Entry] = []
        // A refresh not yet due stays held; one due is held too unless it is given now (the record says what it is given then).
        var due: [(entry: CookieCarry.Entry, left: Double, held: Int)] = []
        for cookie in jar {
            if cookie.isSession {
                if cookie.partitioned { plan.skipped += 1 } else { sessions.append(entry(cookie)) }
                continue
            }
            let name = digest(cookie.key)
            // Both ways the engine rounds an expiry given in whole seconds read the same here.
            guard let held = record.held[name], abs(Int(cookie.expires.rounded(.down)) - held) <= 1 else { continue }
            if cookie.expires - nowSeconds < refreshBelow {
                due.append((entry(cookie), cookie.expires, held))
            } else {
                plan.kept[name] = held
            }
        }
        due.sort { $0.left < $1.left }
        let wanted = sessions + due.map(\.entry)
        plan.entries = Array(wanted.prefix(maxPerSnapshot))
        plan.converted = min(sessions.count, maxPerSnapshot)
        plan.refreshed = plan.entries.count - plan.converted
        plan.deferred = wanted.count - plan.entries.count
        for waiting in due.dropFirst(max(0, maxPerSnapshot - sessions.count)) { plan.kept[digest(waiting.entry.key)] = waiting.held }
        // What the record held that is neither kept nor given now is gone from the jar, or its site set its own expiry (or set it as a session cookie again).
        let given = Set(plan.entries.map { digest($0.key) })
        plan.released = record.held.keys.filter { plan.kept[$0] == nil && !given.contains($0) }.count
        return plan
    }

    /// The record once the engine has taken `accepted` (some or all of the plan's entries): what stayed, and each accepted cookie with the expiry it was given.
    public static func record(after plan: Plan, accepted: [CookieCarry.Entry], salt: String, digest: (CookieCarry.Key) -> String) -> Record {
        var held = plan.kept
        for entry in accepted {
            if let expires = entry.expires { held[digest(entry.key)] = expires }
        }
        return Record(salt: salt, held: held)
    }
}
