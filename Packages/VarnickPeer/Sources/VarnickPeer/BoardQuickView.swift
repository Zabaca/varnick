import Foundation

// The pure rules of the session board's quick view (ADR 0055's amendments of 2026-12-10, fourth and sixth), so `make check-windows` can run them with no screen: what a click, space, esc and a move of
// the selection do to the selection and the view, and where the popup lies over the board. The board only calls these and draws.

public enum BoardQuickView {
    /// What the board holds of it: the selected card, whether the view of it is open, the card whose first tap's view opening waits (`pending`), and the card tapped within the system's
    /// double-click interval (`tapped`), so a second tap opens the session even after the view has settled. None is remembered between openings. A tap lands on a card only while the view is
    /// closed: an open view has the dimmed board over the cards, so a second tap after the view has settled lands on the dim (`dimClicked`).
    public struct State: Equatable {
        public var selection: UUID?
        public var open: Bool
        public var pending: UUID?
        public var tapped: UUID?

        public init(selection: UUID? = nil, open: Bool = false, pending: UUID? = nil, tapped: UUID? = nil) {
            self.selection = selection
            self.open = open
            self.pending = pending
            self.tapped = tapped
        }

        public var shows: Bool { open && selection != nil }
    }

    public enum Tap: Equatable {
        /// A first tap: the card is selected now, and the view opens on it only if no second tap comes (`settle`), so the card does not move under a double click.
        case waitForSecondTap
        /// A second tap on the card within the double-click interval: it opens the session, and a view opening still waiting is dropped.
        case doubleTap
    }

    /// A tap (a click without a drag) on a card.
    public static func tap(_ card: UUID, in state: State) -> (state: State, tap: Tap) {
        state.tapped == card
            ? (State(selection: card, open: state.open), .doubleTap)
            : (State(selection: card, open: state.open, pending: card, tapped: card), .waitForSecondTap)
    }

    /// The wait for a second tap is over (`settleDelay`, or the system's interval when that is shorter): the view opens on the card, unless the selection moved, space was pressed or a second
    /// tap came meanwhile.
    public static func settle(_ card: UUID, in state: State) -> State {
        state.pending == card && state.selection == card ? State(selection: card, open: true, tapped: state.tapped) : state
    }

    /// The system's double-click interval is over: a tap now is a first tap again.
    public static func forget(_ state: State) -> State {
        State(selection: state.selection, open: state.open, pending: state.pending)
    }

    /// How long the view waits for a second tap: the system's double-click interval, which is the user's setting and can be long, cut to this.
    public static let settleDelay = 0.5

    /// Space: opens the view on the selected card, or closes it, at once. With no card selected there is nothing to show, so it stays closed.
    public static func space(_ state: State) -> State {
        State(selection: state.selection, open: state.selection != nil && !state.open)
    }

    /// The view closed (esc, its close button, a card dragged, the board or its tab left).
    public static func closed(_ state: State) -> State { State(selection: state.selection) }

    /// The selection moved (an arrow, a card leaving the board, a Space row chosen): the view stays open and follows it, and closes when no card is selected. A click waiting on another
    /// card is dropped.
    public static func selecting(_ selection: UUID?, in state: State) -> State {
        State(selection: selection, open: state.open && selection != nil, pending: state.pending == selection ? state.pending : nil,
              tapped: state.tapped == selection ? state.tapped : nil)
    }

    public enum Escape: Equatable { case cancelQuestion, closeView, closeBoard }

    /// What esc does: answers a question on a card first, then closes the view, and only then the board.
    public static func escape(questionAsked: Bool, viewOpen: Bool) -> Escape {
        questionAsked ? .cancelQuestion : viewOpen ? .closeView : .closeBoard
    }

    // MARK: Place

    /// The popup is this share of the board's width from each side, so it takes the middle 76%; the least it is wide (it fits an 80-column screen with its padding), so on a narrow board it
    /// takes smaller side insets; and the least it keeps clear of the board's sides and bottom, past the band the board's edges take for resizing (`BoardEdges.cornerSize`, with room beside it).
    public static let sideShare = 0.12
    public static let widthMinimum = 600.0
    public static let clearance = BoardEdges.cornerSize + 10
    public static let topGap = 12.0

    public struct Frame: Equatable {
        public var left: Double
        public var top: Double
        public var width: Double
        public var height: Double
    }

    /// Where the popup lies, in the board below its header, which is `boardWidth` by `areaHeight`: centred, `sideShare` in from each side but `widthMinimum` wide if the board allows, and never
    /// closer than `clearance` to a side; from `topGap` below the header down to `clearance` above the bottom.
    public static func frame(boardWidth: Double, areaHeight: Double) -> Frame {
        let width = min(max(boardWidth * (1 - 2 * sideShare), widthMinimum), max(0, boardWidth - 2 * clearance))
        return Frame(left: (boardWidth - width) / 2, top: topGap, width: width, height: max(0, areaHeight - topGap - clearance))
    }

    public enum DimClick: Equatable {
        case closeView
        /// The second click of a slow double click, after the view has settled.
        case openSession
    }

    /// How far apart, in points, two clicks may be and still be a double click in place (the order of the system's own tolerance).
    public static let doubleClickRadius = 5.0

    public static func near(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Bool {
        let dx = a.x - b.x, dy = a.y - b.y
        return dx * dx + dy * dy <= doubleClickRadius * doubleClickRadius
    }

    /// A click on the dimmed board behind the popup closes the view and does nothing else (the card or the Space row under it is neither selected nor opened), except as the second click of a
    /// double click in place: within the double-click interval of a tap on the selected card (`tapped`), at the point of that tap (`nearTap`, from `near`), it opens the session.
    public static func dimClicked(_ state: State, nearTap: Bool) -> (state: State, click: DimClick) {
        nearTap && state.selection != nil && state.tapped == state.selection ? (State(selection: state.selection), .openSession) : (closed(state), .closeView)
    }

    /// A question shown on a card (Done or Restart on a working session) closes the view, which would cover it.
    public static func asked(_ state: State) -> State { closed(state) }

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
