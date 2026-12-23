import Foundation

/// What a custom app's page may bring up (ADR 0062): the session of a pane it names, when the user clicks for it in the app's pane, on this Mac or on a paired Mac that
/// shows the pane through the port proxy. A click made on a paired Mac brings the session up there and nowhere else. The rules and the page's words, with no Varnick:
/// checked by `make check-messages`. The running Varnick's half is `AppShowAccess`, on the app's Mac and on the viewing one.
public enum AppShow {
    /// One request line on the user-only socket. It has no `op`, so the peer relay refuses it and no paired Mac or device can send one; its own `appShow` key is how
    /// Varnick tells it from the others. What a host sends a paired Mac is another thing (`PeerShowAsk`, the `showSession` op).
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
        case unknownDevice
        case notOwnScreen
        case tooMany
        case unknownSession
        case otherMachine

        public var message: String {
            switch self {
            case .elsewhere: "Sessions open only in Varnick, on the Mac this app runs on or on a paired Mac that has the app open: not from a phone or another browser. Nothing was opened."
            case .unknownDevice: "Varnick couldn't tell which device this click came from. Nothing was opened."
            case .notOwnScreen: "Only a click in the app's own pane can open a session."
            case .tooMany: "Too many sessions were opened in the last minute. Try again shortly."
            case .unknownSession: "Varnick no longer has that session."
            case .otherMachine: "That session runs on another machine, so it can't be opened from here. Nothing was opened."
            }
        }
    }

    // MARK: On the app's Mac

    /// Which device the click's connection came from, when the port proxy carried it: the proxy's own record of the connection, never anything the app or its page says.
    public enum Caller: Equatable, Sendable {
        /// The proxy has no record of the connection (a request that only reads, GET, or a page server that doesn't keep the record), or the tailnet couldn't be read.
        case unrecorded
        /// A phone, another browser, or a node that is none of the paired Macs.
        case notAPairedMac
        /// A paired Mac, by its peer id.
        case mac(String)
    }

    /// Where the session is to come up.
    public enum Route: Equatable, Sendable {
        case here
        /// On the paired Mac the click was made on, which decides for itself (`viewerRefusal`). Never here.
        case onMac(String)
        case refused(Refusal)
    }

    /// The decision, in its order: the door, then the caller, then the rate. The engine is the pane on this Mac. The port proxy carries the user's other devices: a paired Mac
    /// is asked to bring the session up itself, and nothing comes up on this screen, which whoever clicked is not at.
    public static func route(holder: AppMessage.Holder, caller: Caller = .unrecorded, rateAllowed: Bool) -> Route {
        switch holder {
        case .engine: return rateAllowed ? .here : .refused(.tooMany)
        case .phonePageServer:
            switch caller {
            case .unrecorded: return .refused(.unknownDevice)
            case .notAPairedMac: return .refused(.elsewhere)
            case .mac(let id): return rateAllowed ? .onMac(id) : .refused(.tooMany)
            }
        case .other, .nothingFound, .noConnection: return .refused(.notOwnScreen)
        }
    }

    /// The caller behind a recorded tailnet name: the paired Mac whose address names that node. `node` is what the proxy got from `tailscale whois`; nil or an unknown one is
    /// no paired Mac.
    public static func caller(node: String?, peers: [(id: String, address: String)], nodes: [PeerProxyAddress.Node]) -> Caller {
        guard !nodes.isEmpty else { return .unrecorded }
        guard let node = node?.lowercased() else { return .notAPairedMac }
        let found = peers.first { PeerProxyAddress.node(ofPeer: $0.address, in: nodes)?.dnsName == node }
        return found.map { .mac($0.id) } ?? .notAPairedMac
    }

    // MARK: On the paired Mac

    /// What the viewing Mac did.
    public enum Shown: String, Equatable, Sendable, CaseIterable {
        /// A tab open there, or open on the app's Mac, came up.
        case up
        /// A closed tab of the app's Mac was reopened.
        case reopened
        /// The conversation was resumed in a new tab.
        case resumed
    }

    /// Why a viewing Mac brings nothing up, in the order it checks: that it has the asking host's app pane, that the pane is on screen, that the user just clicked in it,
    /// then its own rate. Each is told to the person at the page, which is on that Mac.
    public enum ViewerRefusal: String, Equatable, Sendable, CaseIterable {
        case noAppPane
        case offScreen
        case noClick
        case tooMany

        public var message: String {
            switch self {
            case .noAppPane: "Varnick on this Mac has no tab open with this app. Open its tab here and click again. Nothing was opened."
            case .offScreen: "The app's pane isn't on screen in Varnick on this Mac. Nothing was opened."
            case .noClick: "Varnick on this Mac saw no click in the app's pane just now. Click there again. Nothing was opened."
            case .tooMany: Refusal.tooMany.message
            }
        }
    }

    public static func viewerRefusal(appPaneOpen: Bool, onScreen: Bool, clicked: Bool, rateAllowed: Bool) -> ViewerRefusal? {
        if !appPaneOpen { return .noAppPane }
        if !onScreen { return .offScreen }
        if !clicked { return .noClick }
        return rateAllowed ? nil : .tooMany
    }

    /// The user's own clicks in app panes, which a viewing Mac asks of a host's request: the host cannot move this screen except just after one, and one click moves it once.
    public struct Clicks: Sendable {
        /// How long after a click the host's request may still arrive: the app, the host's Varnick and the way back are all in it.
        public static let window: TimeInterval = 10
        private var last: [UUID: Date] = [:]

        public init() {}

        public mutating func note(_ pane: UUID, at now: Date) {
            last = last.filter { now.timeIntervalSince($0.value) <= Self.window }
            last[pane] = now
        }

        public func has(_ pane: UUID, at now: Date) -> Bool {
            last[pane].map { let age = now.timeIntervalSince($0); return age >= 0 && age <= Self.window } ?? false
        }

        public mutating func use(_ pane: UUID) {
            last[pane] = nil
        }
    }

    // MARK: The way there and back

    /// How long a viewing Mac takes to bring a session up before it says it has not yet; its host waits longer for the answer, and the app's command longer still.
    public static let viewerWait: TimeInterval = 15
    public static let relayWait: TimeInterval = 20
    public static let askWait: TimeInterval = 25
    public static let commandWait: TimeInterval = 40

    /// The page's line for what a viewing Mac answered: success only for a reply that says what it did.
    public static func answer(of reply: PeerReply, mac: String) -> Reply {
        guard let shown = reply.shown.flatMap(Shown.init(rawValue:)) else {
            return Reply(text: reply.error ?? "\(mac) didn't say it opened the session.", isError: true)
        }
        let text = switch shown {
        case .up: "Brought up its tab on \(mac)."
        case .reopened: "Reopened its tab on \(mac)."
        case .resumed: "Resumed it in a new tab on \(mac)."
        }
        return Reply(text: text, isError: false)
    }

    /// The page's line when the ask came back with no reply to read: an older build, or a link that gave no answer. (A viewing Mac's own refusal is a reply: `answer`.)
    public static func failure(_ message: String, mac: String) -> Reply {
        let text = switch message {
        case "Unknown request": "Varnick on \(mac) is older and can't open sessions for this app yet: update it. Nothing was opened."
        case timedOutMessage: "\(mac) didn't answer in time, so it may or may not have opened the session."
        default: "\(mac) didn't confirm it opened the session: \(message)"
        }
        return Reply(text: text, isError: true)
    }

    /// What `PeerClient` says when a Mac didn't answer in time.
    public static let timedOutMessage = "Didn't answer in time"

    /// The command between an app's server and Varnick, `--app-show --session <pane id> --port <n> --address <a>`: one line for the page, exit 0 when the session was
    /// brought up, 1 when it was refused or not confirmed, 2 when Varnick isn't answering.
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
