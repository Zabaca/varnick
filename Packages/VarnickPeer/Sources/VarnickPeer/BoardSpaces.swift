import Foundation

// The pure rules of the session board's Space filter (ADR 0058's amendment of 2026-12-09), so `make check-windows` can run them over made-up ids with no screen: which cards a filter
// shows, what each row of the list counts, how ⌘[ and ⌘] step, and what a filter falls back to when a Space goes. The board only reads these and draws.

public enum BoardSpaces {
    /// What the board's list has chosen: every card, the cards of one Space, or the cards whose tab is in no window (`noSpace`, not `none`: a `Filter?` compared with `.none` would be the Optional's).
    public enum Filter: Hashable {
        case all
        case space(UUID)
        case noSpace
    }

    /// The list shows from two Spaces on; with one the board is as it was before the filter.
    public static func listShows(spaceCount: Int) -> Bool { spaceCount >= 2 }

    /// The filter a board opens with: the current Space (the choice is not remembered), or All while the list is not shown.
    public static func opening(current: UUID, among spaces: [Space]) -> Filter {
        listShows(spaceCount: spaces.count) && spaces.contains { $0.id == current } ? .space(current) : .all
    }

    /// The filter in force. All while the list is not shown, and for a chosen Space that is gone (deleted while the board was up): a filter never hides cards behind a row that is not there.
    public static func resolved(_ chosen: Filter, among spaces: [Space]) -> Filter {
        guard listShows(spaceCount: spaces.count) else { return .all }
        if case .space(let id) = chosen, !spaces.contains(where: { $0.id == id }) { return .all }
        return chosen
    }

    /// The Space a card is in: that of the window its tab sits in. Nil for a tab in no window (`windowSpace` nil: an unopened run, a tab whose window does not resolve, a tab of another
    /// Mac or one that closed) and for a Space that is not in the list.
    public static func cardSpace(windowSpace: UUID?, among spaces: [Space]) -> UUID? {
        windowSpace.flatMap { id in spaces.contains { $0.id == id } ? id : nil }
    }

    /// Whether a card in `space` shows under `filter`.
    public static func shows(_ filter: Filter, cardSpace space: UUID?) -> Bool {
        switch filter {
        case .all: true
        case .space(let id): space == id
        case .noSpace: space == nil
        }
    }

    /// How many of the cards (each given by its Space) a row of the list counts: the cards it would show.
    public static func count(_ filter: Filter, cardSpaces: [UUID?]) -> Int {
        cardSpaces.filter { shows(filter, cardSpace: $0) }.count
    }

    /// The list, top to bottom: All, each Space in the Spaces' order, then No Space. It is always the whole list, so a row with no cards still steps.
    public static func rows(among spaces: [Space]) -> [Filter] {
        [.all] + spaces.map { .space($0.id) } + [.noSpace]
    }

    /// ⌘] (`step` 1) or ⌘[ (-1): the row after or before `filter` in the list, wrapping round. Nil while the list is not shown, where the keys are the Space switch's, as before.
    public static func step(from filter: Filter, by step: Int, among spaces: [Space]) -> Filter? {
        guard listShows(spaceCount: spaces.count) else { return nil }
        return WindowFocus.cycle(from: resolved(filter, among: spaces), by: step, in: rows(among: spaces))
    }

    /// A card carries a chip with its Space's name only under All, and only when it has a Space: with one Space chosen every card is in it.
    public static func showsChip(under filter: Filter, cardSpace: UUID?) -> Bool {
        filter == .all && cardSpace != nil
    }
}
