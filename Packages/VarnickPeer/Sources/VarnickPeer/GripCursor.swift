import Foundation

/// The cursor over a pane's grip. A terminal's view holds an I-beam cursor rect over its whole area and sets it again whenever AppKit evaluates cursor rects, so a hand pushed once as the pointer
/// enters the grip is overridden at the next move and comes back at the one after: the cursor flickers. The grip's cursor is set on every move inside it instead, as a divider's is
/// (`DividerGrab`), and handed back once on leaving. Pure, so `make check-windows` can run it over made-up frames.
public enum GripCursor {
    /// The grip's own place in its pane's frame (the pane's top centre, `inset` below the top), in the same flipped space as the pane's frame.
    public static func rect(inPane frame: CGRect, width: CGFloat, height: CGFloat, inset: CGFloat) -> CGRect {
        CGRect(x: frame.midX - width / 2, y: frame.minY + inset, width: width, height: height)
    }

    public enum Step: Equatable {
        /// Set the hand now (and again at the next move).
        case set
        /// The pointer left the grip that held the cursor: set the arrow once and let the view under ask for its own.
        case giveBack
        /// Nothing to do.
        case none
    }

    /// What a mouse move does: `over` the grip with none shown (a maximized pane has none, `shown` false) or not, and whether the cursor is held from an earlier move.
    public static func step(over: Bool, shown: Bool, holding: Bool) -> Step {
        if over && shown { return .set }
        return holding ? .giveBack : .none
    }
}
