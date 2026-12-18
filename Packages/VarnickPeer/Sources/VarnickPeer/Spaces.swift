import Foundation

// The pure rules of Spaces (option 06 of `tabs-tied-to-one-window`, slice (a)), so `make check-windows` can run them over made-up ids and displays with no screen: what a switch
// orders out and in and who gets the keyboard, a closed window's heir, the `:` list's rows, a new Space's name and display, which Space a ⌃⌥ digit reaches, and the fallbacks when
// saved state is read. The app only orders windows, keys them and draws. A window is any `Hashable` id (the app's is a tab window's UUID); the stage, which holds no window, is `Place.panel` (the case's name is from before slice (d) of the
// option retired the panel).

/// A named set of Varnick windows (CONTEXT.md, Space), as it is saved.
public struct Space: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// The saved list of Spaces, read lossily: an element that doesn't decode is skipped, and a value that isn't a list is none, so a bad Space never fails the whole saved state.
public struct SpaceList: Codable, Equatable {
    public var spaces: [Space]

    public init(_ spaces: [Space]) { self.spaces = spaces }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        spaces = ((try? container.decode([Lossy<Space>].self)) ?? []).compactMap(\.value)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(spaces)
    }
}

public enum Spaces {
    public static let nameLimit = 20

    // MARK: Names

    /// A typed name: trimmed, cut to `nameLimit`, trimmed again.
    public static func normalized(_ typed: String) -> String {
        String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(nameLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether `name` is another Space's, ignoring case (no two names may be equal).
    public static func isTaken(_ name: String, among spaces: [Space], except id: UUID? = nil) -> Bool {
        spaces.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The name the menu's New Space gives: "Space n" with the lowest n not taken.
    public static func nextName(among spaces: [Space]) -> String {
        var n = 1
        while isTaken("Space \(n)", among: spaces) { n += 1 }
        return "Space \(n)"
    }

    // MARK: The keyboard and the windows

    /// Where the keyboard is, or goes: a window, or the stage (the panel before slice (d)).
    public enum Place<W: Hashable>: Hashable {
        case window(W)
        case panel
    }

    /// What a switch does. `out` is every window not in the Space switched to, `in` the windows of it in creation order, and `keyboard` who has the keyboard after: nil is nobody
    /// (slice (d), with no window and no panel).
    public struct Switch<W: Hashable>: Equatable {
        public var out: [W]
        public var `in`: [W]
        public var keyboard: Place<W>?
    }

    /// The switch to `target`. The keyboard goes to the place last keyed in it (a window of it, or the panel), else its first window in creation order, else the panel.
    /// `windows` are every window in creation order, each with its Space. `panelExists` is false once the panel is gone (slice (d)).
    public static func switching<W: Hashable>(to target: UUID, windows: [(id: W, space: UUID)], lastKeyed: Place<W>?, panelExists: Bool = true) -> Switch<W> {
        let here = windows.filter { $0.space == target }.map(\.id)
        let keyboard: Place<W>?
        switch lastKeyed {
        case .window(let id)? where here.contains(id): keyboard = .window(id)
        case .panel? where panelExists: keyboard = .panel
        default: keyboard = here.first.map { .window($0) } ?? (panelExists ? .panel : nil)
        }
        return Switch(out: windows.filter { $0.space != target }.map(\.id), in: here, keyboard: keyboard)
    }

    // MARK: Closing a window

    /// Where a closed window's tabs and keyboard go.
    public enum Heir<W: Hashable>: Equatable {
        /// The window before it in ⌘` order, or the one after it if it was the first.
        case window(W)
        /// The Space's last window: its tabs go into the panel (slices (a) to (c)).
        case panel
        /// The Space's last window holds tabs and there is no panel to take them (slice (d)): closing is refused.
        case refused
        /// The Space's last window holds no tab and there is no panel (slice (d)): a blank stage.
        case stage
    }

    /// The heir of `closing`, which is in `order`, the windows of its Space in creation order (the ⌘` order).
    public static func heir<W: Hashable>(closing: W, order: [W], holdsTabs: Bool, panelExists: Bool = true) -> Heir<W> {
        let others = order.filter { $0 != closing }
        guard !others.isEmpty else { return panelExists ? .panel : (holdsTabs ? .refused : .stage) }
        guard let at = order.firstIndex(of: closing) else { return .window(others[0]) }
        return .window(at > 0 ? order[at - 1] : order[at + 1])
    }

    // MARK: The `:` list

    /// Whether a query is the `:` list rather than a prompt (user's rule of 2026-12-08, set by the coordinator on their behalf): it starts with a colon, and what follows could be a Space's
    /// name, so pasted `::before`, `:root {…}` or `:)` stay prompts. After the colon: one line of at most `nameLimit` characters, not beginning with whitespace, punctuation or a symbol.
    public static func isQuery(_ query: String) -> Bool {
        guard query.hasPrefix(":") else { return false }
        let rest = query.dropFirst()
        guard rest.count <= nameLimit, !rest.contains(where: \.isNewline), let first = rest.first else { return rest.isEmpty }
        let notNames = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)
        return !first.unicodeScalars.contains { notNames.contains($0) }
    }

    /// One row of the `:` list.
    public enum Row: Equatable {
        case space(UUID)
        /// "New Space ‘name’", the name already cut to `nameLimit`.
        case new(String)
    }

    /// The rows for what is typed after `:`, as `!`'s list ranks: the exact name (ignoring case), then names that start with it, then names that contain it, each in the
    /// Spaces' order; nothing typed lists every Space. Then a last row, New Space, whenever something is typed and no name equals it (cut as a name is) ignoring case.
    public static func rows(for typed: String, among spaces: [Space]) -> [Row] {
        let raw = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = raw.lowercased()
        guard !q.isEmpty else { return spaces.map { .space($0.id) } }
        func key(_ space: Space) -> String { space.name.lowercased() }
        let exact = spaces.filter { key($0) == q }
        let starts = spaces.filter { key($0) != q && key($0).hasPrefix(q) }
        let contains = spaces.filter { key($0) != q && !key($0).hasPrefix(q) && key($0).contains(q) }
        var rows = (exact + starts + contains).map { Row.space($0.id) }
        let name = normalized(raw)
        if !name.isEmpty, exact.isEmpty, !isTaken(name, among: spaces) { rows.append(.new(name)) }
        return rows
    }

    /// What ⇥ makes of the query: `:` and the Space's name. Nil for a name `isQuery` would not take (one saved before names were checked): typing it would be a prompt, so ⇥ does nothing.
    public static func completion(of space: Space) -> String? {
        let query = ":" + space.name
        return isQuery(query) ? query : nil
    }

    // MARK: Editing from the `:` list (slice (b))

    /// What ⌃R's ↩ comes to: the name to save, or why not (said on the row).
    public enum Rename: Equatable {
        case ok(String)
        case refused(String)
    }

    /// `typed` as the new name of `id`: cut as a name is, and refused when empty or another Space's (ignoring case; the Space's own name in another case is fine).
    public static func rename(_ id: UUID, to typed: String, among spaces: [Space]) -> Rename {
        let name = normalized(typed)
        if name.isEmpty { return .refused("A Space needs a name") }
        if !isQuery(":" + name) { return .refused("A name is one line and does not start with punctuation, a symbol or an emoji, or the : list could not find it") }
        if isTaken(name, among: spaces, except: id) { return .refused("Another Space is already called ‘\(name)’") }
        return .ok(name)
    }

    /// What deleting a Space comes to. The `:` list has no key for it (2026-12-09: the field's own ⌘⌫ took it, and a Space now goes by itself, below); `pruning` is its one caller.
    public enum Deletion: Equatable {
        /// Delete it. `switchTo` is the Space to go to when it is the current one: the one before it, else the one after.
        case allowed(switchTo: UUID?)
        case refused(String)
    }

    /// Deleting `id`, which holds no tab (`pruning` asks only of Spaces with no window): never the last Space.
    public static func deletion(of id: UUID, among spaces: [Space], current: UUID) -> Deletion {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return .refused("There is no such Space") }
        guard spaces.count > 1 else { return .refused("The last Space stays") }
        guard id == current else { return .allowed(switchTo: nil) }
        return .allowed(switchTo: spaces[at > 0 ? at - 1 : at + 1].id)
    }

    // MARK: A Space with no window goes (2026-12-09)

    /// What `pruning` comes to.
    public struct Pruned: Equatable {
        /// The Spaces left, in their order.
        public var spaces: [Space]
        /// The Spaces deleted, in the order they went.
        public var removed: [UUID]
        /// The Space to be on: the current one, or when it went the Space before it, else the one after it (`deletion`'s rule, over the Spaces that stay).
        public var current: UUID

        public init(spaces: [Space], removed: [UUID], current: UUID) {
            self.spaces = spaces
            self.removed = removed
            self.current = current
        }
    }

    /// The Spaces that go because no window is in them (2026-12-09), each by `deletion`, so the last stays (the current one, tried last, when all are empty). `occupied` is every Space with a
    /// window, shown or not; `considering` limits which may go to those just left (by a window or a switch), nil being all, at launch.
    public static func pruning(_ spaces: [Space], current: UUID, occupied: Set<UUID>, considering: Set<UUID>? = nil) -> Pruned {
        var left = spaces
        var now = current
        var removed: [UUID] = []
        let empty = spaces.map(\.id).filter { !occupied.contains($0) && (considering?.contains($0) ?? true) }
        for id in empty.filter({ $0 != current }) + empty.filter({ $0 == current }) {
            guard case .allowed(let switchTo) = deletion(of: id, among: left, current: now) else { continue }
            left.removeAll { $0.id == id }
            removed.append(id)
            if let switchTo { now = switchTo }
        }
        return Pruned(spaces: left, removed: removed, current: now)
    }

    /// `resolve`'s result with the Spaces that hold no window removed, at launch. The current Space, if it went, falls back as `resolve` falls back for one it does not know: the first.
    public static func prunedAtLaunch<W: Hashable>(_ resolved: Resolved<W>) -> Resolved<W> {
        let pruned = pruning(resolved.spaces, current: resolved.current, occupied: Set(resolved.windowSpace.values))
        let current = pruned.removed.contains(resolved.current) ? pruned.spaces[0].id : resolved.current
        return Resolved(spaces: pruned.spaces, current: current, windowSpace: resolved.windowSpace)
    }

    /// Why ⇧↩ can't move the window the launcher was asked from into `target`, nil when it can. `windowSpace` is that window's Space, nil when it was asked over no window (the
    /// stage); `pendingNew` is a window ⌘⇧N made that holds no tab yet.
    public static func moveRefusal(windowSpace: UUID?, pendingNew: Bool, to target: UUID) -> String? {
        guard let windowSpace else { return "Ask from a window: with no window open there is nothing to move" }
        if pendingNew { return "This window has no tab yet" }
        if windowSpace == target { return "This window is already in that Space" }
        return nil
    }

    // MARK: The window strip

    /// The word a tab window's strip shows for its Space: `:` and the Space's name, only while there are two or more Spaces. Nil with one Space, or for a window in no Space or one that is not
    /// in `spaces`. ADR 0058's amendment of 2026-12-10 has the rule's account.
    public static func stripWord(of space: UUID?, among spaces: [Space]) -> String? {
        guard spaces.count >= 2, let name = spaces.first(where: { $0.id == space })?.name else { return nil }
        return ":" + name
    }

    // MARK: Keys

    /// The ⌃⌥ digits registered: one for each Space that exists, up to nine, and none while there is only one Space (user's rule of 2026-12-08, set by the coordinator on their behalf):
    /// the keys are not Varnick's until a second Space exists, and a key with no Space behind it stays with the app that has it.
    public static func registeredKeys(spaceCount: Int) -> [Int] { spaceCount < 2 ? [] : (1...9).filter { $0 <= spaceCount } }

    /// The Space ⌃⌥`digit` (1 to 9) reaches: the nth in the Spaces' order (creation order until the user drags one, `moving`), nil past the last.
    public static func space(forDigit digit: Int, among spaces: [Space]) -> UUID? {
        spaces.indices.contains(digit - 1) && (1...9).contains(digit) ? spaces[digit - 1].id : nil
    }

    // MARK: Reordering from the board's list

    /// `spaces` with `id` moved to the position `target` has (the others shift by one), as dragging a row of the board's list onto another does; the order is the one the ⌃⌥ digits,
    /// ⌘[ and ⌘] and the `:` list follow. Unchanged for an id or target not in the list, or `id` dropped on itself.
    public static func moving(_ id: UUID, onto target: UUID, among spaces: [Space]) -> [Space] {
        guard id != target, let from = spaces.firstIndex(where: { $0.id == id }), let to = spaces.firstIndex(where: { $0.id == target }) else { return spaces }
        var moved = spaces
        moved.insert(moved.remove(at: from), at: to)
        return moved
    }

    /// What a dragged Space row carries. A card carries its bare id, so the prefix keeps the two apart: `draggedSpace` takes only this form, and a card's id read as a UUID never
    /// matches it.
    public static func dragPayload(of id: UUID) -> String { dragPrefix + id.uuidString }

    /// The Space a dropped string is, or nil for anything else (a card's bare id included).
    public static func draggedSpace(from payload: String) -> UUID? {
        payload.hasPrefix(dragPrefix) ? UUID(uuidString: String(payload.dropFirst(dragPrefix.count))) : nil
    }

    private static let dragPrefix = "space:"

    /// The Space ⌘] (`step` 1) or ⌘[ (-1) goes to: the one after or before `current` in the Spaces' order, wrapping round. Nil with fewer than two Spaces, where the keys do nothing and
    /// are not taken. A `current` not in the list (it should always be) goes to the first Space forward and the last back, as `WindowFocus.cycle` does.
    public static func neighbour(of current: UUID, by step: Int, among spaces: [Space]) -> UUID? {
        WindowFocus.cycle(from: current, by: step, in: spaces.map(\.id))
    }

    // MARK: A new Space's window

    /// The display a new Space's blank window fills: that of the window the launcher was asked from, else the key window's, else the main display (else the first listed).
    public static func displayForNewSpace(askedFrom: String?, key: String?, among displays: [TabWindowPlacement.Display]) -> TabWindowPlacement.Display? {
        for id in [askedFrom, key] {
            if let id, let found = displays.first(where: { $0.id == id }) { return found }
        }
        return displays.first(where: \.isMain) ?? displays.first
    }

    // MARK: Saved state

    /// What reading `sessions.json` comes to for the Spaces. No Spaces saved: one, "Space 1", which is current and holds every window. The current Space unknown or absent: the
    /// first. A window with no Space, or one that names an unknown Space: the current one, so nothing is hidden by surprise.
    public struct Resolved<W: Hashable> {
        public var spaces: [Space]
        public var current: UUID
        public var windowSpace: [W: UUID]
    }

    public static func resolve<W: Hashable>(spaces saved: [Space]?, current: UUID?, windows: [(id: W, space: UUID?)], newID: () -> UUID = UUID.init) -> Resolved<W> {
        var seen = Set<UUID>()
        var spaces = (saved ?? []).filter { seen.insert($0.id).inserted }
        if spaces.isEmpty { spaces = [Space(id: newID(), name: "Space 1")] }
        let now = current.flatMap { id in spaces.contains { $0.id == id } ? id : nil } ?? spaces[0].id
        var windowSpace: [W: UUID] = [:]
        for window in windows { windowSpace[window.id] = window.space.flatMap { id in spaces.contains { $0.id == id } ? id : nil } ?? now }
        return Resolved(spaces: spaces, current: now, windowSpace: windowSpace)
    }
}
