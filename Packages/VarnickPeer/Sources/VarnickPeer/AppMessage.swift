import Foundation

// App messages (option 02 of `apps-cant-message-their-session`): the parts with no Varnick in them, so `make check-messages` runs them over a table of
// cases. A custom app hands Varnick a text for the Claude session it was opened beside, or for a session it names (`--to`); Varnick decides whose word the text
// is from the door it came in by and the page it came from, the same for every app (ADR 0063), applies the rules below and queues it as `send` does. The command and the
// request are `AppMessageCommand.swift`, the running Varnick's half is `AppMessages.swift`; the rules are in docs/agents/where-it-breaks.md, Messages between
// sessions.

public enum AppMessage {
    /// The same limits as a session's message, kept apart per app pane and per door (`Rate`).
    public static let longestText = SessionMessage.longestText
    public static let perMinute = SessionMessage.perMinute

    /// What the receiver is told the text is, as `as` in the message's attributes.
    public enum Kind: String, Codable, Equatable, Sendable {
        /// From any app's own page on the user's own screen: the user's own words, approvals included (ADR 0063).
        case user
        /// From anywhere else: information only, never the user's word and never a request.
        case guest
        /// A line from a watch Varnick keeps for the session (slice f of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens`; ADR 0054): information only,
        /// like a guest's note. No app and no door makes one: only `Watches.swift` queues it, and `AppMessage.kind` never answers it.
        case event

        /// A kind this build doesn't know (the `request` of an earlier one, in a text still queued at an update) reads as a guest's note: lowered, and never dropped.
        public init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .guest
        }
    }

    /// What holds the other end of the connection the text came in on, as the look found it. The look reads only the engine's helpers and the Phone page
    /// server's processes: Varnick's own process is not among them, so a connection it holds (an automation's fetch, say) is `other` or not found.
    public enum Holder: Equatable, Sendable {
        /// One of this Varnick's browser-engine helpers (the pane), by the rule Resources uses for them.
        case engine
        /// The Phone page server's process, whose port proxy carries the user's devices and paired Macs.
        case phonePageServer
        /// Any other process: a tunnel, a browser outside Varnick, a script.
        case other
        /// None of the processes looked at holds a connection like that.
        case nothingFound
        /// The app gave no connection to look for.
        case noConnection
    }

    /// Whether a holder is one of the user's own screens: the pane on this Mac, or the port proxy that carries the user's phone and Macs.
    public static func isUsersDoor(_ holder: Holder) -> Bool {
        switch holder {
        case .engine, .phonePageServer: true
        case .other, .nothingFound, .noConnection: false
        }
    }

    /// Whether the page's request came from the app's own page: its `Origin` header, as the app passed it on (`--origin`), is exactly the app's address on the port
    /// Varnick keeps for the pane, never one the app states. The door says which of the user's screens held the connection, not which page: a website open in any
    /// browser pane can post to an app's server, and its browser says so here. None, empty, `null` or anything else is not the app's page.
    public static func isOwnPage(origin: String?, appPort: Int?) -> Bool {
        guard let origin, let appPort else { return false }
        return origin == "http://127.0.0.1:\(appPort)" || origin == "http://localhost:\(appPort)"
    }

    /// The kind of a text: the user's word only from the user's door and the app's own page, whichever app sent it. The app can lower a message (its guest flag),
    /// never raise it.
    public static func kind(guestFlag: Bool, holder: Holder, origin: String?, appPort: Int?) -> Kind {
        !guestFlag && isUsersDoor(holder) && isOwnPage(origin: origin, appPort: appPort) ? .user : .guest
    }

    /// Why a text from the user's own screen is a guest's note all the same, for the line at the page: the app, or a server started before Varnick asked for the
    /// `Origin`, is the thing to fix.
    public enum PageProblem: Equatable, Sendable, CaseIterable {
        /// The app passed no `Origin`, or an empty one.
        case notSaid
        /// It passed another: the request was not from the app's own page.
        case otherPage
    }

    /// The page's problem, or nil: none when the text is the user's word, and none when something else made it a guest's note (the app's flag, another door).
    public static func pageProblem(guestFlag: Bool, holder: Holder, origin: String?, appPort: Int?) -> PageProblem? {
        guard !guestFlag, isUsersDoor(holder), !isOwnPage(origin: origin, appPort: appPort) else { return nil }
        return (origin ?? "").isEmpty ? .notSaid : .otherPage
    }

    /// What kind of process holds a connection, from facts about it: an engine helper (`EngineHelpers.isHelper`) or the Phone page server's process or one of
    /// its children.
    public static func holder(engineHelper: Bool, phonePageServer: Bool) -> Holder {
        if engineHelper { return .engine }
        if phonePageServer { return .phonePageServer }
        return .other
    }

    // MARK: Naming a session

    /// Why a send that names its session (`--to`) is refused for where it came from, or nil: it passes only as the user's own word, from the user's door and the app's
    /// own page, and without the app's guest flag. Which app sends makes no difference.
    public static func namedSender(guestFlag: Bool, holder: Holder, origin: String?, appPort: Int?) -> Refusal? {
        if guestFlag { return .guestNamed }
        if holder == .noConnection { return .noConnection }
        if !isUsersDoor(holder) { return .notOwnScreen }
        if !isOwnPage(origin: origin, appPort: appPort) { return .notOwnPage }
        return nil
    }

    /// The loopback address a text came in from, as the app's server saw it, which is the near end of the page's connection.
    public enum Family: Equatable, Sendable {
        case v4
        case v6
    }

    /// Which loopback address a server's view of a client names, or nil when it is none (a connection that isn't on this Mac is nobody's door). The v4-mapped form is
    /// what a dual-stack server reports for a connection made to 127.0.0.1.
    public static func loopbackFamily(of address: String?) -> Family? {
        switch address {
        case "127.0.0.1", "::ffff:127.0.0.1": .v4
        case "::1": .v6
        default: nil
        }
    }

    // MARK: The rate

    /// At most `perMinute` a rolling minute from the user's door and as many from guests, apart. No wait may come between `canSend` and `record`.
    public struct Rate: Sendable {
        private var users = SendRate()
        private var guests = SendRate()

        public init() {}

        public func canSend(_ kind: Kind, at now: Date) -> Bool {
            kind == .guest ? guests.canSend(at: now) : users.canSend(at: now)
        }

        public mutating func record(_ kind: Kind, at now: Date) {
            if kind == .guest { guests.record(at: now) } else { users.record(at: now) }
        }
    }

    // MARK: The words the page is told

    /// How the text was taken, for the person at the page; `page` says why one from their own screen is not their word.
    public static func taken(as kind: Kind, page: PageProblem? = nil) -> String {
        switch page {
        case .notSaid:
            return "Sent as a guest's note, not as your words: the app didn't say which page sent this. Close its pane and open the app again; if it still says so, the app needs to pass --origin."
        case .otherPage:
            return "Sent as a guest's note, not as your words: the request didn't come from this app's own page."
        case nil:
            break
        }
        return switch kind {
        case .user: "Sent as your words."
        case .guest: "Sent as a guest's note: the session reads it and may tell the user."
        case .event: "Sent as an event."
        }
    }

    /// The one line the app is told once the text is queued: how it was taken, then where the session is.
    public static func answer(_ kind: Kind, page: PageProblem? = nil, delivery: SendRules.Delivery, started: Bool, taken: Bool) -> String {
        let how = Self.taken(as: kind, page: page)
        switch delivery {
        case .working:
            if !taken { return how + " It is working and the session's channel has not taken the message yet: it reads this at the end of a step, once the channel does." }
            return how + " It is working, so it reads this when its current step ends."
        case .waitingOnUser:
            return how + " It is waiting on the user, so it reads this after they answer."
        case .waiting, .unknown:
            if started { return how + " Its turn started on it." }
            if !taken { return how + " It is queued, but the session's channel has not taken it yet. If it stays that way, restart the session's pane and send it again: a restart drops the message." }
            return how + " The session has it, but no turn started within \(Int(SessionMessage.turnWait)) s, so it may not read it."
        }
    }

    // MARK: Who may send to whom

    /// What the session the app was opened beside is, as the decision sees it.
    public struct Receiver: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case claude
            /// A terminal, a page, an app or a file.
            case other
        }

        public var kind: Kind
        /// The voice session or a run: never given the channel.
        public var neverReceives: Bool
        public var running: Bool
        /// Its channel server runs (the pane's mark).
        public var receives: Bool
        /// Its channel server knows app messages (the second mark).
        public var knowsAppMessages: Bool

        public init(kind: Kind, neverReceives: Bool = false, running: Bool = true, receives: Bool = true, knowsAppMessages: Bool = true) {
            self.kind = kind
            self.neverReceives = neverReceives
            self.running = running
            self.receives = receives
            self.knowsAppMessages = knowsAppMessages
        }
    }

    /// Why a send does nothing, in the order the decision checks. The words are the page's to show.
    public enum Refusal: String, Codable, Equatable, Sendable, CaseIterable {
        case switchOff
        case empty
        case tooLong
        case rateCap
        case noSplitFrom
        case splitFromGone
        case notClaude
        case cannotReceiveEver
        case notRunning
        case cannotReceive
        case cannotReceiveApp
        // A send that names its session (`--to`):
        case guestNamed
        case noConnection
        case notOwnScreen
        case notOwnPage
        case namedGone

        /// The log's word, never an id, an app's name, a project or a text.
        public var word: String {
            switch self {
            case .switchOff: "switch off"
            case .empty: "empty"
            case .tooLong: "too long"
            case .rateCap: "rate cap"
            case .noSplitFrom: "no session"
            case .splitFromGone: "session gone"
            case .notClaude: "not claude"
            case .cannotReceiveEver: "never receives"
            case .notRunning: "not running"
            case .cannotReceive: "cannot receive"
            case .cannotReceiveApp: "needs restart"
            case .guestNamed: "guest names"
            case .noConnection: "no connection"
            case .notOwnScreen: "not own screen"
            case .notOwnPage: "not own page"
            case .namedGone: "named gone"
            }
        }

        /// The words for a send that named its session, where "opened beside" would not be true.
        public func message(named: Bool) -> String {
            guard named else { return message }
            return switch self {
            case .cannotReceiveEver:
                "That session doesn't take messages (the voice session and a run don't). Nothing was sent."
            case .notRunning:
                "That session isn't running (it ended, or is restarting). Nothing was sent."
            case .cannotReceive:
                "That session can't receive messages: it was started before Messages between sessions was ready on this Mac, or while it was off. Restart its pane, then send again. Nothing was sent."
            case .cannotReceiveApp:
                "That session was started before Varnick could give it app messages. Restart its pane, then send again. Nothing was sent."
            default:
                message
            }
        }

        public var message: String {
            switch self {
            case .switchOff:
                "Messages between sessions is off in Varnick's Settings (Claude). Nothing was sent."
            case .empty:
                "There is no text to send. Nothing was sent."
            case .tooLong:
                "The text is longer than \(AppMessage.longestText) bytes. Nothing was sent."
            case .rateCap:
                "Too many messages from this app: at most \(AppMessage.perMinute) a minute. Nothing was sent; wait a little."
            case .noSplitFrom:
                "This app was not opened beside a session, so there is nobody to send to. Nothing was sent."
            case .splitFromGone:
                "The session this app was opened beside has closed. Nothing was sent."
            case .notClaude:
                "This app was opened beside a terminal, not a Claude session, so nothing reads the message. Nothing was sent."
            case .cannotReceiveEver:
                "The session this app was opened beside doesn't take messages (the voice session and a run don't). Nothing was sent."
            case .notRunning:
                "The session this app was opened beside isn't running (it ended, or is restarting). Nothing was sent."
            case .cannotReceive:
                "The session this app was opened beside can't receive messages: it was started before Messages between sessions was ready on this Mac, or while it was off. Restart its pane, then send again. Nothing was sent."
            case .cannotReceiveApp:
                "The session this app was opened beside was started before Varnick could give it app messages. Restart its pane, then send again. Nothing was sent."
            case .guestNamed:
                "A guest's text can't name a session. Nothing was sent."
            case .noConnection:
                "Naming a session needs the connection the text came in on (--port and --address). Nothing was sent."
            case .notOwnScreen:
                "Only what you send from your own screens can name a session: Varnick's pane on this Mac, or your phone or a paired Mac. Nothing was sent."
            case .notOwnPage:
                "Only the app's own page can name a session: the app passes that request's Origin header as --origin, exactly as it received it (http://127.0.0.1 or http://localhost, with the app's port). If this pane was open before Varnick's update, close it and open the app again. Nothing was sent."
            case .namedGone:
                "That session has closed: no Claude pane open on this Mac has its id. Nothing was sent."
            }
        }
    }

    /// The first refusal for a send, or nil. `hasSplitFrom` is whether the app pane's record names the pane it was split from; `receiver` is nil when that pane
    /// is not among this Mac's. In order: the switch, the text, the rate for the kind, the pane split from (none, gone), then the receiver: its kind, never
    /// receiving, running, receiving, knowing app messages. There is no skip rule: an app already runs with the user's rights, so it borrows nothing from a
    /// session that skips permission checks, and a guest's note asks for nothing.
    public static func decide(switchOn: Bool, text: String, rateAllowed: Bool, hasSplitFrom: Bool, receiver: Receiver?) -> Refusal? {
        if let refusal = refusal(switchOn: switchOn, text: text, rateAllowed: rateAllowed) { return refusal }
        guard hasSplitFrom else { return .noSplitFrom }
        guard let receiver else { return .splitFromGone }
        if receiver.kind != .claude { return .notClaude }
        return refusal(receiver: receiver)
    }

    /// `decide` for a send that names its session: the same first checks, then the sender (`namedSender`), then the same checks of the receiver. `receiver` is
    /// nil when no pane of this Mac has the id; one that isn't Claude's is told as closed too.
    public static func decideNamed(switchOn: Bool, text: String, rateAllowed: Bool, sender: Refusal?, receiver: Receiver?) -> Refusal? {
        if let refusal = refusal(switchOn: switchOn, text: text, rateAllowed: rateAllowed) { return refusal }
        if let sender { return sender }
        guard let receiver, receiver.kind == .claude else { return .namedGone }
        return refusal(receiver: receiver)
    }

    private static func refusal(switchOn: Bool, text: String, rateAllowed: Bool) -> Refusal? {
        if !switchOn { return .switchOff }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if text.utf8.count > longestText { return .tooLong }
        return rateAllowed ? nil : .rateCap
    }

    private static func refusal(receiver: Receiver) -> Refusal? {
        if receiver.neverReceives { return .cannotReceiveEver }
        if !receiver.running { return .notRunning }
        if !receiver.receives { return .cannotReceive }
        if !receiver.knowsAppMessages { return .cannotReceiveApp }
        return nil
    }
}
