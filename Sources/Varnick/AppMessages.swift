import Darwin
import Foundation
import VarnickPeer

// App messages (option 02 of `apps-cant-message-their-session`), the running Varnick's half: a custom app's server hands Varnick a text for the Claude session its
// pane was split from, by the command `VARNICK_APP_MESSAGE` names, and Varnick queues it as `send` does. What the text is, the user's word, a request or a guest's
// note, is Varnick's finding from the door it came in by (which process holds the other end of the connection the page's request used), never the app's; from the
// user's door it is the user's word for Scratch from Varnick's catalog with no switch, and for any other app only once the user marked it (ADR 0059). The rules
// and the page's words are `AppMessage` (Packages/VarnickPeer), checked by `make check-messages`; the rules are in docs/agents/where-it-breaks.md, Messages between
// sessions.

/// One request line on the user-only socket. It has no `op`, like a screen, panel or automation request, so the peer relay refuses it and no paired Mac
/// or device can send one; its own `appMessage` key is how the app tells it from the others.
struct AppMessageRequest: Codable {
    /// The version of this request: a command from another launch is told to run again.
    var appMessage: Int
    /// The app's own pane, from its environment.
    var pane: String
    var text: String
    /// The client port of the connection the text came in on, as the app's server saw it. Optional: none, or a connection nobody can be found to hold, is a guest's note.
    var port: Int?
    /// The address that connection came from, as the app's server saw it (`127.0.0.1`, `::1`): the near end of the connection is looked for by its family too, so a
    /// connection to the app's port over IPv6 is never taken for one over IPv4. Without it the connection is not looked for.
    var address: String?
    /// The app says the text is a guest's. It can lower a message, never raise it.
    var guest: Bool?

    static let version = 1
}

/// Just the version of an app-message request, read before the rest.
struct AppMessageRequestHead: Decodable {
    var appMessage: Int?
}

enum AppMessageMCP {
    static func requestLine(pane: String, text: String, port: Int?, address: String? = nil, guest: Bool) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let request = AppMessageRequest(appMessage: AppMessageRequest.version, pane: pane, text: text, port: port, address: address, guest: guest ? true : nil)
        return (try? encoder.encode(request)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

// MARK: The command

/// `$VARNICK_APP_MESSAGE --app-message [--port <n> --address <a>] [--guest]`: the one call an app's server has. The text is on standard input, the app's own pane id is
/// `VARNICK_PANE_ID`. One line on standard output; exit 0 when the text was sent, 1 when it was refused, 2 when Varnick isn't answering. It runs on the machine the app
/// runs on, which is the tab's host, where the session the app was split from runs too, so nothing crosses machines.
enum AppMessageCommand {
    /// How long it waits for the running Varnick: delivery waits up to `SessionMessage.turnWait` for a waiting session's turn to start.
    static let timeout: TimeInterval = 15

    static func run(arguments: [String], environment: [String: String] = ProcessInfo.processInfo.environment,
                    input: () -> Data = readInput, ask: (String) -> String? = { PeerSocket.request($0, timeout: timeout) },
                    isAnswering: () -> Bool = PeerSocket.isAnswering, write: (String) -> Void = { print($0) }) -> Int32 {
        guard let pane = environment["VARNICK_PANE_ID"].flatMap({ UUID(uuidString: $0) }) else {
            write("VARNICK_PANE_ID isn't set: this is for a custom app's server that Varnick started. Nothing was sent.")
            return 1
        }
        var port: Int?
        if let at = arguments.firstIndex(of: "--port") {
            guard at + 1 < arguments.count, let given = Int(arguments[at + 1]), (1...65535).contains(given) else {
                write("--port needs the client port of the connection, as the app's server saw it. Nothing was sent.")
                return 1
            }
            port = given
        }
        var address: String?
        if let at = arguments.firstIndex(of: "--address") {
            guard at + 1 < arguments.count else {
                write("--address needs the address the connection came from, as the app's server saw it. Nothing was sent.")
                return 1
            }
            address = arguments[at + 1]
        }
        guard (port == nil) == (address == nil) else {
            write("--port and --address go together: the connection is its port and the address it came from. Nothing was sent.")
            return 1
        }
        let text = String(decoding: input(), as: UTF8.self)
        let line = AppMessageMCP.requestLine(pane: pane.uuidString.lowercased(), text: text, port: port, address: address, guest: arguments.contains("--guest"))
        guard let answer = ask(line) else {
            write(isAnswering() ? "Varnick didn't answer within \(Int(timeout)) seconds. Check whether the session has it before sending again."
                                : "Varnick isn't running. Nothing was sent.")
            return 2
        }
        guard let reply = PeerJSON.decode(ScreenReply.self, from: answer) else {
            write("Varnick's answer wasn't readable.")
            return 2
        }
        write(reply.text.replacingOccurrences(of: "\n", with: " "))
        return reply.isError ? 1 : 0
    }

    /// At most one byte over the longest text: the rest is never read, and Varnick refuses the text as too long.
    static func readInput() -> Data {
        var data = Data()
        while data.count <= AppMessage.longestText {
            let chunk = FileHandle.standardInput.readData(ofLength: AppMessage.longestText + 1 - data.count)
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        return data
    }
}

// MARK: The marks

/// An app that has sent a message on this Mac. Settings › Apps lists it with the switch Speaks for me, unless it speaks for the user with no switch (`speaksByDefault`).
struct AppMessenger: Codable, Equatable, Identifiable {
    /// Where the app lives, links resolved: the mark belongs to the folder, never the name, so a project's app also called Scratch is another app and unmarked.
    var folder: String
    var name: String
    var kind: Kind
    /// The project's name, for a project's app.
    var project: String?
    var lastSend: Date

    var id: String { folder }

    enum Kind: String, Codable {
        /// Varnick's own installed copy of a catalog app.
        case catalog
        /// An app of the user's own (`~/.varnick`).
        case user
        /// An app of a project (a repo's `.varnick`), which a cloned repo can bring.
        case project
    }

    /// Where it lives, as the row says it.
    var whereText: String {
        switch kind {
        case .catalog: "From Varnick's catalog"
        case .user: "Your own app"
        case .project: "An app of the project \(project ?? "")"
        }
    }

    /// Varnick's own installed copy of a catalog app that speaks for the user with no switch (Scratch; ADR 0059): never listed, and a mark of it means nothing.
    var speaksByDefault: Bool {
        AppMessage.speaksByDefault(installedCatalogCopy: kind == .catalog, folderName: (folder as NSString).lastPathComponent)
    }

    init(app: CustomApp, at date: Date) {
        folder = Self.folder(of: app)
        name = app.name
        project = app.projectPath.map { ($0 as NSString).lastPathComponent }
        kind = app.projectPath != nil ? .project : AppCatalog.isInstalledCopy(app.directory, folderName: app.folderName) ? .catalog : .user
        lastSend = date
    }

    /// The app's folder with links resolved: what a mark is made against.
    static func folder(of app: CustomApp) -> String { app.directory.resolvingSymlinksInPath().standardizedFileURL.path }
}

extension Settings {
    /// An app sent, or tried to send, a message: it is listed from now on, so the user can mark it before the first one gets through. An app that speaks with no switch
    /// is not listed, and what an earlier build or an app of the user's in that folder left is dropped: a row whose switch does nothing would mislead.
    func noteAppMessaged(_ entry: AppMessenger) {
        if entry.speaksByDefault {
            if appsThatMessaged.contains(where: { $0.folder == entry.folder }) || appsSpeakingForMe.contains(entry.folder) { forgetMessenger(folder: entry.folder) }
            return
        }
        if let index = appsThatMessaged.firstIndex(where: { $0.folder == entry.folder }) {
            // Its name and where it lives are read again each time, so a rename shows at once.
            appsThatMessaged[index] = entry
        } else {
            appsThatMessaged.append(entry)
        }
    }

    /// The switch in Settings › Apps. A folder the list doesn't hold can't be marked.
    func setSpeaksForMe(_ on: Bool, folder: String) {
        guard appsThatMessaged.contains(where: { $0.folder == folder }) else { return }
        if on, !appsSpeakingForMe.contains(folder) { appsSpeakingForMe.append(folder) }
        if !on { appsSpeakingForMe.removeAll { $0 == folder } }
    }

    /// Removes an app from the list, its mark with it: a mark nobody can see would be one nobody can take back.
    func forgetMessenger(folder: String) {
        appsThatMessaged.removeAll { $0.folder == folder }
        appsSpeakingForMe.removeAll { $0 == folder }
    }

    /// Launch: drops the row and the mark a build before ADR 0059 stored for an app that now speaks with no switch (Scratch). Nothing is written when there is none.
    func forgetAppsSpeakingByDefault() {
        for entry in appsThatMessaged where entry.speaksByDefault { forgetMessenger(folder: entry.folder) }
    }
}

// MARK: The door

/// Which process holds the other end of the connection a page's request came in on (ADR 0049): macOS's per-process socket listing, read for the engine's helpers and the
/// Phone page server's processes only, never every process on the Mac and never Varnick's own. The engine's helpers are told apart as Resources tells them, by their folder
/// and their parent; the Phone page server is the process in its zmx session (and what it started).
enum ConnectionHolder {
    /// The holder of a loopback connection from `clientPort` (over `family`) to `appPort`. Blocking, a fraction of a millisecond for the engine's helpers and one `zmx ls`
    /// more when they don't hold it: never on the main actor. `engineHelpersFolder` is the framework's Helpers folder, links resolved.
    static func find(clientPort: Int, family: AppMessage.Family, appPort: Int, engineHelpersFolder: String?) -> AppMessage.Holder {
        guard (1...65535).contains(clientPort), (1...65535).contains(appPort) else { return .noConnection }
        let own = getpid()
        let helpers = children(of: own).filter { EngineHelpers.isHelper(path: path(of: $0), parent: own, ownPid: own, folder: engineHelpersFolder) }
        if holder(clientPort: clientPort, family: family, appPort: appPort, among: helpers) != nil {
            return AppMessage.holder(engineHelper: true, phonePageServer: false)
        }
        if holder(clientPort: clientPort, family: family, appPort: appPort, among: phoneServerProcesses()) != nil {
            return AppMessage.holder(engineHelper: false, phonePageServer: true)
        }
        return .nothingFound
    }

    /// The first of `pids` holding a TCP connection whose near end is `clientPort` and whose far end is `appPort`, both ends the loopback address of `family`.
    static func holder(clientPort: Int, family: AppMessage.Family, appPort: Int, among pids: [pid_t]) -> pid_t? {
        for pid in pids where holds(pid, clientPort: UInt16(clientPort), family: family, appPort: UInt16(appPort)) { return pid }
        return nil
    }

    /// Whether a socket address (the 16 bytes of the kernel's union: an IPv6 address, or an IPv4 one in its last four) is the loopback address of its family.
    private static func isLoopback<T>(_ address: T, v6: Bool) -> Bool {
        withUnsafeBytes(of: address) { bytes in
            guard bytes.count >= 16 else { return false }
            return v6 ? bytes.prefix(15).allSatisfy { $0 == 0 } && bytes[15] == 1 : Array(bytes[12..<16]) == [127, 0, 0, 1]
        }
    }

    private static func holds(_ pid: pid_t, clientPort: UInt16, family: AppMessage.Family, appPort: UInt16) -> Bool {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return false }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride + 8)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &descriptors, Int32(descriptors.count * MemoryLayout<proc_fdinfo>.stride))
        guard got > 0 else { return false }
        for descriptor in descriptors.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size, info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
            let near = info.psi.soi_proto.pri_tcp.tcpsi_ini
            // Ports are held in network order in an Int32.
            guard UInt16(bigEndian: UInt16(truncatingIfNeeded: near.insi_lport)) == clientPort,
                  UInt16(bigEndian: UInt16(truncatingIfNeeded: near.insi_fport)) == appPort else { continue }
            // The socket's own family, then both of its addresses: a connection over ::1 is not one over 127.0.0.1 whatever its ports.
            let v6 = (near.insi_vflag & UInt8(INI_IPV6)) != 0 && (near.insi_vflag & UInt8(INI_IPV4)) == 0
            guard v6 == (family == .v6), isLoopback(near.insi_laddr, v6: v6), isLoopback(near.insi_faddr, v6: v6) else { continue }
            return true
        }
        return false
    }

    private static func children(of parent: pid_t) -> [pid_t] {
        let bytes = proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parent), nil, 0)
        guard bytes > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(bytes) / MemoryLayout<pid_t>.size + 16)
        let got = proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parent), &pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return got > 0 ? pids.prefix(Int(got) / MemoryLayout<pid_t>.size).filter { $0 > 0 } : []
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    /// The Phone page server's process and what it started, from its zmx session (read only). Its shell execs Bun, so the session's pid is the server; its
    /// children are looked at too, in case a later start doesn't exec. Kept for a few seconds so a burst of guests' notes spawns no more than one `zmx ls`.
    private static func phoneServerProcesses() -> [pid_t] {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let at = cache.at, Date().timeIntervalSince(at) < 5 { return cache.pids }
        var found: [pid_t] = []
        if let pid = Zmx.programPid(ofSession: PhonePage.sessionName) {
            found = [pid] + children(of: pid)
        }
        cache.pids = found
        cache.at = Date()
        return found
    }

    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var pids: [pid_t] = []
        var at: Date?
    }

    private static let cache = Cache()
}

// MARK: The call

/// Why a call did nothing beyond the rules' own refusals. The message is the app's to show; the log names only the kind.
private enum AppMessageFailure: Error {
    case unreadable
    case versionDiffers
    case starting
    /// The pane isn't an app pane of a tab of this Mac.
    case noAppPane
    case couldNotQueue

    var message: String {
        switch self {
        case .unreadable: "Varnick couldn't read the request. Nothing was sent."
        case .versionDiffers: "This app's command is from another launch of Varnick: run the app again from its pane. Nothing was sent."
        case .starting: "Varnick is still starting. Nothing was sent."
        case .noAppPane: "No app pane of this Mac has this pane id. Nothing was sent."
        case .couldNotQueue: "Varnick couldn't queue the message for that session. Nothing was sent."
        }
    }

    var logKind: String {
        switch self {
        case .unreadable: "unreadable"
        case .versionDiffers: "version"
        case .starting: "starting"
        case .noAppPane: "no app pane"
        case .couldNotQueue: "not queued"
        }
    }
}

@MainActor
final class AppMessageAccess {
    static let shared = AppMessageAccess()

    /// How many messages each app pane has sent in the last minute, for the user's door and for guests apart; held in memory only, as a session's are.
    private var rates: [UUID: AppMessage.Rate] = [:]

    /// One app-message request line from the socket, answered as one reply line.
    func answer(_ line: String) async -> String {
        let arrived = ContinuousClock.now
        var outcome = "ok"
        var detail = ""
        var reply: ScreenReply
        do {
            guard let head = PeerJSON.decode(AppMessageRequestHead.self, from: line) else { throw AppMessageFailure.unreadable }
            guard head.appMessage == AppMessageRequest.version else { throw AppMessageFailure.versionDiffers }
            guard let request = PeerJSON.decode(AppMessageRequest.self, from: line) else { throw AppMessageFailure.unreadable }
            let sent = try await run(request)
            detail = " \(sent.kind.rawValue) \(sent.turn) (\(request.text.utf8.count) bytes)"
            reply = ScreenReply(text: sent.text, isError: false)
        } catch let refusal as RefusedWithKind {
            outcome = "refused " + refusal.refusal.word
            detail = refusal.kind.map { " " + $0.rawValue } ?? ""
            reply = ScreenReply(text: refusal.refusal.message, isError: true)
        } catch let failure as AppMessageFailure {
            outcome = failure.logKind
            reply = ScreenReply(text: failure.message, isError: true)
        } catch {
            outcome = "failed"
            reply = ScreenReply(text: "The call failed inside Varnick. Nothing was sent.", isError: true)
        }
        // Only the outcome, the message's kind, the receiver's turn, the byte count and the duration: never the text, an id, an app's name, a project or a port.
        NSLog("Varnick: app message %@%@ [%.2f s]", outcome, detail, arrived.duration(to: .now).seconds)
        return PeerJSON.line(reply)
    }

    private struct RefusedWithKind: Error {
        var refusal: AppMessage.Refusal
        var kind: AppMessage.Kind?
    }

    private struct Sent {
        var text: String
        var kind: AppMessage.Kind
        var turn: String
    }

    /// In order: Varnick starting, the app pane, the door, the rules, then the queue. The send is counted right after the rules pass, with no await since `canSend`.
    private func run(_ request: AppMessageRequest) async throws -> Sent {
        guard let model = PeerManager.shared.model else { throw AppMessageFailure.starting }
        guard let appID = UUID(uuidString: request.pane),
              let (tab, appSession) = model.tabs.lazy.compactMap({ tab in tab.sessions.first { $0.id == appID }.map { (tab, $0) } }).first,
              tab.host == nil, !appSession.isOnPeer, appSession.isApp, let app = appSession.customApp else { throw AppMessageFailure.noAppPane }
        // Panes that have closed are dropped, as a session's rate is.
        let open = Set(model.tabs.flatMap { $0.sessions.map(\.id) })
        rates = rates.filter { open.contains($0.key) }
        let on = Settings.shared.messagesBetweenSessions

        // The folder the running server was started from, against the folder the pane's app resolves to now: only when they are one is this the app that speaks by default
        // or can be listed and marked. A restored pane can find another app of the same folder name than the one whose server it reconnected to.
        let messenger = AppMessenger(app: app, at: Date())
        let resolvedFolder = messenger.folder
        // Listed from the first attempt on, whether or not the switch is on, so the user can mark an app that was refused for a reason they can fix.
        if appSession.record.appFolder == resolvedFolder { Settings.shared.noteAppMessaged(messenger) }

        // The door, off the main actor, only when there is a text to place.
        var holder = AppMessage.Holder.noConnection
        if on, let port = request.port, let family = AppMessage.loopbackFamily(of: request.address), let appPort = appSession.record.appPort, !request.text.isEmpty {
            let helpers = Self.resolved(ChromiumEngine.frameworkURL.appendingPathComponent("Helpers"))
            holder = await Task.detached(priority: .userInitiated) {
                ConnectionHolder.find(clientPort: port, family: family, appPort: appPort, engineHelpersFolder: helpers)
            }.value
            // The app pane may have closed while the look ran.
            guard model.tabs.contains(where: { $0.sessions.contains { $0.id == appID } }) else { throw AppMessageFailure.noAppPane }
        }
        let speaks = AppMessage.speaksForUser(savedFolder: appSession.record.appFolder, resolvedFolder: resolvedFolder, byDefault: messenger.speaksByDefault,
                                              markedFolders: Settings.shared.appsSpeakingForMe)
        let kind = AppMessage.kind(speaksForUser: speaks, guestFlag: request.guest == true, holder: holder)

        let splitFrom = appSession.record.splitFrom
        let receiverSession = splitFrom.flatMap { id in
            model.tabs.lazy.compactMap { tab in tab.sessions.first { $0.id == id }.map { (tab, $0) } }.first { $0.0.host == nil && !$0.1.isOnPeer }?.1
        }
        let receiver = receiverSession.map {
            AppMessage.Receiver(kind: $0.isClaude ? .claude : .other, neverReceives: $0.record.isVoice || $0.record.isRun, running: $0.runsNow,
                                receives: MessageQueue.receives($0.id), knowsAppMessages: MessageQueue.receivesAppMessages($0.id))
        }
        var rate = rates[appID] ?? AppMessage.Rate()
        let now = Date()
        if let refusal = AppMessage.decide(switchOn: on, text: request.text, rateAllowed: rate.canSend(kind, at: now), hasSplitFrom: splitFrom != nil, receiver: receiver) {
            throw RefusedWithKind(refusal: refusal, kind: on ? kind : nil)
        }
        guard let receiverSession else { throw RefusedWithKind(refusal: .splitFromGone, kind: kind) }
        // Counted now, with no await since the check above: a send that then fails to queue stays counted, which is the safe side.
        rate.record(kind, at: now)
        rates[appID] = rate

        let project = SessionMessage.projectWord((Project.root(of: appSession.record.directory) as NSString).lastPathComponent)
        let access = PanelAccess.shared
        let queued = SessionMessage.Queued(from: access.id(for: appID, caller: receiverSession.id), fromProject: project, text: request.text,
                                           fromApp: SessionMessage.appWord(app.name), kind: kind)
        let delivered: PanelAccess.Delivered
        do { delivered = try await access.deliver(queued, to: receiverSession) } catch { throw AppMessageFailure.couldNotQueue }
        let text = AppMessage.answer(kind, delivery: delivered.delivery, started: delivered.started, taken: delivered.taken)
        return Sent(text: text, kind: kind, turn: PanelAccess.turnWord(delivered.delivery) + (delivered.started ? " started" : ""))
    }

    /// A folder with links resolved, as the kernel reports a process's path (the same reading Resources makes for the engine's helpers).
    private static func resolved(_ url: URL) -> String {
        guard let real = realpath(url.path, nil) else { return url.standardizedFileURL.path }
        defer { free(real) }
        return String(cString: real)
    }
}
