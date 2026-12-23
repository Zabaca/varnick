import AppKit
import Carbon
import ServiceManagement
import VarnickPeer
import SwiftUI

extension Zmx {
    /// What each place that needs zmx says when it is missing next to the binary (a checkout built without `make`; the app always carries it): every
    /// Claude and terminal pane then runs directly and ends with Varnick (option 06 of `restart-ends-sessions`).
    static let missingNote = "zmx is missing next to Varnick, so panes end when it restarts. Build with make."
    /// A run's detail and, with a full stop, the Automations section's line.
    static let missingForRuns = "zmx is missing next to Varnick, so a run has no session to keep out of sight"
    /// What a request from another machine is told.
    static func missingForPeers(on machine: String) -> String { "zmx is missing next to Varnick on \(machine), so another machine can't attach to a session there." }
}

/// A key plus modifiers, as pressed. `keyCode` is the physical key, so a binding keeps
/// working whatever the keyboard layout; the label is worked out from the current layout.
struct KeyCombo: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt   // NSEvent.ModifierFlags, only ⌃ ⌥ ⇧ ⌘

    static let relevant: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(keyCode: Int, _ modifiers: NSEvent.ModifierFlags) {
        self.keyCode = UInt16(keyCode)
        self.modifiers = modifiers.intersection(Self.relevant).rawValue
    }

    init(_ event: NSEvent) {
        self.init(keyCode: Int(event.keyCode), event.modifierFlags)
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var carbonModifiers: Int {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        return m
    }

    /// Key caps for KeyHint: modifiers in macOS order, then the key.
    var tokens: [String] {
        var t: [String] = []
        if flags.contains(.control) { t.append("⌃") }
        if flags.contains(.option) { t.append("⌥") }
        if flags.contains(.shift) { t.append("⇧") }
        if flags.contains(.command) { t.append("⌘") }
        return t + [Self.keyName(Int(keyCode))]
    }

    var label: String { tokens.joined() }

    private static let named: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "esc", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// What the key types with no modifiers in the current layout ("E", "[", "=").
    static func keyName(_ keyCode: Int) -> String {
        if let name = named[keyCode] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

enum ShortcutAction: String, CaseIterable, Codable, Identifiable {
    case toggleLauncher, toggleListening, toggleVoiceMode, recordCall, settings, resources
    case backToSearch, newTerminalTab, renameTab, endPane, doneSession, restartSession, paste, previousTab, nextTab, toggleFiles, sessionBoard
    case newWindow, moveTabToWindow, closeTabWindow, nextWindow, previousWindow
    case splitSideBySide, splitStacked, focusLeft, focusDown, focusUp, focusRight
    case swapLeft, swapDown, swapUp, swapRight, maximizePane, movePane
    case webAddress, webReload
    case fontBigger, fontSmaller, fontReset
    case goToSpace1, goToSpace2, goToSpace3, goToSpace4, goToSpace5, goToSpace6, goToSpace7, goToSpace8, goToSpace9
    case previousSpace, nextSpace
    case goToTab1, goToTab2, goToTab3, goToTab4, goToTab5, goToTab6, goToTab7, goToTab8, goToTab9

    var id: String { rawValue }

    /// Registered system-wide, so never matched against keys pressed in a window.
    var isGlobal: Bool { self == .toggleLauncher || self == .toggleListening || self == .toggleVoiceMode || self == .recordCall || spaceDigit != nil }

    /// The digit of a Go to Space action: 1 to 9, the Spaces in their order (`Spaces.space(forDigit:among:)`). Each is registered only while its Space exists (`AppDelegate.registerSpaceHotKeys`).
    var spaceDigit: Int? {
        switch self {
        case .goToSpace1: 1
        case .goToSpace2: 2
        case .goToSpace3: 3
        case .goToSpace4: 4
        case .goToSpace5: 5
        case .goToSpace6: 6
        case .goToSpace7: 7
        case .goToSpace8: 8
        case .goToSpace9: 9
        default: nil
        }
    }

    /// The number of a Go to tab action: 1 to 9, the tabs of the window's strip as drawn (`TabNumber.index`), 9 being the last.
    var tabNumber: Int? {
        switch self {
        case .goToTab1: 1
        case .goToTab2: 2
        case .goToTab3: 3
        case .goToTab4: 4
        case .goToTab5: 5
        case .goToTab6: 6
        case .goToTab7: 7
        case .goToTab8: 8
        case .goToTab9: 9
        default: nil
        }
    }

    var isSwap: Bool { self == .swapLeft || self == .swapDown || self == .swapUp || self == .swapRight }

    /// A default added after users bound keys: it takes no key a user already gave another action (`Settings.combo`).
    var yieldsDefaultToUserKeys: Bool { isSwap || self == .toggleVoiceMode || self == .recordCall || self == .maximizePane || self == .movePane || self == .newWindow || self == .moveTabToWindow || self == .nextWindow || self == .previousWindow || self == .previousSpace || self == .nextSpace || tabNumber != nil || spaceDigit != nil }

    var title: String {
        switch self {
        case .toggleLauncher: "Show / hide Varnick (anywhere)"
        case .toggleListening: "Start / stop Listening (anywhere)"
        case .toggleVoiceMode: "Start / end Voice mode (anywhere)"
        case .recordCall: "Start / stop recording a call (anywhere)"
        case .settings: "Settings"
        case .resources: "Show / hide Resources"
        case .backToSearch: "Back to search / new session"
        case .newTerminalTab: "New terminal tab"
        case .renameTab: "Rename tab"
        case .endPane: "End session (focused pane; closes an empty tab window)"
        case .doneSession: "Mark tab done (from a Claude pane)"
        case .restartSession: "Restart session (focused Claude pane)"
        case .paste: "Paste text or image"
        case .previousTab: "Previous tab"
        case .nextTab: "Next tab"
        case .toggleFiles: "Show / hide file tree"
        case .sessionBoard: "Show / hide session board"
        case .newWindow: "New window (the launcher opens over it)"
        case .moveTabToWindow: "Move tab to a window"
        case .closeTabWindow: "Close tab window (its tabs go to the previous window of its Space)"
        case .nextWindow: "Next window (each window of the Space, in creation order)"
        case .previousWindow: "Previous window"
        case .splitSideBySide: "Split side by side, choose what it holds"
        case .splitStacked: "Split top and bottom, choose what it holds"
        case .focusLeft: "Focus pane left"
        case .focusDown: "Focus pane below"
        case .focusUp: "Focus pane above"
        case .focusRight: "Focus pane right"
        case .swapLeft: "Swap with pane left"
        case .swapDown: "Swap with pane below"
        case .swapUp: "Swap with pane above"
        case .swapRight: "Swap with pane right"
        case .maximizePane: "Maximize / restore the focused pane"
        case .movePane: "Move the focused pane to another tab, or into a tab of its own"
        case .webAddress: "Edit address (web pane)"
        case .webReload: "Reload (web pane)"
        case .fontBigger: "Bigger text (zoom in, in a web pane)"
        case .fontSmaller: "Smaller text (zoom out, in a web pane)"
        case .fontReset: "Default text size (100% zoom, in a web pane)"
        case .goToSpace1, .goToSpace2, .goToSpace3, .goToSpace4, .goToSpace5, .goToSpace6, .goToSpace7, .goToSpace8, .goToSpace9:
            "Go to Space \(spaceDigit ?? 0) (anywhere; the Spaces in order, while there are two or more)"
        case .goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8, .goToTab9:
            tabNumber == 9 ? "Go to the last tab (of the window you are in)" : "Go to tab \(tabNumber ?? 0) (of the window you are in)"
        case .previousSpace: "Previous Space (in a Varnick window; wraps; while there are two or more)"
        case .nextSpace: "Next Space (in a Varnick window; wraps; while there are two or more)"
        }
    }

    var group: String {
        switch self {
        case .toggleLauncher, .toggleListening, .toggleVoiceMode, .recordCall, .settings, .resources: "Varnick"
        case .backToSearch, .newTerminalTab, .renameTab, .endPane, .doneSession, .restartSession, .paste, .previousTab, .nextTab, .toggleFiles, .sessionBoard,
             .newWindow, .moveTabToWindow, .closeTabWindow, .nextWindow, .previousWindow,
             .goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8, .goToTab9: "Tabs"
        case .splitSideBySide, .splitStacked, .focusLeft, .focusDown, .focusUp, .focusRight,
             .swapLeft, .swapDown, .swapUp, .swapRight, .maximizePane, .movePane: "Splits"
        case .webAddress, .webReload: "Web"
        case .fontBigger, .fontSmaller, .fontReset: "Text and zoom"
        case .goToSpace1, .goToSpace2, .goToSpace3, .goToSpace4, .goToSpace5, .goToSpace6, .goToSpace7, .goToSpace8, .goToSpace9, .previousSpace, .nextSpace: "Spaces"
        }
    }

    /// nil for an action that ships unbound (Close tab window).
    var defaultCombo: KeyCombo? {
        switch self {
        case .toggleLauncher: KeyCombo(keyCode: kVK_Space, .control)
        case .toggleListening: KeyCombo(keyCode: kVK_ANSI_L, [.control, .option])
        case .toggleVoiceMode: KeyCombo(keyCode: kVK_ANSI_V, [.control, .option])
        case .recordCall: KeyCombo(keyCode: kVK_ANSI_R, [.control, .option])
        case .settings: KeyCombo(keyCode: kVK_ANSI_Comma, .command)
        case .resources: KeyCombo(keyCode: kVK_ANSI_M, [.command, .shift])
        case .backToSearch: KeyCombo(keyCode: kVK_ANSI_N, .command)
        case .newTerminalTab: KeyCombo(keyCode: kVK_ANSI_T, [.command, .shift])
        case .renameTab: KeyCombo(keyCode: kVK_ANSI_R, [.command, .shift])
        case .endPane: KeyCombo(keyCode: kVK_ANSI_W, .command)
        case .doneSession: KeyCombo(keyCode: kVK_ANSI_D, [.command, .shift])
        case .restartSession: KeyCombo(keyCode: kVK_ANSI_R, [.command, .option])
        case .paste: KeyCombo(keyCode: kVK_ANSI_V, .command)
        case .previousTab: KeyCombo(keyCode: kVK_ANSI_LeftBracket, [.command, .shift])
        case .nextTab: KeyCombo(keyCode: kVK_ANSI_RightBracket, [.command, .shift])
        case .toggleFiles: KeyCombo(keyCode: kVK_ANSI_F, [.command, .shift])
        case .sessionBoard: KeyCombo(keyCode: kVK_ANSI_B, [.command, .shift])
        case .newWindow: KeyCombo(keyCode: kVK_ANSI_N, [.command, .shift])
        case .moveTabToWindow: KeyCombo(keyCode: kVK_ANSI_N, [.command, .option])
        case .closeTabWindow: nil
        case .nextWindow: KeyCombo(keyCode: kVK_ANSI_Grave, .command)
        case .previousWindow: KeyCombo(keyCode: kVK_ANSI_Grave, [.command, .shift])
        case .splitSideBySide: KeyCombo(keyCode: kVK_ANSI_E, [.command, .shift])
        case .splitStacked: KeyCombo(keyCode: kVK_ANSI_O, [.command, .shift])
        case .focusLeft: KeyCombo(keyCode: kVK_ANSI_H, [.command, .shift])
        case .focusDown: KeyCombo(keyCode: kVK_ANSI_J, [.command, .shift])
        case .focusUp: KeyCombo(keyCode: kVK_ANSI_K, [.command, .shift])
        case .focusRight: KeyCombo(keyCode: kVK_ANSI_L, [.command, .shift])
        case .swapLeft: KeyCombo(keyCode: kVK_ANSI_H, [.command, .control, .shift])
        case .swapDown: KeyCombo(keyCode: kVK_ANSI_J, [.command, .control, .shift])
        case .swapUp: KeyCombo(keyCode: kVK_ANSI_K, [.command, .control, .shift])
        case .swapRight: KeyCombo(keyCode: kVK_ANSI_L, [.command, .control, .shift])
        case .maximizePane: KeyCombo(keyCode: kVK_Return, [.command, .shift])
        case .movePane: KeyCombo(keyCode: kVK_ANSI_N, [.command, .option, .shift])
        case .webAddress: KeyCombo(keyCode: kVK_ANSI_L, .command)
        case .webReload: KeyCombo(keyCode: kVK_ANSI_R, .command)
        case .fontBigger: KeyCombo(keyCode: kVK_ANSI_Equal, .command)
        case .fontSmaller: KeyCombo(keyCode: kVK_ANSI_Minus, .command)
        case .fontReset: KeyCombo(keyCode: kVK_ANSI_0, .command)
        case .goToSpace1: KeyCombo(keyCode: kVK_ANSI_1, [.control, .option])
        case .goToSpace2: KeyCombo(keyCode: kVK_ANSI_2, [.control, .option])
        case .goToSpace3: KeyCombo(keyCode: kVK_ANSI_3, [.control, .option])
        case .goToSpace4: KeyCombo(keyCode: kVK_ANSI_4, [.control, .option])
        case .goToSpace5: KeyCombo(keyCode: kVK_ANSI_5, [.control, .option])
        case .goToSpace6: KeyCombo(keyCode: kVK_ANSI_6, [.control, .option])
        case .goToSpace7: KeyCombo(keyCode: kVK_ANSI_7, [.control, .option])
        case .goToSpace8: KeyCombo(keyCode: kVK_ANSI_8, [.control, .option])
        case .goToSpace9: KeyCombo(keyCode: kVK_ANSI_9, [.control, .option])
        case .goToTab1: KeyCombo(keyCode: kVK_ANSI_1, .command)
        case .goToTab2: KeyCombo(keyCode: kVK_ANSI_2, .command)
        case .goToTab3: KeyCombo(keyCode: kVK_ANSI_3, .command)
        case .goToTab4: KeyCombo(keyCode: kVK_ANSI_4, .command)
        case .goToTab5: KeyCombo(keyCode: kVK_ANSI_5, .command)
        case .goToTab6: KeyCombo(keyCode: kVK_ANSI_6, .command)
        case .goToTab7: KeyCombo(keyCode: kVK_ANSI_7, .command)
        case .goToTab8: KeyCombo(keyCode: kVK_ANSI_8, .command)
        case .goToTab9: KeyCombo(keyCode: kVK_ANSI_9, .command)
        case .previousSpace: KeyCombo(keyCode: kVK_ANSI_LeftBracket, .command)
        case .nextSpace: KeyCombo(keyCode: kVK_ANSI_RightBracket, .command)
        }
    }
}

/// User settings, saved in UserDefaults.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    /// The retired Keep sessions running switch (read by builds up to 2026-12-02): every Claude and terminal pane runs in zmx now, with no setting (option 06
    /// of `restart-ends-sessions`). Never read here; `storeKeepSessionsOn` writes it for an earlier build.
    static let keepSessionsRunningKey = "keepSessionsRunning"
    static let skipPermissionsKey = "skipPermissions"
    static let skipDeletePromptKey = "skipDeletePrompt"
    static let screenAccessKey = "screenAccess"
    static let messagesKey = "messagesBetweenSessions"
    static let messagesMacsKey = "messagesBetweenMacs"
    static let watchesStartAutomationsKey = "watchesStartAutomations"
    /// What the running Varnick last decided of this Mac taking messages from other Macs, for the relay to put in a hello (`PeerIdentity.messagesState`).
    nonisolated static let messagesMacsReadyKey = "messagesMacsReady"
    nonisolated static let messagesMacsReasonKey = "messagesMacsReason"
    static let relevanceFilterOnKey = "relevanceFilterOn"
    static let relevanceFilterKey = "relevanceFilter"
    static let defaultFontSize: Double = 12.5
    static let defaultProjectFolders = ["~/Projects"]
    static let fontRange: ClosedRange<Double> = 9...24

    @Published var skipPermissions: Bool { didSet { defaults.set(skipPermissions, forKey: Self.skipPermissionsKey) } }
    /// Sessions that start skipping permissions also skip Claude Code's delete prompt (`ClaudeSession.launchClaude`). Off for every install, no migration.
    @Published var skipDeletePrompt: Bool { didSet { defaults.set(skipDeletePrompt, forKey: Self.skipDeletePromptKey) } }
    /// Gives the Claude sessions started or restarted while it is on the look, point, click, type, drag and window tools (`ScreenAccess`); off until
    /// turned on. Read at every call, so turning it off stops running sessions too. Independent of Point at the screen.
    @Published var screenAccess: Bool { didSet { defaults.set(screenAccess, forKey: Self.screenAccessKey) } }
    /// Messages between sessions (option 01 of `sessions-cant-reach-each-other-reliably`): off by default. On, new Claude panes load Varnick's channel and list
    /// `send` once the checklist's rows pass (`MessagesSetup`). Read at each pane start and at every `send` call, so turning it off stops new panes and
    /// refuses a running pane's sends.
    @Published var messagesBetweenSessions: Bool { didSet { defaults.set(messagesBetweenSessions, forKey: Self.messagesKey) } }
    /// Also between my Macs and hosts (option 02 and option 07 of `sessions-cant-reach-each-other-reliably`): needs Messages between sessions. On, this Mac sends to and takes messages from the
    /// sessions of paired Macs that are ready too. Read at every `send` and every message from another Mac.
    @Published var messagesBetweenMacs: Bool { didSet { defaults.set(messagesBetweenMacs, forKey: Self.messagesMacsKey) } }
    /// Watches may start an automation's run (ADR 0054): off until the user turns it on, and never for an automation whose run would skip permission checks. A
    /// watch whose session is gone starts the automation it names with its held events in a file, once per batch. Read at every start, so turning it off stops it
    /// at once; it is the one step by which something outside the user's own screens starts a run (ADR 0040's "Run now stays the user's").
    @Published var watchesStartAutomations: Bool { didSet { defaults.set(watchesStartAutomations, forKey: Self.watchesStartAutomationsKey) } }
    /// The apps that have sent a message to the session they were opened beside (option 02 of `apps-cant-message-their-session`), for Settings › Apps: the app's folder with
    /// links resolved, its name, where it lives and when it last sent. An entry stays until the user removes it from the list. This Mac's alone, never synced. Scratch from
    /// Varnick's catalog is never in it: it speaks with no switch (ADR 0059), and what an earlier build stored for it is dropped at launch (`forgetAppsSpeakingByDefault`).
    @Published var appsThatMessaged: [AppMessenger] { didSet { defaults.set(try? JSONEncoder().encode(appsThatMessaged), forKey: Self.appsThatMessagedKey) } }
    /// The folders marked "Speaks for me" in Settings › Apps: a marked app's messages from the user's own screens are the user's own words. Only that switch writes it.
    @Published var appsSpeakingForMe: [String] { didSet { defaults.set(appsSpeakingForMe, forKey: Self.appsSpeakingForMeKey) } }
    /// The marks that also let an app name any session (`--to`): written with `appsSpeakingForMe` by the same switch. A mark made before an app could name a session
    /// is only in the other list, so it reaches what it was made for, the session beside the app, until the user turns the switch off and on.
    @Published var appsSpeakingToAnySession: [String] { didSet { defaults.set(appsSpeakingToAnySession, forKey: Self.appsSpeakingToAnySessionKey) } }
    static let appsSpeakingToAnySessionKey = "appsSpeakingToAnySession"
    static let appsThatMessagedKey = "appsThatMessaged"
    static let appsSpeakingForMeKey = "appsSpeakingForMe"
    /// The projects' secret destinations a page has asked for on this Mac (ADR 0060), for Settings › Apps: each as it was written when asked for. An entry stays until the
    /// user removes it. This Mac's alone, never synced.
    @Published var secretDestinationsAsked: [SecretDestinationAsk] { didSet { defaults.set(try? JSONEncoder().encode(secretDestinationsAsked), forKey: Self.secretDestinationsAskedKey) } }
    /// The projects' secret destinations the user allowed in Settings › Apps, each by its project, id and every word of its entry: a secret field hands a value to a
    /// project's command only when it is here as it is written now. Only that switch writes it.
    @Published var secretDestinationsAllowed: [AppSecret.Allowance] { didSet { defaults.set(try? JSONEncoder().encode(secretDestinationsAllowed), forKey: Self.secretDestinationsAllowedKey) } }
    static let secretDestinationsAskedKey = "secretDestinationsAsked"
    static let secretDestinationsAllowedKey = "secretDestinationsAllowed"
    /// This launch found the retired Automations switch stored off. Read once by `startAutomations`; never stored.
    let automationsWereOff: Bool
    /// Runs the Phone page's server in zmx (ADR 0011, `PhonePageServer`); off by default. Varnick applies it at launch and
    /// when it changes.
    @Published var servePhonePage: Bool { didSet { defaults.set(servePhonePage, forKey: Self.servePhonePageKey) } }
    static let servePhonePageKey = "servePhonePage"
    /// Set the first time the global hotkey (`ShortcutAction.toggleLauncher`) is pressed, never by the menu bar icon: until then the empty panel says the hotkey and the
    /// icon open it (`LauncherModel.showsFirstRunHint`). Not published: it only decides what the launcher shows the next time it opens.
    static let hotkeyUsedKey = "hotkeyUsed"
    var hotkeyUsed: Bool {
        get { defaults.bool(forKey: Self.hotkeyUsedKey) }
        set { defaults.set(newValue, forKey: Self.hotkeyUsedKey) }
    }
    /// Whether the welcome card was dismissed for good (`LauncherModel.showsWelcome`): absent until the first launch decides (`storeWelcomeAtLaunch`). Not published: it only
    /// decides whether the card is up when the launcher next opens.
    static let welcomeDismissedKey = "welcomeDismissed"
    var welcomeDismissed: Bool? {
        get { defaults.object(forKey: Self.welcomeDismissedKey) as? Bool }
        set { defaults.set(newValue, forKey: Self.welcomeDismissedKey) }
    }
    /// Experimental: "Answer with Varnick's own steps (Jev)", off by default and absent reads off. Off, the voice session answers Hey Varnick; on, the
    /// older pipeline does and the voice session is off. It replaced `voiceSessionOn`, never read now: ADR 0042's amendment says why.
    @Published var ownStepsOn: Bool { didSet { defaults.set(ownStepsOn, forKey: Self.ownStepsOnKey) } }
    static let ownStepsOnKey = "ownStepsOn"
    /// Whether the voice session answers spoken requests: the default, and the opposite of `ownStepsOn`.
    var voiceSessionOn: Bool { !ownStepsOn }
    /// Searched for git repos to start a session in (`#name`); `~` allowed.
    @Published var projectFolders: [String] { didSet { defaults.set(projectFolders, forKey: "projectFolders") } }
    @Published var fontSize: Double { didSet { defaults.set(fontSize, forKey: "terminalFontSize") } }
    /// What the tab strip does with tabs that don't fit (Settings › Claude); absent reads as Shrink.
    @Published var tabOverflow: TabOverflow { didSet { defaults.set(tabOverflow.rawValue, forKey: "tabOverflow") } }
    /// Settings › Notifications, "Notify me when a session…" (`SessionNotifier`): a dialog, question, plan or MCP request waits on me; a turn is done;
    /// a turn stops on an error. Each is on unless switched off.
    @Published var notifyNeedsMe: Bool { didSet { defaults.set(notifyNeedsMe, forKey: "notifyNeedsMe") } }
    @Published var notifyDone: Bool { didSet { defaults.set(notifyDone, forKey: "notifyDone") } }
    @Published var notifyError: Bool { didSet { defaults.set(notifyError, forKey: "notifyError") } }
    /// "Sends me a message" (option 04 of `phone-page-is-only-a-browser-tab`): the session itself told me something, through `notify` or Claude Code's PushNotification.
    @Published var notifyMessages: Bool { didSet { defaults.set(notifyMessages, forKey: "notifyMessages") } }
    /// "Show banners" (option 03 of `sessions-finish-unnoticed`): a notice also gets a macOS banner, in the installed app only (`NoticeBanners`). On unless switched off: it is
    /// all on this Mac, and macOS asks its own permission before the first one shows.
    @Published var notifyBanners: Bool {
        didSet {
            defaults.set(notifyBanners, forKey: "notifyBanners")
            if !notifyBanners { NoticeBanners.shared.withdrawAll() }
        }
    }
    /// "Offer to report a crash" (vn-report): at the launch after a crash, Varnick offers to open a prefilled GitHub issue with a summary of macOS's crash report, shown in full first.
    /// On unless switched off, since it reads one local file and sends nothing: only the button opens a page, in the browser. Never an automatic report.
    @Published var offerCrashReports: Bool { didSet { defaults.set(offerCrashReports, forKey: "offerCrashReports") } }
    /// The modification date of the newest crash report already offered (or found unreadable), so a report is offered once until a later crash rewrites it; nil before any.
    var crashOfferedThrough: Date? {
        get { (defaults.object(forKey: "crashOfferedThrough") as? Double).map(Date.init(timeIntervalSince1970:)) }
        set { defaults.set(newValue?.timeIntervalSince1970, forKey: "crashOfferedThrough") }
    }
    /// When the last launch looked for a crash report (`ProblemReporting.offerLastCrash`, which stores it at every launch, with the offer on or off): a report older than it is from an
    /// earlier run, so it is never offered. nil until a launch of a build that has this stores one.
    var lastLaunchAt: Date? {
        get { (defaults.object(forKey: "lastLaunchAt") as? Double).map(Date.init(timeIntervalSince1970:)) }
        set { defaults.set(newValue?.timeIntervalSince1970, forKey: "lastLaunchAt") }
    }
    var noticeSwitches: NoticeSwitches { NoticeSwitches(needsMe: notifyNeedsMe, done: notifyDone, error: notifyError, messages: notifyMessages) }
    /// Voice Varnick speaks in (an `AVSpeechSynthesisVoice` identifier); empty is the system voice.
    /// With an ElevenLabs voice chosen it is the fallback voice, spoken when ElevenLabs fails (ADR 0033).
    @Published var voice: String { didSet { defaults.set(voice, forKey: "voice") } }
    /// The ElevenLabs voice's id Varnick speaks in; empty means the installed voice `voice` speaks. Kept when the key is removed.
    @Published var elevenLabsVoice: String { didSet { defaults.set(elevenLabsVoice, forKey: "elevenLabsVoice") } }
    /// The account's voices as last fetched, shown meanwhile and offline.
    @Published private(set) var elevenLabsVoices: [ElevenLabs.Voice] {
        didSet { defaults.set(try? JSONEncoder().encode(elevenLabsVoices), forKey: "elevenLabsVoices") }
    }
    /// The last ElevenLabs failure, a line's or the voice list's, whichever came later; shown under the Voice picker, in memory only.
    /// A line that plays from ElevenLabs clears it, and a fetched list clears it only if the list's failure put it there.
    @Published private(set) var elevenLabsNote: String?
    private var elevenLabsNoteIsFromList = false
    /// Answers a mic phrase that starts "Hey Varnick" aloud, while Listening is on (ADR 0015); off until turned on.
    @Published var heyVarnick: Bool { didSet { defaults.set(heyVarnick, forKey: "heyVarnick") } }
    /// Keeps what the mic and the Mac's audio hear, while Listening is on, as audio files on this Mac (`SavedAudio`); off until
    /// turned on.
    @Published var saveAudio: Bool { didSet { defaults.set(saveAudio, forKey: "saveAudio") } }
    /// Has ElevenLabs' Scribe v2 turn the audio of a spoken request into text, beside Apple's transcriber, whose text is used when Scribe's isn't back in
    /// time (ADR 0047); off until turned on. This Mac's Hey Varnick and the Voice mode of a phone on this Mac's page both follow it. Absent reads off.
    @Published var transcribeRequests: Bool { didSet { defaults.set(transcribeRequests, forKey: "transcribeRequests") } }
    /// The names Scribe is told to listen for, one a line, after "Varnick" (`Transcription.keyterms`).
    @Published var transcriptionNames: String { didSet { defaults.set(transcriptionNames, forKey: "transcriptionNames") } }
    /// The last Scribe failure, shown under the switch; in memory only, cleared by the next text Scribe returns.
    @Published private(set) var transcriptionNote: String?
    /// Lets a spoken request point at the screen: Varnick reads the focused window's controls and draws an arrow (ADR 0019); off
    /// until turned on. `screenPointingOn` says whether its other conditions hold too.
    @Published var pointAtScreen: Bool { didSet { defaults.set(pointAtScreen, forKey: "pointAtScreen") } }
    /// Answers from the web what a spoken request's pages, bookmarks and sessions can't, through the user's own Claude Code (listening-never-answers,
    /// options 06 and 07); off until turned on, and turning it on is the consent. `webAnswersOn` says whether its other conditions hold too.
    @Published var answerFromWeb: Bool { didSet { defaults.set(answerFromWeb, forKey: "answerFromWeb") } }
    /// Only changed bindings are stored; nil means deliberately unbound.
    @Published private(set) var overrides: [ShortcutAction: KeyCombo?] { didSet { saveOverrides() } }
    /// Saved bindings of the actions this build has removed (`removedShortcuts`): not used, and written back as they were, so a build that still has the action finds the key the person set.
    private var retainedShortcuts: [String: KeyCombo?] = [:]
    private static let removedShortcuts: Set<String> = ["pinLauncher", "bringWindowsForward", "toggleProjects", "previousProject", "nextProject", "outline"]
    /// Action waiting for its new shortcut; the next key press is captured for it.
    @Published var recording: ShortcutAction?
    /// Whether search also finds by meaning, and whether the minute sync embeds (Settings › Search); on for everyone
    /// who has never touched it. Vectors already stored stay while it is off.
    @Published var semanticSearch: Bool { didSet { defaults.set(semanticSearch, forKey: "semanticSearch") } }
    /// Whether the minute sync has Text generation write a summary of each block of a session's exchanges, so a search for what the session is
    /// about finds it, and a title for a session with no name of its own (Settings › Search, ADR 0050, 0051); on for everyone who has never touched it, and only with Semantic search on.
    @Published var sessionSummaries: Bool { didSet { defaults.set(sessionSummaries, forKey: "sessionSummaries") } }
    /// Where Search embeddings run (Settings › Models), and the model server's address and model for Server (ADR 0014).
    @Published var searchEmbeddingsRunOn: ModelRunOn { didSet { defaults.set(searchEmbeddingsRunOn.rawValue, forKey: "searchEmbeddingsRunOn") } }
    @Published var embeddingServerAddress: String { didSet { defaults.set(embeddingServerAddress, forKey: "embeddingServer") } }
    @Published var embeddingServerModel: String { didSet { defaults.set(embeddingServerModel, forKey: "embeddingServerModel") } }
    /// Where Text generation runs (Settings › Models), and the model server's address and model for Server. Absent reads as Claude
    /// Code (ADR 0029); `storeTextGenerationIfAbsent` keeps the installs that already answer with this Mac's model on `local`.
    @Published var textGenerationRunOn: TextRunOn { didSet { defaults.set(textGenerationRunOn.rawValue, forKey: Self.textGenerationRunOnKey) } }
    static let textGenerationRunOnKey = "textGenerationRunOn"
    @Published var textGenerationServerAddress: String { didSet { defaults.set(textGenerationServerAddress, forKey: "textGenerationServer") } }
    @Published var textGenerationServerModel: String { didSet { defaults.set(textGenerationServerModel, forKey: "textGenerationServerModel") } }
    /// Whether the relevance filter runs (Settings › Search). Searches read it each time, so a change applies to the next search.
    /// While neither this nor `relevanceFilter` is stored it is on only with a TypeSafe key, and not stored.
    @Published var relevanceFilterOn: Bool {
        didSet { if !workingOutFilterSwitch { defaults.set(relevanceFilterOn, forKey: Self.relevanceFilterOnKey) } }
    }
    private var workingOutFilterSwitch = false
    /// Who judges it (Settings › Models); kept while the filter is off.
    @Published var relevanceFilter: RelevanceBackend {
        didSet {
            defaults.set(relevanceFilter.rawValue, forKey: Self.relevanceFilterKey)
            // The old `off` is overwritten here, and the switch's state is only derived from it while unsaved.
            if defaults.object(forKey: Self.relevanceFilterOnKey) == nil { defaults.set(relevanceFilterOn, forKey: Self.relevanceFilterOnKey) }
        }
    }
    /// TypeSafe key for the relevance filter: the Keychain (Settings › Models), else
    /// TYPESAFE_API_KEY from the environment or, in a checkout, `.env`. Never stored in UserDefaults.
    @Published private(set) var typesafeKey: String?
    @Published private(set) var typesafeKeyInKeychain: Bool
    @Published private(set) var typesafeKeyError: String?
    private static let typesafeAccount = "TYPESAFE_API_KEY"
    /// The optional key for a model server (Settings › Models › Keys): the Keychain only, no `.env`, and not kept in memory;
    /// `ModelServer` reads it when it sends a request.
    @Published private(set) var modelServerKeyInKeychain: Bool
    @Published private(set) var modelServerKeyError: String?
    /// The ElevenLabs key (Settings › Models › Keys): the Keychain only, no `.env` or environment, and not kept in memory;
    /// `ElevenLabs` reads it when it sends a request.
    @Published private(set) var elevenLabsKeyInKeychain: Bool
    @Published private(set) var elevenLabsKeyError: String?
    static let defaultEmbeddingServerModel = Embedder.modelKey

    /// Whether Varnick's lines go to ElevenLabs: a voice is chosen and a key is saved. Otherwise the installed voice speaks and
    /// nothing is sent.
    var speaksInElevenLabs: Bool { !elevenLabsVoice.isEmpty && elevenLabsKeyInKeychain }

    /// Whether the audio of a spoken request is sent to ElevenLabs' Scribe v2 beside Apple's transcriber (ADR 0047): the switch is on and a key is
    /// saved. Voice mode on the phone follows this Mac's switch.
    var transcribesInElevenLabs: Bool { transcribeRequests && elevenLabsKeyInKeychain }

    /// The judge the next search uses; nil is no filter. VARNICK_EVAL_FILTER (typesafe, local, off) overrides
    /// both settings, so `--search-eval` can compare filters without writing them.
    var activeRelevanceFilter: RelevanceBackend? {
        let chosen = relevanceFilterOn ? relevanceFilter : nil
        switch ProcessInfo.processInfo.environment["VARNICK_EVAL_FILTER"] {
        case "off": return nil
        case let name?: return RelevanceBackend(rawValue: name) ?? chosen
        case nil: return chosen
        }
    }

    /// The TypeSafe key while the relevance filter is on TypeSafe: the gate of Jev's choice of where to look and of which element to
    /// point at (ADR 0016, 0019).
    var typesafeGateKey: String? {
        activeRelevanceFilter == .typesafe ? typesafeKey : nil
    }

    /// Whether a spoken request may go to the screen: the switch, Hey Varnick and the gate, and only with Varnick's own steps on (the voice session
    /// has the screen tools itself). When false the decide questions have no screen in them, and the switch acts as off.
    var screenPointingOn: Bool {
        pointAtScreen && heyVarnick && typesafeGateKey != nil && !voiceSessionOn
    }

    /// Whether a spoken request may be answered from the web: the switch, Hey Varnick and the filter on TypeSafe with a key, and not the voice
    /// session, whose web is its own. Claude Code
    /// being found and logged in is checked when a request needs it, since it can change.
    var webAnswersOn: Bool {
        answerFromWeb && heyVarnick && typesafeGateKey != nil && !voiceSessionOn
    }

    /// Where the next search or sync embeds. VARNICK_EMBEDDINGS overrides the settings in every process, the app included:
    /// `local`, `server` (the saved address), or an address (`http…`), which is that server with the saved model.
    var activeEmbeddings: ServerChoice {
        Self.choice(env: "VARNICK_EMBEDDINGS", saved: searchEmbeddingsRunOn, address: embeddingServerAddress,
                    model: embeddingServerModel, defaultModel: Self.defaultEmbeddingServerModel)
    }

    /// Where the next text is written, overridden by VARNICK_TEXT_GENERATION the same way, and by `claude`: Claude Code.
    var activeTextGeneration: TextChoice {
        let server = Self.choice(env: "VARNICK_TEXT_GENERATION", saved: .local, address: textGenerationServerAddress,
                                 model: textGenerationServerModel, defaultModel: ServerGenerator.defaultModel)
        switch ProcessInfo.processInfo.environment["VARNICK_TEXT_GENERATION"]?.trimmingCharacters(in: .whitespaces) {
        case "claude": return (.claude, server.address, server.model)
        case "local": return (.local, server.address, server.model)
        case "server": return (.server, server.address, server.model)
        case let given? where given.lowercased().hasPrefix("http"): return (.server, server.address, server.model)
        default: return (textGenerationRunOn, server.address, server.model)
        }
    }

    private static func choice(env: String, saved: ModelRunOn, address: String, model: String, defaultModel: String) -> ServerChoice {
        let address = address.trimmingCharacters(in: .whitespaces)
        let model = model.trimmingCharacters(in: .whitespaces).isEmpty ? defaultModel : model.trimmingCharacters(in: .whitespaces)
        switch ProcessInfo.processInfo.environment[env]?.trimmingCharacters(in: .whitespaces) {
        case "local": return (.local, address, model)
        case "server": return (.server, address, model)
        case let given? where given.lowercased().hasPrefix("http"): return (.server, given, model)
        default: return (saved, address, model)
        }
    }

    private let defaults = UserDefaults.standard

    /// Stores Skip permissions once when absent: on if a sessions file exists (an install from before the default
    /// changed), else off. Runs at the start of `applicationDidFinishLaunching`, before `makeModel` (see where-it-breaks).
    static func storeSkipPermissionsIfAbsent() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: skipPermissionsKey) == nil else { return }
        defaults.set(FileManager.default.fileExists(atPath: SessionStore.fileURL.path), forKey: skipPermissionsKey)
    }

    /// Decides the welcome card at launch (`FirstRun.welcomeAtLaunch`) and stores what it says. An earlier install is told by the sessions file or the `skipPermissions` default
    /// (`storeSkipPermissionsIfAbsent`, which every earlier launch ran), both read here before that function stores its own: runs first in `applicationDidFinishLaunching`.
    static func storeWelcomeAtLaunch() {
        let defaults = UserDefaults.standard
        let prior = defaults.object(forKey: skipPermissionsKey) != nil || FileManager.default.fileExists(atPath: SessionStore.fileURL.path)
        let launch = FirstRun.welcomeAtLaunch(dismissed: defaults.object(forKey: welcomeDismissedKey) as? Bool, hasPriorState: prior)
        if let store = launch.store { defaults.set(store, forKey: welcomeDismissedKey) }
    }

    /// Stores `local` once for an install that never chose Text generation but already answers with Gemma (Hey Varnick on, or Gemma
    /// installed): Claude Code is the default for new installs only. Runs beside `storeSkipPermissionsIfAbsent`.
    static func storeTextGenerationIfAbsent() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: textGenerationRunOnKey) == nil else { return }
        if defaults.bool(forKey: "heyVarnick") || TextGenerator.isInstalled {
            defaults.set(TextRunOn.local.rawValue, forKey: textGenerationRunOnKey)
        }
    }

    /// Stores the retired Keep sessions running switch as on, at every launch, beside `storeSkipPermissionsIfAbsent`. Nothing here reads it, but an earlier build
    /// reads it absent as off and its launch sweep then ends every session: stored on, going back a version keeps them.
    static func storeKeepSessionsOn() {
        UserDefaults.standard.set(true, forKey: keepSessionsRunningKey)
    }

    private var neitherRelevanceKeyStored: Bool {
        defaults.object(forKey: Self.relevanceFilterOnKey) == nil && defaults.string(forKey: Self.relevanceFilterKey) == nil
    }

    private init() {
        skipPermissions = defaults.object(forKey: Self.skipPermissionsKey) as? Bool ?? false
        skipDeletePrompt = defaults.bool(forKey: Self.skipDeletePromptKey)
        screenAccess = defaults.bool(forKey: Self.screenAccessKey)
        messagesBetweenSessions = defaults.bool(forKey: Self.messagesKey)
        messagesBetweenMacs = defaults.bool(forKey: Self.messagesMacsKey)
        watchesStartAutomations = defaults.bool(forKey: Self.watchesStartAutomationsKey)
        let messengers = defaults.data(forKey: Self.appsThatMessagedKey).flatMap { try? JSONDecoder().decode([AppMessenger].self, from: $0) } ?? []
        appsThatMessaged = messengers
        // A mark is only ever set on a listed app, so one with no entry (a list that couldn't be read) is a mark the user can't see or take back: it is not kept.
        let marked = (defaults.stringArray(forKey: Self.appsSpeakingForMeKey) ?? []).filter { folder in messengers.contains { $0.folder == folder } }
        appsSpeakingForMe = marked
        appsSpeakingToAnySession = (defaults.stringArray(forKey: Self.appsSpeakingToAnySessionKey) ?? []).filter { marked.contains($0) }
        let asked = defaults.data(forKey: Self.secretDestinationsAskedKey).flatMap { try? JSONDecoder().decode([SecretDestinationAsk].self, from: $0) } ?? []
        secretDestinationsAsked = asked
        // An allowance is only ever set on a listed destination, as it is listed: one with no such entry is one the user can't see or take back, and is not kept.
        secretDestinationsAllowed = (defaults.data(forKey: Self.secretDestinationsAllowedKey).flatMap { try? JSONDecoder().decode([AppSecret.Allowance].self, from: $0) } ?? [])
            .filter { allowance in asked.contains { $0.allowance == allowance } }
        servePhonePage = defaults.bool(forKey: Self.servePhonePageKey)
        // The retired Outline switch (`outlineOn`, read by builds up to 2026-12-08, when the Outline went): left in the defaults unread, so an older build still finds it.
        // The retired Pages in Chromium switch (read by builds up to 2026-11-13, when WebKit's page path went): dropped, never carried over. With no fallback there is
        // no switch; the one way to keep the engine from starting is `ChromiumEngine.offKey`, which only the user writes.
        defaults.removeObject(forKey: "pagesInChromium")
        // The retired Tasks switch (read by builds up to 2026-11-12): dropped, never carried over.
        defaults.removeObject(forKey: "tasksOn")
        // The retired Problems board switch (read by builds up to 2026-11-13): dropped, never carried over.
        defaults.removeObject(forKey: "problemsBoard")
        ownStepsOn = defaults.bool(forKey: Self.ownStepsOnKey)
        // The retired voice session switch (read by builds up to 2026-10-17): dropped, never carried over.
        defaults.removeObject(forKey: "voiceSessionOn")
        // The retired Panel access and Sessions can open panes switches (read by builds up to 2026-10-17): dropped, and not carried over (ClaudeSession.launchClaude says who gets the sets now).
        defaults.removeObject(forKey: "panelAccess")
        defaults.removeObject(forKey: "sessionsOpenPanes")
        // The retired Automations switch (read by builds up to 2026-10-29): dropped, and not carried over (ADR 0040's amendment of that date).
        // Stored off, its automations restart their clocks at this launch (`startAutomations`); stored on, or never stored, they keep theirs.
        automationsWereOff = defaults.object(forKey: "automationsOn") as? Bool == false
        defaults.removeObject(forKey: "automationsOn")
        projectFolders = defaults.stringArray(forKey: "projectFolders") ?? Self.defaultProjectFolders
        fontSize = defaults.object(forKey: "terminalFontSize") as? Double ?? Self.defaultFontSize
        tabOverflow = defaults.string(forKey: "tabOverflow").flatMap(TabOverflow.init) ?? .shrink
        notifyNeedsMe = defaults.object(forKey: "notifyNeedsMe") as? Bool ?? true
        notifyDone = defaults.object(forKey: "notifyDone") as? Bool ?? true
        notifyError = defaults.object(forKey: "notifyError") as? Bool ?? true
        notifyMessages = defaults.object(forKey: "notifyMessages") as? Bool ?? true
        notifyBanners = defaults.object(forKey: "notifyBanners") as? Bool ?? true
        offerCrashReports = defaults.object(forKey: "offerCrashReports") as? Bool ?? true
        voice = defaults.string(forKey: "voice") ?? ""
        elevenLabsVoice = defaults.string(forKey: "elevenLabsVoice") ?? ""
        elevenLabsVoices = defaults.data(forKey: "elevenLabsVoices")
            .flatMap { try? JSONDecoder().decode([ElevenLabs.Voice].self, from: $0) } ?? []
        heyVarnick = defaults.bool(forKey: "heyVarnick")
        saveAudio = defaults.bool(forKey: "saveAudio")
        transcribeRequests = defaults.bool(forKey: "transcribeRequests")
        transcriptionNames = defaults.string(forKey: "transcriptionNames") ?? ""
        pointAtScreen = defaults.bool(forKey: "pointAtScreen")
        answerFromWeb = defaults.bool(forKey: "answerFromWeb")
        semanticSearch = defaults.object(forKey: "semanticSearch") as? Bool ?? true
        sessionSummaries = defaults.object(forKey: "sessionSummaries") as? Bool ?? true
        searchEmbeddingsRunOn = defaults.string(forKey: "searchEmbeddingsRunOn").flatMap(ModelRunOn.init) ?? .local
        embeddingServerAddress = defaults.string(forKey: "embeddingServer") ?? ""
        embeddingServerModel = defaults.string(forKey: "embeddingServerModel") ?? Self.defaultEmbeddingServerModel
        textGenerationRunOn = defaults.string(forKey: Self.textGenerationRunOnKey).flatMap(TextRunOn.init) ?? .claude
        textGenerationServerAddress = defaults.string(forKey: "textGenerationServer") ?? ""
        textGenerationServerModel = defaults.string(forKey: "textGenerationServerModel") ?? ServerGenerator.defaultModel
        modelServerKeyInKeychain = Keychain.exists(ModelServer.keyAccount)
        elevenLabsKeyInKeychain = Keychain.exists(ElevenLabs.keyAccount)
        let storedKey = Keychain.read(Self.typesafeAccount)
        typesafeKeyInKeychain = storedKey != nil
        let key = storedKey ?? Self.typesafeKeyFromEnvironment()
        typesafeKey = key
        // `relevanceFilter` once held `off`: that reads as the switch off with TypeSafe chosen. With neither key
        // stored the switch is on only when there is a TypeSafe key, which is why the key is read first.
        let storedFilter = defaults.string(forKey: Self.relevanceFilterKey)
        relevanceFilter = storedFilter.flatMap(RelevanceBackend.init) ?? .typesafe
        relevanceFilterOn = defaults.object(forKey: Self.relevanceFilterOnKey) as? Bool
            ?? (storedFilter.map { $0 != "off" } ?? (key != nil))
        var stored = defaults.data(forKey: "shortcuts")
            .flatMap { try? JSONDecoder().decode([String: KeyCombo?].self, from: $0) } ?? [:]
        // The picker keys were `splitSideBySideOther` and `splitStackedOther` until 2026-12-03, when the plain split keys took over opening the picker. Binding an
        // Other action to a key unbound the plain one (`set`), so a saved Other combo beside an explicit nil for the plain action goes to the plain action;
        // otherwise no key would open that picker.
        for (plain, other) in [("splitSideBySide", "splitSideBySideOther"), ("splitStacked", "splitStackedOther")] {
            if case .some(.none) = stored[plain], case .some(.some(let combo)) = stored[other] { stored[plain] = combo }
        }
        retainedShortcuts = stored.filter { Self.removedShortcuts.contains($0.key) }
        overrides = Dictionary(uniqueKeysWithValues: stored.compactMap { key, combo in
            ShortcutAction(rawValue: key).map { ($0, combo) }
        })
    }

    private func saveOverrides() {
        let raw = retainedShortcuts.merging(Dictionary(uniqueKeysWithValues: overrides.map { ($0.key.rawValue, $0.value) })) { _, current in current }
        if let data = try? JSONEncoder().encode(raw) { defaults.set(data, forKey: "shortcuts") }
    }

    /// Empty removes the saved key, falling back to TYPESAFE_API_KEY or `.env` if there is one.
    func setTypesafeKey(_ key: String) {
        typesafeKeyError = nil
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            Keychain.delete(Self.typesafeAccount)
            typesafeKeyInKeychain = false
            typesafeKey = Self.typesafeKeyFromEnvironment()
            workOutRelevanceFilterOn()
            return
        }
        do {
            try Keychain.save(key, for: Self.typesafeAccount)
            typesafeKeyInKeychain = true
            typesafeKey = key
            workOutRelevanceFilterOn()
        } catch {
            typesafeKeyError = error.localizedDescription
        }
    }

    /// Empty removes the saved key.
    func setModelServerKey(_ key: String) {
        modelServerKeyError = nil
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            Keychain.delete(ModelServer.keyAccount)
            modelServerKeyInKeychain = false
            return
        }
        do {
            try Keychain.save(key, for: ModelServer.keyAccount)
            modelServerKeyInKeychain = true
        } catch {
            modelServerKeyError = error.localizedDescription
        }
    }

    /// Empty removes the saved key; the chosen voice stays, and the installed voice speaks until a key is saved again.
    func setElevenLabsKey(_ key: String) {
        elevenLabsKeyError = nil
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            Keychain.delete(ElevenLabs.keyAccount)
            elevenLabsKeyInKeychain = false
            elevenLabsNote = nil
            transcriptionNote = nil
            return
        }
        do {
            try Keychain.save(key, for: ElevenLabs.keyAccount)
            elevenLabsKeyInKeychain = true
            elevenLabsNote = nil
            transcriptionNote = nil
            Task { await refreshElevenLabsVoices() }
        } catch {
            elevenLabsKeyError = error.localizedDescription
        }
    }

    /// Fetches the account's voices (the network wait is off the main actor) and keeps them. A failure leaves the last list and says
    /// why under the Voice picker.
    func refreshElevenLabsVoices() async {
        guard elevenLabsKeyInKeychain else { return }
        do {
            let voices = try await ElevenLabs.voices()
            guard !Task.isCancelled else { return }
            elevenLabsVoices = voices
            if elevenLabsNoteIsFromList { elevenLabsNote = nil }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, elevenLabsKeyInKeychain else { return }
            noteElevenLabs((error as? ElevenLabs.Failure)?.note ?? "ElevenLabs not answering", fromList: true)
        }
    }

    /// Sets, or with nil clears, `transcriptionNote`.
    func noteTranscription(_ note: String?) {
        if transcriptionNote != note { transcriptionNote = note }
    }

    /// Sets, or with nil clears, `elevenLabsNote`.
    func noteElevenLabs(_ note: String?, fromList: Bool = false) {
        elevenLabsNote = note
        elevenLabsNoteIsFromList = fromList && note != nil
    }

    /// While neither relevance key is stored, a key added or removed in Settings moves the switch with it, so a new
    /// user who adds a key sees the filter on without a restart. Not stored: the switch's own change does that.
    private func workOutRelevanceFilterOn() {
        guard neitherRelevanceKeyStored else { return }
        workingOutFilterSwitch = true
        relevanceFilterOn = typesafeKey != nil
        workingOutFilterSwitch = false
    }

    /// `.env` is read only from a checkout; the installed app takes the key from the Keychain or the environment.
    private static func typesafeKeyFromEnvironment() -> String? {
        Reranker.loadAPIKey(env: ProcessInfo.processInfo.environment,
                            directory: LaunchSnapshot.checkout == nil ? nil : FileManager.default.currentDirectoryPath)
    }

    func combo(_ action: ShortcutAction) -> KeyCombo? {
        if let override = overrides[action] { return override }
        // A default added after users bound keys leaves a key they already gave another action to it.
        if action.yieldsDefaultToUserKeys, overrides.contains(where: { $0.key != action && $0.value == action.defaultCombo }) { return nil }
        return action.defaultCombo
    }

    func isDefault(_ action: ShortcutAction) -> Bool { overrides[action] == nil }

    /// Binds `combo` to `action`; any other action using it is unbound, so one key
    /// never does two things.
    func set(_ action: ShortcutAction, _ combo: KeyCombo?) {
        var next = overrides
        if let combo {
            for other in ShortcutAction.allCases where other != action && self.combo(other) == combo {
                next[other] = .some(nil)
            }
        }
        next[action] = combo == action.defaultCombo ? nil : .some(combo)
        overrides = next
    }

    func reset(_ action: ShortcutAction) {
        // Taking the default back may steal it from whatever was rebound to it.
        set(action, action.defaultCombo)
    }

    func resetAllShortcuts() { overrides = [:] }

    /// The local action for a key press. ⌘= also answers to ⌘+ (⇧=), the way it's labelled.
    func action(for event: NSEvent) -> ShortcutAction? { action(for: KeyCombo(event)) }

    /// The shortcut a key would run, as Varnick's key monitor matches it (`keys` asks this before it presses one).
    func action(for pressed: KeyCombo) -> ShortcutAction? {
        let local = ShortcutAction.allCases.filter { !$0.isGlobal }
        if let hit = local.first(where: { combo($0) == pressed }) { return hit }
        if pressed.flags.contains(.shift), Int(pressed.keyCode) == kVK_ANSI_Equal {
            let unshifted = KeyCombo(keyCode: kVK_ANSI_Equal, pressed.flags.subtracting(.shift))
            return local.first { combo($0) == unshifted }
        }
        return nil
    }

    /// Next key press while recording: esc cancels, ⌫ unbinds, a bare letter needs a modifier.
    func record(_ event: NSEvent) {
        guard let action = recording else { return }
        let pressed = KeyCombo(event)
        switch Int(event.keyCode) {
        case kVK_Escape where pressed.flags.isEmpty:
            break
        case kVK_Delete where pressed.flags.isEmpty, kVK_ForwardDelete where pressed.flags.isEmpty:
            set(action, nil)
        default:
            let isFunctionKey = KeyCombo.keyName(Int(event.keyCode)).hasPrefix("F") && KeyCombo.keyName(Int(event.keyCode)).count > 1
            guard !pressed.flags.isEmpty || isFunctionKey else { NSSound.beep(); return }
            set(action, pressed)
        }
        recording = nil
    }

    func adjustFont(_ delta: Double) {
        fontSize = min(Self.fontRange.upperBound, max(Self.fontRange.lowerBound, fontSize + delta))
    }
}

// MARK: - View

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    @ObservedObject var embedder: Embedder
    @ObservedObject var localReranker: LocalReranker
    @ObservedObject var textGenerator: TextGenerator
    @ObservedObject var embeddingServer: ModelServerState
    @ObservedObject var textGenerationServer: ModelServerState
    @ObservedObject var claudeCode: ClaudeCodeState
    /// The Resources tab's model (`LauncherModel.settingsResources`).
    @ObservedObject var resources: Resources
    let close: () -> Void
    /// Opens the Restart Varnick card (`LauncherModel.askRestart`): a restart without a build.
    let askRestart: () -> Void
    /// How many open panes run each app (`LauncherModel.openAppPanes`): turning a catalog app off is refused while any run it.
    let openAppPanes: () -> [String: Int]
    /// Settings › Automations lists this Mac's automations and runs them now (`LauncherModel`).
    let launcher: LauncherModel
    @State private var typesafeKeyDraft = ""
    @State private var modelServerKeyDraft = ""
    @State private var elevenLabsKeyDraft = ""
    /// Last section viewed, so Settings reopens where you left it.
    @AppStorage("settingsSection") private var sectionID = SettingsSection.claude.rawValue

    private var section: SettingsSection {
        // A section the sidebar doesn't list here (Updates, saved by an installed copy that shares these defaults) falls back to the first.
        SettingsSection(rawValue: sectionID).flatMap { SettingsSection.listed.contains($0) ? $0 : nil } ?? .claude
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "gearshape").foregroundStyle(.secondary)
                Text("Settings").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button(action: close) { KeyHint(label: "Close", keys: ["esc"]) }
                    .buttonStyle(.plain)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, Theme.gutter)
            .frame(height: LauncherModel.searchHeight)
            .background(WindowDragArea())
            Theme.hairline.frame(height: 1)

            HStack(spacing: 0) {
                sidebar
                Theme.hairline.frame(width: 1)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(section.title)
                                .font(.system(size: 20, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.top, 14)
                                .padding(.bottom, 6)
                            switch section {
                            case .claude:
                            SettingRow(title: "Project folders", detail: "Searched for git repos to start in with #name.") {
                                Text(settings.projectFolders.joined(separator: ", "))
                                    .font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1).truncationMode(.middle)
                                Button("Choose…") {
                                    let folders = pickFolders(multiple: true, from: settings.projectFolders.first ?? "~")
                                    if !folders.isEmpty {
                                        settings.projectFolders = folders.map { ($0 as NSString).abbreviatingWithTildeInPath }
                                    }
                                }
                                if settings.projectFolders != Settings.defaultProjectFolders {
                                    Button("Default") { settings.projectFolders = Settings.defaultProjectFolders }
                                }
                            }
                            SettingRow(title: "Skip permissions",
                                       detail: "Start sessions with --dangerously-skip-permissions: Claude runs tools without asking.") {
                                Toggle("", isOn: $settings.skipPermissions).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Skip the delete prompt too",
                                       detail: "Sessions that start skipping permissions, including an automation or task step set to Skip, also stop asking before rm on a path Claude Code can't resolve or that could be your home folder or the project's root, so rm -rf ~ can run unasked. It applies to sessions started after you turn it on. See Skip permissions in docs/privacy-and-security.md.") {
                                Toggle("", isOn: $settings.skipDeletePrompt).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Screen access",
                                       detail: "Sessions started or restarted while this is on can look at, point at, click, type into, drag and move windows on this Mac's screen, without asking first. What they see goes to Anthropic with the session, including pictures of a window or of the whole screen with what you typed (password fields are blacked out only in a window's picture). See Anthropic, through Screen access in docs/privacy-and-security.md, and SECURITY.md for the permissions every pane already has.") {
                                ScreenPermissionsView(askRestart: askRestart)
                                Toggle("", isOn: $settings.screenAccess).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            MessagesSection()
                            Text("Every Claude session can read and act in Varnick's panel and panes, with no switch: the board, any terminal's screen, the panel's keys, and opening panes. See Anthropic, through Panel access in docs/privacy-and-security.md.")
                                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                            Text("Every Claude session can make, edit, switch and delete automations, which then run unattended on their cadence. See Anthropic, through Automations in docs/privacy-and-security.md.")
                                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                            if !Zmx.isAvailable {
                                Text(Zmx.missingNote)
                                    .font(.system(size: 11.5)).foregroundStyle(.orange)
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                            }
                            if ResourceFolder.current.inBundle { OpenAtLoginRow() }
                            SettingRow(title: "Offer to report a crash",
                                       detail: "After a crash, the next launch asks once whether to open a GitHub issue with a summary of macOS's crash report: the exception, the top frames and the versions, with no user name or paths, shown in full first. Varnick sends nothing itself; the page opens in your browser and you submit it on GitHub. See Reporting a problem or a crash in docs/privacy-and-security.md.") {
                                Toggle("", isOn: $settings.offerCrashReports).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Text size", detail: "Terminal font size in points.") {
                                Button { settings.adjustFont(-0.5) } label: { Image(systemName: "minus") }
                                Text(String(format: "%.1f", settings.fontSize))
                                    .font(.system(size: 12).monospacedDigit())
                                    .frame(width: 34)
                                Button { settings.adjustFont(0.5) } label: { Image(systemName: "plus") }
                                if settings.fontSize != Settings.defaultFontSize {
                                    Button("Default") { settings.fontSize = Settings.defaultFontSize }
                                }
                            }
                            SettingRow(title: "Tabs that don't fit",
                                       detail: "When more tabs are open than fit across the top. Shrink narrows them together, down to 140 points; Fixed width makes every tab 180 points; Wrap lets them flow onto up to three rows. The rest go behind a +N chip that lists them.") {
                                Picker("", selection: $settings.tabOverflow) {
                                    ForEach(TabOverflow.allCases) { Text($0.title).tag($0) }
                                }
                                .labelsHidden().pickerStyle(.segmented).frame(width: 260)
                            }
                            case .notifications:
                            SectionLabel(text: "Notify me when a session…")
                            SettingRow(title: "Needs me",
                                       detail: "Claude waits on a permission dialog, a question, a plan to approve or an MCP server's request. The menu bar icon gets an orange dot, a sound plays and the menu lists the session; choosing it opens the pane. Never for the pane you are looking at, or for a session another Mac controls.") {
                                Toggle("", isOn: $settings.notifyNeedsMe).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Is done",
                                       detail: "A turn ended and no background agents, teammates, workflows or shells are still running. A softer sound; stopping Claude with Esc gives none.") {
                                Toggle("", isOn: $settings.notifyDone).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Stops on an error",
                                       detail: "A turn ended on an API error such as a rate limit. The notice says which kind when this Mac can tell.") {
                                Toggle("", isOn: $settings.notifyError).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Sends me a message",
                                       detail: "The session tells you something itself, through its notify tool or Claude Code's own push notification (\"notify me when the tests pass\"). The louder sound and the orange dot; at most one alert a minute for a session, and the menu line shows the message's title. A turn that ends right after a message adds no second notice.") {
                                Toggle("", isOn: $settings.notifyMessages).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            NoticeBannersRow(settings: settings)
                            Button("Phones and other devices that get these: Settings › Peers") { sectionID = SettingsSection.peers.rawValue }
                                .buttonStyle(.link)
                                .font(.system(size: 12))
                                .padding(.horizontal, 14).padding(.vertical, 6)
                            case .automations:
                            AutomationsSettingsView(store: launcher.automations, runStore: launcher.taskRuns, model: launcher)
                            case .apps:
                            AppsSettingsView(openAppPanes: openAppPanes)
                            case .search:
                            SettingRow(title: "Semantic search",
                                       detail: "Also finds pages and sessions by meaning, not only matching words. Runs on \(embeddingsPlace).") {
                                if settings.semanticSearch, let need = embedderNeed {
                                    modelsLink(need)
                                }
                                Toggle("", isOn: $settings.semanticSearch).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Session summaries",
                                       detail: "With Semantic search on, has Text generation write one or two sentences on what each stretch of six exchanges of a Claude session is about, so a search for its topic finds it, and a title for a session that has no name. It sends those exchanges' prompts and Claude's replies, less tables, links and long numbers, to whoever writes the text (Settings › Models): Anthropic with Claude Code, the server with a server, nobody with this Mac. Details in docs/privacy-and-security.md, Session summaries and titles.") {
                                Toggle("", isOn: $settings.sessionSummaries).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            SettingRow(title: "Relevance filter",
                                       detail: "On a ? search, after you pause typing, moves the results that match what you meant to the top. Runs on \(settings.relevanceFilter.place).") {
                                if settings.relevanceFilterOn, let need = relevanceNeed {
                                    modelsLink(need)
                                }
                                Toggle("", isOn: $settings.relevanceFilterOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            case .listening:
                            SettingRow(title: "Hey Varnick",
                                       detail: settings.ownStepsOn ? "While Listening is on, say \"Hey Varnick\" and ask for a page, a bookmark or a Claude session. It is answering with Varnick's own steps (Settings › Experimental), not through the voice session, which is off; what that sends is described there."
                                       : "While Listening is on, say \"Hey Varnick\", ask anything you would ask Claude and end with \"over\": a hidden Claude Code session in Home answers out loud, and Voice mode then takes every line until a quiet minute or its shortcut. It runs with permissions skipped, so anything the microphone hears, here or on your phone, a TV or another voice included, can run commands on this Mac, and it all goes to Anthropic on your Claude plan. Details are in docs/privacy-and-security.md, and Settings › Experimental swaps it for Varnick's own steps.") {
                                VStack(alignment: .trailing, spacing: 4) {
                                    if Listener.shared.state.isUnavailable {
                                        Text(Listener.shared.state.note ?? "Needs macOS 26").font(.system(size: 12)).foregroundStyle(.orange)
                                    } else if settings.ownStepsOn {
                                        if let need = textGenerationNeed {
                                            modelsLink(need)
                                        } else if textGenerationFallsBack {
                                            modelsLink("Using this Mac's model")
                                        }
                                    } else if settings.heyVarnick, let need = voiceSessionNeed {
                                        // Hey Varnick says the same when it is asked; it never falls back to the other steps.
                                        Text(need).font(.system(size: 12)).foregroundStyle(.orange).multilineTextAlignment(.trailing)
                                    }
                                    if !settings.ownStepsOn { VoiceSessionShowButton(host: launcher.voiceSession) }
                                }
                                Toggle("", isOn: $settings.heyVarnick).labelsHidden().toggleStyle(.switch).controlSize(.small)
                                    .disabled(!settings.heyVarnick && (Listener.shared.state.isUnavailable || (settings.ownStepsOn && textGenerationNeed != nil)))
                            }
                            SettingRow(title: "Save audio",
                                       detail: "While Listening is on, saves what the microphone and the Mac's audio hear, other people on calls included, as 15-minute files in \(SavedAudio.displayPath)/<day>/, so you can test voice recognition on real calls. Nothing is sent anywhere or deleted: remove the files yourself. Takes effect the next time Listening starts.") {
                                Toggle("", isOn: $settings.saveAudio).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            ScreenRecordingsRow()
                            SettingRow(title: "Voice",
                                       detail: "What Varnick speaks in. An ElevenLabs voice sends every line Varnick speaks to ElevenLabs, answers included, which can repeat words of your request and name your pages, sessions and folders; the voices installed on this Mac send nothing.") {
                                VStack(alignment: .trailing, spacing: 4) {
                                    if !settings.elevenLabsKeyInKeychain {
                                        Button("ElevenLabs voices: add a key in Settings › Models") { sectionID = SettingsSection.models.rawValue }
                                            .buttonStyle(.link)
                                            .font(.system(size: 12))
                                    }
                                    VoicePicker(settings: settings)
                                    if let note = settings.elevenLabsNote {
                                        Text(note).font(.system(size: 12)).foregroundStyle(.orange).multilineTextAlignment(.trailing)
                                    }
                                }
                            }
                            // With no key the installed voice is the main voice, and the Voice row above is its picker.
                            if settings.speaksInElevenLabs {
                                SettingRow(title: "Fallback voice", detail: "Speaks on this Mac when ElevenLabs fails or is slow.") {
                                    InstalledVoicePicker(settings: settings)
                                }
                            }
                            SettingRow(title: "Transcribe requests with ElevenLabs",
                                       detail: "Sends the audio of each request, from Hey Varnick here and from Voice mode on a phone using this Mac, to ElevenLabs' Scribe v2 as well as Apple's transcriber, whose text is used when Scribe's is slow or fails. Anything else the microphone hears in those seconds goes too, ElevenLabs keeps it under its policy, and it is billed by the minute; the key needs the Speech to Text permission, and docs/privacy-and-security.md (ElevenLabs) has the rest.") {
                                VStack(alignment: .trailing, spacing: 4) {
                                    if !settings.elevenLabsKeyInKeychain {
                                        Button("Add an ElevenLabs key in Settings › Models") { sectionID = SettingsSection.models.rawValue }
                                            .buttonStyle(.link)
                                            .font(.system(size: 12))
                                    }
                                    if let note = settings.transcriptionNote {
                                        Text(note).font(.system(size: 12)).foregroundStyle(.orange).multilineTextAlignment(.trailing)
                                    }
                                }
                                Toggle("", isOn: $settings.transcribeRequests).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            if settings.transcribeRequests {
                                SettingRow(title: "Names to listen for",
                                           detail: "One a line: the names Varnick gets wrong. \"Varnick\" is always listened for.") {
                                    TextField("Priya\nMount Wilson", text: $settings.transcriptionNames, axis: .vertical)
                                        .textFieldStyle(.roundedBorder)
                                        .lineLimit(2...6)
                                        .frame(width: 200)
                                }
                            }
                            case .peers:
                            PeersSettingsView()
                            case .models:
                            SettingRow(title: "Search embeddings",
                                       detail: "Qwen3-Embedding 0.6B. Semantic search uses it to find pages and sessions by meaning. It is the only choice: another model would mean embedding the whole archive again.") {
                                Picker("", selection: $settings.searchEmbeddingsRunOn) {
                                    ForEach(ModelRunOn.allCases) { Text($0.title).tag($0) }
                                }
                                .labelsHidden().pickerStyle(.segmented).frame(width: 240)
                            }
                            switch settings.searchEmbeddingsRunOn {
                            case .server:
                                ServerSettingRow(
                                    detail: "Sends your searches, the words of what you ask out loud with Hey Varnick, the prompts you type in the panel, and the text of your pages and Claude sessions (titles, sites, descriptions, search terms and prompts, with Claude's last reply to each, your paired Macs' too) to \(ModelServer.name(of: settings.embeddingServerAddress) ?? "the server below"), over your tailnet.",
                                    addressPlaceholder: "http://linux-box:11434", address: $settings.embeddingServerAddress,
                                    model: $settings.embeddingServerModel, server: embeddingServer)
                            case .local:
                            SettingRow(title: "On this Mac",
                                       detail: "8-bit, runs on this Mac after a one-time \(Embedder.downloadSize) download.") {
                                switch embedder.state {
                                case .unavailable:
                                    Text("Needs mlx.metallib: build with make").font(.system(size: 12)).foregroundStyle(.orange)
                                case .missing:
                                    Button("Download") { Task { await embedder.download() } }
                                case .downloading(let fraction):
                                    ProgressView(value: fraction).frame(width: 120)
                                    Text("\(Int(fraction * 100))%")
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 34, alignment: .trailing)
                                case .ready:
                                    Text("Installed").font(.system(size: 12)).foregroundStyle(.secondary)
                                case .failed(let message):
                                    Text(message).font(.system(size: 12)).foregroundStyle(.orange)
                                        .lineLimit(1).truncationMode(.tail)
                                    Button("Retry") { Task { await embedder.download() } }
                                }
                            }
                            }
                            SettingRow(title: "Relevance filter",
                                       detail: "Judges which of the top 20 results of a ? search, or of a request to Hey Varnick, match what it is after.") {
                                Picker("", selection: $settings.relevanceFilter) {
                                    ForEach(RelevanceBackend.allCases) { Text($0.title).tag($0) }
                                }
                                .labelsHidden().pickerStyle(.segmented).frame(width: 240)
                            }
                            switch settings.relevanceFilter {
                            case .typesafe:
                                SettingRow(title: "TypeSafe",
                                           detail: "Sends your search and the titles, sites and descriptions (not full addresses) of the top 20 results to TypeSafe, and the same for Hey Varnick's words and results. With Point at the screen on, a request about the screen sends the window's title and visible text instead. With On this Mac, or the filter off, nothing goes to TypeSafe; see TypeSafe in docs/privacy-and-security.md.") {
                                    if settings.typesafeKeyInKeychain {
                                        Text("Key saved").font(.system(size: 12)).foregroundStyle(.secondary)
                                    } else if settings.typesafeKey != nil {
                                        envKeyNote
                                    } else {
                                        Text("Needs a key").font(.system(size: 12)).foregroundStyle(.orange)
                                    }
                                }
                            case .local:
                                SettingRow(title: "On this Mac",
                                           detail: "A model trained on your own history judges the results. Nothing is sent anywhere.") {
                                    if let error = localReranker.importError {
                                        Text(error).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(1).truncationMode(.tail)
                                    }
                                    switch localReranker.state {
                                    case .unavailable:
                                        Text("Needs mlx.metallib: build with make").font(.system(size: 12)).foregroundStyle(.orange)
                                    case .missing:
                                        chooseCheckpointButton
                                    case .importing:
                                        ProgressView().controlSize(.small)
                                        Text("Importing…").font(.system(size: 12)).foregroundStyle(.secondary)
                                    case .ready:
                                        Text("Installed").font(.system(size: 12)).foregroundStyle(.secondary)
                                        chooseCheckpointButton
                                    case .failed(let message):
                                        Text(message).font(.system(size: 12)).foregroundStyle(.orange)
                                            .lineLimit(1).truncationMode(.tail)
                                        Button("Retry") { Task { await localReranker.retry() } }
                                        chooseCheckpointButton
                                    }
                                }
                            }
                            SettingRow(title: "Text generation",
                                       detail: "Writes short text for Varnick's features, such as Hey Varnick's answers.") {
                                Picker("", selection: $settings.textGenerationRunOn) {
                                    ForEach(TextRunOn.allCases) { Text($0.title).tag($0) }
                                }
                                .labelsHidden().pickerStyle(.segmented).frame(width: 330)
                            }
                            switch settings.textGenerationRunOn {
                            case .claude:
                                ClaudeCodeSettingRow(
                                    detail: "Runs your own Claude Code on your Claude subscription, with Claude Haiku: no tools, none of your settings, hooks, plugins, CLAUDE.md or memory, and no transcript saved. With Hey Varnick on, Anthropic gets what you ask out loud and the kind, title, site or folder, date and description of the few results it reads (for a Claude session, its prompts, your paired Macs' too). Each answer counts toward your plan's usage limits.",
                                    state: claudeCode)
                                gemmaRow(title: "Fallback on this Mac",
                                         detail: "Writes the text when Claude Code can't: claude missing or logged out, offline, at your plan's limit, or too slow. Gemma 4 E2B, 4-bit, runs on this Mac and sends nothing. Optional: a one-time \(TextGenerator.downloadSize) download, and about 2.5 GB of memory while in use, freed after 10 idle minutes.")
                            case .server:
                                ServerSettingRow(
                                    detail: "With Hey Varnick on, \(ModelServer.name(of: settings.textGenerationServerAddress) ?? "the server below") gets, over your tailnet, what you ask out loud and the kind, title, site or folder, date and description of the few results it reads (for a Claude session, its prompts, your paired Macs' too).",
                                    addressPlaceholder: "http://linux-box:8080", address: $settings.textGenerationServerAddress,
                                    model: $settings.textGenerationServerModel, server: textGenerationServer)
                            case .local:
                                gemmaRow(title: "On this Mac",
                                         detail: "Gemma 4 E2B, 4-bit, runs on this Mac and sends nothing. One-time \(TextGenerator.downloadSize) download. Uses about 2.5 GB of memory while in use, freed after 10 idle minutes.")
                            }
                            SectionLabel(text: "Keys")
                            SettingRow(title: "TypeSafe",
                                       detail: "Used by the relevance filter when it runs on TypeSafe, for searches and for Hey Varnick, which also uses it to choose where to look. Kept in the macOS Keychain.") {
                                if let error = settings.typesafeKeyError {
                                    Text(error).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(1).truncationMode(.tail)
                                }
                                if settings.typesafeKeyInKeychain {
                                    Button("Remove key") { settings.setTypesafeKey("") }
                                } else {
                                    if settings.typesafeKey != nil { envKeyNote }
                                    SecureField("TypeSafe API key", text: $typesafeKeyDraft)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 170)
                                        .onSubmit { saveTypesafeKey() }
                                    Button("Save") { saveTypesafeKey() }
                                        .disabled(typesafeKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            SettingRow(title: "Model server",
                                       detail: "Sent to a model server that asks for one, whichever role it serves. A headless host's embedding service doesn't.") {
                                if let error = settings.modelServerKeyError {
                                    Text(error).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(1).truncationMode(.tail)
                                }
                                if settings.modelServerKeyInKeychain {
                                    Text("Key saved").font(.system(size: 12)).foregroundStyle(.secondary)
                                    Button("Remove key") { settings.setModelServerKey("") }
                                } else {
                                    SecureField("Model server key", text: $modelServerKeyDraft)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 170)
                                        .onSubmit { saveModelServerKey() }
                                    Button("Save") { saveModelServerKey() }
                                        .disabled(modelServerKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            SettingRow(title: "ElevenLabs",
                                       detail: "Speaks Hey Varnick's answers in an ElevenLabs voice and can transcribe your requests, both chosen in Settings › Listening. The key needs the Text to Speech and Voices Read permissions, and Speech to Text for transcription, and is kept in the macOS Keychain. With it saved, Varnick asks ElevenLabs for your voices, sending only the key.") {
                                if let error = settings.elevenLabsKeyError {
                                    Text(error).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(1).truncationMode(.tail)
                                }
                                if settings.elevenLabsKeyInKeychain {
                                    Text("Key saved").font(.system(size: 12)).foregroundStyle(.secondary)
                                    Button("Remove key") { settings.setElevenLabsKey("") }
                                } else {
                                    SecureField("ElevenLabs API key", text: $elevenLabsKeyDraft)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 170)
                                        .onSubmit { saveElevenLabsKey() }
                                    Button("Save") { saveElevenLabsKey() }
                                        .disabled(elevenLabsKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            case .shortcuts:
                            ForEach(groups, id: \.self) { group in
                                SectionLabel(text: group)
                                ForEach(ShortcutAction.allCases.filter { $0.group == group }) { action in
                                    ShortcutRow(action: action, settings: settings)
                                }
                            }
                            HStack {
                                Text("Click a shortcut, then press the new keys. esc cancels, ⌫ clears.")
                                    .font(.system(size: 11.5)).foregroundStyle(.tertiary)
                                Spacer()
                                Button("Restore default shortcuts") { settings.resetAllShortcuts() }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            case .resources:
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 14) {
                                    KeyHint(label: "Select", keys: ["↑", "↓"])
                                    ResourcesHints()
                                }
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 14)
                                ResourcesTable(resources: resources, scrolls: false)
                            }
                            // It measures only while this tab shows (`Resources.settingsTab`).
                            .onAppear { resources.settingsTab(shown: true) }
                            .onDisappear { resources.settingsTab(shown: false) }
                            case .updates:
                            UpdatesRow()
                            case .experimental:
                            SettingRow(title: "Answer with Varnick's own steps (Jev)",
                                       detail: "Hey Varnick answers with Varnick's own steps instead of the Claude Code voice session: it searches your history, bookmarks and sessions, answers out loud and opens nothing. Your words, your projects and the top results go to TypeSafe when the relevance filter is on TypeSafe with a key, to Anthropic to write the answer (and to judge the results without TypeSafe) when Text generation is on Claude Code, and spoken answers to ElevenLabs if you chose its voice. With the filter On this Mac nothing goes to TypeSafe and results are judged here; see docs/privacy-and-security.md.") {
                                if settings.ownStepsOn, !settings.heyVarnick {
                                    Text("Needs Hey Varnick").font(.system(size: 12)).foregroundStyle(.orange)
                                }
                                Toggle("", isOn: $settings.ownStepsOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                            if settings.ownStepsOn {
                            SettingRow(title: "Point at the screen",
                                       detail: "Ask \"Hey Varnick, where's the Allow button\" and Varnick draws an arrow on it, reading the window (and a picture of it, never saved or sent) on this Mac. Needs the relevance filter on TypeSafe with a key: your words, the window's title and its short visible text (which can include something you typed) go there, with the panel's names when it is open. A rebuild may need both permissions again, and every pane's session and shell gets them too (SECURITY.md).") {
                                // Above the permissions in one column, at its natural width: beside them the note would get no width.
                                VStack(alignment: .trailing, spacing: 6) {
                                    if !settings.heyVarnick {
                                        Text("Needs Hey Varnick").font(.system(size: 12)).foregroundStyle(.orange)
                                    } else if !typesafeGateOpen {
                                        Button("Needs the filter on TypeSafe: Settings › Search") { sectionID = SettingsSection.search.rawValue }
                                            .buttonStyle(.link)
                                            .font(.system(size: 12))
                                    }
                                    ScreenPermissionsView(askRestart: askRestart)
                                }
                                .fixedSize()
                                Toggle("", isOn: $settings.pointAtScreen).labelsHidden().toggleStyle(.switch).controlSize(.small)
                                    .disabled(!settings.pointAtScreen && (!settings.heyVarnick || !typesafeGateOpen))
                            }
                            SettingRow(title: "Answer from the web",
                                       detail: "What your pages, bookmarks and sessions can't answer, such as when a shop opens, your own Claude Code answers from the web on your plan, saying where the answer came from. Your words and today's date go to Anthropic and Claude's search words to its search provider; nothing of your history, bookmarks, sessions or screen goes. A request that names a project or is only a time is never asked of the web.") {
                                VStack(alignment: .trailing, spacing: 4) {
                                    if !settings.heyVarnick {
                                        Text("Needs Hey Varnick").font(.system(size: 12)).foregroundStyle(.orange)
                                    } else if !typesafeGateOpen {
                                        Button("Needs the filter on TypeSafe: Settings › Search") { sectionID = SettingsSection.search.rawValue }
                                            .buttonStyle(.link)
                                            .font(.system(size: 12))
                                    } else if !claudeCode.loginPassed {
                                        Text("Needs Claude Code: open a Claude pane and log in").font(.system(size: 12)).foregroundStyle(.orange)
                                    }
                                }
                                Toggle("", isOn: $settings.answerFromWeb).labelsHidden().toggleStyle(.switch).controlSize(.small)
                                    .disabled(!settings.answerFromWeb && (!settings.heyVarnick || !typesafeGateOpen || !claudeCode.loginPassed))
                            }
                            }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                    }
                    // Settings › Resources: the selected tab scrolls into view in this page's own scroll view.
                    .onChange(of: resources.selection) { _, id in
                        if let id { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) } }
                    }
                }
            }
        }
        .controlSize(.small)
        // Models and Listening show whether Claude Code is found and logged in (a local check, nothing sent), as they appear and when it is
        // chosen; so does Experimental while Varnick's own steps are on (Answer from the web needs it). Listening needs it for the voice session.
        .task(id: "\(sectionID) \(settings.textGenerationRunOn.rawValue) \(settings.ownStepsOn)") {
            guard section == .listening || (section == .experimental && settings.ownStepsOn) || (settings.textGenerationRunOn == .claude && section == .models) else { return }
            await claudeCode.prepareForUse()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 2) {
            ForEach(SettingsSection.listed) { item in
                let selected = item == section
                Button { sectionID = item.rawValue } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.symbol).frame(width: 18)
                        Text(item.title).font(.system(size: 13, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(selected ? Color.accentColor : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(8)
        .frame(width: 180)
    }

    /// What is missing before a feature can run, in the words of the link; nil once its model is installed.
    private func modelNeed(ready: Bool, settingUp: Bool) -> String? {
        ready ? nil : settingUp ? "Setting up" : "Needs a model"
    }

    private var embedderNeed: String? {
        switch settings.searchEmbeddingsRunOn {
        case .local: return modelNeed(ready: embedder.isReady, settingUp: embedder.state.isDownloading)
        case .server:
            return serverNeed(address: settings.embeddingServerAddress, state: embeddingServer, fallsBack: embedder.isReady)
        }
    }

    /// What Text generation lacks before Varnick's own steps can answer: Claude Code found and logged in or this Mac's model installed, this Mac's model
    /// installed, or a server that passed its Check.
    private var textGenerationNeed: String? {
        switch settings.textGenerationRunOn {
        case .claude:
            if claudeCode.loginPassed || textGenerator.isReady { return nil }
            switch claudeCode.status {
            case .notChecked, .checking: return "Setting up"
            default: return "Needs Claude Code"
            }
        case .local: return modelNeed(ready: textGenerator.isReady, settingUp: textGenerator.state.isDownloading)
        case .server: return serverNeed(address: settings.textGenerationServerAddress, state: textGenerationServer, fallsBack: false)
        }
    }

    /// What the voice session lacks before it can answer, shown beside Hey Varnick: what `VoiceSessionHost.preflight` refuses on after Hey Varnick, in its order.
    private var voiceSessionNeed: String? {
        if !Zmx.isAvailable { return "Needs zmx: build with make" }
        if ClaudeTrust.skipPermissionsAccepted() == false {
            return "Needs skip-permissions mode accepted: run claude --dangerously-skip-permissions once in a pane and accept"
        }
        if !claudeCode.loginPassed { return "Needs Claude Code: open a Claude pane and log in" }
        return nil
    }

    /// Claude Code failed and this Mac's model answers meanwhile: said beside Hey Varnick, as Search embeddings says it.
    private var textGenerationFallsBack: Bool {
        settings.ownStepsOn && settings.textGenerationRunOn == .claude && claudeCode.isResting && textGenerator.isReady
    }

    /// This Mac's model: the download and the installed state, as the On this Mac choice and Claude Code's fallback both show them.
    private func gemmaRow(title: String, detail: String) -> some View {
        SettingRow(title: title, detail: detail) {
            switch textGenerator.state {
            case .unavailable:
                Text("Needs mlx.metallib: build with make").font(.system(size: 12)).foregroundStyle(.orange)
            case .missing:
                Button("Download") { Task { await textGenerator.download() } }
            case .downloading(let fraction):
                ProgressView(value: fraction).frame(width: 120)
                Text("\(Int(fraction * 100))%")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            case .ready:
                Text("Installed").font(.system(size: 12)).foregroundStyle(.secondary)
            case .failed(let message):
                Text(message).font(.system(size: 12)).foregroundStyle(.orange)
                    .lineLimit(1).truncationMode(.tail)
                if textGenerator.failedToLoad {
                    Button("Retry") { Task { await textGenerator.retry() } }
                    Button("Download again") { Task { await textGenerator.download() } }
                } else {
                    Button("Retry") { Task { await textGenerator.download() } }
                }
            }
        }
    }

    /// A role's link while it runs on a server; nil once the server passed. `fallsBack`: this Mac's model answers meanwhile.
    private func serverNeed(address: String, state: ModelServerState, fallsBack: Bool) -> String? {
        guard !address.trimmingCharacters(in: .whitespaces).isEmpty else { return "Needs a server" }
        switch state.status {
        case .notChecked: return "Not checked yet"
        case .checking: return "Setting up"
        case .checked(let verdict): return verdict.kind == .passed ? nil : fallsBack ? "Using this Mac's model" : "Needs a server"
        }
    }

    /// Where Search embeddings run, for "Runs on …".
    private var embeddingsPlace: String {
        settings.searchEmbeddingsRunOn == .local ? "this Mac" : ModelServer.name(of: settings.embeddingServerAddress) ?? "the server"
    }

    /// For the judge Settings › Models has chosen.
    private var relevanceNeed: String? {
        switch settings.relevanceFilter {
        case .typesafe: settings.typesafeKey == nil ? "Needs a key" : nil
        case .local: modelNeed(ready: localReranker.isReady, settingUp: localReranker.state == .importing)
        }
    }

    /// The relevance filter is on TypeSafe with a key. Point at the screen (only Jev chooses the element) and Answer from the web (the
    /// judge's verdict decides what goes) can be turned on only with it.
    private var typesafeGateOpen: Bool { settings.typesafeGateKey != nil }

    /// The TypeSafe key comes from the environment or `.env`.
    private var envKeyNote: some View {
        Text("Key from .env").font(.system(size: 12)).foregroundStyle(.secondary)
            .help("TYPESAFE_API_KEY from the environment or .env. Save it under Keys to keep it in the Keychain instead.")
    }

    /// A feature that is on but not set up says what's missing and takes you to Models.
    private func modelsLink(_ need: String) -> some View {
        Button("\(need): Settings › Models") { sectionID = SettingsSection.models.rawValue }
            .buttonStyle(.link)
            .font(.system(size: 12))
    }

    /// Imports a checkpoint folder once; Varnick keeps its own copy.
    private var chooseCheckpointButton: some View {
        Button("Choose…") {
            if let path = pickFolders(multiple: false, from: "~").first {
                Task { await localReranker.importCheckpoint(from: URL(fileURLWithPath: path)) }
            }
        }
    }

    private func saveTypesafeKey() {
        guard !typesafeKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        settings.setTypesafeKey(typesafeKeyDraft)
        typesafeKeyDraft = ""
    }

    private func saveModelServerKey() {
        guard !modelServerKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        settings.setModelServerKey(modelServerKeyDraft)
        modelServerKeyDraft = ""
    }

    private func saveElevenLabsKey() {
        guard !elevenLabsKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        settings.setElevenLabsKey(elevenLabsKeyDraft)
        elevenLabsKeyDraft = ""
    }

    private var groups: [String] {
        var seen: [String] = []
        for a in ShortcutAction.allCases where !seen.contains(a.group) { seen.append(a.group) }
        return seen
    }

    /// Folder picker over Settings; empty when cancelled.
    private func pickFolders(multiple: Bool, from start: String) -> [String] {
        // Settings is the overlay's: the keyboard goes back to it, whichever window it is over.
        let overlay = NSApp.windows.first { $0 is SearchOverlayWindow && $0.isVisible }
        defer { overlay?.makeKeyAndOrderFront(nil) }
        let open = NSOpenPanel()
        open.canChooseDirectories = true
        open.canChooseFiles = false
        open.allowsMultipleSelection = multiple
        open.level = .modalPanel   // above the floating launcher
        open.directoryURL = URL(fileURLWithPath: (start as NSString).expandingTildeInPath)
        guard open.runModal() == .OK else { return [] }
        return open.urls.map(\.path)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case claude, notifications, automations, apps, search, listening, peers, models, shortcuts, resources, updates, experimental

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// The sections the sidebar lists: Updates only in the installed app, the one that updates itself (a checkout has no updater, ADR 0052).
    static var listed: [SettingsSection] { allCases.filter { $0 != .updates || ResourceFolder.current.inBundle } }
    var symbol: String {
        switch self {
        case .claude: "sparkles"
        case .notifications: "bell"
        case .automations: "clock.arrow.circlepath"
        case .apps: CustomApp.defaultIcon
        case .search: "magnifyingglass"
        case .listening: "waveform"
        case .peers: "desktopcomputer"
        case .models: "cpu"
        case .shortcuts: "keyboard"
        case .resources: "memorychip"
        case .updates: "arrow.down.circle"
        case .experimental: "testtube.2"
        }
    }
}

/// Varnick's Accessibility and Screen Recording, with their Grant buttons: the permissions Point at the screen and Screen access both
/// need. One view for both rows, since the buttons' state (a Grant pressed, Varnick shown in Finder) is the process's, not a row's.
struct ScreenPermissionsView: View {
    /// Opens the Restart Varnick card (`LauncherModel.askRestart`): a Screen Recording grant applies after a restart.
    let askRestart: () -> Void
    /// Whether Varnick has Accessibility, checked while Settings shows it.
    @State private var accessibilityGranted = ScreenReader.isTrusted
    /// Whether Varnick has Screen Recording, for the text read from a picture of the window.
    @State private var screenRecordingGranted = ScreenText.hasAccess
    /// Varnick was shown in Finder by a Grant press in this process (`PermissionGrant.revealed`), for each permission.
    @State private var accessibilityRevealed = PermissionGrant.revealed.contains(.accessibility)
    @State private var screenRevealed = PermissionGrant.revealed.contains(.screenRecording)
    /// The Screen Recording Grant was pressed in this process (`ScreenText.grantAsked`).
    @State private var screenGrantAsked = ScreenText.grantAsked
    /// The widest a hint grows before it wraps.
    private static let hintWidth: CGFloat = 260

    var body: some View {
        // One column, each permission a line of status and buttons at their natural width, and the hints wrapping under it: in a row
        // beside the setting's long description the controls would otherwise be squeezed to "Gr…" and the status to a letter a line.
        VStack(alignment: .trailing, spacing: 6) {
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 6) {
                    Text(accessibilityGranted ? "Accessibility granted" : "Needs Accessibility")
                        .font(.system(size: 12))
                        .foregroundStyle(accessibilityGranted ? Color.secondary : Color.orange)
                    if !accessibilityGranted {
                        Button("Grant…") { ScreenReader.askForAccess() }
                    }
                }
                .fixedSize()
                if !accessibilityGranted, accessibilityRevealed {
                    hint(PermissionGrant.revealHint)
                }
            }
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 6) {
                    Text(screenRecordingGranted ? "Screen Recording granted" : "Needs Screen Recording")
                        .font(.system(size: 12))
                        .foregroundStyle(screenRecordingGranted ? Color.secondary : Color.orange)
                    if !screenRecordingGranted {
                        Button("Grant…") {
                            ScreenText.askForAccess()
                            screenGrantAsked = true
                        }
                        if screenGrantAsked {
                            Button("Restart Varnick") { askRestart() }
                        }
                    }
                }
                .fixedSize()
                if !screenRecordingGranted, screenGrantAsked {
                    if screenRevealed {
                        hint(PermissionGrant.revealHint)
                    }
                    hint("After switching it on, restart Varnick")
                }
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            accessibilityGranted = ScreenReader.isTrusted
            accessibilityRevealed = PermissionGrant.revealed.contains(.accessibility)
            screenRecordingGranted = ScreenText.hasAccess
            screenGrantAsked = ScreenText.grantAsked
            screenRevealed = PermissionGrant.revealed.contains(.screenRecording)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: Self.hintWidth, alignment: .trailing)
    }
}

/// Open at login, in the app only: a switch bound to `SMAppService.mainApp` (Login Items). Nothing is saved and nothing registers
/// until the switch is turned on; the status is re-read each second, so an approval in System Settings shows.
struct OpenAtLoginRow: View {
    @State private var status = SMAppService.mainApp.status
    /// What the last register or unregister threw; cleared by the next try.
    @State private var failure: String?
    /// The switch was turned on in this window: only then can "not found" be true. A copy never registered reads `.notFound` before that, and
    /// switching it on works (a clean virtual machine, 2026-12-01), so the warning waits for an attempt (`FirstRun.loginItemNote`).
    @State private var switchTried = false

    private var isOn: Bool { status == .enabled || status == .requiresApproval }

    private var note: FirstRun.LoginNote? {
        let words: FirstRun.LoginStatus = switch status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        default: .notRegistered
        }
        return FirstRun.loginItemNote(status: words, switchTried: switchTried)
    }

    var body: some View {
        SettingRow(title: "Open at login",
                   detail: "Starts Varnick when you log in to this Mac, through Login Items. Off until you turn it on.") {
            if let failure {
                Text(failure).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(2)
            } else if note == .needsApproval {
                Text("Needs approval in Login Items").font(.system(size: 12)).foregroundStyle(.orange)
                Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            } else if note == .notFound {
                Text("Login Items can't find this copy of Varnick").font(.system(size: 12)).foregroundStyle(.orange)
            }
            Toggle("", isOn: Binding(get: { isOn }, set: { change(to: $0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in status = SMAppService.mainApp.status }
    }

    private func change(to on: Bool) {
        failure = nil
        if on { switchTried = true }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            failure = error.localizedDescription
        }
        status = SMAppService.mainApp.status
    }
}

/// Sparkle's automatic-check switch, and Check now beside it (ADR 0052). An installed app only; a copy without the release's update key says so.
struct UpdatesRow: View {
    @State private var automatic = Updates.shared.automaticChecks

    var body: some View {
        SettingRow(title: "Updates",
                   detail: Updates.shared.isRunning
                    ? "On, Varnick asks GitHub once a day whether a newer build is out, and sends nothing about this Mac beyond what any web request carries. Nothing installs until you choose Install, and Varnick asks before it restarts. See Updates from GitHub in docs/privacy-and-security.md."
                    : Updates.shared.unavailableNote ?? "This copy doesn't look for updates.") {
            if Updates.shared.isRunning {
                Button("Check now") { Updates.shared.checkNow() }
                Toggle("", isOn: Binding(get: { automatic }, set: { Updates.shared.automaticChecks = $0; automatic = Updates.shared.automaticChecks }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        .onAppear { automatic = Updates.shared.automaticChecks }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if Updates.shared.isRunning { automatic = Updates.shared.automaticChecks }
        }
    }
}

struct SettingRow<Controls: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 16)
            HStack(spacing: 6) { controls }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

struct ShortcutRow: View {
    let action: ShortcutAction
    @ObservedObject var settings: Settings

    var body: some View {
        let recording = settings.recording == action
        HStack(spacing: 8) {
            Text(action.title).font(.system(size: 12.5))
            Spacer()
            if !settings.isDefault(action) {
                Button { settings.reset(action) } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(action.defaultCombo.map { "Back to \($0.label)" } ?? "Back to unbound")
            }
            Button { settings.recording = recording ? nil : action } label: {
                Group {
                    if recording {
                        Text("Type shortcut…").foregroundStyle(Color.accentColor)
                    } else if let combo = settings.combo(action) {
                        Text(combo.tokens.joined(separator: " "))
                    } else {
                        Text("None").foregroundStyle(.tertiary)
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .frame(minWidth: 110)
                .padding(.vertical, 4)
                .background(recording ? Color.accentColor.opacity(0.15) : Theme.tileFill,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
    }
}
