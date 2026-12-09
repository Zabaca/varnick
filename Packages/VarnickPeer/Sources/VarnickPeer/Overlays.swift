import Foundation

/// What may open and close over what in the overlay's window (slice (c) of option 06 of `tabs-tied-to-one-window`): the launcher's search, the session board, Settings, Resources and
/// the Restart, update and Quit cards, one at a time. A card is the one that is never replaced or closed by anything but its own answer: the Quit card asks whether to keep or end
/// sessions, the Restart cards a restart and an update's install, and a Space switch, a notice or a hide must not lose one.
public enum Overlays {
    public enum Content: Equatable, CaseIterable {
        case launcher, board, settings, resources, card
    }

    /// Whether `content` may come up now. While a card is asked only a card does (the same one asked again, or the other kind: the caller answers the first before it asks).
    public static func mayOpen(_ content: Content, whileCardUp: Bool) -> Bool {
        content == .card || !whileCardUp
    }

    /// Whether a close that is not an answer (a switch, a notice, a hide, another overlay) may close `content`: not a card that is asked.
    public static func mayClose(_ content: Content, whileCardUp: Bool) -> Bool {
        !(content == .card && whileCardUp)
    }

    /// Whether the overlay window losing the keyboard cancels the Quit card. Only when the overlay is the card: asking the card over another overlay (Settings, the launcher, the board)
    /// orders that one out first, and its resigning must not cancel the card just asked.
    public static func resignCancels(_ content: Content, quitAsked: Bool) -> Bool {
        content == .card && quitAsked
    }

    /// An overlay that holds a card with none asked: it shows nothing and nothing in it answers, so it closes.
    public static func isEmptyCard(_ content: Content, restartAsked: Bool, quitAsked: Bool) -> Bool {
        content == .card && !restartAsked && !quitAsked
    }

    /// Where the keyboard goes when a card answered No leaves Varnick up (`SelfUpdate.afterNotNow`): to where it was before the card, or to the panel when that was in no window
    /// of the current Space (the card was asked over a window of a Space since switched away from: that window is ordered out, and bringing it forward would show it).
    public static func keyboardAfterNo<W: Hashable>(cameFrom: Spaces.Place<W>?, inCurrentSpace: Bool) -> Spaces.Place<W> {
        guard let cameFrom else { return .panel }
        switch cameFrom {
        case .panel: return .panel
        case .window: return inCurrentSpace ? cameFrom : .panel
        }
    }
}
