import Carbon
import Combine
import VarnickPeer
import SwiftUI

// What a session that ended leaves behind.
extension LauncherModel {
    /// Keys that are still coming for something that has gone. They are for nobody, least of all the shell that shows next, whose ↩ would run them.
    struct StrayTyping {
        /// When the last of them was typed: a pause of 2 s ends the run, and so do a click and a Varnick shortcut.
        var lastAt: TimeInterval
        /// The rest of a tab's name, over at its ↩ or esc (dropped too). Typing into a pane goes on past them.
        var isName: Bool
    }

    /// Whether this key is more of what was being typed into something that has gone (`strayTyping`), and so goes nowhere.
    func swallowsStrayTyping(_ event: NSEvent) -> Bool {
        // A key a session pressed (`keys`) is not the person's typing, and is never dropped.
        if PanelAccess.shared.isPosted(event) { return false }
        // The ↩ or esc that ended a name, still held down: its repeats are the same press.
        if event.isARepeat, event.keyCode == strayEndKey { return true }
        strayEndKey = nil
        guard var stray = strayTyping else { return false }
        let shortcut = Settings.shared.action(for: event)
        // By the events' own times: an app that stalls must not take its queued keys for a pause.
        if event.timestamp - stray.lastAt > 2 || (shortcut != nil && shortcut != .paste) {
            strayTyping = nil
            return false
        }
        // Other ⌘ keys edit or work the menus and type nothing into a shell; a paste does.
        if event.modifierFlags.contains(.command), shortcut != .paste { return false }
        // The launcher keeps what is typed there. A field in a tab window has no such claim: the person was typing into the pane, so a field that
        // has the keyboard now, such as the address bar of a browser that took over, was only just handed it.
        if !stray.isName {
            guard let surface = surface(for: event.window) else { return false }
            // Said on the pane it would have gone to, and never over another line there.
            if let next = surface.shown?.focused, next.splitRefusal == nil {
                next.showRefusal("That pane closed, so your typing went nowhere. Pause or click to type here.")
            }
        }
        let ends = stray.isName && [kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape].contains(Int(event.keyCode))
        stray.lastAt = event.timestamp
        strayTyping = ends ? nil : stray
        if ends { strayEndKey = event.keyCode }
        return true
    }

    /// A key that goes on to whatever holds the keyboard: remembers the pane it is typed into, or that it is typed into none.
    func noteTyped(_ event: NSEvent) {
        if PanelAccess.shared.isPosted(event) { return }
        let shortcut = Settings.shared.action(for: event)
        if let shortcut, shortcut != .paste { return lastTyped = nil }
        if event.modifierFlags.contains(.command), shortcut != .paste { return }
        guard let window = event.window, let tab = surface(for: window)?.shown else { return lastTyped = nil }
        let holder = window.firstResponder as? NSView
        // An address bar is drawn outside its pane's view and goes with the pane: its field is in no pane's, and neither is the tab's name.
        let inAddress = tab.focused.editingAddress && renamingTab == nil && (holder as? NSTextView)?.isFieldEditor == true
        guard let pane = holder.flatMap({ view in tab.sessions.first { $0.holds(view) } })
            ?? (inAddress || window.firstResponder === window ? tab.focused : nil) else { return lastTyped = nil }
        // ↩ or ctrl-d may be what ends a program: then the pane's end is the person's own doing. A card runs nothing they type.
        let enter = [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode))
        let controlD = Int(event.keyCode) == kVK_ANSI_D && event.modifierFlags.contains(.control)
        lastTyped = (pane.id, event.timestamp, pane.away == nil && (enter || controlD))
    }

    /// A click, or a global key, which no key monitor sees: where the typing goes from here is the person's choice.
    func choseWhereToType() {
        strayTyping = nil
        lastTyped = nil
    }

    func sessionExited(_ session: ClaudeSession, code: Int32?, query prompt: String) {
        guard !quitting, let index = tabs.firstIndex(where: { $0.contains(session) }) else { return }
        let tab = tabs[index]
        // The same for a throwaway session of the Messages checklist's test (`MessagesSetup`).
        if tab.isHiddenRun, session.record.isVoice || session.record.messageCheck == true {
            if !tab.remove(session, focusing: false) {
                closing[tab.id] = nil
                tabs.remove(at: index)
                sessionSelection = min(sessionSelection, max(0, shownTabs.count - 1))
            }
            saveSessions()
            refreshStrips()
            return
        }
        // A run nobody opened ends into its automation's run list: not Recent, not an ended card, not Completed.
        if tab.isHiddenRun, session.record.automation != nil {
            runClosed(session, code: code)
            closing[tab.id] = nil
            tabs.remove(at: index)
            sessionSelection = min(sessionSelection, max(0, shownTabs.count - 1))
            saveSessions()
            return
        }
        // The host's last pane is leaving: the windows its pages opened here go first, so this one then closes the tab as a last pane does.
        if tab.isLastOnHost(session) { closeHereOnlyPanes(of: tab) }
        let held = closing[tab.id]
        // Where the tab is shown, read before it goes: a window's own tab follows the list of tabs (`reconcileWindows`).
        let home = surface(of: tab)
        let wasShown = home.shown === tab
        // Keep it resumable unless it never got a message (shells can't be resumed).
        var record = session.snapshot
        // The name ⌘⇧R gave a one-pane tab is the card's, as on the running card (`SessionBoard.card(for:in:_:)`).
        if record.isClaude, (held?.saved.layout.records.count ?? tab.sessions.count) == 1, let name = tab.name { record.title = name }
        // A tab that ends isn't being renamed any more, on screen or not (the board can end a tab under it). Its name field goes with it, so it
        // lets go of the keyboard now: still holding it, it would keep the hand-over below from the tab that shows next.
        if renamingTab === tab, tab.sessions.count == 1 {
            renamingTab = nil
            home.window?.makeFirstResponder(nil)
            // Not after a close by hand: what the person types next is for the tab that shows.
            if !session.closedByHand, home.window?.isKeyWindow == true {
                strayTyping = StrayTyping(lastAt: ProcessInfo.processInfo.systemUptime, isName: true)
            }
        }
        // A pane closed in a tab that stays open leaves its conversation in the tab's history, with the last title it had. It does not reach
        // Recent: the closed tabs do. A tab on a paired Mac is that Mac's to keep, in its Recent.
        if record.isClaude, !session.isOnPeer, tab.host == nil { hold(record.conversationID, title: record.title, folder: record.directory, in: tab, claiming: false) }
        // A pane on a paired Mac that closes here: that Mac's cached listing of it is stale from now on.
        if record.isClaude, let host = record.host { noteClosed(record, on: host) }
        // A page or a file closed here, in control of the tab: the host closes its own, or the next listing would bring it back (ADR 0034).
        if let host = record.host, !session.runsInZmx, session.endedByUser, !session.endsWithTab, tab.inControl {
            let tabID = tab.id, paneID = record.id
            beginLayoutChange(of: tabID)
            Task { [weak self] in
                await PeerManager.shared.end(pane: paneID, in: tabID, on: host)
                self?.endLayoutChange(of: tabID)
            }
        }
        // Closing that card ends nothing either, but the card's own check finding the session gone may be an end.
        let leavesEnded = record.isClaude && !(session.isViewOfSessionControlledElsewhere && session.endedByUser)
        // Only a card a reboot can fool: a restarted Mac restores its sessions, and its Recent says whether this one closed. Also a pane on a paired
        // Mac whose session ended without this Mac's close: another Mac or device may have marked the tab Done there (ADR 0045), which only its
        // Recent says, so the tab goes into Completed rather than Stopped.
        let waitsForRecent = !session.endedByUser && (session.isViewOfSessionControlledElsewhere || session.opensOnCard || record.host != nil)
        // `/exit`: the person ended it, which a pane in zmx can't tell from its end.
        let quitByHand = session.isClaude && PaneFolder.quitByHand(record.id)
        // What the person is still typing was for this pane, and reaches no other. Not after a close by their own hand, and what they typed into it that
        // ended it is that too: `/exit` in Claude, which its hook tells. Where nothing can tell it, ↩ or ctrl-d counts as theirs: a terminal, a page, a
        // paired Mac's pane, a claude that never got going ("No, exit" at the trust question) or whose hooks can't say (`reportsQuit`).
        if let last = lastTyped, last.pane == session.id {
            let untold = !session.isClaude || session.isOnPeer || session.neverStarted || !session.reportsQuit
            let theirs = session.closedByHand || quitByHand || (last.mayEndIt && untold)
            if !theirs { strayTyping = StrayTyping(lastAt: last.at, isName: false) }
            lastTyped = nil
        }
        // A first message from the box that Claude Code never kept comes back to it (`ClaudeCommand.lostPrompt`). Only the box's own text, `prompt`,
        // which is empty for a pane anything else started: a session, an automation, another Mac. Never the record's, which any of those may have
        // written. Nor one of a conversation the pane has since left.
        let lost = session.isClaude && session.started && !session.isOnPeer && !session.resuming && !prompt.isEmpty && !record.prompt.isEmpty
            && record.conversation == nil
            && ClaudeCommand.lostPrompt(status: code, endedByUser: session.endedByUser, quitByHand: quitByHand, turnDone: PaneFolder.turnDone(record.id),
                                        hasTranscript: session.hasTranscript, turn: PaneFolder.turn(for: record.id)?.turn)
        // Claude gone with a turn unfinished, nobody having asked (it crashed, was killed, or quit mid-turn): its ended card says so. Read now,
        // from the pane's own files; the watch's last reading may be a tick behind. A session on a peer is its host's to read. One whose message
        // comes back to the box has said so there. Ending it by hand asks, mid-turn or with a command left running.
        let midTurn = !lost && !quitByHand && session.isClaude && !session.isOnPeer && !session.endedByUser
            && PaneFolder.turn(for: record.id).map { $0.turn != .waiting && $0.turn != .failed } == true
        // The tab as it was when its closing began, with this pane as it leaves.
        var going = held
        if var kept = held {
            kept.saved.layout = kept.saved.layout.replacing(record)
            kept.leavesEnded = kept.leavesEnded || leavesEnded
            kept.waitsForRecent = kept.waitsForRecent || waitsForRecent
            closing[tab.id] = kept
            going = kept
        }
        defer { saveSessions() }
        // A Claude pane that ended in its first seconds, or without ever getting going (a slow or stalled Mac sees that end long after), says why, and
        // `ClaudeCommand.quickExitPlace` says where. So do a terminal whose shell ended as it started, and a Claude pane at any age whose message
        // was lost.
        let atOnce = session.started && !session.attachedToRunning && Date().timeIntervalSince(session.launchedAt) < 3
        let quick = session.isClaude && session.started && (atOnce || session.neverStarted) && !quitByHand
        // zmx gives no exit status to tell an `exit` by hand from a shell that gave up, so a terminal the person has typed in says nothing.
        let shellDied = session.isShell && atOnce && !session.isOnPeer && !session.endedByUser && !session.typedInto && code != 0
        func place(lastPane: Bool) -> ClaudeCommand.QuickExitPlace? {
            if lost || shellDied { return lastPane ? .prompt : .pane }
            guard quick else { return nil }
            return ClaudeCommand.quickExitPlace(status: code, lastPane: lastPane, endedByUser: session.endedByUser,
                                                restarted: session.restartedAt != nil, resumed: session.resuming, onPeer: session.isOnPeer)
        }
        // What the program printed is not to be had: zmx clears the pane's screen as its session ends, and the session's history goes with it.
        let lostLine = "Claude exited before answering."
        let endedLine = shellDied ? "The shell ended as it started." : quick ? nil : lostLine
        // Says the line: a quick exit's can change once the login shell has answered, any other is as read.
        func say(_ show: @escaping (String) -> Void, _ followsAnswer: @escaping (String) -> Bool) {
            if let endedLine { show(endedLine) } else { sayQuickExit(of: session, code: code, show: show, followsAnswer: followsAnswer) }
        }
        // A lost message that can't come back at once, over what the person is doing elsewhere, is in the box the next time it opens.
        func keepForTheBox() {
            if lost { unsentPrompts.append((prompt, lostLine)) }
        }
        // Other panes remain: focus moves to a neighbour, if the tab is on screen to take it. A pane closed alone marks nothing and
        // leaves no ended card: the tab stays.
        if tab.remove(session, focusing: wasShown) {
            // The tab's card, when it comes, says one of its panes died working, however the last one ends.
            if midTurn { tab.diedWorking = true }
            // Claude from the split picker with no Claude Code installed: the pane is gone at once, so the pane that takes its place says the line,
            // for longer than a refusal shows since it names a page to go to. Only in the tab on screen, and not while the tab is closing. The
            // shell's answer is shown whenever it comes while that pane is still in the tab on screen, even after the first line has timed out.
            keepForTheBox()
            if place(lastPane: false) == .pane, held == nil, wasShown {
                let neighbour = tab.focused
                say({ [weak neighbour] in neighbour?.showRefusal($0, seconds: 15) },
                    { [weak self, weak tab, weak neighbour] _ in
                        guard let self, let tab, let neighbour else { return false }
                        return self.surface(of: tab).shown === tab && tab.contains(neighbour)
                    })
            }
            return
        }

        // The last pane is out: the tab goes to Completed, or is an ended card when it held a Claude pane.
        closing[tab.id] = nil
        tabs.remove(at: index)
        let closed = going ?? ClosingTab(saved: .init(id: tab.id, layout: .leaf(record), focused: record.id, name: tab.name,
                                                      showsFiles: tab.showsFiles ? true : nil),
                                         done: false, leavesEnded: leavesEnded, waitsForRecent: waitsForRecent)
        var saved = closed.saved
        saved.history = tab.history.isEmpty ? nil : tab.history
        if closed.done {
            var done = TabRecord(saved: saved, completedAt: Date())
            if closed.hostHoldsDone { done.hostHoldsDone = true }
            addDone(done)
        } else if closed.leavesEnded, saved.layout.records.contains(where: \.isClaude) {
            var card = TabRecord(saved: saved)
            card.endedMidTurn = midTurn || tab.diedWorking ? true : nil
            addClosed(card, waitsForRecent: closed.waitsForRecent)
        }
        // Done or not, a tab of this Mac that closes is the newest in Recent. One on a paired Mac is in that Mac's Recent, which this one lists.
        // Search finds its sessions under it from now on, written at once rather than at the next sync.
        if tab.host == nil {
            let closedTab = TabRecord(saved: saved)
            addRecent(closedTab)
            HistorySync.keepTabs(SessionTabs.entries(of: closedTab.id, name: closedTab.name, history: closedTab.history, records: closedTab.records),
                                 databasePath: store.path)
        }
        sessionSelection = min(sessionSelection, max(0, shownTabs.count - 1))
        guard wasShown else { return keepForTheBox() }   // a background tab ended
        // A tab window already shows the tab that took its place, or is empty (`reconcileWindows`); the keyboard goes to it if the window has it.
        // Died on startup in a window the person is in: the retry is the launcher over that window, with the prompt kept and why it ended. A tab started from it opens in the window
        // (`searchTarget`). Not while a card is asked, over a launcher already up, which may hold a draft, or from a window the person isn't in.
        if place(lastPane: true) == .prompt, home.window?.isKeyWindow == true, isInCurrentSpace(home), !cardIsUp, !overlayLauncher {
            // The box is this pane's: its own message, if it has one, under its own line. Those kept for other panes wait for later openings.
            let waiting = unsentPrompts
            unsentPrompts = []
            openSearchOverlay(over: home)
            unsentPrompts = waiting
            // A process started again (a restart, or a resume by the host) offers nothing back: the pane's first message was answered long ago,
            // unless it was lost.
            if lost || (session.restartedAt == nil && session.resumedOnHostAt == nil) { query = prompt }
            // The shell's answer replaces the first line, or comes to this same box if an edit has taken that line: never over a newer error
            // or a start on its way.
            let box = boxResets
            say({ [weak self] in self?.sayRunEnded($0) },
                { [weak self] first in
                    guard let self else { return false }
                    return claudeError == first || (claudeError == nil && boxResets == box && peerStarting == nil)
                })
            focusSearchField()
            return
        }
        keepForTheBox()
        if let next = home.shown, home.window?.isKeyWindow == true {
            if !next.focused.keyboardIsInAField(after: session) { next.focus(next.focused) }
            next.focused.takeKeyboard(from: session, in: home.window)
        }
    }

    /// Says the line of a Claude pane that ended in its first seconds or before it got going. Which line is `ClaudeCommand.quickExitLine`'s to say. A missing Claude Code is
    /// said so: read from the shell's "command not found", or, for a pane in zmx, which reports no exit code, from the login shell itself. The shell is
    /// asked whenever its answer would change the line, and the line the answer gives is shown in the first one's place when it differs and
    /// `followsAnswer` (given the first line) says it is still wanted.
    private func sayQuickExit(of session: ClaudeSession, code: Int32?, show: @escaping (String) -> Void, followsAnswer: @escaping (_ first: String) -> Bool) {
        let restarted = session.restartedAt != nil, resumed = session.startedByResuming, onPeer = session.isOnPeer, label = session.label
        // A pane in zmx reports no status, so there is none to show.
        let status = code.map { " (code \($0))" } ?? ""
        func line(shellFindsClaude: Bool?) -> String {
            switch ClaudeCommand.quickExitLine(status: code, restarted: restarted, resumed: resumed, onPeer: onPeer, shellFindsClaude: shellFindsClaude) {
            case .restartFailed: "\"\(label)\" restarted, but Claude exited before it got going\(status)."
            case .resumeFailed: "Couldn't resume \"\(label)\"\(status)."
            case .exited: "Claude exited before it got going\(status)."
            case .notFound: ClaudeCodeState.notFoundLine
            }
        }
        let first = line(shellFindsClaude: nil)
        show(first)
        guard line(shellFindsClaude: true) != line(shellFindsClaude: false) else { return }
        Task { [weak self] in
            guard let self else { return }
            let answered = line(shellFindsClaude: !(await self.textGeneration.claude.claudeIsMissing()))
            guard answered != first, followsAnswer(first) else { return }
            show(answered)
        }
    }

    /// /clear or /resume in a pane: the conversation it left stays in its tab's history, and the one it moved to joins it, from whichever tab
    /// held it (a conversation belongs to the latest tab that held it). Neither reaches Recent.
    func conversationChanged(in pane: ClaudeSession?, left: SessionRecord, now: String) {
        if let pane, let tab = tabs.first(where: { $0.contains(pane) }), tab.host == nil {
            hold(left.conversationID, title: left.title, folder: left.directory, in: tab, claiming: false)
            hold(now, title: pane.record.title, folder: pane.record.directory, in: tab)
            claim(now, for: tab.id)
            // A /rename name outranks Claude's title.
            if left.titleRecord?.name == nil { takeTranscriptTitle(of: left) }
        }
        saveSessions()
    }
}
