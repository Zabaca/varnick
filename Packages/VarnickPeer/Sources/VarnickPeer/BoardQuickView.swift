import Foundation

// The pure rules of the session board's quick view (ADR 0055's amendment of 2026-12-10), so `make check-windows` can run them with no screen: what a click, space, esc and a move of
// the selection do to the selection and the view, and how wide the view is and whether it sits beside the columns or over them. The board only calls these and draws.

public enum BoardQuickView {
    /// What the board holds of it: the selected card, and whether the view of it is open. Neither is remembered between openings.
    public struct State: Equatable {
        public var selection: UUID?
        public var open: Bool

        public init(selection: UUID? = nil, open: Bool = false) {
            self.selection = selection
            self.open = open
        }

        /// The view shows while it is open and a card is selected.
        public var shows: Bool { open && selection != nil }
    }

    /// A click (without a drag) on a card: it is selected and the view opens on it; on the selected card while its view is open, the view closes.
    public static func click(_ card: UUID, in state: State) -> State {
        State(selection: card, open: !(state.selection == card && state.open))
    }

    /// Space: opens the view on the selected card, or closes it. With no card selected there is nothing to show, so it stays closed.
    public static func space(_ state: State) -> State {
        State(selection: state.selection, open: state.selection != nil && !state.open)
    }

    /// The selection moved (an arrow, a card leaving the board, a Space row chosen): the view stays open and follows it, and closes when no card is selected.
    public static func selecting(_ selection: UUID?, in state: State) -> State {
        State(selection: selection, open: state.open && selection != nil)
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
    /// The narrowest a column is left at when the view sits beside the columns: a card's title, pills and turn each truncate, and under this they say little. Three columns, the gaps
    /// between them and the board's padding around them (`columnGap`, `columnsPadding`) make `columnsMinimum`.
    public static let columnMinimum = 170.0
    public static let columnGap = 8.0
    public static let columnsPadding = 12.0

    public static var columnsMinimum: Double { 3 * columnMinimum + 2 * columnGap + columnsPadding }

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
}
