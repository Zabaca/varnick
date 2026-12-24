import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// The model and the History sync a launch starts.
extension AppDelegate {
    /// At the app's start (`atLaunch`) a database SQLite calls damaged is moved aside, kept under a name with the time, and a new one started
    /// (`DamagedDatabase`), which the user is told once the launch is done; it would otherwise stop every launch. Any other failure still stops,
    /// and the command-line modes, which may run beside the app, never move it. Saved tabs the model couldn't read are told the same way.
    func makeModel(atLaunch: Bool = false) {
        DatabaseLocation.makeFolder(supportFolder: SupportFolder.url)
        let path = Self.databasePath
        func open() throws -> FavoritesStore {
            try HistorySync.prepare(at: path)
            return try FavoritesStore(path: path)
        }
        let store: FavoritesStore
        var kept: String?
        do {
            store = try open()
        } catch {
            guard atLaunch, DamagedDatabase.isDamaged(at: path) else { fatalError("\(error.localizedDescription). Check VARNICK_DB.") }
            do {
                kept = try DamagedDatabase.moveAside(path)
                NSLog("Varnick: the database at \(path) is damaged (\(error.localizedDescription)): kept as \(kept ?? ""), starting a new one")
                store = try open()
            } catch {
                fatalError("\(error.localizedDescription). Check VARNICK_DB.")
            }
        }

        model = LauncherModel(store: store, embedder: embedder, localReranker: localReranker, textGenerator: textGenerator,
                              embeddingServer: embeddingServer, textGenerationServer: textGenerationServer, claudeCode: claudeCode)
        guard atLaunch else { return }
        // Said once the launch is done, since nothing else on screen says a kept copy exists.
        var notices: [(title: String, text: String)] = []
        if let kept {
            notices.append(("Varnick's search database was damaged",
                            "Varnick kept it as \((kept as NSString).lastPathComponent) in \(((kept as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath) and started a new one. "
                            + "Search fills again from Chrome's history and your Claude Code transcripts; pages Chrome no longer keeps are only in the kept file."))
        }
        if let lost = model.savedTabsNotice { notices.append(lost) }
        if let recovered = model.recoveredTabsNotice { notices.append(recovered) }
        if !notices.isEmpty { DispatchQueue.main.async { Self.say(notices) } }
    }

    /// The launch's notices (`makeModel`), one alert each.
    private static func say(_ notices: [(title: String, text: String)]) {
        NSApp.activate(ignoringOtherApps: true)
        for notice in notices {
            let alert = NSAlert()
            alert.messageText = notice.title
            alert.informativeText = notice.text
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    /// Chrome history into the search database, now and every minute.
    func startHistorySync() {
        Task { [weak self] in
            while let self {
                await self.syncHistory()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        // Embed the archive as soon as the model finishes downloading, semantic search is turned on, Server is chosen, or
        // its address or model is submitted (a Check asked for in Settings).
        settingsSubs.append(embedder.$state.dropFirst().filter { $0 == .ready }
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
        settingsSubs.append(Settings.shared.$semanticSearch.dropFirst().filter { $0 }
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
        settingsSubs.append(Settings.shared.$searchEmbeddingsRunOn.dropFirst().filter { $0 == .server }
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
        settingsSubs.append(embeddingServer.userChecked
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
    }

    /// A request while a sync runs (the model just downloaded, or semantic search was just turned on) runs once more after it.
    func syncHistory() async {
        copyTranscripts()
        guard !syncing else { syncAgain = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            syncAgain = false
            await HistorySync.run(databasePath: model.store.path,
                                  embedder: { [embedder, embeddingServer] in await HistorySync.chosenEmbedder(embedder, server: embeddingServer) },
                                  pullingPeers: true, embedding: { Settings.shared.semanticSearch },
                                  summaries: model.textGeneration.summaryWriter())
            model.rebuildProjectIndex()
            model.applyWrittenTitles()
        } while syncAgain
    }

    /// The paired Macs' transcripts (`TranscriptCopies`), started with each history sync and not behind it: a sync that embeds for minutes must not hold them back.
    /// One pull at a time, so a request while one runs does nothing. A Mac removed here starts a sync at once, so its folder goes with its rows.
    private func copyTranscripts() {
        guard !copying else { return }
        copying = true
        Task {
            await TranscriptCopies.pull()
            copying = false
        }
    }
}
