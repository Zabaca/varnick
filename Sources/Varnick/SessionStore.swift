import Foundation
import VarnickPeer

/// A Claude Code conversation Varnick started. Varnick picks the session id
/// (`claude --session-id`), and follows the pane to a new one after /clear or /resume,
/// so it can always `claude --resume` the conversation the pane was last on.
struct SessionRecord: Codable, Identifiable, Equatable {
    let id: UUID
    var prompt: String
    var title: String
    /// Where it started; a shell pane follows its cwd (if the shell reports it).
    var directory: String
    let startedAt: Date
    var lastUsed: Date
    /// Plain shell instead of Claude (⌘⇧T). Optional so older saved records still load.
    var shell: Bool?

    /// Web pane: the page it shows ("" = not chosen yet). nil for terminals.
    var url: String?

    /// Web pane of another machine's tab: where its host shares the page (ADR 0064), or why it can't, from the host's listing; and whether this Mac shows its
    /// own copy instead, which the user asked. Never sent to a peer. Optional so older saved records still load.
    var share: String?
    var shareNote: String?
    var ownCopy: Bool?

    /// Web pane: how far the page is zoomed, in percent (`PageZoom`); nil is 100. Kept with the pane, not the site, so it comes back after a restart. Never sent to a peer
    /// (`MacPeerHost` lists a pane field by field). Optional so older saved records still load, and an older build ignores it.
    var zoom: Int?

    /// File pane (opened from the file tree, ⌘⇧F): the file it shows. `directory` is the
    /// tree's folder.
    var file: String?

    /// Live transcript pane (`!transcript`): follows today's listening transcript. Not Claude
    /// Code's conversation transcript.
    var liveTranscript: Bool?

    /// Retired: builds before 2026-11-13 marked a pane the split picker's Chromium tile made. Still decoded, so no saved tab fails to load, and
    /// means nothing now: every page is Chromium's (since WebKit's page path went, ADR 0048), and `ClaudeSession` clears the mark, so it is never saved again.
    var chromium: Bool?

    /// Custom app pane: the app's folder name. It is a web pane too (`url` is the app's server).
    var app: String?

    /// App pane: the port its server listens on. Kept apart from `url`, which follows whatever
    /// the user navigates to; a restored pane reruns its app on this port.
    var appPort: Int?

    /// App pane: the pane that was focused when the app was picked, handed to the app as
    /// `VARNICK_SPLIT_FROM`.
    var splitFrom: UUID?

    /// Claude Code agent it runs as (`claude --agent`), passed again on resume.
    var agent: String?

    /// Claude Code's conversation, once /clear or /resume in the pane has moved it off `id`.
    var conversation: String?

    /// The peer that runs this session, when it isn't this Mac. The pane here is an ssh client to
    /// that Mac's zmx. Optional so older saved records still load (nil is this Mac).
    var host: String?

    /// What the host said of the title it listed for this pane (`PeerPane.titleIsPrompt`): true when it is the session's first prompt. Optional: nil (a record from before, or from an
    /// older host) counts as the prompt where a title could reach a lock screen (`NoticeBanner.bannerTitle`).
    var hostTitleIsPrompt: Bool?

    /// Whether `title` is one that is never the prompt: Claude Code's own title, a /rename name or one Varnick wrote, as `ClaudeSession.snapshot` knew it when it saved the record.
    /// Optional: nil (a record made from a tab's history or a search row, or saved by an older build) means unknown, which with no prompt to compare counts as maybe the prompt
    /// where a title could reach a lock screen (`NoticeBanner.titleMayBePrompt`).
    var titleIsOwn: Bool?

    /// The peer that asked this Mac to start the session, written when the host creates it. It survives
    /// zmx losing the session (a reboot), so a session the host starts again is labelled with its
    /// real origin; the zmx label (`varnick-origin`) is what `end` reads. Nil: this Mac started it.
    /// Optional so older saved records still load.
    var origin: String?

    /// Started with `--dangerously-skip-permissions` whatever this Mac's setting says: a session
    /// a peer asked for follows the peer's. Nil follows the setting.
    var skipPermissions: Bool?

    /// Started with `--permission-mode dontAsk` (an automation's Allowed tools only): anything not allowed is refused with no dialog. Passed
    /// again on resume, with `allowedTools`, which are added to the session's settings beside `notify`'s. Optional so older saved records load.
    var dontAsk: Bool?
    var allowedTools: [String]?

    /// The automation this session is a run of (option 01 of `prompts-cant-run-on-a-schedule`), for the whole life of the record: a run's MCP
    /// server lists `notify` alone, whatever Screen access says, at every start of it. Optional so older records load, and an older
    /// build ignores it.
    var automation: UUID?

    /// A run nobody has opened: its tab is kept out of the strip, the session list, the board, Recent and search until the user opens it, from the
    /// board's Runs tab or a notice. Cleared when the tab is shown, or taken over (`ClaudeTab.isHiddenRun`).
    var runUnopened: Bool?

    /// A run that raises no Done while unopened (option 01 of `automation-runs-crowd-the-menu`): set at its start from the automation's "Tell me when a
    /// run is done" and whether it was Run now (`Automation.quietsDone`), or for a headless host's run from its tab's mark, and kept for the record's life.
    /// Optional so older records load; nil, every pane but such a run, tells as before.
    var quietDone: Bool?
    /// Its Done is quiet now: only while nobody has opened it, so an opened run raises Done like any session.
    var quietsDone: Bool { quietDone == true && runUnopened == true }

    /// The host's voice session (option 09 of `listening-never-answers`), for the whole life of the record: the one Claude session in Home that
    /// answers spoken requests. Unlike a run it has a pane's full MCP set (and the search tool), and it is started with permissions skipped, which
    /// the record's `skipPermissions` carries. Its tab is hidden while `runUnopened`, as a run's is. Optional so older records load, and an older
    /// build reads it as an ordinary pane.
    var voice: Bool?
    var isVoice: Bool { voice == true }
    /// The voice session while its tab is hidden; opening or taking it over clears `runUnopened` (`markRunOpened`).
    var isUnopenedVoice: Bool { isVoice && runUnopened == true }

    /// The pane whose session opened this one with `pane_open` (a pane of the same tab) or `tab_open` (a pane of another, which `tab_done` ends with the
    /// tab); it may close it, or mark the tab Done, until the user takes the pane, which clears this. A Take over by another Mac or the phone and a
    /// reopen of the closed tab clear a `tab_open` mark too (`LauncherModel.paneTakenOver`, `PaneLayout.droppingForeignMarks`).
    /// Optional so older records load.
    var openedBy: UUID?

    /// The session that opened this one with `tab_open` (option 04 of `sessions-cant-start-sessions-in-other-projects`), as it was at the open. Every
    /// start of the pane appends its paragraph to the system prompt until the pane moves to another conversation, which clears this
    /// (`ClaudeSession.checkConversation`). Optional so older records load; an older build ignores it and starts the pane without the paragraph.
    var opener: OpenerNote?

    /// One of the two throwaway sessions of the Messages between sessions checklist's test (option 01 of `sessions-cant-reach-each-other-reliably`): a
    /// hidden Claude pane in Home, started with the channel and `send`, that `MessagesSetup` ends when the test is over. Its tab is hidden while
    /// `runUnopened`, as a run's is. Optional so older records load; an older build reads it as an ordinary pane.
    var messageCheck: Bool?

    /// Whether claude was last started skipping permissions (set by every real start, not an attach): `pane_open` gives a helper Skip only if its
    /// caller's is true. Optional so older records load; nil counts as no.
    var skippedAtStart: Bool?

    /// A run of an automation: its MCP server lists `notify` alone, whatever the switches say.
    var isRun: Bool { automation != nil }

    /// Only read by the migration of a file saved before marks were the tab's (ADR 0032): the mark of a Completed copy, or of a Claude
    /// pane here that another Mac marked. `SessionStore.State` turns it into a tab's mark and never writes it again. Optional so older files load.
    var completedAt: Date?

    /// Only read by the same migration: a Completed copy of another Mac's session whose host holds the mark too. Optional so older files load.
    var hostHoldsDone: Bool?

    /// The tab a session of the old Recent key ended in. Recent holds tabs now, so this is written only in that key's flattened copy
    /// (`State.flatRecent`), which an older build still lists, and read by `State.recentList`. Optional so older files load.
    var tab: UUID?

    /// A web or app pane of another machine's tab (`host`): the address the host's port proxy serves it at, from the host's listing, and why
    /// it has none while that is so (ADR 0035). Optional so older saved records still load.
    var proxy: String?
    var proxyNote: String?

    /// The /rename name of one conversation, kept with the pane. Optional so older saved records still load; a file saved
    /// when Varnick generated titles holds more keys in it (`title`, `failed`), which decoding ignores.
    var titleRecord: TitleRecord?

    /// The title record, when it is for the conversation the pane is on.
    var currentTitleRecord: TitleRecord? { titleRecord.flatMap { $0.conversation == conversationID ? $0 : nil } }

    /// Worth listing once ended: its transcript is here, or on the paired Mac it ran on.
    var resumable: Bool { host != nil || transcriptExists }

    /// What a row or card of the session lists calls it.
    var listTitle: String { title.isEmpty ? "Untitled session" : title }

    /// What `claude --resume` takes: the pane's current conversation.
    var conversationID: String { conversation ?? id.uuidString.lowercased() }

    /// What `conversation` becomes when Claude says it is on `reported`: nil when that is the
    /// record's own id, since `conversation` is only set once the pane has moved off it.
    func conversation(reportedAs reported: String) -> String? {
        reported == id.uuidString.lowercased() ? nil : reported
    }

    var isShell: Bool { shell == true }
    /// Last part of `directory`, shown on session rows.
    var folderName: String { (directory as NSString).lastPathComponent }
    var isWeb: Bool { url != nil }
    var isFile: Bool { file != nil }
    var isApp: Bool { app != nil }
    var isLiveTranscript: Bool { liveTranscript == true }

    /// A pane of another machine's tab that is not shown here: the Transcript, which stays on its Mac, and an app or a page at a local address
    /// that its host doesn't proxy (yet): its pane is a card that says so. Once the host lists a proxied address they load from it (ADR 0035).
    var staysOnHost: Bool {
        guard host != nil else { return false }
        if isLiveTranscript { return true }
        if proxy != nil { return false }
        if isApp { return true }
        // A listed share says the host's page is at an outside address, whatever address this pane last had.
        if ownCopy != true, share != nil { return false }
        if ownCopy != true, shareNote != nil { return true }
        return isWeb && (proxyNote != nil || PeerPane.isLocalAddress(url ?? ""))
    }

    var isClaude: Bool { !isShell && !isWeb && !isFile && !isLiveTranscript }
    /// A Claude or terminal pane: its process runs in a zmx session another machine can attach to (ADR 0034).
    var runsInZmx: Bool { isClaude || isShell }

    /// Worth bringing back after a relaunch or a reopen: a file or an app while it exists, shells, pages and the live transcript, and a Claude
    /// pane with a transcript, untouched (fresh) or controlled by another Mac. A pane of another machine's tab is on that machine.
    var restorable: Bool {
        if host != nil { return true }
        if let file { return FileManager.default.fileExists(atPath: file) }
        if let app { return CustomApp.find(app, from: directory) != nil }
        return isShell || isWeb || isLiveTranscript || isUntouched || transcriptExists || controlledByPeer
    }

    /// A Claude pane nothing was ever sent in: no prompt and no transcript. It comes back fresh, like a shell. One with a prompt and no
    /// transcript lost it (Claude deletes old ones) and never starts with that prompt again.
    var isUntouched: Bool { isClaude && prompt.isEmpty && !transcriptExists }

    /// The pane's zmx session runs, labelled for another Mac. Asks zmx, so only for a record that has no transcript yet. It blocks the main
    /// thread for one short `zmx get` each, once at launch, before any view exists.
    private var controlledByPeer: Bool {
        guard isClaude, Zmx.isAvailable else { return false }
        let status = Zmx.status(of: id)
        return status.running && status.control != nil
    }

    /// The conversation has a transcript with something in it. Claude Code writes the transcript only once the conversation has a message, and
    /// can leave an empty file for one that has none, which it can't resume: such a pane starts fresh.
    var transcriptExists: Bool { TranscriptReader.hasConversation(directory: directory, conversation: conversationID) }

    /// The name Claude Code last gave the conversation (its `ai-title` entries), for a conversation that is no longer on screen to take its
    /// terminal title from. Read off the caller's thread.
    func transcriptTitle() async -> String? {
        let directory = directory, conversation = conversationID
        return await Task.detached(priority: .userInitiated) { TranscriptReader.title(directory: directory, conversation: conversation) }.value
    }
}

/// What a pane keeps of a conversation's /rename name (`SessionRecord.titleRecord`), so the card shows it before the
/// transcript is read, and when the name is further back than the 64 KB tail the pane reads.
struct TitleRecord: Codable, Equatable {
    /// The conversation it is for; the pane's next one (after /clear or /resume) has none yet.
    var conversation: String
    var name: String?
    /// Only decoded, from a file saved when Varnick generated titles: a restored pane drops it (`ClaudeSession.init`).
    var title: String?
}

/// A tab that is not open: marked done (Completed), closed without Done (an ended card), or another machine's tab this Mac listed
/// (remembered). It holds the tab as it was, so ↩ reopens it whole (ADR 0032). Its id is the tab's, which another machine's tab keeps.
struct TabRecord: Codable, Identifiable, Equatable {
    let id: UUID
    var layout: PaneLayout
    var focused: UUID?
    var name: String?
    var showsFiles: Bool?
    /// When it was marked done, by Done or its host; nil on an ended or remembered tab.
    var completedAt: Date?
    /// On a Completed tab of another machine: its host holds the mark too. Without it the mark is this Mac's only.
    var hostHoldsDone: Bool?
    /// When it closed (an ended tab), or was last listed by its host (a remembered one).
    var lastUsed: Date
    /// On an ended tab: its Claude ended by itself with a turn unfinished, which its card says. Optional so older files load.
    var endedMidTurn: Bool?
    /// The conversations it held, newest first (`TabHistory`). Optional so older files load; another machine's tab keeps none here.
    var history: [HeldConversation]?

    init(id: UUID, layout: PaneLayout, focused: UUID? = nil, name: String? = nil, showsFiles: Bool? = nil, completedAt: Date? = nil,
         hostHoldsDone: Bool? = nil, lastUsed: Date, history: [HeldConversation]? = nil) {
        self.id = id
        self.layout = layout
        self.focused = focused
        self.name = name
        self.showsFiles = showsFiles
        self.completedAt = completedAt
        self.hostHoldsDone = hostHoldsDone
        self.lastUsed = lastUsed
        self.history = history
    }

    /// A tab saved as it was open, closed now.
    init(saved: SessionStore.SavedTab, completedAt: Date? = nil, lastUsed: Date = Date()) {
        self.init(id: saved.resolvedID, layout: saved.layout, focused: saved.focused, name: saved.name, showsFiles: saved.showsFiles,
                  completedAt: completedAt, lastUsed: lastUsed, history: saved.history)
    }

    /// Another machine's tab: the sessions it lists side by side, in this Mac's own layout.
    init(id: UUID, sessions: [SessionRecord], name: String? = nil, completedAt: Date? = nil, hostHoldsDone: Bool? = nil, lastUsed: Date) {
        self.init(id: id, layout: PaneLayout.sideBySide(sessions), focused: sessions.first?.id, name: name, completedAt: completedAt,
                  hostHoldsDone: hostHoldsDone, lastUsed: lastUsed)
    }

    /// A record of the old keys, now the one pane of a tab with the record's id; its mark moves to the tab.
    init(migrating record: SessionRecord, completedAt: Date? = nil) {
        var session = record
        session.completedAt = nil
        session.hostHoldsDone = nil
        self.init(id: record.id, layout: .leaf(session), focused: record.id, completedAt: completedAt, hostHoldsDone: record.hostHoldsDone,
                  lastUsed: record.lastUsed)
    }

    var records: [SessionRecord] { layout.records }
    var claudeRecords: [SessionRecord] { records.filter(\.isClaude) }

    /// The machine its panes run on; nil is this Mac. A tab is one machine's (`SavedTab.splitByMachine`).
    var host: String? { records.lazy.compactMap(\.host).first }

    /// Worth listing: a Claude session of it can be resumed, or an untouched one is beside another pane and reopens fresh in its place.
    var resumable: Bool { claudeRecords.contains(where: \.resumable) || (records.count > 1 && claudeRecords.contains(where: \.isUntouched)) }

    /// A group of sessions the old Recent listed as ended in one tab: they never ran together, so the newest is the one pane and the
    /// rest are the tab's history, newest first.
    init?(migrating group: [SessionRecord], id: UUID) {
        let newest = group.sorted { $0.lastUsed > $1.lastUsed }
        guard var pane = newest.first else { return nil }
        pane.tab = nil
        var history: [HeldConversation] = []
        for record in newest.reversed() {
            history = TabHistory.holding(history, record.conversationID, title: record.title, folder: record.directory) ?? history
        }
        self.init(id: id, layout: .leaf(pane), focused: pane.id, lastUsed: pane.lastUsed, history: history)
    }

    /// Whether the tab holds the conversation (any case): in its history, or a Claude pane of it is on it.
    func holds(_ conversation: String) -> Bool {
        TabHistory.holds(conversation, history: history, panes: claudeRecords)
    }

    /// The record of the pane it focused if that is a Claude pane, else its first Claude pane: what the card is named after.
    var leading: SessionRecord? { claudeRecords.first { $0.id == focused } ?? claudeRecords.first }

    /// What its card is called: its name, else its leading session's title.
    var title: String { name ?? leading?.listTitle ?? "Untitled session" }

    /// This closed tab of this Mac with the titles saved for its conversations (its Claude panes and its history) replaced by the ones Varnick
    /// wrote (`written`), in the order an open pane has: a name and a title of Claude's stay (`SessionTitleRules.closedTitle`). Nil when nothing
    /// changes. What every reader of a closed tab takes its names from: the board's cards, Recent, a search's tab rows and the lists served to
    /// paired Macs and the phone, which read the saved file.
    func retitled(with written: HistorySync.WrittenTitles) -> TabRecord? {
        guard host == nil else { return nil }
        var next = self, changed = false
        for record in claudeRecords where record.host == nil {
            let id = record.conversationID.lowercased()
            guard let title = SessionTitleRules.closedTitle(saved: record.title, written: written.titles[id],
                                                            renamed: record.currentTitleRecord?.name?.isEmpty == false, tabName: name,
                                                            conversationNamed: written.tabNamed.contains(id), transcriptRead: written.read.contains(id),
                                                            paneOpen: false) else { continue }
            var retitled = record
            retitled.title = title
            next.layout = next.layout.replacing(retitled)
            changed = true
        }
        if let history, let held = TabHistory.retitling(history, written: written, tabName: name) {
            next.history = held
            changed = true
        }
        return changed ? next : nil
    }

    /// The tab as a saved tab, its panes' marks gone.
    var saved: SessionStore.SavedTab {
        SessionStore.SavedTab(id: id, layout: layout, focused: focused, name: name, showsFiles: showsFiles, history: history)
    }
}

extension UUID {
    /// Another id made from this one, always the same.
    var next: UUID {
        var bytes = uuid
        bytes.15 = bytes.15 &+ 1
        return UUID(uuid: bytes)
    }
}

/// The names the user gave sessions with ⌘⇧R, for search (`HistorySync.syncNames`): a tab's name names the conversation of its
/// one pane, as on the board.
enum SessionNames {
    /// Conversation (lowercased) to its tab's name, and the conversations a one-pane tab holds that none names. Claude panes on this
    /// Mac only; a tab with several panes names none, as on the board, and leaves its panes' names as they are.
    static func read(_ state: SessionStore.State) -> (named: [String: String], unnamed: Set<String>) {
        var named: [String: String] = [:], held: Set<String> = []
        for tab in state.openTabs {
            let records = tab.layout.records
            guard records.count == 1, let record = records.first, record.isClaude, record.host == nil else { continue }
            let conversation = record.conversationID.lowercased()
            if let name = tab.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                named[conversation] = name
            } else {
                held.insert(conversation)
            }
        }
        return (named, held.subtracting(named.keys))
    }
}

/// Sessions survive relaunches: open tabs and their splits come back (resumed when opened) and ended
/// sessions stay listed as recent. Saved on every change, since `make run` stops the
/// app with a signal and nothing runs at quit.
struct SessionStore {
    struct SavedTab: Codable, Equatable {
        /// The tab's id, kept across launches (ADR 0032). Optional so older files load: without one a tab takes its first pane's id
        /// (`resolvedID`), which `State.openTabs` applies for the app and the relay alike.
        var id: UUID?
        var layout: PaneLayout
        var focused: UUID?
        /// Name set with ⌘⇧R; nil follows the focused pane's title.
        var name: String?
        /// File tree shown (⌘⇧F).
        var showsFiles: Bool?
        /// The conversations it has held, newest first (`TabHistory`). Optional so older files load.
        var history: [HeldConversation]?
        /// A tab of another machine's: this Mac was in control of it when it was saved. The host's next listing says whether it still is.
        var inControl: Bool?
        /// The tab window the tab is in (`State.windows`); none is no window. Optional so older files load, which put every tab in the panel: a build that reads one homes those
        /// tabs in a new window (`LauncherModel.homeSavedStrays`); a window that is not in `State.windows` is none too (`WindowTabs.owner`).
        var window: UUID?

        init(id: UUID? = nil, layout: PaneLayout, focused: UUID? = nil, name: String? = nil, showsFiles: Bool? = nil,
             history: [HeldConversation]? = nil, inControl: Bool? = nil, window: UUID? = nil) {
            self.id = id
            self.layout = layout
            self.focused = focused
            self.name = name
            self.showsFiles = showsFiles
            self.history = history
            self.inControl = inControl
            self.window = window
        }

        /// A layout always holds a record.
        var resolvedID: UUID { id ?? layout.records[0].id }

        /// The tab as `State.openTabs` hands it out: its id set, and no mark (ADR 0045: an open tab carries none, and a file's old `done` key is ignored
        /// on decoding), so one whose panes' records carry a mark from before marks were the tab's is open and unmarked.
        fileprivate func migrated() -> SavedTab {
            var tab = self
            tab.id = resolvedID
            tab.layout = layout.mapping { record in
                record.completedAt = nil
                record.hostHoldsDone = nil
            }
            return tab
        }

        /// A tab with panes on more than one machine (a split made before such splits were refused) is one tab per machine: the first
        /// piece keeps the id, name and file tree, each other takes its first pane's id.
        fileprivate func splitByMachine() -> [SavedTab] {
            var machines: [String?] = []
            for record in layout.records where !machines.contains(record.host) { machines.append(record.host) }
            guard machines.count > 1 else { return [self] }
            var pieces: [SavedTab] = []
            for machine in machines {
                guard let pruned = layout.pruned({ $0.host == machine }) else { continue }
                let first = pieces.isEmpty
                pieces.append(SavedTab(id: first ? resolvedID : pruned.records[0].id, layout: pruned,
                                       focused: pruned.records.contains { $0.id == focused } ? focused : nil,
                                       name: first ? name : nil, showsFiles: first ? showsFiles : nil,
                                       history: first ? history : nil, inControl: inControl, window: window))
            }
            return pieces
        }
    }

    /// A tab window (option 01 of `tabs-tied-to-one-window`, slice 1) as it is saved: where it wants to be, and the tab it shows.
    struct SavedWindow: Codable, Equatable {
        var id: UUID
        var wanted: TabWindowPlacement.Wanted
        /// The id of the tab it shows; none shows its first tab.
        var shown: UUID?
        /// The Space it is in (option 06 of `tabs-tied-to-one-window`). Optional so older files load; none, or an id that is no saved Space, is the current Space (`Spaces.resolve`).
        var space: UUID?
    }

    struct State: Codable {
        /// The tab windows, by their ids (`SavedTab.window`). Optional so older files load, and an older build ignores it: its first save drops the windows and
        /// puts every tab in the panel, and ends nothing.
        var windows: [SavedWindow]?
        /// The Spaces in creation order, and the current one, saved apart from the windows so a Space with no window is kept. Optional so older files load (`Spaces.resolve` says
        /// what none comes to), and a Space that does not decode is skipped (`SpaceList`); a build before Spaces ignores both and its first save drops them.
        var spaces: SpaceList?
        var currentSpace: UUID?
        /// The open tabs that run on this Mac. Another machine's tabs are `hostTabs`, so a build that doesn't know them doesn't restore their file, page
        /// and Transcript panes as this Mac's own.
        var tabs: [SavedTab]?
        /// The open tabs that show another machine's (ADR 0034), and the order of all the open tabs. Optional so older files load, and older
        /// builds ignore both.
        var hostTabs: [SavedTab]?
        var tabOrder: [UUID]?
        /// Before splits: one session per tab.
        var open: [SessionRecord]?
        /// The Recent of builds before Recent held tabs, read once as closed tabs (`recentList`) and saved empty. The key stays and keeps its
        /// type: a build without `recentTabs` needs it present to decode the file.
        var recent: [SessionRecord] = []
        /// Recent: the newest closed tabs, Done or not, newest first (`SessionStore.recentLimit`). Optional so older files load; nil when empty.
        var recentTabs: [TabRecord]?
        /// The keys before marks were the tab's (ADR 0032), read once as one-pane tabs (`completedList` and the others) and saved
        /// absent. Their type stays: a changed one would make the whole file unreadable.
        var completed: [SessionRecord]?
        var ended: [SessionRecord]?
        var remembered: [SessionRecord]?
        /// Tabs marked done on the board, newest first. Optional so older files load.
        var completedTabs: [TabRecord]?
        /// Tabs that closed without Done holding a Claude pane, kept in Stopped until marked done or opened (newest first, no cap).
        /// Optional so older files load; nil when empty.
        var endedTabs: [TabRecord]?
        /// Paired Macs' tabs this Mac listed, with `lastUsed` the time of the last listing, so an end found while this Varnick was off
        /// is still found. Optional so older files load; nil when empty.
        var rememberedTabs: [TabRecord]?

        /// The open tabs, each with its id, with a mark migrated from its panes, and split by machine (see `SavedTab`).
        var openTabs: [SavedTab] {
            var saved = tabs ?? (open ?? []).map { SavedTab(layout: .leaf($0), focused: $0.id) }
            saved += hostTabs ?? []
            if let order = tabOrder {
                saved = saved.enumerated().sorted {
                    let (a, b) = (order.firstIndex(of: $0.element.resolvedID) ?? Int.max, order.firstIndex(of: $1.element.resolvedID) ?? Int.max)
                    return a != b ? a < b : $0.offset < $1.offset
                }.map(\.element)
            }
            return saved.flatMap { $0.splitByMachine() }.map { $0.migrated() }
        }

        /// Completed, the ended cards and the remembered tabs, the old keys' records among them as one-pane tabs under the record's id.
        var completedList: [TabRecord] {
            Self.merge(completedTabs, (completed ?? []).map { TabRecord(migrating: $0, completedAt: $0.completedAt ?? $0.lastUsed) })
        }
        var endedList: [TabRecord] { Self.merge(endedTabs, (ended ?? []).map { TabRecord(migrating: $0) }) }
        var rememberedList: [TabRecord] { Self.merge(rememberedTabs, (remembered ?? []).map { TabRecord(migrating: $0) }) }

        /// Recent: its tabs, then the sessions of the old key as closed tabs (`TabRecord.init(migrating:id:)`), the sessions that ended in one
        /// tab together. A session of a paired Mac is that Mac's Recent to list, so the old key's are left out.
        var recentList: [TabRecord] {
            var order: [UUID] = [], grouped: [UUID: [SessionRecord]] = [:]
            for record in recent where record.isClaude && record.host == nil {
                let tab = record.tab ?? record.id
                if grouped[tab] == nil { order.append(tab) }
                grouped[tab, default: []].append(record)
            }
            return Self.merge(recentTabs, order.compactMap { id in grouped[id].flatMap { TabRecord(migrating: $0, id: id) } })
        }

        /// What `recent` is saved as: Recent's tabs flattened to sessions with their tab set, a session per Claude pane and per conversation
        /// of the history, so an older build still lists them and a later one migrates them again (`recentList`). At most `flatRecentLimit`.
        static func flatRecent(_ tabs: [TabRecord]) -> [SessionRecord] {
            // Every tab's panes first and the past conversations after, so the cap (and an older build's own, 20) never cuts a tab for
            // another's history.
            let own = tabs.filter { $0.host == nil }
            var flat = own.flatMap { tab in tab.claudeRecords.map { record -> SessionRecord in
                var record = record
                record.tab = tab.id
                return record
            } }
            var used = Set(flat.map(\.id))
            for tab in own {
                let held = Set(tab.claudeRecords.map { $0.conversationID.lowercased() })
                // A past conversation has no pane: a record of its own, with an id made from its conversation's so it is the same at every
                // save (and not another's: a pane /clear left on a new conversation has the id of the one it left), and older than the
                // panes', which is what makes the newest the pane when the group is migrated.
                let oldest = tab.claudeRecords.map(\.lastUsed).min() ?? tab.lastUsed
                for (offset, past) in (tab.history ?? []).filter({ !held.contains($0.conversation) }).enumerated() {
                    guard var id = UUID(uuidString: past.conversation), let lead = tab.leading else { continue }
                    while !used.insert(id).inserted { id = id.next }
                    let when = oldest.addingTimeInterval(-TimeInterval(offset + 1))
                    // No prompt and a title copied from the history, which may be a prompt fallback: `titleIsOwn` stays nil (`NoticeBanner.titleMayBePrompt`).
                    var record = SessionRecord(id: id, prompt: "", title: past.title ?? "", directory: past.folder ?? lead.directory,
                                               startedAt: when, lastUsed: when)
                    record.conversation = past.conversation
                    record.agent = lead.agent
                    record.tab = tab.id
                    flat.append(record)
                }
            }
            return Array(flat.prefix(flatRecentLimit))
        }

        /// The new key's tabs, then the old key's, less any with an id already there.
        private static func merge(_ new: [TabRecord]?, _ old: [TabRecord]) -> [TabRecord] {
            var seen: Set<UUID> = []
            return ((new ?? []) + old).filter { seen.insert($0.id).inserted }
        }
    }

    /// How many closed tabs Recent keeps.
    static let recentLimit = 20
    /// How many sessions the old `recent` key is written with (`State.flatRecent`).
    static let flatRecentLimit = 100
    static let completedLimit = 20

    /// Where the state is kept; `Settings.storeSkipPermissionsIfAbsent` checks that it exists to tell an existing install.
    static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Varnick", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sessions.json")
    }()
    private let url = SessionStore.fileURL

    /// An empty state when there is no file; nil when there is one that doesn't decode, which
    /// callers treat as an empty state too but must not read as "no panes are open".
    func load() -> State? {
        var report = LoadReport()
        return load(report: &report)
    }

    /// What a load left out and where it kept the file as it was (`load(report:)`), for the launch's notice (`LoadReport.notice`).
    struct LoadReport {
        /// The entries left out because they didn't decode (`State.init(from:)`); all of them when the whole file didn't.
        var skipped: [SkippedEntry] = []
        /// The whole file didn't decode.
        var unreadable = false
        /// The file is there and couldn't be read at all (permissions, the disk): nothing is known of what it holds, so nothing is ended
        /// and nothing is written over it.
        var readFailure: Error?
        /// When the file was last written, as this load found it: the launch cleanup ends no zmx session started since (`Zmx.sweep`). Nil when
        /// there was no file.
        var savedAt: Date?
        /// The copy of the file as it was, when one was wanted; nil when it couldn't be written.
        var kept: URL?
        var keptWanted = false

        static let openKeys: Set<String> = ["tabs", "hostTabs", "open"]
        static let closedKeys: Set<String> = ["recent", "recentTabs", "completed", "ended", "remembered", "completedTabs", "endedTabs", "rememberedTabs"]

        /// An open tab is lost: its panes' sessions may still run, and nothing can say which.
        var lostOpenTabs: Bool { unreadable || readFailure != nil || skipped.contains { Self.openKeys.contains($0.key) } }

        /// What the user is told at the launch that lost tabs, or nil when none were: the next launch reads the rewritten file cleanly and its sweep
        /// ends the lost tabs' sessions, so the kept copy is the only way back to them.
        var notice: (title: String, text: String)? {
            if let readFailure {
                return ("Varnick couldn't read its saved tabs",
                        "\(readFailure.localizedDescription) Varnick has left the file as it is and ends no session. It saves no tabs until it is restarted with the file readable: "
                        + "\((SessionStore.fileURL.path as NSString).abbreviatingWithTildeInPath).")
            }
            let open = skipped.filter { Self.openKeys.contains($0.key) }.count
            let closed = skipped.filter { Self.closedKeys.contains($0.key) }.count
            guard unreadable || open + closed > 0 else { return nil }
            func count(_ n: Int, _ kind: String) -> String { "\(n) \(kind) tab\(n == 1 ? "" : "s")" }
            var text = unreadable
                ? "Varnick couldn't read its saved tabs, so it opened none of them."
                : "Varnick couldn't read " + [open > 0 ? count(open, "open") : nil, closed > 0 ? count(closed, "closed") : nil].compactMap { $0 }.joined(separator: " and ")
                    + " in its saved tabs and left them out."
            if lostOpenTabs { text += " Sessions they held may still be running; the next launch ends them." }
            if let kept {
                text += " The file as it was is kept as \(kept.lastPathComponent) in \((kept.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)."
            } else if keptWanted {
                text += " Varnick couldn't keep a copy of the file as it was."
            }
            return (unreadable ? "Varnick couldn't read its saved tabs" : "Varnick left out some saved tabs", text)
        }
    }

    /// `load`, saying in `report` what was left out and where the file as it was is kept.
    func load(report: inout LoadReport) -> State? {
        report.savedAt = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return State()
        } catch {
            // Never an empty state: a launch would end every session the file names.
            report.readFailure = error
            NSLog("Varnick: couldn't read sessions.json, left as it is: \(error.localizedDescription)")
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let collected = SkippedEntries()
        decoder.userInfo[SkippedEntries.key] = collected
        guard let state = try? decoder.decode(State.self, from: data) else {
            // The first save after this writes an empty state over the file: a copy is kept beside it, named for the time, so the tabs in it can be read back by hand or by a build that
            // decodes it, and a later failure never lands on an earlier copy. An empty file holds nothing to keep.
            report.unreadable = true
            if !data.isEmpty {
                report.keptWanted = true
                report.kept = Self.keep(data, as: "unreadable").url
            }
            return nil
        }
        report.skipped = collected.entries
        // The next save drops what was left out, so the file as it was is kept too, once a launch, and the entries are named in the log (no value of theirs).
        if !report.skipped.isEmpty {
            report.keptWanted = true
            let kept = Self.keep(data, as: "partial")
            report.kept = kept.url
            if kept.first {
                NSLog("Varnick: \(report.skipped.count) saved entries in sessions.json didn't decode and were left out (\(kept.url.map { "kept as \($0.lastPathComponent)" } ?? "no copy kept")): \(report.skipped.map(\.description).joined(separator: "; "))")
            }
        }
        return state
    }

    /// The copy kept this launch of each file's bytes, so a load that finds the same file again (the history sync reads it every minute) keeps no second copy.
    private static var keptFiles: [Data: URL] = [:]
    private static let keptLock = NSLock()

    /// Writes `data` beside the state as `sessions.<kind>-<time>.json`, or finds the copy of the same bytes kept already this launch: `url` is the
    /// copy (nil when it couldn't be written, which is logged), `first` whether this call made it. A failed write is tried again by the next load.
    private static func keep(_ data: Data, as kind: String) -> (url: URL?, first: Bool) {
        keptLock.withLock {
            if let kept = keptFiles[data] { return (kept, false) }
            let kept = fileURL.deletingLastPathComponent().appendingPathComponent("sessions.\(kind)-\(DamagedDatabase.stamp(Date())).json")
            do {
                try data.write(to: kept, options: .atomic)
            } catch {
                NSLog("Varnick: couldn't keep a copy of sessions.json as \(kept.lastPathComponent): \(error.localizedDescription)")
                return (nil, true)
            }
            keptFiles[data] = kept
            return (kept, true)
        }
    }

    /// Throws when the file couldn't be written (a full disk). It is then left as it was, the write being atomic.
    func save(_ state: State) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: url, options: .atomic)
    }
}

/// Collects the entries `State.init(from:)` left out, handed to the decoder in its `userInfo` (`SessionStore.load(report:)`).
final class SkippedEntries {
    static let key = CodingUserInfoKey(rawValue: "varnick.skippedEntries")!
    var entries: [SkippedEntry] = []
}

extension SessionStore.State {
    /// Every list is read entry by entry (`decodeEach`), so a tab or record that doesn't decode is left out and the rest load; a field that isn't
    /// a list reads as none when it doesn't decode, and is named too. Only a file that is no JSON object fails. Saving stays the synthesized encoding.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var skipped: [SkippedEntry] = []
        windows = container.decodeEach(SessionStore.SavedWindow.self, forKey: .windows, skipped: &skipped)
        // `SpaceList` already leaves out a Space that doesn't decode.
        spaces = container.decodeOne(SpaceList.self, forKey: .spaces, skipped: &skipped)
        currentSpace = container.decodeOne(UUID.self, forKey: .currentSpace, skipped: &skipped)
        tabs = container.decodeEach(SessionStore.SavedTab.self, forKey: .tabs, skipped: &skipped)
        hostTabs = container.decodeEach(SessionStore.SavedTab.self, forKey: .hostTabs, skipped: &skipped)
        tabOrder = container.decodeEach(UUID.self, forKey: .tabOrder, skipped: &skipped)
        open = container.decodeEach(SessionRecord.self, forKey: .open, skipped: &skipped)
        recent = container.decodeEach(SessionRecord.self, forKey: .recent, skipped: &skipped) ?? []
        recentTabs = container.decodeEach(TabRecord.self, forKey: .recentTabs, skipped: &skipped)
        completed = container.decodeEach(SessionRecord.self, forKey: .completed, skipped: &skipped)
        ended = container.decodeEach(SessionRecord.self, forKey: .ended, skipped: &skipped)
        remembered = container.decodeEach(SessionRecord.self, forKey: .remembered, skipped: &skipped)
        completedTabs = container.decodeEach(TabRecord.self, forKey: .completedTabs, skipped: &skipped)
        endedTabs = container.decodeEach(TabRecord.self, forKey: .endedTabs, skipped: &skipped)
        rememberedTabs = container.decodeEach(TabRecord.self, forKey: .rememberedTabs, skipped: &skipped)
        (decoder.userInfo[SkippedEntries.key] as? SkippedEntries)?.entries += skipped
    }
}
