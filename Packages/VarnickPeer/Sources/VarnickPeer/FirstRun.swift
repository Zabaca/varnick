import Foundation

/// The small rules of a stranger's first hour with the installed app (step 7 of `released-but-not-launched`), pure so `make check-first-run` can run them
/// over made-up values: what a pane's shell is given that the app's own launch gave it (`paneVariables`), the one line under an empty launcher (`hint`), when
/// Open at login says its copy can't be found (`loginItemNote`), and what Settings › Peers says of an installed copy (`installedBuildLine`).
public enum FirstRun {
    // MARK: A pane's environment

    /// The variables a pane's shell needs that SwiftTerm's minimal environment lacks and that a terminal window gives its shell: `SHELL` (the shell started),
    /// and, from the app's own environment, where launchd put them for it, `TMPDIR` and `SSH_AUTH_SOCK` (a `git push` over ssh from a session needs the agent;
    /// `TMPDIR` is where a tool writes its temporary files). Nothing else of the app's environment goes: a Varnick started from a pane would hand that pane's
    /// variables on. An empty value, or one that would break the `NAME=value` entry (a newline or a NUL), is left out.
    public static func paneVariables(inherited: [String: String], shell: String) -> [String] {
        var entries = ["SHELL=\(shell)"]
        for name in ["TMPDIR", "SSH_AUTH_SOCK"] {
            guard let value = inherited[name], !value.isEmpty, !value.contains(where: { $0 == "\n" || $0 == "\0" }) else { continue }
            entries.append("\(name)=\(value)")
        }
        return entries
    }

    // MARK: The line under the empty launcher

    /// The one quiet line under the search field while the launcher has nothing else to show and the hotkey has never been used: the hotkey as it is set now
    /// (`hotkey`, its label, nil when it is unbound) and that the icon in the menu bar opens Varnick too.
    public static func hint(hotkey: String?) -> String {
        if let hotkey, !hotkey.isEmpty { return "\(hotkey) shows and hides Varnick from any app. The Varnick icon in the menu bar opens it too." }
        return "The Varnick icon in the menu bar opens Varnick."
    }

    // MARK: The welcome card

    /// What a launch decides about the welcome card (`LauncherModel.showsWelcome`), from the one fact it stores, `dismissed` (nil until decided): whether the person has
    /// dismissed the card for good. Nothing stored and nothing of an earlier install on this Mac (`hasPriorState`: a saved-sessions file, or the `skipPermissions` default every
    /// earlier launch stored) is a first run: the card is up, stored as not dismissed. An existing install upgrading is stored as dismissed and never sees it, whatever its
    /// version: no version number is read. What is already stored stands, and the card stays up until it is dismissed. Nothing leaves the Mac.
    public struct WelcomeLaunch: Equatable {
        /// The card is up at this launch.
        public let up: Bool
        /// What to store as `dismissed`, nil to leave it as it is.
        public let store: Bool?
    }

    public static func welcomeAtLaunch(dismissed: Bool?, hasPriorState: Bool) -> WelcomeLaunch {
        if let dismissed { return WelcomeLaunch(up: !dismissed, store: nil) }
        return hasPriorState ? WelcomeLaunch(up: false, store: true) : WelcomeLaunch(up: true, store: false)
    }

    /// The card's words: a title, two short lines, and the things to try first. Each step is a button that does it (`LauncherModel.runWelcomeStep`).
    public static let welcomeTitle = "Welcome to Varnick"
    public static let welcomeLines = [
        "Your Claude Code sessions, one keystroke away.",
        "Sessions, terminals and web pages sit side by side, and every session you have had is one search away.",
    ]
    public static let welcomeDismiss = "Got it"
    /// Where the card comes back from, for the line under the steps.
    public static let welcomeAgain = "Show the welcome again from the menu bar icon."
    /// Said on the card when Split it found no pane to split.
    public static let welcomeSplitFailed = "No pane opened to split. Open a Claude pane first."

    public enum WelcomeStep: String, CaseIterable, Equatable {
        case claude, split, board, scratch

        public var title: String {
            switch self {
            case .claude: "Open a Claude pane"
            case .split: "Split it"
            case .board: "See the board"
            case .scratch: "Try Scratch"
            }
        }

        public var note: String {
            switch self {
            case .claude: "A Claude Code session, ready to talk to."
            case .split: "Put a terminal, a page or an app beside it."
            case .board: "Every session, by what Claude is doing."
            case .scratch: "Turn it on in Settings, then split with it."
            }
        }
    }

    // MARK: An app pane with no Bun

    /// Whether an app pane's server never started because the login shell found no `bun` (`AppExitedView`): what the app script's zsh prints then, a whole line.
    public static func bunIsMissing(appOutput: String) -> Bool {
        appOutput.split(whereSeparator: \.isNewline).contains { $0.hasPrefix("zsh:") && $0.hasSuffix(": command not found: bun") }
    }

    public static let bunNotFoundLine = "Bun wasn't found on your login shell's PATH. Install it from bun.sh first."

    // MARK: Open at login

    /// What Open at login says beside its switch (`SMAppService.mainApp.status`, as words), or nil for nothing. A copy that was never registered can read
    /// "not found" before the switch is ever used (seen in a clean virtual machine, where switching it on then worked), so that status is a warning only
    /// once the switch has been tried in this process.
    public enum LoginStatus: Equatable { case enabled, notRegistered, requiresApproval, notFound }

    public enum LoginNote: Equatable {
        case needsApproval
        case notFound
    }

    public static func loginItemNote(status: LoginStatus, switchTried: Bool) -> LoginNote? {
        switch status {
        case .requiresApproval: return .needsApproval
        case .notFound: return switchTried ? .notFound : nil
        case .enabled, .notRegistered: return nil
        }
    }

    // MARK: Settings › Peers, This Mac

    /// What Settings › Peers' origin/main row says, or nil for no row. Check again makes every watched Mac fetch origin/main, which only a checkout has: on this
    /// Mac it reads and compares its own checkout, and each paired Mac with one does the same. An installed copy has no checkout, so the row speaks only of the
    /// paired Macs (and says it is theirs), and is gone while there are none.
    public static func originRowDetail(installed: Bool, hasPairedMacs: Bool) -> String? {
        guard installed else { return "Each Mac fetches it when this opens and about hourly, and never upgrades by itself. Check again makes every Mac fetch now." }
        guard hasPairedMacs else { return nil }
        return "A paired Mac or host that runs from a checkout fetches it when this opens and about hourly, and never upgrades by itself. Check again makes each one fetch now."
    }

    /// This Mac's build line for an installed copy, which has no checkout to be behind: "Varnick 2026.12.2 (build 20261202.0930) · commit 53ffdbc · protocol 35
    /// · updates itself: Settings › Updates". Any part that isn't known is left out.
    public static func installedBuildLine(version: String?, build: String?, commit: String?, protocolVersion: Int?) -> String {
        var name = "Varnick"
        if let version, !version.isEmpty { name += " " + version }
        if let build, !build.isEmpty { name += " (build \(build))" }
        var parts = [name]
        if let commit, !commit.isEmpty { parts.append("commit " + commit.prefix(7)) }
        if let protocolVersion { parts.append("protocol \(protocolVersion)") }
        parts.append("updates itself: Settings › Updates")
        return parts.joined(separator: " · ")
    }
}
