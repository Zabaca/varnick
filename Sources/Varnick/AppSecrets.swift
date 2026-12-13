import Darwin
import Foundation
import VarnickPeer

// App secrets (ADR 0060), the running Varnick's half. A page's secret field hands a value to a destination and never to the session: the page names a
// destination, and Varnick says what it is (the Keychain, an entry of the user's own list, or one the project brings and the user allowed) and whether the
// request came in at the user's door, as it does for an app's message (ADR 0049). The value itself never comes here. The command a custom app's server runs
// (`VARNICK_APP_SECRET`, this binary with `--app-secret`) reads it from its standard input, asks the running Varnick only for the go, hands the value to the
// destination itself and says how it went, and Varnick then tells the session the destination's name and stored or refused. The rules and the words are
// `AppSecret` (Packages/VarnickPeer), checked by `make check-secrets`; the frame that draws the field is Scratch's (`apps/scratch/secret.ts`).

// MARK: The command

/// `$VARNICK_APP_SECRET --app-secret …`: `AppSecret.command` (Packages/VarnickPeer) with this Mac's socket for the asking.
enum AppSecretCommand {
    static func run(arguments: [String]) -> Int32 {
        AppSecret.command(arguments: arguments, environment: ProcessInfo.processInfo.environment, input: AppSecret.readInput,
                          ask: { PeerSocket.request($0, timeout: AppSecret.commandWait) }, isAnswering: PeerSocket.isAnswering, write: { print($0) })
    }
}

// MARK: The allowances

/// A project's destination a page has asked for on this Mac. Settings › Apps lists it with the switch Allow, off: the project's file is one a cloned repository or
/// a session can write, so nothing goes to its command until the user has read it and turned the switch on.
struct SecretDestinationAsk: Codable, Equatable, Identifiable {
    /// The project, the id and every word of the entry as it was when asked for: what the switch allows.
    var allowance: AppSecret.Allowance
    var firstAsked: Date

    var id: String { allowance.project + "\n" + allowance.id }
    /// The project's folder name, as the row says it.
    var projectName: String { (allowance.project as NSString).lastPathComponent }
}

extension Settings {
    /// A page asked for a project's destination: it is listed from now on, so the user can allow it. Nothing is written when it is listed already as it is. An
    /// entry that changed (its command, its name, its description) takes the place of the one listed and loses its allowance: a change asks again.
    func noteSecretDestinationAsked(_ allowance: AppSecret.Allowance, at date: Date = Date()) {
        let entry = SecretDestinationAsk(allowance: allowance, firstAsked: date)
        if let index = secretDestinationsAsked.firstIndex(where: { $0.id == entry.id }) {
            let listed = secretDestinationsAsked[index].allowance
            guard listed != allowance else { return }
            secretDestinationsAllowed.removeAll { $0 == listed }
            secretDestinationsAsked[index] = entry
        } else {
            secretDestinationsAsked.append(entry)
        }
    }

    /// The switch in Settings › Apps, the only thing that writes an allowance. A destination the list doesn't hold can't be allowed.
    func setSecretDestinationAllowed(_ on: Bool, _ allowance: AppSecret.Allowance) {
        guard secretDestinationsAsked.contains(where: { $0.allowance == allowance }) else { return }
        if on, !secretDestinationsAllowed.contains(allowance) { secretDestinationsAllowed.append(allowance) }
        if !on { secretDestinationsAllowed.removeAll { $0 == allowance } }
    }

    /// Removes a destination from the list, its allowance with it: one nobody can see would be one nobody can take back.
    func forgetSecretDestination(_ allowance: AppSecret.Allowance) {
        secretDestinationsAsked.removeAll { $0.allowance == allowance }
        secretDestinationsAllowed.removeAll { $0 == allowance }
    }
}

// MARK: The call

private enum AppSecretFailure: Error {
    case unreadable
    case versionDiffers
    case starting
    /// The pane isn't an app pane of a tab of this Mac.
    case noAppPane
    /// `end` with a ticket this Varnick didn't give, or gave too long ago.
    case noTicket

    var message: String {
        switch self {
        case .unreadable: "Varnick couldn't read the request. Nothing was stored."
        case .versionDiffers: "This app's command is from another launch of Varnick: run the app again from its pane. Nothing was stored."
        case .starting: "Varnick is still starting. Nothing was stored."
        case .noAppPane: "No app pane of this Mac has this pane id. Nothing was stored."
        case .noTicket: "Varnick gave no go for this."
        }
    }

    var logKind: String {
        switch self {
        case .unreadable: "unreadable"
        case .versionDiffers: "version"
        case .starting: "starting"
        case .noAppPane: "no app pane"
        case .noTicket: "no ticket"
        }
    }
}

@MainActor
final class AppSecretAccess {
    static let shared = AppSecretAccess()

    /// How many gos each app pane was given in the last minute; held in memory only.
    private var rates: [UUID: AppSecret.Rate] = [:]

    /// A store that was given the go and has not said how it went: what the session is told once it does.
    private struct Pending {
        var app: UUID
        var name: String
        var id: String
        var kind: AppMessage.Kind
        var at: Date
    }

    private var pending: [String: Pending] = [:]

    /// One app-secret request line from the socket, answered as one reply line.
    func answer(_ line: String) async -> String {
        let arrived = ContinuousClock.now
        var step = "?"
        var reply: AppSecret.Reply
        do {
            guard let head = PeerJSON.decode(AppSecret.RequestHead.self, from: line) else { throw AppSecretFailure.unreadable }
            guard head.appSecret == AppSecret.Request.version else { throw AppSecretFailure.versionDiffers }
            guard let request = PeerJSON.decode(AppSecret.Request.self, from: line) else { throw AppSecretFailure.unreadable }
            step = request.step.rawValue
            reply = request.step == .end ? try end(request) : try await look(request)
        } catch let failure as AppSecretFailure {
            reply = AppSecret.Reply(ok: false, state: failure.logKind, text: failure.message)
        } catch {
            reply = AppSecret.Reply(ok: false, state: "failed", text: "The call failed inside Varnick. Nothing was stored.")
        }
        // Only the step, the outcome and the duration: never a destination's id or name, a project, a command, a port or anything of a value (none comes here).
        NSLog("Varnick: app secret %@ %@ [%.2f s]", step, reply.ok ? "ok" : reply.state, arrived.duration(to: .now).seconds)
        return PeerJSON.line(reply)
    }

    /// `describe` and `begin`. In order: Varnick starting, the app pane, the door, then the rules (`AppSecret.decide`). A guest is answered before any list is read.
    /// A go is counted right after the rules pass, with no await since `canStore`.
    private func look(_ request: AppSecret.Request) async throws -> AppSecret.Reply {
        guard let model = PeerManager.shared.model else { throw AppSecretFailure.starting }
        guard let dest = request.dest else { throw AppSecretFailure.unreadable }
        guard let appID = UUID(uuidString: request.pane),
              let (tab, appSession) = model.tabs.lazy.compactMap({ tab in tab.sessions.first { $0.id == appID }.map { (tab, $0) } }).first,
              tab.host == nil, !appSession.isOnPeer, appSession.isApp, let app = appSession.customApp else { throw AppSecretFailure.noAppPane }
        let open = Set(model.tabs.flatMap { $0.sessions.map(\.id) })
        rates = rates.filter { open.contains($0.key) }
        let now = Date()
        pending = pending.filter { now.timeIntervalSince($0.value.at) < AppSecret.ticketLife }

        // The door, off the main actor: the same look an app's message gets.
        var holder = AppMessage.Holder.noConnection
        if request.guest != true, let port = request.port, let family = AppMessage.loopbackFamily(of: request.address), let appPort = appSession.record.appPort {
            let helpers = Self.resolved(ChromiumEngine.frameworkURL.appendingPathComponent("Helpers"))
            holder = await Task.detached(priority: .userInitiated) {
                ConnectionHolder.find(clientPort: port, family: family, appPort: appPort, engineHelpersFolder: helpers)
            }.value
            guard model.tabs.contains(where: { $0.sessions.contains { $0.id == appID } }) else { throw AppSecretFailure.noAppPane }
        }
        // Anything but the user's door is answered here, before a list is read: a guest learns nothing of what destinations there are.
        if request.guest == true || !AppMessage.isUsersDoor(holder) { return .refused(.notOwnScreen) }

        // The lists, read each time: an entry the user just wrote is there at the next look. The home folder is nobody's project.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let root = CustomApp.projectRoot(of: appSession.record.directory)
        let projectRoot = root == home ? nil : root
        func list(in folder: String) -> [AppSecret.Listed] {
            AppSecret.listed(from: try? Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent(".varnick").appendingPathComponent(AppSecret.fileName)))
        }
        let destination = AppSecret.destination(named: dest, user: list(in: home), project: projectRoot.map(list(in:)) ?? [], home: home, projectRoot: projectRoot,
                                                machine: PeerIdentity.name)
        // The allowance reads the files the command names, to hold their content: off the main actor, and before the rate is looked at, so nothing waits
        // between `canStore` and the count.
        let allowance = await Task.detached(priority: .userInitiated) { destination.flatMap(AppSecret.allowance(for:)) }.value
        guard model.tabs.contains(where: { $0.sessions.contains { $0.id == appID } }) else { throw AppSecretFailure.noAppPane }
        // Listed from the first ask on, so the user can allow it.
        if let allowance { Settings.shared.noteSecretDestinationAsked(allowance) }
        let allowed = allowance.map { Settings.shared.secretDestinationsAllowed.contains($0) } ?? true
        var rate = rates[appID] ?? AppSecret.Rate()
        let counted = request.step == .begin
        if let refusal = AppSecret.decide(guestFlag: false, holder: holder, destination: destination, allowed: allowed, rateAllowed: !counted || rate.canStore(at: now)) {
            return .refused(refusal, refusal == .unknownDestination ? nil : destination)
        }
        guard let destination else { return .refused(.unknownDestination) }
        var reply = AppSecret.Reply.ready(destination)
        guard counted else { return reply }

        rate.record(at: now)
        rates[appID] = rate
        // What the session is told is the door's finding too: the user's word from an app that speaks for the user, as a press on its page is (ADR 0059).
        let messenger = AppMessenger(app: app, at: now)
        let speaks = AppMessage.speaksForUser(savedFolder: appSession.record.appFolder, resolvedFolder: messenger.folder, byDefault: messenger.speaksByDefault,
                                              markedFolders: Settings.shared.appsSpeakingForMe)
        let ticket = UUID().uuidString.lowercased()
        pending[ticket] = Pending(app: appID, name: destination.name, id: destination.id, kind: AppMessage.kind(speaksForUser: speaks, guestFlag: false, holder: holder), at: now)
        reply.ticket = ticket
        reply.command = destination.command
        reply.directory = destination.directory
        reply.keychainName = destination.keychainName
        return reply
    }

    /// `end`: the store that was given the go says how it went, and the session the app was split from is told the destination's name and stored or refused, when it
    /// can be told at all (the rules of an app's message, with nothing to say when they refuse). The command is answered at once; the telling goes on by itself.
    private func end(_ request: AppSecret.Request) throws -> AppSecret.Reply {
        guard let ticket = request.ticket, let stored = request.stored, let waiting = pending.removeValue(forKey: ticket),
              Date().timeIntervalSince(waiting.at) < AppSecret.ticketLife else { throw AppSecretFailure.noTicket }
        guard let model = PeerManager.shared.model else { throw AppSecretFailure.starting }
        let told = AppSecret.Reply(ok: true, state: stored ? "stored" : "not stored", text: "")
        guard let appSession = model.tabs.lazy.compactMap({ tab in tab.sessions.first { $0.id == waiting.app } }).first, let app = appSession.customApp else { return told }
        let splitFrom = appSession.record.splitFrom
        let receiverSession = splitFrom.flatMap { id in
            model.tabs.lazy.compactMap { tab in tab.sessions.first { $0.id == id }.map { (tab, $0) } }.first { $0.0.host == nil && !$0.1.isOnPeer }?.1
        }
        let receiver = receiverSession.map {
            AppMessage.Receiver(kind: $0.isClaude ? .claude : .other, neverReceives: $0.record.isVoice || $0.record.isRun, running: $0.runsNow,
                                receives: MessageQueue.receives($0.id), knowsAppMessages: MessageQueue.receivesAppMessages($0.id))
        }
        let text = AppSecret.sessionLine(name: waiting.name, id: waiting.id, stored: stored)
        guard AppMessage.decide(switchOn: Settings.shared.messagesBetweenSessions, text: text, rateAllowed: true, hasSplitFrom: splitFrom != nil, receiver: receiver) == nil,
              let receiverSession else { return told }
        let project = SessionMessage.projectWord((Project.root(of: appSession.record.directory) as NSString).lastPathComponent)
        let access = PanelAccess.shared
        let queued = SessionMessage.Queued(from: access.id(for: waiting.app, caller: receiverSession.id), fromProject: project, text: text,
                                           fromApp: SessionMessage.appWord(app.name), kind: waiting.kind)
        Task { @MainActor in _ = try? await access.deliver(queued, to: receiverSession) }
        return told
    }

    /// A folder with links resolved, as the kernel reports a process's path.
    private static func resolved(_ url: URL) -> String {
        guard let real = realpath(url.path, nil) else { return url.standardizedFileURL.path }
        defer { free(real) }
        return String(cString: real)
    }
}
