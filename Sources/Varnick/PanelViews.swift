import AppKit
import Carbon
import Foundation
import SwiftTerm
import VarnickPeer

// The views that give sessions tools (Panel access, ADR 0031). A view adopts `PanelAccessView` and is listed once in `PanelViews`; the
// server lists its tools from the static specs and the router (`PanelAccess`) hands the call over. An adopter is a thin layer over its
// view's model that returns text or a refusal. Settings never adopts: its switches govern sessions.

/// A view that can be on the panel when `keys` (option 02) presses a key. It says which keys it refuses: the ones that would end, restart or
/// mark a session, start one or turn on the microphone, whatever else it will not have a session press. A view that does not say takes none.
protocol PanelKeyView {
    /// Why the view refuses this key as it stands now, nil when it takes it. Asked right before the key is sent, so it reads the model's state
    /// at that moment: an earlier key of the same call may have changed it.
    @MainActor func refusal(of key: PanelKey) -> String?
}

extension PanelKeyView {
    @MainActor func refusal(of key: PanelKey) -> String? { "This view takes no keys from a session" }
}

protocol PanelAccessView: PanelKeyView {
    /// Names its tools: `board` gives `board_read`.
    static var name: String { get }
    /// `<name>_read`'s description and arguments. A constant the server reads: it asks no instance.
    static var readSpec: PanelToolSpec { get }
    /// The actions of `<name>_act`, with their arguments and a line each; none (the default) means the view has no `_act` tool.
    static var actionSpecs: [PanelActionSpec] { get }

    @MainActor init(model: LauncherModel)
    /// The view's state as text, with ids from the calling pane's table (`PanelAccess.id(for:caller:)`). It may wait; a view that reads only what it holds need not.
    @MainActor func read(_ args: PanelArguments, caller: UUID) async throws -> String
    /// One action by name, through the same model functions the view's keys call. It returns what was done, or a refusal. It may wait.
    @MainActor func perform(_ action: String, _ args: PanelArguments, caller: UUID) async throws -> String
}

extension PanelAccessView {
    static var actionSpecs: [PanelActionSpec] { [] }

    @MainActor func perform(_ action: String, _ args: PanelArguments, caller: UUID) async throws -> String {
        throw PanelRefusal.bad("\(Self.name) has no actions")
    }
}

enum PanelViews {
    /// Every adopter, in the order the server lists their tools. A view joins by adopting the protocol and being added here.
    static let all: [any PanelAccessView.Type] = [BoardPanelView.self, PanePanelView.self]

    /// What `keys` presses into: the view that has the keyboard, with what lies over it first (the Restart Varnick card, the Quit card, the pickers, the tab's rename field).
    /// Settings, Resources and a tab take none; the launcher's search has no tool, so it answers for keys alone.
    @MainActor static func onScreen(_ model: LauncherModel) -> any PanelKeyView {
        if model.askingRestart { return NoKeys("The Restart Varnick card is showing: ask the user to answer it first") }
        // A session must never answer it: ↩ would quit Varnick.
        if model.askingQuit { return NoKeys("The Quit card is showing: ask the user to answer it first") }
        if model.pendingSplit != nil { return NoKeys("The split picker is showing: ask the user to answer it first") }
        if model.pendingMove != nil { return NoKeys("The move picker is showing: ask the user to answer it first") }
        if model.renamingTab != nil { return NoKeys("A tab is being renamed: ask the user to finish first") }
        if let list = model.openStripList { return NoKeys("The \(list.name) is showing: ask the user to answer it first") }
        if model.showingSettings { return NoKeys("Settings is showing: its switches govern sessions, so a session may not press keys there") }
        if model.overlayBoard { return BoardPanelView(model: model) }
        if model.showingResources { return NoKeys("Resources is showing: its keys close tabs, so a session may not press keys there") }
        if model.overlayLauncher { return SearchPanelView(model: model) }
        if model.keySurface.shown != nil { return PanePanelView(model: model) }
        return NoKeys("No view with a keyboard here takes keys from a session: the window shows no tab, and the launcher and the board are the user's to open")
    }

    /// The adopter and the kind of tool a name is: `board_read` is the board's read, `board_act` its actions (only if it has any).
    static func find(_ tool: String) -> (view: any PanelAccessView.Type, acts: Bool)? {
        for view in all {
            if tool == "\(view.name)_read" { return (view, false) }
            if tool == "\(view.name)_act", !view.actionSpecs.isEmpty { return (view, true) }
        }
        return nil
    }
}

extension PanelAccess {
    /// A title, name or note on one line: line breaks and runs of spaces become one space, cut to a length.
    static func oneLine(_ text: String, limit: Int = 120) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return flat.count > limit ? String(flat.prefix(limit - 1)) + "…" : flat
    }
}

// MARK: The session board

/// `board_read`: the Session board's cards by column, as the board shows them. It has no actions: Done, Restart
/// and End act on other sessions, and opening a card is `show` with its id.
struct BoardPanelView: PanelAccessView {
    static let name = "board"
    static let readSpec = PanelToolSpec(
        summary: "Reads the session board: the tabs as cards in Running, Stopped and Completed, each with its id (s1…), title, "
            + "project, the Mac it runs on when that is another, the turn and how long (\"Working 12m\") of its most urgent session, a mark "
            + "when that waits on the user and its note (\"Controlled on…\"). Under each card its "
            + "Claude sessions, each with its own id (the one `pane_read` takes), title, turn, background work, mark and note, and \"this "
            + "session\" on the caller's own. It reads the board whether it is showing or not, and lists every card, whatever the board's Space list is filtered to (the first line says what it shows). "
            + "Before answering with the Sessions tab it asks the paired Macs and headless hosts what is open on them, unless they were asked in the last few "
            + "seconds, and waits up to 5 seconds for them; the reply names the machines that did not answer in time, whose cards are then missing or as last "
            + "fetched. The titles and notes go to Anthropic with this session.",
        properties: [:])

    let model: LauncherModel

    @MainActor init(model: LauncherModel) { self.model = model }

    @MainActor func read(_ args: PanelArguments, caller: UUID) async throws -> String {
        switch args["tab"]?.lowercased() {
        case nil, "", "sessions":
            // The paired machines' tab lists first, so a session opened on one a moment ago is on the board though nobody is at this Mac.
            let unreached = await model.bringPeerListsUpToDate()
            return sessions(caller: caller) + (PeerListRefresh.note(unreached: unreached).map { "\n" + $0 } ?? "")
        // A session started before the Problems board was removed still lists `tab`: `sessions` is still accepted, though the error below says
        // board_read takes no tab.
        case "problems": throw PanelRefusal.problemsRemoved
        default: throw PanelRefusal.bad("board_read takes no tab: it reads the Sessions tab")
        }
    }

    /// The board takes its arrows, Tab, space (the quick view) and esc, and ↩ on a card that only shows a pane open here. D and R are Done and Restart: they end or restart
    /// another session. ↩ elsewhere would resume a session or open a paired Mac's (`SessionBoard.returnRefusal`).
    @MainActor func refusal(of key: PanelKey) -> String? {
        guard key.modifiers.isEmpty else { return nil }
        if key.isReturn { return model.board.returnRefusal() }
        switch Int(key.keyCode) {
        case kVK_ANSI_D: return "D marks the selected tab done, which closes its panes"
        case kVK_ANSI_R: return "R restarts the selected tab's session"
        default: return nil
        }
    }

    @MainActor private func sessions(caller: UUID) -> String {
        // One refresh, the tick's own stat of each pane's turn file. It starts no tick and no zmx check; the paired Macs were asked by `read`.
        model.board.refresh()
        let now = Date()
        var lines = ["Session board, Sessions tab" + (model.boardShows ? "" : " (not showing)")]
        // The board's list of Spaces filters what the user sees; this read lists every card, so a session still finds the others' ids.
        if model.boardShows, let shown = model.board.filterText { lines.append("The board's Space list shows \(shown); the cards below are all of them, whatever it shows") }
        for column in SessionBoard.Column.allCases {
            let cards = model.board.cards(in: column)
            lines.append("\(column.title) (\(cards.count))" + (cards.isEmpty ? ": none" : ":"))
            for card in cards {
                lines.append("  " + line(card, caller: caller, now: now))
                // A card is a tab's: its sessions are listed under it, each with the id `pane_read` takes.
                for session in card.lines { lines.append("    " + sessionLine(session, of: card, caller: caller, now: now)) }
            }
        }
        return lines.joined(separator: "\n")
    }

    @MainActor private func line(_ card: SessionBoard.Card, caller: UUID, now: Date) -> String {
        var parts = ["\(PanelAccess.shared.id(for: card.id, caller: caller)) \"\(PanelAccess.oneLine(card.title))\" (tab, \(card.lines.count) session\(card.lines.count == 1 ? "" : "s"))"]
        parts.append(PanelAccess.oneLine(card.pills.project ?? card.folder, limit: 60))
        if card.foreign, let host = card.hostName { parts.append("on " + PanelAccess.oneLine(host, limit: 40)) }
        parts.append(card.turnText(at: now))
        // A background turn's text already counts its work.
        if !card.background.isEmpty, card.turn != .background { parts.append(card.background.text) }
        if let mark = card.mark { parts.append(mark) }
        if let note = card.note { parts.append("note: " + PanelAccess.oneLine(note)) }
        return parts.joined(separator: " · ")
    }

    /// One session of a card: its pane's id, title and turn, and what the caller needs to know of it.
    @MainActor private func sessionLine(_ session: SessionBoard.Card.Line, of card: SessionBoard.Card, caller: UUID, now: Date) -> String {
        var parts = ["\(PanelAccess.shared.id(for: session.id, caller: caller)) \"\(PanelAccess.oneLine(session.title))\""]
        if card.closed == nil { parts.append(session.turnText(at: now)) }
        if card.closed == nil, !session.background.isEmpty, session.turn != .background { parts.append(session.background.text) }
        if card.closed == nil, let mark = session.mark { parts.append(mark) }
        if let note = session.note { parts.append("note: " + PanelAccess.oneLine(note)) }
        if session.id == caller { parts.append("this session") }
        return parts.joined(separator: " · ")
    }
}

// MARK: The panes

/// `pane_read`: a pane's kind and title, and for a terminal the text its screen shows now. It only reads: the terminal is never resized,
/// written to or focused, and nothing of its scrollback is read. The text goes to Anthropic with the session, whatever the screen shows.
struct PanePanelView: PanelAccessView {
    static let name = "pane"
    static let readSpec = PanelToolSpec(
        summary: "Reads a pane: its kind and title, and for a terminal (a Claude session or a shell, this session's own included) the text "
            + "its screen shows now, trailing blanks and empty lines cut, never its scrollback. A pane that shows a card because another "
            + "Mac or a device controls its session gives the screen the card holds, with the time of the last one when it is no longer "
            + "live. A pane not started yet says so. A file and the live transcript give their kind and title only; a page, a custom app's included, also gives its address and its CDP endpoint and target, to read and drive it with (the page is logged in as the user is); the read serves that endpoint on demand and \(ChromiumEngine.cdpStopText). Where Chromium can't run the read says why and what the user can do, and there is no page to drive. "
            + "The id is a pane's from panel or board_read (a card's own id is its tab's, which has no screen). The screen holds whatever is on it, a session's latest "
            + "exchange or a shell's output, secrets included, and goes to Anthropic with this session.",
        properties: ["id": ["type": "string", "description": "A pane's id from panel or board_read (s1…)."]],
        required: ["id"])

    let model: LauncherModel

    @MainActor init(model: LauncherModel) { self.model = model }

    @MainActor func refusal(of key: PanelKey) -> String? {
        "A tab is showing (a terminal, a page or a file): keys does not type into panes"
    }

    @MainActor func read(_ args: PanelArguments, caller: UUID) async throws -> String {
        let target = try PanelAccess.shared.target(args["id"], caller: caller)
        let id = PanelAccess.shared.id(for: target, caller: caller)
        guard let session = model.tabs.lazy.flatMap(\.sessions).first(where: { $0.id == target }) else {
            return try card(target, id: id)
        }
        var header = "\(id) \(PanelAccess.kindText(session)) \"\(PanelAccess.oneLine(session.label))\"" + (target == caller ? " (this session)" : "")
        // The user maximized another pane of its tab: it runs on and is read as ever, but is out of sight.
        if model.tabs.first(where: { $0.contains(session) })?.hiddenByMaximize.contains(where: { $0 === session }) == true {
            header += " (hidden: another pane of its tab is maximized)"
        }
        if let page = session.chromiumPage { return header + "\n" + (await Self.chromiumLines(page, url: session.record.url)) }
        // Only a terminal has a screen to read.
        guard session.isClaude || session.isShell else { return header + "\nContents are not read: its kind and title only." }
        if let note = session.awayNote {
            return header + "\n" + Self.cardScreen(session, note: note)
        }
        guard session.started else { return header + "\nnot started" }
        let rows = Self.rows(of: session.view.getTerminal())
        return header + "\nScreen now:\n" + (rows.isEmpty ? "(empty)" : rows)
    }

    /// A page: where to drive it over CDP, which this read serves, or keeps serving. Its contents are read through CDP, not here.
    @MainActor private static func chromiumLines(_ page: ChromiumPage, url: String?) async -> String {
        var lines = ["A Chromium page" + ((url ?? "").isEmpty ? ", no address yet" : " at \(url!)") + "."]
        // The pane shows its own card over the page while a local address's server isn't up (or a host's proxy isn't): the page under it is Chromium's error page.
        if let card = page.cardText { lines.append("The pane shows a card over the page, which has not loaded: \"\(card)\" It is tried again by itself, and the page appears once it loads.") }
        if let dialog = page.openDialog {
            lines.append("The page is stopped on its own \(dialog.kind.rawValue) dialog: \"\(dialog.message.prefix(500).split(whereSeparator: \.isNewline).joined(separator: " "))\" The user can answer it in the pane. A CDP client can only if it sent Page.enable before the dialog opened (then Page.handleJavaScriptDialog); one connecting now can't, and Page.reload or Page.navigate drops the dialog unanswered.")
        }
        if let told = ChromiumEngine.sessionNote {
            lines.append(told)
            return lines.joined(separator: "\n")
        }
        // A pane with no page serves nothing: CDP is started only for a page there is to drive.
        guard page.targetID != nil else {
            lines.append(page.problem.map { "There is no page to drive: \($0)" }
                ?? "Not shown yet, so there is no page to drive: it is made the first time the pane is on screen.")
            return lines.joined(separator: "\n")
        }
        let port: UInt32
        do { port = try await ChromiumEngine.serveCDP() } catch {
            lines.append("There is no endpoint to drive the page with: \((error as? ChromiumFailure)?.reason ?? error.localizedDescription).")
            return lines.joined(separator: "\n")
        }
        // The read may have waited for a pump to end, and the page may have closed meanwhile.
        guard let target = page.targetID else {
            lines.append("There is no page to drive: it closed while this read waited.")
            return lines.joined(separator: "\n")
        }
        lines.append("CDP endpoint: http://127.0.0.1:\(port) (every Chromium pane of this Varnick is a target of it, in every tab and project; /json lists them)")
        lines.append("This pane's target: \(target)")
        lines.append("Page WebSocket: ws://127.0.0.1:\(port)/devtools/page/\(target)")
        lines.append("It is the page the user sees, logged in as they are: drive only what the user asked for. Connect to this target, not a new one: "
            + "a page a client opens itself (Target.createTarget) has no pane and is not on screen.")
        lines.append("The endpoint is served on demand and has no password while it is: \(ChromiumEngine.cdpStopText). Varnick can't see a client, so a session still driving "
            + "must read a Chromium pane again within \(ChromiumEngine.cdpIdleText) to keep it. A read after it has stopped serves it again on the same port when that is free "
            + "(a new one otherwise, so use the port this read gives), and the page's target stays the same; reconnect to it, since the browser's own address changes.")
        return lines.joined(separator: "\n")
    }

    /// An id that is no pane in a tab: a card of the board with no pane here, which has no screen on this Mac.
    @MainActor private func card(_ target: UUID, id: String) throws -> String {
        guard let card = model.board.cards.first(where: { $0.id == target }) else { throw PanelRefusal.gone }
        let header = "\(id) tab \"\(PanelAccess.oneLine(card.title))\""
        return header + (card.hasNoPane
            ? "\nA tab of a paired Mac with no tab here: its screens are not on this Mac. Opening its card shows them."
            : "\nA tab has no screen of its own: read one of its sessions by the id board_read lists under the card.")
    }

    /// What a pane showing a card holds: its live screen, or its last one with the time it stopped, else that it has none.
    @MainActor private static func cardScreen(_ session: ClaudeSession, note: String) -> String {
        let screen = session.screen
        guard screen.serial > 0 else { return "The pane shows a card (\(PanelAccess.oneLine(note))) and has no screen yet." }
        let terminal = session.view.getTerminal()
        let text = rows(ofVT: screen.content.text, grid: screen.content.grid, fallback: (terminal.cols, terminal.rows))
        let when = screen.stoppedAt.map { "Last screen at \(time.string(from: $0))" }
            ?? "Live screen of the session, which another Mac or a device controls"
        return when + ":\n" + (text.isEmpty ? "(empty)" : text)
    }

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    // MARK: Rows

    /// The live screen: the last `rows` lines of the buffer, wherever the user has scrolled to (`getLine` counts from the scrolled
    /// position, which would read scrollback). Trailing blanks and empty rows at the end are cut.
    static func rows(of terminal: Terminal) -> String {
        let end = Self.endOfBuffer(terminal)
        var lines: [String] = []
        for row in max(terminal.buffer.totalLinesTrimmed, end - terminal.rows)..<end {
            let line = terminal.getScrollInvariantLine(row: row)?.translateToString(trimRight: true, skipNullCellsFollowingWide: true) ?? ""
            lines.append(String(line.reversed().drop(while: { $0.isWhitespace }).reversed()))
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// One past the last line of the buffer, found by asking `getScrollInvariantLine`, since SwiftTerm doesn't expose the count. Rows are
    /// counted from the start of the scrollback, so once it is full the first `totalLinesTrimmed` rows no longer exist: the probe starts there.
    static func endOfBuffer(_ terminal: Terminal) -> Int {
        let top = terminal.buffer.totalLinesTrimmed
        guard terminal.getScrollInvariantLine(row: top) != nil else { return top + terminal.rows }
        var low = top, step = max(terminal.rows, 1), high = top + step
        while terminal.getScrollInvariantLine(row: high) != nil, step < 1 << 24 { low = high; step *= 2; high = top + step }
        // `low` has a line and `high` has none.
        while high - low > 1 {
            let middle = (low + high) / 2
            if terminal.getScrollInvariantLine(row: middle) != nil { low = middle } else { high = middle }
        }
        return high
    }

    /// A card's screen is VT text with the grid it was drawn on, so it is drawn into a terminal of its own (as `FrozenTerminalView` draws it)
    /// and read the same way. Without a grid, the size is the pane's own terminal's, so only the last screenful comes back.
    static func rows(ofVT text: String, grid: PeerGrid?, fallback: (cols: Int, rows: Int)) -> String {
        var options = TerminalOptions.default
        options.cols = grid?.cols ?? fallback.cols
        options.rows = grid?.rows ?? fallback.rows
        let headless = HeadlessTerminal(options: options) { _ in }
        headless.terminal.feed(text: text)
        return rows(of: headless.terminal)
    }
}
