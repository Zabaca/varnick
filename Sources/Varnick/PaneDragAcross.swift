import AppKit
import VarnickPeer

// A pane dragged by its grip past its tab's panes (option 01 of `panes-cant-leave-their-tab`, slice 2). Within the tab the drag is `PaneDrag`'s; once the pointer is elsewhere on the
// screen this reads it there each move, as a tab dragged out of its strip does (`TabDragOut.swift`): over another window's panes the zones of that tab's own overlay, over a tab in a
// strip that tab, over a strip's gaps a tab of its own, over no window a window of its own. The drop is `movePane`, the one place a pane changes tab (`PaneMoving.swift`), so the
// checks, the marks, the origin and the history are the picker's.

extension LauncherModel {
    // MARK: What is under the pointer

    /// The windows of the current Space that are up, front first, as the pointer finds them: each with its strip's tabs and its panes area on the screen. One that shows no tab is a target
    /// by its whole window (so a pane can still be dropped into it as a tab of its own), as it is for a tab.
    private func paneDropWindows() -> [(surface: TabSurface, facts: PaneMove.DropWindow<ObjectIdentifier>)] {
        let front = NSApp.orderedWindows
        func rank(_ window: NSWindow) -> Int { front.firstIndex(of: window) ?? Int.max }
        let up = currentSpaceWindows.compactMap { surface -> (surface: TabSurface, window: NSWindow)? in
            guard let window = surface.window, window.isVisible else { return nil }
            return (surface, window)
        }.sorted { rank($0.window) < rank($1.window) }
        return up.map { entry in
            let id = ObjectIdentifier(entry.surface), frame = WindowRect(entry.window.frame)
            guard showsTabs(on: entry.surface), let shown = entry.surface.shown else {
                return (entry.surface, PaneMove.DropWindow(id: id, frame: frame, strip: frame, tabs: [], panes: nil))
            }
            return (entry.surface, PaneMove.DropWindow(id: id, frame: frame, strip: entry.surface.strip.screenRect().map { WindowRect($0) },
                                                       tabs: entry.surface.strip.tabRects().map { (id: ObjectIdentifier($0.tab), rect: WindowRect($0.rect)) },
                                                       panes: shown.paneDrag.screenRect().map { WindowRect($0) }))
        }
    }

    /// A pane dragged by its grip, from `tab`, and the pointer is where it is: what a drop would do, drawn (the ghost, a strip's tab or gap, another tab's zones) and returned. `.own` is the
    /// pointer over the tab's own panes (or a card or the launcher over the view, which holds the rest back), which `PaneDrag` reads itself.
    func paneDragReach(_ moved: ClaudeSession, from tab: ClaudeTab) -> PaneReach {
        guard canDropTabsElsewhere, overlaySurface == nil else { return paneDragShows(.own, words: nil, over: nil, gap: nil, moved: moved) }
        let mouse = NSEvent.mouseLocation
        let windows = paneDropWindows()
        let surfaces = Dictionary(windows.map { ($0.facts.id, $0.surface) }, uniquingKeysWith: { first, _ in first })
        func target(_ id: ObjectIdentifier) -> ClaudeTab? { tabs.first { ObjectIdentifier($0) == id } }
        switch PaneMove.DropSpot.at((x: mouse.x, y: mouse.y), windows: windows.map(\.facts)) {
        case .panes(let window):
            guard let surface = surfaces[window], let over = surface.shown else { return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved) }
            if over === tab { return paneDragShows(.own, words: nil, over: nil, gap: nil, moved: moved) }
            if let reason = moveRefusal(of: moved, from: tab, into: over) { return paneDragShows(.refused(reason), words: reason, over: nil, gap: nil, moved: moved) }
            guard let area = over.paneDrag.screenRect() else { return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved) }
            // The zones of the tab the pointer is over, read in its own space (the area's top left, y down) exactly as within a tab, for a pane that is not in it.
            let reading = PaneDropZones.read(at: CGPoint(x: mouse.x - area.minX, y: area.maxY - mouse.y), area: over.paneDrag.area, frames: over.paneDrag.frames,
                                             dragged: moved.id, layout: tab.paneDrag.layout(of: over), from: tab.paneDrag.layout(of: tab))
            let place = reading.target.map(PaneDropZones.place(of:))
            let there = over.name ?? over.focused.label
            var words: String?
            if case .swap(let other)? = reading.target {
                words = "Swap with \(over.sessions.first { $0.id == other }?.label ?? "a pane") in \(there)"
            } else if reading.target != nil {
                words = "Into \(there) in \(describe(surface))"
            }
            return paneDragShows(.panes(over, reading, place), words: words, over: nil, gap: nil, moved: moved)
        case .tab(let window, let id):
            guard let surface = surfaces[window], let over = target(id), over !== tab else { return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved) }
            if let reason = moveRefusal(of: moved, from: tab, into: over) { return paneDragShows(.refused(reason), words: reason, over: nil, gap: nil, moved: moved) }
            return paneDragShows(.tab(over), words: "Into \(over.name ?? over.focused.label) in \(describe(surface))", over: over, gap: nil, moved: moved)
        case .strip(let window):
            guard let surface = surfaces[window] else { return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved) }
            if let reason = moveRefusal(of: moved, from: tab, into: nil) { return paneDragShows(.refused(reason), words: reason, over: nil, gap: nil, moved: moved) }
            // Where among the strip's tabs the pointer is, read in the strip's own space (its top left, y down) as a tab dragged within it is.
            let listed = surface.strip.tabs
            var among = listed.count
            if let area = surface.strip.screenRect() {
                among = tabDrag.gap(at: CGPoint(x: mouse.x - area.minX, y: area.maxY - mouse.y), in: listed, axis: .horizontal) ?? listed.count
            }
            // A one-pane tab over its own strip reorders, and does nothing at the gaps beside itself (`PaneMove.GapDrop`): no bar and no ghost there.
            let words: String
            switch PaneMove.GapDrop.at(gap: among, own: listed.firstIndex { $0 === tab }, panes: tab.sessions.count - tab.hereOnlyPanes.count) {
            case .nothing: return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved)
            case .reorder: words = "Reorder tabs in \(describe(surface))"
            case .newTab: words = "New tab in \(describe(surface))"
            }
            return paneDragShows(.strip(surface, gap: fullGap(among, among: listed)), words: words, over: nil,
                                 gap: TabDrag.PaneGap(strip: surface.strip, index: among), moved: moved)
        case .nowhere:
            return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved)
        case .newWindow:
            if let reason = moveRefusal(of: moved, from: tab, into: nil) { return paneDragShows(.refused(reason), words: reason, over: nil, gap: nil, moved: moved) }
            guard let wanted = TabWindowPlacement.dropped(at: (x: Double(mouse.x), y: Double(mouse.y)), among: Self.currentDisplays()) else {
                return paneDragShows(.nowhere, words: nil, over: nil, gap: nil, moved: moved)
            }
            let display = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }?.localizedName
            return paneDragShows(.window(wanted), words: display.map { "New window on " + $0 } ?? "New window here", over: nil, gap: nil, moved: moved)
        }
    }

    /// Draws what the pointer is over beyond the tab (the ghost, a strip's tab or gap) and passes `reach` on.
    private func paneDragShows(_ reach: PaneReach, words: String?, over: ClaudeTab?, gap: TabDrag.PaneGap?, moved: ClaudeSession) -> PaneReach {
        tabDrag.paneOver(tab: over, gap: gap, ghost: words.map { (moved.label, $0) }, near: NSEvent.mouseLocation)
        return reach
    }

    /// The drag no longer reaches anything beyond its tab: the ghost and the strips' marks go.
    func paneDragLeft() {
        tabDrag.paneOver(tab: nil, gap: nil, ghost: nil, near: .zero)
    }

    // MARK: The drop

    /// The grip was let go over `reach`, away from the pane's own panes: a refusal is said on the pane, a place is `movePane`'s. A turn later, once the gesture that ended has, so no view is
    /// torn down inside it (as a tab's drop).
    func paneDragLand(_ moved: ClaudeSession, from tab: ClaudeTab, over reach: PaneReach) {
        let target: MoveTarget
        switch reach {
        case .own, .nowhere:
            return
        case .refused(let reason):
            return moved.showRefusal(reason)
        case .panes(let over, _, let place):
            guard let place else { return }
            target = .place(over, place)
        case .tab(let over):
            target = .tab(over)
        case .strip(let surface, let gap):
            target = .newTabAt(surface, gap: gap)
        case .window(let wanted):
            target = .newWindowAt(wanted)
        }
        DispatchQueue.main.async { [weak self, weak tab, weak moved] in
            guard let self, let tab, let moved else { return }
            self.movePane(moved, from: tab, to: target, below: false)
        }
    }
}
