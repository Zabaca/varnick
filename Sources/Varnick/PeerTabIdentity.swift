import Carbon
import Combine
import VarnickPeer
import SwiftUI

extension PeerOpenSession {
    /// The tab its host keeps it in; a host that names none keeps it in a tab of its own, under the pane's id.
    var tabID: UUID? { tab.flatMap(UUID.init(uuidString:)) ?? Zmx.paneID(session) }
}

extension PeerRecentTab {
    var tabID: UUID? { UUID(uuidString: tab) }
}
