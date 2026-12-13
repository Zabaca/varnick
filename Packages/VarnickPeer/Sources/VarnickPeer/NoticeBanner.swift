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

    /// Only the session's name (its Mac when it is not this one) and the notice's own line: no transcript text, no message body. A session with no name of its own is called
    /// "Claude session", with its project's name when it has one: its label then falls back to the first prompt, which a lock screen must never show (`isPromptText`).
    public static func content(sessionTitle: String?, project: String? = nil, host: String?, line: String, pane: UUID) -> Content {
        var title = sessionTitle.map { oneLine($0, limit: titleLimit) } ?? ""
        if title.isEmpty {
            title = untitled
            if let project = project.map({ oneLine($0, limit: 40) }), !project.isEmpty { title += " in \(project)" }
        }
        if let host = host.map({ oneLine($0, limit: 40) }), !host.isEmpty { title += " on \(host)" }
        return Content(title: title, body: oneLine(line, limit: bodyLimit), thread: pane.uuidString.lowercased())
    }

    /// Whether a pane's label is the session's prompt or a cut of it (the label's last fallback, and an older build's saved title made from it): such a label is never a
    /// banner's title. Errs toward true: a real name that begins the prompt is left out too.
    public static func isPromptText(_ label: String, prompt: String) -> Bool {
        let l = oneLine(label, limit: .max)
        let p = oneLine(prompt, limit: .max)
        guard !l.isEmpty, !p.isEmpty else { return false }
        var cut = l
        while cut.hasSuffix("…") || cut.hasSuffix(".") { cut.removeLast() }
        return p.hasPrefix(cut) || l.hasPrefix(p)
    }

    /// The title a banner may use for a pane. A pane this Mac shows for a session on another machine takes its title from the host's listing and holds no prompt of its own to
    /// compare it with, so only the host's word (`PeerPane.titleIsPrompt`) clears it: absent, as an older host sends it, counts as the prompt. `copiedTitle` is a title copied
    /// into a record that holds no prompt (a conversation restored from a tab's history or a search row): with nothing to compare it with, it may itself have been a prompt fallback
    /// (`titleMayBePrompt`), so it never reaches a banner.
    public static func bannerTitle(label: String, prompt: String, onHost: Bool, hostSaysPrompt: Bool?, copiedTitle: Bool = false) -> String? {
        if isPromptText(label, prompt: prompt) { return nil }
        if copiedTitle, prompt.isEmpty { return nil }
        if onHost, prompt.isEmpty, hostSaysPrompt != false { return nil }
        if onHost, hostSaysPrompt == true { return nil }
        return label
    }

    /// Whether a title saved on a record may be the session's prompt or a cut of it. A title is a prompt fallback in two places: a pane's label falls back to its prompt (and a
    /// snapshot saves the label), and a search row with no Claude title takes the prompt's first line. A record made from either holds no prompt to compare, so with an empty prompt
    /// a title may be one unless it is known to be Claude Code's own title, a user's rename or one Varnick wrote (`titleIsOwn`, set when the pane saved it).
    public static func titleMayBePrompt(title: String, prompt: String, titleIsOwn: Bool?) -> Bool {
        if title.isEmpty { return !prompt.isEmpty }
        if isPromptText(title, prompt: prompt) { return true }
        return prompt.isEmpty && titleIsOwn != true
    }

    /// What a Mac host says of a Claude pane's title: it is the first prompt (or may be) when the saved title is empty (the prompt is listed instead), is a cut of the prompt, or is a
    /// copy with no prompt to compare and no word that it was Claude Code's own or a rename (`titleMayBePrompt`).
    public static func hostTitleIsPrompt(savedTitle: String, prompt: String, titleIsOwn: Bool? = nil) -> Bool {
        titleMayBePrompt(title: savedTitle, prompt: prompt, titleIsOwn: titleIsOwn)
    }

    /// The project's name for a banner: the folder's own name, none for the home folder, the root or no folder.
    public static func projectName(directory: String, home: String) -> String? {
        let trimmed = directory.hasSuffix("/") && directory.count > 1 ? String(directory.dropLast()) : directory
        guard !trimmed.isEmpty, trimmed != "/", trimmed != home else { return nil }
        let name = (trimmed as NSString).lastPathComponent
        return name.isEmpty ? nil : name
    }

    /// Newlines and runs of blanks become one space; a line past `limit` characters is cut with an ellipsis.
    static func oneLine(_ text: String, limit: Int) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        guard words.count > limit else { return words }
        return String(words.prefix(limit - 1)) + "…"
    }

    // MARK: A click

    public enum Click: Equatable, Sendable {
        /// Varnick is still starting (`AppDelegate.model` is not made): the click waits for the end of the launch.
        case queue
        case openPane(UUID)
        /// The banner carried no pane, or the pane or run is gone: Varnick is shown as it is.
        case showVarnick
    }

    /// What a click on a banner does. A click that launched Varnick can arrive before its model exists.
    public static func click(pane: UUID?, modelReady: Bool, paneKnown: Bool) -> Click {
        guard modelReady else { return .queue }
        guard let pane, paneKnown else { return .showVarnick }
        return .openPane(pane)
    }

    private static let paneKey = "pane"

    /// What a banner carries for the click: the pane's id and nothing else.
    public static func userInfo(pane: UUID) -> [String: String] { [paneKey: pane.uuidString.lowercased()] }

    public static func pane(inUserInfo info: [AnyHashable: Any]) -> UUID? {
        (info[paneKey] as? String).flatMap(UUID.init(uuidString:))
    }
}
