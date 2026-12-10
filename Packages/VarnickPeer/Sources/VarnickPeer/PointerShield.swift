import Foundation

/// Whether a pointer event for a window beneath the overlay is dropped (ADR 0055, amendment of 2026-12-10, third). The overlay's window is one level above Varnick's tab windows, and
/// where it lies over one the views of that window must not hear the pointer: a terminal's I-beam, a hover that pushes a cursor or a divider's resize cursor would fight the
/// overlay's own (the board's resize band especially). The overlay's rounded shape is what covers the pointer; its transparent corners and everything outside its frame are the window beneath's.
public enum PointerShield {
    /// What arrived: the pointer moving, entering or leaving a view's tracking area, or a view asking for its cursor. Everything else (a click, a drag, a scroll, a key) is `other`.
    public enum Event: Equatable {
        case moved, entered, exited, cursorUpdate, other
    }

    /// Where the event's window lies against the overlay's: the overlay itself, a window beneath it (a lower level), or one at its level or above (the tab drag's label, the arrow).
    public enum Place: Equatable {
        case overlay, beneath, levelOrAbove
    }

    /// Whether `event`, addressed to a window at `place`, is dropped while the pointer is at `pointer`. `overlay` is the overlay's frame, nil when none is shown; frame and pointer are in
    /// the screen's coordinates (AppKit's, y up), and `radius` rounds the frame's corners. An exit is never dropped: it can only end a hover, and the pointer may have left the window beneath
    /// where the overlay's frame still holds it (the board lies past a window's edge), where a dropped exit would leave a hover on for good.
    public static func drops(_ event: Event, place: Place, overlay: WindowRect?, radius: Double, pointer: (x: Double, y: Double)) -> Bool {
        guard place == .beneath, let overlay else { return false }
        switch event {
        case .moved, .entered, .cursorUpdate: break
        case .exited, .other: return false
        }
        return BoardEdges.isInside((pointer.x - overlay.x, pointer.y - overlay.y), width: overlay.width, height: overlay.height, radius: radius)
    }
}
