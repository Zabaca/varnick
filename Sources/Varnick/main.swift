import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// `Varnick --peer <base64 request>` is what a peer Mac runs over SSH (`PeerRelay` in VarnickPeer, with
// this Mac's side in `MacPeerHost`): it prints one reply and exits, except `attach`, which becomes zmx's
// client, and `watch`, which writes frames until its channel or the session ends. It runs before anything
// of the app starts (the relay writes no saved state, see `PeerRelay`; only its own note of how far it read each transcript's teammates).
if let i = CommandLine.arguments.firstIndex(of: "--peer"), i + 1 < CommandLine.arguments.count {
    TranscriptReader.keepTeamLedgers()
    exit(PeerRelay.run(CommandLine.arguments[i + 1], host: MacPeerHost()))
}

// `Varnick --mcp --pane <id> [--screen] [--panel] [--automations] [--panes] [--notify]` is the MCP server every Claude pane starts, with the sets `ClaudeSession.launchClaude` names
// (`ScreenMCP`): JSON-RPC on standard input and output, each tool call one line on the peer socket. The arguments name the sets of tools
// it lists (the screen tools when none is named). It never reads or acts. Like `--peer`, it runs before anything of the app starts, and
// it exits when its input ends.
if CommandLine.arguments.contains("--mcp") {
    let pane = CommandLine.arguments.firstIndex(of: "--pane").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil } ?? ""
    exit(ScreenMCP.run(pane: pane, sets: ScreenMCP.Sets(arguments: CommandLine.arguments)))
}

// `Varnick --channel --pane <id>` is the channel server of the plugin Varnick loads into a Claude pane while Messages between sessions is on (option 01 of
// `sessions-cant-reach-each-other-reliably`; `ChannelPlugin`, `ChannelServer` in VarnickPeer): JSON-RPC on standard input and output that lists no tools
// and pushes each message queued in the pane's folder. It never reads or acts on anything else. Like `--mcp` it runs before anything of the app starts.
if CommandLine.arguments.contains("--channel") {
    let pane = CommandLine.arguments.firstIndex(of: "--pane").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
    guard let pane, let id = UUID(uuidString: pane) else {
        FileHandle.standardError.write(Data("error: --channel needs --pane <id>\n".utf8))
        exit(2)
    }
    exit(ChannelServer.run(pane: id))
}

// `$VARNICK_APP_MESSAGE --app-message [--to <pane id>] [--port <n> --address <a>] [--guest]` is the call a custom app's server has (option 02 of `apps-cant-message-their-session`;
// `AppMessage.command`): the text on standard input goes to the Claude session the app's pane was split from, or to the one `--to` names, and one line says what happened. Like `--mcp` it runs before anything of the app starts. Exit 0: sent;
// 1: refused; 2: Varnick isn't answering.
if CommandLine.arguments.contains("--app-message") {
    exit(AppMessage.command(arguments: CommandLine.arguments, environment: ProcessInfo.processInfo.environment, input: AppMessage.readInput,
                            ask: { PeerSocket.request($0, timeout: AppMessage.commandTimeout) }, isAnswering: PeerSocket.isAnswering, write: { print($0) }))
}

// `$VARNICK_APP_SECRET --app-secret --dest <name> [--describe] [--port <n> --address <a>] [--guest]` is the call an app's server makes for a secret field (ADR 0060;
// `AppSecretCommand`): with `--describe` it says what the destination is, and without, the value on standard input goes to the destination, from this process, once the
// running Varnick gave the go; the value is never sent to the running Varnick or to a session. One line of JSON. Like `--mcp` it runs before anything of the app starts.
// Exit 0: ready, or stored; 1: refused; 2: Varnick isn't answering.
if CommandLine.arguments.contains("--app-secret") {
    exit(AppSecretCommand.run(arguments: CommandLine.arguments))
}

// `$VARNICK_APP_SHOW --app-show --session <pane id> --port <n> --address <a>` is the call an app's server makes when the user clicks a session's name on its page (ADR 0062;
// `AppShow`): the running Varnick brings up that session's tab, or asks the paired Mac the click was made on to. Like `--mcp` it runs before anything of the app starts. Exit 0: brought up; 1: refused or not confirmed; 2: Varnick isn't answering.
if CommandLine.arguments.contains("--app-show") {
    exit(AppShow.command(arguments: CommandLine.arguments, environment: ProcessInfo.processInfo.environment, ask: { PeerSocket.request($0, timeout: AppShow.commandWait) },
                         isAnswering: PeerSocket.isAnswering, write: { print($0) }))
}

// `Varnick --sync` runs one History sync into the database (VARNICK_DB, else the support folder's) and exits (to build a test database
// for --search). Without VARNICK_DB it refuses while the default database doesn't exist, as `--search`, `--ask` and `--search-eval` do.
// With `--peers` it also reads the paired Macs' session rows and one reply of their pages (the next run
// continues from the cursor kept in that database) into it, over SSH. With `--summaries <n>` it also writes up to n block summaries and up to n
// titles for sessions with no name of their own.
if CommandLine.arguments.contains("--sync") {
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let path = AppDelegate.databasePath
        Task { @MainActor in
            do { try HistorySync.prepare(at: path) } catch { fatalError("\(error.localizedDescription). Check VARNICK_DB.") }
            let embedder = Embedder()
            let server = ModelServerState.forEmbeddings()
            // With `--summaries <n>`, also writes up to n block summaries (ADR 0050) and n titles (ADR 0051), by Text generation's choice; the
            // app writes `HistorySync.summariesPerSync` and `HistorySync.titlesPerSync` in a sync.
            var summaries: HistorySync.SummaryWriter?
            if let at = CommandLine.arguments.firstIndex(of: "--summaries"), at + 1 < CommandLine.arguments.count,
               let count = Int(CommandLine.arguments[at + 1]) {
                let claudeCode = ClaudeCodeState()
                if Settings.shared.activeTextGeneration.runOn == .claude { await claudeCode.checkLogin() }
                summaries = TextGeneration(local: TextGenerator(), server: ModelServerState.forTextGeneration(), claude: claudeCode)
                    .summaryWriter(limit: count, titleLimit: count)
            }
            // On this Mac it embeds either way, as it always did; with Server it sends only while Semantic search is on.
            await HistorySync.run(databasePath: path, embedder: { await HistorySync.chosenEmbedder(embedder, server: server) },
                                  pullingPeers: CommandLine.arguments.contains("--peers"),
                                  embedding: { Settings.shared.activeEmbeddings.runOn == .local || Settings.shared.semanticSearch },
                                  summaries: summaries)
            exit(0)
        }
        RunLoop.main.run()
    }
}

// `Varnick --hook-settings` prints the `--settings` value claude is started with, to run the hooks' shell by hand.
if CommandLine.arguments.contains("--hook-settings") {
    print(ClaudeCommand.hookSettings())
    exit(0)
}

// `Varnick --search "query"` prints the hybrid results of a `?` search for it (it adds the `?`) and exits (debugging / ranking checks).
if let i = CommandLine.arguments.firstIndex(of: "--search"), i + 1 < CommandLine.arguments.count {
    let query = CommandLine.arguments[i + 1]
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        delegate.makeModel()
        delegate.model.query = LauncherModel.searchPrefix + query
        Task { @MainActor in
            while delegate.model.semanticStatus == .pending || delegate.model.rerankStatus == .pending { try? await Task.sleep(for: .milliseconds(20)) }
            let args = CommandLine.arguments
            if let j = args.firstIndex(of: "--json") {
                let n = j + 1 < args.count ? Int(args[j + 1]) ?? 20 : 20
                let rows = delegate.model.results.prefix(n).map {
                    ["title": $0.title, "source": $0.source, "tags": $0.tags,
                     "description": $0.description, "url": $0.url]
                }
                let data = try! JSONSerialization.data(withJSONObject: rows)
                print(String(data: data, encoding: .utf8)!)
            } else {
                let m = delegate.model!
                print("semantic: \(m.semanticStatus)\(m.semanticStatus == .ok ? " (\(m.semanticVia.map { "\($0)" } ?? "-"))" : "")  rerank: \(m.rerankStatus)  relevant: \(m.relevantCount.map(String.init) ?? "-")")
                // Sessions lead, then pages; sessions carry no relevance, since they never reach the reranker.
                for (n, r) in m.results.prefix(m.sessionCount + 10).enumerated() {
                    let rel = r.relevance.map { String(format: "%.2f", $0) } ?? "  - "
                    let similarity = r.similarity.map { String(format: "%.3f", $0) } ?? "  -  "
                    print(String(format: "%2d  %@  %@  %-7@ %-10@ %@", n + 1, rel, similarity, r.source, "\(r.match)", r.title))
                }
                // Every session's similarity, cutoff or not, to tune the cutoff by. Nothing is open in a pane here, so no session is left
                // out of the best one.
                if let (vector, _) = try? await m.embedQuery(query.trimmingCharacters(in: .whitespaces)) {
                    let sessions = m.store.semantic(vector, limit: 8).sessions
                    let cutoff = RelevanceSearch.sessionFloor(sessions, promoted: [])
                    print(String(format: "sessions by meaning, cutoff %.3f (best less %.2f, at least %.2f):", cutoff,
                                 RelevanceSearch.sessionSimilarityMargin, RelevanceSearch.sessionSimilarityMinimum))
                    for s in sessions {
                        print(String(format: "    %.3f %@ %@", s.score, s.score >= cutoff ? "shown" : "     ", m.store.fetch(s.id)?.title ?? ""))
                    }
                }
            }
            exit(0)
        }
        RunLoop.main.run()
    }
}

/// `--generate` reads a file of text, prints what `run` returns and exits, following Text generation's choice.
/// Nothing is downloaded, a server is asked straight away with no Check, and Claude Code is called with no fallback.
func runTextCommand(_ run: @escaping @MainActor (String, any TextGenerating, String) async throws -> String) {
    guard let i = CommandLine.arguments.firstIndex(of: "--generate"), i + 1 < CommandLine.arguments.count else { return }
    MainActor.assumeIsolated {
        Task { @MainActor in
            guard let text = try? String(contentsOfFile: CommandLine.arguments[i + 1], encoding: .utf8) else {
                print("Can't read \(CommandLine.arguments[i + 1])")
                exit(1)
            }
            let active = Settings.shared.activeTextGeneration
            let generator: any TextGenerating
            let place: String
            switch active.runOn {
            case .claude:
                generator = ClaudeCodeState()
                place = "Claude Code"
            case .local:
                let local = TextGenerator()
                guard local.isReady else { print("Text generation isn't installed: \(local.state)"); exit(1) }
                generator = local
                place = "this Mac"
            case .server:
                guard let name = ModelServer.name(of: active.address) else {
                    print("Text generation has no server address: set one in Settings › Models, or VARNICK_TEXT_GENERATION=<address>")
                    exit(1)
                }
                generator = ServerGenerator(address: active.address, model: active.model, timeout: 60)
                place = "the server \(name)"
            }
            do {
                print(try await run(text, generator, place))
                exit(0)
            } catch {
                print("Failed: \(error.localizedDescription)")
                exit(1)
            }
        }
        RunLoop.main.run()
    }
}

// `Varnick --generate <file>` sends the file's text as one user message and prints the reply, where it was made and the times:
// the load too on this Mac, which a server doesn't have. With Claude Code: the shell read, and the call split into `bun`'s start, the
// time to the result and the API's share, which says whether a deadline or a warm helper is worth it.
runTextCommand { text, generator, place in
    let clock = ContinuousClock()
    var times = ""
    if let local = generator as? TextGenerator {
        times = "load \(try await clock.measure { _ = try await local.loaded() }), "
    }
    // The login shell is read once, here, as at launch.
    if let claude = generator as? ClaudeCodeState {
        times = "shell \(await clock.measure { _ = await claude.environment() }), "
    }
    var reply = ""
    let generation = try await clock.measure { reply = try await generator.generate(text, maxTokens: 512) }
    var split = ""
    if let outcome = (generator as? ClaudeCodeState)?.lastOutcome {
        split = " (start-up to the request read \(outcome.startup.map { "\($0)" } ?? "-"), start to the result \(outcome.total), "
            + "API \(outcome.apiMs.map { String(format: "%.0f ms", $0) } ?? "-"))"
    }
    return "\(reply)\nmade on \(place): \(times)generation \(generation)\(split)"
}

// `Varnick --ask <file>` treats the file's text as a spoken request (what follows "Hey Varnick") and prints what each of its
// steps did and took, without speaking (see SpokenCommand). `--restart-after <seconds>` first runs the request's first half and
// cancels it after that long, as more speech does in the app. `--app <name>` reads that app's focused window for a request about
// the screen, and `--draw` also shows the arrow for 8 s (ADR 0019). `--at <ISO 8601 date and time>` asks it at that moment, to tune time
// words on fixed sessions. Request files are personal: keep them out of the repo.
if let i = CommandLine.arguments.firstIndex(of: "--ask"), i + 1 < CommandLine.arguments.count {
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        delegate.makeModel()
        let restartAfter = CommandLine.arguments.firstIndex(of: "--restart-after")
            .flatMap { $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil }
        let app = CommandLine.arguments.firstIndex(of: "--app")
            .flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        let draw = CommandLine.arguments.contains("--draw")
        var now = Date()
        if let at = CommandLine.arguments.firstIndex(of: "--at") {
            guard at + 1 < CommandLine.arguments.count, let date = ISO8601DateFormatter().date(from: CommandLine.arguments[at + 1]) else {
                print("--at needs an ISO 8601 date and time with its offset, such as 2026-10-14T15:00:00-07:00")
                exit(1)
            }
            now = date
        }
        Task { @MainActor in
            // The login shell is read once, here, as at launch, so it doesn't land in the first request's figure.
            if Settings.shared.activeTextGeneration.runOn == .claude { await delegate.claudeCode.checkLogin() }
            // The project scan and the index built from it, which the app has long done by its first request.
            await delegate.model.projectIndexReady()
            exit(await SpokenCommand.run(file: CommandLine.arguments[i + 1], restartAfter: restartAfter, app: app, draw: draw,
                                         now: now, model: delegate.model))
        }
        RunLoop.main.run()
    }
}

// `Varnick --embed-reference` prints the reference vectors from this Mac's model, and `Varnick --embed-check <address> [model]`
// checks a model server against the shipped ones (see EmbedCommands). Both exit before anything of the app starts.
if CommandLine.arguments.contains("--embed-reference") {
    MainActor.assumeIsolated {
        Task { @MainActor in exit(await EmbedCommands.reference()) }
        RunLoop.main.run()
    }
}
if let i = CommandLine.arguments.firstIndex(of: "--embed-check") {
    MainActor.assumeIsolated {
        Task { @MainActor in exit(await EmbedCommands.check(Array(CommandLine.arguments.dropFirst(i + 1)))) }
        RunLoop.main.run()
    }
}

// `Varnick --rerank-eval <checkpoint> <eval> <reference> [<output>] [--max-diff <bar>]` checks the local relevance model against
// Python's scores (see RerankEval) and exits.
if let i = CommandLine.arguments.firstIndex(of: "--rerank-eval") {
    MainActor.assumeIsolated {
        Task { @MainActor in
            exit(await RerankEval.run(Array(CommandLine.arguments.dropFirst(i + 1))))
        }
        RunLoop.main.run()
    }
}

// `Varnick --search-eval <terms> <output>` scores the app's own search on real search terms (see SearchEval) and exits.
if let i = CommandLine.arguments.firstIndex(of: "--search-eval") {
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        delegate.makeModel()
        Task { @MainActor in
            exit(await SearchEval.run(Array(CommandLine.arguments.dropFirst(i + 1)), model: delegate.model))
        }
        RunLoop.main.run()
    }
}

// The descriptors the engine's private DevTools pipe uses (ADR 0064), taken before this launch opens anything.
EnginePipe.shared.reserve()

// The app's start, in this order (where-it-breaks, One Varnick per account): the log, the move offer, the bundle id check, the lock.
// Every mode above has exited. In Varnick.app, standard output and error go to the log first, so every line below lands there; only
// here, since the relay, the MCP server and the command-line modes above write their reply to standard output. The log lives in
// `~/Library/Logs`, outside the support folder.
let appLog = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Varnick.log")
if ResourceFolder.current.inBundle {
    InstalledApp.redirectOutput(to: appLog)
    // A translocated app runs from a temporary path, and one off a disk image from a volume, that are gone at the next launch: offer
    // the move before the peer link or the Phone page can point at either.
    if let executable = Bundle.main.executableURL,
       let situation = MoveToApplications.situation(executablePath: executable.path, bundle: Bundle.main.bundleURL) {
        offerMoveToApplications(situation)
    }
}

// Without the embedded Info.plist the settings domain is the executable's name, not Varnick's: a build by plain `swift build` would
// start with none of the Mac's settings and a new peer id, beside the same support folder. Nothing above has read `Settings.shared`.
if Bundle.main.bundleIdentifier == nil {
    stopStart("error: this binary has no bundle id (the embedded Info.plist), so its settings domain is unknown. Build it with make build.")
}

// One Varnick per account. The relay, the MCP server and the command-line modes have exited by here, so they never take it.
if let refusal = AccountLock.refusal(AccountLock.acquire(
    in: SupportFolder.url, pid: getpid(),
    executable: Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? CommandLine.arguments[0])) {
    stopStart(refusal)
}

// The log is turned over past its size at the start, once this Varnick holds the lock, and each hour (`LogRotation`), when it is this Varnick's
// standard error: the app's own redirect above, or launchd's for a checkout. One started from a terminal leaves it alone.
LogRotation.rotateStandardError(appLog)
Timer.scheduledTimer(withTimeInterval: LogRotation.interval, repeats: true) { _ in LogRotation.rotateStandardError(appLog) }

MainActor.assumeIsolated {
    let app = VarnickApplication.shared
    // Off unless the `cursorTrace` default is set (CursorTrace.swift).
    CursorTrace.start()
    let delegate = AppDelegate()
    app.delegate = delegate
    // Banners for notices come from the installed app alone (`NoticeBanners`). The delegate is set here, before the app finishes launching, so a click that launched it is
    // received; nothing here asks macOS for a permission.
    if ResourceFolder.current.inBundle {
        NoticeBanners.shared.onClick = { [weak delegate] pane in delegate?.openBannerPane(pane) }
        NoticeBanners.shared.start()
    }
    // The app's own copy of the custom-apps skill, linked for Claude Code as `make skill-link` does for a checkout. The tasks skill, which an earlier
    // build linked the same way, is gone: its link into an app's copy is removed, so Claude Code isn't left a skill that points nowhere.
    if ResourceFolder.current.inBundle {
        let skills = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/skills", isDirectory: true)
        InstalledApp.unlinkRetiredSkill("tasks", in: skills)
        for name in ["custom-apps"] {
            let skill = ResourceFolder.current.folder.appendingPathComponent("skills/\(name)", isDirectory: true)
            guard FileManager.default.fileExists(atPath: skill.path) else { continue }
            let outcome = InstalledApp.linkSkill(name, in: skills, to: skill)
            if case .failed(let reason) = outcome { NSLog("Varnick: the \(name) skill link failed: \(reason)") }
        }
    }
    app.setActivationPolicy(.accessory) // no Dock icon
    app.run()
}
