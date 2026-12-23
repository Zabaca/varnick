import Foundation
import VarnickPeer

// The running Varnick's half of `--app-show` (ADR 0062): a custom app's page brings up the session of a pane it names, as the board and search do for the user. The
// click is the user's only when Varnick finds the connection in its own browser engine (`ConnectionHolder`), never on the app's word. A click the port proxy carried
// from a paired Mac is asked of that Mac (`showSession`), which the proxy's own record names (`PeerProxyCallers`); that Mac's Varnick decides for itself and brings the
// session up on its own screen; nothing is brought forward here. The rules and the words are `AppShow` (Packages/VarnickPeer).

private enum AppShowFailure: Error {
    case unreadable
    case versionDiffers
    case starting
    /// The pane isn't an app pane of a tab of this Mac.
    case noAppPane
    case refused(AppShow.Refusal)

    var message: String {
        switch self {
        case .unreadable: "Varnick couldn't read the request. Nothing was opened."
        case .versionDiffers: "This app's command is from another launch of Varnick: run the app again from its pane. Nothing was opened."
        case .starting: "Varnick is still starting. Nothing was opened."
        case .noAppPane: "No app pane of this Mac has this pane id. Nothing was opened."
        case .refused(let refusal): refusal.message
        }
    }

    var logKind: String {
        switch self {
        case .unreadable: "unreadable"
        case .versionDiffers: "version"
        case .starting: "starting"
        case .noAppPane: "no app pane"
        case .refused(let refusal): "refused " + refusal.rawValue
        }
    }
}

@MainActor
final class AppShowAccess {
    static let shared = AppShowAccess()

    /// How many sessions each app pane has brought up in the last minute; held in memory only.
    private var rates: [UUID: SendRate] = [:]
    /// As a viewing Mac: how many each paired host has brought up here in the last minute, and the user's last click in each app pane. Held in memory only.
    private var hostRates: [String: SendRate] = [:]
    private var clicks = AppShow.Clicks()

    /// The user pressed the mouse in an app pane's page (the click monitor, `LauncherModel.focusPane(showing:in:)`): what a host's request is checked against.
    func noteClick(_ pane: UUID) {
        clicks.note(pane, at: Date())
    }

    /// One app-show request line from the socket, answered as one reply line.
    func answer(_ line: String) async -> String {
        let arrived = ContinuousClock.now
        var outcome: String
        var reply: AppShow.Reply
        do {
            guard let head = PeerJSON.decode(AppShow.RequestHead.self, from: line) else { throw AppShowFailure.unreadable }
            guard head.appShow == AppShow.Request.version else { throw AppShowFailure.versionDiffers }
            guard let request = PeerJSON.decode(AppShow.Request.self, from: line) else { throw AppShowFailure.unreadable }
            (reply, outcome) = try await run(request)
        } catch {
            let failure = error as? AppShowFailure
            outcome = failure?.logKind ?? "failed"
            reply = AppShow.Reply(text: failure?.message ?? "The call failed inside Varnick. Nothing was opened.", isError: true)
        }
        // Only the outcome and the duration: never an id, an app's name, a project, a Mac or a port.
        NSLog("Varnick: app show %@ [%.2f s]", outcome, arrived.duration(to: .now).seconds)
        return PeerJSON.line(reply)
    }

    /// In order: Varnick starting, the app pane, the door, the caller, the rate, then the session. Counted right after the rules pass, with no await since `canSend`.
    private func run(_ request: AppShow.Request) async throws -> (AppShow.Reply, outcome: String) {
        guard let model = PeerManager.shared.model else { throw AppShowFailure.starting }
        guard let session = UUID(uuidString: request.session) else { throw AppShowFailure.unreadable }
        guard let appID = UUID(uuidString: request.pane),
              let (tab, appSession) = model.tabs.lazy.compactMap({ tab in tab.sessions.first { $0.id == appID }.map { (tab, $0) } }).first,
              tab.host == nil, !appSession.isOnPeer, appSession.isApp else { throw AppShowFailure.noAppPane }
        let open = Set(model.tabs.flatMap { $0.sessions.map(\.id) })
        rates = rates.filter { open.contains($0.key) }

        // The door, off the main actor: the same look an app's message gets.
        var holder = AppMessage.Holder.noConnection
        var caller = AppShow.Caller.unrecorded
        if let family = AppMessage.loopbackFamily(of: request.address), let appPort = appSession.record.appPort {
            let helpers = AppMessageAccess.resolved(ChromiumEngine.frameworkURL.appendingPathComponent("Helpers"))
            holder = await Task.detached(priority: .userInitiated) {
                ConnectionHolder.find(clientPort: request.port, family: family, appPort: appPort, engineHelpersFolder: helpers)
            }.value
            // Read at once: the proxy keeps the record only while the request is in flight.
            if holder == .phonePageServer, let connection = PeerProxyCallers.connection(toPort: appPort, from: request.port, family: family) {
                let nodes = await TailnetNodes.shared.current()
                caller = AppShow.caller(node: connection.node, peers: PeerManager.shared.peers.map { (id: $0.id, address: $0.address) }, nodes: nodes)
            }
            guard model.tabs.contains(where: { $0.sessions.contains { $0.id == appID } }) else { throw AppShowFailure.noAppPane }
        }
        var rate = rates[appID] ?? SendRate()
        let now = Date()
        let route = AppShow.route(holder: holder, caller: caller, rateAllowed: rate.canSend(at: now))
        if case .refused(let refusal) = route { throw AppShowFailure.refused(refusal) }
        rate.record(at: now)
        rates[appID] = rate

        if case .onMac(let mac) = route { return try await ask(mac, for: session, from: appID, model: model) }
        let how = model.openSession(ofPane: session)
        if how == .nothing { throw AppShowFailure.refused(.unknownSession) }
        return (AppShow.Reply(text: how == .broughtUp ? "Brought up its tab." : "Reopened its tab.", isError: false), "ok \(how)")
    }

    /// The click was made on a paired Mac: that Mac is asked to bring the session up, and nothing is brought forward or given the keyboard here.
    private func ask(_ mac: String, for session: UUID, from app: UUID, model: LauncherModel) async throws -> (AppShow.Reply, outcome: String) {
        guard let home = model.paneHome(session) else { throw AppShowFailure.refused(.unknownSession) }
        guard home.runsHere else { throw AppShowFailure.refused(.otherMachine) }
        var request = PeerRequest(.showSession)
        request.show = PeerShowAsk(app: app.uuidString.lowercased(), session: session.uuidString.lowercased(), conversation: home.conversation,
                                   closedTab: home.closed?.id.uuidString.lowercased())
        let name = PeerManager.shared.name(of: mac)
        switch await PeerManager.shared.send(request, to: mac, timeout: AppShow.askWait) {
        case .success(let reply):
            let answer = AppShow.answer(of: reply, mac: name)
            return (answer, answer.isError ? "paired Mac refused" : "ok on a paired Mac")
        case .failure(let refusal):
            return (AppShow.failure(refusal.message, mac: name), "paired Mac not reached")
        }
    }

    /// A listed Mac's `showSession`: a click made here, in the pane of an app of that Mac's, asks for one of its sessions. Its word is not enough: this Mac must have the
    /// app's pane of that host on screen and have seen the user click in it just now, and it keeps a rate of its own. A refusal travels in an `ok` reply, so the asker
    /// can tell this Mac's words from a link that gave no answer.
    func answer(_ request: PeerRequest, from host: String, model: LauncherModel) async -> PeerReply {
        let arrived = ContinuousClock.now
        var reply = PeerReply.success()
        var outcome: String
        if let ask = request.show, let appID = UUID(uuidString: ask.app), UUID(uuidString: ask.session) != nil {
            let tab = model.tabs.first { tab in tab.host.map { Zmx.sameID($0, host) } == true && tab.sessions.contains { $0.id == appID && $0.isApp } }
            var rate = hostRates[host.lowercased()] ?? SendRate()
            let now = Date()
            if let refusal = AppShow.viewerRefusal(appPaneOpen: tab != nil, onScreen: tab.map(model.isShownInVisibleWindow) ?? false,
                                                  clicked: clicks.has(appID, at: now), rateAllowed: rate.canSend(at: now)) {
                reply.error = refusal.message
                outcome = "refused " + refusal.rawValue
            } else {
                // Spent before any wait, so a second request can't ride on the same click.
                clicks.use(appID)
                rate.record(at: now)
                hostRates[host.lowercased()] = rate
                switch await model.showSession(ask, of: host) {
                case .shown(let shown):
                    reply.shown = shown.rawValue
                    outcome = "ok " + shown.rawValue
                case .not(let words):
                    reply.error = words
                    outcome = "not shown"
                }
            }
        } else {
            reply = .failure("Unreadable request")
            outcome = "unreadable"
        }
        NSLog("Varnick: app show for a paired Mac %@ [%.2f s]", outcome, arrived.duration(to: .now).seconds)
        return reply
    }
}
