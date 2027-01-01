import AppKit
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

/// One pane: interactive Claude Code (or a plain shell, ⌘⇧T, or the live transcript) in an
/// embedded terminal (SwiftTerm), a web page in Chromium (`ChromiumPage`), or a file (`FileViewer`).
/// The session outlives panel hide/show; it ends when claude exits or on ⌘W.
/// Sessions restored after a relaunch start dormant and resume when first shown.
@MainActor
final class ClaudeSession: NSObject, ObservableObject, Identifiable, LocalProcessTerminalViewDelegate {
    let view: LocalProcessTerminalView
    /// Web panes (`ChromiumPage`): the page, or the pane's own words for why there is none (`ChromiumEngine.unavailableNote`).
    private(set) var chromiumPage: ChromiumPage?
    /// File panes only.
    private(set) var fileViewer: FileViewer?
    /// File panes showing Markdown: the source instead of the rendered page.
    @Published var showsSource = false { didSet { fileViewer?.showsSource = showsSource } }
    /// Web panes: the address bar shows its field in place of the address (new pane, ⌘L, a click).
    @Published var editingAddress = false {
        didSet {
            guard editingAddress, !oldValue else { return }
            pageHadKeysLast = false
            addressField?.open(record.url ?? "")
        }
    }
    /// The page has had the keyboard since the open bar did: whoever left from a box in the page comes back to the box, not to the bar (`focus()`).
    var pageHadKeysLast = false
    /// The address bar's field, once it has shown one, and the bar it shows in (`AddressBar`).
    private(set) var addressField: AddressField?
    weak var addressBox: NSView?

    func makeAddressField() -> AddressField {
        if let addressField { return addressField }
        let field = AddressField(session: self)
        field.open(record.url ?? "")
        addressField = field
        return field
    }

    /// ⌘L, or a click on the address: the bar opens with all of it selected and takes the keyboard, from another field too.
    func editAddress() {
        editingAddress = true
        pageHadKeysLast = false
        let field = makeAddressField()
        if field.window == nil, let window = hostingWindow, (window.firstResponder as? NSTextView)?.isFieldEditor == true {
            window.makeFirstResponder(nil)
        }
        field.takeKeys()
        field.currentEditor()?.selectAll(nil)
    }
    private var retry: DispatchWorkItem?
    /// The page last asked for failed to load and hasn't loaded since, while its card is up: a proxied address that returns tries again at once.
    private var loadFailed = false
    /// Whether the card is up, from the engine's events (`LoadFailure.Watch`).
    private var loadWatch = LoadFailure.Watch()
    /// Terminal title Claude Code sets (it names the conversation once it has a topic).
    @Published private(set) var title = ""
    @Published private(set) var started = false
    /// Saved state; `id` is Claude Code's session id until /clear or /resume moves the pane
    /// to another conversation (`conversation`).
    private(set) var record: SessionRecord
    /// Resume the existing conversation (`--resume`) instead of starting one (`--session-id`).
    let resuming: Bool
    private(set) var startedAt = Date()
    /// Called when the label changes, so the model can save it.
    var onLabelChange: () -> Void = {}
    /// The title Varnick wrote for the conversation (`SessionTitleRules`, ADR 0051), which the model sets from the search database after a sync and
    /// when the pane is made. Shown ahead of the terminal title, which is the agent's name for a session started with an agent, and behind a /rename
    /// name and a title of Claude's (`claudeTitled`).
    private(set) var writtenTitle: String?
    /// The transcript's last 64 KB has held a title of Claude's since the pane took this conversation, so the terminal title is that and is shown, not `writtenTitle`.
    private var claudeTitled = false
    /// How much of the context window the conversation's last reply used and the model that gave it, from the transcript's tail (`PaneFiles`, ADR 0010's
    /// reading of the transcript); nil until a look finds one, and again after /clear or /resume. A session on a peer has none: its host sends none.
    private(set) var context: ContextUse?
    /// The pane was closed in control and its host released the session instead of ending it: it runs on,
    /// so it isn't an ended session for Recent. Called with the pane's record, after the pane is gone.
    var onReleased: (SessionRecord) -> Void = { _ in }
    /// /clear or /resume moved the pane to another conversation: a record for the one it
    /// left (so it can still be resumed), and the id of the one it's on now.
    var onConversationChange: (_ left: SessionRecord, _ now: String) -> Void = { _, _ in }
    /// The SwiftUI host currently showing `view`. Only it may (re)claim the view.
    weak var container: HostContainer?
    private let onExit: (Int32?) -> Void
    private var exitWatch: Timer?
    private var finished = false
    /// Started as a zmx client, so its process outlives Varnick. Fixed at start: changing the
    /// setting while the pane is open doesn't change how it closes.
    private(set) var inZmx = false
    /// Why a Claude pane holds no client although its session lives on. The pane then shows a
    /// card instead of the terminal, and closing it ends nothing.
    enum Away: Equatable {
        /// Another Mac is in control, by its name.
        case controlled(String)
        /// The client was attached and the host stopped answering, with the reason when there is one.
        /// Reconnect attaches again; the pane also tries by itself every few seconds.
        case lost(String?)
        /// The host didn't answer the first time this run asked about the session (a restored pane, or
        /// a Mac asleep), with the reason when there is one. Retry asks again.
        case offline(String?)
        /// The session was gone, and its host couldn't start it again: its Varnick isn't running, say.
        case resumeFailed(String)
        /// The session was gone, and its host's Varnick is starting it again with `--resume`.
        case resuming
        /// The host's tab lists the pane with no session running, such as a terminal on a Mac whose build has Keep sessions running off. Start asks the
        /// host to start it, which is the user's to ask: opening a tab never starts anything.
        case unavailable

        /// A card that comes from the link to the host, so the pane looks again by itself.
        var isLink: Bool {
            switch self {
            case .lost, .offline: true
            case .controlled, .resumeFailed, .resuming, .unavailable: false
            }
        }

        /// A card that waits for the user, or for a start already under way: the pane doesn't ask again.
        var skipsAutomaticCheck: Bool {
            switch self {
            case .resumeFailed, .resuming, .unavailable: true
            case .controlled, .lost, .offline: false
            }
        }
    }
    @Published private(set) var away: Away? {
        // The screen belongs to the card that shows it; a pane taken back or ended keeps none, and
        // watches nothing (the card's live screen, below).
        didSet {
            if case .controlled = away {
                onControlled()
                return syncWatch()
            }
            watchRefused = false
            stopWatching()
            framesPaused = false
            if screen != ScreenSnapshot() { screen = ScreenSnapshot() }
        }
    }
    /// What a pane showing a card whose Mac is in control draws: the session's screen, as the host's zmx
    /// has it. The card is sent each change while it is shown (`startWatching`): by the host's own reader
    /// in process, or for a session on a peer by its relay over one ssh channel.
    struct ScreenSnapshot: Equatable {
        var content = PeerScreen(text: "")
        /// Counts the screens, so the view feeds the terminal only for a new one.
        var serial = 0
        /// Why the last take over failed, shown until the next one.
        var failure: String?
        /// Why the live screen stopped updating, and when: cleared by the first new screen (the note says
        /// "Last screen at"). Apart from `failure`, which a new screen doesn't clear.
        var readerFailure: String?
        var stoppedAt: Date?
    }
    @Published private(set) var screen = ScreenSnapshot()
    /// The user scrolled back, so newer screens are kept but not drawn until they are at the bottom again.
    @Published private(set) var framesPaused = false
    /// Whether the Mac in control has a client attached. Without one, the bar says "Last controlled".
    @Published private(set) var controllerAttached = true
    /// Take over is under way: relabelling and detaching on the host, or the ssh client starting.
    @Published private(set) var takingOver = false {
        didSet { syncWatch() }
    }
    /// The card's live screen: views of it on screen in a visible window (a new one can join before the old
    /// leaves), the reader loop, the wait before it stops, and the generation that tells a stale reader's
    /// frames from the current one's. `watchRefused`: nothing starts until the card is shown again.
    private var shownContainers = 0
    private var cardIsShown: Bool { shownContainers > 0 }
    private var watchRefused = false
    private var watchTask: Task<Void, Never>?
    private var stopWatchTask: Task<Void, Never>?
    private var watchGeneration = 0
    private var watchAttempts = 0
    private static let watchLinger: TimeInterval = 10
    private static let watchDelays: [TimeInterval] = [1, 2, 5, 10]
    private static let watchRetryEvery: TimeInterval = 30
    /// The frozen screen's container while the card shows, which is where focus goes.
    weak var frozenContainer: FrozenScreenContainer?
    /// Counts the clients this pane has started, so a check made after one is dropped for the next.
    private var attachGeneration = 0
    /// The client has exited (or never started), so the pane isn't waiting on a process. The pane
    /// itself ends only once the session is known to be gone.
    private var clientEnded = false
    /// Closing the card on the host asked to end the session and is waiting for the answer.
    @Published private(set) var confirmingEnd = false
    /// Done was pressed in the pane while Claude is mid-turn in it, or in another pane of its tab: the pane asks whether to end the tab.
    @Published var asking: SessionQuestionKind?
    /// Whether any Claude session in the pane's tab is mid-turn (`ClaudeTab.asksBeforeDone`), which is what Done in this pane asks about.
    var tabAsksBeforeDone: () -> Bool = { false }
    /// Why a split of this pane, or a paste of an image on its host, was refused, shown over the pane for a few seconds. Also the line of a Claude pane
    /// opened beside this one that ended in its first seconds (`LauncherModel.sayQuickExit`).
    @Published private(set) var splitRefusal: String?
    /// The downloads of this pane's Chromium page (and of a window it opened), each a note over the pane: under way, with its progress and Cancel,
    /// then saved, with Show in Finder, or not saved and why. An ended one stays until it is clicked away.
    @Published private(set) var downloads: [PageDownload] = []

    func showDownload(_ download: PageDownload) {
        if let index = downloads.firstIndex(where: { $0.id == download.id }) {
            downloads[index] = download
        } else if download.stage != .receiving {
            // Progress doesn't bring back a note clicked away; the download's end does.
            downloads.append(download)
        }
    }

    func dismissDownload(_ id: String) {
        downloads.removeAll { $0.id == id }
    }

    /// A click on the note over the pane puts it away, whichever of the two it was.
    func dismissNote() {
        splitRefusal = nil
        restartFailure = nil
    }

    func showRefusal(_ message: String, seconds: Int = 8) {
        splitRefusal = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if self?.splitRefusal == message { self?.splitRefusal = nil }
        }
    }
    /// Done on it asks first (`Turn.asksBeforeDone`), and Restart by the same rule; a pane showing a card (`awayNote`) asks for itself.
    var asksBeforeDone: Bool { (started || isOnPeer) && Turn.asksBeforeDone(turn?.turn, showingCard: awayNote != nil, onPeer: isOnPeer) }
    /// Done pressed in the pane (`LauncherModel.requestDone`); also "End it" on its question.
    var onDone: () -> Void = {}
    /// Restart pressed in the pane (`LauncherModel.requestRestart`); also "Restart" on its question.
    var onRestart: () -> Void = {}
    /// Called when the pane needs the user's answer, so the model can bring it on screen.
    var onNeedsConfirmation: () -> Void = {}
    /// The host answered a `resume` the user asked for, naming the tab it put the session in: the pane's tab here takes that id.
    var onHostTab: (UUID) -> Void = { _ in }
    /// Called when a close the user asked for won't happen: the question was answered No, the pane was
    /// taken over or went live again, or the card it was waiting to ask on never showed.
    var onKept: () -> Void = {}
    /// The record has something new to save that no tab change carries (`launchClaude` recording how it started).
    var onRecordChange: () -> Void = {}

    /// This pane now shows the card of another Mac or the phone in control: a Take over (`LauncherModel.paneTakenOver`). A view of a tab another machine hosts too (option 07 of
    /// `sessions-cant-start-sessions-in-other-projects`), where the mark of the session that opened it is cleared the same way.
    var onControlled: () -> Void = {}

    /// The Claude session of this Mac runs now: `SendRules.runsNow`.
    var runsNow: Bool { runs(channelLive: MessageQueue.receives(id)) }

    /// `runsNow` with the channel's mark given, for a caller that has read the marks off the main actor.
    func runs(channelLive: @autoclosure () -> Bool) -> Bool {
        var controlled = false
        if case .controlled = away { controlled = true }
        return SendRules.runsNow(isClaude: isClaude, onPeer: isOnPeer, finished: finished, endedByUser: endedByUser, restarting: restarting,
                                 controlledElsewhere: controlled, showsCard: away != nil, started: started, clientEnded: clientEnded, resuming: resuming,
                                 channelLive: channelLive())
    }

    /// A key has been typed into the pane (the key monitor). A terminal the person typed in didn't end on its own.
    var typedInto = false

    /// The user took this pane, so the session that opened it may no longer close it. True when it was one a session opened.
    func clearOpenedBy() -> Bool {
        guard record.openedBy != nil else { return false }
        record.openedBy = nil
        return true
    }

    /// This pane was opened by `pane`, which the user has just moved to another tab: the mark goes, so the move can't turn a `pane_open` into a `tab_open` that lets `pane`'s session
    /// end a tab or close a pane (`LauncherModel.movePane`). True when there was one.
    func clearOpenedBy(naming pane: UUID) -> Bool {
        guard record.openedBy == pane else { return false }
        record.openedBy = nil
        return true
    }

    /// The pane moved into a tab made for another machine (or out of one) takes that tab's origin, as `pane_open`'s pane does in a tab another machine controls. Only a Claude or
    /// terminal pane has one.
    func takeOrigin(_ origin: String?) {
        guard runsInZmx, record.origin != origin else { return }
        record.origin = origin
    }

    /// A pane the host starts for a peer's `start` request: the peer's id, which the zmx session
    /// is labelled with as it is created as its control (and, with `record.origin`, its origin).
    var startedFor: String?
    /// The user opened this session from a peer's open sessions (the session list, or ↩ on a Recent
    /// or search row that is open there): the pane shows the card with Take over, whoever is in
    /// control and whether or not a client is attached there, and never takes control by itself. For
    /// the pane's whole life: a session found gone closes the pane, and only the user starts it again (Start, or `wakesOnHost`).
    var opensOnCard = false
    /// The host's tab lists this pane with no session running: it opens on a card that says so (`Away.unavailable`), with the host's reason.
    var opensUnavailable = false
    var unavailableNote: String?
    /// The user picked this pane's conversation in Recent or search, and its host hasn't started it since a restart: it starts there as it
    /// shows here, with no card to press Start on. Cleared as it asks, so nothing sends it again.
    var wakesOnHost = false

    /// The host's listing now says the pane runs: a card that said it didn't asks the host again.
    func hostSaysRunning() {
        opensUnavailable = false
        guard case .unavailable = away, let host = record.host, !reconnecting, !finished else { return }
        reconnecting = true
        Task { [weak self] in
            guard let self else { return }
            let answer = await self.sessionStatusAskingTwice()
            self.reconnecting = false
            guard !self.finished, self.clientEnded, !self.endedByUser, case .unavailable = self.away else { return }
            self.settle(on: host, with: answer) { .offline($0) }
        }
    }

    /// The user picked this ended session of a peer in Recent or search: the pane asks the host to
    /// start it with `resume`. Set only for that click (by the model, and by Retry on a card that
    /// failed to do it), and cleared as soon as the host has answered, so nothing that runs by itself
    /// can send it again; a pane restored after a restart never has it either, so what the host
    /// restored is all that can be started again without the user (`PeerResume`).
    var resumesOnPeer = false
    /// The last explicit resume failed, so Retry is the user asking for it again.
    private var explicitResumeFailed = false
    /// Polls of a pane showing the card, to look for its session ending now and then.
    private var awayTicks = 0
    private var checkingSession = false
    /// Reconnect or Retry is waiting on the host's answer.
    @Published private(set) var reconnecting = false
    /// Closing an unstarted pane is waiting on zmx's answer about who controls its session, and
    /// if a peer does, `markAway` asks once the card is up.
    private var checkingBeforeEnd = false
    private var askAfterCard = false
    /// Attaching again after the link dropped waits longer each time, from `reattachDelays`, and
    /// starts over once a client has stayed up for a minute.
    private var reattachAttempts = 0
    private var reattachNotBefore = Date.distantPast
    private var attachedAt: Date?
    /// This Mac's session was found running and attached to, as after a Varnick restart: claude was started by an earlier run of the app, so how long
    /// ago `startedAt` is says nothing of its age.
    private(set) var attachedToRunning = false
    private static let reattachDelays: [TimeInterval] = [5, 10, 20, 60]
    /// Closed with ⌘W or ×: a zmx pane then reports a normal exit, not a failed start. The exit handler also
    /// reads it to tell the user's close from a card's check finding the session gone.
    private(set) var endedByUser = false
    /// What the pane has taken from its files (the session, message and turn files and the transcript): each one's date and length when last read.
    private var files = PaneFiles.Known()
    /// When the conversation's transcript was last written, as the pane's last look found it (no extra read); nil for a session on a peer and before a look.
    var transcriptWrittenAt: Date? { files.transcriptWrittenAt }
    /// The watch's look at the files is out, off the main thread; the next tick doesn't ask again.
    private var lookingAtFiles = false
    /// The last look, less what the pane has taken of it (`takeRest`).
    private var untaken: PaneFiles.Found?
    /// The pane's turn and when it began, read by `checkTurn`, or for a session on a peer taken from the
    /// host's `status` by `follow`; nil without a file.
    private(set) var turn: PaneTurn? {
        didSet {
            // Only a change of word counts: a peer's date moves with every reply, and background counts move within a word.
            if let turn, turn.turn != oldValue?.turn { onTurnWordChange(oldValue, turn) }
        }
    }
    /// Called when the turn's word changes, with the turn before (nil for the first one read: a launch, a restored pane, or a host that answers
    /// again), from the pane's own file read or its host's reply (`SessionNotifier`).
    var onTurnWordChange: (_ old: PaneTurn?, _ new: PaneTurn) -> Void = { _, _ in }
    /// When a pane on a peer last took in its host's reply: a change of the turn's word is settled by a reply after it (`SessionNotifier`).
    private(set) var turnHeardAt = Date.distantPast
    /// The pane's standing message (option 04 of `phone-page-is-only-a-browser-tab`), read with the turn when its file changes, or for
    /// a session on a peer taken from the host's `status` (`follow`); nil when there is none. Whether a reading has been taken yet is
    /// `files.messageKnown`: the first is a starting point and raises nothing.
    private(set) var message: PaneMessage?
    /// Called when the message changes, with the one before, and whether this is the first reading (`SessionNotifier`). A message is read before
    /// the turn it comes with, so a Done that follows it is folded into it.
    var onMessageChange: (_ old: PaneMessage?, _ new: PaneMessage?, _ first: Bool) -> Void = { _, _, _ in }
    /// App panes: the app this pane runs, set when the pane is made from the picker.
    var customApp: CustomApp?
    /// App panes: the server ended while the pane was open. The pane then shows `appOutput`
    /// instead of the page, and reloading runs the app again.
    @Published private(set) var appExited = false
    @Published private(set) var appOutput = ""

    /// Same as `record.id`; stored separately so Identifiable doesn't touch main-actor state.
    nonisolated let id: UUID
    var prompt: String { record.prompt }
    var isShell: Bool { record.isShell }
    var isWeb: Bool { record.isWeb }
    var isFile: Bool { record.isFile }
    var isApp: Bool { record.isApp }
    var isClaude: Bool { record.isClaude }
    var isLiveTranscript: Bool { record.isLiveTranscript }
    /// The session runs on a peer, and this pane is an ssh client of its host's zmx.
    var isOnPeer: Bool { record.host != nil }
    /// A pane of another machine's tab that this Mac doesn't show (`SessionRecord.staysOnHost`). A page that has loaded stays, whatever the host's
    /// listing says next.
    var staysOnHost: Bool { record.staysOnHost && chromiumPage == nil }
    /// What its card says: a title, the detail, and the address on the host when it has one.
    var remoteNote: (title: String, detail: String, address: String?)? {
        guard staysOnHost else { return nil }
        let host = hostName ?? "the host"
        if isLiveTranscript {
            return ("The Transcript stays on \(host)", "It is what \(host) heard while listening, and it never leaves that Mac.", nil)
        }
        let reason = record.proxyNote.map { " It can't be shown here: \($0)" } ?? " It can't be shown here."
        if isApp {
            return ("\(record.app ?? label) runs on \(host)", "Its server is on \(host), where only \(host) can reach it." + reason, record.url)
        }
        if record.ownCopy != true, let note = record.shareNote, !PeerPane.isLocalAddress(record.url ?? "") {
            return ("\(host)'s page can't be shown here", note, record.url)
        }
        return ("This page runs on \(host)", "It is at an address only \(host) can reach." + reason, record.url)
    }

    /// The host's listing of a web or app pane (protocol 25): the address its port proxy serves it at, or why there is none. A card that gets an
    /// address becomes the page; a page already loading stays the viewer's own browsing. True when the record changed.
    @discardableResult
    func applyHostProxy(_ address: String?, note: String?) -> Bool {
        guard record.host != nil, record.isWeb, record.proxy != address || record.proxyNote != note else { return false }
        // A pane shown as its host's page has no local address to be proxied; the listing that says otherwise gives no share address either.
        if record.share != nil, address == nil { return false }
        objectWillChange.send()
        record.proxy = address
        record.proxyNote = note
        if let address, chromiumPage == nil {
            record.url = address
            makeChromiumPage()
            if started { load(address) }
        } else if let address, loadFailed {
            // The address is back after a page failed to load: try it now, not at the next retry (at the new address if the port moved).
            retry?.cancel()
            let wanted = record.url.flatMap(URL.init(string:))
            if let wanted, wanted.port == URL(string: address)?.port { tryAgain(at: wanted) } else { load(address) }
        }
        return true
    }
    // MARK: A shared page (ADR 0064)

    /// This pane shows its host's own page: the viewer page the host serves, which draws it and passes on what is done in it.
    var showsShared: Bool { record.host != nil && record.isWeb && record.share != nil && record.ownCopy != true }
    /// The host's page can be gone to or from: it shares it, or, from this Mac's own copy, it has moved to a local address the port proxy serves.
    var canShare: Bool { record.host != nil && (record.share != nil || (record.ownCopy == true && record.proxy != nil)) }
    /// What the viewer page says of the host's page, for the address bar; nil until it has.
    @Published private(set) var sharedHistory: (back: Bool, forward: Bool)?
    private var sharedPoll: Timer?

    /// The host's listing of a web pane at an outside address: where its page is shared, or why it isn't, and the address its page is at
    /// (`page`), which the pane takes as the share comes or goes. True when the record changed.
    @discardableResult
    func applyHostShare(_ address: String?, note: String?, at page: String?) -> Bool {
        guard record.host != nil, record.isWeb, record.share != address || record.shareNote != note else { return false }
        objectWillChange.send()
        let was = (showsShared, staysOnHost, record.share)
        record.share = address
        record.shareNote = note
        if record.ownCopy != true, was.2 != address, let page, !page.isEmpty { record.url = page }
        // The page is shared now: what the proxy said of an earlier local address is over.
        if address != nil {
            record.proxy = nil
            record.proxyNote = nil
        }
        // What is shown changes with it: the host's page, this Mac's own, or the card. A card that stays needs no page.
        if record.ownCopy != true, was.0 != showsShared || was.2 != record.share || (chromiumPage != nil) == record.staysOnHost { replacePage() }
        return true
    }

    /// "Use my own copy" and back, on this Mac alone. The copy starts where the shared page is now.
    func useOwnCopy(_ own: Bool) {
        guard canShare else { return }
        objectWillChange.send()
        record.ownCopy = own ? true : nil
        // A host that moved to a local address shares nothing: its page is the proxied one, not this Mac's own copy loaded again.
        if !own, record.share == nil, let proxy = record.proxy { record.url = proxy }
        replacePage()
        onLabelChange()
    }

    /// "Use my own copy" from the card, where the host can't share the page at all.
    func useOwnCopyWithoutShare() {
        objectWillChange.send()
        record.ownCopy = true
        replacePage()
        onLabelChange()
    }

    /// Closes the page there is and makes the one the record now asks for, if any.
    private func replacePage() {
        retry?.cancel()
        loadFailed = false
        loadWatch.reset()
        sharedPoll?.invalidate()
        sharedPoll = nil
        sharedHistory = nil
        chromiumPage?.close()
        chromiumPage?.removeFromSuperview()
        chromiumPage = nil
        guard !record.staysOnHost, !finished else { return }
        makeChromiumPage()
        // The pane's view holds the new page at once: SwiftUI need not update it for a change inside the session.
        container?.adopt()
        if started { openPage() }
    }

    /// Loads the pane's page: the host's shared one, or the address itself.
    private func openPage() {
        if showsShared, let share = record.share {
            _ = loadWatch.handle(.requested, target: share)
            chromiumPage?.load(share)
            watchShared()
        } else if let url = record.url, !url.isEmpty {
            load(url)
        } else {
            editingAddress = true
        }
    }

    private func watchShared() {
        sharedPoll?.invalidate()
        sharedPoll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.askShared() }
        }
    }

    /// Reads what the viewer page holds of the host's: the address, the history and whether the page is shared no more. The zoom goes the other way, as the
    /// viewer page's size: the host's page is laid out that much smaller and drawn that much larger.
    private func askShared() {
        guard showsShared, let page = chromiumPage else { return }
        // A document that finished loading with no viewer in it is an error the host's server answered with (502 while it restarts, 403 while it
        // doesn't list this Mac yet): said once for each such document. The blank one a page holds while a slow host has yet to answer is none.
        let script = "window.varnickShared ? (varnickShared.zoom(\(Double(pageZoom) / 100)), varnickShared.state())"
            + " : document.readyState === 'complete' && location.href !== 'about:blank' && !window.varnickAbsent"
            + " ? (window.varnickAbsent = true, { absent: true, unlisted: Boolean(document.body && document.body.innerText.includes(\"isn't listed\")) }) : null"
        page.ask(script) { [weak self, weak page] answer in
            guard let self, page === self.chromiumPage, self.showsShared, let answer,
                  let state = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String: Any] else { return }
            if state["absent"] as? Bool == true { return self.viewerAbsent(unlisted: state["unlisted"] as? Bool == true) }
            if self.loadFailed { self.dismissFailure() }
            self.takeShared(state)
        }
    }

    /// The card over a viewer page the server didn't send, and another try. Under it, Reload asks for the page again.
    private func viewerAbsent(unlisted: Bool) {
        guard let page = chromiumPage, let share = record.share.flatMap(URL.init(string:)) else { return }
        let card = LoadFailure.card(forShared: hostName, unlisted: unlisted)
        loadFailed = true
        page.showCard(card.message)
        retry?.cancel()
        scheduleRetry(of: share, after: card.retryAfter)
    }

    private func takeShared(_ state: [String: Any]) {
        let history = (state["back"] as? Bool == true, state["forward"] as? Bool == true)
        if sharedHistory.map({ $0 != history }) ?? true { sharedHistory = history }
        if let named = state["title"] as? String, !named.isEmpty, named != title {
            title = named
            onLabelChange()
        }
        guard let address = state["url"] as? String, !address.isEmpty, Self.httpURL(from: address) != nil else { return }
        if record.url != address {
            objectWillChange.send()
            record.url = address
            onLabelChange()
        }
        // The host's page went to a local address: the port proxy's from here, once the listing gives it.
        if state["gone"] as? String == "local", PeerPane.isLocalAddress(address) {
            objectWillChange.send()
            record.share = nil
            record.shareNote = nil
            replacePage()
        }
    }

    /// One of the bar's commands, run in the viewer page for the host's page.
    func sharedCommand(_ name: String, _ argument: String = "") {
        guard showsShared, let data = try? JSONSerialization.data(withJSONObject: [name, argument]) else { return }
        let pair = String(decoding: data, as: UTF8.self)
        chromiumPage?.ask("window.varnickShared && varnickShared.command(...\(pair))") { _ in }
    }

    /// The card shows another machine in control of the pane's session.
    var isHeldElsewhere: Bool {
        if case .controlled = away { true } else { false }
    }
    /// A Claude or terminal pane: its process runs in a zmx session another machine can attach to, so it has a card (ADR 0034).
    var runsInZmx: Bool { record.runsInZmx }
    /// The host of a session on a peer, for the header and rows. Nil on a session's own host.
    var hostName: String? { record.host.map { PeerManager.shared.name(of: $0) } }
    /// The pane is the view of a session that goes on running with another Mac in control, so closing it
    /// ended nothing and the session isn't this Mac's to put in Recent.
    var isViewOfSessionControlledElsewhere: Bool {
        if isOnPeer, case .controlled = away { true } else { false }
    }
    /// What a row says of a pane showing the card.
    var awayNote: String? {
        switch away {
        case .controlled(let mac): controlledText(mac)
        case .lost: "Lost connection"
        case .offline: "Not reachable"
        case .resumeFailed: "Couldn't resume"
        case .resuming: "Resuming"
        case .unavailable: "Not running"
        case nil: nil
        }
    }
    /// What the bar and rows say of the Mac in control.
    func controlledText(_ mac: String) -> String { Peer.controlledText(on: mac, attached: controllerAttached) }
    /// Where the session runs, for the cards.
    var runsOnText: String { "The session runs on " + (hostName ?? "this Mac") }
    /// Source name for icons and colours (Theme).
    var kind: String { isWeb ? "web" : isFile ? "file" : isShell ? "terminal" : isLiveTranscript ? "transcript" : "claude" }
    /// What the pane shows: the terminal, the page, or the file.
    var content: NSView { chromiumPage ?? fileViewer ?? view }

    init(record: SessionRecord, resuming: Bool, onExit: @escaping (Int32?) -> Void) {
        self.record = record
        self.id = record.id
        self.resuming = resuming
        self.onExit = onExit
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))
        super.init()

        view.processDelegate = self
        setFontSize(Settings.shared.fontSize)
        view.nativeBackgroundColor = NSColor(white: 0.1, alpha: 1)
        view.nativeForegroundColor = NSColor(white: 0.9, alpha: 1)
        view.caretColor = .systemBlue
        // The `chromium` mark of a record an earlier build saved means nothing now, and is not saved again.
        self.record.chromium = nil
        if record.isWeb, !record.staysOnHost { makeChromiumPage() }
        if let file = record.file {
            fileViewer = FileViewer(path: file, fontSize: Settings.shared.fontSize, remote: record.host.map { RemoteFile(host: $0, pane: record.id) })
        }
        // A title Varnick generated, saved with the pane: Claude's own replaces it, so neither shows nor is saved again.
        if let generated = record.titleRecord?.title {
            self.record.titleRecord?.title = nil
            if record.title == generated {
                self.record.title = ""
                Task { [weak self] in
                    // Unless the pane has a title or another conversation by then.
                    guard let title = await record.transcriptTitle(), let self, self.record.title.isEmpty,
                          self.record.conversationID == record.conversationID else { return }
                    objectWillChange.send()
                    self.record.title = title
                    onLabelChange()
                }
            }
        }
    }

    /// Launches claude (or the shell) the first time the session is shown.
    func start() {
        guard !started, !finished else { return }
        started = true
        startedAt = Date()
        // A card says where the pane runs and starts nothing.
        if staysOnHost { return }
        if isWeb, showsShared {
            openPage()
            return
        }
        if isWeb {
            let runsApp = isApp && customApp != nil && record.host == nil
            // A restored pane reconnects to its server if the session is still there.
            let reconnecting = runsApp && resuming && Zmx.hasSession(record.id)
            if runsApp, !reconnecting, !AppCatalog.launchGate.isOpen {
                // A fresh start's shell would begin in the app's folder while the launch refresh may be about to move it to the Trash.
                Task { [weak self] in
                    await Task.detached { AppCatalog.launchGate.wait(timeout: AppCatalog.launchGateTimeout) }.value
                    guard let self, !self.finished else { return }
                    self.startWeb(runsApp: true, reconnecting: false)
                }
                return
            }
            startWeb(runsApp: runsApp, reconnecting: reconnecting)
            return
        }
        if isFile {
            fileViewer?.load()
            return
        }
        if isShell {
            startShell()
        } else if isLiveTranscript {
            startTranscript()
        } else {
            startClaude()
        }
        watchExit()
    }

    /// A web or app pane's start: the app's server when it runs one, then the page.
    private func startWeb(runsApp: Bool, reconnecting: Bool) {
        if runsApp {
            startApp(reconnecting: reconnecting)
            watchExit()
        }
        if let url = record.url, !url.isEmpty { load(url) } else { editingAddress = true }
    }

    /// Starts a client in the terminal at the container's size, fitted first: no client runs yet, so the
    /// change costs nothing, and the content may still be at its old size (`HostContainer`).
    private func launchProcess(executable: String, args: [String], environment: [String], currentDirectory: String) {
        container?.fitNow()
        if Self.logsResize {
            let terminal = view.getTerminal()
            Self.logResize("\(id) start \(terminal.cols)x\(terminal.rows) cells, view \(view.frame.size)")
        }
        // The client gets its pty and no other descriptor of Varnick's.
        Descriptors.forkingPane {
            view.startProcess(executable: executable, args: args, environment: environment, currentDirectory: currentDirectory)
        }
    }

    /// SwiftTerm's exit notification doesn't always arrive (the child was left as a
    /// zombie and the pane stuck after /exit), so also poll the pid ourselves. The same tick looks at the pane's files first.
    private func watchExit() {
        exitWatch?.invalidate()
        exitWatch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.lookAtFiles()
                // The watch stopped while the look was out.
                guard let self, self.exitWatch != nil else { return }
                // The question on Done is the tab's, so it stays while any session of the tab works; Restart's is this pane's.
                if let asking = self.asking, (asking == .done ? self.tabAsksBeforeDone() : self.asksBeforeDone) == false { self.asking = nil }
                self.checkExit()
                self.checkSessionStillRuns()
            }
        }
    }

    /// The watch's look at the pane's files (the conversation, the message and turn, the transcript's names), read off the main thread
    /// (`PaneFiles.found`): in the timer's body, 30 working panes' reads cost it 35 to 100 ms a second, 26 to 56 ms of one half second when
    /// their ticks came together (`make bench-panes`). A look still out (a disk that doesn't answer) isn't asked again, so the rest of the
    /// tick goes on without it. What a look found is dropped when the watch has stopped or the pane has read its files itself meanwhile
    /// (`lookNow`): the next look finds it again.
    private func lookAtFiles() async {
        var parts: PaneFiles.Parts = .turn
        if started { parts.insert(.conversation) }
        if started, !finished { parts.insert(.titles) }
        _ = await lookAway(parts, watching: true)
    }

    /// The board's look at the turn of a pane with no watch of its own (`readsOwnTurn` false), off the main thread like the watch's: the board
    /// used to read each such pane there and then (`checkTurn`) on every refresh. True when the look found something the pane took, so the board
    /// draws its cards again; the pane's own tick reads the rest.
    func checkTurnAway() async -> Bool {
        await lookAway(.turn, watching: false)
    }

    /// One look off the main thread, not asked again while one is out. `watching`: the look is the watch's, dropped when the watch has stopped.
    private func lookAway(_ parts: PaneFiles.Parts, watching: Bool) async -> Bool {
        guard isClaude, !isOnPeer, !lookingAtFiles else { return false }
        lookingAtFiles = true
        let found = await PaneFiles.found(at: record.id, knowing: files, parts: parts)
        lookingAtFiles = false
        guard !watching || exitWatch != nil, found.from == files else { return false }
        take(found)
        return found.known != found.from
    }

    /// A look here and now, for a caller that reads what it finds next.
    private func lookNow(at parts: PaneFiles.Parts) {
        takeRest()
        take(PaneFiles.look(at: record.id, knowing: files, parts: parts))
    }

    private func take(_ found: PaneFiles.Found) {
        files = found.known
        untaken = found
        takeRest()
    }

    /// Takes what is left of the last look in a tick's order: the conversation, the message before the turn (a Done in this look is folded
    /// into a message the same look holds), then the transcript's names. Each piece is removed before it is taken, so a callback that reads
    /// the pane's files itself (`lookNow`) finishes this look before its own and an older turn never lands on a newer one.
    private func takeRest() {
        if let reported = untaken?.conversation {
            untaken?.conversation = nil
            take(conversation: reported)
        }
        if untaken?.readMessage == true {
            let message = untaken?.message
            untaken?.readMessage = false
            take(message: message)
        }
        if let turn = untaken?.turn {
            untaken?.turn = nil
            self.turn = turn
        }
        if let titles = untaken?.titles {
            untaken?.titles = nil
            take(titles: titles)
        }
        if let context = untaken?.context {
            untaken?.context = nil
            // The board reads it with each tick, so nothing is announced.
            self.context = context.after(self.context)
        }
    }

    /// The user's login shell, like a new terminal window. A restored shell reconnects to its zmx session unless another machine controls
    /// it (`startLocal`); without one it starts fresh in its last folder. On a peer it is an ssh client of the host's zmx.
    private func startShell() {
        if let host = record.host { return startOnHost(on: host) }
        startLocal { self.launchShell() }
    }

    /// What a pane's process starts from: SwiftTerm's minimal terminal environment (the login shell rebuilds PATH, and nothing else of the
    /// launcher's own environment leaks in) plus `SHELL`, `TMPDIR` and `SSH_AUTH_SOCK` (`FirstRun.paneVariables`), which a terminal window gives its
    /// shell and the minimal set drops: without them an installed copy's pane had `$SHELL` empty and no ssh agent, so a `git push` over ssh failed.
    /// `shell` is what `SHELL` is set to: the shell a terminal or Claude pane starts, and the account's shell (`claudeShell`) for an app pane, which itself runs
    /// `/bin/zsh`, as a Terminal window's `SHELL` names the account's shell whatever it runs. Launched from Finder, Varnick has no `SHELL` of its own (launchd gives it none), so it is never read from there.
    static func paneStart(shell: String) -> [String] {
        Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
            + FirstRun.paneVariables(inherited: ProcessInfo.processInfo.environment, shell: shell)
    }

    private func launchShell() {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let env = Self.paneStart(shell: shell) + [paneIDVariable]
        startInTerminal(shell, ["-l"], environment: env)
        // As a Claude pane started for a peer does (`launchClaude`): this client lets go once the label names the peer.
        if startedFor != nil { checkControlAfterAttach() }
    }

    /// Runs the command in the pane's zmx session, or directly when zmx is missing (a checkout built without `make`). zmx runs it
    /// only when it creates the session; a running one is reconnected to. `keepsOrigin`: a session started again (a restart)
    /// is labelled with its origin even after the peer's control of it is over (`startedFor` is nil), or `hostEnd` would
    /// release it instead of ending it.
    private func startInTerminal(_ executable: String, _ args: [String], environment: [String],
                                 directory: String? = nil, keepsOrigin: Bool = false) {
        var executable = executable, args = args, environment = environment
        if let attach = Zmx.attachCommand(record.id, running: executable, args, control: startedFor,
                                          origin: startedFor == nil && !keepsOrigin ? nil : record.origin) {
            (executable, args) = attach
            environment += Zmx.paneEnvironment
            inZmx = true
        }
        launchProcess(executable: executable, args: args, environment: environment,
                      currentDirectory: directory ?? record.directory)
    }

    // The entry ($1), the log path ($2) and "frozen" or "plain" ($3) are arguments, outside the script. Output is teed to the
    // log because zmx ends the session with the command, leaving the terminal nothing to show.
    // Varnick's own installed copy of a catalog app installs frozen to its lockfile, so the first pick can't resolve versions nobody
    // reviewed (decided in `startApp`, not here); the user's apps, a renamed copy of a catalog app included, keep the plain install.
    private static let appScript = #"""
        { if [ -f package.json ] && [ ! -d node_modules ]; then if [ "$3" = frozen ]; then bun install --frozen-lockfile || exit $?; else bun install || exit $?; fi; fi; exec bun run "$1"; } 2>&1 | tee "$2"; exit ${pipestatus[1]}
        """#

    /// Runs the app's server in the pane's zmx session. Without zmx it runs directly and ends with Varnick.
    private func startApp(reconnecting: Bool) {
        guard record.host == nil, let app = customApp else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: app.dataDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: CustomApp.logsDirectory, withIntermediateDirectories: true)
        let port = settlePort(reconnecting: reconnecting)
        // Minimal clean environment, like claude's: the login shell rebuilds PATH.
        var env = Self.paneStart(shell: Self.claudeShell) + [
            "PORT=\(port)",
            paneIDVariable,
            "VARNICK_PROJECT=\(CustomApp.projectRoot(of: record.directory))",
            "VARNICK_APP_DATA=\(app.dataDirectory.path)",
            // The call for a secret field (ADR 0060): the same link, run with `--app-secret`. Named apart, so a server started by a Varnick without it has none and never
            // hands that Varnick a value on standard input.
            "VARNICK_APP_SECRET=\(PeerLink.mcpCommand)",
            // The call that brings up a session from a click on the app's page (ADR 0062): the same link, run with `--app-show`.
            "VARNICK_APP_SHOW=\(PeerLink.mcpCommand)",
        ]
        // The call that sends a session a text (option 02 of `apps-cant-message-their-session`): a script over the link, run with `--app-message`, and, when the link
        // is this build, the word that it takes `--to`. An app server that outlives a restart keeps both, and the link always names the build that is running.
        env += AppMessage.environment(command: PeerLink.mcpCommand, ownBinary: PeerLink.ownBinary)
        if let from = record.splitFrom { env.append("VARNICK_SPLIT_FROM=\(from.uuidString.lowercased())") }
        // A project's app is never Varnick's copy, whatever a marker in it says.
        let frozen = app.projectPath == nil && AppCatalog.isInstalledCopy(app.directory, folderName: app.folderName)
        startInTerminal("/bin/zsh", ["-l", "-i", "-c", Self.appScript, "varnick-app", app.entry, appLog.path, frozen ? "frozen" : "plain"],
                        environment: env, directory: app.directory.path)
    }

    /// Settles the port the server listens on and records it. A pane reconnecting to a running
    /// session keeps the port its server holds; otherwise the saved port if it is free, else a new
    /// one, and then the pane's address moves to the app's root there.
    private func settlePort(reconnecting: Bool) -> Int {
        // A record saved before appPort existed has the port only in its url.
        let saved = record.appPort ?? record.url.flatMap { URL(string: $0)?.port }
        let port = reconnecting ? saved : CustomApp.port(preferring: saved)
        // Reconnecting with the server's port unknown (the url had left it): leave the record as it is.
        guard let port else { return 0 }
        if port != saved { record.url = CustomApp.serverURL(port: port) }
        record.appPort = port
        return port
    }

    /// Every terminal-backed pane knows its own id; it stays with the pane across /clear and /resume.
    private var paneIDVariable: String { "VARNICK_PANE_ID=\(record.id.uuidString.lowercased())" }

    private var appLog: URL {
        CustomApp.logsDirectory.appendingPathComponent(record.id.uuidString.lowercased() + ".log")
    }

    /// The server exited with the pane still open: show what it printed instead of the page.
    private func appEnded() {
        guard !appExited else { return }
        exitWatch?.invalidate()
        exitWatch = nil
        retry?.cancel()
        Zmx.kill(record.id)
        appOutput = CustomApp.logTail(of: record.id, limit: Self.appOutputLimit)
        appExited = true
    }

    private static let appOutputLimit = 64 * 1024

    /// Reload after the server exited: run the app again, on the same port if it is still free.
    private func restartApp() {
        appExited = false
        appOutput = ""
        startApp(reconnecting: false)
        watchExit()
        if let url = URL(string: record.url ?? "") { tryAgain(at: url) }
        onLabelChange()
    }

    /// Follows today's transcript as it is written; a restored pane follows the day it starts on.
    private func startTranscript() {
        let env = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        launchProcess(executable: "/usr/bin/tail", args: ["-n", "200", "-F", Transcript.today().path],
                      environment: env, currentDirectory: Transcript.directory.path)
    }

    private func startClaude() {
        if let host = record.host { return startOnHost(on: host) }
        startLocal { self.launchClaude() }
    }

    /// Starts a Claude or terminal pane of this Mac with `launch`, unless its zmx session runs: one another Mac controls is never attached
    /// from here (a second client would type into it), and the card shows. zmx is asked off the main actor.
    private func startLocal(launch: @escaping () -> Void) {
        guard resuming, Zmx.isAvailable else { return launch() }
        let id = record.id
        Task { [weak self] in
            let status = await Task.detached { Zmx.status(of: id) }.value
            guard let self, !self.finished, !self.endedByUser else { return }
            // Found running, on its card or not: this pane started nothing.
            if status.running { self.attachedToRunning = true }
            if status.running, let control = status.control, !Zmx.sameID(control, PeerIdentity.id) {
                self.inZmx = true
                return self.markAway(.controlled(self.controllerName(control)), clients: status.clients)
            }
            // The peer let go before the attach: no card, so no question about closing it.
            if self.askAfterCard {
                self.askAfterCard = false
                self.kept()
            }
            // A session that runs is attached to, never started: it could end before the attach.
            if status.running { return self.attachToLocalSession() }
            launch()
        }
    }

    /// The account's login shell from the account record, not `$SHELL`, which a launchd-started Varnick may not carry.
    /// Only zsh, bash and sh run the POSIX script; any other shell, or a recorded one not executable, gets `/bin/zsh`.
    /// The text helper reads its environment from the same shell (`ClaudeEnvironment`).
    static var claudeShell: String {
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell.map({ String(cString: $0) }),
              ["zsh", "bash", "sh"].contains((shell as NSString).lastPathComponent),
              FileManager.default.isExecutableFile(atPath: shell) else { return "/bin/zsh" }
        return shell
    }

    /// `restarting`: claude ended in this running pane and starts again on the pane's conversation (`restart`), whether or not the
    /// pane resumed it to begin with.
    private func launchClaude(restarting: Bool = false) {
        attachedToRunning = false
        let skipsPermissions = record.skipPermissions ?? Settings.shared.skipPermissions
        if record.skippedAtStart != skipsPermissions {
            record.skippedAtStart = skipsPermissions
            onRecordChange()
        }
        // The hook's `cat >` fails into a missing folder.
        try? FileManager.default.createDirectory(at: PaneFolder.url(for: record.id), withIntermediateDirectories: true)
        // A switch the last run reported but never got to read (killed within a poll) is
        // still the pane's conversation; take it before clearing the file.
        checkConversation()
        // A restart or a restored pane resumes what claude has written, found where the hook last reported it (a /resume can move the pane
        // to a conversation stored elsewhere), else where claude keeps it. A conversation with no transcript yet (no message sent) can't
        // be resumed, so it starts again under its own id, with the prompt only if the pane never moved off its first conversation
        // (after /clear or /resume the prompt isn't this conversation's). Read before the session file goes.
        let again = restarting || resuming
        let resumable = again && hasTranscript
        // A restored pane never sends its first prompt again; a restart does, if the pane never left its first conversation.
        let prompt = restarting ? (record.conversation != nil ? "" : record.prompt) : (resuming ? "" : record.prompt)
        // An empty transcript is no conversation, and claude refuses its id for a new session.
        if again, !resumable { TranscriptReader.removeEmpty(directory: record.directory, conversation: record.conversationID) }
        // The first turn, so a session started again isn't read as its last run's turn (ADR 0010).
        let conversation = resumable ? record.conversationID : nil
        try? FileManager.default.removeItem(at: conversationFile)
        PaneFolder.writeTurn(ClaudeCommand.firstTurn(resuming: conversation, prompt: prompt), for: record.id)
        PaneFolder.clearQuit(for: record.id)
        FileManager.default.createFile(atPath: quitHookMark.path, contents: nil)
        PaneFolder.clearMessage(for: record.id)
        // Nothing sent to an earlier run of the pane reaches this one, and the old run's channel mark goes.
        let dropped = MessageQueue.clear(for: record.id)
        if dropped > 0 { NSLog("Varnick: a claude start dropped \(dropped) waiting message\(dropped == 1 ? "" : "s")") }
        if restarting { PaneFolder.clearStop(for: record.id) }
        // claude exits on an unknown --agent, so a session whose agent file has since gone
        // resumes without it.
        let agent = record.agent.flatMap { name in
            Agent.available(in: record.directory).contains { $0.name == name } ? name : nil
        }
        // Which sets of MCP tools a pane gets (the one place; ADR 0031's amendment of 2026-10-17 is the docs' home), read at each start, not stored:
        // `notify` always; Panel access's set and the pane tools with no switch; the screen tools while Screen access is on (ADR 0023); the
        // automation tools with no switch. A run of an automation lists `notify` alone (option 01 of
        // `prompts-cant-run-on-a-schedule`). The voice session gets a pane's set but not the pane tools.
        let isRun = record.isRun
        // The voice session (option 09 of `listening-never-answers`) has a pane's full set and the search tool, and two more hooks.
        let isVoice = record.isVoice
        // Messages between sessions (option 01 of `sessions-cant-reach-each-other-reliably`): a pane that gets the pane tools loads Varnick's channel plugin
        // and lists `send` while the switch is on and the checklist's rows pass (read from the last result, so a start never waits on a fresh read).
        let receivesMessages = !isRun && !isVoice && MessagesSetup.shared.startsWithChannel
        MessagesSetup.shared.noteStart()
        if receivesMessages { ChannelPlugin.write(command: PeerLink.mcpCommand) }
        // The delete prompt switch: only a session that skips permissions, and never the voice session (its skip is Varnick's). It also drops the
        // `PermissionRequest` hooks, which keep Claude Code's prompt on.
        let skipsDeletePrompt = skipsPermissions && !isVoice && Settings.shared.skipDeletePrompt
        let claudeArgs = ClaudeCommand.arguments(skipPermissions: skipsPermissions, agent: agent,
                                                 resuming: conversation,
                                                 sessionID: again ? record.conversationID : record.id.uuidString.lowercased(),
                                                 prompt: prompt,
                                                 mcpConfig: ScreenMCP.configuration(pane: record.id, screen: !isRun && Settings.shared.screenAccess,
                                                                                    panel: !isRun,
                                                                                    automations: !isRun,
                                                                                    voiceSearch: isVoice,
                                                                                    panes: !isRun && !isVoice,
                                                                                    messages: receivesMessages),
                                                 dontAsk: record.dontAsk == true, allowedTools: record.allowedTools ?? [],
                                                 voice: isVoice, appendSystemPrompt: record.opener?.paragraph(messages: receivesMessages),
                                                 channelPlugin: receivesMessages ? ChannelPlugin.folder.path : nil,
                                                 permissionHooks: !skipsDeletePrompt)

        // Minimal clean environment (TERM, LANG, HOME, USER, and SHELL, TMPDIR and SSH_AUTH_SOCK: see `paneStart`): the login shell rebuilds
        // PATH, and nothing else from the launcher's own environment leaks into claude.
        let env = Self.paneStart(shell: Self.claudeShell)
            + ["VARNICK_SESSION_FILE=\(conversationFile.path)", paneIDVariable,
               "VARNICK_PROJECT=\(CustomApp.projectRoot(of: record.directory))",
               ClaudeCommand.presenceEntry(phoneFolder: PhonePage.folder(in: SupportFolder.url))]
            + (skipsDeletePrompt ? [ClaudeCommand.skipDeletePromptEntry] : [])
        startInTerminal(Self.claudeShell, ClaudeCommand.shellArguments(claudeArgs), environment: env, keepsOrigin: restarting)
        // The session just started for a peer is labelled for it, but this pane's client is attached until
        // the peer takes control. If that first attach never comes, nothing may leave both Macs typing: the
        // check lets go of this client once it sees the label names the peer.
        if startedFor != nil { checkControlAfterAttach() }
    }

    /// A session on a peer: this pane is an ssh client of the host's zmx, never wrapped in this
    /// Mac's own (nested zmx across ssh is unsupported). One just started takes control, which
    /// detaches the host's starting client. One restored asks the host first and attaches only
    /// when this Mac is in control, and starts it again on the host when it is gone. One the user opened
    /// from the host's open sessions shows the card, and asks the same way. Asks off the main
    /// actor, after the view update that started it.
    private func startOnHost(on host: String) {
        if wakesOnHost {
            (wakesOnHost, opensUnavailable) = (false, false)
            return resumeOnHost(on: host)
        }
        if opensUnavailable { return markAway(.unavailable) }
        if resumesOnPeer { return resumeOnHost(on: host) }
        guard resuming || opensOnCard else { return attachToHost(on: host, take: true) }
        Task { [weak self] in
            guard let self else { return }
            let answer = await self.sessionStatusAskingTwice()
            guard !self.finished, !self.clientEnded, !self.endedByUser else { return }
            self.settle(on: host, with: answer) { .offline($0) }
        }
    }

    /// What a pane with no client does once the host has answered about its session: attach when this
    /// Mac still controls it, show the card when another does, deal with it being gone (`sessionGone`),
    /// and when the host doesn't answer show the card `unreachable` makes (a restored pane isn't "lost":
    /// it never connected).
    private func settle(on host: String, with answer: (status: PeerSessionStatus?, failure: String?),
                        unreachable: (String?) -> Away) {
        guard let status = answer.status else { return markAway(unreachable(answer.failure)) }
        guard status.running else { return sessionGone(on: host) }
        if Zmx.sameID(status.control, PeerIdentity.id) { return resumeClient { self.attachToHost(on: host, take: false) } }
        markAway(.controlled(controllerName(status.control, reported: status.controlName)), clients: status.clients)
    }

    /// A session this pane has no client for is gone on its host. A pane the user opened to look at it
    /// closes: nothing is started, and a take over is the user's to press. Any other starts it again
    /// (`resumeOnHost`).
    private func sessionGone(on host: String) {
        if opensOnCard { conclude(nil, killSession: false) } else { resumeOnHost(on: host) }
    }

    /// The session is gone on its host. If the host restarted, its Varnick restored a pane for it and
    /// starts that pane again with `claude --resume` on the conversation it follows, labelled for this
    /// Mac like any session it starts for a peer, and this pane attaches with take. Claude is never
    /// started from an ssh login, and the host's record decides folder, agent and permissions (an agent
    /// missing there resumes without it, `launchClaude`). A host with no restored pane for it answers
    /// `ended`: the session was ended there on purpose, and a new one is never started behind the
    /// user's back, so this pane closes as when the end is seen live. Resuming one on purpose is an
    /// explicit action (Recent, search).
    private func resumeOnHost(on host: String) {
        clientEnded = true
        confirmingEnd = false
        away = .resuming
        var request = PeerRequest(.start)
        request.by = PeerIdentity.id
        request.start = PeerStart(id: record.id.uuidString.lowercased(), prompt: "", resume: true)
        if resumesOnPeer {
            // The user's own request for a conversation that ended there: the host starts a session
            // for it under this pane's id.
            request = PeerRequest(.resume)
            request.by = PeerIdentity.id
            request.conversation = record.conversationID
            request.start = PeerStart(id: record.id.uuidString.lowercased(), folder: record.directory, prompt: "", agent: record.agent,
                                      skipPermissions: record.skipPermissions)
        }
        let id = record.id, explicit = resumesOnPeer
        Task { [weak self] in
            let result = await PeerManager.shared.send(request, to: host, timeout: 40)
            guard let self else { return }
            if explicit { self.resumesOnPeer = false }
            guard !self.finished, !self.endedByUser else {
                // Closed while it started: the session is this Mac's to end, as for any pane in control.
                if case .success(let reply) = result, reply.resume == .started || (explicit && reply.resume == nil) {
                    await PeerManager.shared.end(session: id, on: host, onlyIfControlled: false)
                }
                return
            }
            switch result {
            case .failure(let refusal):
                self.explicitResumeFailed = explicit
                self.markAway(.resumeFailed(refusal.message))
            case .success(let reply) where explicit:
                // The host answers a `resume` request only once the session exists, and says which tab it put it in (ADR 0032).
                if let tab = reply.tab.flatMap(UUID.init(uuidString:)) { self.onHostTab(tab) }
                self.attachToResumed(on: host)
            case .success(let reply):
                switch reply.resume ?? .started {
                case .started: self.attachToResumed(on: host)
                case .ended: self.conclude(nil, killSession: false)
                // Running already (someone resumed it, or the host's pane did): look at who controls
                // it, and take it only if the label names this Mac.
                case .running: self.settle(on: host, with: (reply.status, nil)) { .offline($0) }
                // Retryable: the pane's own check asks again.
                case .closing: self.markAway(.offline("\(self.hostName ?? "The host") is still closing the session."))
                }
            }
        }
    }

    /// The host has started claude on the conversation: the quick-death rule counts from here, and an earlier restart is that of a process gone.
    private func attachToResumed(on host: String) {
        restartedAt = nil
        resumedOnHostAt = Date()
        resumeClient { self.attachToHost(on: host, take: true) }
    }

    /// Reconnect on "Lost connection", Retry on "isn't reachable" and "couldn't resume": asks the host
    /// now, without waiting for the pane's own check, and does what `settle` does with the answer.
    func reconnect() {
        guard clientEnded, !finished, !reconnecting, let host = record.host else { return }
        // Start on a pane that isn't running: the host starts it again if it can, and says why when it can't.
        if case .unavailable = away {
            opensUnavailable = false
            return resumeOnHost(on: host)
        }
        // Retry on a resume the user asked for: this click asks for it again.
        if case .resumeFailed = away, explicitResumeFailed {
            explicitResumeFailed = false
            resumesOnPeer = true
            return resumeOnHost(on: host)
        }
        // A pane of a host's tab gets here only by Start or `wakesOnHost`: asked for its status, one still not running would close.
        if case .resumeFailed = away, opensOnCard { return resumeOnHost(on: host) }
        switch away {
        case .lost, .offline, .resumeFailed: break
        default: return
        }
        reconnecting = true
        reattachAttempts = 0
        reattachNotBefore = .distantPast
        let wasOffline = if case .offline = away { true } else { false }
        Task { [weak self] in
            guard let self else { return }
            let answer = await self.sessionStatusAskingTwice()
            self.reconnecting = false
            guard !self.finished, self.clientEnded, !self.endedByUser else { return }
            self.settle(on: host, with: answer) { wasOffline ? .offline($0) : .lost($0) }
        }
    }

    /// What zmx says about this pane's session, off the main actor: this Mac's own, or the host's
    /// through its relay (nil, with the reason, when it can't be asked).
    private func sessionStatus() async -> (status: PeerSessionStatus?, failure: String?) {
        if let host = record.host { return await PeerManager.shared.sessionStatus(Zmx.sessionName(record.id), on: host) }
        let id = record.id
        return (await Task.detached { Zmx.status(of: id) }.value, nil)
    }

    /// A host that doesn't answer is asked once more after a moment: a blip in the link shouldn't
    /// put up the lost-connection card.
    private func sessionStatusAskingTwice() async -> (status: PeerSessionStatus?, failure: String?) {
        let first = await sessionStatus()
        guard first.status == nil, isOnPeer else { return first }
        try? await Task.sleep(for: .seconds(1.5))
        return await sessionStatus()
    }

    /// The name for a peer or device id in a control label, or the one the host reported for it; no label means
    /// the host.
    private func controllerName(_ id: String?, reported: String? = nil) -> String {
        id.map { PeerManager.shared.name(of: $0, reported: reported) } ?? hostName ?? "this Mac"
    }

    private func attachToHost(on host: String, take: Bool) {
        switch PeerManager.shared.attachCommand(session: Zmx.sessionName(record.id), on: host, take: take) {
        case .failure(let refusal):
            markAway(.lost(refusal.message))
        case .success(let command):
            // The usual pane environment, with the user's ssh agent among it. The folder is the host's, so
            // it may not exist here.
            let env = Self.paneStart(shell: Self.claudeShell)
            attachedAt = Date()
            launchProcess(executable: command.executable, args: command.arguments, environment: env,
                          currentDirectory: NSHomeDirectory())
            checkControlAfterAttach()
        }
    }

    /// A client for a session on this Mac that is known to run. zmx runs the command only when it
    /// creates the session, so `false` makes one that ended meanwhile end at once, as the relay's
    /// attach does, instead of starting a login shell or a second claude.
    private func attachToLocalSession() {
        let env = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        attachedAt = Date()
        startInTerminal("/usr/bin/false", [], environment: env)
        checkControlAfterAttach()
    }

    /// Two Macs can take a session at the same moment: each relabels and detaches the clients it
    /// finds, and a take landing between the other's detach and attach leaves both attached. The
    /// label names the one that took last, so a second or two after a client attaches the pane
    /// reads it once, and one the label no longer names lets go of its client, which freezes the
    /// pane through the usual exit.
    private func checkControlAfterAttach() {
        attachGeneration += 1
        let generation = attachGeneration
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, generation == self.attachGeneration, !self.clientEnded, !self.finished else { return }
            let status = await self.sessionStatus().status
            guard generation == self.attachGeneration, !self.clientEnded, !self.finished,
                  case .controlled = Self.outcome(of: status, onPeer: self.isOnPeer, thisMac: PeerIdentity.id) else { return }
            let pid = self.view.process.shellPid
            guard pid > 0 else { return }
            kill(pid, SIGHUP)
            try? await Task.sleep(for: .seconds(1))
            if generation == self.attachGeneration, !self.clientEnded, !self.finished { kill(pid, SIGKILL) }
        }
    }

    /// The pane has no client and shows the card.
    private func markAway(_ reason: Away, clients: Int? = nil) {
        clientEnded = true
        controllerAttached = clients != 0
        away = reason
        // The user closed the pane before it was known to be a card on the host: ask now.
        guard askAfterCard else { return }
        askAfterCard = false
        if !isOnPeer, case .controlled = reason {
            confirmingEnd = true
            onNeedsConfirmation()
        } else {
            kept()
        }
    }

    /// What a pane does once its client has exited, from what the host's zmx says about the
    /// session (nil: it couldn't be asked). A takeover relabels before it detaches, so the label,
    /// not timing, tells a session that was taken from one that ended.
    enum ClientExit: Equatable {
        case ended
        /// The peer in control, nil for the host itself.
        case controlled(by: String?)
        case lost
        /// On the host: the session runs and is labelled for this Mac (or for nobody), so only the
        /// client went, as when another Mac's take-over detached it after a race. The pane attaches again.
        case dropped
    }

    static func outcome(of status: PeerSessionStatus?, onPeer: Bool, thisMac: String?) -> ClientExit {
        guard let status else { return .lost }
        guard status.running else { return .ended }
        // On a peer only a label naming this Mac means in control: an unlabelled session is the host's.
        if onPeer { return Zmx.sameID(status.control, thisMac) ? .lost : .controlled(by: status.control) }
        if let control = status.control, !Zmx.sameID(control, thisMac) { return .controlled(by: control) }
        // Running and ours, or unlabelled: the session didn't end, only this client did. Only a session
        // that isn't running is over; killing one that is would end work another Mac just handed back.
        return .dropped
    }

    /// The client exited with the pane still wanted. Looks at the session off the main actor before
    /// deciding, and meanwhile ignores the exit watch.
    private func clientExited(_ code: Int32?) {
        clientEnded = true
        if let attachedAt, Date().timeIntervalSince(attachedAt) > 60 { reattachAttempts = 0 }
        Task { [weak self] in
            guard let self else { return }
            let (status, failure) = await self.sessionStatusAskingTwice()
            guard !self.finished else { return }
            switch Self.outcome(of: status, onPeer: self.isOnPeer, thisMac: PeerIdentity.id) {
            case .ended: self.conclude(code, killSession: true)
            case .controlled(let by):
                self.controllerAttached = status?.clients != 0
                self.away = .controlled(self.controllerName(by, reported: status?.controlName))
            case .lost: self.away = .lost(failure)
            case .dropped:
                // Not for ever: a client that keeps exiting straight away is the pane ending as before.
                self.reattachAttempts += 1
                guard self.reattachAttempts <= Self.reattachDelays.count else { return self.conclude(code, killSession: true) }
                self.clientEnded = false
                self.attachToLocalSession()
            }
        }
    }

    /// A pane showing a card has no client to see its session end or its host come back, so every few
    /// seconds it asks. A session that ended closes the pane of a card that shows another Mac in
    /// control. A host that answers again after the link dropped gets the pane back, when this Mac is
    /// still in control, so the card can't stick; and if its session is gone by then, the host starts
    /// it again (`resumeOnHost`). A card that needs the user (`resumeFailed`) isn't asked again.
    private func checkSessionStillRuns() {
        // Not while a peer's restart has the session down: it is back in a moment, and finding it gone would close the pane.
        guard clientEnded, !finished, !restarting, !reconnecting, let card = away, !card.skipsAutomaticCheck else { return }
        awayTicks += 1
        guard awayTicks % 10 == 0, !checkingSession else { return }
        checkingSession = true
        Task { [weak self] in
            guard let self else { return }
            let status = await self.sessionStatus().status
            self.checkingSession = false
            // No answer leaves the card as it is. Reconnect, or a start that began meanwhile, has it.
            guard !self.finished, self.clientEnded, !self.reconnecting, let status, let now = self.away else { return }
            if case .controlled(let shown) = now {
                guard status.running else { return self.conclude(nil, killSession: true) }
                // Who is in control, and whether it has a client, can change under a frozen screen.
                guard case .controlled(let by) = Self.outcome(of: status, onPeer: self.isOnPeer, thisMac: PeerIdentity.id) else {
                    // On the host, a label that no longer names a peer means control came back (the Mac
                    // that had it released the session): nobody is displaced by attaching.
                    if !self.isOnPeer { self.goLiveAfterRelease() }
                    return
                }
                self.controllerAttached = status.clients != 0
                let name = self.controllerName(by, reported: status.controlName)
                if name != shown { self.away = .controlled(name) }
                return
            }
            guard now.isLink, let host = self.record.host else { return }
            guard status.running else { return self.sessionGone(on: host) }
            if Zmx.sameID(status.control, PeerIdentity.id) {
                // Not before the backoff is over: a host that answers but drops each attach would
                // otherwise be tried every few seconds.
                guard Date() >= self.reattachNotBefore else { return }
                self.reattachNotBefore = Date().addingTimeInterval(Self.reattachDelays[min(self.reattachAttempts, Self.reattachDelays.count - 1)])
                self.reattachAttempts += 1
                // Not `resumeClient`: its reset of the attempt count would undo the backoff.
                self.clientEnded = false
                self.away = nil
                self.startWhenHosted { self.attachToHost(on: host, take: false) }
            } else {
                self.markAway(.controlled(self.controllerName(status.control, reported: status.controlName)), clients: status.clients)
            }
        }
    }

    // MARK: The card, live (ADR 0008)
    //
    // While a card is shown, each changed screen of its session becomes the snapshot: the host reads its own
    // session's zmx socket in process (`ZmxReader`), and a session on a peer is read by that Mac's relay over
    // one ssh channel (`PeerManager.watch`). The card is shown while its view is on screen in a visible
    // window (`FrozenScreenContainer` reports it): its tab is active, Settings isn't open, the panel isn't
    // hidden or covered.

    /// The card shows another Mac in control and nothing is changing that.
    private var cardIsLive: Bool {
        if case .controlled = away, clientEnded, !finished, !takingOver { true } else { false }
    }

    /// A `FrozenScreenContainer` says whether it is on screen in a visible window. Shown again after a
    /// refusal, it tries again.
    func cardShown(_ shown: Bool) {
        let was = cardIsShown
        shownContainers = max(0, shownContainers + (shown ? 1 : -1))
        if shown { watchRefused = false }
        if was != cardIsShown { syncWatch() }
    }

    /// Starts, keeps or stops the reader to match the card. It stops at once when the card goes (Take over,
    /// going live after a Release, the pane closing), and ten seconds after the card stops being shown, so
    /// a quick hide and show keeps it. Touches no published state, so a view update may call it.
    private func syncWatch() {
        guard cardIsLive else { return stopWatching() }
        if cardIsShown {
            stopWatchTask?.cancel()
            stopWatchTask = nil
            if watchTask == nil, !watchRefused { startWatching() }
        } else if watchTask != nil, stopWatchTask == nil {
            stopWatchTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.watchLinger))
                guard !Task.isCancelled else { return }
                self?.stopWatching()
            }
        }
    }

    private func stopWatching() {
        stopWatchTask?.cancel()
        stopWatchTask = nil
        watchTask?.cancel()
        watchTask = nil
        watchGeneration += 1
    }

    private func startWatching() {
        watchGeneration += 1
        watchAttempts = 0
        let generation = watchGeneration, name = Zmx.sessionName(record.id), host = record.host
        // Frames come from the reader's own thread, or the ssh channel's queue.
        let deliver: @Sendable (PeerScreen) -> Void = { [weak self] frame in
            Task { @MainActor in self?.takeFrame(frame, generation: generation) }
        }
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                let started = Date()
                let end: WatchEnd
                if let host {
                    end = await PeerManager.shared.watch(session: name, on: host, onFrame: deliver)
                } else {
                    switch await ZmxReader.watch(session: name, onFrame: deliver) {
                    case .closed, .stopped: end = .ended
                    case .failed(let reason): end = .failed(reason)
                    }
                }
                // The reader or channel ending is never the session ending: the card's own check decides that,
                // from the label and zmx. Meanwhile the card says so, and the reader starts again.
                guard let delay = self?.readerEnded(end, generation: generation, ranFor: Date().timeIntervalSince(started)) else { return }
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, self?.readerMayStart(generation: generation) == true else { return }
            }
        }
    }

    /// A frame from the reader: the new snapshot. The first of a new reader may equal what shows, which then
    /// keeps its serial but clears the note.
    private func takeFrame(_ frame: PeerScreen, generation: Int) {
        guard generation == watchGeneration, cardIsLive else { return }
        let changed = frame != screen.content
        guard changed || screen.readerFailure != nil || screen.stoppedAt != nil else { return }
        var snapshot = screen
        snapshot.content = frame
        snapshot.serial += changed ? 1 : 0
        snapshot.readerFailure = nil
        snapshot.stoppedAt = nil
        screen = snapshot
    }

    /// The reader ended while the card is shown: marks the screen as the last one. Returns the wait before
    /// the next try (ADR 0008's backoff), nil if the card has gone or the peer refused.
    private func readerEnded(_ end: WatchEnd, generation: Int, ranFor: TimeInterval) -> TimeInterval? {
        guard generation == watchGeneration, cardIsLive else { return nil }
        if ranFor > 60 { watchAttempts = 0 }
        var snapshot = screen
        snapshot.stoppedAt = snapshot.stoppedAt ?? Date()
        switch end {
        case .ended: snapshot.readerFailure = nil
        case .failed(let reason), .refused(let reason): snapshot.readerFailure = reason
        }
        if snapshot != screen { screen = snapshot }
        if case .refused = end {
            watchRefused = true
            stopWatching()
            return nil
        }
        let delay = watchAttempts < Self.watchDelays.count ? Self.watchDelays[watchAttempts] : Self.watchRetryEvery
        watchAttempts += 1
        return delay
    }

    /// After the wait: start again only if the card is still shown. Otherwise the reader is left stopped, and
    /// the card showing again starts one.
    private func readerMayStart(generation: Int) -> Bool {
        guard generation == watchGeneration, cardIsLive else { return false }
        guard cardIsShown else {
            stopWatching()
            return false
        }
        return true
    }

    /// The view tells whether it is drawing an older screen than the newest it was sent, because the user
    /// scrolled back.
    func setFramesPaused(_ paused: Bool) {
        if framesPaused != paused { framesPaused = paused }
    }

    /// Take over on the card: control is the tab's, so the model takes every card of the tab (`LauncherModel.takeOver(tabOf:)`).
    var onTakeOver: (() -> Void)?

    /// The card shows another machine in control and nothing is changing that, so Take over does something.
    var canTakeOver: Bool {
        guard clientEnded, !finished, !takingOver, !restarting, case .controlled = away else { return false }
        return true
    }

    func takeOver() {
        guard canTakeOver else { return }
        if let onTakeOver { onTakeOver() } else { performTakeOver() }
    }

    /// The tab's take over is under way, shown as "Taking over…"; `takeOverFailed` or `performTakeOver` ends it.
    func beginTakeOver() { takingOver = true }

    func takeOverFailed(_ message: String) {
        takingOver = false
        screen.failure = message
    }

    /// Take over on a card: this pane's client attaches as the one in control and the Mac that had it freezes. From a peer that is an attach
    /// with take (with `taken`, the tab's `take` has relabelled it already); on the host, relabel, detach, then attach.
    func performTakeOver(taken: Bool = false) {
        takingOver = false
        guard clientEnded, !finished, !takingOver, case .controlled = away else { return }
        confirmingEnd = false
        kept()
        screen.failure = nil
        if let host = record.host {
            resumeClient { self.attachToHost(on: host, take: !taken) }
            return
        }
        guard let me = PeerIdentity.id else {
            screen.failure = "This Mac has no id yet"
            return
        }
        takingOver = true
        let name = Zmx.sessionName(record.id)
        Task { [weak self] in
            // Off the main actor: three zmx calls. The label has to change before anything is
            // detached, so the Mac that sees its client exit finds the session labelled elsewhere.
            let outcome = await Task.detached { () -> TakeOver in
                guard Zmx.labels(of: name) != nil else { return .gone }
                guard Zmx.setControl(name, to: me) else { return .refused }
                Zmx.detachClients(of: name)
                return .taken
            }.value
            guard let self, !self.finished else { return }
            self.takingOver = false
            switch outcome {
            case .gone: self.conclude(nil, killSession: true)
            case .refused: self.screen.failure = "zmx wouldn't relabel the session"
            case .taken:
                // A session this Mac started for a peer is labelled for it as it is attached; that
                // is over, and a label given again would hand the session straight back.
                self.startedFor = nil
                self.resumeClient { self.attachToLocalSession() }
            }
        }
    }

    private enum TakeOver { case taken, gone, refused }

    /// A pane started for another machine (`startedFor`) that this Mac's client has not yet let go of: `takeOver(tabOf:)` has no card to take for it.
    var isStartingForPeer: Bool { startedFor != nil && runsInZmx && !isOnPeer && !clientEnded && !finished && away == nil }

    /// Take over on the tab reaching such a pane: it is labelled for this Mac, so its client stays and nothing hands it back.
    func takeOverWhileStarting() {
        guard let me = PeerIdentity.id else { return }
        startedFor = nil
        let name = Zmx.sessionName(record.id)
        Task.detached { if Zmx.labels(of: name) != nil { _ = Zmx.setControl(name, to: me) } }
    }

    /// On the host: the Mac in control closed its pane for a session this Mac started itself, and the
    /// host's `end` cleared the label and detached it (`LauncherModel.hostEnd`). The card becomes the live
    /// pane again, with no question: nobody is displaced, since that Mac's client is gone. Also what the
    /// card's own check does on finding the label no longer names a peer.
    func goLiveAfterRelease() {
        guard clientEnded, !finished, !isOnPeer, !takingOver, case .controlled = away else { return }
        startedFor = nil
        resumeClient { self.attachToLocalSession() }
    }

    /// The pane has a client again: the card goes, and the client's exit is watched afresh. The client
    /// starts once the terminal view is on screen at its real size (`startWhenHosted`).
    private func resumeClient(_ start: @escaping () -> Void) {
        clientEnded = false
        confirmingEnd = false
        kept()
        away = nil
        reattachAttempts = 0
        reattachNotBefore = .distantPast
        startWhenHosted(start)
    }

    /// Starts a client for the pane once its terminal view has been put on screen and sized. While a card
    /// shows, the view is in no window and keeps the grid it was made with, so a client started at once
    /// is told that size: zmx draws the saved screen for it and Claude repaints at it, and the view's
    /// real size arrives after, which leaves the transcript above the prompt missing. A fresh pane
    /// starts only after it is hosted (`TerminalHost`), and this gives a pane coming back from a card
    /// the same. A pane that is never hosted (a background tab) starts after a second anyway, and one
    /// closed or taken meanwhile starts nothing.
    private func startWhenHosted(_ start: @escaping () -> Void) {
        Task { [weak self] in
            for _ in 0..<20 {
                guard let self, !self.finished, !self.endedByUser, !self.clientEnded else { return }
                if let host = self.container, host.window != nil, host.bounds.width > 100, host.bounds.height > 100 { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let self, !self.finished, !self.endedByUser, !self.clientEnded else { return }
            start()
        }
    }

    private func checkExit() {
        guard !clientEnded else { return }
        let pid = view.process.shellPid
        guard pid > 0 else { return }
        var status: Int32 = 0
        let r = waitpid(pid, &status, WNOHANG)
        if r == pid {
            finish((status >> 8) & 0xff)          // WEXITSTATUS
        } else if r == -1 && errno == ECHILD {
            finish(nil)                            // already reaped by SwiftTerm
        }
    }

    /// Written by the SessionStart hook (`ClaudeCommand.hookSettings`); kept in the pane's folder, which
    /// outlives the session.
    private var conversationFile: URL {
        PaneFolder.sessionFile(for: record.id)
    }

    /// Made at each start of claude, whose `SessionEnd` hook then says when the person quits. A claude started by a Varnick from before that hook runs
    /// on with none.
    private var quitHookMark: URL { PaneFolder.url(for: record.id).appendingPathComponent(".varnick-quit-hook") }
    /// The running claude can say that the person quit it: it was given the hook, and settings don't switch hooks off.
    var reportsQuit: Bool { FileManager.default.fileExists(atPath: quitHookMark.path) && !ClaudeTrust.hooksOff(in: record.directory) }

    /// Follows the pane to the conversation the hook last reported, read here and now: a start and the pane's end take a switch the watch
    /// has not read yet.
    private func checkConversation() {
        // A session on a peer writes its hook file on the host; `follow` learns it from there.
        guard started, isClaude, !isOnPeer else { return }
        lookNow(at: .conversation)
    }

    private func take(conversation reported: String) {
        let conversation = record.conversation(reportedAs: reported)
        guard conversation != record.conversation else { return }
        // Its own record id: the pane keeps this one (and the folder it names).
        var left = SessionRecord(id: UUID(), prompt: "", title: "", directory: record.directory,
                                 startedAt: startedAt, lastUsed: Date())
        left.conversation = record.conversationID
        left.agent = record.agent
        // A run that changed conversation (plan mode's clear context, /resume) leaves one that is still a run's: resumed from Recent it keeps
        // what a run has, as `openRun` and `applyRunFields` do.
        if record.isRun {
            left.automation = record.automation
            left.skipPermissions = record.skipPermissions
            left.dontAsk = record.dontAsk
            left.allowedTools = record.allowedTools
        }
        // Recent keeps the name the pane showed for it, and the record. Claude's own title is read from the transcript afterwards
        // (`takeTranscriptTitle`); until then what is held for the conversation stands, or the title Varnick wrote when Claude gave none.
        left.titleRecord = record.currentTitleRecord
        left.title = left.titleRecord?.name ?? (claudeTitled ? nil : writtenTitle) ?? ""
        record.titleRecord = nil
        // The title written, and the title of Claude's seen, were the conversation's it left, and so may the names last read have been
        // kept for: the next look searches the transcript again.
        writtenTitle = nil
        claudeTitled = false
        context = nil
        files.forgetTitles()
        record.conversation = conversation
        // The conversation that follows was not opened by that session (the running process keeps its paragraph; the next start passes none).
        record.opener = nil
        onConversationChange(left, record.conversationID)
    }

    /// The pane's own watch reads its turn twice a second, so no one else need (the hidden tabs' reads skip it).
    var readsOwnTurn: Bool { exitWatch != nil }

    /// Reads the message file when it changes, then the turn file when it changes and the transcript when it does, whatever the word
    /// (`PaneFolder.corrected`), here and now: for a caller that reads the turn next. The board calls it for panes with no watch of their own.
    /// A peer's files are on its host.
    func checkTurn() {
        guard isClaude, !isOnPeer else { return }
        lookNow(at: .turn)
    }

    private func take(message new: PaneMessage?) {
        let first = !files.messageKnown
        files.messageKnown = true
        let old = message
        message = new
        if first || new != old { onMessageChange(old, new, first) }
    }

    /// A name given with /rename outranks Claude's own title: the watch searches the transcript's last 64 KB for it each time the
    /// transcript changes (`PaneFiles`), and it is kept in the title record. The same look finds whether Claude has a title yet, which a
    /// title Varnick wrote gives way to at once.
    private func take(titles found: (customTitle: String?, hasClaudeTitle: Bool)) {
        let name = found.customTitle.flatMap { $0.isEmpty || $0 == record.currentTitleRecord?.name ? nil : $0 }
        // Latched: a title of Claude's seen stays seen, though an entry of more than 64 KB written since pushes it out of the tail.
        let titled = claudeTitled || found.hasClaudeTitle
        guard name != nil || (titled != claudeTitled && writtenTitle != nil) else {
            claudeTitled = titled
            return
        }
        objectWillChange.send()
        claudeTitled = titled
        if let name { record.titleRecord = TitleRecord(conversation: record.conversationID, name: name) }
        onLabelChange()
    }

    /// Takes the title Varnick wrote for this conversation (nil when it wrote none, or a name has since replaced it). A change after the pane is
    /// made is saved, as a /rename is; `announcing: false` is for the model making the pane, which saves when its tabs are all built.
    func takeWrittenTitle(_ title: String?, announcing: Bool = true) {
        guard isClaude, !isOnPeer, title != writtenTitle else { return }
        if announcing { objectWillChange.send() }
        writtenTitle = title
        if announcing { onLabelChange() }
    }

    /// A session on a peer: takes in what its host says of it, which is how this Mac follows /clear and
    /// /resume (the hook writes its file on the host). The conversation always follows, so a later
    /// resume opens the right one. The title does only with no client here to hear Claude's own, and
    /// the host sends it only while it is in control itself (`PeerFollow`). The conversation left
    /// behind goes to the host's Recent, which its own pane sees. Returns whether the record changed.
    func follow(_ status: PeerSessionStatus) -> Bool {
        guard isClaude, isOnPeer else { return false }
        turnHeardAt = Date()
        // Its message, before the turn (protocol 28): a Done that comes with it is folded into it.
        take(message: status.running ? status.message?.paneMessage : nil)
        // The host's Esc mark and error kind come with the word (protocol 27): its Esc raises no Done here, and its error names its kind.
        turn = status.running ? status.turn.map {
            PaneTurn($0, since: Turn.began(ageSeconds: status.turnAge, before: Date()), failure: status.failure, interrupted: status.esc == true)
        } : nil
        guard status.running else { return false }
        var changed = false
        if let reported = status.conversation {
            let conversation = record.conversation(reportedAs: reported)
            if conversation != record.conversation {
                record.conversation = conversation
                changed = true
            }
        }
        if let reported = status.title, view.process.shellPid <= 0 || clientEnded, reported != record.title {
            record.title = reported
            changed = true
        }
        // A card's title is the last one Claude set here; the host's is newer.
        if clientEnded, let reported = status.title, reported != title { title = reported }
        return changed
    }

    /// The host didn't answer: its last word on the turn is no longer known to hold.
    func clearHostTurn() {
        turn = nil
        // Not known to hold either; the next reply is a starting point again, as for the turn.
        message = nil
        files.messageKnown = false
    }

    /// Runs the exit callback exactly once, whichever path notices first.
    private func finish(_ code: Int32?) {
        guard !finished, !clientEnded, !restarting else { return }
        // A server that exits leaves its pane open, to read what it printed; ⌘W closes it.
        if isApp, !endedByUser { return appEnded() }
        // A Claude or terminal client exiting isn't always the pane ending: another machine may have taken the
        // session, or the link to its host may have dropped.
        if runsInZmx, inZmx || isOnPeer, !endedByUser { return clientExited(code) }
        conclude(code, killSession: true)
    }

    /// The pane is over. `killSession` ends its zmx session too, which a pane showing the card
    /// doesn't do: that session isn't this pane's to end.
    private func conclude(_ code: Int32?, killSession: Bool) {
        guard !finished else { return }
        finished = true
        stopWatching()
        exitWatch?.invalidate()
        exitWatch = nil
        checkConversation()
        fileViewer?.stop()
        chromiumPage?.close()
        if isApp { try? FileManager.default.removeItem(at: appLog) }
        // Quitting Varnick never gets here, so only a pane ending under a running Varnick kills it.
        // A restored pane never shown may have a session. A session on a peer is that Mac's: the host kills it.
        if killSession, !isOnPeer, inZmx || (!started && (isClaude || isShell || isApp)) { Zmx.kill(record.id) }
        // zmx attach exits 0 however the session ended, so there is no code to report.
        onExit(inZmx || isOnPeer ? (endedByUser ? 0 : nil) : code)
    }

    // MARK: Restart

    /// Restart is under way: the pane's claude is being ended and `finish` ignores its exit, so the pane stays.
    @Published private(set) var restarting = false
    /// Why the last restart didn't happen, shown in the pane for a few seconds; the pane is as it was.
    @Published private(set) var restartFailure: String?
    /// When claude was last started again by a restart; `startedAt` stays when the session began.
    private(set) var restartedAt: Date?
    /// When its host said it had started claude again for this pane (`resumeOnHost`), which can be long after the pane opened.
    private(set) var resumedOnHostAt: Date?
    /// When the process now running was started, for the quick-death rule (`LauncherModel.sessionExited`).
    var launchedAt: Date { restartedAt ?? resumedOnHostAt ?? startedAt }
    /// Claude never got going in the process now running, however long that took: its `SessionStart` hook reported nothing (the file goes at each
    /// launch) and it wrote no transcript. Never said where settings switch hooks off, since one that was up and sent nothing has neither there, nor
    /// of a pane on a peer, which has both on that machine.
    var neverStarted: Bool {
        guard isClaude, !isOnPeer, !FileManager.default.fileExists(atPath: conversationFile.path) else { return false }
        let written = PaneFolder.modificationDate(TranscriptReader.path(directory: record.directory, conversation: record.conversationID))
        guard written.map({ $0 < launchedAt }) ?? true else { return false }
        return !ClaudeTrust.hooksOff(in: record.directory)
    }
    /// This pane's claude was started to resume, here or by its host, not found already running and attached to (`attachedToRunning`).
    var startedByResuming: Bool { resumedOnHostAt != nil || (resuming && !attachedToRunning) }

    /// Restart works on a Claude pane in control of its session with its client attached: one that runs on this Mac, or one of a peer's
    /// tab, which its host restarts (`restartOnHost`). A pane showing a card (another machine in control, or the link lost), a restored
    /// pane not shown yet (it resumes when opened, with the current hooks) and one started for a peer (`startedFor`: starting it again
    /// would label it for that peer and hand the session over) can't.
    var canRestart: Bool {
        isClaude && startedFor == nil && started && !finished && !clientEnded && !endedByUser && !restarting
            && away == nil && view.process.shellPid > 0 && (!isOnPeer || hostTab() != nil)
    }

    /// Ends this pane's claude and starts it again in the same pane, resuming its conversation, so it reads the current hook settings.
    /// A pane in zmx has its zmx session killed first, as closing the pane does (`conclude`), and confirmed gone, so the new claude
    /// starts a session of its own; when that can't be confirmed nothing is started and the pane is as it was (`restartFailure`).
    /// The tab, splits, title and folder stay.
    func restart() {
        guard canRestart else { return }
        restarting = true
        restartFailure = nil
        asking = nil
        if let host = record.host { return restartOnHost(host) }
        guard inZmx else { return stopClientThenLaunch() }
        let id = record.id
        Task { [weak self] in
            let failure = await Task.detached { Zmx.endConfirmed(id) }.value
            guard let self else { return }
            if let failure { return self.restartFailed(failure) }
            self.stopClientThenLaunch()
        }
    }

    /// The restart stopped before it started claude. A pane closed meanwhile is concluded now (`finish` ignored its exit).
    private func restartFailed(_ reason: String) {
        restarting = false
        guard !finished else { return }
        if endedByUser { return finish(nil) }
        // A host's refusal (`restartForPeer` there) may say it already.
        let message = reason.hasPrefix("Couldn't restart") ? reason : "Couldn't restart: " + reason
        restartFailure = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.restartFailure == message { self?.restartFailure = nil }
        }
    }

    /// Whether the conversation has a transcript to resume: the file the hook reported if it is this conversation's, else where
    /// claude keeps it for the pane's folder.
    var hasTranscript: Bool {
        let hooked = PaneFiles.transcriptPath(for: record.id, knowing: &files).flatMap {
            URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent == record.conversationID ? $0 : nil
        }
        return hooked.map(TranscriptReader.hasContent(atPath:)) ?? record.transcriptExists
    }

    /// Hangs up the client as `endNow` does (SIGKILL if it is still there a second later) and waits for it to be gone. `view.terminate()`
    /// also clears SwiftTerm's `running`, which `startProcess` won't start over. A client that has already exited is left alone: its pid
    /// may be reused. True when it is gone.
    private func hangUpClient() async -> Bool {
        let pid = view.process.shellPid
        let running = pid > 0 && view.process.running
        if running {
            kill(pid, SIGHUP)
            view.terminate()
        }
        guard running else { return true }
        for attempt in 0..<40 {
            var status: Int32 = 0
            let r = waitpid(pid, &status, WNOHANG)
            if r == pid || (r == -1 && errno == ECHILD) { return true }
            if attempt == 20 { kill(pid, SIGKILL) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Hangs up the client (`hangUpClient`), then starts claude again.
    private func stopClientThenLaunch() {
        Task { [weak self] in
            guard let gone = await self?.hangUpClient() else { return }
            guard let self, !self.finished else { return }
            guard gone else { return self.restartFailed("the old Claude wouldn't exit") }
            self.restarting = false
            // Closed meanwhile: the exit that `finish` ignored is concluded now.
            if self.endedByUser { return self.finish(nil) }
            self.restartedAt = Date()
            self.launchClaude(restarting: true)
            self.checkTurn()
        }
    }

    /// Restart of a pane of a peer's tab: its host restarts it as it does the phone's (`restartPane`, `LauncherModel.hostRestartPane` there),
    /// killing the session under this pane's client, whose exit `restarting` keeps from closing the pane. The host answers once the new
    /// claude runs labelled for this Mac, so the pane attaches again without take.
    private func restartOnHost(_ host: String) {
        guard let tab = hostTab() else { return restartFailed("this pane isn't in a tab of \(hostName ?? "the host")") }
        let pane = record.id
        Task { [weak self] in
            let refusal = await PeerManager.shared.restart(pane: pane, in: tab, on: host)
            guard let self, !self.finished else { return }
            if let refusal { return self.restartFailed(refusal) }
            let gone = await self.hangUpClient()
            guard !self.finished else { return }
            guard gone else { return self.restartFailed("the old client wouldn't exit") }
            self.restarting = false
            // Closed meanwhile: the exit that `finish` ignored is concluded now.
            if self.endedByUser { return self.finish(nil) }
            self.restartedAt = Date()
            self.attachToHost(on: host, take: false)
        }
    }

    // MARK: Restart for a peer

    /// Why a peer's restart can't be done, nil when it can. Unlike `canRestart` it takes a card (the peer controls the pane), a pane just started for the
    /// peer and a restored pane not shown yet; those are the panes a peer restarts.
    private var refusalToRestartForPeer: String? {
        guard isClaude, !isOnPeer, !finished, !endedByUser else { return "That isn't a Claude session running on this Mac" }
        guard started ? inZmx : Zmx.isAvailable else { return "That session isn't kept in zmx, where another machine can reach it" }
        guard !restarting else { return "That session is restarting already" }
        return nil
    }

    /// A peer's restart of a pane it controls (`LauncherModel.hostRestartPane`); where-it-breaks, The tab view on the phone, has the order and why.
    /// Nil once claude has been started, else why not.
    func restartForPeer(_ peer: String) async -> String? {
        if let refusal = refusalToRestartForPeer { return refusal }
        let wasStarted = started
        restarting = true
        restartFailure = nil
        asking = nil
        let id = record.id
        if let failure = await Task.detached(operation: { Zmx.endConfirmed(id) }).value {
            restartFailed(failure)
            return "Couldn't restart: " + failure
        }
        let gone = wasStarted ? await hangUpClient() : true
        guard !finished else { return "That pane was closed" }
        guard gone else {
            restartFailed("the old Claude wouldn't exit")
            return "Couldn't restart: the old Claude wouldn't exit"
        }
        restarting = false
        if endedByUser {
            finish(nil)
            return "That pane was closed"
        }
        startedFor = peer
        // A restored pane not shown yet starts as `hostResume` starts one, resuming and labelled for the peer.
        guard wasStarted else {
            start()
            return nil
        }
        clientEnded = false
        confirmingEnd = false
        away = nil
        restartedAt = Date()
        launchClaude(restarting: true)
        checkTurn()
        return nil
    }

    /// The pane's zmx session is kept by the launch sweep. A restored Claude, terminal or app pane not shown yet owns the session it may
    /// reconnect to, whenever zmx is there. A pane for a session on a peer owns none here.
    var ownsZmxSession: Bool {
        guard !isOnPeer else { return false }
        return inZmx || (!started && (isClaude || isShell || isApp) && Zmx.isAvailable)
    }

    /// Tab / row label: a /rename name, else Claude's own title, else the title Varnick wrote, else the terminal title, else the saved title, else
    /// the prompt. A session started with an agent has no title of Claude's, and its terminal title is the agent's name.
    /// Shells: whatever title the shell sets (often the folder), else "Terminal".
    var label: String {
        if let file = record.file { return (file as NSString).lastPathComponent }
        if isWeb {
            if !title.isEmpty { return title }
            if let app = customApp { return app.name }
            let host = record.url.flatMap { URL(string: $0)?.host() } ?? ""
            return host.isEmpty ? "Web" : host
        }
        if isLiveTranscript { return "Transcript" }
        if isShell {
            let t = title.trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? "Terminal" : t
        }
        if let named = record.currentTitleRecord?.name { return named }
        if !claudeTitled, let written = writtenTitle, !written.isEmpty { return written }
        // Drop the leading status glyph (spinner / ✳) Claude Code puts in the title.
        let t = title.drop { !$0.isLetter && !$0.isNumber }
        if !t.isEmpty { return String(t) }
        if !record.title.isEmpty { return record.title }
        return prompt.isEmpty ? "New session" : prompt
    }

    /// Where a Claude pane's `label` comes from, for what may reach a lock screen: a name of its own (a /rename name, a title of Varnick's or the terminal's, which Claude Code
    /// sets), the title saved on its record (which a restored pane shows until Claude sets one, and which may be a copy of a prompt fallback), or the prompt and "New session".
    private enum LabelOrigin { case own, savedTitle, fallback }

    private var labelOrigin: LabelOrigin {
        if record.currentTitleRecord?.name != nil { return .own }
        if !claudeTitled, let written = writtenTitle, !written.isEmpty { return .own }
        if !title.drop(while: { !$0.isLetter && !$0.isNumber }).isEmpty { return .own }
        return record.title.isEmpty ? .fallback : .savedTitle
    }

    /// The pane's name for a macOS banner, which a lock screen may show: its label, but never the first prompt or a cut of it (the label's last fallback, and what an older build saved as a
    /// title), which can hold a path or a secret. Nil then, and `NoticeBanner.content` names the session neutrally.
    var bannerName: String? {
        // On another Mac the host's word covers a saved title; here a saved title with no prompt beside it is a copy that may be a prompt fallback (`NoticeBanner.titleMayBePrompt`).
        let copied = record.host == nil && isClaude && labelOrigin == .savedTitle
            && NoticeBanner.titleMayBePrompt(title: record.title, prompt: prompt, titleIsOwn: record.titleIsOwn)
        return NoticeBanner.bannerTitle(label: label, prompt: prompt, onHost: record.host != nil, hostSaysPrompt: record.hostTitleIsPrompt, copiedTitle: copied)
    }

    /// A run nobody had opened is shown or taken over: its tab is an ordinary one from now on (`LauncherModel.runOpened`).
    func markRunOpened() {
        record.runUnopened = nil
        // The voice session the user opens is theirs (option 09 of `listening-never-answers`): at its next start or resume it has no search tool, no voice
        // hooks and follows this Mac's Skip permissions, like any session.
        if record.isVoice {
            record.voice = nil
            record.skipPermissions = nil
        }
    }

    /// A view of a run a headless host started for this Mac (`LauncherModel.adoptHostRuns`): marked as the automation's, and unopened, so the hidden-tab
    /// rule keeps its tab out of sight until it is opened, and quiet when its Done is (`PeerRunMark.quietDone`).
    func markHostRun(of automation: UUID, quietDone: Bool) {
        record.automation = automation
        record.runUnopened = true
        record.quietDone = quietDone ? true : nil
    }

    /// Record with the current label, for saving.
    var snapshot: SessionRecord {
        var r = record
        // Whether the title saved is one that is never the prompt (`SessionRecord.titleIsOwn`): a saved title keeps what it was.
        if isClaude, record.host == nil {
            switch labelOrigin {
            case .own: r.titleIsOwn = true
            case .fallback: r.titleIsOwn = false
            case .savedTitle: break
            }
        }
        r.title = label
        r.lastUsed = Date()
        return r
    }

    // MARK: Web

    private func makeChromiumPage(adopting popup: ChromiumPage? = nil) {
        let page = popup ?? ChromiumPage(frame: NSRect(x: 0, y: 0, width: 760, height: 520))
        // An app's server runs whether or not its page can be shown: its address is the way to it from another browser.
        if isApp, record.host == nil { page.unavailableHint = "This app's server is still running: its address is in the address bar (⌘L), and opens in another browser." }
        page.setZoom(showsShared ? PageZoom.standard : pageZoom)
        // Select all and undo are the Edit menu's, which the viewer page would not hear of: they go to the host's page as commands.
        page.onEditKey = { [weak self] name in
            guard let self, self.showsShared else { return false }
            self.sharedCommand(name)
            return true
        }
        page.onKeys = { [weak self] in self?.pageHadKeysLast = true }
        page.onTitle = { [weak self] title in self?.webChanged(title: title) }
        page.onURL = { [weak self] text in self?.webChanged(url: URL(string: text)) }
        page.onDownload = { [weak self] download in self?.showDownload(download) }
        page.onNewPage = { [weak self] in self?.loadWatch.newPage() }
        page.onLoaded = { [weak self] in self?.chromiumEvent(.loaded) }
        page.onLoadFailed = { [weak self] address in self?.chromiumEvent(.loadFailed(address)) }
        page.onNavigation = { [weak self] json in
            if let stage = LoadFailure.stage(fromJSON: json) { self?.chromiumEvent(.stage(stage)) }
        }
        page.onPageWindow = { [weak self] opened in
            if let self { self.onOpenPageWindow(opened) } else { opened.close() }
        }
        chromiumPage = page
    }

    /// How far a web pane's page is zoomed, in percent (`PageZoom`). A page a popup opens starts at 100: its record is a new one.
    var pageZoom: Int { PageZoom.level(from: record.zoom) }

    enum ZoomChange { case bigger, smaller, reset }

    /// ⌘+, ⌘− and ⌘0 in a page pane (`AppDelegate.perform`), and a click on the percent in its bar: one level up or down, or back to 100. Saved with the pane.
    func zoomPage(_ change: ZoomChange) {
        let now = pageZoom
        let level = switch change {
        case .bigger: PageZoom.bigger(than: now)
        case .smaller: PageZoom.smaller(than: now)
        case .reset: PageZoom.standard
        }
        guard level != now || record.zoom != PageZoom.saved(level) else { return }
        objectWillChange.send()
        record.zoom = PageZoom.saved(level)
        chromiumPage?.setZoom(level)
        onRecordChange()
    }

    /// Set for a window a page opened in another machine's tab: the pane of the host's whose page it came from, through any windows between. The pane is this Mac's alone (`isHereOnly`).
    var hereOnlyOpener: UUID?
    /// A pane in another machine's tab that only this Mac has: the host never hears of it, its listing neither closes nor places it, and it isn't saved.
    var isHereOnly: Bool { hereOnlyOpener != nil }

    /// A window this Chromium page opened (`target=_blank`, `window.open`, a sign-in popup), to show in a pane beside this one (`LauncherModel.openPageWindow`).
    var onOpenPageWindow: (ChromiumPage) -> Void = { $0.close() }

    /// This pane shows the window `opener`'s page opened, in place of the page it made for itself: that window is loading already, so the pane
    /// never loads its own, and it ends when the site closes the window.
    func adopt(_ popup: ChromiumPage, openedBy opener: ClaudeSession) {
        chromiumPage?.close()
        makeChromiumPage(adopting: popup)
        popup.onClosedItself = { [weak self] in self?.end() }
        // A download of the popup outlives its pane, so the opener's pane says what became of it too.
        popup.onDownload = { [weak self, weak opener] download in
            self?.showDownload(download)
            opener?.showDownload(download)
        }
        started = true
        startedAt = Date()
        webChanged(title: popup.title, url: URL(string: popup.address))
    }

    private func webChanged(title new: String? = nil, url: URL? = nil) {
        let before = label
        // A shared page's title is the host page's, from the viewer page's state (`takeShared`), not the viewer page's own.
        if let new, !showsShared { title = new }
        // The viewer page's own address is never the pane's: that is the host page's, which the viewer page reports.
        if let url, let share = record.share, url.absoluteString == share { return onLabelChange() }
        // Error pages are loaded with the failed URL as base, so this stays the real target.
        if let url, url.scheme != "about", record.url != url.absoluteString {
            // Told by itself: a Back within the engine's cache tells no title, and the bar would keep the old address.
            objectWillChange.send()
            record.url = url.absoluteString
        }
        if label != before || url != nil { onLabelChange() }
    }

    /// Accepts "localhost:5173", "example.com" or a full URL.
    func load(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let url = Self.url(from: text) else { return }
        // Typed into the bar of the host's page, it goes there, as typed at the host; an address it wouldn't open leaves the bar as it was.
        if showsShared {
            if Self.httpURL(from: text) != nil { sharedCommand("navigate", text) }
            editingAddress = false
            return focus()
        }
        retry?.cancel()
        // Another address: a card for the one before goes at once, and what is asked for next is judged afresh.
        loadFailed = false
        loadWatch.reset()
        chromiumPage?.hideCard()
        record.url = url.absoluteString
        if editingAddress { editingAddress = false }
        chromiumPage?.load(url.absoluteString)
        onLabelChange()
    }

    static func url(from text: String) -> URL? {
        if text.contains("://") { return URL(string: text) }
        let local = text.hasPrefix("localhost") || text.hasPrefix("127.") || text.first?.isNumber == true
        return URL(string: (local ? "http://" : "https://") + text)
    }

    /// The same, only when it is an http or https address: the one test of which addresses a page of another machine's tab may open.
    static func httpURL(from text: String) -> URL? {
        guard let url = url(from: text.trimmingCharacters(in: .whitespaces)), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    func reload() {
        // A file of another machine is read again.
        if let viewer = fileViewer, viewer.remote != nil { return viewer.load() }
        if appExited, isWeb { return restartApp() }
        guard let chromiumPage else { return }
        // The host's page is reloaded there; a viewer page that never loaded is asked for again below.
        if showsShared, !loadFailed { return sharedCommand("reload") }
        if showsShared, let share = record.share.flatMap(URL.init(string:)) {
            retry?.cancel()
            return tryAgain(at: share)
        }
        // Under a card the page never loaded, so it is asked for again by address.
        if loadFailed, let url = record.url.flatMap(URL.init(string:)) {
            retry?.cancel()
            return tryAgain(at: url)
        }
        // A pane with no page (Chromium can't run, or is off) asks the engine again, and says why not when nothing has changed.
        chromiumPage.reload()
    }

    /// A page that loads through the port proxy of this pane's host: the host's own name, whatever its listing says now.
    private func isHostProxy(_ url: URL) -> Bool {
        guard let host = record.host, let peer = PeerManager.shared.peers.first(where: { $0.id == host }) else { return false }
        TailnetNodes.shared.refreshIfStale()
        return PeerProxyAddress.accepts(url.absoluteString, forPeer: peer.address, in: TailnetNodes.shared.nodes)
    }

    /// What a failed load of `target` says and when it is tried again (`LoadFailure`). A load refused for a page of another machine's tab
    /// means its server, or the host's Phone page server, stopped; the host's own reason wins.
    private func failureCard(for target: URL) -> LoadFailure.Card? {
        if showsShared { return LoadFailure.card(forShared: hostName) }
        return LoadFailure.card(for: target.absoluteString, isHostProxy: isHostProxy(target), hostName: hostName, proxyNote: record.proxyNote)
    }

    private func scheduleRetry(of target: URL, after seconds: TimeInterval?) {
        guard let seconds else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // A page the site closed is not made again by a retry; the pane closing cancels it (`endNow`).
            guard let page = self.chromiumPage, page.isOpen else { return }
            self.tryAgain(at: target)
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Loads an address again: a retry, an address the host lists again, a server run again. Not the user's typing (`load`).
    /// The engine call waits for the pump under way to return (ADR 0048).
    private func tryAgain(at url: URL) {
        guard let page = chromiumPage else { return }
        _ = loadWatch.handle(.requested, target: url.absoluteString)
        ChromiumPump.shared.afterPump { [weak page] in page?.load(url.absoluteString) }
    }

    // MARK: Chromium's card (`LoadFailure.Watch`, ADR 0048)

    /// What the engine's events say of the page's load. A card only for a local address or a host's proxy, over Chromium's own error page; any other address
    /// keeps the engine's page, which says why.
    private func chromiumEvent(_ event: LoadFailure.Event) {
        guard let page = chromiumPage, let address = showsShared ? record.share : record.url else { return }
        switch loadWatch.handle(event, target: address) {
        case .none:
            break
        case .dismiss:
            // An error the server answers with is a response too: a shared page's card goes only once the viewer is seen (`askShared`).
            if !showsShared { dismissFailure() }
        case .showCard:
            guard let target = URL(string: address), let card = failureCard(for: target) else { return dismissFailure() }
            loadFailed = true
            page.showCard(card.message)
            retry?.cancel()
            scheduleRetry(of: target, after: card.retryAfter)
        }
    }

    private func dismissFailure() {
        loadFailed = false
        loadWatch.reset()
        retry?.cancel()
        chromiumPage?.hideCard()
    }

    func setFontSize(_ size: Double) {
        view.font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        fileViewer?.setFontSize(size)
        frozenContainer?.needsLayout = true
    }

    /// Closes the pane the way a terminal window does: SIGHUP, which interactive shells
    /// honour (they ignore the SIGTERM SwiftTerm's terminate() sends, which left the pane
    /// open with its input already closed). SIGKILL if it's still there a second later.
    func end() {
        if !endsWithTab, let reason = closeGate() {
            closedByHand = false
            return showRefusal(reason)
        }
        if isShell, isOnPeer, away == nil, !finished, !endsWithTab, !endConfirmed {
            askingEnd = true
            return onNeedsConfirmation()
        }
        // The card on a session's host is the one pane that session has: closing it would leave
        // the session running with nothing owning it. So it asks first, on the card.
        if clientEnded, !isOnPeer, case .controlled = away, !finished {
            confirmingEnd = true
            onNeedsConfirmation()
            return
        }
        // A restored pane with no client yet (never shown, or still asking zmx) may hold a session
        // a peer controls, which is the card in waiting: it doesn't know until zmx says.
        if runsInZmx, !isOnPeer, resuming, Zmx.isAvailable, !clientEnded, view.process.shellPid <= 0, !finished {
            return endAfterAskingZmx()
        }
        endNow()
    }

    /// Looks at who controls the session, off the main actor. A listed peer in control makes this
    /// the card, which then asks; otherwise the pane ends as any pane does.
    private func endAfterAskingZmx() {
        guard !checkingBeforeEnd else { return }
        checkingBeforeEnd = true
        let id = record.id
        Task { [weak self] in
            let presence = await Task.detached { Zmx.status(of: id) }.value
            guard let self else { return }
            self.checkingBeforeEnd = false
            guard !self.finished else { return }
            if presence.running, let control = presence.control, !Zmx.sameID(control, PeerIdentity.id) {
                if self.clientEnded, !self.isOnPeer, case .controlled = self.away {
                    // The card showed while zmx was being asked, so nothing is left to ask on later.
                    self.confirmingEnd = true
                    self.onNeedsConfirmation()
                } else {
                    self.askAfterCard = true
                    self.start()   // shows the card (a pane already starting does it by itself), then markAway asks
                }
            } else {
                self.endNow()
            }
        }
    }

    private func endNow() {
        endedByUser = true
        endSessionOnHost()
        // No client to close. A card on a peer is this Mac's view only; with the check of an exited
        // client pending, the session is this pane's to end, as for any pane in control.
        if clientEnded { return conclude(nil, killSession: away == nil) }
        guard started, !isWeb, !isFile else {
            retry?.cancel()
            // The app's zmx client; finish() kills its session.
            if isApp { view.terminate() }
            return finish(nil)
        }
        let pid = view.process.shellPid
        if pid > 0 { kill(pid, SIGHUP) }
        view.terminate()
        // Not by the pane, which is gone by then. `waitpid` says whether it is still our running child, so no other process can be hit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            var status: Int32 = 0
            if pid > 0, waitpid(pid, &status, WNOHANG) == 0 {
                kill(pid, SIGKILL)
                DispatchQueue.global(qos: .utility).async { var status: Int32 = 0; waitpid(pid, &status, 0) }
            }
            // A restart under way held the close back.
            if let self, !self.finished { self.finish(0) }
        }
        // The pane goes now, not once its client's exit is noticed: until then it kept the keyboard, what was typed went nowhere and the next ⌘W
        // found it again. A close by hand reports no failure, whatever the client makes of the hangup.
        finish(0)
    }

    /// The host closed this pane (its tab's listing no longer has it): the view closes without telling the host anything.
    func hostRemoved() {
        endsWithTab = true
        endSession()
    }

    /// A terminal of another machine's tab moved to `folder` there. Returns whether the record changed.
    func updateHostFolder(_ folder: String) -> Bool {
        guard isOnPeer, !folder.isEmpty, record.directory != folder else { return false }
        record.directory = folder
        return true
    }

    /// The pane closes with its whole tab, whose host the model tells once (`ClaudeTab.onEnding`), so it sends no `end` of its own.
    var endsWithTab = false
    /// Why closing this pane alone is refused (set by the model): another machine's tab changes only for the machine in control of it.
    var closeGate: () -> String? = { nil }
    /// Set by the model for a pane of another machine's tab: a change to the tab is on its way to the host, and the returned closure says it
    /// arrived. And the tab's id, which the host needs to tell ⌘W from the phone's end of one session.
    var layoutChange: () -> () -> Void = { {} }
    var hostTab: () -> UUID? = { nil }
    /// ⌘W on a terminal of another machine's tab asks first: it ends that terminal there. A Claude pane's conversation stays in the tab's history.
    @Published private(set) var askingEnd = false
    private var endConfirmed = false

    /// The person at this keyboard closed the pane: ⌘W, a ×, Done, the card's End session. Not another session, Mac or automation, nor the shell's own
    /// exit; `endedByUser` is true for those askers too.
    var closedByHand = false
    func endByHand() {
        closedByHand = true
        end()
    }

    func endTerminal() {
        closedByHand = true
        askingEnd = false
        endConfirmed = true
        end()
    }

    func keepTerminal() {
        askingEnd = false
        closedByHand = false
    }

    /// Closing a pane in control of a session on a peer tells its host, naming the tab: the host ends the pane as closing it there would, or
    /// the tab if it is the last (`hostEnd`). A card sends nothing; a pane with no client running asks the host first.
    private func endSessionOnHost() {
        guard let host = record.host, runsInZmx, !finished, away == nil, !endsWithTab else { return }
        let id = record.id, unknown = clientEnded || view.process.shellPid <= 0, tab = hostTab()
        let left = record, onReleased = onReleased
        let arrived = layoutChange()
        Task {
            if await PeerManager.shared.end(session: id, on: host, onlyIfControlled: unknown, tab: tab) { onReleased(left) }
            arrived()
        }
    }

    /// Ends the session here, with no question: the Mac in control closed its pane, or the user
    /// answered the card's.
    func endSession() {
        confirmingEnd = false
        endedByUser = true
        if clientEnded || !started { return conclude(nil, killSession: true) }
        end()
    }

    /// Ends the pane for another Mac's or device's Done (ADR 0045) with no question. A restored pane still attaching, with a peer in control, would
    /// otherwise go down `endAfterAskingZmx` and ask on its card after the host had reported success.
    func endForPeer() {
        confirmingEnd = false
        endedByUser = true
        if clientEnded || !started || (runsInZmx && !isOnPeer && resuming && view.process.shellPid <= 0) { return conclude(nil, killSession: true) }
        end()
    }

    /// "No" on the card's question.
    func keepSession() {
        confirmingEnd = false
        kept()
    }

    /// A close didn't happen, answered No or overtaken (the other Mac let go, the pane taken over): a later end of this session isn't the user's close.
    private func kept() {
        closedByHand = false
        onKept()
    }

    /// The window of the tab this pane is in.
    private var hostingWindow: NSWindow? {
        guard let model = PeerManager.shared.model, let tab = model.tabs.first(where: { $0.contains(self) }) else { return nil }
        return model.surface(of: tab).window
    }

    /// A text field in this pane's window is being typed in: a tab's name, an address, a page's prompt. The focus that follows a pane going, or a
    /// view being rebuilt, is nobody's wish and leaves it alone: taken from a tab's name it ends the rename and puts the rest of the name into a
    /// shell. A field that goes with `closed` doesn't count.
    func keyboardIsInAField(after closed: ClaudeSession? = nil) -> Bool {
        let window = content.window ?? frozenContainer?.window ?? closed?.content.window
        guard let field = window?.firstResponder as? NSTextView, field.isFieldEditor else { return false }
        return !(closed?.holds(field) ?? false)
    }

    /// The window this pane shows in, as its terminal, page or file, or as a card, whose terminal is in none.
    var shownWindow: NSWindow? { content.window ?? frozenContainer?.window }

    /// `view` is this pane's: in its content, in its address field, or in the frozen screen of its card, which holds a card's keyboard and drops
    /// what is typed.
    func holds(_ view: NSView) -> Bool {
        view.isDescendant(of: content) || addressField.map { view.isDescendant(of: $0) } == true
            || frozenContainer.map { view.isDescendant(of: $0) } == true
    }

    /// `focus` for a pane taking over from `closed` while keys are on their way, and only where the keyboard is `closed`'s to hand on: its window is
    /// the key one, and it or nothing holds the keyboard there. Anywhere else keys are going somewhere (the launcher or the board, another window, a
    /// field or a dialog) and telling the text input system would bring them here. A view not on screen yet (another tab's, or behind a maximized
    /// pane) is laid out now, to hold the keyboard before the next key; left to itself the text input system hands the first character typed next
    /// to the view that had the keyboard.
    func takeKeyboard(from closed: ClaudeSession, in window: NSWindow?) {
        guard let window, window.isKeyWindow,
              window.firstResponder === window || (window.firstResponder as? NSView).map(closed.holds) == true else { return }
        if content.window == nil { window.contentView?.layoutSubtreeIfNeeded() }
        focus()
        if let holder = window.firstResponder as? NSView, holds(holder) { holder.inputContext?.activate() }
    }

    func focus() {
        // An open bar takes the keyboard, unless the page had it since: then it goes back to the page, below. A page reloaded or dead since
        // still counts: what is typed for a page never lands in the address.
        if editingAddress, !pageHadKeysLast, away == nil { return makeAddressField().takeKeys() }
        // A pane showing a card has no terminal to focus. Focus goes to the frozen screen's
        // container, which drops every key but ↩ (Take over), and otherwise to nobody: a neighbour
        // pane's live Claude must not get what is typed here.
        if away != nil {
            // With no container yet (the card's view is not built), the window of the tab the pane is in: a tab window's keys must not stay with a neighbour.
            let window = frozenContainer?.window ?? hostingWindow
            window?.makeFirstResponder(frozenContainer)
            return
        }
        if let chromiumPage { return chromiumPage.focusPage() }
        content.window?.makeFirstResponder(fileViewer?.focusTarget ?? content)
    }

    /// A mouse-down in this pane has been seen and is not yet delivered. A terminal or file pane is focused on the next turn, as `focus()` does.
    /// A page is different: its own mouse-down takes the keyboard, and Chromium blurs and refocuses the page for any `focus()` that arrives after it,
    /// so a page that already holds the keys is left alone and one that doesn't is given them now, before the mouse-down reaches it (where-it-breaks, Focus and keys).
    func focusForClick() {
        guard away == nil, let page = chromiumPage, page.cardText == nil else {
            return DispatchQueue.main.async { [weak self] in self?.focus() }
        }
        // A click on a page under an open address bar takes the keyboard for the page itself; `focus()` would put it in the bar.
        if !page.pageHoldsKeys, !editingAddress { focus() }
    }

    /// ⌘V. SwiftTerm only pastes text, so for a clipboard image send Ctrl+V (0x16):
    /// Claude Code's image-paste key, which makes it read the clipboard itself.
    /// On a peer that clipboard is the host's, so the image goes there instead (`pasteOnHost`).
    func paste() {
        let board = NSPasteboard.general
        if board.string(forType: .string) == nil,
           board.canReadObject(forClasses: [NSImage.self], options: nil) {
            if let host = record.host { pasteOnHost(board, host: host) } else { view.send(data: [0x16]) }
        } else {
            view.paste(self)
        }
    }

    /// The clipboard image written to a file on the host (`~/.varnick/paste`, a week's kept) and its path pasted, which Claude Code
    /// attaches as an image, as cmux does for a terminal running ssh.
    private func pasteOnHost(_ board: NSPasteboard, host: String) {
        // `record.host` is the peer's id; ssh needs its address.
        guard let address = PeerManager.shared.peers.first(where: { $0.id == host })?.address else {
            return showRefusal("Couldn't paste: \(hostName ?? host) isn't paired with this Mac")
        }
        guard let png = board.data(forType: .png) ?? NSImage(pasteboard: board)?.tiffRepresentation
            .flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) else {
            return showRefusal("Couldn't paste: the image on the clipboard couldn't be read")
        }
        let command = #"umask 077; d="$HOME/.varnick/paste"; mkdir -p "$d" && find "$d" -name '*.png' -mtime +7 -exec rm -f {} + ; "#
            + #"f="$d/\#(UUID().uuidString).png"; cat >"$f" && printf '%s' "$f""#
        Task { [weak self] in
            let result = await SSHRunner.send(png, address: address, command: command)
            guard let self, !self.finished else { return }
            let path = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard result.status == 0, path.hasPrefix("/") else {
                let why = result.timedOut ? "the host didn't answer" : result.error.trimmingCharacters(in: .whitespacesAndNewlines)
                return self.showRefusal("Couldn't paste the image on \(self.hostName ?? host): " + (why.isEmpty ? "the copy failed" : why))
            }
            if self.view.getTerminal().bracketedPasteMode {
                self.view.send(txt: "\u{1b}[200~" + path + "\u{1b}[201~")
            } else {
                self.view.send(txt: path)
            }
        }
    }

    // MARK: LocalProcessTerminalViewDelegate

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor in self.finish(exitCode) }
    }
    /// `VARNICK_LOG_RESIZE=1` logs the size a client starts with and each change after, which is every size its pty gets.
    private nonisolated static let logsResize = ProcessInfo.processInfo.environment["VARNICK_LOG_RESIZE"] == "1"
    private nonisolated static func logResize(_ line: String) { NSLog("Varnick: [resize] \(line)") }
    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {
        guard Self.logsResize else { return }
        let points = Thread.isMainThread ? MainActor.assumeIsolated { source.frame.size } : .zero
        Self.logResize("\(id) \(newCols)x\(newRows) cells, view \(points)")
    }
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        Task { @MainActor in
            let before = self.label
            self.title = title.trimmingCharacters(in: .whitespaces)
            if self.label != before { self.onLabelChange() }
        }
    }
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        // OSC 7 (file://host/path), sent by shells set up for it: restore shells there.
        guard let directory, let path = URL(string: directory)?.path, !path.isEmpty else { return }
        Task { @MainActor in
            guard self.isShell, self.record.directory != path else { return }
            self.record.directory = path
            self.onLabelChange()
        }
    }
}

/// Hosts the session's long-lived terminal view in SwiftUI without recreating it.
/// The terminal sits in a per-host container. When a split opens or closes, the tree
/// is rebuilt and old and new hosts briefly coexist: the newest container claims the
/// view, and an old host's late update must not take it back (its container is about
/// to be removed, which left the pane blank). If the claimant is discarded before it
/// reaches a window, the container that does reach one takes the view over.
struct TerminalHost: NSViewRepresentable {
    let session: ClaudeSession
    /// Takes keyboard focus when shown (only the tab's focused pane does).
    let focused: Bool

    func makeNSView(context: Context) -> HostContainer {
        let container = HostContainer(session: session)
        // A pane that already had a view is being shown again where it was (a split collapsed), not asked for.
        let rebuilt = session.container != nil
        session.container = container
        container.adopt()
        // After the update: start() can wait on zmx, and nothing may spin the run loop or publish
        // from inside a view update. Before the focus below, so the pane starts first.
        DispatchQueue.main.async { session.start() }
        if focused { DispatchQueue.main.async { if !rebuilt || !session.keyboardIsInAField() { session.focus() } } }
        return container
    }

    func updateNSView(_ container: HostContainer, context: Context) { container.adopt() }

    static func dismantleNSView(_ container: HostContainer, coordinator: ()) {
        guard let session = container.session, session.container === container else { return }
        session.container = nil
    }
}

/// What `TerminalHost` shows: holds the session's content while it is the session's claimant, and sizes it a turn late (where-it-breaks, Sessions and tabs).
final class HostContainer: NSView {
    weak var session: ClaudeSession?
    private var fitQueued = false
    private weak var owesKeyboard: NSView?

    init(session: ClaudeSession) {
        self.session = session
        super.init(frame: .zero)
        clipsToBounds = true       // the content may sit at its old size for a turn
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Puts the session's content in this container, if this is the container that claimed it.
    /// An on-screen container takes an unclaimed session (its claimant was discarded).
    func adopt() {
        guard let session else { return }
        if session.container == nil, window != nil { session.container = self }
        guard session.container === self else { return }
        let view = session.content
        guard view.superview !== self else { return }
        // Leaving its old container takes the keyboard from it, and what is typed before the pane is focused again would reach nobody.
        if let held = view.window?.firstResponder as? NSView, held.isDescendant(of: view) { owesKeyboard = held }
        view.removeFromSuperview()
        view.autoresizingMask = []
        if hasSize { view.frame = bounds }
        addSubview(view)
        returnKeyboard()
    }

    /// Gives the keyboard back to what `adopt` took it from, once in the window, unless something else has it by then.
    private func returnKeyboard() {
        guard let window, let held = owesKeyboard, held.window === window else { return }
        owesKeyboard = nil
        if window.firstResponder === window { window.makeFirstResponder(held) }
    }

    private var hasSize: Bool { bounds.width > 0 && bounds.height > 0 }

    func fitNow() {
        guard window != nil, hasSize, let view = session?.content, view.superview === self, view.frame != bounds else { return }
        view.frame = bounds
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // A window drag fits at once so it doesn't lag.
        if inLiveResize { return fitNow() }
        queueFit()
    }

    /// One queued fit serves every size change before it runs, and reads the size it runs with.
    private func queueFit() {
        guard !fitQueued else { return }
        fitQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.fitQueued = false
            self?.fitNow()
        }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        fitNow()
    }

    /// SwiftUI can build a second host for the same pane while the first is on screen, then
    /// discard it, leaving the claim with a container that never gets a window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { queueFit() }      // a fit queued while out of a window did nothing
        returnKeyboard()
        guard window != nil, let session, session.container !== self, session.container?.window == nil else { return }
        session.container = self
        adopt()
    }
}

struct ClaudePane: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var tab: ClaudeTab
    /// The tab window this pane is in: its strip.
    @ObservedObject var surface: TabSurface
    @ObservedObject private var strip: TabStrip
    @ObservedObject private var hiddenList: StripList
    @State private var chipX: CGFloat = 0
    @State private var paneWidth: CGFloat = 0

    /// The pane's own space, for the hidden tabs' list to sit under its chip.
    static let space = "claudePane"
    /// The widest the Space word gets.
    static let spaceWordMaxWidth: CGFloat = 120

    init(model: LauncherModel, tab: ClaudeTab, surface: TabSurface) {
        self.model = model
        self.tab = tab
        _surface = ObservedObject(wrappedValue: surface)
        strip = surface.strip
        hiddenList = surface.strip.hiddenList
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                // The strip fills what the pills and the close button leave, and reports only its width; the header's empty part drags the window.
                TabStripView(model: model, strip: strip, tab: tab, chipX: $chipX)
                MaximizedChip(tab: tab)
                // The focused pane's pills, as in its row in the session list (`LauncherModel.pills`). With no
                // detail line to fall back on, the folder and an unpaired Mac's name stand in for a missing pill.
                let pills = model.pills(for: tab.focused.record)
                ForEach([pills.host ?? tab.focused.hostName.map { LauncherModel.peerPrefix + $0 },
                         pills.project ?? "#" + tab.focused.record.folderName,
                         pills.agent].compactMap { $0 }, id: \.self) { WordBadge(text: $0).layoutPriority(1) }
                // The window's Space, last, a label only (`Spaces.stripWord`; ADR 0058's amendment of 2026-12-10).
                if let word = Spaces.stripWord(of: surface.space, among: model.spaces) {
                    WordBadge(text: word, tint: Theme.spaceTint).lineLimit(1).truncationMode(.tail).frame(maxWidth: Self.spaceWordMaxWidth).fixedSize(horizontal: true, vertical: false).layoutPriority(1)
                }
                WindowCloseButton(model: model, surface: surface).layoutPriority(1)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 10)
            .frame(height: strip.headerHeight)
            .background(WindowDragArea())
            Theme.hairline.frame(height: 1)
            if let problem = model.saveProblem { UnsavedBar(reason: problem) }
            HStack(spacing: 0) {
                PaneArea(tab: tab)
                    .id(tab.viewID)   // swap the whole tree when switching tabs
                    .padding(.leading, 2)
                    .background(Color(nsColor: NSColor(white: 0.1, alpha: 1)))
                    .overlay {
                        // The pickers are the key window's: only the surface they were asked in shows one (`LauncherModel.pickerSurface`).
                        if model.pickerSurface === surface {
                            if let axis = model.pendingSplit { SplitPicker(model: model, axis: axis) }
                            if let move = model.pendingMove { MovePickerView(model: model, picker: move) }
                        }
                    }
                if tab.showsFiles {
                    Theme.hairline.frame(width: 1)
                    FileTreeView(tree: tab.files, root: tab.focused.record.directory, selected: tab.focused.record.file,
                                 remote: tab.host.map { RemoteTree(host: $0, tab: tab.id) }) { model.openFile($0) }
                        .id(tab.viewID)   // per tab, so switching tabs shows and stops each tab's own tree
                }
            }
        }
        // The strip's tabs and the focus ring are drawn in the accent while this window has the keyboard, in grey otherwise.
        .environment(\.surfaceHasKeyboard, surface.hasKeyboard)
        .coordinateSpace(name: Self.space)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            paneWidth = $0
            surface.paneWidth = $0
        }
        .overlay(alignment: .topLeading) {
            // A click outside it closes it (`TabStrip.mouseDown`, from the mouse monitor), so the click reaches what it landed on.
            if hiddenList.isOpen {
                HiddenTabsList(model: model, strip: strip, list: hiddenList)
                    .offset(x: max(min(chipX, paneWidth - HiddenTabsList.width - 8), 8), y: strip.headerHeight - 4)
            }
        }
    }
}

/// KeyHint for an action's current shortcut; hidden when it has none.
struct ShortcutHint: View {
    let label: String
    let action: ShortcutAction
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        if let combo = settings.combo(action) { KeyHint(label: label, keys: combo.tokens) }
    }
}

/// Watches the tab so the label follows its focused pane.
struct HeaderTab: View {
    @ObservedObject var tab: ClaudeTab
    let active: Bool
    let renaming: Bool
    /// The width the strip gave it (`TabFit`).
    let width: CGFloat
    let onTap: () -> Void
    /// nil cancels; "" clears the custom name.
    let onRename: (String?) -> Void

    var body: some View {
        if renaming {
            RenameField(initial: tab.name ?? tab.focused.label, onDone: onRename)
        } else {
            SessionTab(session: tab.focused, name: tab.name, panes: tab.sessions.count, active: active, width: width,
                       onTap: onTap, onClose: { tab.close() })
        }
    }
}

/// Inline tab name editor (⌘⇧R): ↩ saves, esc cancels, empty goes back to the automatic name.
struct RenameField: View {
    let initial: String
    let onDone: (String?) -> Void
    @State private var text = ""
    @State private var hadFocus = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Tab name", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .focused($focused)
            .onSubmit { onDone(text) }
            .onKeyPress(.escape) { onDone(nil); return .handled }
            // Clicking elsewhere cancels; ignore the unfocused state before focus first lands.
            .onChange(of: focused) { _, now in
                if now { hadFocus = true } else if hadFocus { onDone(nil) }
            }
            .padding(.horizontal, 9)
            .frame(width: TabMetrics.renameWidth, height: 24)
            .background(Theme.selection, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1))
            .onAppear {
                text = initial
                // After the terminal gives up first responder.
                DispatchQueue.main.async { focused = true }
            }
    }
}

struct SessionTab: View {
    @ObservedObject var session: ClaudeSession
    /// Custom tab name (⌘⇧R), shown instead of the session's own title.
    var name: String? = nil
    let panes: Int
    let active: Bool
    /// The whole tab's width, from the strip: the title takes what the rest leaves and is cut short when it is more.
    let width: CGFloat
    let onTap: () -> Void
    let onClose: () -> Void
    @State private var hovering = false
    /// While the window has the keyboard the selected tab is the accent's (a tint and an edge, where it was a faint grey fill); in the others it is the grey fill, and every tab's text is a step quieter.
    @Environment(\.surfaceHasKeyboard) private var keyed

    var body: some View {
        HStack(spacing: 2) {
            Button(action: onTap) { label }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Always laid out, so tabs don't shift when it appears.
            CloseButton(help: panes > 1 ? "Close tab (\(panes) panes)" : "Close tab", action: onClose)
                .opacity(active || hovering ? 1 : 0)
                .allowsHitTesting(active || hovering)
        }
        .padding(.trailing, 4)
        .frame(width: width, height: 24)
        .background(active ? (keyed ? Color.accentColor.opacity(0.18) : Theme.selection) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            if active, keyed { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1) }
        }
        .foregroundStyle(active ? (keyed ? .primary : .secondary) : (keyed ? .secondary : .tertiary))
        .onHover { hovering = $0 }
    }

    private var label: some View {
            HStack(spacing: 6) {
                Image(systemName: panes > 1 ? "rectangle.split.2x1" : Theme.sourceSymbol(session.kind))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.sourceColor(session.kind).opacity(active ? (keyed ? 1 : 0.6) : (keyed ? 0.6 : 0.4)))
                    .frame(width: TabMetrics.iconWidth)
                Text(name ?? session.label)
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if panes > 1 {
                    Text("\(panes)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 9)
            .frame(height: 24)
            .contentShape(Rectangle())
    }
}
