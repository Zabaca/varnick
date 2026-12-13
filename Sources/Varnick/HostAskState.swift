import Carbon
import Combine
import VarnickPeer
import SwiftUI

/// What a reopen of a paired Mac's closed tab is doing, or why it failed, for a row or a card to say.
/// What a request to a paired Mac about one of its tabs is doing, or why it failed (`LauncherModel.hostAsk`).
enum HostAskState: Equatable {
    case inFlight(String)
    case failed(String)

    var text: String {
        switch self {
        case .inFlight(let text), .failed(let text): text
        }
    }
}
