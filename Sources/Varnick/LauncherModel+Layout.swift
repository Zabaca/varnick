import Carbon
import Combine
import VarnickPeer
import SwiftUI

// The overlay card and search panel sizes.
extension LauncherModel {
    /// The height of a card's overlay: a card needs more than a bare search field or a short list has. The Quit card is shaped and sized as the Restart card: its list is a heading and
    /// a line a session.
    var cardHeight: CGFloat {
        let lines = CGFloat((askingQuit ? quitLines.count : restartImpact().ends.count) + 1)
        return Self.restartCardHeight + min(lines * Self.restartListLineHeight, Self.restartListMaxHeight)
    }

    /// The size the overlay's content takes before it is cut to the display (`BoardOverlay.frame`): the full views keep the size they had in the panel.
    var overlayViewSize: (width: Double, height: Double) {
        let height: CGFloat = switch overlayContent {
        case .settings: Self.settingsHeight
        case .resources: Self.resourcesHeight
        case .card: cardHeight
        case .board, .launcher: Self.boardHeight
        }
        return (Double(Self.panelWidth), Double(height))
    }

    var searchPanelHeight: CGFloat {
        switch mode {
        case .prompt:
            let prompt = Self.searchHeight + 1 + Self.promptHeight
            let shown = suggestions.count
            if shown > 0 { return prompt + 1 + CGFloat(shown) * Self.suggestionRowHeight + 8 }
            if results.isEmpty { return prompt }
            return prompt + 1 + Self.sessionHeaderHeight + promptListHeight + 8
        case .command:
            let shown = commands.count
            return Self.searchHeight + 1 + (shown == 0 ? Self.emptyHeight : CGFloat(shown) * Self.commandRowHeight + 8)
        case .spaces:
            return Self.searchHeight + 1 + CGFloat(max(spaceRows.count, 1)) * Self.spaceRowHeight + 8 + 1 + Self.spaceFooterHeight
        case .search:
            if !results.isEmpty { return Self.searchHeight + 1 + Self.resultsHeight + 1 + Self.footerHeight }
            return Self.searchHeight + 1 + Self.emptyHeight   // "No results", or the hint under a bare `?`
        case .sessions:
            let top = Self.searchHeight + (showsStartError ? 1 + Self.promptHeight : 0)
            if showsWelcome { return top + 1 + Self.welcomeHeight }
            guard showsSessionList else { return top + (showsFirstRunHint ? 1 + Self.firstRunHintHeight : 0) }
            return top + 1 + sessionListHeight + 8
        }
    }

    /// The session list's height: its headers and rows together, until it passes `SessionRowLayout.listMax` and scrolls (a paired Mac's tabs can run to dozens).
    var sessionListHeight: CGFloat {
        let headers = (shownTabs.isEmpty ? 0 : 1) + Set(peerListTabs.map(\.peer.id)).count + (shownRecent.isEmpty ? 0 : 1)
        let rows = CGFloat(headers) * Self.sessionHeaderHeight + CGFloat(sessionListCount) * Self.sessionRowHeight
        return min(rows, CGFloat(SessionRowLayout.listMax))
    }

    /// A tab on screen in the key window: what the shortcuts act on.
    var showsTerminal: Bool { keySurface.shown != nil }
}
