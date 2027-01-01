import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if os(macOS)
import Security
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// App secrets (ADR 0060): the parts with no Varnick in them, so `make check-secrets` runs them over a table of cases and against a throwaway keychain file. A page's
// secret field hands a value to a destination, never to the session: the page can name a destination and cannot define one. A destination is the Keychain (by a name
// the page asks for), one of the user's own list, or one a project brings, which takes nothing until the user allows it in Settings. The running Varnick's half
// (the door, the lists, the allowances, the command a custom app's server runs) is `AppSecrets.swift`; the frame that draws the field is Scratch's `secret.ts`.

public enum AppSecret {
    /// The file a list of destinations is: `~/.varnick/secret-destinations.json` (the user's, every project) and `<project>/.varnick/secret-destinations.json`
    /// (the project's, committed with it). A JSON array of `Listed`.
    public static let fileName = "secret-destinations.json"
    /// What a destination's name starts with when it is the Keychain: `keychain:<name>`. A listed id holds no colon, so no list can take such a name.
    public static let keychainPrefix = "keychain:"
    /// The service every Keychain item of a secret field is under; its account is the name the page asked for.
    public static let keychainService = "varnick-secret"
    /// The longest value, in bytes. A secret is one line.
    public static let longestValue = 4096
    /// Stores a rolling minute from one app pane, counted once the door, the destination and the allowance check out.
    public static let perMinute = 5
    /// How long a destination's command may run before it is ended.
    public static let commandTimeout: TimeInterval = 60
    /// Where a Keychain item waits while it takes the place of one of the same name, and where the one it replaces waits to be deleted: never where a session
    /// is told to read. An item left in either (the command ended between two steps) is closed like any other and can be deleted in Keychain Access.
    public static let keychainIncomingService = "varnick-secret.incoming"
    public static let keychainPreviousService = "varnick-secret.previous"
    /// The longest command a list may hold: Settings shows every character of it before the user allows it, with nothing cut.
    public static let longestCommand = 600
    /// How long after the go a store's outcome may still be told to the session.
    public static let ticketLife: TimeInterval = commandTimeout + 60

    /// Whether a text is a destination's id or a Keychain name: a letter or digit, then letters, digits, dots, underscores and hyphens, 64 at most. It goes into an
    /// address and a `security` command line, so nothing else is taken.
    public static func isName(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard (1...64).contains(bytes.count), let first = bytes.first, isLetterOrDigit(first) else { return false }
        return bytes.allSatisfy { isLetterOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-") }
    }

    private static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    // MARK: The lists

    /// One entry of a list: a name the page uses (`id`), what the field shows (`name` and a one-line `description`), and the command that is given the value on its
    /// standard input and prints one line.
    public struct Listed: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var description: String
        public var command: String

        public init(id: String, name: String, description: String = "", command: String) {
            self.id = id
            self.name = name
            self.description = description
            self.command = command
        }
    }

    /// A list file's entries. An entry that is not whole (no id that is a name, no name, no command, a field of more than one line or over its length, a name or
    /// description with a character that is not drawn or that reorders what is drawn, a command that Settings could not show whole) is left out, and so is a
    /// second entry with an id the list already has; a file that is missing, unreadable or not an array lists nothing. Never an error: a broken list only means
    /// its destinations are unknown.
    public static func listed(from data: Data?) -> [Listed] {
        guard let data, let entries = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        var seen = Set<String>()
        var out: [Listed] = []
        for case let entry as [String: Any] in entries {
            guard let id = entry["id"] as? String, isName(id), !seen.contains(id),
                  let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespaces), isOneLine(name, atMost: 80), !name.isEmpty,
                  let command = entry["command"] as? String, isShownWhole(command) else { continue }
            let description = ((entry["description"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            guard isOneLine(description, atMost: 300) else { continue }
            seen.insert(id)
            out.append(Listed(id: id, name: name, description: description, command: command))
        }
        return out
    }

    /// One line of text a person reads as it is: no control character, no character that draws nothing or changes the order of what is drawn (the
    /// bidirectional marks and overrides, zero-width characters, tags), no line or paragraph separator, and no space but the plain one.
    static func isOneLine(_ text: String, atMost length: Int) -> Bool {
        text.count <= length && !text.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: true
            case .spaceSeparator: scalar != " "
            default: false
            }
        }
    }

    /// Whether Settings shows a command whole, so that what the user reads before allowing it is what runs: printable ASCII only (nothing that draws as
    /// nothing, as another character or in another order), `longestCommand` characters at most, not blank, and no run of four or more spaces, which could
    /// push the rest of a line out of sight.
    public static func isShownWhole(_ command: String) -> Bool {
        let bytes = Array(command.utf8)
        return bytes.count <= longestCommand && bytes.allSatisfy { (0x20...0x7e).contains($0) } && bytes.contains { $0 != 0x20 } && !command.contains("    ")
    }

    /// Where a destination comes from, which the field says.
    public enum Layer: String, Codable, Equatable, Sendable {
        /// The Keychain of the Mac that runs the session: needs no list and no allowance.
        case keychain
        /// The user's own list.
        case user
        /// The project's list, which a cloned repository or a session can write: nothing goes to it until the user allows it.
        case project
    }

    /// A destination as Varnick resolved it: what the field shows and where the value goes. Nothing in it is the page's but the name it asked by.
    public struct Destination: Equatable, Sendable {
        /// The name the page asked by: a listed id, or `keychain:<name>`.
        public var id: String
        public var name: String
        public var description: String
        public var layer: Layer
        /// A listed destination's command, run by `/bin/sh -c` in `directory` with the value on its standard input.
        public var command: String?
        /// The project's root for a project's destination, the home folder for the user's.
        public var directory: String?
        /// The Keychain item's account, for the Keychain.
        public var keychainName: String?
    }

    /// The destination a page's name means, or nil when Varnick knows none by it. The Keychain by its prefix; then the user's list; then the project's. The user's
    /// entry wins over a project's of the same id, so a repository can never take the place of a destination the user wrote.
    public static func destination(named dest: String, user: [Listed], project: [Listed], home: String, projectRoot: String?, machine: String?) -> Destination? {
        if dest.hasPrefix(keychainPrefix) {
            let name = String(dest.dropFirst(keychainPrefix.count))
            guard isName(name) else { return nil }
            let place = machine.map { "on \($0)" } ?? "on the Mac that runs this session"
            return Destination(id: dest, name: "Keychain: \(name)",
                               description: "Your login keychain \(place), as \"\(name)\" under \(keychainService). macOS asks you before anything reads it back.",
                               layer: .keychain, command: nil, directory: nil, keychainName: name)
        }
        guard isName(dest) else { return nil }
        if let entry = user.first(where: { $0.id == dest }) {
            return Destination(id: dest, name: entry.name, description: entry.description, layer: .user, command: entry.command, directory: home, keychainName: nil)
        }
        if let projectRoot, let entry = project.first(where: { $0.id == dest }) {
            return Destination(id: dest, name: entry.name, description: entry.description, layer: .project, command: entry.command, directory: projectRoot, keychainName: nil)
        }
        return nil
    }

    /// A file of the project that a destination's command names, as it was when the user was asked: its path from the project's root and the SHA-256 of its
    /// content. `hash` is empty for a file that could not be read.
    public struct FileMark: Codable, Equatable, Hashable, Sendable {
        public var path: String
        public var hash: String

        public init(path: String, hash: String) {
            self.path = path
            self.hash = hash
        }
    }

    /// What the user allows when they allow a project's destination: the project, the id, every word of the entry, and the content of each file of the
    /// project its command names. A change to any of them is another allowance, so an edited command, an entry renamed after it was allowed, or a script
    /// that a pull changed asks again. What those files run in turn is not covered: the allowance is for the command and the files it names.
    public struct Allowance: Codable, Equatable, Hashable, Sendable {
        public var project: String
        public var id: String
        public var name: String
        public var description: String
        public var command: String
        public var files: [FileMark]

        public init(project: String, id: String, name: String, description: String, command: String, files: [FileMark] = []) {
            self.project = project
            self.id = id
            self.name = name
            self.description = description
            self.command = command
            self.files = files
        }
    }

    /// The allowance a destination needs, or nil when it needs none (the Keychain, the user's own list). It reads the files the command names.
    public static func allowance(for destination: Destination) -> Allowance? {
        guard destination.layer == .project, let project = destination.directory, let command = destination.command else { return nil }
        return Allowance(project: project, id: destination.id, name: destination.name, description: destination.description, command: command,
                         files: fileMarks(command: command, projectRoot: project))
    }

    /// The files of the project a command names, each with the hash of its content, in the order of their paths. A word of the command (cut at spaces, quotes
    /// and the shell's own marks) counts when, read from the project's root, it is a file that is really inside the project, links followed. A command that
    /// reaches a file another way (a variable, a `cd`, a glob) names none here; Settings shows which files are covered.
    public static func fileMarks(command: String, projectRoot: String) -> [FileMark] {
        let root = URL(fileURLWithPath: projectRoot, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        let inside = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let cuts = Set(" \t\"'`;|&()<>=$,{}")
        var marks: [String: FileMark] = [:]
        for word in command.split(whereSeparator: { cuts.contains($0) }).prefix(200) {
            let text = String(word)
            guard !text.hasPrefix("-"), !text.hasPrefix("~") else { continue }
            let file = (text.hasPrefix("/") ? URL(fileURLWithPath: text) : root.appendingPathComponent(text)).resolvingSymlinksInPath().standardizedFileURL
            guard file.path.hasPrefix(inside) else { continue }
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), !isFolder.boolValue else { continue }
            let path = String(file.path.dropFirst(inside.count))
            marks[path] = FileMark(path: path, hash: (try? Data(contentsOf: file, options: .mappedIfSafe)).flatMap(sha256) ?? "")
        }
        return marks.values.sorted { $0.path < $1.path }
    }

    /// The SHA-256 of some bytes as lowercase hexadecimal; nil where this platform has none to ask (a Linux host, which runs no destination).
    static func sha256(_ data: Data) -> String? {
        #if canImport(CryptoKit)
        return SHA256.hash(data: data).map { byte in (byte < 16 ? "0" : "") + String(byte, radix: 16) }.joined()
        #else
        return nil
        #endif
    }

    // MARK: The decision

    /// Why nothing is stored, in the order the decision checks. The words are for the person at the field.
    public enum Refusal: String, Codable, Equatable, Sendable, CaseIterable {
        case notOwnScreen
        case notOwnPage
        case unknownDestination
        case needsAllowance
        case rateCap

        /// The log's word: never a destination's id or name, a project or a value.
        public var word: String {
            switch self {
            case .notOwnScreen: "not own screen"
            case .notOwnPage: "not own page"
            case .unknownDestination: "unknown destination"
            case .needsAllowance: "needs allowance"
            case .rateCap: "rate cap"
            }
        }

        public var message: String {
            switch self {
            case .notOwnScreen:
                "A secret is taken only from the owner's own screens: the pane in Varnick, their phone or a paired Mac. Nothing was stored."
            case .notOwnPage:
                "A secret is taken only from the field's own page: the app passes that request's Origin header as --origin, exactly as it received it. If this pane was open before Varnick's update, close it and open the app again. Nothing was stored."
            case .unknownDestination:
                "Varnick knows no destination by this name: it is not in your list, not in this project's, and not a Keychain name. Nothing was stored."
            case .needsAllowance:
                "This destination comes with the project, so it takes nothing until you allow it: Varnick's Settings, Apps, Secret destinations, on the Mac that runs this session. Nothing was stored."
            case .rateCap:
                "Too many tries: at most \(AppSecret.perMinute) a minute. Nothing was stored; wait a little."
            }
        }
    }

    /// What is refused before any list is read, or nil: a request from anywhere but the user's door, and a store whose page is not the app's own
    /// (`AppMessage.isOwnPage`): a website open in a browser pane can post to an app's server. `describe` is a frame's load, which carries no `Origin`, and stores
    /// nothing, so the page is asked of a store alone.
    public static func doorRefusal(guestFlag: Bool, holder: AppMessage.Holder, step: Request.Step, origin: String?, appPort: Int?) -> Refusal? {
        if guestFlag || !AppMessage.isUsersDoor(holder) { return .notOwnScreen }
        if step != .describe, !AppMessage.isOwnPage(origin: origin, appPort: appPort) { return .notOwnPage }
        return nil
    }

    /// The first refusal, or nil for a go. The door first, and a guest is told nothing else: not whether a destination exists. Then the destination, the
    /// allowance of a project's, and the rate. The app can lower a request to a guest's (`guestFlag`), never raise it.
    public static func decide(guestFlag: Bool, holder: AppMessage.Holder, destination: Destination?, allowed: Bool, rateAllowed: Bool) -> Refusal? {
        if guestFlag || !AppMessage.isUsersDoor(holder) { return .notOwnScreen }
        guard let destination else { return .unknownDestination }
        if destination.layer == .project, !allowed { return .needsAllowance }
        if !rateAllowed { return .rateCap }
        return nil
    }

    /// At most `perMinute` gos a rolling minute from one app pane. No wait may come between `canStore` and `record`.
    public struct Rate: Sendable {
        private var times: [Date] = []

        public init() {}

        public func canStore(at now: Date) -> Bool {
            times.filter { now.timeIntervalSince($0) < 60 }.count < AppSecret.perMinute
        }

        public mutating func record(at now: Date) {
            times.removeAll { now.timeIntervalSince($0) >= 60 }
            times.append(now)
        }
    }

    // MARK: The value

    /// Why a value is not one: the words are for the person at the field.
    public enum ValueRefusal: String, Error, Equatable, Sendable, CaseIterable {
        case empty
        case tooLong
        case notOneLine
        case notText

        public var message: String {
            switch self {
            case .empty: "Nothing was typed. Nothing was stored."
            case .tooLong: "That is longer than \(AppSecret.longestValue) bytes, too long for a secret field. Nothing was stored."
            case .notOneLine: "A secret field takes one line. Nothing was stored."
            case .notText: "That is not text. Nothing was stored."
            }
        }
    }

    /// The value as text, or why it is not a value: UTF-8, one line, not empty, `longestValue` bytes at most. Nothing is trimmed: the value is stored as typed.
    public static func value(from data: Data) -> Result<String, ValueRefusal> {
        if data.isEmpty { return .failure(.empty) }
        if data.count > longestValue { return .failure(.tooLong) }
        guard let text = String(data: data, encoding: .utf8) else { return .failure(.notText) }
        if text.unicodeScalars.contains(where: { $0.value == 0x0a || $0.value == 0x0d || $0.value == 0 }) { return .failure(.notOneLine) }
        return .success(text)
    }

    // MARK: The words

    /// What the session is told once a store was tried: the destination's name, the name the page asked by, and stored or refused. Never the value, its length, a
    /// hash of it, or the destination's own line, which a destination could use to pass the value on.
    public static func sessionLine(name: String, id: String, stored: Bool) -> String {
        let what = "Secret \"\(name)\" (\(id))"
        return stored
            ? "\(what): stored. The user typed it into Varnick's secret field; its value went to the destination only and is not in this conversation."
            : "\(what): refused by the destination. The page shows the user why; the value is not in this conversation."
    }

    /// The one line the person at the field is shown, from what a destination's command printed: the last line of its output (of its errors when it failed and
    /// said something there), with the value cut out wherever it stands, control characters gone and 200 characters at most.
    public static func line(status: Int32, output: String, errors: String, value: String) -> String {
        func last(_ text: String) -> String {
            text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
        }
        var line = status == 0 ? last(output) : (last(errors).isEmpty ? last(output) : last(errors))
        if !value.isEmpty { line = line.replacingOccurrences(of: value, with: "[hidden]") }
        line = String(String.UnicodeScalarView(line.unicodeScalars.map { $0.value < 0x20 || $0.value == 0x7f ? " " : $0 }))
        if line.count > 200 { line = String(line.prefix(200)) }
        if line.isEmpty { line = status == 0 ? "Stored." : "The destination's command stopped with status \(status). Nothing may have been stored." }
        return line
    }

    // MARK: Storing

    /// What a store came to: whether the destination took the value, and the line for the person at the field.
    public struct Outcome: Equatable, Sendable {
        public var stored: Bool
        public var line: String

        public init(stored: Bool, line: String) {
            self.stored = stored
            self.line = line
        }
    }

    /// Runs a listed destination's command with the value as one line on its standard input, by `/bin/sh -c` in `directory`. The value is in no argument and
    /// no environment variable. Status 0 is stored; anything else, or a command that runs past `timeout`, is not.
    public static func run(command: String, directory: String, value: String, environment: [String: String]? = nil, timeout: TimeInterval = commandTimeout) -> Outcome {
        let result = launch("/bin/sh", ["-c", command], input: value + "\n", directory: directory, environment: environment, timeout: timeout)
        guard let result else { return Outcome(stored: false, line: "The destination's command could not be run. Nothing was stored.") }
        if result.timedOut { return Outcome(stored: false, line: "The destination's command ran past \(Int(timeout)) seconds and was ended. Nothing may have been stored.") }
        return Outcome(stored: result.status == 0, line: line(status: result.status, output: result.output, errors: result.errors, value: value))
    }

    /// Stores the value as a generic password in the login keychain, service `keychainService`, account `name`, taking the place of one already there. The
    /// item trusts no application, so macOS asks the user before any program reads it back, `security` and Varnick included: by default the program that makes
    /// an item may read it with no question, which here would be every session's `security find-generic-password`.
    ///
    /// It is made in this process (`SecItemAdd`), so the value is handed over whole, as bytes, and is in no argument and no other program's input; the status
    /// says whether the keychain took all of it. Nothing already there is touched until the new item exists: the new one is made aside
    /// (`keychainIncomingService`), the old one is moved aside (`keychainPreviousService`), the new one is given its name, and only then is the old one
    /// deleted. A step that fails puts back what it moved and says so only when that worked: when the old one could not be put back, the line names where it
    /// is kept. A locked keychain is refused and never asked to unlock: nothing here waits for a person.
    ///
    /// One store of a name runs at a time on this Mac, whichever process asks (a lock file for the name, `keychainLockPath`), and each begins by mending what
    /// an earlier one that was ended between two steps left (`mendKeychain`).
    public static func storeInKeychain(name: String, value: String) -> Outcome {
        keychainStore(name: name, value: value, keychainFile: nil, readableByThisProgram: false, lockWait: keychainLockWait, betweenSteps: nil)
    }

    /// The same store into a keychain file, for `make check-secrets` alone, which works in a throwaway file it makes and deletes. `readableByThisProgram`
    /// makes an item this very program may read back with no question, so the check can compare what was stored with what was given; it exists only here,
    /// where a file is named, and never for the login keychain. `betweenSteps` is called after step 1, 2 and 3 of a replace, where the check does what
    /// another writer or a crash would, and `lockWait` is how long the store waits for another of the same name.
    public static func storeInKeychain(name: String, value: String, file: String, readableByThisProgram: Bool = false, lockWait: TimeInterval = keychainLockWait,
                                       betweenSteps: ((Int) -> Void)? = nil) -> Outcome {
        keychainStore(name: name, value: value, keychainFile: file, readableByThisProgram: readableByThisProgram, lockWait: lockWait, betweenSteps: betweenSteps)
    }

    /// How long a store waits for another store of the same name to end before it gives up.
    public static let keychainLockWait: TimeInterval = 10

    /// What `mendKeychain` did with the items an ended store left aside.
    public struct Mended: Equatable, Sendable {
        /// An item moved aside to be replaced was given its name back: nothing was under the name.
        public var putBack = false
        /// Items deleted: new ones that never took the name, and old ones whose replacement did.
        public var deleted = 0
        /// Whether everything that had to be done was done.
        public var whole = true

        public init(putBack: Bool = false, deleted: Int = 0, whole: Bool = true) {
            self.putBack = putBack
            self.deleted = deleted
            self.whole = whole
        }
    }

    /// The lock file for one name: in the keychain file's folder for a check, else in this user's own temporary folder, which is one folder for every
    /// process of the user. It is empty and only ever locked.
    public static func keychainLockPath(name: String, file: String? = nil) -> String {
        if let file { return file + "." + name + ".lock" }
        #if canImport(Darwin)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let folder = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0 ? String(cString: buffer) : NSTemporaryDirectory()
        #else
        let folder = NSTemporaryDirectory()
        #endif
        return (folder.hasSuffix("/") ? folder : folder + "/") + "varnick-secret." + name + ".lock"
    }

    /// Mends what a store of `name` that was ended between two steps left in a keychain file (the check's way in; a store does the same before its first
    /// step). An item moved aside to be replaced is given its name back when nothing is under the name (the newest, when there are several); any other is
    /// deleted, as is every new item that never took the name. No value is read, printed or logged: items are told apart by their names and dates alone.
    public static func mendKeychain(name: String, file: String, lockWait: TimeInterval = keychainLockWait) -> Mended? {
        #if os(macOS)
        guard isName(name) else { return nil }
        var asked: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&asked)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(asked.boolValue) }
        var found: SecKeychain?
        var state: SecKeychainStatus = 0
        guard SecKeychainOpen(file, &found) == errSecSuccess, let keychain = found, SecKeychainGetStatus(keychain, &state) == errSecSuccess,
              state & kSecUnlockStateStatus != 0, state & kSecWritePermStatus != 0, let lock = KeychainLock(path: keychainLockPath(name: name, file: file), wait: lockWait) else { return nil }
        defer { lock.release() }
        return KeychainItems(keychain: keychain, file: file, name: name).mend()
        #else
        return nil
        #endif
    }

    #if os(macOS)
    /// One name's lock, held from before a store's first look to after its last step: `flock` on the name's lock file, which two processes, and two threads
    /// of one, cannot both hold. Nil when it could not be had within `wait`.
    private final class KeychainLock {
        private let descriptor: Int32

        init?(path: String, wait: TimeInterval) {
            descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { return nil }
            let until = Date().addingTimeInterval(wait)
            while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
                guard Date() < until else {
                    close(descriptor)
                    return nil
                }
                usleep(20_000)
            }
        }

        func release() {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
    }

    /// The items of one name in one keychain: the one under the name, and the ones a store keeps aside while it replaces it, whose accounts are the name, a
    /// dot and a UUID. Everything here goes by attributes, which need no question; no item's data is ever read.
    private struct KeychainItems {
        let keychain: SecKeychain
        /// The keychain's file when it is not the login keychain (a check's).
        let file: String?
        let name: String

        func item(_ service: String, _ account: String) -> [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecMatchSearchList: [keychain] as CFArray, kSecAttrService: service, kSecAttrAccount: account]
        }

        var place: [CFString: Any] { item(keychainService, name) }

        func exists(_ query: [CFString: Any]) -> Bool {
            var asking = query
            asking[kSecReturnAttributes] = true
            asking[kSecMatchLimit] = kSecMatchLimitOne
            var out: CFTypeRef?
            return SecItemCopyMatching(asking as CFDictionary, &out) == errSecSuccess
        }

        func move(_ from: [CFString: Any], service: String, account: String) -> OSStatus {
            SecItemUpdate(from as CFDictionary, [kSecAttrService: service, kSecAttrAccount: account] as CFDictionary)
        }

        /// Deletes one item kept aside, and says whether it is gone. An item this program made trusts nobody and anything may delete it. One whose list of
        /// readers was changed since (the user answered Always Allow to `security`), or that `security` made, is the listed program's to delete and not
        /// this one's (measured: status -25244 with no question allowed), so `security` is asked to, by the item's names alone.
        func remove(_ service: String, _ account: String) -> Bool {
            let query = item(service, account)
            if SecItemDelete(query as CFDictionary) == errSecSuccess { return true }
            _ = AppSecret.launch("/usr/bin/security", ["delete-generic-password", "-s", service, "-a", account] + (file.map { [$0] } ?? []), input: "", directory: nil,
                                 environment: nil, timeout: 10)
            return !exists(query)
        }

        /// The accounts kept aside for this name under a service, newest first by when each was last moved. `a.b.<uuid>` is `a.b`'s, never `a`'s.
        func aside(_ service: String) -> [String] {
            let all: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecMatchSearchList: [keychain] as CFArray, kSecAttrService: service,
                                        kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll]
            var out: CFTypeRef?
            guard SecItemCopyMatching(all as CFDictionary, &out) == errSecSuccess, let found = out as? [[String: Any]] else { return [] }
            let mine = found.compactMap { attributes -> (account: String, moved: Date)? in
                guard let account = attributes[kSecAttrAccount as String] as? String, account.count == name.count + 37, account.hasPrefix(name + "."),
                      UUID(uuidString: String(account.suffix(36))) != nil else { return nil }
                return (account, attributes[kSecAttrModificationDate as String] as? Date ?? .distantPast)
            }
            return mine.sorted { $0.moved > $1.moved }.map(\.account)
        }

        /// What an ended store left, put right. Called with the name's lock held, so nothing here is another store's work in progress.
        func mend() -> Mended {
            var mended = Mended()
            for account in aside(keychainIncomingService) {
                if remove(keychainIncomingService, account) { mended.deleted += 1 } else { mended.whole = false }
            }
            for account in aside(keychainPreviousService) {
                let kept = item(keychainPreviousService, account)
                if !exists(place), !mended.putBack {
                    if move(kept, service: keychainService, account: name) == errSecSuccess { mended.putBack = true } else { mended.whole = false }
                } else if remove(keychainPreviousService, account) {
                    mended.deleted += 1
                } else {
                    mended.whole = false
                }
            }
            return mended
        }
    }
    #endif

    private static func keychainStore(name: String, value: String, keychainFile: String?, readableByThisProgram: Bool, lockWait: TimeInterval, betweenSteps: ((Int) -> Void)?) -> Outcome {
        #if os(macOS)
        let untouched = "Nothing was stored, and what was there before is as it was."
        guard isName(name) else { return Outcome(stored: false, line: "That is not a Keychain name. Nothing was stored.") }
        // The command checks the value before it asks for the go; here again, since this is the last thing between a value and the keychain.
        if case .failure(let why) = AppSecret.value(from: Data(value.utf8)) { return Outcome(stored: false, line: why.message) }

        // No question is ever put to the user from here: an add, a move and a delete need none in an unlocked keychain, and a locked one is refused.
        var asked: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&asked)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(asked.boolValue) }

        var found: SecKeychain?
        let opened = keychainFile.map { SecKeychainOpen($0, &found) } ?? SecKeychainCopyDefault(&found)
        var state: SecKeychainStatus = 0
        guard opened == errSecSuccess, let keychain = found, SecKeychainGetStatus(keychain, &state) == errSecSuccess else {
            return Outcome(stored: false, line: "The keychain could not be opened. \(untouched)")
        }
        guard state & kSecUnlockStateStatus != 0, state & kSecWritePermStatus != 0 else {
            return Outcome(stored: false, line: "Your keychain is locked: unlock it on the Mac and try again. \(untouched)")
        }

        // An empty list of trusted applications: nobody reads the item without the user's answer. A nil list would trust this program.
        var trusted: [SecTrustedApplication] = []
        if readableByThisProgram, keychainFile != nil {
            var this: SecTrustedApplication?
            guard SecTrustedApplicationCreateFromPath(nil, &this) == errSecSuccess, let this else { return Outcome(stored: false, line: "The keychain did not take it. \(untouched)") }
            trusted = [this]
        }
        var made: SecAccess?
        guard SecAccessCreate("Varnick secret: \(name)" as CFString, trusted as CFArray, &made) == errSecSuccess, let access = made else {
            return Outcome(stored: false, line: "The keychain did not take it. \(untouched)")
        }

        // One store of a name at a time, from here to the end: two panes storing the same name can't move each other's items.
        guard let lock = KeychainLock(path: keychainLockPath(name: name, file: keychainFile), wait: lockWait) else {
            return Outcome(stored: false, line: "Another store under this name is still running. \(untouched) Try again in a moment.")
        }
        defer { lock.release() }
        let items = KeychainItems(keychain: keychain, file: keychainFile, name: name)
        // What a store that was ended between two steps left: an old item with no name gets it back before anything else is done.
        _ = items.mend()

        let aside = name + "." + UUID().uuidString.lowercased()
        let incoming = items.item(keychainIncomingService, aside), previous = items.item(keychainPreviousService, aside)
        func dropIncoming() { _ = items.remove(keychainIncomingService, aside) }

        // 1. The new item, whole, aside. Nothing that was there has been touched yet.
        let added = SecItemAdd([kSecClass: kSecClassGenericPassword, kSecUseKeychain: keychain, kSecAttrService: keychainIncomingService, kSecAttrAccount: aside,
                                kSecAttrLabel: "Varnick secret: \(name)", kSecAttrComment: "Stored by Varnick from a secret field.",
                                kSecValueData: Data(value.utf8), kSecAttrAccess: access] as CFDictionary, nil)
        guard added == errSecSuccess else { return Outcome(stored: false, line: "The keychain did not take it (status \(added)). \(untouched)") }
        betweenSteps?(1)
        // 2. The one already there steps aside, if there is one now.
        let moved = items.exists(items.place) ? items.move(items.place, service: keychainPreviousService, account: aside) : errSecItemNotFound
        guard moved == errSecSuccess || moved == errSecItemNotFound else {
            dropIncoming()
            return Outcome(stored: false, line: "The keychain did not let the one already there be replaced (status \(moved)). \(untouched)")
        }
        betweenSteps?(2)
        // 3. The new one takes the name, which is looked at again first: something that does not keep to the lock may have taken it since step 2.
        let named = items.exists(items.place) ? errSecDuplicateItem : items.move(incoming, service: keychainService, account: name)
        guard named == errSecSuccess else {
            dropIncoming()
            guard moved == errSecSuccess else { return Outcome(stored: false, line: "The keychain did not take it (status \(named)). \(untouched)") }
            // The old one goes back under its name, and the line says it is as it was only when it is.
            let back = items.exists(items.place) ? errSecDuplicateItem : items.move(previous, service: keychainService, account: name)
            guard back == errSecSuccess else {
                return Outcome(stored: false, line: "The keychain did not take it (status \(named)). Nothing new was stored. What was there before could not be put back under its name (status \(back)): "
                    + "it is kept in your keychain as \"\(aside)\" under \(keychainPreviousService). The next store under this name puts it back if the name is free, and deletes it if not.")
            }
            return Outcome(stored: false, line: "The keychain did not take it (status \(named)). \(untouched)")
        }
        betweenSteps?(3)
        // 4. Only now does the old one go.
        let stored = "Stored in your login keychain as \"\(name)\". macOS asks you before anything reads it back."
        if moved == errSecSuccess, !items.remove(keychainPreviousService, aside) {
            return Outcome(stored: true, line: stored + " The one it replaced could not be deleted: it is kept as \"\(aside)\" under \(keychainPreviousService), and can be deleted in Keychain Access.")
        }
        return Outcome(stored: true, line: stored)
        #else
        return Outcome(stored: false, line: "The Keychain is a Mac's. Nothing was stored.")
        #endif
    }

    /// How a session reads a Keychain item back, which macOS asks the user about: the command the skill gives, here so the check runs the same words.
    public static func readBackArguments(name: String, keychain: String? = nil) -> [String] {
        ["find-generic-password", "-s", keychainService, "-a", name, "-w"] + (keychain.map { [$0] } ?? [])
    }

    private struct Launched {
        var status: Int32
        var output: String
        var errors: String
        var timedOut: Bool
    }

    /// One program with text on its standard input, its output and errors read whole (a megabyte of each at most is kept), ended when it runs past `timeout`.
    /// Nil when it could not be started.
    private static func launch(_ executable: String, _ arguments: [String], input: String, directory: String?, environment: [String: String]?, timeout: TimeInterval) -> Launched? {
        // A program that ends without reading its input must not end this one with it.
        signal(SIGPIPE, SIG_IGN)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        if let environment { process.environment = environment }
        let stdin = Descriptors.pipe(), stdout = Descriptors.pipe(), stderr = Descriptors.pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        do { try process.run() } catch { return nil }

        let kept = 1024 * 1024
        let reads = DispatchGroup()
        let lock = NSLock()
        var output = Data(), errors = Data()
        for (pipe, isOutput) in [(stdout, true), (stderr, false)] {
            reads.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock()
                if isOutput { output = data.prefix(kept) } else { errors = data.prefix(kept) }
                lock.unlock()
                reads.leave()
            }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
        }
        let ended = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            process.waitUntilExit()
            ended.signal()
        }
        var timedOut = false
        if ended.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if ended.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                ended.wait()
            }
        }
        // What the program started may still hold its pipes open: wait a little for the rest, then go on with what came.
        _ = reads.wait(timeout: .now() + (timedOut ? 1 : 5))
        lock.lock()
        defer { lock.unlock() }
        return Launched(status: process.terminationStatus, output: String(decoding: output, as: UTF8.self), errors: String(decoding: errors, as: UTF8.self), timedOut: timedOut)
    }
}
