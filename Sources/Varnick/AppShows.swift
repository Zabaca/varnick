import Foundation
import VarnickPeer

// The running Varnick's half of `--app-show` (ADR 0062): a custom app's page brings up the session of a pane it names, as the board and search do for the user. The
// click is the user's only when Varnick finds the connection in its own browser engine (`ConnectionHolder`), never on the app's word. The rules and the words are
// `AppShow` (Packages/VarnickPeer).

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

    /// One app-show request line from the socket, answered as one reply line.
    func answer(_ line: String) async -> String {
        let arrived = ContinuousClock.now
        var outcome: String
        var reply: AppShow.Reply
        do {
            guard let head = PeerJSON.decode(AppShow.RequestHead.self, from: line) else { throw AppShowFailure.unreadable }
            guard head.appShow == AppShow.Request.version else { throw AppShowFailure.versionDiffers }
            guard let request = PeerJSON.decode(AppShow.Request.self, from: line) else { throw AppShowFailure.unreadable }
            let how = try await run(request)
            outcome = "ok \(how)"
            reply = AppShow.Reply(text: how == .broughtUp ? "Brought up its tab." : "Reopened its tab.", isError: false)
        } catch {
            let failure = error as? AppShowFailure
            outcome = failure?.logKind ?? "failed"
            reply = AppShow.Reply(text: failure?.message ?? "The call failed inside Varnick. Nothing was opened.", isError: true)
        }
        // Only the outcome and the duration: never an id, an app's name, a project or a port.
        NSLog("Varnick: app show %@ [%.2f s]", outcome, arrived.duration(to: .now).seconds)
        return PeerJSON.line(reply)
    }

    /// In order: Varnick starting, the app pane, the door, the rate, then the session. Counted right after the rules pass, with no await since `canSend`.
    private func run(_ request: AppShow.Request) async throws -> FoundOpening {
        guard let model = PeerManager.shared.model else { throw AppShowFailure.starting }
        guard let session = UUID(uuidString: request.session) else { throw AppShowFailure.unreadable }
        guard let appID = UUID(uuidString: request.pane),
              let (tab, appSession) = model.tabs.lazy.compactMap({ tab in tab.sessions.first { $0.id == appID }.map { (tab, $0) } }).first,
              tab.host == nil, !appSession.isOnPeer, appSession.isApp else { throw AppShowFailure.noAppPane }
        let open = Set(model.tabs.flatMap { $0.sessions.map(\.id) })
        rates = rates.filter { open.contains($0.key) }

        // The door, off the main actor: the same look an app's message gets.
        var holder = AppMessage.Holder.noConnection
        if let family = AppMessage.loopbackFamily(of: request.address), let appPort = appSession.record.appPort {
            let helpers = AppMessageAccess.resolved(ChromiumEngine.frameworkURL.appendingPathComponent("Helpers"))
            holder = await Task.detached(priority: .userInitiated) {
                ConnectionHolder.find(clientPort: request.port, family: family, appPort: appPort, engineHelpersFolder: helpers)
            }.value
            guard model.tabs.contains(where: { $0.sessions.contains { $0.id == appID } }) else { throw AppShowFailure.noAppPane }
        }
        var rate = rates[appID] ?? SendRate()
        let now = Date()
        if let refusal = AppShow.decide(holder: holder, rateAllowed: rate.canSend(at: now)) { throw AppShowFailure.refused(refusal) }
        rate.record(at: now)
        rates[appID] = rate

        let how = model.openSession(ofPane: session)
        if how == .nothing { throw AppShowFailure.refused(.unknownSession) }
        return how
    }
}
