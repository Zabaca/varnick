import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Files (⌘⇧F).
extension LauncherModel {
    func toggleFiles() {
        guard let tab = activeTab else { return }
        if tab.host != nil {
            // Showing the tree is a layout change: the machine in control asks, and it shows once the host has taken it (`arrange`).
            if let reason = layoutLockReason(of: tab) { return tab.focused.showRefusal(reason) }
            return arrangeOnHost(tab, showing: tab.focused, files: !tab.showsFiles)
        }
        guard !refusesLocalChange(to: tab) else { return }
        setFiles(!tab.showsFiles, in: tab)
    }

    func setFiles(_ shown: Bool, in tab: ClaudeTab) {
        tab.showsFiles = shown
        tab.focus(tab.focused)
        saveSessions()
    }

    /// A file picked in the tree: its pane if this tab already shows it, else a new pane
    /// beside the focused one, or below the newest file pane so files stack in one column.
    func openFile(_ path: String) {
        guard let tab = activeTab else { return }
        if let open = tab.sessions.first(where: { $0.record.file == path }) { return tab.focus(open) }
        if tab.host != nil { return openFileOnHost(path, in: tab) }
        guard !refusesLocalChange(to: tab) else { return }
        addFilePane(path, directory: tab.files.root, to: tab)
    }

    /// The pane for `path` in `tab`: below the newest file pane so files stack in one column, else beside the focused pane.
    func addFilePane(_ path: String, directory: String, to tab: ClaudeTab, id: UUID = UUID()) {
        var record = SessionRecord(id: id, prompt: "", title: "", directory: directory, startedAt: Date(), lastUsed: Date())
        record.file = path
        let session = makeSession(record, resuming: false, query: "")
        if let column = tab.sessions.last(where: \.isFile) {
            tab.add(session, beside: column, .stacked)
            tab.root.leaf(for: session)?.evenStack()
            tab.focus(session)
        } else {
            tab.split(.sideBySide, adding: session)
        }
        saveSessions()
    }

    /// A file picked in the tree of another machine's tab: the machine in control asks the host to open it there, as its own tree does.
    private func openFileOnHost(_ path: String, in tab: ClaudeTab) {
        if let reason = layoutLockReason(of: tab) { return tab.focused.showRefusal(reason) }
        askHost(toStart: PeerStart(id: UUID().uuidString.lowercased(), folder: tab.files.root, prompt: "", kind: .file, file: path),
                in: tab, beside: tab.focused)
    }
}
