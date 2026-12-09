import Foundation

// The pure rules of tab windows (option 01 of `tabs-tied-to-one-window`, slice 1), so `make check-windows` can run them over made-up displays with no screen:
// where a window goes when its display is gone and back and where a new one opens, what a tab dropped at a point does, where the launcher's and the board's overlays go, which window and pane a focus key reaches, and which tabs a strip lists, where a new tab lands, which tab a window shows after one goes and whether a window is a new, empty one.

/// A rectangle in AppKit's screen space (the origin bottom left), kept apart from CoreGraphics so this package stays Foundation alone.
public struct WindowRect: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    func intersectionArea(_ other: WindowRect) -> Double {
        let w = min(maxX, other.maxX) - max(x, other.x)
        let h = min(maxY, other.maxY) - max(y, other.y)
        return w > 0 && h > 0 ? w * h : 0
    }
}

public enum TabWindowPlacement {
    /// A display as AppKit lists it: its UUID, the name macOS gives it, and the part of it windows may use (below the menu bar, beside the Dock).
    public struct Display: Equatable {
        public var id: String
        public var name: String
        public var visible: WindowRect
        /// The display that has the menu bar: the one a window falls back to.
        public var isMain: Bool

        public init(id: String, name: String, visible: WindowRect, isMain: Bool) {
            self.id = id
            self.name = name
            self.visible = visible
            self.isMain = isMain
        }
    }

    /// Where a window wants to be: a display, by its UUID with its name as the fallback, and a frame as shares of that display's visible area (so it
    /// survives a change of resolution). This is what is saved; the frame on screen is worked out from it (`place`).
    public struct Wanted: Codable, Equatable {
        public var displayID: String?
        public var displayName: String?
        /// How many displays had that name when this was saved: a name two identical monitors share tells neither (nil reads as one).
        public var nameCount: Int?
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(displayID: String?, displayName: String?, nameCount: Int? = nil, x: Double = 0, y: Double = 0, width: Double = 1, height: Double = 1) {
            self.displayID = displayID
            self.displayName = displayName
            self.nameCount = nameCount
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        /// A new window fills its display's visible area.
        public static func filling(_ display: Display, among displays: [Display]) -> Wanted {
            Wanted(displayID: display.id, displayName: display.name, nameCount: displays.filter { $0.name == display.name }.count)
        }
    }

    public struct Placement: Equatable {
        public var frame: WindowRect
        public var displayID: String
        /// False while the window waits on the main display for its own to come back.
        public var onHome: Bool
    }

    /// How far each window waiting on the main display is stepped down and right from the one before, in points.
    public static let step = 28.0
    /// The smallest a window is cut down to when its display's visible area is smaller than that.
    public static let smallest = WindowRect(x: 0, y: 0, width: 480, height: 260)

    /// The display a window's wish names: by UUID, else by name when exactly one display has it now and exactly one had it when the wish was saved (two
    /// identical monitors share a name, and the one left is then not known to be the one that went).
    public static func home(of wanted: Wanted, among displays: [Display]) -> Display? {
        if let id = wanted.displayID, let found = displays.first(where: { $0.id == id }) { return found }
        if let name = wanted.displayName, (wanted.nameCount ?? 1) == 1 {
            let named = displays.filter { $0.name == name }
            if named.count == 1 { return named[0] }
        }
        return nil
    }

    /// The frame a wish comes to. On its own display, exactly its shares of the visible area. Without it, the same shares of the main display, cut down to
    /// fit and stepped down and right by `step` points for each window already waiting there (`stepped`), so the windows that came from one
    /// display don't lie exactly on each other. Nil with no display at all.
    public static func place(_ wanted: Wanted, among displays: [Display], stepped: Int = 0) -> Placement? {
        let home = Self.home(of: wanted, among: displays)
        guard let display = home ?? displays.first(where: \.isMain) ?? displays.first else { return nil }
        let area = display.visible
        var width = min(max(wanted.width, 0) * area.width, area.width)
        var height = min(max(wanted.height, 0) * area.height, area.height)
        width = max(width, min(smallest.width, area.width))
        height = max(height, min(smallest.height, area.height))
        var x = area.x + wanted.x * area.width
        var y = area.y + wanted.y * area.height
        if home == nil {
            x += step * Double(stepped)
            y -= step * Double(stepped)
        }
        x = min(max(x, area.x), area.maxX - width)
        y = min(max(y, area.y), area.maxY - height)
        return Placement(frame: WindowRect(x: x, y: y, width: width, height: height), displayID: display.id, onHome: home != nil)
    }

    /// The display a new window opens on, for ⌘⇧N and for the move picker's preselected "New window on": the first display (in the order AppKit lists them) other than `current`, the one
    /// the person is on, so a second display is used rather than a window stacked on the first; the first when that is the only one (or `current` is unknown).
    public static func displayForNewWindow(avoiding current: String?, among displays: [Display]) -> Display? {
        displays.first { $0.id != current } ?? displays.first
    }

    /// The wish a frame on screen is, on the display it overlaps most (the nearest to the main display's when it overlaps none).
    public static func wanted(for frame: WindowRect, among displays: [Display]) -> Wanted? {
        let best = displays.max { $0.visible.intersectionArea(frame) < $1.visible.intersectionArea(frame) }
        guard let display = best, display.visible.width > 0, display.visible.height > 0 else { return nil }
        let area = display.visible
        return Wanted(displayID: display.id, displayName: display.name, nameCount: displays.filter { $0.name == display.name }.count, x: (frame.x - area.x) / area.width, y: (frame.y - area.y) / area.height,
                      width: frame.width / area.width, height: frame.height / area.height)
    }
}

/// Where a tab dragged out of a strip goes when it is let go.
public enum TabDrop<ID: Equatable>: Equatable {
    /// Over the window it was dragged from (its strip or any part of it): the drag reorders as it always did.
    case ownStrip
    /// Over another window's strip, or the panel's: the tab moves there.
    case strip(ID)
    /// Over no strip: the tab gets a window of its own where it was let go.
    case newWindow

    /// What a drop at `point` (AppKit's screen space) does. `strips` are the strips on screen, front window first, each with its rectangle; `own` is the one the drag began in, and
    /// `ownWindow` its window's frame. A pointer that drifts off a strip but stays in its window is still a reorder (a single display has nowhere else to go, and a wrapped strip is tall);
    /// a new window is made only once it leaves the window, and a drop over another strip moves the tab there, even where it overlaps the window.
    public static func at(_ point: (x: Double, y: Double), strips: [(id: ID, rect: WindowRect)], own: ID, ownWindow: WindowRect) -> TabDrop {
        func over(_ r: WindowRect) -> Bool { point.x >= r.x && point.x <= r.maxX && point.y >= r.y && point.y <= r.maxY }
        if let mine = strips.first(where: { $0.id == own }), over(mine.rect) { return .ownStrip }
        if let other = strips.first(where: { $0.id != own && over($0.rect) }) { return .strip(other.id) }
        return over(ownWindow) ? .ownStrip : .newWindow
    }
}

extension TabWindowPlacement {
    /// The size a window made by a drop starts at: 900 by 640, or four fifths of the display's visible area when that is less.
    public static func droppedSize(on display: Display) -> (width: Double, height: Double) {
        let w = max(min(900, display.visible.width * 0.8), min(smallest.width, display.visible.width))
        let h = max(min(640, display.visible.height * 0.8), min(smallest.height, display.visible.height))
        return (w, h)
    }

    /// The wish for a window made where a tab was let go at `point` (AppKit's screen space): on the display under the point, else the nearest, the pointer over the
    /// middle of the window's top edge a little inside it, as a window pulled out by its header sits, and the whole of it kept on that display's visible area.
    public static func dropped(at point: (x: Double, y: Double), among displays: [Display]) -> Wanted? {
        func distance(_ d: Display) -> Double {
            let dx = max(d.visible.x - point.x, 0, point.x - d.visible.maxX)
            let dy = max(d.visible.y - point.y, 0, point.y - d.visible.maxY)
            return (dx * dx + dy * dy).squareRoot()
        }
        guard let display = displays.min(by: { distance($0) < distance($1) }) else { return nil }
        let size = droppedSize(on: display)
        let area = display.visible
        let x = min(max(point.x - size.width / 2, area.x), area.maxX - size.width)
        let y = min(max(point.y + 18 - size.height, area.y), area.maxY - size.height)
        return wanted(for: WindowRect(x: x, y: y, width: size.width, height: size.height), among: displays)
    }
}

/// Where the launcher, brought up by ⌘N over the window it was asked in (an overlay), goes on the display.
public enum SearchOverlay {
    /// The top-left corner (AppKit's screen space; `top` is the window's top edge): its middle across the window's, the search field's middle at the window's middle, moved so that
    /// `reserve` (the most height it takes) lies inside `visible`. The top stays where this puts it as the list changes, so the field does not move while the person types.
    public static func topLeft(over surface: WindowRect, width: Double, field: Double, reserve: Double, within visible: WindowRect) -> (x: Double, top: Double) {
        var x = surface.x + (surface.width - width) / 2
        x = min(max(x, visible.x), max(visible.maxX - width, visible.x))
        var top = surface.y + surface.height / 2 + field / 2
        top = max(top, visible.y + reserve)
        top = min(top, visible.maxY)
        return (x, top)
    }

    /// The height the window takes: what the list wants, but not past the display's bottom edge (the rows beyond are cut off, and the list has no scroll to reach them).
    public static func height(wanted: Double, top: Double, within visible: WindowRect) -> Double {
        max(min(wanted, top - visible.y), 0)
    }
}

/// Where the session board's overlay goes (⌘⇧B).
public enum BoardOverlay {
    /// The frame over `window`: `size` centred on the window's middle, cut down to the display's visible area when that is smaller, and moved to lie inside it.
    public static func frame(over window: WindowRect, size: (width: Double, height: Double), within visible: WindowRect) -> WindowRect {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        var x = window.x + (window.width - width) / 2
        var y = window.y + (window.height - height) / 2
        x = min(max(x, visible.x), visible.maxX - width)
        y = min(max(y, visible.y), visible.maxY - height)
        return WindowRect(x: x, y: y, width: width, height: height)
    }
}

/// ⌘1 to ⌘9 on the strip of one window.
public enum TabNumber {
    /// The index in a strip of `count` tabs of the tab ⌘`number` shows: the nth for 1 to 8, the last for 9 (as browsers do, whatever the count), nil when there is no such tab (a
    /// number past the count, an empty strip, or a number outside 1 to 9), and then the key is not taken.
    public static func index(of number: Int, count: Int) -> Int? {
        switch number {
        case 1...8: number <= count ? number - 1 : nil
        case 9: count > 0 ? count - 1 : nil
        default: nil
        }
    }
}

/// Moving the keyboard between the windows of the Space: the next window in the order they are cycled (⌘` and ⌘⇧`), and the window and pane a pane-focus key reaches
/// when the window has no pane that way.
public enum WindowFocus {
    public enum Direction: Equatable, CaseIterable { case left, right, up, down }

    /// The window the keyboard goes to `by` places on from `from` in `order`, wrapping; nil when there is no other window. A `from` not in the order is taken as before the first
    /// (forward) or after the last (backward).
    public static func cycle<ID: Equatable>(from: ID, by step: Int, in order: [ID]) -> ID? {
        guard order.count > 1 else { return nil }
        guard let at = order.firstIndex(of: from) else { return step < 0 ? order.last : order.first }
        let next = order[((at + step) % order.count + order.count) % order.count]
        return next == from ? nil : next
    }

    /// The nearest window in `direction` from `from` (AppKit's screen space, y up, across displays): one wholly past `from`'s edge that way, so a window overlapping it on the
    /// axis of travel is in no direction from it. Overlapping `from` on the other axis wins, then the smaller gap, then the smaller offset between the middles. nil when none.
    public static func window<ID: Equatable>(from: ID, _ direction: Direction, among windows: [(id: ID, frame: WindowRect)]) -> ID? {
        guard let origin = windows.first(where: { $0.id == from })?.frame else { return nil }
        func midX(_ r: WindowRect) -> Double { r.x + r.width / 2 }
        func midY(_ r: WindowRect) -> Double { r.y + r.height / 2 }
        func gap(_ a0: Double, _ a1: Double, _ b0: Double, _ b1: Double) -> Double { max(b0 - a1, a0 - b1, 0) }
        var best: (id: ID, key: (Int, Double, Double))?
        for other in windows where other.id != from {
            let f = other.frame
            let key: (Int, Double, Double)
            switch direction {
            case .right where f.x >= origin.maxX:
                key = (gap(origin.y, origin.maxY, f.y, f.maxY) > 0 ? 1 : 0, f.x - origin.maxX, abs(midY(f) - midY(origin)))
            case .left where f.maxX <= origin.x:
                key = (gap(origin.y, origin.maxY, f.y, f.maxY) > 0 ? 1 : 0, origin.x - f.maxX, abs(midY(f) - midY(origin)))
            case .up where f.y >= origin.maxY:
                key = (gap(origin.x, origin.maxX, f.x, f.maxX) > 0 ? 1 : 0, f.y - origin.maxY, abs(midX(f) - midX(origin)))
            case .down where f.maxY <= origin.y:
                key = (gap(origin.x, origin.maxX, f.x, f.maxX) > 0 ? 1 : 0, origin.y - f.maxY, abs(midX(f) - midX(origin)))
            default:
                continue
            }
            if let current = best, current.key <= key { continue }
            best = (other.id, key)
        }
        return best?.id
    }

    /// What `pane(entering:near:in:panes:)` is given as `along`: the middle, in screen coordinates on the axis across `direction`, of the pane `left` (a unit rectangle, y down) of the window
    /// `frame` the key leaves, or of the whole window when it shows no pane (an empty window, the panel on its search or Settings).
    public static func along(_ direction: Direction, leaving frame: WindowRect, pane left: WindowRect?) -> Double {
        let rect = left ?? WindowRect(x: 0, y: 0, width: 1, height: 1)
        switch direction {
        case .left, .right: return frame.maxY - (rect.y + rect.height / 2) * frame.height
        case .up, .down: return frame.x + (rect.x + rect.width / 2) * frame.width
        }
    }

    /// The pane a key moving `direction` lands on in the window it enters: of the panes along its facing edge, the one whose middle is nearest `along`, the middle of the pane left
    /// in screen coordinates on the other axis. `panes` are unit-square rectangles, y down as `PaneNode.leafRects`, standing for the whole window. Ties go to the first.
    public static func pane<ID>(entering direction: Direction, near along: Double, in frame: WindowRect, panes: [(id: ID, rect: WindowRect)]) -> ID? {
        let eps = 0.0001
        let edge = panes.filter { pane in
            switch direction {
            case .right: pane.rect.x < eps
            case .left: pane.rect.maxX > 1 - eps
            case .down: pane.rect.y < eps
            case .up: pane.rect.maxY > 1 - eps
            }
        }
        func offset(_ rect: WindowRect) -> Double {
            switch direction {
            case .left, .right: abs(frame.maxY - (rect.y + rect.height / 2) * frame.height - along)
            case .up, .down: abs(frame.x + (rect.x + rect.width / 2) * frame.width - along)
            }
        }
        var best: (id: ID, offset: Double)?
        for pane in edge {
            let o = offset(pane.rect)
            if let current = best, current.offset <= o { continue }
            best = (pane.id, o)
        }
        return best?.id
    }
}

/// Which tabs a window lists, and where a new tab lands.
public enum WindowTabs {
    /// The tabs a strip lists, in the one order of all the tabs: those of window `window`, or the panel's when it is nil. A tab whose window is not among
    /// `windows` (a saved window that is gone, or an older file's) is the panel's.
    public static func listed<ID>(_ tabs: [(id: ID, window: UUID?)], in window: UUID?, windows: Set<UUID>) -> [ID] {
        tabs.filter { owner(of: $0.window, windows: windows) == window }.map(\.id)
    }

    /// The window a tab is in: the one it names when that window exists, else nil: no window (a tab an older file left in the panel, or a run nobody has opened).
    public static func owner(of window: UUID?, windows: Set<UUID>) -> UUID? {
        guard let window, windows.contains(window) else { return nil }
        return window
    }

    /// Where a tab lands when it is moved to a window that exists: `wanted` while that window exists, else nil. A new tab goes through `Stage.landing`, which never leaves one in no window.
    public static func landing(_ wanted: UUID?, windows: Set<UUID>) -> UUID? { owner(of: wanted, windows: windows) }

    /// Whether a window is still the empty one ⌘⇧N made for the launcher: made new and holding no tab yet. It is not saved, and it is closed when the launcher goes without a tab put in it.
    /// A window that ever held a tab is an ordinary window, empty or not.
    public static func isPendingNew(made isNew: Bool, tabs: Int) -> Bool { isNew && tabs == 0 }

    /// The tab a window shows once the tab at `index` of its listing is gone: the one that takes its place, else the last, else none.
    public static func shown<ID>(afterRemoving index: Int, from listing: [ID]) -> ID? {
        var rest = listing
        guard rest.indices.contains(index) else { return rest.last }
        rest.remove(at: index)
        return rest.isEmpty ? nil : rest[min(index, rest.count - 1)]
    }
}
