import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Making, renaming, switching and moving tabs.
extension LauncherModel {
    /// ⌘⇧T: a tab with a plain shell, in the focused pane's folder (else the Claude folder).
    func newTerminalTab() {
        claudeError = nil
        let directory = showsTerminal ? activeSession?.record.directory : nil
        var record = Self.newRecord(prompt: "", directory: directory ?? HomeFolder.madeAndTrusted())
        record.shell = true
        // In the window the key is pressed in.
        addTab(PaneNode(session: makeSession(record, resuming: false, query: "")), in: keySurface)
    }

    /// ⌘⇧R: edit the tab's name in the header.
    func beginRename() {
        // Only the machine in control of a tab renames it: refused here before anything is typed.
        if let tab = activeTab, let reason = layoutLockReason(of: tab) { return tab.focused.showRefusal(reason) }
        keySurface.strip.closeList()
        renamingTab = activeTab
    }

    /// nil cancels; empty clears the custom name.
    func finishRename(_ tab: ClaudeTab, name: String?) {
        guard renamingTab === tab else { return }
        renamingTab = nil
        if let name {
            // Only the machine in control of another machine's tab renames it, and the host keeps the name.
            if let reason = layoutLockReason(of: tab) {
                tab.focused.showRefusal(reason)
                return tab.focus(tab.focused)
            }
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            tab.name = trimmed.isEmpty ? nil : trimmed
            saveSessions()
            arrangeOnHost(tab)
            // At once, not at the next sync: a tab closed before then would lose the name.
            if tab.sessions.count == 1, let only = tab.sessions.first, only.isClaude, !only.isOnPeer {
                HistorySync.keepName(tab.name, ofSession: only.record.conversationID, databasePath: store.path)
            }
            if tab.host == nil {
                HistorySync.keepTabs(SessionTabs.entries(of: tab.id, name: tab.name, history: tab.history, records: tab.root.layout.records),
                                     databasePath: store.path)
            }
        }
        if activeTab === tab { tab.focus(tab.focused) }
    }

    /// Whether a file pane or the file tree is refused: a tab with a pane another machine holds changes only after Take over. The pane says so.
    /// Another machine's tab never comes here: its tree and its file panes are the host's (`toggleFiles`, `openFileOnHost`).
    func refusesLocalChange(to tab: ClaudeTab) -> Bool {
        guard let reason = layoutLockReason(of: tab) else { return false }
        tab.focused.showRefusal(reason)
        return true
    }

    static func newRecord(prompt: String, directory: String) -> SessionRecord {
        SessionRecord(id: UUID(), prompt: prompt, title: "", directory: directory, startedAt: Date(), lastUsed: Date())
    }

    /// A new tab. `id` is the id another machine keeps it under, for a tab that shows its sessions; `awaitsHostTab` is for one told it later. It lands in `surface`
    /// (a `tab_open`'s: the caller's window), else, shown, in the window the launcher was brought up for (`searchTarget`), else where `landingWindow` says (`Stage.landing`): the key
    /// window of the current Space, its first, or a new one on the main display. A run nobody has opened takes no window until it is shown (`home(_:)`).
    @discardableResult
    func addTab(_ root: PaneNode, focused: ClaudeSession? = nil, name: String? = nil, id: UUID? = nil, awaitsHostTab: Bool = false,
                        show: Bool = true, in surface: TabSurface? = nil) -> ClaudeTab {
        let tab = makeTab(root, id: id, focused: focused, name: name)
        tab.awaitsHostTab = awaitsHostTab
        let wanted = surface ?? (show ? searchTarget : nil)
        // Not for a run nobody has opened (`ClaudeTab.isHiddenRun`): such a tab is homed when it is shown.
        tab.windowID = tab.isHiddenRun ? nil : landingWindow(wanted: wanted, quietly: !show).id
        if show { searchTarget = nil }
        tabs.append(tab)
        if show { activate(tab) } else { showIfAlone(tab) }
        saveSessions()
        return tab
    }

    func makeTab(_ root: PaneNode, id: UUID? = nil, focused: ClaudeSession? = nil, name: String? = nil,
                         history: [HeldConversation] = []) -> ClaudeTab {
        let tab = ClaudeTab(root: root, id: id ?? UUID(), focused: focused, name: name, history: history)
        tab.onChange = { [weak self, weak tab] in
            self?.saveSessions()
            if let tab { self?.arrangeOnHost(tab) }
        }
        tab.layoutLock = { [weak self, weak tab] in tab.flatMap { self?.layoutLockReason(of: $0) } }
        // The first time the user focuses a pane a session opened, it is theirs: `pane_close` refuses it from then on.
        tab.onFocus = { [weak self] pane in self?.userTook(pane) }
        tab.onMove = { [weak self, weak tab] moved, change in
            if let self, let tab { self.movePane(moved, in: tab, change) }
        }
        tab.paneDrag.isBlocked = { [weak self] in self?.pendingSplit != nil || self?.pendingMove != nil || self?.askingRestart == true || self?.askingQuit == true }
        // Past the tab's panes the drag reads the screen: another tab in any window of the Space, a strip, a window of its own (`PaneDragAcross.swift`).
        tab.paneDrag.reaching = { [weak self, weak tab] moved in
            guard let self, let tab else { return .own }
            return self.paneDragReach(moved, from: tab)
        }
        tab.paneDrag.landing = { [weak self, weak tab] moved, reach in
            if let self, let tab { self.paneDragLand(moved, from: tab, over: reach) }
        }
        tab.paneDrag.leaving = { [weak self] in self?.paneDragLeft() }
        // Keeps the tab as it is, for Completed or an ended card; Done has done so already.
        tab.onClosing = { [weak self, weak tab] in
            guard let self, let tab, self.closing[tab.id] == nil else { return }
            self.closing[tab.id] = ClosingTab(saved: tab.saved, done: false)
        }
        tab.onEnding = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.endOnHost(tab)
        }
        return tab
    }

    /// Drag to reorder: drops the tab into `gap` (0 before the first tab, `tabs.count` after the
    /// last). The Tabs-list highlight stays on the same tab; `activeTab` and `renamingTab` are
    /// references, so they already follow.
    func moveTab(_ tab: ClaudeTab, toGap gap: Int) {
        guard let from = tabs.firstIndex(where: { $0 === tab }), gap != from, gap != from + 1,
              (0...tabs.count).contains(gap) else { return }
        let shown = shownTabs
        let selected = shown.indices.contains(sessionSelection) ? shown[sessionSelection] : nil
        surface(of: tab).strip.keepRunByIndex()
        tabs.move(fromOffsets: [from], toOffset: gap)
        if let selected, let i = shownTabs.firstIndex(where: { $0 === selected }) { sessionSelection = i }
        saveSessions()
    }

    /// Shows a tab where it is: in its tab window (one with none is given one: `home(_:)`), which comes forward with the keyboard in the tab's focused pane unless `bringing` is off (the
    /// tab on screen that ended, a session's `show`). The one way to show a tab: nothing may set a surface's `shown` any other way (where-it-breaks, Windows).
    /// It closes the overlay over it (the launcher, the board, Settings, Resources), unless the tab only became the one underneath (`keepingBoard`: the tab on screen ended). `keepingPickers`
    /// leaves the pickers, the strip's list and the keyboard as they are (a neighbour showing because another machine's move emptied its tab).
    func activate(_ tab: ClaudeTab, keepingBoard: Bool = false, bringing: Bool = true, keepingPickers: Bool = false) {
        // A run nobody had opened is an ordinary tab from the moment it is shown.
        if tab.isHiddenRun { runOpened(tab) }
        if !keepingPickers {
            pendingSplit = nil
            pendingMove = nil
        }
        let home = self.home(tab)
        if !keepingPickers { home.strip.closeList() }
        // A tab picked in an overlay shows where it lives: the overlay closes below, the keyboard going to that window.
        home.shown = tab
        // A tab in a window of another Space switches there first (the overlay closes with the switch), then comes forward where it is. A session's `show` never does: it is refused.
        if bringing, !sessionIsChangingView { switchSpace(toShow: home) }
        if bringing, !keepingBoard, !sessionIsChangingView { closeSearchOverlay(keying: home) }
        // A session's `show` never takes the keyboard (`sessionIsChangingView`).
        if bringing, !sessionIsChangingView { bringForward(home) }
        if !keepingPickers { tab.focus(tab.focused) }
        // Another machine's tab is brought up to date as it is shown, and then every few seconds while it shows.
        if tab.host != nil { Task { await followShownHostTab() } }
    }

    /// ⌘⇧[ / ⌘⇧]: previous / next tab of the strip, wrapping. From search it opens the last (or first) tab.
    func cycleSession(_ delta: Int) {
        // The strip of the window the keyboard is in: ⌘⇧[ and ⌘⇧] step through that window's tabs only.
        let tabs = keySurface.strip.tabs
        guard !tabs.isEmpty else { return }
        guard let active = activeTab, let i = tabs.firstIndex(where: { $0 === active }) else {
            activate(delta < 0 ? tabs[tabs.count - 1] : tabs[0])
            return
        }
        activate(tabs[(i + delta + tabs.count) % tabs.count])
    }

    /// ⌘1 to ⌘9: shows the nth tab of the strip of the window the keyboard is in, as drawn, through `activate` as ⌘⇧[ and ⌘⇧] do; ⌘9 is the last tab (`TabNumber.index`). False when there is
    /// no such tab, so the key is not taken.
    func goToTab(number: Int) -> Bool {
        let tabs = keySurface.strip.tabs
        guard let index = TabNumber.index(of: number, count: tabs.count) else { return false }
        activate(tabs[index])
        return true
    }

    /// A pane's tab, with focus on that pane.
    func showPane(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.sessions.contains { $0.id == id } }),
              let pane = tab.sessions.first(where: { $0.id == id }) else { return }
        activate(tab)
        tab.focus(pane)
    }

    /// ↩ on a board card: the tab, with focus on `pane` when it has one of that id (the card's most urgent session).
    func showTab(_ id: UUID, focusing pane: UUID? = nil) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        activate(tab)
        if let pane, let session = tab.sessions.first(where: { $0.id == pane }) { tab.focus(session) }
    }
}
