import Foundation

// The panel's retirement (slice (d) of option 06 of `tabs-tied-to-one-window`): with no panel, every tab is in a window, and a Space with no window shows the launcher over the main display (the stage). The pure rules for
// what that needs, so `make check-windows` can run them over made-up ids: where a tab nobody aimed lands, which tabs an older file leaves in no window, and what the show shortcut
// brings up. The app only makes the windows and orders them. A window is any `Hashable` id (the app's is a tab window's UUID).

public enum Stage {
    /// Where a tab goes.
    public enum Landing<W: Hashable>: Equatable {
        case window(W)
        /// No window in the current Space to take it: a window is made on the main display.
        case newWindow
    }

    /// Where a tab lands. `wanted` is the window that was aimed at (the window the launcher was brought up from, or the opener's: it may be in a hidden Space, where the tab waits
    /// unshown); when no such window exists (`all`), the current Space's key window `key`, else that Space's first window (`inSpace`, in creation order), else a new window. A window in
    /// `pending` (⌘⇧N made it for the launcher and it is still empty) takes only a tab aimed at it: any other tab would end its being new under the launcher, so the rest pass it by.
    public static func landing<W: Hashable>(wanted: W?, all: [W], key: W?, inSpace: [W], pending: Set<W> = []) -> Landing<W> {
        if let wanted, all.contains(wanted) { return .window(wanted) }
        if let key, inSpace.contains(key), !pending.contains(key) { return .window(key) }
        if let first = inSpace.first(where: { !pending.contains($0) }) { return .window(first) }
        return .newWindow
    }

    /// The tabs a saved file leaves in no window: those with no window, or one that is not saved. An older build's panel held them; they all go into one new window of the current Space.
    public static func strays<ID>(tabs: [(id: ID, window: UUID?)], windows: Set<UUID>) -> [ID] {
        tabs.filter { WindowTabs.owner(of: $0.window, windows: windows) == nil }.map(\.id)
    }

    /// What the show shortcut brings up in the current Space.
    public enum Show: Equatable {
        /// Its windows, where they were.
        case windows
        /// The launcher over the main display (no window to show), with the first-run hint under it on the first launch.
        case launcher
    }

    public static func showBrings(windowsInSpace: Int) -> Show { windowsInSpace == 0 ? .launcher : .windows }

    /// Whether closing the launcher (or any overlay) over the stage also hides Varnick: with no window there is nothing to leave up.
    public static func hidesWhenClosed(windowsInSpace: Int) -> Bool { windowsInSpace == 0 }

    /// What a closed window's tabs and keyboard do, as `Spaces.heir` says it with no panel: the tabs go to the window before it, and
    /// closing is refused when the last window holds tabs.
    public static func closeRefusal(order: [UUID], closing: UUID, holdsTabs: Bool) -> String? {
        if case .refused = Spaces.heir(closing: closing, order: order, holdsTabs: holdsTabs, panelExists: false) {
            return "The Space's last window holds tabs: move them to another Space or end them first"
        }
        return nil
    }
}
