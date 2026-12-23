import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Moving the selection and acting on it, and the ! commands.
extension LauncherModel {
    func move(_ delta: Int) {
        switch mode {
        case .prompt:
            let shown = suggestions.count
            if shown > 0 {
                suggestionSelection = max(0, min(shown - 1, suggestionSelection + delta))
            } else {
                // ↓ leaves the prompt line for the first session and ↑ on that one comes back to it.
                let next = (promptSelection ?? -1) + delta
                promptSelection = next < 0 || results.isEmpty ? nil : min(next, results.count - 1)
            }
        case .command:
            commandSelection = max(0, min(commands.count - 1, commandSelection + delta))
        case .spaces:
            commandSelection = max(0, min(spaceRows.count - 1, commandSelection + delta))
        case .sessions:
            if showsSessionList, !showsWelcome { sessionSelection = max(0, min(sessionListCount - 1, sessionSelection + delta)) }
        case .search:
            guard !results.isEmpty else { return }
            selection = max(0, min(results.count - 1, selection + delta))
        }
    }

    func openSelected() {
        // The list is hidden under the welcome card, and ↩ is not for a row nobody can see.
        if showsWelcome { return }
        if showsSessionList {
            let peerTabs = peerListTabs, shown = shownTabs
            if shown.indices.contains(sessionSelection) {
                activate(shown[sessionSelection])
            } else if peerTabs.indices.contains(sessionSelection - peerRowsStart) {
                openPeerTab(peerTabs[sessionSelection - peerRowsStart])
            } else if shownRecent.indices.contains(sessionSelection - recentRowsStart) {
                openRecent(shownRecent[sessionSelection - recentRowsStart])
            }
            return
        }
        guard let r = selected else { return }
        if r.isSession || r.isTab {
            openMatch(r)
            return
        }
        guard let url = URL(string: r.url) else { return }
        NSWorkspace.shared.open(url)
        onDismiss()
    }

    /// ⌘↩: nothing on a session or a tab, which have no link.
    func copySelectedURL() {
        guard let r = selected, !r.isSession, !r.isTab else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(r.url, forType: .string)
        onDismiss()
    }

    func reset() {
        boxResets += 1
        query = ""
        spaceNote = nil
        endSpaceRename()
        claudeError = nil
        store.refreshIfChanged()
    }

    /// ↩ on a `!` command. The launcher stays open on `!listen` and `!record`, so its row shows what happened
    /// (below macOS 26 it beeps).
    func runCommand() {
        let shown = commands
        guard shown.indices.contains(commandSelection) else { return NSSound.beep() }
        run(shown[commandSelection])
    }

    /// A command as ↩ on its row runs it and as a session's `show` runs it (`PanelAccess`); `show` leaves the query alone and passes
    /// `focusing` false when no window of Varnick's has the keyboard.
    func run(_ command: LauncherCommand, clearingQuery: Bool = true, focusing: Bool = true) {
        // The board and Resources are overlays over the window the launcher was up over. `!listen` and `!record` leave the launcher up, and `!transcript` opens a tab, which closes
        // it (`activate`). `!kanban` typed in the launcher's overlay is the board's key (`toggleBoard(from:)`).
        switch command {
        case .listen: Listener.shared.toggle()
        case .record: ScreenRecorder.shared.toggle()
        case .transcript: openTranscript()
        case .kanban:
            if clearingQuery { query = "" }
            toggleBoard(from: overlayAnchor)
        case .resources:
            // Over the window the launcher was up over, else the one that has the keyboard.
            let over = overlaySurface
            if clearingQuery { query = "" }
            showResources(over: over)
        }
    }

    /// `!transcript` and the menu bar: the live transcript pane, in a new tab unless one is open.
    func openTranscript() {
        if let tab = tabs.first(where: { $0.sessions.contains(where: \.isLiveTranscript) }),
           let pane = tab.sessions.first(where: \.isLiveTranscript) {
            activate(tab)
            return tab.focus(pane)
        }
        claudeError = nil
        var record = Self.newRecord(prompt: "", directory: Transcript.directory.path)
        record.liveTranscript = true
        addTab(PaneNode(session: makeSession(record, resuming: false, query: "")))
    }
}
