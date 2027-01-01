import Carbon
import Combine
import VarnickPeer
import SwiftUI

@MainActor
final class LauncherModel: ObservableObject {
    enum SemanticStatus { case off, pending, ok, failed }

    @Published var query = "" {
        didSet {
            if query != oldValue { dropErrorOfTheLastQuery() }
            runSearch()
        }
    }

    /// Session matches first, then page matches.
    @Published var results: [SearchResult] = []

    /// How many of `results` lead as Claude sessions; the rest are pages.
    @Published var sessionCount = 0

    @Published var selection = 0 {
        didSet { if !settingResults { userPicked = true } }
    }

    /// The session row of a prompt the user moved to; nil while the prompt line has the highlight.
    @Published var promptSelection: Int?

    /// What each session row of a prompt shows as pills, worked out when the rows are set and never while one is drawn.
    @Published var promptPills: [Int64: SessionPills] = [:]

    /// What each session row of a prompt says it is doing (a pane's turn, or where its tab stands), worked out with the pills.
    @Published var promptStates: [Int64: String] = [:]

    /// What each session row of a prompt reads beyond the search's row: what the session is and the exchanges that hold the words, read off the main thread
    /// (`loadBlurbs`). A row shows what it has meanwhile.
    @Published var promptBlurbs: [Int64: SessionBlurb.Card] = [:]

    /// The rows and words the blurbs in flight or on screen were asked for, so the same ask is not made twice, and the read in flight.
    var blurbAsked: (ids: [Int64], terms: [String])?
    /// The words of the message the rows were last listed for (`loadBlurbs`), which the rows' hits are shown for: the list and the window's height read them on every change.
    var promptTerms: [String] = []
    var blurbTask: Task<Void, Never>?

    @Published var semanticStatus: SemanticStatus = .off

    @Published var rerankStatus: SemanticStatus = .off

    /// Pages before this index (counted after the sessions) were judged relevant; the rest are
    /// "less relevant". Sessions are never judged.
    @Published var relevantCount: Int?

    /// Who produced the scores on screen (or failed to), which can differ from the current setting
    /// after a switch.
    @Published var rerankedBy: RelevanceBackend?

    /// Claude tabs in display order (new ones last, until dragged); each holds one or more
    /// split panes (sessions). They keep running while hidden.
    @Published var tabs: [ClaudeTab] = [] {
        didSet {
            rebuildRecent()
            reconcileWindows(from: oldValue)
            refreshStrips()
            for surface in surfaces { surface.strip.watch(tabs) }
        }
    }

    /// This Mac's automations, their Runs (a file of its own, option 01 of `work-cant-be-saved-or-chained`) and the runner that fires them
    /// (`startAutomations`).
    let automations = AutomationStore()

    let taskRuns = TaskRunStore()

    let automationRunner = AutomationRunner()

    /// The tabs a person sees: `tabs` less the runs of automations nobody has opened (`ClaudeTab.isHiddenRun`). Every list of tabs for the eye
    /// reads this: the strip, the session list and its selection, the board's cards, the keys' rows. Lookups, saving, the
    /// launch sweep, the notifier and the host's listing read `tabs`.
    var shownTabs: [ClaudeTab] { tabs.filter { !$0.isHiddenRun } }

    /// Where a tab being dragged in the header or the Tabs list will land.
    let tabDrag = TabDrag()

    /// The stage: no window. It holds no tab and shows nothing, is never ordered in, and is what the keyboard is "in" when no window of Varnick's has it and where an overlay goes
    /// over the main display. A tab window is a surface of its own (`TabWindows.swift`); "the tab on screen" is read in two meanings (where-it-breaks, Windows): the key window's
    /// (`activeTab`) or any visible window's (`isShownInVisibleWindow`).
    let stageSurface = TabSurface(id: nil)

    /// The tab windows, in the order they were made. Their surfaces own their windows.
    @Published var windowSurfaces: [TabSurface] = []

    /// The tab on screen in the key window: what every shortcut acts on. nil when no window has the keyboard, or the one that has it is empty.
    var activeTab: ClaudeTab? { keySurface.shown }

    /// Focused pane of the tab on screen in the key window.
    var activeSession: ClaudeSession? { activeTab?.focused }

    /// The tab window the launcher was brought up for (⌘N or + in that window): a tab started from it opens there. Cleared when Varnick is shown or hidden any other way, and when
    /// a tab has opened.
    var searchTarget: TabSurface?

    /// The window an overlay is up over (`openSearchOverlay`), or the stage when it is over the main display; nil when none is up.
    var overlaySurface: TabSurface?

    /// What the overlay holds. One at a time: each replaces the other (`openSearchOverlay`, `openBoardOverlay`, `openViewOverlay`). Settings, Resources and the cards are views
    /// as overlays over a window (option 06 of `tabs-tied-to-one-window`, slice (c)); a card is answered, never replaced.
    enum OverlayContent { case launcher, board, settings, resources, card }

    var overlayContent = OverlayContent.launcher

    /// The overlay is up and holds the session board.
    var overlayBoard: Bool { overlaySurface != nil && overlayContent == .board }

    /// The overlay is up and holds the launcher's search.
    var overlayLauncher: Bool { overlaySurface != nil && overlayContent == .launcher }

    /// Settings (⌘,) is up, as the overlay.
    var showingSettings: Bool { overlaySurface != nil && overlayContent == .settings }

    /// Resources (⌘⇧M, `!resources`) is up, as the overlay.
    var showingResources: Bool { overlaySurface != nil && overlayContent == .resources }

    /// The overlay is up and holds a card (the Restart Varnick card, the update's question or the Quit card).
    var overlayCard: Bool { overlaySurface != nil && overlayContent == .card }

    /// A card is asked and not yet answered.
    var cardIsUp: Bool { askingRestart || askingQuit }

    /// Whether the card had the keyboard when it was answered, read before it closed (`AppDelegate.cardAnsweredNo`).
    var cardHadKeyboard = false

    /// The board is on screen (as the overlay): what keeps its cards read.
    var boardShows: Bool { overlayBoard }

    /// Put the overlay's window (the launcher's or the board's, by `overlayContent`) up over a surface, and take it down, the keyboard going to the surface given. Set by the delegate.
    var presentOverlay: (_ over: TabSurface) -> Void = { _ in }

    var dismissOverlay: (_ keying: TabSurface?) -> Void = { _ in }

    /// The move picker (Move tab to a window) over the key window's tab, and its highlighted row.
    @Published var pendingMove: MovePicker? {
        didSet { if pendingMove == nil, pendingSplit == nil { pickerSurface = nil } }
    }

    @Published var moveSelection = 0

    /// The surface a picker (the split picker or the move picker) was opened on: only that one draws it.
    @Published var pickerSurface: TabSurface?

    /// Shows the Space, every tab window together, with the keyboard in `keying` (nil: the window that had it last), or the launcher over the main display when the Space has none.
    /// Set by the delegate.
    var showSpace: (_ keying: TabSurface?) -> Void = { _ in }

    /// The window of the current Space that last had the keyboard: where a show puts it back (nil: the Space's first window, else the stage). One is kept for each Space
    /// (`keyedInSpace`, not saved), so a switch gives the keyboard back to where it was there (`Spaces.switching`).
    var lastKeyed: TabSurface? {
        get { keyedInSpace[currentSpaceID] }
        set { keyedInSpace[currentSpaceID] = newValue }
    }

    var keyedInSpace: [UUID: TabSurface] = [:]

    /// The Spaces in creation order, always at least one (option 06 of `tabs-tied-to-one-window`; `Spaces.swift`), and the one on screen. Each tab window is in exactly one.
    @Published var spaces: [Space] = [LauncherModel.firstSpace]

    @Published var currentSpaceID = LauncherModel.firstSpace.id

    /// What there is until the saved state is read (`restoreWindows`).
    private static let firstSpace = Space(id: UUID(), name: "Space 1")

    var surfaceWatches: [AnyCancellable] = []

    /// Set while the model places a window, so the move it makes is not the user's (`frameChanged`).
    var placingWindows = false

    /// The displays are being reconfigured (`displaysAreChanging`): the moves AppKit makes then are not the user's.
    var displaysChanging = false

    var displaysChangingEnd: Task<Void, Never>?

    var windowSave: Task<Void, Never>?

    lazy var windowDelegate: TabWindowDelegate = {
        let delegate = TabWindowDelegate()
        delegate.model = self
        return delegate
    }()

    /// Closed tabs, Done or not, newest first, at most `SessionStore.recentLimit`; Return on one opens it whole (`openRecent`). A tab open
    /// here again is dropped (`rebuildRecent`).
    @Published var recent: [TabRecord] = [] { didSet { rebuildRecent() } }

    /// Tabs marked done on the board, newest first, at most `SessionStore.completedLimit`. One open here is dropped (`rebuildRecent`).
    @Published var completed: [TabRecord] = []

    /// Tabs that closed without Done holding a Claude pane, newest first with no cap, kept by tab id until marked done,
    /// opened or open again (`rebuildRecent`).
    @Published var ended: [TabRecord] = []

    /// A tab whose panes are being closed, by its × or by Done, as it was when the closing began. The last pane's exit
    /// (`sessionExited`) makes it a Completed tab (`done`) or an ended one; a close that doesn't happen clears it (`onKept`).
    struct ClosingTab {
        var saved: SessionStore.SavedTab
        var done: Bool
        /// A pane that closed while it closed would leave an ended card (`sessionExited`), and one that waits for its Mac's Recent.
        var leavesEnded = false
        var waitsForRecent = false
        /// The host of another machine's tab took this Done and closed the tab itself (ADR 0045): its Completed card is flagged as the host's mark.
        var hostHoldsDone = false
    }

    var closing: [UUID: ClosingTab] = [:]

    /// When this Mac last changed a paired Mac's tab here (a split, a take over, a divider, a name, a close), so a listing asked before then
    /// doesn't undo it, and how many such changes are still waiting on the host: no listing is believed meanwhile.
    var layoutActedAt: [UUID: Date] = [:]

    var layoutPending: [UUID: Int] = [:]

    /// The tabs of a paired Mac that a move of a pane is on its way to the host for (`moveOnHost`): the layout lock holds them, so nothing else is asked of the host about them and a second
    /// move isn't started, until the host answers. Never saved.
    var movingOnHost: Set<UUID> = []

    /// What a request to a paired Mac about one of its tabs is doing or why it failed, by tab id, for the row or card of the tab to say: a reopen
    /// of a closed tab, or a Done on an open one (ADR 0045). A tab has one at a time.
    @Published var hostAsk: [UUID: HostAskState] = [:]

    /// `recent` with the paired Macs' closed tabs (`rebuildRecent`), which the session list shows.
    @Published var allRecent: [TabRecord] = []

    /// Highlighted row in the session list (empty query): open tabs, then recent.
    @Published var sessionSelection = 0

    /// The sessions open on each paired Mac by its id, as that Mac last said when the panel opened.
    /// Kept between openings so the last answer shows while the next one is asked for.
    @Published var peerOpenSessions: [String: [PeerOpenSession]] = [:] { didSet { rebuildRecent() } }

    /// The tabs open on each paired Mac, whole, as that Mac last said (ADR 0034): `peerOpenSessions` is their running Claude panes.
    @Published var peerTabs: [String: [PeerTab]] = [:]

    /// The closed tabs in each paired Mac's Recent, as that Mac last said. Kept between openings
    /// like the open sessions, and kept when a Mac doesn't answer: its last list shows meanwhile.
    @Published var peerRecent: [String: [PeerRecentTab]] = [:] { didSet { rebuildRecent() } }

    /// The error shown on the prompt line, the peer whose answer caused it, if one did, and whether it says how a run ended.
    struct PromptError { var message: String; var peer: String?; var endedRun = false }

    @Published var promptError: PromptError?
    /// The messages Claude panes took with them that haven't been put back in the box yet, in the order their ends were read. Not kept
    /// across a quit.
    var unsentPrompts: [(text: String, line: String)] = []

    /// Counts the times the box was emptied (`reset`, as it opens and closes), so an answer that comes late knows whether its box is still the one up.
    var boxResets = 0

    /// Shown on the prompt line when the last session died right after starting, or a start was refused. An edit of
    /// the field may take it away (`dropErrorOfTheLastQuery`). A plain write belongs to no peer; `setClaudeError(_:from:)` ties one to a peer, so it goes when the prompt
    /// stops naming that peer (`runSearch`) and a plain write can never leave a peer's tag behind.
    var claudeError: String? {
        get { promptError?.message }
        set { promptError = newValue.map { PromptError(message: $0, peer: nil) } }
    }

    /// The prompt line shows under an empty field too while it says why a start failed: a pane opened from the welcome that died at once leaves nothing
    /// typed, and nobody should have to type to be told. A peer's refusal stays with the prompt that names the peer.
    var showsStartError: Bool { mode == .sessions && promptError != nil && promptError?.peer == nil }

    func setClaudeError(_ message: String, from peer: Peer) {
        promptError = PromptError(message: message, peer: peer.id)
    }

    /// How a run ended: the box comes back with this by itself, maybe under keys already on their way, so only emptying the field takes it away.
    func sayRunEnded(_ message: String) {
        promptError = PromptError(message: message, peer: nil, endedRun: true)
    }

    /// A refusal is about what the field held then, so any edit takes it away, and how a run ended goes once the field is emptied: neither stays over
    /// an empty field's list. Two stay: a peer's, which goes with the peer's name (`runSearch`), and the "wasn't found" line, which is about this Mac
    /// and true whatever is typed.
    private func dropErrorOfTheLastQuery() {
        guard let error = promptError, error.peer == nil, error.message != ClaudeCodeState.notFoundLine, !error.endedRun || query.isEmpty else { return }
        promptError = nil
    }

    /// Agents for `@name` in the folder the session would start in, read from disk each
    /// time a prompt is begun or that folder changes.
    @Published var agents: [Agent] = [] { didSet { promptWordsResolved() } }

    /// Git repos for `#name`, rescanned in the background each time a prompt is begun.
    @Published var projects: [Project] = [] {
        didSet {
            if mode == .prompt { loadAgents(); promptWordsResolved() }
        }
    }

    /// Highlighted suggestion while a `^host`, `#project` or `@agent` word is being typed.
    @Published var suggestionSelection = 0

    /// Set while a session is being started on a peer (its name): the host answers once the
    /// session exists, which takes a second or more.
    @Published var peerStarting: String?

    /// The projects of each peer by its id, and its agents by `agentsKey`, as that Mac last said.
    /// Kept between prompts so the last answer shows while the next one is asked for.
    @Published var peerProjects: [String: [Project]] = [:] {
        // A project that just resolved changes the folder whose agents the prompt wants. Only the named
        // peer's list matters: a row's ask of another peer leaves the prompt alone.
        didSet {
            guard mode == .prompt, let id = claudePeer?.id, peerProjects[id] != oldValue[id] else { return }
            loadPeerLists()
            promptWordsResolved()
        }
    }

    @Published var peerAgents: [String: [Agent]] = [:] { didSet { promptWordsResolved() } }

    /// Highlighted `!` command, or `:` row.
    @Published var commandSelection = 0 { didSet { spaceNote = nil } }

    /// The Space being renamed inline in the `:` list, and the name typed so far (`Spaces.swift`).
    @Published var renamingSpace: UUID?

    @Published var spaceRenameText = ""

    /// Why the last editing key of the `:` list was refused, said under the list until the selection or the query changes.
    @Published var spaceNote: String?

    /// ⌘⇧E / ⌘⇧O: waiting for the user to pick what the new pane holds.
    @Published var pendingSplit: SplitAxis? {
        didSet {
            if pendingSplit == nil {
                pickerAsksAddress = false
                pickerAddress = ""
                pickerAppsTask?.cancel()
                if pendingMove == nil { pickerSurface = nil }
            }
        }
    }

    /// The picker of a tab of another machine asks for the address of a page to open there, instead of showing its tiles.
    @Published var pickerAsksAddress = false

    @Published var pickerAddress = ""

    var pickerAppsTask: Task<Void, Never>?

    @Published var pickerSelection = 1

    /// What the picker offers: the built-ins, then the custom apps found when it opened.
    @Published var pickerItems = PickerItem.items(apps: [])

    /// Tab whose name is being edited in the header (⌘⇧R).
    @Published var renamingTab: ClaudeTab? { didSet { refreshStrips() } }
    /// Set while keys are still coming for something that has gone: the rest of a tab's name, or of what was typed into a pane (`swallowsStrayTyping`).
    var strayTyping: StrayTyping?
    /// The key that ended a stray name, whose repeats are dropped too.
    var strayEndKey: UInt16?
    /// The last key typed into a pane, to know at its end whether the person was typing into it (`noteTyped`).
    var lastTyped: (pane: UUID, at: TimeInterval, mayEndIt: Bool)?

    let board = SessionBoard()

    /// Resources (⌘⇧M, `!resources`), an overlay like Settings; never with the board.
    let resources = Resources()

    /// Settings › Resources has a model of its own (`Resources.inSettings`).
    let settingsResources = Resources(inSettings: true)

    /// The voice session on this Mac (option 09 of `listening-never-answers`).
    let voiceSession = VoiceSessionHost()

    /// Bumped to move keyboard focus back into the search field.
    @Published var focusToken = 0

    let store: FavoritesStore

    let baseEmbedder: Embedder

    /// Picked at each search by `ModelServerState.place`; semantic search also needs its switch on and a database embedded
    /// with the one model.
    private var embedderPick: (embedder: any TextEmbedding, place: ModelPlace)? {
        guard Settings.shared.semanticSearch, store.hasEmbeddings, store.embeddingModel == Embedder.modelKey else { return nil }
        let active = Settings.shared.activeEmbeddings
        guard let place = embeddingServer.place(active.runOn, hasAddress: !active.address.isEmpty,
                                                thisMacReady: baseEmbedder.isReady, interactive: true) else { return nil }
        return place == .server ? (ServerEmbedder(address: active.address, model: active.model), place) : (baseEmbedder, place)
    }

    var embedder: (any TextEmbedding)? { embedderPick?.embedder }

    /// Who answered the last semantic search on screen; nil until one did.
    @Published var semanticVia: ModelPlace?

    /// Embeds a query with the pick, checking a server first on its first use in a launch. A server that fails the Check or the
    /// query rests, and the pick is made again: this Mac's model, or nil for keyword only. Throws what this Mac's model throws.
    func embedQuery(_ text: String) async throws -> (vector: [Float], source: ModelPlace)? {
        guard var pick = embedderPick else { return nil }
        if pick.place == .server, embeddingServer.passedAt == nil {
            _ = await embeddingServer.passes(within: .infinity)
            try Task.checkCancellation()
            guard let again = embedderPick else { return nil }
            pick = again
        }
        do {
            return (try await pick.embedder.embedQuery(text), pick.place)
        } catch {
            guard let server = pick.embedder as? ServerEmbedder, !(error is CancellationError), !Task.isCancelled else { throw error }
            NSLog("Varnick: embedding server failed a query: \(error.localizedDescription)")
            embeddingServer.failed(error, for: server.target)
            guard let again = embedderPick, again.place != .server else { return nil }
            return (try await again.embedder.embedQuery(text), again.place)
        }
    }

    /// Why a search is keyword only when Server is chosen and this Mac's model can't take over; nil otherwise.
    var embeddingServerHelp: String? {
        let active = Settings.shared.activeEmbeddings
        guard active.runOn == .server, !baseEmbedder.isReady else { return nil }
        if active.address.isEmpty || embeddingServer.isBlocked { return "Keyword only. Semantic search needs its server: Settings › Models." }
        guard embeddingServer.isResting else { return nil }
        return "Keyword only. The embedding server at \(ModelServer.name(of: active.address) ?? active.address) isn't answering."
    }

    let localReranker: LocalReranker

    let textGenerator: TextGenerator

    /// The Check of Search embeddings' model server (Settings › Models).
    let embeddingServer: ModelServerState

    /// Who writes text for a spoken request: Claude Code, this Mac's Gemma or Text generation's model server.
    let textGeneration: TextGeneration

    /// The ranking behind a `?` search and a spoken request (ADR 0017), built at each use from what Settings and the
    /// panel's state say now.
    var search: RelevanceSearch {
        RelevanceSearch(store: store, localReranker: localReranker,
                        embedQuery: { [weak self] text in try await self?.embedQuery(text) ?? nil },
                        openHere: { [weak self] in self?.openHere ?? [] })
    }

    var onDismiss: () -> Void = {}

    var semanticTask: Task<Void, Never>?

    let sessionStore = SessionStore()

    /// Set while the app quits, so sessions dying with it stay open for next launch.
    var quitting = false

    /// sessions.json existed but didn't decode, or an open tab in it didn't (`SessionStore.load(report:)`), so tabs it held are lost and nothing
    /// can be said about which panes were open (`cleanUpAfterLastRun` doesn't sweep zmx then).
    var savedStateFailed = false

    /// What the app's start tells the user when saved tabs were lost at this launch (`SessionStore.LoadReport.notice`), shown by `AppDelegate.makeModel`.
    var savedTabsNotice: (title: String, text: String)?

    /// Why the tabs can't be saved just now, nil while they can; each tab window says so (`UnsavedBar`). The rest of this block is what
    /// `LauncherModel+Unsaved` keeps.
    @Published var saveProblem: String?
    var saveRetry: Timer?
    /// The panes the saved file has, as last written or read, and when it was written as this launch found it (`cleanUpAfterLastRun`).
    var writtenPanes: Set<UUID> = []
    /// Why the file couldn't be read at this launch: nothing is written over it until a launch that reads it.
    var savedFileUnread: String?
    var savedAt: Date?
    /// The records put on zmx sessions of panes the file doesn't have (`Zmx.setUnsavedRecord`), and the one queue that puts and takes them.
    var recordsOnSessions: [UUID: Data] = [:]
    let sessionRecords = DispatchQueue(label: "com.zabaca.varnick.session-records", qos: .utility)
    /// What the app's start tells the user when tabs came back from their zmx sessions, shown with `savedTabsNotice`.
    var recoveredTabsNotice: (title: String, text: String)?

    /// True once the user moves the selection for the current query; refinement passes
    /// then keep their pick instead of jumping back to the new top result.
    var userPicked = false

    var settingResults = false

    var wasPrompt = false

    /// True while `runSearch` runs, which lists the prompt's sessions itself once its lists are loaded.
    var inRunSearch = false

    var agentsFolder: String?

    var projectScan: Task<Void, Never>?
    /// The project folders `projects` is a scan of (nil before the first), and those the scan under way walks (nil with none out).
    var projectsRoots: [String]?
    var scanningRoots: [String]?

    private var projectFoldersSub: AnyCancellable?

    private var peersSub: AnyCancellable?

    /// What the prompt has asked a peer for since it opened, so typing doesn't ask again.
    var peerProjectsAsked: String?

    var peerAgentsAsked: String?

    var peerProjectsTask: Task<Void, Never>?

    var peerAgentsTask: Task<Void, Never>?

    /// When a failed ask of a peer may be made again (`loadPeerLists`).
    var peerRetryAt = Date.distantPast

    static let peerRetryDelay: TimeInterval = 5

    /// The peers whose projects a session row's ask has out now, and when each may be asked again after
    /// a failure (`loadProjectsForRows`). Apart from `peerRetryAt`, which is the prompt's.
    var peerProjectsForRows: Set<String> = []

    var peerRowRetryAt: [String: Date] = [:]

    var peerOpenSessionsTask: Task<Void, Never>?

    var peerOpenSessionsAskedAt = Date.distantPast

    /// Whether the ask behind `peerOpenSessionsTask` is still out, the machines it has not heard from, and those whose last ask failed. A session's ask
    /// (`bringPeerListsUpToDate`) joins an ask that is out, and names the machines in either set.
    var peerOpenSessionsRunning = false

    var peerOpenSessionsPending: Set<String> = []

    var peerOpenSessionsFailed: Set<String> = []

    /// Which ask is the current one, so an ask replaced by a newer one does not mark the newer one finished.
    var peerOpenSessionsGeneration = 0

    /// How long the board waits on a Mac, so a silent one loses its cards within the 5 s between asks.
    static let boardAskTimeout: TimeInterval = 4

    /// When each paired Mac last answered with its open sessions: a board card's turn age counts from
    /// then, since the reply carries only how long ago.
    var peerOpenSessionsAnsweredAt: [String: Date] = [:]

    /// When the ask behind each paired Mac's cached listing was sent: a close here after that isn't in it.
    var peerOpenSessionsSentAt: [String: Date] = [:]

    /// When each pane here closed, so a listing asked before that is ignored for it (`listedSessions`).
    var closedHereAt: [UUID: Date] = [:]

    /// One ask of each Mac's Recent at a time, so one Mac can be asked again alone (`refreshPeerRecent(only:)`).
    var peerRecentTasks: [String: Task<Void, Never>] = [:]

    /// The asks of a paired Mac's Recent that a closed tab waits on (`watchRecent`).
    var recentWatches: [String: Task<Void, Never>] = [:]

    var peerRecentAskedAt = Date.distantPast

    /// When the ask behind each paired Mac's last Recent answer was sent, an unchanged reply included.
    var peerRecentSentAt: [String: Date] = [:]

    /// The paired Macs' open tabs this Mac listed for the board, with `lastUsed` the time of the last
    /// listing: what `endRememberedTabs` finds an end from.
    var remembered: [TabRecord] = []

    /// `remembered`'s `lastUsed` as last saved, so a listing saves again only when that is `rememberedResaveAfter` old.
    var rememberedSaved: [UUID: Date] = [:]

    static let rememberedResaveAfter: TimeInterval = 3600

    /// How long after a session was last listed a Mac that stops listing it is asked for its Recent again.
    static let recentWatchWindow: TimeInterval = 60

    static let rememberedLife: TimeInterval = 30 * 24 * 3600

    static let closedHereLife: TimeInterval = 600

    /// When this Mac last marked, or took the mark off, a paired Mac's tab by its id (Done, ↩ on a Completed card, the host's
    /// reply). A listing or Recent asked before that is ignored for that tab id (`askPredatesAct`), or its stale word would undo it.
    var actedHereAt: [UUID: Date] = [:]

    /// The Dones whose `done` to the host is still out (by tab id): their cards don't say "Done on this Mac only" yet.
    var pendingDone: Set<UUID> = []

    /// Runs while this Mac has a pane on a peer (`updatePeerFollowing`); nil otherwise.
    var peerFollowTask: Task<Void, Never>?

    var hostFollowTasks: [String: Task<Void, Never>] = [:]

    var followingHosts: Set<String> = []

    static let peerFollowInterval: TimeInterval = 5

    var peerProjectsLoading = false

    var peerAgentsLoading = false

    static let panelWidth: CGFloat = 760

    static let searchHeight: CGFloat = 56

    static let resultsHeight: CGFloat = 392

    static let footerHeight: CGFloat = 34

    static let emptyHeight: CGFloat = 64

    static let promptHeight: CGFloat = 64

    /// The one line under a bare search field on a first launch (`showsFirstRunHint`).
    static let firstRunHintHeight: CGFloat = 34

    /// The welcome card under a bare search field (`showsWelcome`, `WelcomeCard`): fixed, as its view's frame is.
    static let welcomeHeight: CGFloat = 268

    static let claudeHeaderHeight: CGFloat = 36

    static let claudeTerminalHeight: CGFloat = 540

    static let settingsHeight: CGFloat = 600

    /// The Restart Varnick card with an empty pane list (`RestartCard`), its margin and both notes; the list adds `restartListLineHeight` a line, up to `restartListMaxHeight`.
    /// The Quit card (`QuitCard`) is sized by the same three.
    static let restartCardHeight: CGFloat = 250

    static let restartListLineHeight: CGFloat = 16

    static let restartListMaxHeight: CGFloat = 110

    static let boardHeight: CGFloat = 600

    static let resourcesHeight: CGFloat = 600

    static let sessionRowHeight: CGFloat = 44

    static let sessionHeaderHeight: CGFloat = 30

    /// A tab's row above its matching sessions, in the prompt's list and in a search's results; a session's is `sessionRowHeight` in the prompt's.
    static let tabRowHeight: CGFloat = 30

    static let suggestionRowHeight: CGFloat = 40

    static let suggestionsShown = 6

    static let commandRowHeight: CGFloat = 44

    static let recentShown = 5

    /// Names a peer Mac in the prompt (`^macbook #project`), like `#` and `@`.
    nonisolated static let peerPrefix = "^"

    /// A query that starts with it is a search; one that starts with `commandPrefix` is a command, and one that starts with `spacePrefix` and could be a Space's name is the Spaces list;
    /// anything else is a prompt (`mode(of:)`).
    static let searchPrefix = "?"

    static let commandPrefix = "!"

    static let debounce: Duration = .milliseconds(120)

    /// Sessions listed under the prompt line.
    static let promptSessionsShown = 6

    /// How much of a message is matched against sessions, which is how much of a session the embedding reads.
    nonisolated static let promptMatchLimit = 1000

    /// The welcome card is up until Got it dismisses it for good: stored not dismissed at a first run only (`Settings.storeWelcomeAtLaunch`, `FirstRun.welcomeAtLaunch`), and brought back
    /// by the status menu's Welcome to Varnick. A step's button puts it away for this launch only (`closeWelcomeForNow`); only a dismissal is saved.
    @Published var welcomeOpen = Settings.shared.welcomeDismissed == false

    /// Why the last step on the card didn't go ahead.
    @Published var welcomeNote: String?

    /// The projects as a spoken request's route call reads them (ADR 0037): built after each project scan and each session sync, kept
    /// in memory, never logged. The file reads are off the main thread.
    var projectIndex: [ProjectIndex.Entry] = []

    var indexBuild: Task<Void, Never>?

    /// The status menu's Restart Varnick was chosen and waits for its confirmation card (`RestartCard`).
    @Published var askingRestart = false

    /// The confirmed restart is being started; Varnick is about to end.
    @Published var restarting = false

    /// Why the last Restart Varnick didn't go ahead.
    @Published var restartNote: String?

    /// A newer build on disk, which the restart would start (`BuildUpgrade.newerBuildNote`); read when the card opens.
    @Published var restartBuildNote: String?

    var restartTask: Task<Void, Never>?

    /// The card asks about an update's restart (`askRestart(forUpdate:)`): the quit Sparkle's installer sent waits for the answer.
    @Published var restartIsForUpdate = false

    /// Answers that quit: true ends Varnick and the installer goes on, false leaves Varnick running with the update still to install at the next quit.
    var updateReply: ((Bool) -> Void)?

    /// Asks the update's question (`AppDelegate.askUpdateRestart`), set by the delegate.
    var askUpdateRestart: (() -> Void)?

    /// Quit was chosen while sessions run and waits for its card's answer (`QuitCard`): Keep Running, End Sessions or Cancel.
    @Published var askingQuit = false

    /// What the card lists, read once as it was asked (zmx is asked for it, which a view update must never do).
    var quitLines: [String] = []

    /// An update waits to install at the next quit, so the card says this quit installs it.
    var quitInstallsUpdate = false

    /// Given the card's answer, once (`AppDelegate.askQuit`).
    var quitReply: ((QuitCardAnswer) -> Void)?

    /// What each tab's row in the session list says of its Claude sessions ("3 sessions", "1 waiting"), by `ClaudeTab.viewID`. The view reads
    /// this and nothing else: the turns are read where the list is refreshed (`refreshTabSummaries`), never while it is drawn.
    @Published var tabSummaries: [UUID: [String]] = [:]

    /// What the first session of a tab waiting on the user waits for (the board's mark: "Needs permission", "Question"), by `ClaudeTab.viewID`;
    /// only for tabs that have one. A row of the session list and of the hidden tabs' list shows it, and the strip's chip is orange for it.
    @Published var tabMarks: [UUID: String] = [:]

    var summaryTicker: Task<Void, Never>?

    /// The notices of sessions that need a look, and the clock that reads the turns of the panes nothing else reads (`SessionNotifier`).
    let notifier = SessionNotifier()

    /// The zmx sessions as last asked (the board asks when it opens, the ticker when it starts); nil until zmx answers or if it couldn't be asked.
    var zmxSessions: Set<String>?

    var zmxCheck: Task<Void, Never>?

    /// True while a session's `show` changes the view (`PanelAccess`): a focus it moves is not the user's, so it does not make a pane the user's.
    var sessionIsChangingView = false

    init(store: FavoritesStore, embedder: Embedder, localReranker: LocalReranker, textGenerator: TextGenerator,
         embeddingServer: ModelServerState, textGenerationServer: ModelServerState, claudeCode: ClaudeCodeState) {
        self.store = store
        self.baseEmbedder = embedder
        self.localReranker = localReranker
        self.textGenerator = textGenerator
        self.embeddingServer = embeddingServer
        self.textGeneration = TextGeneration(local: textGenerator, server: textGenerationServer, claude: claudeCode)
        board.model = self
        resources.model = self
        settingsResources.model = self
        restoreSessions()
        // Scanned before the first prompt so `#name` resolves straight away, and again when
        // the folders change (the publisher sends the new value before it's stored).
        projectFoldersSub = Settings.shared.$projectFolders
            .sink { [weak self] folders in self?.scanProjects(folders) }
        // The publisher sends before the list changes, so the rebuild waits a turn.
        peersSub = PeerManager.shared.$peers.combineLatest(PeerManager.shared.$status).dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildRecent() }
        // The closed tabs' titles from the database as the last launch left it, so the board is right before the first sync ends.
        applyWrittenTitles()
    }
}
