import Foundation
import SwiftUI
import VarnickPeer

/// What happens while the saved tabs can't be written (a full disk), and at the launch after (`docs/agents/where-it-breaks.md`, "Saved
/// state"). A pane opened meanwhile runs in zmx and the file has never heard of it. So it is said on screen and in the log, the write is tried
/// again until one works, and until then each such pane's record is kept on its zmx session, in the daemon's memory, where the next launch
/// finds it and gives the session its tab back.
extension LauncherModel {
    private static let retryEvery: TimeInterval = 3

    /// A save that didn't happen.
    func noteUnsaved(_ error: Error) {
        if saveProblem == nil {
            NSLog("Varnick: couldn't save the tabs, trying again until it works: \(error.localizedDescription)")
            saveRetry = Timer.scheduledTimer(withTimeInterval: Self.retryEvery, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveSessions() }
            }
        }
        if saveProblem != error.localizedDescription { saveProblem = error.localizedDescription }
        keepRecordsOnSessions()
    }

    /// A save that happened, with the panes it wrote: the file is what a launch reads again, and the records come off the sessions.
    func noteSaved(_ panes: Set<UUID>) {
        writtenPanes = panes
        let kept = Array(recordsOnSessions.keys)
        recordsOnSessions = [:]
        if !kept.isEmpty { sessionRecords.async { for id in kept { Zmx.setUnsavedRecord(id, nil) } } }
        guard saveProblem != nil else { return }
        NSLog("Varnick: the tabs are saved again")
        saveRetry?.invalidate()
        saveRetry = nil
        saveProblem = nil
    }

    /// Puts on each zmx session the file doesn't have its pane's record, as it is now. A pane whose program hasn't started has no session
    /// yet: the next try, a few seconds on, has it.
    private func keepRecordsOnSessions() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        for tab in tabs where tab.host == nil {
            let owned = Set(tab.sessions.filter(\.ownsZmxSession).map(\.id))
            for var record in tab.saved.layout.records where owned.contains(record.id) && !writtenPanes.contains(record.id) {
                // The first prompt is never sent again; a title falls back on its start.
                let id = record.id
                record.prompt = String(record.prompt.prefix(500))
                guard let data = try? encoder.encode(record), recordsOnSessions[id] != data else { continue }
                sessionRecords.async { [weak self] in
                    guard Zmx.setUnsavedRecord(id, data) else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.recordsOnSessions[id] = data } }
                }
            }
        }
    }

    /// The tabs of the zmx sessions that carry a record and that no restored pane has: one each, at launch.
    func unsavedTabs() -> [ClaudeTab] {
        guard Zmx.isAvailable else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let records = Zmx.unsavedRecords(except: writtenPanes).compactMap { found in
            (try? decoder.decode(SessionRecord.self, from: found.record)).flatMap { $0.id == found.id && $0.host == nil ? $0 : nil }
        }.sorted { $0.startedAt < $1.startedAt }
        guard !records.isEmpty else { return [] }
        NSLog("Varnick: \(records.count) running sessions the saved tabs don't have were given tabs again")
        let one = records.count == 1
        recoveredTabsNotice = ("Varnick brought back \(records.count) session\(one ? "" : "s")",
                               "\(one ? "It was" : "They were") opened while Varnick couldn't save its tabs, and \(one ? "is" : "are") still running: "
                               + "\(one ? "it has a tab" : "each has a tab of its own") again.")
        // Beside the tabs that did come back. With none, `homeSavedStrays` makes them a window.
        let window = tabs.last { $0.windowID != nil }?.windowID
        return records.map { record in
            recordsOnSessions[record.id] = Data()   // on its session still: taken off once a save works
            let tab = makeTab(node(.leaf(record)))
            tab.windowID = window
            return tab
        }
    }
}

/// The line under a tab window's header while the tabs can't be saved.
struct UnsavedBar: View {
    let reason: String

    var body: some View {
        Text("Your tabs aren't being saved. \(reason) Varnick keeps trying.")
            .font(.system(size: 12))
            .foregroundStyle(.black)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.orange)
    }
}
