import Foundation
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
    /// How long the Keychain may take (a locked keychain asks the user to unlock it, on the Mac's own screen).
    public static let keychainTimeout: TimeInterval = 20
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

    /// A list file's entries. An entry that is not whole (no id that is a name, no name, no command, a field of more than one line or over its length) is left out,
    /// and so is a second entry with an id the list already has; a file that is missing, unreadable or not an array lists nothing. Never an error: a broken list
    /// only means its destinations are unknown.
    public static func listed(from data: Data?) -> [Listed] {
        guard let data, let entries = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        var seen = Set<String>()
        var out: [Listed] = []
        for case let entry as [String: Any] in entries {
            guard let id = entry["id"] as? String, isName(id), !seen.contains(id),
                  let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespaces), isOneLine(name, atMost: 80), !name.isEmpty,
                  let command = entry["command"] as? String, isOneLine(command, atMost: 2000), !command.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let description = ((entry["description"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            guard isOneLine(description, atMost: 300) else { continue }
            seen.insert(id)
            out.append(Listed(id: id, name: name, description: description, command: command))
        }
        return out
    }

    private static func isOneLine(_ text: String, atMost length: Int) -> Bool {
        text.count <= length && !text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7f || $0.value == 0x2028 || $0.value == 0x2029 }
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

    /// What the user allows when they allow a project's destination: the project, the id, and every word of the entry. A change to any of them is another
    /// allowance, so an edited command, or an entry renamed after it was allowed, asks again.
    public struct Allowance: Codable, Equatable, Hashable, Sendable {
        public var project: String
        public var id: String
        public var name: String
        public var description: String
        public var command: String

        public init(project: String, id: String, name: String, description: String, command: String) {
            self.project = project
            self.id = id
            self.name = name
            self.description = description
            self.command = command
        }
    }

    /// The allowance a destination needs, or nil when it needs none (the Keychain, the user's own list).
    public static func allowance(for destination: Destination) -> Allowance? {
        guard destination.layer == .project, let project = destination.directory, let command = destination.command else { return nil }
        return Allowance(project: project, id: destination.id, name: destination.name, description: destination.description, command: command)
    }

    // MARK: The decision

    /// Why nothing is stored, in the order the decision checks. The words are for the person at the field.
    public enum Refusal: String, Codable, Equatable, Sendable, CaseIterable {
        case notOwnScreen
        case unknownDestination
        case needsAllowance
        case rateCap

        /// The log's word: never a destination's id or name, a project or a value.
        public var word: String {
            switch self {
            case .notOwnScreen: "not own screen"
            case .unknownDestination: "unknown destination"
            case .needsAllowance: "needs allowance"
            case .rateCap: "rate cap"
            }
        }

        public var message: String {
            switch self {
            case .notOwnScreen:
                "A secret is taken only from the owner's own screens: the pane in Varnick, their phone or a paired Mac. Nothing was stored."
            case .unknownDestination:
                "Varnick knows no destination by this name: it is not in your list, not in this project's, and not a Keychain name. Nothing was stored."
            case .needsAllowance:
                "This destination comes with the project, so it takes nothing until you allow it: Varnick's Settings, Apps, Secret destinations, on the Mac that runs this session. Nothing was stored."
            case .rateCap:
                "Too many tries: at most \(AppSecret.perMinute) a minute. Nothing was stored; wait a little."
            }
        }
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

    /// Stores the value as a generic password in the login keychain (or `keychain`, a file, for a check), service `keychainService`, account `name`, replacing
    /// one already there. The item trusts no application (`-T ""`), so macOS asks the user before any program reads it back, `security` and Varnick included:
    /// by default the program that makes an item may read it with no question, which here would be every session's `security find-generic-password`. The value
    /// reaches `security` on its standard input, as hexadecimal, never as an argument.
    public static func storeInKeychain(name: String, value: String, keychain: String? = nil, timeout: TimeInterval = keychainTimeout) -> Outcome {
        #if os(macOS)
        guard isName(name) else { return Outcome(stored: false, line: "That is not a Keychain name. Nothing was stored.") }
        if let keychain, keychain.contains(where: { $0 == "\"" || $0 == "\\" || $0.isNewline }) { return Outcome(stored: false, line: "That keychain's path can't be used. Nothing was stored.") }
        let security = "/usr/bin/security"
        let place = keychain.map { [$0] } ?? []
        // The one already there goes first: replacing its data in place would need the item's own leave, which nothing has. Status 44 is "none there".
        _ = launch(security, ["delete-generic-password", "-s", keychainService, "-a", name] + place, input: "", directory: nil, environment: nil, timeout: timeout)
        let hex = value.utf8.map { byte in String(byte, radix: 16).count == 1 ? "0" + String(byte, radix: 16) : String(byte, radix: 16) }.joined()
        let add = "add-generic-password -s \(keychainService) -a \(name) -l \"Varnick secret: \(name)\" -j \"Stored by Varnick from a secret field.\" -T \"\" -X \(hex)"
            + (keychain.map { " \"\($0)\"" } ?? "") + "\n"
        let result = launch(security, ["-i"], input: add, directory: nil, environment: nil, timeout: timeout)
        guard let result, !result.timedOut, result.status == 0 else {
            return Outcome(stored: false, line: "The keychain did not take it (it may be locked: unlock it on the Mac and try again). Nothing was stored.")
        }
        return Outcome(stored: true, line: "Stored in your login keychain as \"\(name)\". macOS asks you before anything reads it back.")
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
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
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
