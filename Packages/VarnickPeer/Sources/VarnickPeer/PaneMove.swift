import Foundation

// The pure rules of moving a pane to another tab (option 01 of `panes-cant-leave-their-tab`), which `make check-move` covers: the picker's rows and refusals, where the pane lands
// and what the source is left with, the origin it takes, what is under a pane dragged out of its tab, which panes a Mac viewing a host's tabs finds moved, and what a viewing Mac
// asks a host to do (`PeerMoveAsk`). `LauncherModel.movePane` does the moving.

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

    /// Why the pane of `source` can't be moved at all, or nil: its tab can't take part, or its layout is locked (another machine controls it, or a move of it is on its way to its host).
    /// A pane of another machine's tab moves like any other, through that machine (slice 3), so its host is no reason; `machine` is the pane's machine, nil for this Mac.
    public static func refusal<ID: Hashable>(of source: TabFacts<ID>, pane: String, machine: String?) -> String? {
        if source.unavailable { return "This tab can't take part in a move right now: it is closing, or it isn't one to rearrange." }
        return source.lock
    }

    /// Why `pane` of `source` can't join the tab `target`, or nil: it can't be moved at all (`refusal(of:pane:machine:)`), the tab runs on another machine than the pane does (a pane joins
    /// only tabs of the machine it runs on; `machine` and `targetMachine` are the names, nil for this Mac), or the tab can't take a pane. The one reading the picker's choice, a drop and
    /// the drag's ghost share, so they can't disagree.
    public static func refusal<ID: Hashable>(of source: TabFacts<ID>, pane: String, machine: String?, joining target: TabFacts<ID>, targetMachine: String?) -> String? {
        if let reason = refusal(of: source, pane: pane, machine: machine) { return reason }
        guard target.host == source.host else {
            let home = machine ?? "this Mac"
            return "\(pane) runs on \(home): it can join only \(home)'s tabs. Drop it on a strip to give it a tab of its own."
        }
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

    /// Where `moved`, dropped at `place` into the `layout` of another machine's tab, is put: `sent` is what its host is told and `here` what shows on this Mac. Beside a here-only pane
    /// (`openers`' keys) is a place the host has no word for, so it is told the one that leaves `moved` nearest the drop, else beside that pane's opener. The drop shows here as made
    /// when a rebuild from the host's layout would leave it there, else as sent.
    public static func hostPlace(_ place: Place, of moved: String, into layout: PeerLayout, openers: [String: String]) -> (sent: Place, here: Place) {
        guard case .beside(let pane, let axis, let first) = place, let opener = openers[pane.lowercased()] else { return (place, place) }
        let moved = moved.lowercased()
        guard let listed = layout.pruned(keeping: Set(layout.panes.filter { openers[$0] == nil })),
              let made = layout.adding(moved, beside: pane.lowercased(), axis: axis, first: first),
              let dropped = made.pruned(keeping: Set(listed.panes + [moved])) else { return (place, place) }
        func hosted(_ named: Place) -> PeerLayout? { arrange(moved, from: .leaf(moved), into: listed, at: named)?.target }
        let other = axis == PeerLayout.sideBySide ? PeerLayout.stacked : PeerLayout.sideBySide
        let named = [axis, other].flatMap { side in
            [first, !first].flatMap { order in listed.panes.map { Place.beside($0, axis: side, first: order) } + [.band(axis: side, first: order)] }
        }
        let sent = named.first { hosted($0)?.sameArrangement(as: dropped) == true }
            ?? .beside(listed.panes.contains(opener) ? opener : listed.panes[listed.panes.count - 1], axis: axis, first: first)
        // Sides only: shown as made, this Mac sends the host its dividers once the move is there (`arrange`).
        let stays = hosted(sent)?.grafting(openers, from: made).sameArrangement(as: made) == true
        return (sent, stays ? place : sent)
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

// MARK: What a viewing Mac asks a host

/// What `movePane` asks of a host: the tab the pane joins (`into`; nil: a tab of its own) and where in it. The host works the layouts out from its own tabs, not the asker's.
public struct PeerMoveAsk: Codable, Equatable, Sendable {
    public var into: String?
    /// `beside`, `band` or `swap`.
    public var place: String?
    /// `beside` and `swap`: the pane of `into` the place is relative to.
    public var pane: String?
    /// `beside` and `band`: `sideBySide` or `stacked`, and whether the moved pane comes first.
    public var axis: String?
    public var first: Bool?

    public init(into: String?, place: PaneMove.Place?) {
        self.into = into?.lowercased()
        switch place {
        case nil: break
        case .beside(let pane, let axis, let first): (self.place, self.pane, self.axis, self.first) = ("beside", pane.lowercased(), axis, first)
        case .band(let axis, let first): (self.place, self.axis, self.first) = ("band", axis, first)
        case .swap(let with): (self.place, self.pane) = ("swap", with.lowercased())
        }
    }

    /// What the host does: a tab of its own for the pane, or the pane joining a tab at a place.
    public enum Plan: Equatable {
        case newTab
        case join(tab: String, place: PaneMove.Place)
    }

    /// The plan, nil when the ask names a place it can't read, or a tab with none (a host refuses it).
    public var plan: Plan? {
        guard let into else { return place == nil ? .newTab : nil }
        guard UUID(uuidString: into) != nil, let place else { return nil }
        func known(_ axis: String?) -> String? { axis == PeerLayout.sideBySide || axis == PeerLayout.stacked ? axis : nil }
        switch place {
        case "beside":
            guard let pane, UUID(uuidString: pane) != nil, let axis = known(axis) else { return nil }
            return .join(tab: into.lowercased(), place: .beside(pane, axis: axis, first: first ?? false))
        case "band":
            guard let axis = known(axis) else { return nil }
            return .join(tab: into.lowercased(), place: .band(axis: axis, first: first ?? false))
        case "swap":
            guard let pane, UUID(uuidString: pane) != nil else { return nil }
            return .join(tab: into.lowercased(), place: .swap(with: pane))
        default:
            return nil
        }
    }
}

extension PaneMove {
    /// Whether a pane found in the tab `tab` (holding `panes`) is where an ask would put it: in the tab it was to join, or alone in its tab. A request met twice answers as the first did; a
    /// pane that was alone for another reason answers the same, which is what was asked.
    public static func alreadyMoved(into: String?, now tab: String, panes: Int) -> Bool {
        if let into { return into.lowercased() == tab.lowercased() }
        return panes == 1
    }
}

// MARK: A headless host's records

extension PaneMove {
    /// What a headless host's record says that a move reads.
    public struct HostRecord: Equatable {
        public var id: String
        /// The tab it is in.
        public var tab: String
        public var origin: String?
        /// Not ended.
        public var open: Bool
        /// A run nobody opened, or a test's receiver: its tab takes no part in a move.
        public var apart: Bool

        public init(id: String, tab: String, origin: String?, open: Bool, apart: Bool = false) {
            self.id = id
            self.tab = tab
            self.origin = origin
            self.open = open
            self.apart = apart
        }
    }

    /// An open tab of a headless host and how it is laid out.
    public struct HostTab: Equatable {
        public var id: String
        public var layout: PeerLayout

        public init(id: String, layout: PeerLayout) {
            self.id = id
            self.layout = layout
        }
    }

    /// What a move left a headless host with.
    public struct Rehoming: Equatable {
        /// Every record, in the order it came, with the tab and origin it has now.
        public var records: [HostRecord]
        /// The source tab's layout after; nil when its last open pane left, and the tab is no tab.
        public var source: PeerLayout?
        /// The target tab, the new one's id when the pane got a tab of its own.
        public var target: HostTab
    }

    public enum Rehomed: Equatable {
        case done(Rehoming)
        /// The source or the target isn't an open tab.
        case noTab
        /// The pane isn't in the source tab.
        case noPane
        /// The layouts can't hold the move.
        case refused
        /// A tab it touches is a run nobody opened or a test's receiver.
        case apart
    }

    /// The move of `pane` out of `source` into another of the open `tabs` or a tab of its own (`newTab` is its id), over the host's `records`, worked out before anything is written. The pane
    /// takes the origin of the tab it joins. A tab left with no open pane is no tab, and its ended records go to the tab the pane joined (else Recent would list a tab that ended nothing, and
    /// Reopen start panes the user closed); a tab of its own leaves them in the source.
    public static func rehome(_ pane: String, from source: HostTab, plan: PeerMoveAsk.Plan, among tabs: [HostTab], records: [HostRecord], newTab: String) -> Rehomed {
        let pane = pane.lowercased(), sourceID = source.id.lowercased()
        let source = HostTab(id: sourceID, layout: source.layout.lowercased())
        guard source.layout.panes.contains(pane), records.contains(where: { $0.id == pane && $0.open }) else { return .noPane }
        var target: HostTab
        var left: PeerLayout?
        var traded: String?
        switch plan {
        case .newTab:
            guard source.layout.panes.count > 1 else { return .refused }
            target = HostTab(id: newTab, layout: .leaf(pane))
            left = source.layout.removing(pane)
        case .join(let into, let place):
            guard into.lowercased() != sourceID, let joined = tabs.first(where: { $0.id.lowercased() == into.lowercased() }) else { return .noTab }
            guard let arranged = arrange(pane, from: source.layout, into: joined.layout, at: place) else { return .refused }
            target = HostTab(id: joined.id.lowercased(), layout: arranged.target)
            left = arranged.source
            if case .swap(let with) = place { traded = with.lowercased() }
        }
        let touched = Set([sourceID, target.id])
        guard !records.contains(where: { $0.open && $0.apart && touched.contains($0.tab.lowercased()) }) else { return .apart }
        var records = records
        func origins(of ids: [String]) -> [String?] { ids.compactMap { id in records.first { $0.id == id } }.map(\.origin) }
        if case .join = plan {
            let others = target.layout.panes.filter { $0 != pane && $0 != traded }
            let wanted = origin(of: records.first { $0.id == pane }?.origin, joining: origins(of: others))
            var next: String?
            if let traded { next = origin(of: records.first { $0.id == traded }?.origin, joining: origins(of: (left?.panes ?? []).filter { $0 != traded })) }
            for index in records.indices {
                if records[index].id == pane { records[index].origin = wanted }
                if records[index].id == traded { records[index].origin = next }
            }
        }
        for index in records.indices {
            if records[index].id == pane { records[index].tab = target.id }
            else if records[index].id == traded { records[index].tab = sourceID }
            else if left == nil, !records[index].open, records[index].tab.lowercased() == sourceID { records[index].tab = target.id }
        }
        return .done(Rehoming(records: records, source: left, target: target))
    }
}

extension WindowRect {
    /// Whether the point is inside, edges included.
    func holds(_ point: (x: Double, y: Double)) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }
}
