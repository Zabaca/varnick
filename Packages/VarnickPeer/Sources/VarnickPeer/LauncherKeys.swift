import Foundation

/// Which keys move the launcher's selection, decided before the search field sees them. ↑ and ↓ used to reach `LauncherModel.move` only through the field's own key handlers, so any
/// state in which the field kept an arrow for itself (the caret moving through the text) left every list unselectable while typing still worked. The key monitor asks this first, so a
/// plain ↑ or ↓ moves the selection whatever the field is doing, and everything else (typing, ⇧ or ⌘ with an arrow, ↩, ⇥, esc) goes on to the field as before. Pure, so
/// `make check-keys` can run it over made-up presses.
public enum LauncherKeys {
    public static let upArrow = 126
    public static let downArrow = 125

    /// The step of a key press in the launcher: -1 for ↑, 1 for ↓, nil when the monitor leaves the key to the field.
    /// - `hasModifiers`: ⌘, ⌥, ⌃ or ⇧ is held; those chords are the field's (⌘↑ goes to the start of the text) and keep the handlers they had.
    /// - `composing`: an input method holds marked text, whose candidates ↑ and ↓ choose.
    /// - `renaming`: a Space's name is being typed into its own field, which owns every key until it is saved or cancelled.
    public static func step(keyCode: Int, hasModifiers: Bool, composing: Bool, renaming: Bool) -> Int? {
        guard !hasModifiers, !composing, !renaming else { return nil }
        switch keyCode {
        case upArrow: return -1
        case downArrow: return 1
        default: return nil
        }
    }
}
