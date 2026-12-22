import Foundation

/// What a custom app's page may bring up (ADR 0062): the session of a pane it names, when the user clicks for it in the app's pane on this Mac. The rules and the page's
/// words, with no Varnick: checked by `make check-messages`. The running Varnick's half is `AppShowAccess`.
public enum AppShow {
    /// One request line on the user-only socket. It has no `op`, so the peer relay refuses it and no paired Mac or device can send one; its own `appShow` key is how
    /// Varnick tells it from the others.
    public struct Request: Codable, Equatable, Sendable {
        public static let version = 1
        public var appShow: Int
        /// The app's own pane, from its environment.
        public var pane: String
        /// The Claude pane to bring up: what that pane's own `VARNICK_PANE_ID` says.
        public var session: String
        /// The connection the click's request came in on, as the app's server saw it.
        public var port: Int
        public var address: String

        public init(pane: String, session: String, port: Int, address: String) {
            appShow = Self.version
            self.pane = pane
            self.session = session
            self.port = port
            self.address = address
        }
    }

    /// Just the version of a request, read before the rest.
    public struct RequestHead: Decodable {
        public var appShow: Int?
    }

    /// Varnick's answer: the page's one line, and whether it was refused.
    public struct Reply: Codable, Equatable, Sendable {
        public var text: String
        public var isError: Bool

        public init(text: String, isError: Bool) {
            self.text = text
            self.isError = isError
        }
    }

    /// Why nothing was brought up. The words are the page's to show.
    public enum Refusal: String, Equatable, Sendable, CaseIterable {
        case elsewhere
        case notOwnScreen
        case tooMany
        case unknownSession

        public var message: String {
            switch self {
            case .elsewhere: "This opens the session on the Mac the app runs on, so it works only from there."
            case .notOwnScreen: "Only a click in the app's own pane can open a session."
            case .tooMany: "Too many sessions were opened in the last minute. Try again shortly."
            case .unknownSession: "Varnick no longer has that session."
            }
        }
    }

    /// The decision, in its order: the door, then the rate. Only the pane on this Mac passes: the port proxy's devices are the user too, but the tab would come up on a
    /// screen they are not at.
    public static func decide(holder: AppMessage.Holder, rateAllowed: Bool) -> Refusal? {
        switch holder {
        case .engine: rateAllowed ? nil : .tooMany
        case .phonePageServer: .elsewhere
        case .other, .nothingFound, .noConnection: .notOwnScreen
        }
    }

    /// The command between an app's server and Varnick, `--app-show --session <pane id> --port <n> --address <a>`: one line for the page, exit 0 when the session was
    /// brought up, 1 when it was refused, 2 when Varnick isn't answering.
    public static func command(arguments: [String], environment: [String: String], ask: (String) -> String?, isAnswering: () -> Bool, write: (String) -> Void) -> Int32 {
        func value(_ flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        }
        guard let pane = environment["VARNICK_PANE_ID"].flatMap(UUID.init(uuidString:)) else {
            write("VARNICK_PANE_ID isn't set: this is for a custom app's server that Varnick started. Nothing was opened.")
            return 1
        }
        guard let session = value("--session").flatMap(UUID.init(uuidString:)) else {
            write("--session needs the pane id of a Claude session. Nothing was opened.")
            return 1
        }
        guard let port = value("--port").flatMap(Int.init), (1...65535).contains(port), let address = value("--address") else {
            write("--port and --address need the connection the click came in on, as the app's server saw it. Nothing was opened.")
            return 1
        }
        let request = Request(pane: pane.uuidString.lowercased(), session: session.uuidString.lowercased(), port: port, address: address)
        guard let answer = ask(PeerJSON.line(request)) else {
            write(isAnswering() ? "Varnick didn't answer in time." : "Varnick isn't running. Nothing was opened.")
            return 2
        }
        guard let reply = PeerJSON.decode(Reply.self, from: answer) else {
            write("Varnick's answer wasn't readable.")
            return 2
        }
        write(reply.text.replacingOccurrences(of: "\n", with: " "))
        return reply.isError ? 1 : 0
    }
}
