import Foundation

// App messages (ADR 0049): what a custom app's server and the running Varnick say to each other, and the command between them, with no Varnick in it, so
// `make check-messages` runs the command against stand-ins for Varnick and for older builds of it.

extension AppMessage {
    /// One request line on the user-only socket. It has no `op`, like a screen, panel or automation request, so the peer relay refuses it and no paired Mac
    /// or device can send one; its own `appMessage` key is how the app tells it from the others.
    public struct Request: Codable, Equatable, Sendable {
        public var appMessage: Int
        /// The app's own pane, from its environment.
        public var pane: String
        public var text: String
        /// The client port of the connection the text came in on, as the app's server saw it. Optional: none, or a connection nobody can be found to hold, is a guest's note.
        public var port: Int?
        /// The address that connection came from, as the app's server saw it (`127.0.0.1`, `::1`): the near end of the connection is looked for by its family too, so a
        /// connection to the app's port over IPv6 is never taken for one over IPv4. Without it the connection is not looked for.
        public var address: String?
        /// The app says the text is a guest's. It can lower a message, never raise it.
        public var guest: Bool?
        /// The `Origin` header of the page's request, exactly as the app's server received it (`--origin`). Without the app's own, the text is never the user's word.
        public var origin: String?
        /// The pane id of the session the text is for (`--to`); nil for the session the app was split from.
        public var to: String?

        /// The version of a request for the session the app was split from.
        public static let version = 1
        /// The version of a request that names its session. A number of its own, so a Varnick that doesn't know `to` refuses the request instead of dropping the
        /// field and sending to the session the app was split from.
        public static let namedVersion = 2

        public init(pane: String, text: String, port: Int? = nil, address: String? = nil, guest: Bool? = nil, to: String? = nil, origin: String? = nil) {
            appMessage = to == nil ? Self.version : Self.namedVersion
            self.pane = pane
            self.text = text
            self.port = port
            self.address = address
            self.guest = guest
            self.to = to
            self.origin = origin
        }
    }

    /// Just the version of a request, read before the rest.
    public struct RequestHead: Decodable {
        public var appMessage: Int?
    }

    /// Why a request line wasn't taken.
    public enum Unread: Error, Equatable, Sendable {
        /// From another launch's command.
        case versionDiffers
        case unreadable
    }

    /// A request line as the running Varnick reads it. The version and `to` must agree, so a name is never dropped.
    public static func read(_ line: String) -> Result<Request, Unread> {
        guard let head = PeerJSON.decode(RequestHead.self, from: line) else { return .failure(.unreadable) }
        guard head.appMessage == Request.version || head.appMessage == Request.namedVersion else { return .failure(.versionDiffers) }
        guard let request = PeerJSON.decode(Request.self, from: line), (request.to != nil) == (request.appMessage == Request.namedVersion),
              request.to.map({ UUID(uuidString: $0) != nil }) ?? true else { return .failure(.unreadable) }
        return .success(request)
    }

    /// The running Varnick's one line back.
    public struct Reply: Codable, Equatable, Sendable {
        public var text: String
        public var isError: Bool

        public init(text: String, isError: Bool) {
            self.text = text
            self.isError = isError
        }
    }

    // MARK: The command

    /// How long the command waits for the running Varnick: delivery waits up to `SessionMessage.turnWait` for a waiting session's turn to start.
    public static let commandTimeout: TimeInterval = 15
    /// What a Varnick says to a request version it doesn't know. An older one answers a named send with these words (they are its own, so they must not change).
    public static let versionDiffersMessage = "This app's command is from another launch of Varnick: run the app again from its pane. Nothing was sent."
    /// What the command says in their place for a named send.
    public static let olderVarnickMessage = "The Varnick that is running can't send to a named session: restart Varnick, then send again. Nothing was sent."
    /// What `script` asks a command before it hands it a `--to`.
    public static let probeArgument = "--knows-to"

    /// `$VARNICK_APP_MESSAGE --app-message [--to <pane id>] [--port <n> --address <a>] [--origin <value>] [--guest]`: the call an app's server has. The text is on standard input, the
    /// app's own pane id is `VARNICK_PANE_ID`. One line on standard output; exit 0 when the text was sent, 1 when it was refused, 2 when Varnick isn't answering.
    /// It runs on the machine the app runs on, which is the tab's host, so nothing crosses machines.
    public static func command(arguments: [String], environment: [String: String], input: () -> Data, ask: (String) -> String?, isAnswering: () -> Bool,
                               write: (String) -> Void) -> Int32 {
        let id = environment["VARNICK_PANE_ID"] ?? ""
        // The probe, asked with no pane id: an older command refuses that before it does anything else, so asking one sends nothing.
        if id.isEmpty, arguments.contains(probeArgument) { return 0 }
        guard let pane = UUID(uuidString: id) else {
            write("VARNICK_PANE_ID isn't set: this is for a custom app's server that Varnick started. Nothing was sent.")
            return 1
        }
        var port: Int?
        if let at = arguments.firstIndex(of: "--port") {
            guard at + 1 < arguments.count, let given = Int(arguments[at + 1]), (1...65535).contains(given) else {
                write("--port needs the client port of the connection, as the app's server saw it. Nothing was sent.")
                return 1
            }
            port = given
        }
        var address: String?
        if let at = arguments.firstIndex(of: "--address") {
            guard at + 1 < arguments.count else {
                write("--address needs the address the connection came from, as the app's server saw it. Nothing was sent.")
                return 1
            }
            address = arguments[at + 1]
        }
        guard (port == nil) == (address == nil) else {
            write("--port and --address go together: the connection is its port and the address it came from. Nothing was sent.")
            return 1
        }
        var origin: String?
        if let at = arguments.firstIndex(of: "--origin") {
            guard at + 1 < arguments.count else {
                write("--origin needs the Origin header of the page's request, as the app's server received it, empty when there was none. Nothing was sent.")
                return 1
            }
            origin = arguments[at + 1]
        }
        let guest = arguments.contains("--guest")
        var to: String?
        // A `--to` that isn't read is refused, never passed over: passed over, the text would go to the session beside the app.
        if arguments.contains("--to") || arguments.contains(where: { $0.hasPrefix("--to=") }) {
            guard let at = arguments.firstIndex(of: "--to"), at + 1 < arguments.count, let given = UUID(uuidString: arguments[at + 1]) else {
                write("--to needs the pane id of a session as the next argument, as that session's VARNICK_PANE_ID holds it. Nothing was sent.")
                return 1
            }
            to = given.uuidString.lowercased()
            if guest {
                write(Refusal.guestNamed.message)
                return 1
            }
            if port == nil {
                write(Refusal.noConnection.message)
                return 1
            }
        }
        let text = String(decoding: input(), as: UTF8.self)
        let request = Request(pane: pane.uuidString.lowercased(), text: text, port: port, address: address, guest: guest ? true : nil, to: to, origin: origin)
        guard let answer = ask(PeerJSON.line(request)) else {
            write(isAnswering() ? "Varnick didn't answer within \(Int(commandTimeout)) seconds. Check whether the session has it before sending again."
                                : "Varnick isn't running. Nothing was sent.")
            return 2
        }
        guard let reply = PeerJSON.decode(Reply.self, from: answer) else {
            write("Varnick's answer wasn't readable.")
            return 2
        }
        let line = to != nil && reply.isError && reply.text == versionDiffersMessage ? olderVarnickMessage : reply.text
        write(line.replacingOccurrences(of: "\n", with: " "))
        return reply.isError ? 1 : 0
    }

    /// At most one byte over the longest text: the rest is never read, and Varnick refuses the text as too long.
    public static func readInput() -> Data {
        var data = Data()
        while data.count <= longestText {
            let chunk = FileHandle.standardInput.readData(ofLength: longestText + 1 - data.count)
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        return data
    }

    // MARK: What an app's server is given

    public static let scriptName = "varnick-app-message"
    /// What the script says when the command it would run doesn't know `--to`.
    public static let cannotNameMessage = "The Varnick on this Mac can't send to a named session. Close this app's pane and open the app again. Nothing was sent."

    /// What `VARNICK_APP_MESSAGE` names: a script over the command. A `--to` is handed on only to a command that answers the probe, since an older one would pass
    /// over it and send to the session beside the app. It is for a Varnick rolled back under an app's server, which keeps its environment across restarts: an older
    /// build never writes the script, so it stays, and it asks whichever build the command is now.
    public static func script(command: String) -> String {
        let quoted = "'" + command.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        return """
        #!/bin/sh
        # Written by Varnick: what an app's VARNICK_APP_MESSAGE runs (ADR 0049, amendment of 2026-12-23).
        for argument in "$@"; do
          case "$argument" in
            --to|--to=*)
              if ! VARNICK_PANE_ID= \(quoted) --app-message \(probeArgument) </dev/null >/dev/null 2>&1; then
                echo "\(cannotNameMessage)"
                exit 1
              fi
              break ;;
          esac
        done
        exec \(quoted) "$@"

        """
    }

    /// Writes the script into the support folder, for the user alone to run. Nil when it can't be written.
    public static func writeScript(command: String) -> String? {
        let url = SupportFolder.url.appendingPathComponent(scriptName)
        do { try OwnerOnlyFile.replace(url, with: Data(script(command: command).utf8), mode: 0o700) } catch { return nil }
        return url.path
    }

    /// The variables an app's server is started with for this call. `VARNICK_APP_MESSAGE_TO` is set only when both the command and this Varnick know `--to`: this
    /// Varnick runs this code, and the command is its own binary (`ownBinary`), reached through the script.
    public static func environment(command: String, ownBinary: String?) -> [String] {
        guard let script = writeScript(command: command) else { return ["VARNICK_APP_MESSAGE=\(command)"] }
        func resolved(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
        var found = ["VARNICK_APP_MESSAGE=\(script)"]
        if let ownBinary, resolved(command) == resolved(ownBinary) { found.append("VARNICK_APP_MESSAGE_TO=1") }
        return found
    }
}
