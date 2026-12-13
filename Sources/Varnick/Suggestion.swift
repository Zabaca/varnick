import Carbon
import Combine
import VarnickPeer
import SwiftUI

/// A row under the prompt line while a `^mac`, `#project` or `@agent` word is being typed.
enum Suggestion: Identifiable {
    case peer(Peer)
    case project(Project)
    case agent(Agent)

    var id: String {
        switch self {
        case .peer(let peer): LauncherModel.peerPrefix + peer.id
        case .project(let project): "#" + project.path
        case .agent(let agent): "@" + agent.name
        }
    }
}
