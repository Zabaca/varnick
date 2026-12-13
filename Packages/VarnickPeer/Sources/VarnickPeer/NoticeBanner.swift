import Foundation

/// The rules of a macOS banner for a notice (option 03 of `sessions-finish-unnoticed`), kept Foundation only so `make check-banners` runs them over made-up values. What
/// posts one is `NoticeBanners` in the app, and only in an installed Varnick.app: a checkout's bare executable never touches the notification center.
public enum NoticeBanner {
    /// The system's answer to "may Varnick post", as `UNAuthorizationStatus` says it, with provisional and ephemeral counted as allowed.
    public enum Permission: Equatable, Sendable {
        case notAsked
        case allowed
        case off
    }

    public enum Step: Equatable, Sendable {
        /// No banner: the menu bar mark and the sound stand alone.
        case none
        case post
        /// macOS has not been asked yet: ask now, with the notice standing, then post if it is allowed.
        case askThenPost
    }

    /// What to do for a notice that was just raised. `paneShown` is whether the user is looking at the pane (a notice is not raised for one, so this is
    /// a second guard); `quiet` is a Message inside its once-a-minute window, which replaces the menu line without alerting again.
    public static func step(inBundle: Bool, switchOn: Bool, permission: Permission, paneShown: Bool, quiet: Bool) -> Step {
        guard inBundle, switchOn, !paneShown, !quiet else { return .none }
        switch permission {
        case .allowed: return .post
        case .notAsked: return .askThenPost
        case .off: return .none
        }
    }

    public struct Content: Equatable, Sendable {
        public var title: String
        public var body: String
        /// The pane's id as the key of the banner and of its group in Notification Center.
        public var thread: String
    }

    public static let untitled = "Claude session"
    static let titleLimit = 80
    static let bodyLimit = 140

    /// Only the session's title (its Mac when it is not this one) and the notice's own line: no transcript text, no message body.
    public static func content(sessionTitle: String, host: String?, line: String, pane: UUID) -> Content {
        var title = oneLine(sessionTitle, limit: titleLimit)
        if title.isEmpty { title = untitled }
        if let host = host.map({ oneLine($0, limit: 40) }), !host.isEmpty { title += " on \(host)" }
        return Content(title: title, body: oneLine(line, limit: bodyLimit), thread: pane.uuidString.lowercased())
    }

    /// Newlines and runs of blanks become one space; a line past `limit` characters is cut with an ellipsis.
    static func oneLine(_ text: String, limit: Int) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        guard words.count > limit else { return words }
        return String(words.prefix(limit - 1)) + "…"
    }

    // MARK: A click

    private static let paneKey = "pane"

    /// What a banner carries for the click: the pane's id and nothing else.
    public static func userInfo(pane: UUID) -> [String: String] { [paneKey: pane.uuidString.lowercased()] }

    public static func pane(inUserInfo info: [AnyHashable: Any]) -> UUID? {
        (info[paneKey] as? String).flatMap(UUID.init(uuidString:))
    }
}
