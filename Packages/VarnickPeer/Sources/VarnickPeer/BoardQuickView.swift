import Foundation

// The pure rules of the session board's quick view (ADR 0055's amendment of 2026-12-10), so `make check-windows` can run them with no screen: what a click, space, esc and a move of
// the selection do to the selection and the view, and how wide the view is and whether it sits beside the columns or over them. The board only calls these and draws.

public enum BoardQuickView {
    /// What the board holds of it: the selected card, whether the view of it is open, and the card a click is waiting on (see `tap`). None is remembered between openings.
    public struct State: Equatable {
        public var selection: UUID?
        public var open: Bool
        public var pending: UUID?

        public init(selection: UUID? = nil, open: Bool = false, pending: UUID? = nil) {
            self.selection = selection
            self.open = open
            self.pending = pending
        }

        /// The view shows while it is open and a card is selected.
        public var shows: Bool { open && selection != nil }
    }

    /// What a click, once it has settled, does to the view: it opens on the card, or on the selected card while its view is open, it closes.
    public static func click(_ card: UUID, in state: State) -> State {
        State(selection: card, open: !(state.selection == card && state.open))
    }

    public enum Tap: Equatable {
        /// A first tap: the card is selected now, and the view changes only if no second tap comes within the double-click interval (`settle`), so the card does not move under a double click.
        case waitForSecondTap
        /// A second tap on the card in time: it opens the session, and the view has not changed.
        case doubleTap
    }

    /// A tap (a click without a drag) on a card.
    public static func tap(_ card: UUID, in state: State) -> (state: State, tap: Tap) {
        state.pending == card
            ? (State(selection: card, open: state.open), .doubleTap)
            : (State(selection: card, open: state.open, pending: card), .waitForSecondTap)
    }

    /// The double-click interval has passed since the first tap on `card`: the click takes effect, unless a second tap, another selection or space has come meanwhile.
    public static func settle(_ card: UUID, in state: State) -> State {
        state.pending == card && state.selection == card ? click(card, in: state) : state
    }

    /// Space: opens the view on the selected card, or closes it, at once. With no card selected there is nothing to show, so it stays closed.
    public static func space(_ state: State) -> State {
        State(selection: state.selection, open: state.selection != nil && !state.open)
    }

    /// The view closed (esc, its close button, a card dragged, the board or its tab left).
    public static func closed(_ state: State) -> State { State(selection: state.selection) }

    /// The selection moved (an arrow, a card leaving the board, a Space row chosen): the view stays open and follows it, and closes when no card is selected. A click waiting on another
    /// card is dropped.
    public static func selecting(_ selection: UUID?, in state: State) -> State {
        State(selection: selection, open: state.open && selection != nil, pending: state.pending == selection ? state.pending : nil)
    }

    public enum Escape: Equatable { case cancelQuestion, closeView, closeBoard }

    /// What esc does: answers a question on a card first, then closes the view, and only then the board.
    public static func escape(questionAsked: Bool, viewOpen: Bool) -> Escape {
        questionAsked ? .cancelQuestion : viewOpen ? .closeView : .closeBoard
    }

    // MARK: Width

    /// The view takes this share of the board's width, and at least `paneMinimum` points.
    public static let paneShare = 0.38
    public static let paneMinimum = 340.0
    /// The narrowest a column is left at when the view sits beside the columns (the lead's figure: a card's title, pills and turn each truncate). Three columns, the gaps between them
    /// and the padding on each side of them (`columnGap`, `columnsPadding`, which the board draws with) make `columnsMinimum`.
    public static let columnMinimum = 130.0
    public static let columnGap = 8.0
    public static let columnsPadding = 6.0

    public static var columnsMinimum: Double { 3 * columnMinimum + 2 * columnGap + 2 * columnsPadding }

    public struct Layout: Equatable {
        /// The view's width.
        public var width: Double
        /// It lies over the right-hand part of the columns instead of taking room from them.
        public var overlays: Bool
    }

    /// The view's width and place for a board `boardWidth` points wide whose Space list (with its rule) takes `listWidth` (0 when it is not shown): beside the columns when they keep at
    /// least `columnsMinimum`, else over their right-hand part. Never wider than the room the columns have, so it never covers the Space list.
    public static func layout(boardWidth: Double, listWidth: Double) -> Layout {
        let room = max(0, boardWidth - listWidth)
        let width = min(max(boardWidth * paneShare, paneMinimum), room)
        return Layout(width: width, overlays: room - width < columnsMinimum)
    }

    // MARK: Scroll

    /// The screen's scroll view measured: `height` is the content's, `lastHeight` its height at the last measure, `maxY` where its bottom is in the view and `viewport` the view's height.
    /// A new height is the screen changing, which keeps `following` and scrolls to the end only while following; the same height with the bottom out of view is the user having scrolled up,
    /// and with it in view, back at the bottom.
    public static func follow(following: Bool, height: Double, lastHeight: Double?, maxY: Double, viewport: Double) -> (following: Bool, scrollToEnd: Bool) {
        if height != lastHeight { return (following, following) }
        let atBottom = maxY <= viewport + 2
        return (atBottom, false)
    }
}
