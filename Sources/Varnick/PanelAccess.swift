import AppKit
import Foundation
import VarnickPeer

// Panel access for sessions (ADR 0031), the running Varnick's half: the answers to the calls a pane's `Varnick --mcp` relays
// (`PanelMCP`). They are answered on the main actor from Varnick's own model, with no permission, no Accessibility and no posted event.
// What a session may be shown is in where-it-breaks.md, Panel access.

/// Why a call did nothing. The message is the session's to act on; the log names only the kind.
enum PanelRefusal: Error {
    case unreadable
    case versionDiffers
    case starting
    case noPane
    case controlled
    case unknownTool(String)
    /// An id this session was never given (or none was sent).
    case unknownID
    /// An id this session was given, of a pane or card that has since gone.
    case gone
    /// A call from a session started before the Problems board was removed: `show` with `view: problems` or `!problems`, `board_read` with `tab: problems`.
    case problemsRemoved
    /// The arguments are not ones the tool takes.
    case bad(String)
    /// A call that changed nothing, with the reason (`find_open` on a result with no tab to open).
    case refused(String)
    /// `keys` sent nothing, with the reason.
    case keysRefused(String)
    /// `keys` sent some of its characters and keys and then stopped, with the reason.
    case keysStopped(String, sent: PanelKeyCount, asked: PanelKeyCount)
    /// `tab_done` did not end the tab, with `TabDone`'s kind (the log's) and the words the session reads.
    case notDone(TabDone.Refusal, String)
    /// `send` did nothing, with `SendRules`' kind (the log's) and the words the session reads.
    case notSent(SendRules.Refusal)
    /// `send` to a pane on a paired Mac did nothing: the words (the Mac's refusal, or why it wasn't reached) and the log's kind.
    case macRefused(String, kind: String)
    /// A pane tool's refusal in a tab another machine controls: the same message, marked in the log.
    indirect case inControlledTab(PanelRefusal)

    @MainActor var message: String {
        switch self {
        case .unreadable: "Varnick couldn't read the request"
        case .versionDiffers: ScreenRefusal.restartThisSession
        case .starting: "Varnick is still starting"
        case .noPane: "No Claude session in Varnick's panes on this Mac has this pane id"
        case .controlled: "This session is shown as a card because another Mac or a device is in control of it, so it is not one of this Mac's panes to answer for"
        case .unknownTool(let name): "Unknown tool \(name)"
        case .unknownID: "No such id. Ids come from panel and board_read (s1… for panes and cards): read one of those first"
        case .gone: "gone: read again"
        case .problemsRemoved: "The Problems board was removed from Varnick: there is no Problems tab to show or read. The session board has Sessions and Runs"
        case .bad(let why): why
        case .refused(let why): "Nothing was changed: \(why)"
        case .keysRefused(let why): "Nothing was sent: \(why)"
        case .keysStopped(let why, let sent, let asked): "Stopped after sending \(sent.of(asked)): \(why)"
        case .notDone(_, let why): why
        case .notSent(let refusal): refusal.message
        case .macRefused(let words, _): words
        case .inControlledTab(let refusal): refusal.message
        }
    }

    /// Counts for the log: how far a `keys` call got, never what it pressed.
    var logCounts: String {
        if case .keysStopped(_, let sent, let asked) = self { return sent.of(asked) }
        if case .inControlledTab(let refusal) = self { return refusal.logCounts }
        return ""
    }

    var logKind: String {
        switch self {
        case .unreadable: "unreadable"
        case .versionDiffers: "version"
        case .starting: "starting"
        case .noPane: "no pane"
        case .controlled: "controlled"
        case .unknownTool: "unknown tool"
        case .unknownID: "unknown id"
        case .gone: "gone"
        case .problemsRemoved: "problems removed"
        case .bad: "bad arguments"
        case .refused: "refused"
        case .keysRefused: "keys refused"
        case .keysStopped: "keys stopped"
        case .notDone(let kind, _): "not done: " + kind.word
        case .notSent(let refusal): "not sent: " + refusal.word
        case .macRefused(_, let kind): "not sent: " + kind
        case .inControlledTab(let refusal): refusal.logKind + " controlled"
        }
    }
}

/// The ids of one kind that a pane has been given in the replies: `s1`, `s2`… for panes and cards (a card's id is a pane's, so they share
/// one table). The same target gets the same id at every read, and a new one the next number. A target that has since gone keeps its number.
struct PanelIDs<Target: Hashable> {
    let prefix: Character
    private var numbers: [Target: Int] = [:]
    private var targets: [Int: Target] = [:]
    private var last = 0

    init(prefix: Character) { self.prefix = prefix }

    mutating func id(for target: Target) -> String {
        if let number = numbers[target] { return "\(prefix)\(number)" }
        last += 1
        numbers[target] = last
        targets[last] = target
        return "\(prefix)\(last)"
    }

    /// What an id was given for; nil for one never given.
    func target(_ text: String) -> Target? {
        let word = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard word.hasPrefix(String(prefix)), let number = Int(word.dropFirst()) else { return nil }
        return targets[number]
    }
}

/// Answers the panel tools for the panes' sessions, on the main actor, and holds the id tables.
@MainActor
final class PanelAccess {
    static let shared = PanelAccess()

    /// How long after a key the user pressed in the panel `show` is refused: they are typing there.
    nonisolated static let typingQuiet: Duration = .seconds(2)
    private var lastKey: ContinuousClock.Instant?
    /// The address `find_open` last opened in the browser and when: asked again within a few seconds, it is not opened twice.
    var lastFoundPage: (address: String, at: ContinuousClock.Instant)?

    /// The panel's key monitor says a key came in. Only the time is kept, and only for the user's: one `keys` posted (`PanelKeys`, told by the
    /// stamp it gave the event, which survives a re-post) is not.
    func noteKey(_ event: NSEvent) {
        if isPosted(event) { return }
        lastKey = .now
        // A key typed with a tab showing goes to its focused pane: if a session opened that pane, it is the user's now.
        if let model = PeerManager.shared.model, model.showsTerminal, let pane = model.activeTab?.focused { model.userTook(pane) }
    }

    /// Whether `keys` made this key (or the copy `postEvent` hands on), by its stamp.
    func isPosted(_ event: NSEvent) -> Bool {
        postedStamps.contains { abs($0 - event.timestamp) < PanelKeys.stampTolerance }
    }

    /// The timestamps of the key-downs `keys` made, kept a minute so a copy of one posted again later is still known.
    var postedStamps: [TimeInterval] = []

    /// Whether the user pressed a key in the panel within `typingQuiet`.
    var userTypedRecently: Bool { lastKey.map { $0.duration(to: .now) < Self.typingQuiet } ?? false }

    /// Each calling pane's ids: held in memory only, kept for the pane's life, and dropped once it has gone.
    private var tables: [UUID: PanelIDs<UUID>] = [:]
    /// How many messages each sending pane has sent in the last minute (`SendRate`), held in memory only.
    var sendRates: [UUID: SendRate] = [:]
    /// The paired Mac a pane that sent this Mac a message is on, so the receiver's answer routes back even before the board lists that Mac's tab. In memory only.
    var remoteSenders: [UUID: String] = [:]

    // MARK: Ids

    /// `target`'s id in the calling pane's table.
    func id(for target: UUID, caller: UUID) -> String {
        tables[caller, default: PanelIDs(prefix: "s")].id(for: target)
    }

    /// The pane or card an id was given for in the calling pane's table; an id never given is refused.
    func target(_ text: String?, caller: UUID) throws -> UUID {
        guard let text, let found = tables[caller]?.target(text) else { throw PanelRefusal.unknownID }
        return found
    }

    // MARK: The call

    /// One panel request line from the socket, answered as one reply line.
    func answer(_ line: String) async -> String {
        let arrived = ContinuousClock.now
        var tool = "-"
        var action = ""
        var kind = "ok"
        var counts = ""
        var reply: ScreenReply
        do {
            guard let head = PeerJSON.decode(PanelRequestHead.self, from: line) else { throw PanelRefusal.unreadable }
            guard head.panel == PanelRequest.version else { throw PanelRefusal.versionDiffers }
            guard let request = PeerJSON.decode(PanelRequest.self, from: line) else { throw PanelRefusal.unreadable }
            tool = PanelMCP.names.contains(request.tool) || PaneMCP.names.contains(request.tool) || SendMCP.names.contains(request.tool) || WatchMCP.names.contains(request.tool) ? request.tool : "-"
            // The kind of pane asked for, from the fixed list: never the arguments' own words.
            if PaneMCP.names.contains(request.tool), let asked = OpenedPaneKind(rawValue: (request.args["kind"] ?? "").lowercased()) { action = " " + asked.rawValue }
            let done = try await run(request, arrived: arrived)
            action = done.action.map { " " + $0 } ?? ""
            // Counts only: the lines of the reply, never what they say.
            counts = done.counts ?? "\(done.text.split(separator: "\n", omittingEmptySubsequences: false).count) lines"
            reply = ScreenReply(text: done.text, isError: false)
        } catch let refusal as PanelRefusal {
            kind = refusal.logKind
            counts = refusal.logCounts
            reply = ScreenReply(text: refusal.message, isError: true)
        } catch {
            kind = "failed"
            reply = ScreenReply(text: "The call failed inside Varnick", isError: true)
        }
        // Only the tool, the action (one a view declares), the outcome's kind, durations and counts: never a title, a name, a screen's
        // text or the request's own words.
        NSLog("Varnick: panel %@%@ %@%@ [%.2f s]", tool, action, kind, counts.isEmpty ? "" : " (\(counts))", arrived.duration(to: .now).seconds)
        return PeerJSON.line(reply)
    }

    /// What a call did: the text the session reads, and the action when a view's `_act` made one.
    struct Answered {
        var text: String
        var action: String?
        /// The log's counts when they are not the reply's lines.
        var counts: String?
    }

    /// The tools that answer a session whose pane another machine controls, in a tab of this Mac: the pane tools (option 04 of
    /// `panes-open-only-by-hand-at-a-mac`; `tab_open` too, which adds a tab of this Mac's own, and `tab_done`, which ends one) and, at the user's word of 2026-10-17, the reads that only describe (`panel`, `board_read`, `pane_read`).
    /// Whatever presses a key or shows a view keeps the refusal: the card has no screen of its own to act on.
    /// `find` and `session_read` describe too (option 01 of `sessions-cant-search-sessions`); `find_open` adds a pane there, and refuses what would open on this Mac.
    static let answersControlled: Set<String> = [PaneMCP.open, PaneMCP.close, PaneMCP.tabOpen, PaneMCP.tabDone, PaneMCP.projectSearch, SendMCP.send, "panel", "\(BoardPanelView.name)_read", "\(PanePanelView.name)_read",
                                                 FindMCP.find, FindMCP.sessionRead, FindMCP.open]

    /// In order: Varnick starting, the pane, then the tool.
    private func run(_ request: PanelRequest, arrived: ContinuousClock.Instant) async throws -> Answered {
        guard let model = PeerManager.shared.model else { throw PanelRefusal.starting }
        // The watch tools answer a session another Mac or the phone controls: it runs on this Mac, so a watch's events reach it. `WatchCaller` is the rule, which
        // `make check-watches` tests; a view of a session that runs elsewhere is told so, not that it has no pane.
        var lifted = Self.answersControlled.contains(request.tool)
        switch WatchCaller.decide(tool: request.tool, caller: Self.watchCallerKind(request.pane, in: model)) {
        case .allowed: lifted = true
        case .refused(let words): throw PanelRefusal.bad(words)
        case .noPane: throw PanelRefusal.noPane
        case .notAWatchTool: break
        }
        let caller = try callingPane(request.pane, in: model, allowingControlled: lifted)
        prune(in: model)
        // `project_search` only reads, from any pane that lists the pane tools: nothing of the calling tab matters to it.
        if request.tool == PaneMCP.projectSearch { return try await projectSearch(request.args, model) }
        if PaneMCP.names.contains(request.tool) { return try await panes(request, model, caller: caller) }
        if SendMCP.names.contains(request.tool) { return try await send(request.args, model, caller: caller) }
        if WatchMCP.names.contains(request.tool) { return try await watchTool(request, model, caller: caller) }
        if request.tool == "panel" { return Answered(text: panelText(model, caller: caller)) }
        if request.tool == "show" {
            let (text, kind) = try show(request.args, model, caller: caller)
            return Answered(text: text, action: kind)
        }
        if request.tool == "keys" { return try await keys(request.args, model, caller: caller, arrived: arrived) }
        if FindMCP.names.contains(request.tool) {
            let done = try await finding(request, model, caller: caller)
            // A search or a read may have waited: the pane can have changed meanwhile. `find_open` checks right before it acts, so a refusal is never
            // reported after it did.
            if request.tool != FindMCP.open { _ = try callingPane(request.pane, in: model, allowingControlled: lifted) }
            return done
        }
        // A registered view's tools: the router has done everything but the view's own part.
        guard let (type, acts) = PanelViews.find(request.tool) else { throw PanelRefusal.unknownTool(request.tool) }
        let view = type.init(model: model)
        guard acts else {
            let text = try await view.read(request.args, caller: caller)
            // A read may have waited: the pane can have changed meanwhile.
            _ = try callingPane(request.pane, in: model, allowingControlled: lifted)
            return Answered(text: text)
        }
        guard let action = request.args["action"], type.actionSpecs.contains(where: { $0.name == action }) else {
            throw PanelRefusal.bad("action is one of: " + type.actionSpecs.map(\.name).joined(separator: ", "))
        }
        let text = try await view.perform(action, request.args, caller: caller)
        // The action may have waited: the pane can have changed meanwhile.
        _ = try callingPane(request.pane, in: model)
        return Answered(text: text, action: action)
    }

    /// Whether a call from this pane may still act: the pane is still a Claude pane on this Mac that no other Mac or device
    /// controls. A view's `perform` asks right before it changes anything, since the router checks only before and after.
    func mayAct(caller: UUID) -> Bool {
        guard let model = PeerManager.shared.model else { return false }
        if case .found = CallingPane.find(caller.uuidString, in: model) { return true }
        return false
    }

    /// What kind of Claude pane `text` names, for the watch tools' rule.
    private static func watchCallerKind(_ text: String, in model: LauncherModel) -> WatchCaller.Kind {
        let session = UUID(uuidString: text).flatMap { id in model.tabs.lazy.flatMap(\.sessions).first { $0.id == id && $0.isClaude } }
        var controlled = false
        if case .controlled? = session?.away { controlled = true }
        return WatchCaller.kind(found: session != nil, onPeer: session?.isOnPeer ?? false, controlledElsewhere: controlled)
    }

    /// The calling pane's id, or why it may not call.
    private func callingPane(_ text: String, in model: LauncherModel, allowingControlled: Bool = false) throws -> UUID {
        switch CallingPane.find(text, in: model) {
        case .found(let id, _, _): return id
        case .missing: throw PanelRefusal.noPane
        case .controlled(_, let session):
            guard allowingControlled else { throw PanelRefusal.controlled }
            return session.id
        }
    }

    /// Tables of panes that have gone are dropped.
    private func prune(in model: LauncherModel) {
        guard !tables.isEmpty || !sendRates.isEmpty else { return }
        let open = Set(model.tabs.flatMap { $0.sessions.map(\.id) })
        sendRates = sendRates.filter { open.contains($0.key) }
        tables = tables.filter { open.contains($0.key) }
    }

    // MARK: show

    /// Changes the view through the model's own functions; never shows, hides, pins or activates the panel, takes the keyboard or clears a
    /// query. Returns the reply and the kind of the argument acted on, for the log.
    private func show(_ args: PanelArguments, _ model: LauncherModel, caller: UUID) throws -> (String, String) {
        let given = ["view", "pane", "command"].filter { !(args[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        guard given.count == 1, let kind = given.first, let value = args[kind]?.trimmingCharacters(in: .whitespaces) else {
            throw PanelRefusal.bad("Give one of view, pane or command")
        }
        let window = panelWindow
        let visible = window?.isVisible == true
        // The keyboard moves only if the panel already has it, and Varnick is the active app: the panel, which stays up behind another app, is key in its
        // own window only, and a focus change there would bring Varnick up over the app the user is typing in.
        let key = window?.isKeyWindow == true && NSApp.isActive
        // A tab coming up or going away under a hidden panel is not proven to leave every terminal's size alone: only a visible panel gets it.
        var opensTab = false
        // The tab a `pane` shows, when it is in a tab window: it comes up there, without the keyboard.
        var windowTab: ClaudeTab?
        // Resolved before anything changes, so a refusal leaves the panel as it was.
        let act: () -> Void
        switch kind {
        case "view":
            switch value.lowercased() {
            case "search":
                act = {
                    model.hideBoard()
                    model.hideResources()
                    // With a tab showing the search takes its place; with none it is already underneath and its query stays. The keyboard
                    // moves to it only if the panel already has the keyboard.
                    if model.panelTab != nil { model.showSearch(focusing: key) } else if key { model.focusSearchField() }
                }
            case "board": act = { model.showBoard(.sessions) }
            case "problems": throw PanelRefusal.problemsRemoved
            default: throw PanelRefusal.bad("view is search or board")
            }
        case "pane":
            let target = try self.target(value, caller: caller)
            opensTab = true
            if let tab = model.tabs.first(where: { $0.id == target || $0.sessions.contains { $0.id == target } }) {
                // A tab on a Space that isn't showing is the user's to bring up: no tool switches Space.
                if let name = model.otherSpaceName(of: tab) { throw PanelRefusal.bad(LauncherModel.otherSpaceRefusal(name)) }
                if !model.surface(of: tab).isPanel { windowTab = tab }
            }
            // A card's id is its tab's (ADR 0032): the tab comes up with its most urgent session focused. A session's is its pane's.
            if model.tabs.contains(where: { $0.id == target }) {
                act = { model.showTab(target, focusing: model.board.cards.first { $0.id == target }?.lead.id) }
            } else if model.tabs.contains(where: { $0.sessions.contains { $0.id == target } }) {
                act = { model.showPane(target) }
            } else {
                if model.board.cards.contains(where: { $0.id == target }) {
                    throw PanelRefusal.bad("That is a card with no tab open here, so there is no tab to show")
                }
                throw PanelRefusal.gone
            }
        default:
            let name = String(value.lowercased().drop(while: { $0 == "!" }))
            guard let command = LauncherCommand.allCases.first(where: { $0.names.contains(name) }) else {
                if name == "problems" { throw PanelRefusal.problemsRemoved }
                let known = LauncherCommand.allCases.filter { $0.sessionRefusal == nil }.map(\.rawValue)
                throw PanelRefusal.bad("No such command. These are: " + known.joined(separator: ", "))
            }
            if let why = command.sessionRefusal { throw PanelRefusal.bad("A session may not run !\(command.rawValue): \(why)") }
            opensTab = command == .transcript
            act = { model.run(command, clearingQuery: false, focusing: key) }
        }
        // The user's own state comes first: what shows over the view, then their typing.
        try refuseWhileBusy(model)
        if !visible, opensTab || model.panelShowsTerminal {
            throw PanelRefusal.bad("Varnick is hidden, and doesn't swap a terminal's tab under a hidden panel or tab window: ask the user to open it first")
        }
        model.sessionIsChangingView = true
        act()
        model.sessionIsChangingView = false
        if let tab = windowTab {
            // `activate` focuses the tab's pane in its window, which only matters to the user when that window already has the keyboard.
            let keyed = model.surface(of: tab).window?.isKeyWindow == true
            let note = keyed ? "It is in its own window, which already had the keyboard: the focus there is on this tab's pane now."
                             : "It is in its own window, which did not come forward and did not take the keyboard."
            return (tabLines(tab, caller: caller).joined(separator: "\n") + "\n" + note, kind)
        }
        let showing = Self.showingBlock(of: panelText(model, caller: caller)) ?? "Shown."
        return (showing + (visible ? "" : "\nThe panel is hidden, so this is there when the user opens it."), kind)
    }

    /// Refuses a call that changes what the panel shows (`show`, `find_open`) while something the user is answering is over the view, or they are
    /// typing in the panel: Settings, the Restart Varnick card, the Quit card, the split picker, the strip's list, then a key within `typingQuiet`.
    func refuseWhileBusy(_ model: LauncherModel) throws {
        if model.showingSettings { throw PanelRefusal.bad("Settings is showing: ask the user to close it first") }
        if model.showingResources { throw PanelRefusal.bad("Resources is showing: ask the user to close it first") }
        if model.askingRestart { throw PanelRefusal.bad("The Restart Varnick card is showing: ask the user to answer it first") }
        if model.askingQuit { throw PanelRefusal.bad("The Quit card is showing: ask the user to answer it first") }
        if model.pendingSplit != nil { throw PanelRefusal.bad("The split picker is showing: ask the user to answer it first") }
        if model.pendingMove != nil { throw PanelRefusal.bad("The move picker is showing: ask the user to answer it first") }
        if model.renamingSpace != nil { throw PanelRefusal.bad("The user is renaming a Space: ask them to finish first") }
        if model.overlaySurface != nil {
            throw PanelRefusal.bad("The " + (model.overlayBoard ? "session board" : "launcher (the search)") + " is up over a window, for the user to start or open something: ask them to close it first")
        }
        if let list = model.openStripList { throw PanelRefusal.bad("The \(list.name) is showing: ask the user to answer it first") }
        if let lastKey, lastKey.duration(to: .now) < Self.typingQuiet {
            throw PanelRefusal.bad("The user pressed a key in the panel a moment ago and may be typing there: try again in a few seconds")
        }
    }

    /// The "Showing:" line of `panel`'s text with the indented lines under it (a tab's panes), as `panel` gives them: not the line alone.
    private static func showingBlock(of text: String) -> String? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("Showing:") }) else { return nil }
        let rest = lines[(start + 1)...].prefix { $0.hasPrefix(" ") }
        return ([lines[start]] + rest).joined(separator: "\n")
    }

    // MARK: panel

    var panelWindow: LauncherPanel? { NSApp.windows.first { $0 is LauncherPanel } as? LauncherPanel }

    /// What the panel shows, in the order the view picks it (`LauncherView`), and what has the keyboard (the order the key monitor and
    /// the cards give it). Never the search field's text.
    private func panelText(_ model: LauncherModel, caller: UUID) -> String {
        let window = panelWindow
        var lines = ["Panel: " + [window?.isVisible == true ? "visible" : "hidden", window?.isKeyWindow == true ? "key" : "not key",].joined(separator: ", ")]
        // The Space on screen (option 06 of `tabs-tied-to-one-window`): the panel is in none and shows over every one; no tool switches Space.
        lines.append("Space: \(model.currentSpace.name) (the current one; the panel shows over every Space). Spaces: " + model.spaces.map(\.name).joined(separator: ", "))
        // The base view, then what lies over it.
        var focus: String
        var listsCaller = false
        if model.showingBoard {
            lines += boardLines(model, caller: caller)
            focus = "the session board"
        } else if let tab = model.panelTab {
            lines += tabLines(tab, caller: caller)
            listsCaller = tab.sessions.contains { $0.id == caller }
            focus = tab.focused.id == caller ? "the pane of this session" : "the pane \(id(for: tab.focused.id, caller: caller))"
        } else {
            lines.append("Showing: the search (\(Self.modeText(model.mode)); the field is \(model.query.isEmpty ? "empty" : "not empty"))")
            focus = "the search field"
        }
        // The caller's own pane id whatever shows, so it can `show` its pane back without a `board_read`, and the panes of its own tab (none of
        // another's): the ids of panes it opened before a restart, which the board does not list, come from here.
        if !listsCaller, let tab = CallingPane.find(caller.uuidString, in: model).located?.tab {
            lines.append("This session: \(id(for: caller, caller: caller)) (in the tab \"\(tab.name ?? tab.focused.label)\")")
            lines += tabLines(tab, caller: caller, showing: false)
        }
        if model.pendingSplit != nil {
            lines.append("Over it: the split picker")
            focus = "the split picker"
        }
        if model.pendingMove != nil {
            lines.append("Over it: the move picker")
            focus = "the move picker"
        }
        if let list = model.openStripList {
            lines.append("Over it: the \(list.name)")
            focus = "the \(list.name)"
        }
        // The launcher's overlay is over a window, the panel or a tab window, and has its own field: that window's tab is still beneath it.
        // Settings, Resources and the cards are overlays too (a card is told below, by which one it is).
        if let over = model.overlaySurface, model.overlayContent != .card {
            let what: String = switch model.overlayContent {
            case .board: "the session board"
            case .settings: "Settings"
            case .resources: "Resources"
            case .launcher, .card: "the launcher (the search)"
            }
            lines.append("Over it: " + what + ", over " + (over.isPanel ? "the panel" : "a tab window"))
            focus = model.overlayContent == .launcher ? "the launcher's search field" : what
        }
        if model.askingRestart {
            lines.append("Over it: the Restart Varnick card")
            focus = "the Restart Varnick card"
        }
        if model.askingQuit {
            lines.append("Over it: the Quit card")
            focus = "the Quit card"
        }
        // Each tab window is a place a tab shows, apart from the panel: the display it is on, its tab, and whether it has the keyboard.
        for surface in model.windowSurfaces {
            let place = surface.window?.screen.map(\.localizedName) ?? surface.wanted.displayName ?? "no display"
            let tab = surface.shown.map { "\"\($0.name ?? $0.focused.label)\" (\(id(for: $0.focused.id, caller: caller)))" } ?? "no tab"
            let space = "Space \(model.spaceName(of: surface))" + (surface.space == model.currentSpaceID ? "" : ", which isn't showing")
            lines.append("Tab window on \(place) (\(space)): \(tab)" + (surface.window?.isKeyWindow == true ? ", key" : ""))
        }
        lines.append("Focus: " + (window?.isKeyWindow == true || model.overlayHasKeyboard ? focus : "none now, the panel is not key (it would be \(focus))"))
        return lines.joined(separator: "\n")
    }

    private static func modeText(_ mode: LauncherModel.Mode) -> String {
        switch mode {
        case .sessions: "the session list"
        case .prompt: "a prompt for a new session"
        case .search: "a ? search"
        case .command: "a ! command list"
        case .spaces: "a : Spaces list"
        }
    }

    /// A tab: its name and its panes, each with its id, kind and title, the focused one and this session's marked.
    private func tabLines(_ tab: ClaudeTab, caller: UUID, showing: Bool = true) -> [String] {
        let name = tab.name ?? tab.focused.label
        // A maximized pane (the user's key) shows alone: the others are out of sight, still running, and the user's focus keys or `show` bring them back.
        let maximized = tab.maximizedPane
        let hidden = tab.hiddenByMaximize.count
        var lines = [(showing ? "Showing: the tab" : "This session's tab (not showing):") + " \"\(name)\" with \(tab.sessions.count) pane\(tab.sessions.count == 1 ? "" : "s")"
                     + (maximized == nil ? ":" : ", one maximized (the other \(hidden) \(hidden == 1 ? "is" : "are") hidden, still running; `show` with a hidden pane's id restores the split):")]
        for pane in tab.sessions {
            var marks: [String] = []
            if pane === maximized { marks.append("maximized") } else if maximized != nil { marks.append("hidden") }
            if pane === tab.focused { marks.append("focused") }
            if pane.id == caller { marks.append("this session") }
            if pane.record.openedBy == caller { marks.append("opened by this session") }
            lines.append("  \(id(for: pane.id, caller: caller)) \(Self.kindText(pane)) \"\(pane.label)\"" + (marks.isEmpty ? "" : " (\(marks.joined(separator: ", ")))"))
        }
        return lines
    }

    static func kindText(_ pane: ClaudeSession) -> String {
        if pane.isApp { return "app" }
        if pane.isWeb { return "page" }
        if pane.isFile { return "file" }
        if pane.isShell { return "terminal" }
        if pane.isLiveTranscript { return "transcript" }
        return "Claude"
    }

    /// The board: its tab and the selected card.
    private func boardLines(_ model: LauncherModel, caller: UUID) -> [String] {
        let board = model.board
        switch board.tab {
        case .sessions:
            let selected = board.selection.flatMap { id in board.cards.first { $0.id == id } }
                .map { "selected card: \(self.id(for: $0.id, caller: caller)) \"\($0.title)\"" } ?? "no card selected"
            return ["Showing: the session board, Sessions tab (\(selected))"]
        case .runs:
            return ["Showing: the session board, Runs tab"]
        }
    }
}
