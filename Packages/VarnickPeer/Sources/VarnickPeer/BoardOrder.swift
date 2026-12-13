import Foundation

// The order of the session board's cards, so `make check-windows` can run it over made-up cards with no screen. Every column (Running, Stopped, Completed) is ordered by this one
// rule; the board only reads it and draws.

public enum BoardOrder {
    /// A card's last update, the one definition all three columns share: the latest of the dates the board knows for it. For a session here those are the transcript's last
    /// write (a prompt sent from this Mac, another Mac or the phone, and Claude's replies, are written there), when its turn last changed (running, waiting, done) and, for a pane
    /// with no turn file or not yet resumed, when it was last used. For a session on a paired Mac the board has the turn's date its host reported and its last use, not the
    /// transcript. A card in Completed or ended has the date it was marked done or ended. Nil when none is known, which sorts last.
    public static func updated(_ dates: [Date?]) -> Date? { dates.compactMap { $0 }.max() }

    /// One card's place in the order: its id, its title and its last update.
    public struct Entry: Equatable {
        public var id: UUID
        public var title: String
        public var updated: Date?

        public init(id: UUID, title: String, updated: Date?) {
            self.id = id
            self.title = title
            self.updated = updated
        }
    }

    /// Newest update first, a card with none last. Equal updates go by title (case and accents ignored), then by id, so two cards never trade places between one read and the next.
    /// A card that updates takes the top of its column; the selection follows its id, not its row.
    public static func ordered(_ entries: [Entry]) -> [Entry] {
        entries.sorted { a, b in
            if a.updated != b.updated { return (a.updated ?? .distantPast) > (b.updated ?? .distantPast) }
            let titles = a.title.compare(b.title, options: [.caseInsensitive, .diacriticInsensitive, .numeric])
            if titles != .orderedSame { return titles == .orderedAscending }
            return a.id.uuidString < b.id.uuidString
        }
    }
}
