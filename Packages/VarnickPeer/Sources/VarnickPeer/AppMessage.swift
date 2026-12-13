import Foundation

// App messages (option 02 of `apps-cant-message-their-session`): the parts with no Varnick in them, so `make check-messages` runs them over a table of
// cases. A custom app hands Varnick a text for the Claude session it was opened beside; Varnick decides what the text is from the door it came in by (never
// the app's word), applies the rules below and queues it as `send` does. The running Varnick's half is `AppMessages.swift`; the rules are in
// docs/agents/where-it-breaks.md, Messages between sessions.

public enum AppMessage {
    /// The same limits as a session's message, kept apart per app pane and per door (`Rate`).
    public static let longestText = SessionMessage.longestText
    public static let perMinute = SessionMessage.perMinute

    /// What the receiver is told the text is, as `as` in the message's attributes.
    public enum Kind: String, Codable, Equatable, Sendable {
        /// From the user's own screen, by an app that speaks for the user (Scratch from Varnick's catalog with no switch, any other the user marked "Speaks for me"): the
        /// user's own words, approvals included.
        case user
        /// From the user's own screen, by an app that doesn't speak for the user: a request, as another session's message is.
        case request
        /// From anywhere else: information only, never the user's word and never a request.
        case guest
        /// A line from a watch Varnick keeps for the session (slice f of `the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens`; ADR 0054): information only,
        /// like a guest's note. No app and no door makes one: only `Watches.swift` queues it, and `AppMessage.kind` never answers it.
        case event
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

    /// The kind of a text from whether its app speaks for the user (`speaksForUser`), the app's own say-so and the door. The app can lower a message (its guest flag),
    /// never raise it: nothing an app sends turns a request into the user's word, and no door but the user's makes anything but a guest's note.
    public static func kind(speaksForUser: Bool, guestFlag: Bool, holder: Holder) -> Kind {
        if guestFlag || !isUsersDoor(holder) { return .guest }
        return speaksForUser ? .user : .request
    }

    /// What kind of process holds a connection, from facts about it: an engine helper (`EngineHelpers.isHelper`) or the Phone page server's process or one of
    /// its children.
    public static func holder(engineHelper: Bool, phonePageServer: Bool) -> Holder {
        if engineHelper { return .engine }
        if phonePageServer { return .phonePageServer }
        return .other
    }

    /// The catalog apps that speak for the user with no switch, by folder name (ADR 0059): Scratch alone. Its pages are the session's own and its Send route is Varnick's
    /// code, shipped with the release. A name is added here only with the user: every other app, a later catalog app included, keeps the switch.
    public static let speakingByDefault: Set<String> = ["scratch"]

    /// Whether an app speaks for the user with no switch: Varnick's own installed copy of a catalog app named in `speakingByDefault`. An app of a project or of the
    /// user's own with that folder name is another app: it runs code Varnick did not write, and keeps the switch.
    public static func speaksByDefault(installedCatalogCopy: Bool, folderName: String) -> Bool {
        installedCatalogCopy && speakingByDefault.contains(folderName)
    }

    /// Whether a text from the user's door is the user's word: only when the folder saved when the app's server started is still the folder the pane's app resolves to
    /// now, and that app speaks by default or the user marked its folder. A stored mark changes nothing for an app that speaks by default.
    public static func speaksForUser(savedFolder: String?, resolvedFolder: String, byDefault: Bool, markedFolders: [String]) -> Bool {
        guard let savedFolder, savedFolder == resolvedFolder else { return false }
        return byDefault || markedFolders.contains(savedFolder)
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

    /// How the text was taken, for the person at the page.
    public static func taken(as kind: Kind) -> String {
        switch kind {
        case .user: "Sent as your words."
        case .request: "Sent as a request."
        case .guest: "Sent as a guest's note: the session reads it and may tell the user."
        case .event: "Sent as an event."
        }
    }

    /// The one line the app is told once the text is queued: how it was taken, then where the session is.
    public static func answer(_ kind: Kind, delivery: SendRules.Delivery, started: Bool, taken: Bool) -> String {
        let how = Self.taken(as: kind)
        switch delivery {
        case .working:
            return how + " It is working, so it reads this when its current step ends."
        case .waitingOnUser:
            return how + " It is waiting on the user, so it reads this after they answer."
        case .waiting, .unknown:
            if started { return how + " Its turn started on it." }
            if !taken { return how + " It is queued, but the session's channel has not taken it yet. If it stays that way, restart the session's pane." }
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
            }
        }
    }

    /// The first refusal for a send, or nil. `hasSplitFrom` is whether the app pane's record names the pane it was split from; `receiver` is nil when that pane
    /// is not among this Mac's. In order: the switch, the text, the rate for the kind, the pane split from (none, gone), then the receiver: its kind, never
    /// receiving, running, receiving, knowing app messages. There is no skip rule: an app already runs with the user's rights, so it borrows nothing from a
    /// session that skips permission checks, and a guest's note asks for nothing.
    public static func decide(switchOn: Bool, text: String, rateAllowed: Bool, hasSplitFrom: Bool, receiver: Receiver?) -> Refusal? {
        if !switchOn { return .switchOff }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if text.utf8.count > longestText { return .tooLong }
        if !rateAllowed { return .rateCap }
        guard hasSplitFrom else { return .noSplitFrom }
        guard let receiver else { return .splitFromGone }
        if receiver.kind != .claude { return .notClaude }
        if receiver.neverReceives { return .cannotReceiveEver }
        if !receiver.running { return .notRunning }
        if !receiver.receives { return .cannotReceive }
        if !receiver.knowsAppMessages { return .cannotReceiveApp }
        return nil
    }
}
