import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftUI

extension Turn {
    /// What a card says of a turn that waits on the user in the middle of Claude's work, or that stopped on an API error; nil for
    /// working and for a turn that simply ended.
    var mark: String? {
        switch self {
        case .working, .waiting, .background: nil
        case .permission: "Needs permission"
        case .question: "Question"
        case .plan: "Plan to approve"
        case .input: "MCP input"
        case .failed: TurnFailure.other.word
        }
    }

    /// Claude is at work, or has agents, workflows or shells that are running and will start its next turn by themselves.
    var isRunning: Bool { self == .working || self == .background }

    /// Done on a session in this turn asks first, board card and Claude pane alike: it is mid-turn, unless its pane shows a card, which asks for
    /// itself. A session on a paired Mac asks anyway: its host closes the tab (ADR 0045), so no card asks.
    static func asksBeforeDone(_ turn: Turn?, showingCard: Bool, onPeer: Bool = false) -> Bool {
        turn?.isRunning == true && (!showingCard || onPeer)
    }

    /// When a turn began that a host said began `ageSeconds` ago in a reply that came at `reply`; counting
    /// from the reply keeps the two Macs' clocks out of it.
    static func began(ageSeconds: Int?, before reply: Date) -> Date {
        reply.addingTimeInterval(-TimeInterval(ageSeconds ?? 0))
    }
}

/// What a session waits on the user for (`Turn.mark`), as a card of the board and a row of the tab lists say it.
struct OrangeMark: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background(Color.orange, in: Capsule())
            .foregroundStyle(Theme.onAccent)
            .lineLimit(1)
            .fixedSize()
    }
}

extension BackgroundWork {
    /// "1 background shell", "2 background agents", Claude Code's words; several read "1 background agent, 2 teammates, 2 shells".
    /// A paired Mac's reply has no counts: "Background work".
    var text: String {
        let kinds = [(count: agents, noun: "agent"), (count: teammates, noun: "teammate"), (count: workflows, noun: "workflow"),
                     (count: shells, noun: "shell")]
            .filter { $0.count > 0 }
        let parts = kinds.enumerated().map { index, kind in
            "\(kind.count) " + (index == 0 ? "background " : "") + kind.noun + (kind.count == 1 ? "" : "s")
        }
        return parts.isEmpty ? "Background work" : parts.joined(separator: ", ")
    }
}

/// The session board (ADR 0010): this Mac's Claude panes and the paired Macs' open sessions in three columns
/// by turn, and the sessions marked done. Opened by ⌘⇧B and `!kanban` through `LauncherModel.toggleBoard(from:)`, which shows it as the overlay over a window.
/// Beside Sessions it has a Runs tab (`RunsBoard`). ⌘⇧B opens whichever was shown last.
@MainActor
final class SessionBoard: ObservableObject {
    enum Tab: CaseIterable { case sessions, runs }

    enum Column: CaseIterable, Identifiable {
        case running, stopped, completed

        var id: Self { self }

        var title: String {
            switch self {
            case .running: "Running"
            case .stopped: "Stopped"
            case .completed: "Completed"
            }
        }

        var empty: String { self == .completed ? "Nothing marked done" : "No sessions" }
    }

    /// One tab with a Claude pane here, a paired Mac's open tab, or a tab in Completed or closed without Done (ADR 0032). `id` is the tab's
    /// (a paired Mac's tab keeps its host's id), so the highlight follows a card between columns; a session's own id is its line's.
    struct Card: Identifiable, Equatable {
        enum Standing: Equatable {
            /// What the pane's turn file says, and since when.
            case turn(Turn, since: Date)
            /// No file: the session started before the hooks existed, or its host didn't say. A session open on a
            /// paired Mac has no date of last use.
            case unknown(lastUsed: Date?)
            /// A restored pane whose zmx session is gone, started again when it is opened.
            case resumes
            /// Marked done, when.
            case done(at: Date)
            /// The tab closed without Done, when, and whether Claude ended with a turn unfinished: kept in Stopped until marked done or opened.
            case ended(at: Date, midTurn: Bool = false)
        }

        /// One Claude session of the tab, with its turn.
        struct Line: Identifiable, Equatable {
            /// The pane's id (or the one a paired Mac's session gets when opened).
            let id: UUID
            var title: String
            var standing: Standing
            /// What is still running when the turn is background; empty for a paired Mac's session, whose host sends no count.
            var background = BackgroundWork()
            /// What the pane's card says of it (Controlled on…, Lost connection).
            var note: String?
            /// When the session's transcript was last written, or a pane that resumes when opened was last used; nil for a session on another machine.
            var written: Date?
            /// The session comes from a paired Mac or the headless host.
            var foreign = false
            /// The context window's use and the model, from the transcript; nil for a session on another machine (the pairing carries neither) and for a pane not yet read.
            var context: ContextUse?

            /// What the turn file says; nil when it isn't known.
            var turn: Turn? {
                if case .turn(let turn, _) = standing { turn } else { nil }
            }

            var isRunning: Bool { turn?.isRunning == true }

            /// The session's last update (`BoardOrder.updated`).
            var updated: Date? {
                let standingDate: Date? = switch standing {
                case .turn(_, let since): since
                case .unknown(let lastUsed): lastUsed
                case .resumes: nil
                case .done(let at), .ended(let at, _): at
                }
                return BoardOrder.updated([standingDate, written])
            }

            var mark: String? { turn?.mark }

            /// How soon the user is needed: waiting on them mid-turn, working, background work, waiting for the next prompt, then a turn
            /// not known, a pane that resumes when opened, and the closed. A tab's card sits in the column of its lowest (`Card.lead`).
            var urgency: Int {
                switch standing {
                case .turn(let turn, _): turn.mark != nil ? 0 : turn == .working ? 1 : turn == .background ? 2 : 3
                case .unknown: 4
                case .resumes: 5
                case .done, .ended: 6
                }
            }

            /// "Working 12m", "Waiting 4m", "1 background agent 3m", "Turn not known" with when it was last used, "Resumes when opened",
            /// "Ended 4m ago" ("Ended while working 4m ago" for a turn that never finished), or on a Completed card "Done 4m ago".
            func turnText(at now: Date) -> String {
                switch standing {
                case .turn(let turn, let since):
                    (turn == .working ? "Working " : turn == .background ? background.text + " " : "Waiting ")
                        + Card.duration(now.timeIntervalSince(since))
                case .unknown(let lastUsed):
                    "Turn not known" + (lastUsed.map { " · last used " + Card.duration(now.timeIntervalSince($0)) + " ago" } ?? "")
                case .resumes:
                    "Resumes when opened"
                case .done(let at):
                    "Done " + Card.duration(now.timeIntervalSince(at)) + " ago"
                case .ended(let at, let midTurn):
                    (midTurn ? "Ended while working " : "Ended ")
                        + (now.timeIntervalSince(at) < 5 ? "just now" : Card.duration(now.timeIntervalSince(at)) + " ago")
                }
            }
        }

        let id: UUID
        var title: String
        /// The tab's pills and host are those of its titled session.
        var pills: SessionPills
        /// The full name of the Mac a tab on another Mac runs on, for the host pill's tooltip.
        var hostName: String?
        var folder: String
        /// The tab's Claude sessions, in layout order.
        var lines: [Line]
        /// Marked done (the card is in Completed) or closed without Done (an ended card), whatever its sessions' turns were.
        var closed: Standing?
        /// What the card says of the tab (Done on this Mac only, Marking done on …, Still open on …); a session's own note is its line's.
        var note: String?
        /// A paired Mac's open tab that no tab here shows: opening it shows its card, and Done has its host close it.
        var hasNoPane = false
        /// The Space of the window the tab sits in; nil for a tab in no window (`BoardSpaces.cardPlace`): a paired Mac's tab that no tab here shows, an ended or Completed one, an unopened run's.
        var space: UUID?
        /// The window the tab sits in, nil under the same conditions.
        var window: UUID?
        /// Whether the card is a tab open on this Mac, which a drop on a Space or a window can move.
        var hasTab = false

        var place: BoardSpaces.Place { BoardSpaces.Place(space: space, window: window) }

        /// The session the card sits for: the most urgent, the first in layout order among equals.
        var lead: Line {
            lines.enumerated().min { ($0.element.urgency, $0.offset) < ($1.element.urgency, $1.offset) }?.element ?? lines[0]
        }

        var standing: Standing { closed ?? lead.standing }

        /// When the card was last updated, the one date every column is ordered by, newest first (`BoardOrder.updated`): the latest over all the tab's sessions, or the date a Completed
        /// or ended card was marked.
        var updated: Date? {
            if let closed { return Line(id: id, title: title, standing: closed).updated }
            return BoardOrder.updated(lines.map(\.updated))
        }

        /// It ended: opening it reopens the tab, and Done moves it to Completed with no question.
        var isEnded: Bool {
            if case .ended = closed { true } else { false }
        }

        /// What the turn file says of the most urgent session; nil when it isn't known.
        var turn: Turn? { closed == nil ? lead.turn : nil }

        var inRunningColumn: Bool { closed == nil && lead.isRunning }

        /// Done on it asks first while any session in the tab is mid-turn (`Turn.asksBeforeDone`).
        var asksBeforeDone: Bool {
            closed == nil && lines.contains { Turn.asksBeforeDone($0.turn, showingCard: $0.note != nil, onPeer: $0.foreign) }
        }

        var column: Column {
            if case .done = closed { .completed } else { inRunningColumn ? .running : .stopped }
        }

        /// What the card's most urgent session says, or the mark of the turn it waits on.
        var mark: String? { closed == nil ? lead.mark : nil }

        /// What is still running in its most urgent session, if that is background.
        var background: BackgroundWork { lead.background }

        /// Whether any session of the tab comes from a paired Mac or the headless host.
        var foreign: Bool { lines.contains(where: \.foreign) }

        /// The most urgent session's turn text; a Completed or ended card's own.
        func turnText(at now: Date) -> String {
            guard let closed else { return lead.turnText(at: now) }
            return Line(id: id, title: title, standing: closed).turnText(at: now)
        }

        static func duration(_ seconds: TimeInterval) -> String {
            let s = max(0, Int(seconds.rounded()))
            if s < 60 { return "\(s)s" }
            let m = s / 60
            if m < 60 { return "\(m)m" }
            let h = m / 60
            if h < 24 { return m % 60 != 0 && h < 6 ? "\(h)h \(m % 60)m" : "\(h)h" }
            return "\(h / 24)d"
        }
    }

    enum Direction { case up, down, left, right }

    /// Cards by last update, newest first (`Card.updated`); a column is the cards whose `column` it is.
    @Published private(set) var cards: [Card] = []
    @Published var selection: UUID? {
        didSet {
            if confirming?.id != selection { confirming = nil }
            if !settingQuick { setQuick(BoardQuickView.selecting(selection, in: quickState)) }
        }
    }
    /// The quick view (ADR 0055's amendments of 2026-12-10, fourth and sixth) is open on the selected card. Never saved: each opening of the board starts with it closed. Sessions tab only.
    @Published private(set) var quickOpen = false
    /// What the quick view draws: the selected card's screen as it was at the last tick. Kept in memory while the view shows, never logged or saved; nil while it is closed.
    @Published private(set) var quickScreen: QuickScreen?
    /// The card whose first tap's view opening waits, the card tapped within the double-click interval, and the wait for both (`BoardQuickView.tap`).
    private var quickPending: UUID?
    private var quickTapped: UUID?
    /// Where the pointer was on that tap (screen points), for the dim click that may be its double click's second (`BoardQuickView.dimClicked`).
    private var quickTapPoint = NSEvent.mouseLocation
    private var quickTimer: Task<Void, Never>?
    private var settingQuick = false
    /// The reads of zmx for a shown card whose session is live with no terminal attached (`QuickZmxReads`); each ends by drawing the view again, and it stops with the view.
    private lazy var zmxReads: QuickZmxReads = {
        let reads = QuickZmxReads()
        reads.changed = { [weak self] in self?.readQuickScreen() }
        reads.sessionGone = { [weak self] in self?.model?.checkZmx() }
        return reads
    }()

    struct Question: Equatable {
        let id: UUID
        let kind: SessionQuestionKind
    }

    /// The Running card Done or Restart was pressed on once (Done also when dropped on Completed): it asks inside the card, and
    /// a second press does it.
    @Published private(set) var confirming: Question?
    @Published private(set) var tab = Tab.sessions
    /// The Spaces as the last read found them, and the current one: the list's rows and the chips' names (`refresh`).
    @Published private(set) var spaces: [Space] = []
    @Published private(set) var currentSpace: UUID?
    /// The tab windows as the last read found them, each with its Space: the list's rows under each Space (`syncSpaces`).
    @Published private(set) var windows: [BoardSpaces.Window] = []
    /// Why the last card dropped on the list was refused, for the list to say; it goes after a few seconds or at the next drop.
    @Published private(set) var dropNote: String?
    /// The list's choice. It is set to the current Space each time the board opens (`startFilter`), never saved; `filter` is what is in force.
    @Published private var chosen = BoardSpaces.Filter.all
    /// The Runs tab: every run of every automation, newest first.
    let runs = RunsBoard()

    weak var model: LauncherModel? {
        didSet { runs.model = model }
    }
    /// The board is on screen (between `appear` and `close`).
    private var appeared = false

    private var ticker: Task<Void, Never>?

    func cards(in column: Column) -> [Card] { cards.filter { $0.column == column } }

    private var quickState: BoardQuickView.State {
        BoardQuickView.State(selection: selection, open: quickOpen, pending: quickPending, tapped: quickTapped)
    }

    /// The one place the view's state is written (the rules are `BoardQuickView`'s): its screen is read once, whatever changed.
    private func setQuick(_ next: BoardQuickView.State) {
        settingQuick = true
        if selection != next.selection { selection = next.selection }
        if quickOpen != next.open { quickOpen = next.open }
        quickPending = next.pending
        quickTapped = next.tapped
        settingQuick = false
        if next.pending == nil, next.tapped == nil { quickTimer?.cancel() }
        readQuickScreen()
    }

    /// The card the quick view shows: the selected one, while the view is open on the Sessions tab and the Space filter shows it.
    var quickCard: Card? {
        guard tab == .sessions, quickOpen, let selection else { return nil }
        return visibleCards.first { $0.id == selection }
    }

    /// A click without a drag on a card. The card is selected at once; the view opens after `BoardQuickView.settleDelay` (or the system's double-click interval when that is shorter) with no
    /// second tap, so a double click finds the card where it was, and a second tap within the system's interval opens the session (on a card, or on the dim over it once the view has shown).
    func tap(_ id: UUID) {
        let result = BoardQuickView.tap(id, in: quickState)
        if result.tap == .waitForSecondTap { quickTapPoint = NSEvent.mouseLocation }
        setQuick(result.state)
        guard result.tap == .waitForSecondTap else { return open(id) }
        quickTimer?.cancel()
        quickTimer = Task { [weak self] in
            let interval = NSEvent.doubleClickInterval
            let delay = min(interval, BoardQuickView.settleDelay)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.setQuick(BoardQuickView.settle(id, in: self.quickState))
            try? await Task.sleep(for: .seconds(interval - delay))
            guard !Task.isCancelled else { return }
            self.setQuick(BoardQuickView.forget(self.quickState))
        }
    }

    /// Closes the view, keeping the card selected. A card dragged while a first tap's view change waits drops that change (a card cannot be dragged under the dim, so the view is never open
    /// then): SwiftUI says when a drag begins but not whether it ended, so a view opening mid-drag is never wanted.
    func closeQuick() { setQuick(BoardQuickView.closed(quickState)) }

    func dimClicked() {
        let here = NSEvent.mouseLocation
        let result = BoardQuickView.dimClicked(quickState, nearTap: BoardQuickView.near((here.x, here.y), (quickTapPoint.x, quickTapPoint.y)))
        setQuick(result.state)
        if result.click == .openSession, let selection { open(selection) }
    }

    /// A question on a card (Done or Restart on a working session) shows on the card, which the popup would cover, so the view closes (`BoardQuickView.asked`).
    private func ask(_ question: Question) {
        confirming = question
        setQuick(BoardQuickView.asked(quickState))
    }

    /// Reads the shown card's screen again: at each tick, when a read of zmx ends, and when the view opens or follows the selection to another card. It only draws; nothing is kept once the
    /// view is closed (a closed view, or a card of another kind, ends the reads of zmx and drops what they read).
    private func readQuickScreen() {
        let next = quickCard.flatMap { card in model.map { QuickScreen.read(of: card, in: $0, reads: zmxReads) } }
        if next == nil { zmxReads.want(nil) }
        if next != quickScreen { quickScreen = next }
    }

    /// What is in force: the list's choice, All while the list is not shown or when the chosen Space has gone (`BoardSpaces.resolved`).
    var filter: BoardSpaces.Filter { BoardSpaces.resolved(chosen, among: spaces, windows: windows) }

    /// The cards the board shows under the filter, in board order (`BoardOrder`); a column is the ones whose `column` it is. `cards` stays whole, for `board_read` and the ids a session sends to.
    var visibleCards: [Card] {
        let filter = filter
        return filter == .all ? cards : cards.filter { BoardSpaces.shows(filter, cardAt: $0.place) }
    }

    func visibleCards(in column: Column) -> [Card] { visibleCards.filter { $0.column == column } }

    /// How many cards a row of the list counts.
    func count(_ row: BoardSpaces.Filter) -> Int { BoardSpaces.count(row, cardsAt: cards.map(\.place)) }

    /// The list shows beside the Sessions tab's columns while there are two or more Spaces.
    var showsSpaceList: Bool { tab == .sessions && BoardSpaces.listShows(spaceCount: spaces.count) }

    /// What the list has chosen, in a word for Panel access; nil while the list is not shown.
    var filterText: String? {
        guard showsSpaceList else { return nil }
        switch filter {
        case .all: return "every Space"
        case .space(let id): return "Space " + (name(of: id) ?? "")
        case .window(let id):
            guard let window = windows.first(where: { $0.id == id }) else { return "a window" }
            let title = BoardSpaces.windowTitles(in: window.space, among: windows).first { $0.id == id }?.title ?? "a window"
            return title + " of Space " + (name(of: window.space) ?? "")
        case .noSpace: return "the tabs in no Space"
        }
    }

    func name(of space: UUID?) -> String? { spaces.first { $0.id == space }?.name }

    /// The name of a Space for a chip, nil when `filter` is not All or the card has none (`BoardSpaces.showsChip`).
    func chipName(of card: Card) -> String? {
        BoardSpaces.showsChip(under: filter, cardSpace: card.space) ? name(of: card.space) : nil
    }

    /// The board opens on the current Space (the user's choice is not kept between openings; ADR 0058's amendment of 2026-12-09).
    func startFilter(on current: UUID, among spaces: [Space]) {
        self.spaces = spaces
        currentSpace = current
        syncWindows()
        chosen = BoardSpaces.opening(current: current, among: spaces)
    }

    /// A row of the list, clicked or stepped to. The selection moves to the card that takes its place when the selected one is filtered out, as when it leaves the board
    /// (`neighbour`); with none selected (a row with no cards was passed through) the first card that shows, as the board's opening does.
    func choose(_ row: BoardSpaces.Filter) {
        let before = visibleCards
        chosen = row
        keepSelectionVisible(from: before)
        if selection == nil { selection = Self.moved(nil, in: visibleCards, .down) }
    }

    /// ⌘] (1) and ⌘[ (-1) on Sessions with the list showing: the next row up or down the list. False when they are not the board's, and the Space switch takes them.
    func stepFilter(by step: Int) -> Bool {
        // The Spaces as they are now, not as the last tick read them.
        syncSpaces()
        guard tab == .sessions, let next = BoardSpaces.step(from: filter, by: step, among: spaces, windows: windows) else { return false }
        choose(next)
        return true
    }

    private func syncSpaces() {
        guard let model else { return }
        if spaces != model.spaces { spaces = model.spaces }
        if currentSpace != model.currentSpaceID { currentSpace = model.currentSpaceID }
        syncWindows()
    }

    private func syncWindows() {
        guard let model else { return }
        let now = model.boardWindows
        if windows != now { windows = now }
    }

    private func keepSelectionVisible(from before: [Card]) {
        let now = visibleCards
        guard let selection, !now.contains(where: { $0.id == selection }) else { return }
        self.selection = Self.neighbour(of: selection, in: before, surviving: now)
    }

    // MARK: Showing

    /// The board is on screen (again): either tab reads every pane's turn now and once a second after, and asks zmx once which
    /// restored panes still have a session. Sessions also asks the paired Macs and highlights the pane the user was in.
    func appear() {
        appeared = true
        startTicker()
        model?.checkZmx()
        switch tab {
        case .sessions: startSessions()
        case .runs:
            refresh()
        }
    }

    private func startSessions() {
        model?.refreshPeersForBoard()
        model?.refreshPeerRecentForBoard()
        refresh()
        if selection == nil {
            selection = model?.activeTab.flatMap { active in visibleCards.first { $0.id == active.id }?.id }
                ?? Self.moved(nil, in: visibleCards, .down)
        }
    }

    /// The cards are read once a second while the board shows, on either tab. Only Sessions asks the paired Macs.
    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                // A hidden Varnick reads nothing; it is read again when it shows (`LauncherModel.panelDidShow`).
                if VarnickShown.isUp {
                    if self.tab == .sessions { self.model?.refreshPeersForBoard() }
                    self.refresh()
                }
            }
        }
    }

    private func stopTicker() {
        ticker?.cancel()
        ticker = nil
    }

    /// Tab and ⇧Tab. The cards keep their tick on both tabs, and returning to Sessions asks the paired Macs again.
    func show(_ next: Tab) {
        guard next != tab else { return }
        tab = next
        confirming = nil
        closeQuick()
        guard appeared else { return }
        switch next {
        case .runs:
            refresh()
        case .sessions:
            startSessions()
        }
    }

    func close() {
        appeared = false
        confirming = nil
        closeQuick()
        stopTicker()
        selection = nil
    }

    // MARK: Cards

    /// One card per tab with a Claude pane here, then each paired Mac's tabs that no tab here shows, then the ended tabs, then the
    /// Completed ones. A tab of a Mac no longer paired is hidden.
    func refresh() {
        lookAtPanes()
        rebuildCards()
    }

    /// Each pane with no watch of its own (a restored pane not opened yet; `ClaudeSession.readsOwnTurn`) is looked at off the main thread, and the cards are drawn again
    /// once the look has found something. A pane with a watch is as fresh as its last tick (every half second), so the board asks it nothing.
    private func lookAtPanes() {
        guard let model else { return }
        for tab in model.shownTabs {
            for pane in tab.claudeSessions where pane.isClaude && !pane.isOnPeer && !pane.readsOwnTurn {
                Task { [weak self, weak pane] in
                    guard let pane, await pane.checkTurnAway(), let self, self.appeared else { return }
                    self.rebuildCards()
                }
            }
        }
    }

    private func rebuildCards() {
        guard let model else { return }
        // What was shown before the cards and the Spaces are read again, for the card that takes the selection's place.
        let previous = visibleCards
        syncSpaces()
        var next: [Card] = []
        for tab in model.shownTabs {
            if let card = card(for: tab, model) { next.append(card) }
        }
        next += model.boardPeerTabs.compactMap { card(for: $0, model) }
        func paired(_ record: TabRecord) -> Bool {
            record.host.map { id in PeerManager.shared.peers.contains { $0.id == id } } ?? true
        }
        for record in model.ended where paired(record) && !next.contains(where: { $0.id == record.id }) {
            if let card = card(for: record, closed: .ended(at: record.lastUsed, midTurn: record.endedMidTurn == true), note: model.hostAsk[record.id]?.text, model) { next.append(card) }
        }
        for record in model.completed where paired(record) {
            if let card = card(for: record, closed: .done(at: record.completedAt ?? record.lastUsed), note: model.completedNote(for: record), model) {
                next.append(card)
            }
        }
        // Every column is newest update first (`Card.updated`), ties by title; the selection is an id, so it stays on its card when the order changes.
        let order = BoardOrder.ordered(next.map { BoardOrder.Entry(id: $0.id, title: $0.title, updated: $0.updated) }).map(\.id)
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        next.sort { (place[$0.id] ?? 0) < (place[$1.id] ?? 0) }
        if let confirming, !next.contains(where: { $0.id == confirming.id && $0.asksBeforeDone }) { self.confirming = nil }
        if next != cards { cards = next }
        keepSelectionVisible(from: previous)
        readQuickScreen()
        if tab == .runs { runs.refresh() }
    }

    /// The card that takes the highlight when `id` leaves the board: the next in its column, else the
    /// one before it, else the first card.
    static func neighbour(of id: UUID, in old: [Card], surviving next: [Card]) -> UUID? {
        let kept = Set(next.map(\.id))
        if let card = old.first(where: { $0.id == id }) {
            let column = old.filter { $0.column == card.column }
            if let at = column.firstIndex(where: { $0.id == id }),
               let found = (Array(column[(at + 1)...]) + column[..<at].reversed()).first(where: { kept.contains($0.id) }) {
                return found.id
            }
        }
        return moved(nil, in: next, .down)
    }

    /// A tab here with a Claude pane. A Done on another machine's tab that waits for its host, or was refused, says so in the card's note.
    private func card(for tab: ClaudeTab, _ model: LauncherModel) -> Card? {
        let claude = tab.claudeSessions
        guard !claude.isEmpty else { return nil }
        let titled = tab.focused.isClaude ? tab.focused : claude[0]
        let at = place(of: tab, model)
        return Card(id: tab.id,
                    title: tab.name ?? titled.label,
                    pills: model.pills(for: titled.record),
                    hostName: titled.hostName,
                    folder: titled.record.folderName,
                    lines: claude.map(line(for:)),
                    note: model.hostAsk[tab.id]?.text,
                    space: at.space, window: at.window, hasTab: true)
    }

    /// The window a tab sits in, with its Space; the stage, which is no window of one, and a window that does not resolve are none.
    private func place(of tab: ClaudeTab, _ model: LauncherModel) -> BoardSpaces.Place {
        BoardSpaces.cardPlace(window: model.surface(of: tab).id, among: windows, spaces: spaces)
    }

    private func line(for pane: ClaudeSession) -> Card.Line {
        let standing: Card.Standing
        if !pane.started, !pane.isOnPeer, model?.hasZmxSession(pane) == false {
            standing = .resumes   // whatever its file says: a session killed mid-turn leaves working behind
        } else if let turn = pane.turn {
            standing = .turn(turn.turn, since: turn.since)
        } else {
            standing = .unknown(lastUsed: pane.record.lastUsed)
        }
        return Card.Line(id: pane.id, title: pane.label, standing: standing, background: pane.turn?.background ?? BackgroundWork(),
                         note: pane.awayNote, written: pane.isOnPeer ? nil : BoardOrder.updated([pane.transcriptWrittenAt, standing == .resumes ? pane.record.lastUsed : nil]),
                         foreign: pane.isOnPeer, context: pane.isOnPeer ? nil : pane.context)
    }

    /// A paired Mac's open tab that no tab here shows. A session's turn is the Mac's reply, begun that many seconds before the reply
    /// came (the Macs' clocks needn't agree).
    private func card(for tab: LauncherModel.PeerOpenTab, _ model: LauncherModel) -> Card? {
        guard let first = tab.rows.first else { return nil }
        let answered = model.peerOpenSessionsAnsweredAt[tab.peer.id] ?? Date()
        let lines = tab.rows.map { row -> Card.Line in
            let standing: Card.Standing = row.info.turn.map {
                .turn($0, since: Turn.began(ageSeconds: row.info.turnAge, before: answered))
            } ?? .unknown(lastUsed: nil)
            return Card.Line(id: row.paneID ?? tab.id, title: row.info.title, standing: standing, note: row.controlNote,
                             foreign: true)
        }
        return Card(id: tab.id,
                    title: tab.name ?? first.info.title,
                    pills: model.pills(folder: first.info.folder, agent: first.info.agent, host: tab.peer.id),
                    hostName: tab.peer.name,
                    folder: (first.info.folder as NSString).lastPathComponent,
                    lines: lines,
                    note: model.hostAsk[tab.id]?.text,
                    hasNoPane: true)
    }

    /// A tab in Completed or an ended card, with its Claude sessions as they were.
    private func card(for record: TabRecord, closed: Card.Standing, note: String?, _ model: LauncherModel) -> Card? {
        guard let titled = record.leading else { return nil }
        return Card(id: record.id,
                    title: record.title,
                    pills: model.pills(for: titled),
                    hostName: titled.host.map { PeerManager.shared.name(of: $0) },
                    folder: titled.folderName,
                    lines: record.claudeRecords.map {
                        Card.Line(id: $0.id, title: $0.listTitle, standing: closed, foreign: $0.host != nil)
                    },
                    closed: closed,
                    note: note)
    }

    // MARK: Keys

    /// The keys the board takes: Tab and ⇧Tab switch tabs; the Runs tab takes the rest while it shows (`RunsBoard.key`). On
    /// Sessions, ←/→ column, ↑/↓ card, ↩ opens, space shows or hides the quick view of the selected card, D, the End session key and the Mark tab done key mark done, R and the
    /// Restart session key restart, esc cancels a question, else closes the quick view, else closes the board. With two or more Spaces ⌘[ and ⌘] (Previous and Next Space) step the Space list instead of switching
    /// Space. A modified ↩ is taken and does nothing; anything else goes on.
    func key(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(KeyCombo.relevant)
        if Int(event.keyCode) == kVK_Tab, flags.isSubset(of: .shift) {
            let order = Tab.allCases
            if let at = order.firstIndex(of: tab) {
                show(order[(at + (flags.contains(.shift) ? order.count - 1 : 1)) % order.count])
            }
            return true
        }
        if tab == .runs { return runs.key(event) }
        let plain = flags.isEmpty
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter: if plain { openSelected() }
        case kVK_Space where plain: setQuick(BoardQuickView.space(quickState))
        case kVK_Escape where plain:
            switch BoardQuickView.escape(questionAsked: confirming != nil, viewOpen: quickOpen) {
            case .cancelQuestion: confirming = nil
            case .closeView: closeQuick()
            case .closeBoard: model?.closeBoard()
            }
        case kVK_LeftArrow where plain: selection = Self.moved(selection, in: visibleCards, .left)
        case kVK_RightArrow where plain: selection = Self.moved(selection, in: visibleCards, .right)
        case kVK_UpArrow where plain: selection = Self.moved(selection, in: visibleCards, .up)
        case kVK_DownArrow where plain: selection = Self.moved(selection, in: visibleCards, .down)
        case kVK_ANSI_D where plain: if !event.isARepeat { doneSelected() }
        case kVK_ANSI_R where plain: restartSelected()
        default:
            guard let action = Settings.shared.action(for: event) else { return false }
            // Previous Space and Next Space step the list while it shows; with one Space, or on Runs, they are the Space switch's, as before.
            if action == .previousSpace || action == .nextSpace { return stepFilter(by: action == .nextSpace ? 1 : -1) }
            guard action == .endPane || action == .doneSession || action == .restartSession else { return false }
            // With no card selected, nothing: the key is still taken, never let through to the tab.
            if action == .restartSession { restartSelected() } else { doneSelected() }
        }
        return true
    }

    func openSelected() {
        if let selection { open(selection) }
    }

    /// Why a session may not press ↩ now (`keys`, Panel access): refused on an ended, Completed or paired Mac's card, whose `open` starts a
    /// session; allowed to show a pane here, a stopped one included (it starts in its own tab, as with `show pane:`; where-it-breaks).
    func returnRefusal() -> String? {
        if tab == .runs { return "↩ on a run opens it, which may resume a session" }
        guard let card = selection.flatMap({ id in cards.first { $0.id == id } }) else { return nil }
        if card.column == .completed || card.isEnded || card.hasNoPane {
            return "↩ on this card would reopen a tab or open a paired Mac's, which starts sessions"
        }
        return nil
    }

    /// ↩ on a card: the tab, with the pane of its most urgent session focused (`pane` names another). A Completed or ended card reopens
    /// its tab whole, and a paired Mac's tab opens its sessions on their cards.
    func open(_ id: UUID, focusing pane: UUID? = nil) {
        guard let card = cards.first(where: { $0.id == id }) else { return }
        if card.column == .completed {
            model?.openCompleted(id)
        } else if card.isEnded {
            model?.openEnded(id)
        } else if card.hasNoPane {
            // Never takes control: the panes open on their cards, where Take over is.
            model?.openPeerTab(id, focusing: pane ?? card.lead.id)
        } else {
            model?.showTab(id, focusing: pane ?? card.lead.id)
        }
    }

    func doneSelected() {
        if let selection { done(selection) }
    }

    /// Done on a card closes every pane of its tab (`markDone`), asking first while a session works. A paired Mac's tab is closed by its host
    /// (ADR 0045), with or without a tab here (`markPeerDone`), by the same question. An ended card moves to Completed (`markEndedDone`)
    /// with none.
    func done(_ id: UUID) {
        guard let card = cards.first(where: { $0.id == id }), card.column != .completed else { return }
        selection = id
        if card.isEnded {
            model?.markEndedDone(id)
            return
        }
        if card.asksBeforeDone, confirming != Question(id: id, kind: .done) {
            ask(Question(id: id, kind: .done))
            return
        }
        confirming = nil
        if card.hasNoPane { model?.markPeerDone(id) } else { model?.markDone(id) }
    }

    func restartSelected() {
        if let selection { restart(selection) }
    }

    /// Restart on a card starts its one Claude pane's claude again on the same conversation (`LauncherModel.restart`), asking first
    /// while it works. Nothing for an ended, Completed or paired Mac's card, a pane showing a card, or a tab with several Claude panes.
    func restart(_ id: UUID) {
        guard let card = cards.first(where: { $0.id == id }), card.column != .completed, !card.isEnded, !card.hasNoPane,
              model?.canRestart(id) == true else { return }
        selection = id
        if card.asksBeforeDone, confirming != Question(id: id, kind: .restart) {
            ask(Question(id: id, kind: .restart))
            return
        }
        confirming = nil
        model?.restart(id)
    }

    /// A card dropped on Completed. One that asks before Done only shows its question, however many times it
    /// is dropped, so a drop never ends a working session; any other goes through `done`. Completed cards
    /// can't be dragged, and the payload is checked against the board's own cards (a dragged Space's `space:` string is no card id, so it is refused).
    func drop(_ payload: String) -> Bool {
        guard let id = UUID(uuidString: payload), let card = cards.first(where: { $0.id == id }),
              card.column != .completed else { return false }
        if card.asksBeforeDone {
            selection = id
            ask(Question(id: id, kind: .done))
        } else {
            done(id)
        }
        return true
    }

    /// A card dropped on a Space's row or a window's row of the list: its tab goes to that window, or to the Space's first window or a new one (`BoardSpaces.drop`, moved by
    /// `LauncherModel.moveTabFromBoard`, the move the strip's drag and the move picker make). The card stays in its column, the board stays up, and the list counts the move at once.
    /// False when the drop was not taken (a refusal says why in `dropNote`).
    func drop(_ payload: String, on row: BoardSpaces.Filter) -> Bool {
        guard tab == .sessions, let model, let id = UUID(uuidString: payload), let card = cards.first(where: { $0.id == id }) else { return false }
        syncSpaces()
        let dropped: BoardSpaces.Dropped = card.hasTab ? .tab(inWindow: card.window) : .noTab
        let result = BoardSpaces.drop(on: row, dropped: dropped, windows: windows, keyed: model.keyedWindow(in: row), among: spaces)
        switch result {
        case .nothing:
            return false
        case .refuse(let why):
            say(why)
            NSSound.beep()
            return false
        case .move, .moveToNewWindow:
            guard model.moveTabFromBoard(id, result) else {
                say("That tab is gone")
                return false
            }
            dropNote = nil
            refresh()
            return true
        }
    }

    /// A Space's row dropped on another Space's row, or on one of that Space's window rows (the Space it sits in): the dragged Space takes that Space's place in the order
    /// (`LauncherModel.moveSpace`), and the list and its digits follow at once. False for a payload that is not a Space's (`Spaces.draggedSpace`: a card's bare id is not), and for All and No Space.
    func dropSpace(_ payload: String, on row: BoardSpaces.Filter) -> Bool {
        guard tab == .sessions, let model, let dragged = Spaces.draggedSpace(from: payload) else { return false }
        syncSpaces()
        let target: UUID
        switch row {
        case .space(let id): target = id
        case .window(let id):
            guard let space = windows.first(where: { $0.id == id })?.space else { return false }
            target = space
        case .all, .noSpace: return false
        }
        model.moveSpace(dragged, onto: target)
        syncSpaces()
        return true
    }

    private func say(_ text: String) {
        dropNote = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if let self, self.dropNote == text { self.dropNote = nil }
        }
    }

    /// Keep: the question on a working card goes away.
    func keep() { confirming = nil }

    /// The selection after an arrow key: the next card in the column, or the card at the same height in the
    /// next column that has any. Nothing selected starts at the first card.
    static func moved(_ selection: UUID?, in cards: [Card], _ direction: Direction) -> UUID? {
        moved(selection, lists: Column.allCases.map { column in cards.filter { $0.column == column }.map(\.id) }, direction)
    }

    /// `moved` over each column's ids, left to right.
    static func moved<ID: Equatable>(_ selection: ID?, lists: [[ID]], _ direction: Direction) -> ID? {
        guard let selection, let at = lists.indices.lazy.compactMap({ c in
            lists[c].firstIndex { $0 == selection }.map { (column: c, row: $0) }
        }).first else {
            return lists.first { !$0.isEmpty }?.first
        }
        var (column, row) = at
        switch direction {
        case .down: row = min(row + 1, lists[column].count - 1)
        case .up: row = max(row - 1, 0)
        case .left, .right:
            let step = direction == .right ? 1 : -1
            var next = column + step
            while lists.indices.contains(next) {
                if !lists[next].isEmpty {
                    column = next
                    row = min(row, lists[next].count - 1)
                    break
                }
                next += step
            }
        }
        return lists[column][row]
    }
}

// MARK: - View

struct SessionBoardView: View {
    @ObservedObject var board: SessionBoard
    let close: () -> Void

    /// What lies over the board behind the quick view popup.
    private static let dim = Color.black.opacity(0.5)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "rectangle.split.3x1").foregroundStyle(.secondary)
                tabButton("Sessions", .sessions)
                tabButton("Runs", .runs)
                Spacer()
                if board.tab == .sessions { KeyHint(label: "Quick view", keys: ["space"]) }
                KeyHint(label: "Open", keys: ["↩"])
                if board.tab == .sessions {
                    KeyHint(label: "Restart", keys: ["R"])
                    ShortcutHint(label: "", action: .restartSession)
                    ShortcutHint(label: "Done", action: .endPane)
                }
                KeyHint(label: "Switch", keys: ["⇥"])
                Button(action: close) { KeyHint(label: "Close", keys: ["esc"]) }
                    .buttonStyle(.plain)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, Theme.gutter)
            .frame(height: LauncherModel.searchHeight)
            .background(WindowDragArea())
            // The popup dims the header with the rest of the board, but the header keeps its buttons and its drag.
            .overlay { if board.quickCard != nil { Self.dim.allowsHitTesting(false) } }
            Theme.hairline.frame(height: 1)

            switch board.tab {
            case .sessions:
                // The times count from the clock, so they redraw each second without the board publishing.
                GeometryReader { geometry in
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(alignment: .top, spacing: 0) {
                            if board.showsSpaceList {
                                BoardSpaceList(board: board)
                                Theme.hairline.frame(width: 1)
                            }
                            HStack(alignment: .top, spacing: 8) {
                                ForEach(SessionBoard.Column.allCases) { column in
                                    BoardColumn(board: board, column: column, now: context.date)
                                }
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                        // The quick view is a popup over the dimmed board; a click on the dim closes it and goes no further (`BoardQuickView.dimClicked`).
                        .overlay {
                            if let quick = board.quickCard {
                                let place = BoardQuickView.frame(boardWidth: geometry.size.width, areaHeight: geometry.size.height)
                                ZStack(alignment: .topLeading) {
                                    Self.dim.contentShape(Rectangle()).onTapGesture { board.dimClicked() }
                                    BoardQuickPopup(board: board, card: quick, now: context.date)
                                        .frame(width: place.width, height: place.height)
                                        .offset(x: place.left, y: place.top)
                                }
                            }
                        }
                    }
                }
            case .runs:
                RunsBoardView(board: board.runs)
            }
        }
    }

    private func tabButton(_ title: String, _ tab: SessionBoard.Tab) -> some View {
        let on = board.tab == tab
        return Button { board.show(tab) } label: {
            Text(title)
                .font(.system(size: 15, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.primary : Color.secondary)
        }
        .buttonStyle(.plain)
    }
}

private struct BoardColumn: View {
    @ObservedObject var board: SessionBoard
    let column: SessionBoard.Column
    let now: Date
    /// A card is being dragged over Completed.
    @State private var targeted = false

    var body: some View {
        let cards = board.visibleCards(in: column)
        let needing = cards.filter { card in card.closed == nil && card.lines.contains { $0.turn == .permission } }.count
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                dot
                Text(column.title).font(.system(size: 13, weight: .medium))
                Text("\(cards.count)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .background(Theme.tileFill, in: Capsule())
                Spacer(minLength: 0)
                if column == .stopped, needing > 0 {
                    Text("\(needing) need\(needing == 1 ? "s" : "") permission")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            .frame(height: 30)
            .padding(.horizontal, 6)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 6) {
                        if cards.isEmpty {
                            Text(column.empty)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 22)
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4])))
                        }
                        ForEach(cards) { card in
                            BoardCardView(card: card, now: now, selected: board.selection == card.id, spaceName: board.chipName(of: card),
                                          confirming: board.confirming?.id == card.id ? board.confirming?.kind : nil,
                                          done: { board.done(card.id) }, restart: { board.restart(card.id) }, keep: board.keep)
                                .id(card.id)
                                // One tap gesture, not a simultaneous one: a Button in the card (the question's End it and Keep) takes its tap alone. A second tap in time opens the session (`tap`).
                                .onTapGesture { board.tap(card.id) }
                                .draggableToCompleted(card, began: board.closeQuick)
                        }
                    }
                    .padding(.horizontal, 1)
                    .padding(.bottom, 8)
                }
                .scrollIndicators(.never)
                .onChange(of: board.selection) { _, id in
                    if let id, cards.contains(where: { $0.id == id }) { proxy.scrollTo(id) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(targeted ? Theme.sourceColor("claude").opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Theme.sourceColor("claude").opacity(targeted ? 0.6 : 0), lineWidth: 1.5)
            .allowsHitTesting(false))
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            column == .completed && items.first.map(board.drop) == true
        } isTargeted: { targeted = column == .completed && $0 }
    }

    @ViewBuilder private var dot: some View {
        switch column {
        case .running: Circle().fill(Theme.sourceColor("claude")).frame(width: 9, height: 9)
        case .stopped: Circle().strokeBorder(Color.secondary, lineWidth: 1.5).frame(width: 9, height: 9)
        case .completed: Circle().fill(.tertiary).frame(width: 9, height: 9)
        }
    }
}

/// The card's one small line of the context window: the model, and for a 200k model a short bar and "62%", else the tokens ("312k").
private struct ContextLine: View {
    let context: ContextUse

    var body: some View {
        HStack(spacing: 6) {
            Text(context.modelName).lineLimit(1)
            if let fraction = context.fraction {
                Capsule().fill(Color.primary.opacity(0.12)).frame(width: 34, height: 3)
                    .overlay(alignment: .leading) {
                        Capsule().fill(context.isNearFull ? Color.orange : Color.secondary).frame(width: 34 * fraction, height: 3)
                    }
            }
            Text(context.amount).foregroundStyle(context.isNearFull ? Color.orange : Color.secondary).lineLimit(1).layoutPriority(1)
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.tertiary)
        .help(context.detail)
    }
}

/// The Standard card: title, the session list's pills, then the folder when no pill says it, the turn
/// with how long it has lasted, and the mark when Claude waits on the user mid-turn.
private struct BoardCardView: View {
    let card: SessionBoard.Card
    let now: Date
    let selected: Bool
    /// The name of the card's Space, when the board shows every Space (`SessionBoard.chipName`).
    let spaceName: String?
    /// The card asks whether to end a working session, or whether to restart it.
    let confirming: SessionQuestionKind?
    /// End it.
    let done: () -> Void
    /// Restart it.
    let restart: () -> Void
    let keep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            if !card.pills.words.isEmpty || spaceName != nil {
                HStack(spacing: 6) {
                    SessionPillBadges(pills: card.pills, hostName: card.hostName)
                    if let spaceName { WordBadge(text: spaceName, tint: Theme.spaceTint).lineLimit(1).truncationMode(.tail) }
                }
            }
            HStack(spacing: 6) {
                if card.pills.project == nil {
                    Text(card.folder).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(turnText)
                    .foregroundStyle(card.inRunningColumn ? Theme.sourceColor("claude") : .secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let mark = card.mark {
                    OrangeMark(text: mark).layoutPriority(2)
                }
            }
            .font(.system(size: 11.5))
            if card.closed == nil, let context = card.lead.context {
                ContextLine(context: context)
            }
            if card.lines.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(card.lines) { line in
                        HStack(spacing: 6) {
                            Text(line.title).lineLimit(1)
                            Text(lineText(line))
                                .foregroundStyle(line.isRunning && card.closed == nil ? Theme.sourceColor("claude") : .secondary)
                                .lineLimit(1)
                                .layoutPriority(1)
                            if let mark = line.mark, card.closed == nil {
                                Text(mark).font(.system(size: 9.5, weight: .bold)).foregroundStyle(Color.orange).lineLimit(1).fixedSize()
                            }
                        }
                        .font(.system(size: 11))
                    }
                }
            }
            if selected, card.column == .completed || card.isEnded {
                Text("↩ reopens the tab").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            if let kind = confirming {
                // The session that works, whichever is the card's most urgent.
                let working = card.lines.first(where: \.isRunning) ?? card.lead
                WorkingSessionQuestion(kind: kind, turn: working.turn, background: working.background,
                                       confirm: kind == .done ? done : restart, keep: keep).padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? Theme.selection : Theme.tileFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(confirming != nil ? Theme.sourceColor("claude").opacity(0.6)
                          : selected ? Color.primary.opacity(0.26) : Theme.hairline, lineWidth: 1))
        .contentShape(Rectangle())
    }

    private var turnText: String {
        let text = card.turnText(at: now)
        // A tab with several sessions lists their notes under the card; with one, its note is the card's.
        let note = card.note ?? (card.closed == nil && card.lines.count == 1 ? card.lead.note : nil)
        return note.map { text + " · " + $0 } ?? text
    }

    /// A session's turn on the list under a card with several, with its own note.
    private func lineText(_ line: SessionBoard.Card.Line) -> String {
        let text = card.closed == nil ? line.turnText(at: now) : ""
        return line.note.map { text.isEmpty ? $0 : text + " · " + $0 } ?? text
    }
}

/// The list down the Sessions tab's left side (shown from two Spaces): `BoardSpaces.drawnRows`, so the order drawn is the order checked: All, each Space with its digit key and its count and
/// its windows under it (named as the move picker names them, each with its count), then No Space; a dot marks the current Space. A row filters the three columns (`SessionBoard.choose`);
/// ⌘[ and ⌘] step the Spaces. A card dragged onto a Space or a window moves its tab there (`SessionBoard.drop(_:on:)`); All and No Space take no drop, since a tab is always in a window. A Space's row dragged onto another's reorders the Spaces (`SessionBoard.dropSpace`).
private struct BoardSpaceList: View {
    @ObservedObject var board: SessionBoard
    /// The row a card or a Space is being dragged over.
    @State private var targeted: BoardSpaces.Filter?

    static let width: CGFloat = 196

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Spaces").font(.system(size: 11.5)).foregroundStyle(.secondary).padding(.leading, 8).padding(.bottom, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(BoardSpaces.drawnRows(among: board.spaces, windows: board.windows), id: \.self) { row in
                        if row == .noSpace { rule }
                        line(row)
                        if row == .all { rule }
                    }
                }
            }
            .scrollIndicators(.never)
            Spacer(minLength: 0)
            if let note = board.dropNote {
                Text(note).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.leading, 8)
            }
            HStack(spacing: 6) {
                Text("Step").foregroundStyle(.secondary)
                ShortcutHint(label: "", action: .previousSpace)
                ShortcutHint(label: "", action: .nextSpace)
            }
            .font(.system(size: 11.5))
            .padding(.leading, 8)
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var rule: some View { Theme.hairline.frame(height: 1).padding(.vertical, 4).padding(.horizontal, 4) }

    private func line(_ row: BoardSpaces.Filter) -> some View {
        let on = board.filter == row
        let isWindow: Bool
        var title = "All"
        var digit: ShortcutAction?
        var current = false
        switch row {
        case .all: isWindow = false
        case .noSpace:
            isWindow = false
            title = "No Space"
        case .space(let id):
            isWindow = false
            title = board.name(of: id) ?? ""
            current = id == board.currentSpace
            digit = board.spaces.firstIndex { $0.id == id }.flatMap { index in ShortcutAction.allCases.first { $0.spaceDigit == index + 1 } }
        case .window(let id):
            isWindow = true
            title = board.windows.first { $0.id == id }.flatMap { window in
                BoardSpaces.windowTitles(in: window.space, among: board.windows).first { $0.id == id }?.title
            } ?? "Window"
        }
        let takesDrop = row != .all && row != .noSpace
        let over = takesDrop && targeted == row
        // A tap gesture and `onDrag`, as the cards have them, not a Button, whose own mouse tracking may keep a drag from starting.
        return HStack(spacing: 6) {
            if !isWindow { Circle().fill(current ? Theme.spaceTint : .clear).frame(width: 6, height: 6) }
            Text(title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 2)
            if let digit { ShortcutHint(label: "", action: digit) }
            Text("\(board.count(row))").foregroundStyle(.secondary).monospacedDigit()
        }
        .font(.system(size: isWindow ? 11 : 11.5, weight: on ? .medium : .regular))
        .foregroundStyle(on ? Color.primary : Color.secondary)
        .padding(.leading, isWindow ? 26 : 8).padding(.trailing, 8).padding(.vertical, isWindow ? 3 : 5)
        .background(over ? Theme.sourceColor("claude").opacity(0.18) : on ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder(Theme.sourceColor("claude").opacity(over ? 0.6 : 0), lineWidth: 1.5)
            .allowsHitTesting(false))
        .contentShape(Rectangle())
        // One element for VoiceOver, "Work, 3 sessions", pressed by its action.
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(board.count(row)) \(board.count(row) == 1 ? "session" : "sessions")")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { board.choose(row) }
        .onTapGesture { board.choose(row) }
        .draggableSpace(row)
        // A Space's row dropped here reorders the Spaces; a card's id moves its tab. The two payloads never read as each other (`Spaces.draggedSpace`).
        .dropDestination(for: String.self) { items, _ in
            guard takesDrop, let item = items.first else { return false }
            return Spaces.draggedSpace(from: item) != nil ? board.dropSpace(item, on: row) : board.drop(item, on: row)
        } isTargeted: { inside in
            if inside, takesDrop { targeted = row } else if targeted == row { targeted = nil }
        }
    }
}

/// What a working session is asked before it is ended or restarted.
enum SessionQuestionKind { case done, restart }

/// The question asked before ending or restarting a session that is mid-turn: inside a Running card Done or Restart was
/// pressed on (or Done dropped on Completed), and inside a Claude pane Done or Restart was pressed in.
struct WorkingSessionQuestion: View {
    var kind = SessionQuestionKind.done
    let turn: Turn?
    /// What is running in the background; Restart names it, whatever the turn, since it ends it.
    var background = BackgroundWork()
    /// End it, or restart it, as `kind` says.
    let confirm: () -> Void
    let keep: () -> Void

    private var lead: String {
        let state = turn == .background ? "Background work is running" : "Claude is working"
        return kind == .restart && !background.isEmpty ? "\(state) (\(background.text)). " : state + ". "
    }

    var body: some View {
        let accent = Theme.sourceColor("claude")
        VStack(alignment: .leading, spacing: 6) {
            (Text(lead) + Text(kind == .restart ? "Restart this session?" : "End this tab?").bold().foregroundColor(accent))
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                button(kind == .restart ? "Restart" : "End it", solid: true, action: confirm)
                button("Keep", solid: false, action: keep)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(accent.opacity(0.5), lineWidth: 1))
    }

    private func button(_ title: String, solid: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: solid ? .semibold : .regular))
                .padding(.horizontal, 9).padding(.vertical, 2)
                .background(solid ? Theme.sourceColor("claude") : Theme.tileFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(solid ? Theme.onAccent : Color.secondary)
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    /// A Space's row of the list can be dragged onto another Space's row to reorder the Spaces, carrying `space:` and its id (`Spaces.dragPayload`), which is not a card's bare id; All,
    /// No Space and a window's row cannot.
    @ViewBuilder func draggableSpace(_ row: BoardSpaces.Filter) -> some View {
        if case .space(let id) = row {
            onDrag { NSItemProvider(object: Spaces.dragPayload(of: id) as NSString) }
        } else {
            self
        }
    }

    /// A card that isn't done can be dragged to Completed, carrying its id; a Completed card can't be dragged.
    /// The drag starts after a few points of movement, so the card's clicks still reach it; `began` is called as the drag begins (`onDrag`'s closure, which runs then), as plain text the
    /// Completed column's `dropDestination(for: String.self)` takes as before.
    @ViewBuilder func draggableToCompleted(_ card: SessionBoard.Card, began: @escaping () -> Void) -> some View {
        if card.column == .completed {
            self
        } else {
            onDrag {
                began()
                return NSItemProvider(object: card.id.uuidString as NSString)
            }
        }
    }
}
