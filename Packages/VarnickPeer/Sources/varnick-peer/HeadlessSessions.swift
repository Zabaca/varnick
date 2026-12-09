import Foundation
import VarnickPeer

/// A session this host started for a Mac, in `state/sessions.json`. Every field but the id is optional, so
/// an older or newer file never fails to decode.
struct HeadlessSession: Codable, Equatable {
    /// The session's pane id: its zmx session is `varnick-<id>`.
    var id: String
    var folder: String?
    var prompt: String?
    var agent: String?
    /// What the request said; nil follows the config.
    var skipPermissions: Bool?
    /// The Mac that asked for it: closing the session there ends it, and closing it anywhere else releases it.
    var origin: String?
    /// The conversation the hook last reported, when it did.
    var conversation: String?
    /// The boot it was started in (`/proc/sys/kernel/random/boot_id`): a session that is gone from an
    /// earlier boot was lost to a reboot, not ended.
    var bootID: String?
    /// When it was started, or started again after a reboot.
    var started: Date?
    /// Nil until the session is ended on purpose or found gone.
    var ended: Date?
    /// True from the record's first save until `start` has handed the session over.
    var starting: Bool?
    /// When a Mac or device marked the session's tab done (`done`), once it has ended: the one place a headless host keeps the mark. Each record
    /// is a tab under its id unless it has `tab` (ADR 0032), and `done` sets the date on every record of the tab. A record marked while open
    /// by a build before protocol 33 keeps it and takes it to Recent when it ends; nothing reads it while it is open. Nil: not marked.
    var done: Date?
    /// The tab the session is in, and its name before the tab had a record (`HeadlessTab`). Nil: the record is a tab of its own, under its id.
    /// Each record of a tab carries the tab's mark in `done`.
    var tab: String?
    var tabName: String?
    /// A terminal pane (the account's login shell in the folder, with no hooks or turn); nil is a Claude session. Optional so a file saved
    /// before terminals loads.
    var kind: PeerPaneKind?
    /// An automation's run (option 01 of `prompts-cant-run-on-a-schedule`, protocol 29): the automation's id, for the record's life; whether nobody
    /// has opened the run yet, until someone does (`runOpened`, a take over, a delete, or no Run naming it); and what its Run was started with, passed
    /// again on a restart of the session: Allowed tools only and the allowed tools. All optional, so an older relay reads the record as an ordinary session.
    var automation: String?
    var runUnopened: Bool?
    var dontAsk: Bool?
    var allowedTools: [String]?
    /// The run raises no Done while unopened (option 01 of `automation-runs-crowd-the-menu`), decided at its start (`Automation.quietsDone`) and listed on
    /// its tab's run mark. Optional, so an older relay reads the record as it did.
    var quietDone: Bool?
    /// The session was started skipping permission checks (the value `launch` passed on the command line, the record's own else the host's default), for the skip rule
    /// between messages (option 07 of `sessions-cant-reach-each-other-reliably`). Nil: not known, which reads as not skipping.
    var startedSkipping: Bool?
    /// A throwaway receiver of a Mac's messages test: kept out of the host's tabs and Recent, and ended by the tick if the Mac does not end it.
    var messageTest: Bool?
    /// Who opened the session with `tab_open` on a Mac (option 07 of `sessions-cant-start-sessions-in-other-projects`), as it was at the open: `launch` appends its paragraph to the
    /// system prompt at every start while the session is still on the conversation it was opened as. Optional, so an older relay reads the record as an ordinary session.
    var opener: OpenerNote?

    /// The tab the session is in, as a Mac names it.
    var tabID: String { tab ?? id }

    var isTerminal: Bool { kind == .terminal }

    /// A Claude pane nothing was ever sent in: no prompt, and no transcript for `conversation`. One that lost its transcript had a prompt.
    func isUntouched(conversation: String, in directory: String) -> Bool {
        !isTerminal && (prompt ?? "").isEmpty && !TranscriptReader.hasConversation(directory: directory, conversation: conversation)
    }

    /// The conversation claude is on: the hook's last report, else the one saved, else the session's own id.
    func conversationID(reported: String?) -> String { reported ?? conversation ?? id }

    /// The record as it is once ended, the one place that says so: no longer starting, ended now unless it
    /// already is, and following `reported` (the conversation the hook last reported) so Recent finds its
    /// transcript.
    func ending(at now: Date, reported: String? = nil) -> HeadlessSession {
        var record = self
        record.starting = false
        record.ended = ended ?? now
        record.conversation = reported ?? conversation
        return record
    }

    /// This boot's id. `VARNICK_BOOT_ID`, when set, stands in for it, as `VARNICK_ZMX_DIR` does for the zmx
    /// folder: it is how a check simulates a reboot. A Mac's ssh command never sets it.
    static var currentBootID: String? {
        if let forced = ProcessInfo.processInfo.environment["VARNICK_BOOT_ID"], !forced.isEmpty { return forced }
        let text = (try? String(contentsOfFile: "/proc/sys/kernel/random/boot_id", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }
}

/// A tab this host keeps (ADR 0034): its layout, its name and the machine it was made for. One with no record is its records side by side;
/// the mark stays on the session records (`HeadlessSession.done`).
struct HeadlessTab: Codable, Equatable {
    var id: String
    /// The panes by record id, as the machine in control last arranged them.
    var layout: PeerLayout
    var name: String?
    /// The machine the tab was made for. Closing the tab there ends it; closing it anywhere else only releases it.
    var origin: String?
}

extension StateFolder {
    private var sessionsURL: URL { url.appendingPathComponent("sessions.json") }
    private var tabsURL: URL { url.appendingPathComponent("tabs.json") }

    /// The saved tab records, one bad entry skipped. A file that isn't a list at all throws, so a write never replaces something to repair.
    func readTabs() throws -> [HeadlessTab] {
        guard FileManager.default.fileExists(atPath: tabsURL.path) else { return [] }
        guard let data = try? Data(contentsOf: tabsURL) else { throw StateError(message: "\(tabsURL.path) couldn't be read") }
        guard let entries = try? JSONDecoder().decode([Lossy<HeadlessTab>].self, from: data) else {
            throw StateError(message: "\(tabsURL.path) isn't a list of tabs: fix it or remove it")
        }
        return entries.compactMap(\.value)
    }

    func writeTabs(_ tabs: [HeadlessTab]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try write(try encoder.encode(tabs), to: tabsURL)
    }

    /// The tab records, read under the shared lock.
    func tabRecords() throws -> [HeadlessTab] {
        try locked(exclusive: false) { try readTabs() }
    }

    /// The sessions and the tab records as one read, so a listing never pairs a record with a layout from another moment.
    func snapshot() throws -> (sessions: [HeadlessSession], tabs: [HeadlessTab]) {
        try locked(exclusive: false) { (try readSessions(), try readTabs()) }
    }

    /// Where a new record goes in its tab, decided in the same step as the save.
    enum Placement {
        /// A tab of its own, made for `origin`.
        case newTab
        /// Beside `pane`, in the tab the record names (`HeadlessSession.tab`), along `axis`. With no pane, beside the tab's last.
        case beside(pane: String?, axis: String)
    }

    /// The saved records, one bad entry skipped. A file that isn't a list at all throws, so a write never
    /// replaces something the user may want to repair.
    func readSessions() throws -> [HeadlessSession] {
        guard FileManager.default.fileExists(atPath: sessionsURL.path) else { return [] }
        guard let data = try? Data(contentsOf: sessionsURL) else { throw StateError(message: "\(sessionsURL.path) couldn't be read") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([Lossy<HeadlessSession>].self, from: data) else {
            throw StateError(message: "\(sessionsURL.path) isn't a list of sessions: fix it or remove it")
        }
        return entries.compactMap(\.value)
    }

    func writeSessions(_ sessions: [HeadlessSession]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try write(try encoder.encode(sessions), to: sessionsURL)
    }

    func sessions() throws -> [HeadlessSession] {
        try locked(exclusive: false) { try readSessions() }
    }

    enum Added { case added, exists, refused }

    /// Saves a new record unless one has that id, or `refusing` says no to the records there are. The checks
    /// and the save are one step under the lock, so two starts with one id, or two resumes of one conversation,
    /// can't both go on.
    func add(_ session: HeadlessSession, placed placement: Placement = .newTab,
             refusing: ([HeadlessSession]) -> Bool = { _ in false }) throws -> Added {
        try locked(exclusive: true) { try addLocked(session, placed: placement, refusing: refusing) }
    }

    /// `add` for a caller that holds the exclusive lock already (a run's claim saves the record in the step that records the Run).
    func addLocked(_ session: HeadlessSession, placed placement: Placement = .newTab,
                   refusing: ([HeadlessSession]) -> Bool = { _ in false }) throws -> Added {
        var sessions = try readSessions()
        guard !sessions.contains(where: { $0.id == session.id }) else { return .exists }
        guard !refusing(sessions) else { return .refused }
        var tabs = try readTabs()
        HeadlessTabs.place(session, placement, among: sessions, tabs: &tabs)
        sessions.append(session)
        try writeSessions(sessions)
        try writeTabs(tabs)
        return .added
    }

    enum Arranged { case done, noTab, refused }

    /// Takes the layout and name a machine in control gave a tab, in one step: it must hold the same panes the tab has now, each once. Pane ids
    /// are written lowercase.
    func arrangeTab(_ id: String, layout: PeerLayout, name: String?) throws -> Arranged {
        try locked(exclusive: true) {
            let sessions = try readSessions()
            var tabs = try readTabs()
            guard var record = HeadlessTabs.record(of: id, sessions: sessions, tabs: tabs) else { return .noTab }
            let proposed = layout.lowercased()
            guard record.layout.accepts(proposed) else { return .refused }
            (record.layout, record.name) = (proposed, name)
            tabs.removeAll { $0.id == id }
            tabs.append(record)
            try writeTabs(tabs)
            return .done
        }
    }

    /// What `movePane` made of a move.
    enum Moved {
        /// Made. `tab` is the id of the tab made for the pane, when one was; `origins` is each record whose origin changed with its new one, for the caller to write on its zmx session.
        case done(tab: String?, origins: [(id: String, origin: String?)])
        /// The source or the target isn't an open tab.
        case noTab
        /// The pane isn't in the source tab.
        case noPane
        /// The layouts can't hold the move (the place names a pane the target hasn't, a tab that holds only the pane asked for a tab of its own).
        case refused
    }

    /// Moves the record `pane` out of the tab `source` into another tab (beside, along or in place of a pane of it, as `PaneMove.arrange` places it: a swap trades the two panes' tabs) or
    /// into a tab of its own, in one step under the lock: the records name their new tabs, both tabs' layouts are written, and a tab left with no record is no tab. The moved record takes the
    /// target's origin (`PaneMove.origin`), as a Mac host's pane does. A Mac host's equivalent is `LauncherModel.hostMovePane`. Ids are written lowercase.
    func moveRecord(_ pane: String, from source: String, to plan: PeerMoveAsk.Plan, newTab: String = UUID().uuidString.lowercased()) throws -> Moved {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            var tabs = try readTabs()
            guard let from = HeadlessTabs.record(of: source, sessions: sessions, tabs: tabs) else { return .noTab }
            guard from.layout.panes.contains(pane), let moved = sessions.firstIndex(where: { $0.id == pane }) else { return .noPane }
            var target: HeadlessTab
            var left: PeerLayout?
            var traded: Int?
            switch plan {
            case .newTab:
                guard from.layout.panes.count > 1 else { return .refused }
                target = HeadlessTab(id: newTab, layout: .leaf(pane), name: nil, origin: sessions[moved].origin)
                left = from.layout.removing(pane)
            case .join(let into, let place):
                guard into != source, let joined = HeadlessTabs.record(of: into, sessions: sessions, tabs: tabs) else { return .noTab }
                guard let arranged = PaneMove.arrange(pane, from: from.layout, into: joined.layout, at: place) else { return .refused }
                target = joined
                target.layout = arranged.target
                left = arranged.source
                if case .swap(let with) = place { traded = sessions.firstIndex { $0.id == with.lowercased() } }
            }
            // The origin of a tab is that of its first pane, and a pane taking a tab's takes it (`PaneMove.origin`): the other panes of the target, in layout order, for the moved one; the
            // source's, for the one traded into it. A tab of its own keeps the pane's.
            func origin(of ids: [String]) -> [String?] { ids.compactMap { id in sessions.first { $0.id == id } }.map(\.origin) }
            var origins: [(id: String, origin: String?)] = []
            if case .join = plan {
                let tradedID = traded.map { sessions[$0].id }
                let wanted = PaneMove.origin(of: sessions[moved].origin, joining: origin(of: target.layout.panes.filter { $0 != pane && $0 != tradedID }))
                if PaneMove.relabels(from: sessions[moved].origin, to: wanted) { origins.append((pane, wanted)) }
                sessions[moved].origin = wanted
                if let traded {
                    let next = PaneMove.origin(of: sessions[traded].origin, joining: origin(of: (left?.panes ?? []).filter { $0 != sessions[traded].id }))
                    if PaneMove.relabels(from: sessions[traded].origin, to: next) { origins.append((sessions[traded].id, next)) }
                    sessions[traded].origin = next
                }
            }
            // A record is a tab of its own under its id when it names none; the name it carried was its old tab's.
            func join(_ index: Int, to tab: String) { sessions[index].tab = sessions[index].id == tab ? nil : tab; sessions[index].tabName = nil }
            join(moved, to: target.id)
            if let traded { join(traded, to: source) }
            tabs.removeAll { $0.id == source || $0.id == target.id }
            tabs.append(target)
            if let left { tabs.append(HeadlessTab(id: source, layout: left, name: from.name, origin: from.origin)) }
            try writeSessions(sessions)
            try writeTabs(tabs)
            return .done(tab: { if case .newTab = plan { target.id } else { nil } }(), origins: origins)
        }
    }

    /// Changes the record with this id, and writes only if the change altered it. False when there is none.
    @discardableResult
    func update(_ id: String, _ change: (inout HeadlessSession) -> Void) throws -> Bool {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            guard let index = sessions.firstIndex(where: { $0.id == id }) else { return false }
            let before = sessions[index]
            change(&sessions[index])
            if sessions[index] != before { try writeSessions(sessions) }
            return true
        }
    }

    /// Changes every record in the tab with this id (`HeadlessSession.tabID`), and writes only if one changed. False when there is none.
    @discardableResult
    func updateTab(_ tab: String, _ change: (inout HeadlessSession) -> Void) throws -> Bool {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            var found = false, changed = false
            for index in sessions.indices where sessions[index].tabID == tab {
                found = true
                let before = sessions[index]
                change(&sessions[index])
                if sessions[index] != before { changed = true }
            }
            if changed { try writeSessions(sessions) }
            return found
        }
    }

    /// A `done` on an open tab (ADR 0045): every record takes the mark and the open ones end, in one write. Returns the ids it ended, nil when the tab
    /// has no record; the caller kills their sessions.
    func markTabDone(_ tab: String, now: Date = Date()) throws -> [String]? {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            let members = sessions.indices.filter { sessions[$0].tabID == tab }
            guard !members.isEmpty else { return nil }
            var ended: [String] = []
            for index in members {
                if sessions[index].done == nil { sessions[index].done = now }
                if sessions[index].ended == nil {
                    ended.append(sessions[index].id)
                    sessions[index] = sessions[index].ending(at: now, reported: Self.reported(for: sessions[index].id))
                }
            }
            var tabs = try readTabs()
            let settled = settle(&tabs, in: sessions, [tab])
            try writeSessions(sessions)
            if settled { try writeTabs(tabs) }
            return ended
        }
    }

    /// Marks the records ended (`HeadlessSession.ending`), in one write. A tab that keeps an open record has the ended panes taken out of
    /// its layout; one with none keeps its layout whole for a `reopen`. False when none of them has a record.
    @discardableResult
    func markEnded(ids: [String], now: Date = Date()) throws -> Bool {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            var affected = Set<String>()
            for index in sessions.indices where ids.contains(sessions[index].id) {
                affected.insert(sessions[index].tabID)
                sessions[index] = sessions[index].ending(at: now, reported: Self.reported(for: sessions[index].id))
            }
            guard !affected.isEmpty else { return false }
            var tabs = try readTabs()
            let settled = settle(&tabs, in: sessions, affected)
            try writeSessions(sessions)
            if settled { try writeTabs(tabs) }
            return true
        }
    }

    @discardableResult
    func markEnded(_ id: String, now: Date = Date()) throws -> Bool { try markEnded(ids: [id], now: now) }

    /// Writes the layout of each tab that still has an open record as `HeadlessTabs.record` has it, so a pane that ended is out of it. Returns
    /// whether `tabs` changed. A tab with no open record is left as it is.
    private func settle(_ tabs: inout [HeadlessTab], in sessions: [HeadlessSession], _ affected: Set<String>) -> Bool {
        var changed = false
        for id in affected {
            guard let record = HeadlessTabs.record(of: id, sessions: sessions, tabs: tabs), tabs.first(where: { $0.id == id }) != record else { continue }
            tabs.removeAll { $0.id == id }
            tabs.append(record)
            changed = true
        }
        return changed
    }

    private static func reported(for id: String) -> String? {
        UUID(uuidString: id).flatMap { PaneFolder.reportedConversation(for: $0) }
    }

    /// The conversation each record follows (its id): the hook's last report, else the one saved, else its own id.
    static func conversations(of records: [HeadlessSession]) -> [String: String] {
        Dictionary(records.map { ($0.id, $0.conversationID(reported: reported(for: $0.id))) }) { first, _ in first }
    }

    /// The ids of the records whose session zmx lists, nil when zmx couldn't be asked.
    static func runningIDs() -> Set<String>? {
        Zmx.listedSessions().map { Set($0.compactMap { Zmx.paneID($0)?.uuidString.lowercased() }) }
    }

    /// Brings the records in line with zmx, before any request reads them (`HeadlessLifecycle.reconciled` says
    /// what becomes of each). The records are read, then zmx is asked, then the changes are written to the
    /// records that are still as they were read, so a record changed meanwhile is left alone. A listing that
    /// fails changes nothing.
    func reconcile(now: Date = Date()) {
        guard Zmx.isAvailable, let snapshot = try? sessions() else { return }
        let active = snapshot.filter { $0.ended == nil }
        guard !active.isEmpty, let running = Self.runningIDs() else { return }
        let bootID = HeadlessSession.currentBootID
        let changes = active.compactMap { record -> (old: HeadlessSession, new: HeadlessSession)? in
            HeadlessLifecycle.reconciled(record, running: running.contains(record.id), bootID: bootID,
                                         reported: Self.reported(for: record.id), now: now).map { (record, $0) }
        }
        guard !changes.isEmpty else { return }
        _ = try? locked(exclusive: true) {
            var sessions = try readSessions()
            var affected = Set<String>()
            for change in changes {
                if let index = sessions.firstIndex(where: { $0.id == change.old.id }), sessions[index] == change.old {
                    sessions[index] = change.new
                    if change.new.ended != nil { affected.insert(change.new.tabID) }
                }
            }
            var tabs = try readTabs()
            let settled = settle(&tabs, in: sessions, affected)
            try writeSessions(sessions)
            if settled { try writeTabs(tabs) }
        }
    }

    /// What a `start` with `resume` for this record comes to, decided and marked under one lock so two Macs'
    /// panes can't both start it. A record to start is marked starting in this boot, with the conversation it
    /// follows. `before` is the record as it was, for a start that fails to put back.
    func claimResume(_ id: String, running: Set<String>, folder: (HeadlessSession, String) -> String, now: Date = Date()) throws -> (decision: HeadlessLifecycle.Resume, before: HeadlessSession?) {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            let bootID = HeadlessSession.currentBootID
            let conversations = Self.conversations(of: sessions)
            guard let index = sessions.firstIndex(where: { $0.id == id }) else {
                return (HeadlessLifecycle.resumeDecision(record: nil, running: false, bootID: bootID, conversation: id, transcriptExists: false, untouched: false, held: false), nil)
            }
            let before = sessions[index]
            let conversation = conversations[id] ?? id
            // A terminal has no conversation to resume: one a reboot lost starts fresh in its folder.
            let transcript = before.isTerminal
                || TranscriptReader.hasConversation(directory: folder(before, conversation), conversation: conversation)
            let decision = HeadlessLifecycle.resumeDecision(
                record: before, running: running.contains(id), bootID: bootID, conversation: conversation, transcriptExists: transcript,
                untouched: before.isUntouched(conversation: conversation, in: folder(before, conversation)),
                held: !before.isTerminal
                    && HeadlessLifecycle.isHeld(conversation, in: sessions, running: running, conversations: conversations, excluding: id))
            switch decision {
            case .ended(mark: true):
                sessions[index] = before.ending(at: now, reported: conversation)
            case .start, .startFresh:
                sessions[index].starting = true
                sessions[index].bootID = bootID
                sessions[index].started = now
                sessions[index].conversation = conversation
            default:
                return (decision, before)
            }
            try writeSessions(sessions)
            return (decision, before)
        }
    }

    /// A pane of a closed tab `claimReopen` marked starting again, with the record as it was so a start that fails can put it back.
    struct Reopening {
        var record: HeadlessSession
        var before: HeadlessSession
        /// The conversation a Claude pane resumes; nil for a terminal and for a Claude pane that starts fresh.
        var conversation: String?
        /// The conversation a Claude pane nothing was sent in starts fresh under.
        var freshUnder: String?
    }

    enum Reopen {
        /// The tab has an open record: it isn't closed.
        case open
        /// Nothing in it can be started again: no record, or each Claude pane with a transcript has its conversation open elsewhere.
        case nothing
        case claimed([Reopening])
    }

    /// A closed tab's panes that can start again (Claude with a transcript, or untouched and fresh, and not held; every terminal), marked
    /// starting for `by` in one step like `claimResume`. The tab is made for `by`; its mark comes off.
    func claimReopen(_ tab: String, by: String, running: Set<String>, folder: (HeadlessSession, String) -> String, now: Date = Date()) throws -> Reopen {
        try locked(exclusive: true) {
            var sessions = try readSessions()
            var tabs = try readTabs()
            if sessions.contains(where: { $0.tabID == tab && $0.ended == nil }) { return .open }
            guard let layout = HeadlessTabs.closedLayout(of: tab, sessions: sessions, tabs: tabs) else { return .nothing }
            let bootID = HeadlessSession.currentBootID
            let conversations = Self.conversations(of: sessions)
            var claimed: [Reopening] = []
            for id in layout.panes {
                guard let index = sessions.firstIndex(where: { $0.id == id }) else { continue }
                let before = sessions[index]
                var conversation: String?, freshUnder: String?
                if !before.isTerminal {
                    let held = conversations[id] ?? id
                    guard !HeadlessLifecycle.isHeld(held, in: sessions, running: running, conversations: conversations, excluding: id)
                    else { continue }
                    if TranscriptReader.hasConversation(directory: folder(before, held), conversation: held) {
                        conversation = held
                    } else if before.isUntouched(conversation: held, in: folder(before, held)) {
                        freshUnder = held
                    } else {
                        continue
                    }
                }
                var record = before
                (record.ended, record.starting, record.bootID, record.started, record.origin, record.done) = (nil, true, bootID, now, by, nil)
                // Reopening a run's tab is opening it.
                record.runUnopened = nil
                if let conversation { record.conversation = conversation }
                sessions[index] = record
                claimed.append(Reopening(record: record, before: before, conversation: conversation, freshUnder: freshUnder))
            }
            guard !claimed.isEmpty, let kept = layout.pruned(keeping: Set(claimed.map(\.record.id))) else { return .nothing }
            let name = tabs.first { $0.id == tab }?.name ?? sessions.filter { $0.tabID == tab }.compactMap(\.tabName).first
            tabs.removeAll { $0.id == tab }
            tabs.append(HeadlessTab(id: tab, layout: kept, name: name, origin: by))
            try writeSessions(sessions)
            try writeTabs(tabs)
            return .claimed(claimed)
        }
    }

    /// Ends a session by hand (`varnick-peer end`): killed whoever controls it, and its record ended. False
    /// when it neither runs nor has a record.
    func endByHand(_ id: UUID) throws -> Bool {
        let running = Zmx.labels(of: Zmx.sessionName(id)) != nil
        if running { Zmx.killNow(id) }
        let recorded = try markEnded(id.uuidString.lowercased())
        return running || recorded
    }

    /// One line per record for `varnick-peer sessions`: its id, its state (`HeadlessLifecycle.State`), its origin
    /// and folder. A record that can't be judged says "unknown".
    func listing() throws -> [String] {
        reconcile()
        let records = try sessions()
        let running = Self.runningIDs()
        let bootID = HeadlessSession.currentBootID
        let formatter = ISO8601DateFormatter()
        return records.map { record in
            let state = HeadlessLifecycle.state(of: record, running: running.map { $0.contains(record.id) }, bootID: bootID).rawValue
            let ended = record.ended.map { "  ended \(formatter.string(from: $0))" } ?? ""
            return "\(record.id)  \(state)  origin \(record.origin ?? "unknown")  \(record.folder ?? "unknown")\(ended)"
        }
    }
}
