import Foundation

// The pure rules of moving a pane to another tab (option 01 of `panes-cant-leave-their-tab`), which `make check-move` covers: the picker's rows and refusals, where the pane lands
// and what the source is left with, the origin it takes, what is under a pane dragged out of its tab, and which panes a Mac viewing a host's tabs finds moved.
// `LauncherModel.movePane` does the moving.

public enum PaneMove {
    // MARK: What the picker lists

    /// What the picker needs to know of a tab.
    public struct TabFacts<ID: Hashable> {
        public var id: ID
        /// The window it is in (a tab window's id); nil is the panel.
        public var window: UUID?
        public var panes: Int
        /// The machine its panes run on; nil is this Mac.
        public var host: String?
        /// Why its layout can't change (another machine controls it), when it can't.
        public var lock: String?
        /// A tab no move touches: one that is closing, a run nobody opened, the voice session's.
        public var unavailable: Bool

        public init(id: ID, window: UUID?, panes: Int, host: String?, lock: String?, unavailable: Bool) {
            self.id = id
            self.window = window
            self.panes = panes
            self.host = host
            self.lock = lock
            self.unavailable = unavailable
        }
    }

    /// Where a pane can be moved to.
    public enum Target<ID: Hashable>: Equatable {
        case tab(ID)
        /// A tab of its own in a window (nil: the panel's strip).
        case newTab(in: UUID?)
        /// A tab of its own in a new window on the display with this id.
        case newWindow(display: String)
    }

    public struct Row<ID: Hashable>: Equatable {
        public var target: Target<ID>
        /// Why choosing it does nothing: another machine controls the tab. The picker shows it as the row's detail.
        public var refusal: String?

        public init(_ target: Target<ID>, refusal: String? = nil) {
            self.target = target
            self.refusal = refusal
        }
    }

    /// The picker's rows for the pane of tab `source`, in order: every other tab of the machine the pane runs on (the key window's first, then the windows in `windows`, the panel
    /// being nil), a new tab in each window in that order, a new window on each display. A tab that can't be touched is left out; one another machine controls is listed with its
    /// reason. A tab holding only this pane is not offered a new tab where it is already, which moves nothing.
    public static func rows<ID: Hashable>(moving source: ID, tabs: [TabFacts<ID>], windows: [UUID?], keyWindow: UUID?, displays: [String]) -> [Row<ID>] {
        guard let from = tabs.first(where: { $0.id == source }) else { return [] }
        let order = windows.contains(keyWindow) ? [keyWindow] + windows.filter { $0 != keyWindow } : windows
        var rows: [Row<ID>] = []
        for window in order {
            for tab in tabs where tab.id != source && tab.window == window && !tab.unavailable && tab.host == from.host {
                rows.append(Row(.tab(tab.id), refusal: tab.lock))
            }
        }
        for window in order where !(from.panes == 1 && from.window == window) { rows.append(Row(.newTab(in: window))) }
        for display in displays { rows.append(Row(.newWindow(display: display))) }
        return rows
    }

    /// Why the pane of `source` can't be moved at all, or nil. A pane of another machine's tab can't be (slice 3), and the sentence says which way is open; `machine` is that Mac's name.
    public static func refusal<ID: Hashable>(of source: TabFacts<ID>, pane: String, machine: String?) -> String? {
        if source.unavailable { return "This tab can't take part in a move right now: it is closing, or it isn't one to rearrange." }
        if source.host != nil {
            return "\(pane) runs on \(machine ?? "another machine"): its panes can't be moved to another tab yet. Move tab moves the whole tab."
        }
        return source.lock
    }

    /// Why `pane` of `source` can't join the tab `target`, or nil: it can't be moved at all (`refusal(of:pane:machine:)`), the tab runs on another machine (a pane joins only tabs of
    /// the machine it runs on), or the tab can't take a pane. The one reading the picker's choice, a drop and the drag's ghost share, so they can't disagree.
    public static func refusal<ID: Hashable>(of source: TabFacts<ID>, pane: String, machine: String?, joining target: TabFacts<ID>, targetMachine: String?) -> String? {
        if let reason = refusal(of: source, pane: pane, machine: machine) { return reason }
        guard target.host == source.host else { return "\(pane) runs on this Mac: it can join only this Mac's tabs. Drop it on a strip to give it a tab of its own." }
        return refusal(of: target, pane: pane, machine: targetMachine)
    }

    // MARK: Where the pane lands

    /// Where the pane goes in the target tab's layout.
    public enum Place: Equatable {
        /// A side of one of its panes: the pane is split at half along `axis`, the moved one first or second.
        case beside(String, axis: String, first: Bool)
        /// Along a whole side of the tab, at half of it.
        case band(axis: String, first: Bool)
        /// In place of one of its panes, which goes in the moved pane's place in its tab.
        case swap(with: String)

        /// The picker's place: beside the target tab's focused pane, side by side (↩) or below it (⇧↩), the moved pane second, as `pane_open` places one.
        public static func besideFocused(_ pane: String, below: Bool) -> Place {
            .beside(pane, axis: below ? PeerLayout.stacked : PeerLayout.sideBySide, first: false)
        }
    }

    /// Both tabs' layouts after a move. A nil `source` is a tab left with no pane, which closes.
    public struct Arrangement: Equatable {
        public var source: PeerLayout?
        public var target: PeerLayout
    }

    /// The layouts after `moved` leaves `source` for `target` at `place`; nil when the move can't be made (the pane isn't in the source or already is in the target, the place names
    /// a pane that isn't in the target). Every split not on the path keeps its size, and the source closes up as a closed pane does. Ids compare without case and come back lowercase.
    public static func arrange(_ moved: String, from source: PeerLayout, into target: PeerLayout, at place: Place) -> Arrangement? {
        let moved = moved.lowercased(), source = source.lowercased(), target = target.lowercased()
        guard source.panes.contains(moved), !target.panes.contains(moved) else { return nil }
        switch place {
        case .beside(let pane, let axis, let first):
            return target.adding(moved, beside: pane.lowercased(), axis: axis, first: first).map { Arrangement(source: source.removing(moved), target: $0) }
        case .band(let axis, let first):
            return target.adding(moved, alongAxis: axis, first: first).map { Arrangement(source: source.removing(moved), target: $0) }
        case .swap(let with):
            let other = with.lowercased()
            guard target.panes.contains(other), !source.panes.contains(other) else { return nil }
            return Arrangement(source: source.swapping(moved, other), target: target.swapping(other, moved))
        }
    }

    // MARK: What a pane dragged out of its tab is over

    /// A window a dragged pane can be let go over, as the pointer finds it (AppKit's screen space, the origin bottom left).
    public struct DropWindow<ID: Hashable> {
        public var id: ID
        public var frame: WindowRect
        /// Where its strip's tabs are, or the whole window for one that shows no tab (so a pane can still be dropped into it as a tab of its own).
        public var strip: WindowRect?
        /// The tabs the strip shows, each by its own rectangle.
        public var tabs: [(id: ID, rect: WindowRect)]
        /// The panes area of the tab it shows.
        public var panes: WindowRect?

        public init(id: ID, frame: WindowRect, strip: WindowRect?, tabs: [(id: ID, rect: WindowRect)], panes: WindowRect?) {
            self.id = id
            self.frame = frame
            self.strip = strip
            self.tabs = tabs
            self.panes = panes
        }
    }

    /// What is under the pointer while a pane is dragged.
    public enum DropSpot<ID: Hashable>: Equatable {
        /// A window's panes area: that tab's zones decide (the dragged pane's own tab is the drag within it).
        case panes(window: ID)
        /// A tab in a strip: the pane joins it beside its focused pane.
        case tab(window: ID, tab: ID)
        /// A strip between or after its tabs: a tab of its own there.
        case strip(window: ID)
        /// Part of a window that takes nothing (its header, its file tree).
        case nowhere
        /// Over no window of the Space: a window of its own where it is let go.
        case newWindow

        /// What `point` is over. `windows` are those of the Space that are up, front first: the first that holds the point decides, so a window over another's strip takes the drop, and
        /// inside it a tab comes before the strip's gaps, and those before the panes.
        public static func at(_ point: (x: Double, y: Double), windows: [DropWindow<ID>]) -> DropSpot {
            guard let window = windows.first(where: { $0.frame.holds(point) }) else { return .newWindow }
            if let tab = window.tabs.first(where: { $0.rect.holds(point) }) { return .tab(window: window.id, tab: tab.id) }
            if let strip = window.strip, strip.holds(point) { return .strip(window: window.id) }
            if let panes = window.panes, panes.holds(point) { return .panes(window: window.id) }
            return .nowhere
        }
    }

    /// What a pane let go over a gap of a strip does.
    public enum GapDrop: Equatable {
        /// The pane becomes a tab of its own there.
        case newTab
        /// The pane is its tab's only one, and that tab is in this strip: the tab moves to the gap, a reorder.
        case reorder
        /// The gap lies beside that tab: it would stay where it is.
        case nothing

        /// `gap` counts among the strip's tabs (0 is before the first); `own` is the dragged pane's tab's place among them, nil when it is not in this strip; `panes` is how many it holds.
        public static func at(gap: Int, own: Int?, panes: Int) -> GapDrop {
            guard panes == 1, let own else { return .newTab }
            return gap == own || gap == own + 1 ? .nothing : .reorder
        }
    }

    // MARK: Origin

    /// The origin the moved pane takes: its new tab's, which is that of its first Claude or terminal pane (`origins`, in layout order, as `pane_open` reads it), so a tab made for
    /// another machine still ends whole when that machine closes it. A tab with no such pane has none to give, and the pane keeps its own.
    public static func origin(of moved: String?, joining origins: [String?]) -> String? {
        origins.isEmpty ? moved : origins[0]
    }

    /// Whether the session's zmx label (`varnick-origin`) needs writing for the pane to go from `old` to `new`.
    public static func relabels(from old: String?, to new: String?) -> Bool {
        old?.lowercased() != new?.lowercased()
    }

    // MARK: A Mac viewing a host's tabs

    /// A pane a viewing Mac holds in one tab that the host now lists in another.
    public struct HostMove: Equatable {
        public var pane: String
        public var from: String
        public var to: String

        public init(pane: String, from: String, to: String) {
            self.pane = pane
            self.from = from
            self.to = to
        }
    }

    /// The panes the host has moved between its tabs. `open` is each tab here that is made of the host's listing (never one still waiting for its id, which the host has not listed
    /// yet), with its Claude and terminal panes, the ones a listing doesn't close by itself; `listed` is what the host lists now, each tab with every pane and whether it runs.
    /// A pane has moved when its own tab's listing lacks it and another tab lists it running: one the host lists nowhere, or not running (a session being resumed), has not. A tab
    /// the host no longer lists is one whose panes all left, or ended.
    public static func hostMoves(open: [(tab: String, panes: [String])], listed: [(tab: String, panes: [(id: String, running: Bool)])]) -> [HostMove] {
        var found: [HostMove] = []
        for tab in open {
            let own = Set(listed.first { $0.tab.lowercased() == tab.tab.lowercased() }?.panes.map { $0.id.lowercased() } ?? [])
            for pane in tab.panes where !own.contains(pane.lowercased()) {
                guard let other = listed.first(where: { $0.tab.lowercased() != tab.tab.lowercased() && $0.panes.contains { $0.id.lowercased() == pane.lowercased() && $0.running } }) else { continue }
                found.append(HostMove(pane: pane, from: tab.tab, to: other.tab))
            }
        }
        return found
    }

    /// The tabs `moves` leave with nothing, decided once every arrival is counted: a tab that gives a pane and takes one is not empty. `others` is the panes of the tab that no
    /// listing closes by itself (pages, files) and never move.
    public static func hostEmptied(open: [(tab: String, panes: [String], others: Int)], moves: [HostMove]) -> [String] {
        open.compactMap { tab in
            let leaving = moves.filter { $0.from.lowercased() == tab.tab.lowercased() }
            let arriving = moves.filter { $0.to.lowercased() == tab.tab.lowercased() }
            guard !leaving.isEmpty else { return nil }
            let staying = tab.panes.filter { pane in !leaving.contains { $0.pane.lowercased() == pane.lowercased() } }
            return staying.count + tab.others + arriving.count == 0 ? tab.tab : nil
        }
    }
}

extension WindowRect {
    /// Whether the point is inside, edges included.
    func holds(_ point: (x: Double, y: Double)) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }
}
