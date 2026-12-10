import Foundation

/// Whether a pointer event for a window beneath the overlay is dropped (ADR 0055, amendment of 2026-12-10, third), so no view there sets a cursor or a hover under it.
/// Every overlay content is covered the same way; the overlay's rounded shape covers the pointer, its transparent corners do not.
public enum PointerShield {
    /// What arrived; `exited` says whether it ends a hover (its tracking area reports enter and exit) or only a cursor update. Clicks, drags, scrolls and keys are `other`.
    public enum Event: Equatable {
        case moved, entered, exited(endsHover: Bool), cursorUpdate, other
    }

    /// Where the event's window lies against the overlay's: the overlay itself, a window beneath it (a lower level), or one at its level or above.
    public enum Place: Equatable {
        case overlay, beneath, levelOrAbove
    }

    /// Whether `event` for a window at `place` is dropped, `pointer` and the frames in screen coordinates. Not an exit that ends a hover: the board can lie past a window's edge, and a dropped exit would leave it on.
    /// `overlay` is nil with none shown; `display` is the one the overlay is on, so a part of it that lies past that display shields nothing there.
    public static func drops(_ event: Event, place: Place, overlay: WindowRect?, display: WindowRect?, radius: Double, pointer: (x: Double, y: Double)) -> Bool {
        guard place == .beneath, let overlay else { return false }
        switch event {
        case .moved, .entered, .cursorUpdate, .exited(endsHover: false): break
        case .exited(endsHover: true), .other: return false
        }
        if let display, !contains(pointer, in: display, radius: 0) { return false }
        return contains(pointer, in: overlay, radius: radius)
    }

    /// Whether `point` is in `shape`, its corners rounded by `radius` (y up, the low edges in and the high ones out, as a window's are): the shape that takes the pointer.
    public static func contains(_ point: (x: Double, y: Double), in shape: WindowRect, radius: Double) -> Bool {
        let x = point.x - shape.x, y = point.y - shape.y
        guard x >= 0, y >= 0, x < shape.width, y < shape.height else { return false }
        let centre = (x: min(max(x, radius), shape.width - radius), y: min(max(y, radius), shape.height - radius))
        return (x - centre.x) * (x - centre.x) + (y - centre.y) * (y - centre.y) <= radius * radius
    }
}
