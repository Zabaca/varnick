import Foundation

// The pure rules of the session board's Space filter (ADR 0058's amendments of 2026-12-09 and 2026-12-13), so `make check-windows` can run them over made-up ids with no screen: which cards a
// filter shows, what each row of the list counts (a Space, and each of its windows beneath it), how ⌘[ and ⌘] step, what a filter falls back to when a Space or a window goes, and what a
// card dropped on a Space or a window of the list does. The board only reads these and draws.

public enum BoardSpaces {
    /// What the board's list has chosen: every card, the cards of one Space, the cards of one window of a Space, or the cards whose tab is in no window (`noSpace`, not `none`: a `Filter?`
    /// compared with `.none` would be the Optional's).
    public enum Filter: Hashable {
        case all
        case space(UUID)
        case window(UUID)
        case noSpace
    }

    /// A tab window as the list knows it: the Space it is in, and the name of the display it is meant for, which names it ("Window on Studio Display", as the move picker does).
    public struct Window: Equatable, Hashable {
        public var id: UUID
        public var space: UUID
        public var display: String?

        public init(id: UUID, space: UUID, display: String?) {
            self.id = id
            self.space = space
            self.display = display
        }
    }

    /// Where a card's tab sits: the window and the Space of that window. Both nil for a tab in no window, or in a window that does not resolve.
    public struct Place: Equatable {
        public var space: UUID?
        public var window: UUID?

        public init(space: UUID?, window: UUID? = nil) {
            self.space = space
            self.window = window
        }

        public static let none = Place(space: nil)
    }

    /// The list shows from two Spaces on; with one the board is as it was before the filter.
    public static func listShows(spaceCount: Int) -> Bool { spaceCount >= 2 }

    /// The filter a board opens with: the current Space (the choice is not remembered), or All while the list is not shown.
    public static func opening(current: UUID, among spaces: [Space]) -> Filter {
        listShows(spaceCount: spaces.count) && spaces.contains { $0.id == current } ? .space(current) : .all
    }

    /// The filter in force. All while the list is not shown, and for a chosen Space that is gone (deleted while the board was up): a filter never hides cards behind a row that is not there.
    public static func resolved(_ chosen: Filter, among spaces: [Space], windows: [Window] = []) -> Filter {
        guard listShows(spaceCount: spaces.count) else { return .all }
        switch chosen {
        case .space(let id) where !spaces.contains(where: { $0.id == id }): return .all
        case .window(let id) where !listed(windows, among: spaces).contains(where: { $0.id == id }): return .all
        default: return chosen
        }
    }

    /// The windows the list can show: those in a Space that is in the list.
    public static func listed(_ windows: [Window], among spaces: [Space]) -> [Window] {
        windows.filter { window in spaces.contains { $0.id == window.space } }
    }

    /// Where a card is: the window its tab sits in and that window's Space. Nothing for a tab in no window (`window` nil: an unopened run, a tab whose window does not resolve, a tab of
    /// another Mac or one that closed) and for a window in a Space that is not in the list.
    public static func cardPlace(window: UUID?, among windows: [Window], spaces: [Space]) -> Place {
        guard let window, let found = listed(windows, among: spaces).first(where: { $0.id == window }) else { return .none }
        return Place(space: found.space, window: found.id)
    }

    /// Whether a card at `place` shows under `filter`.
    public static func shows(_ filter: Filter, cardAt place: Place) -> Bool {
        switch filter {
        case .all: true
        case .space(let id): place.space == id
        case .window(let id): place.window == id
        case .noSpace: place.space == nil
        }
    }

    /// How many of the cards (each given by its place) a row of the list counts: the cards it would show.
    public static func count(_ filter: Filter, cardsAt places: [Place]) -> Int {
        places.filter { shows(filter, cardAt: $0) }.count
    }

    /// The Spaces' rows, top to bottom: All, each Space in the Spaces' order, then No Space. It is always the whole list, so a row with no cards still steps; ⌘[ and ⌘] step through these,
    /// never through a window.
    public static func rows(among spaces: [Space]) -> [Filter] {
        [.all] + spaces.map { .space($0.id) } + [.noSpace]
    }

    /// What the list draws: the Spaces' rows with each Space's windows under it, in the order the windows were made. A Space with no window has none under it.
    public static func drawnRows(among spaces: [Space], windows: [Window]) -> [Filter] {
        let shown = listed(windows, among: spaces)
        return [.all] + spaces.flatMap { space in [.space(space.id)] + shown.filter { $0.space == space.id }.map { .window($0.id) } } + [.noSpace]
    }

    /// The names of a Space's windows, in order: "Window on <display>" as the move picker says it, a second window on the same display "Window on <display> 2", and "Window" for one with no
    /// display known.
    public static func windowTitles(in space: UUID, among windows: [Window]) -> [(id: UUID, title: String)] {
        var seen: [String: Int] = [:]
        return windows.filter { $0.space == space }.map { window in
            let base = window.display.map { "Window on " + $0 } ?? "Window"
            seen[base, default: 0] += 1
            return (window.id, seen[base]! > 1 ? "\(base) \(seen[base]!)" : base)
        }
    }

    /// ⌘] (`step` 1) or ⌘[ (-1): the row after or before `filter` in the list, wrapping round. Nil while the list is not shown, where the keys are the Space switch's, as before. A window's row
    /// steps from its Space's.
    public static func step(from filter: Filter, by step: Int, among spaces: [Space], windows: [Window] = []) -> Filter? {
        guard listShows(spaceCount: spaces.count) else { return nil }
        var from = resolved(filter, among: spaces, windows: windows)
        if case .window(let id) = from, let window = windows.first(where: { $0.id == id }) { from = .space(window.space) }
        return WindowFocus.cycle(from: from, by: step, in: rows(among: spaces))
    }

    // MARK: Dropping a card on the list (2026-12-13)

    /// What a card dropped on a row of the list does. The board's drop is the app's own move of a tab between windows (`LauncherModel.move(_:to:)`); this says which window.
    public enum Drop: Equatable {
        /// Nothing to do: the tab is already there, or the row takes no drop.
        case nothing
        /// The drop is refused, with the reason the list says.
        case refuse(String)
        /// Move the tab into this window.
        case move(window: UUID)
        /// The Space has no window: a new one is made in it, and the tab goes there.
        case moveToNewWindow(inSpace: UUID)
    }

    /// The card dropped: a tab open here, in a window or in none, or a card with no tab open here (a paired Mac's tab that no tab here shows, an ended or Completed one), which cannot move.
    public enum Dropped: Equatable {
        case noTab
        case tab(inWindow: UUID?)
    }

    /// What dropping a card on `row` does. A Space takes the tab into its window that last had the keyboard (`keyed`) when it still has one, else its first; a Space with no
    /// window gets a new one. A tab already in the Space or window dropped on stays where it is. A tab is always in a window, so always in a Space: All and No Space take no drop.
    public static func drop(on row: Filter, dropped: Dropped, windows: [Window], keyed: UUID? = nil, among spaces: [Space]) -> Drop {
        guard case .tab(let tabWindow) = dropped else { return .refuse("Only a tab open on this Mac can be moved to a window") }
        let known = listed(windows, among: spaces)
        switch row {
        case .all, .noSpace:
            return .nothing
        case .window(let id):
            guard known.contains(where: { $0.id == id }) else { return .refuse("That window is gone") }
            return tabWindow == id ? .nothing : .move(window: id)
        case .space(let id):
            guard spaces.contains(where: { $0.id == id }) else { return .refuse("That Space is gone") }
            let own = known.filter { $0.space == id }
            if let tabWindow, own.contains(where: { $0.id == tabWindow }) { return .nothing }
            guard let target = own.first(where: { $0.id == keyed }) ?? own.first else { return .moveToNewWindow(inSpace: id) }
            return .move(window: target.id)
        }
    }

    /// A card carries a chip with its Space's name only under All, and only when it has a Space: with one Space chosen every card is in it.
    public static func showsChip(under filter: Filter, cardSpace: UUID?) -> Bool {
        filter == .all && cardSpace != nil
    }
}
