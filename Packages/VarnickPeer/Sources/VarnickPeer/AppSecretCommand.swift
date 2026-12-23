import Foundation

// App secrets (ADR 0060): what a custom app's server and the running Varnick say to each other, and the command between them, with no Varnick in it, so
// `make check-secrets` runs the command against a stand-in for Varnick. No request ever holds a value: the command reads it from its standard input, asks only
// for the go, and hands it to the destination itself.

extension AppSecret {
    /// One request line on the user-only socket. It has no `op`, like an app's message, so the peer relay refuses it and no paired Mac or device can send one; its
    /// own `appSecret` key is how the app tells it from the others. No field of it ever holds a value.
    public struct Request: Codable, Equatable, Sendable {
        /// The version of this request: a command from another launch is told to run again.
        public var appSecret: Int
        /// The app's own pane, from its environment.
        public var pane: String
        public var step: Step
        /// The destination's name as the page asked for it (`describe`, `begin`).
        public var dest: String?
        /// The client port and address of the connection the page's request came in on, as the app's server saw them: the door is found from them, as for a message.
        public var port: Int?
        public var address: String?
        /// The app says the request is a guest's. It can lower a request, never raise it.
        public var guest: Bool?
        /// The `Origin` header of the request that carried the value, exactly as the app's server received it (`--origin`). A store needs the app's own.
        public var origin: String?
        /// What `begin` gave, back with the outcome (`end`).
        public var ticket: String?
        public var stored: Bool?

        public enum Step: String, Codable, Sendable {
            /// What the destination is, for the field to show: nothing is counted or stored.
            case describe
            /// The go for one store, with where the value goes.
            case begin
            /// How a store that was given the go went, so the session can be told.
            case end
        }

        public static let version = 1

        public init(pane: String, step: Step, dest: String? = nil, port: Int? = nil, address: String? = nil, guest: Bool? = nil, ticket: String? = nil, stored: Bool? = nil,
                    origin: String? = nil) {
            appSecret = Self.version
            self.pane = pane
            self.step = step
            self.dest = dest
            self.port = port
            self.address = address
            self.guest = guest
            self.ticket = ticket
            self.stored = stored
            self.origin = origin
        }
    }

    /// Just the version of a request, read before the rest.
    public struct RequestHead: Decodable {
        public var appSecret: Int?
    }

    /// The answer to one request. `state` is `ready`, a refusal's name or a failure's; `text` is for the person at the field.
    public struct Reply: Codable, Equatable, Sendable {
        public var ok: Bool
        public var state: String
        public var text: String
        /// What the field shows, in Varnick's words or the list's, never the page's.
        public var name: String?
        public var description: String?
        public var layer: Layer?
        /// The project's folder name, for a project's destination.
        public var project: String?
        /// `begin` only: the ticket for `end`, and where the value goes.
        public var ticket: String?
        public var command: String?
        public var directory: String?
        public var keychainName: String?

        public init(ok: Bool, state: String, text: String, name: String? = nil, description: String? = nil, layer: Layer? = nil, project: String? = nil,
                    ticket: String? = nil, command: String? = nil, directory: String? = nil, keychainName: String? = nil) {
            self.ok = ok
            self.state = state
            self.text = text
            self.name = name
            self.description = description
            self.layer = layer
            self.project = project
            self.ticket = ticket
            self.command = command
            self.directory = directory
            self.keychainName = keychainName
        }

        /// A refusal, with what the field may still show of the destination (its name, while it waits for the user's allowance).
        public static func refused(_ refusal: Refusal, _ destination: Destination? = nil) -> Reply {
            Reply(ok: false, state: refusal.rawValue, text: refusal.message, name: destination?.name, description: destination?.description, layer: destination?.layer,
                  project: projectName(of: destination))
        }

        /// A destination a value may go to from this screen.
        public static func ready(_ destination: Destination) -> Reply {
            Reply(ok: true, state: "ready", text: "", name: destination.name, description: destination.description, layer: destination.layer, project: projectName(of: destination))
        }

        private static func projectName(of destination: Destination?) -> String? {
            guard let destination, destination.layer == .project, let directory = destination.directory else { return nil }
            return URL(fileURLWithPath: directory).lastPathComponent
        }
    }

    /// What `--describe` prints: the reply without what only a store needs.
    public struct Shown: Codable, Equatable, Sendable {
        public var ok: Bool
        public var state: String
        public var text: String
        public var name: String?
        public var description: String?
        public var layer: Layer?
        public var project: String?

        public init(ok: Bool, state: String, text: String, name: String? = nil, description: String? = nil, layer: Layer? = nil, project: String? = nil) {
            self.ok = ok
            self.state = state
            self.text = text
            self.name = name
            self.description = description
            self.layer = layer
            self.project = project
        }
    }

    /// What a store prints: stored or not, and the line for the person at the field.
    public struct Printed: Codable, Equatable, Sendable {
        public var stored: Bool
        public var line: String

        public init(stored: Bool, line: String) {
            self.stored = stored
            self.line = line
        }
    }

    /// How long the command waits for the running Varnick: the door's look is a fraction of a second.
    public static let commandWait: TimeInterval = 10

    /// `$VARNICK_APP_SECRET --app-secret --dest <name> [--describe] [--port <n> --address <a>] [--origin <value>] [--guest]`: the call an app's server makes for a secret field. With
    /// `--describe` it prints one line of JSON saying what the destination is (`Shown`). Without, the value is on standard input (`input`): it asks the running
    /// Varnick for the go (`ask`, one request line for one reply line, nil when Varnick doesn't answer), hands the value to the destination from this process
    /// (`store`), so the value is never on the socket or in the app, tells Varnick how it went and prints one line of JSON (`Printed`). Exit 0: ready, or stored;
    /// 1: refused; 2: Varnick isn't answering. The value is checked before Varnick is asked, so only a try that could be stored uses one of the minute's.
    public static func command(arguments: [String], environment: [String: String], input: () -> Data, ask: (String) -> String?, isAnswering: () -> Bool,
                               store: (Reply, String) -> Outcome = AppSecret.store, write: (String) -> Void) -> Int32 {
        let describe = arguments.contains("--describe")
        func refuse(_ text: String, state: String = "refused", status: Int32 = 1) -> Int32 {
            write(describe ? PeerJSON.line(Shown(ok: false, state: state, text: text)) : PeerJSON.line(Printed(stored: false, line: text)))
            return status
        }
        func value(after flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        func unanswered() -> String {
            isAnswering() ? "Varnick didn't answer within \(Int(commandWait)) seconds. Nothing was stored." : "Varnick isn't running. Nothing was stored."
        }
        guard let pane = environment["VARNICK_PANE_ID"].flatMap({ UUID(uuidString: $0) }) else {
            return refuse("VARNICK_PANE_ID isn't set: this is for a custom app's server that Varnick started. Nothing was stored.")
        }
        guard let dest = value(after: "--dest") else { return refuse("--dest needs the destination's name. Nothing was stored.") }
        var port: Int?
        if arguments.contains("--port") {
            guard let given = value(after: "--port").flatMap({ Int($0) }), (1...65535).contains(given) else {
                return refuse("--port needs the client port of the connection, as the app's server saw it. Nothing was stored.")
            }
            port = given
        }
        let address = arguments.contains("--address") ? value(after: "--address") : nil
        guard (port == nil) == (address == nil) else { return refuse("--port and --address go together. Nothing was stored.") }
        let origin = value(after: "--origin")
        guard origin != nil || !arguments.contains("--origin") else {
            return refuse("--origin needs the Origin header of the request, as the app's server received it, empty when there was none. Nothing was stored.")
        }
        var request = Request(pane: pane.uuidString.lowercased(), step: describe ? .describe : .begin, dest: dest, port: port, address: address,
                              guest: arguments.contains("--guest") ? true : nil, origin: origin)

        if describe {
            guard let answer = ask(PeerJSON.line(request)) else { return refuse(unanswered(), state: "unanswered", status: 2) }
            guard let reply = PeerJSON.decode(Reply.self, from: answer) else { return refuse("Varnick's answer wasn't readable. Nothing can be stored.", state: "unanswered", status: 2) }
            write(PeerJSON.line(Shown(ok: reply.ok, state: reply.state, text: reply.text, name: reply.name, description: reply.description, layer: reply.layer, project: reply.project)))
            return reply.ok ? 0 : 1
        }

        let secret: String
        switch AppSecret.value(from: input()) {
        case .success(let text): secret = text
        case .failure(let why): return refuse(why.message)
        }
        guard let answer = ask(PeerJSON.line(request)) else { return refuse(unanswered(), status: 2) }
        guard let reply = PeerJSON.decode(Reply.self, from: answer) else { return refuse("Varnick's answer wasn't readable. Nothing was stored.", status: 2) }
        guard reply.ok, let ticket = reply.ticket else { return refuse(reply.ok ? "Varnick gave no go. Nothing was stored." : reply.text) }
        let outcome = store(reply, secret)
        request.step = .end
        request.ticket = ticket
        request.stored = outcome.stored
        // The session not hearing of it never changes what happened to the value.
        _ = ask(PeerJSON.line(request))
        write(PeerJSON.line(Printed(stored: outcome.stored, line: outcome.line)))
        return outcome.stored ? 0 : 1
    }

    /// Hands the value to the destination Varnick named: the Keychain, or the listed command in its folder.
    public static func store(_ reply: Reply, _ value: String) -> Outcome {
        if reply.layer == .keychain, let name = reply.keychainName { return storeInKeychain(name: name, value: value) }
        if let command = reply.command, let directory = reply.directory { return run(command: command, directory: directory, value: value) }
        return Outcome(stored: false, line: "Varnick named no place for it. Nothing was stored.")
    }

    /// The command's standard input, at most one byte over the longest value: the rest is never read, and the value is refused as too long.
    public static func readInput() -> Data {
        var data = Data()
        while data.count <= longestValue {
            let chunk = FileHandle.standardInput.readData(ofLength: longestValue + 1 - data.count)
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        return data
    }
}
