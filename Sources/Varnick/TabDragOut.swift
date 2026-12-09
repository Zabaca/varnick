import AppKit
import Carbon
import SwiftUI
import VarnickPeer

// Dragging a tab out of its strip (option 01 of `tabs-tied-to-one-window`, slice 1). The strip's own drag (`TabDrag`, reordering) goes on to read the pointer when it leaves the
// strip: let go over another window's strip the tab moves there, let go over no strip and outside its own window it gets a window of its own where it was let go. Both are `move(_:to:)`, as the move
// picker's choices are. What a drop does is shown by a small ghost that follows the pointer (`TabDragGhost`), a window of its own because the pointer leaves the window.

/// What follows the pointer while a tab is dragged away from its strip: the tab's name and what a drop would do. It takes no events and never the keyboard.
@MainActor
final class TabDragGhost {
    private final class Words: ObservableObject {
        @Published var title = ""
        @Published var hint = ""
    }

    private struct Label: View {
        @ObservedObject var words: Words

        var body: some View {
            VStack(alignment: .leading, spacing: 1) {
                Text(words.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(words.hint).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(width: TabDragGhost.size.width, height: TabDragGhost.size.height, alignment: .leading)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.dividerLit.opacity(0.8), lineWidth: 1))
        }
    }

    static let size = CGSize(width: 250, height: 40)
    private let words = Words()
    private var window: NSPanel?

    /// Shown beside `mouse` (AppKit's screen space), on the display it is on.
    func show(title: String, hint: String, near mouse: NSPoint) {
        if words.title != title { words.title = title }
        if words.hint != hint { words.hint = hint }
        let window = self.window ?? makeWindow()
        let bounds = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }?.frame ?? .zero
        var origin = NSPoint(x: mouse.x + 16, y: mouse.y - 16 - Self.size.height)
        if bounds != .zero {
            if origin.x + Self.size.width > bounds.maxX { origin.x = mouse.x - 16 - Self.size.width }
            if origin.y < bounds.minY { origin.y = mouse.y + 16 }
        }
        window.setFrameOrigin(origin)
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() { window?.orderOut(nil) }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: Label(words: words))
        host.sizingOptions = []
        panel.contentView = host
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        // Over the panel, the cards and the overlay.
        panel.level = SearchOverlayWindow.overlayLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        window = panel
        return panel
    }
}

extension LauncherModel {
    /// A tab dragged out of a strip goes elsewhere only while nothing is over the view: not a picker, nor the Restart or Quit card.
    private var canDropTabsElsewhere: Bool { pendingSplit == nil && pendingMove == nil && !askingQuit && !askingRestart }

    /// Where a strip is on screen, in AppKit's screen space: a surface that shows tabs, by its strip; one that doesn't (an empty tab window, the panel showing the search or the
    /// board), by the whole window, so a tab can still be dropped into it.
    private func dropRect(of surface: TabSurface, in window: NSWindow) -> CGRect? {
        guard showsTabs(on: surface) else { return window.frame }
        return surface.strip.screenRect()
    }

    /// What letting go at `mouse` would do, for a tab dragged from `from`'s strip. Front window first, so a window over another's strip takes the drop.
    private func dropTarget(from: TabSurface, at mouse: NSPoint) -> TabDrop<ObjectIdentifier> {
        guard canDropTabsElsewhere else { return .ownStrip }
        // The panel's window is not its surface's (`TabSurface.window` is a tab window's), and a window's own is found by its surface: each in front-to-back order.
        let panelWindow = NSApp.windows.first { $0 is LauncherPanel }
        let front = NSApp.orderedWindows
        func rank(_ window: NSWindow) -> Int { front.firstIndex(of: window) ?? Int.max }
        let up = surfaces.compactMap { surface -> (surface: TabSurface, window: NSWindow)? in
            guard let window = surface.isPanel ? panelWindow : surface.window, window.isVisible else { return nil }
            return (surface, window)
        }.sorted { rank($0.window) < rank($1.window) }
        let areas = up.compactMap { entry in dropRect(of: entry.surface, in: entry.window).map { (surface: entry.surface, rect: $0) } }
        // Its own strip not found (no view in a window): nothing to leave, so nothing to do.
        guard areas.contains(where: { $0.surface === from }), let own = up.first(where: { $0.surface === from }) else { return .ownStrip }
        return TabDrop.at((x: Double(mouse.x), y: Double(mouse.y)), strips: areas.map { (id: ObjectIdentifier($0.surface), rect: WindowRect($0.rect)) },
                          own: ObjectIdentifier(from), ownWindow: WindowRect(own.window.frame))
    }

    private func describe(_ surface: TabSurface) -> String {
        surface.isPanel ? "the panel" : "the window on " + (surface.window?.screen?.localizedName ?? "another display")
    }

    /// The tab is being dragged and the pointer is where it is: the ghost says what a drop would do, and a strip it would go into is outlined. `.ownStrip` is a reorder,
    /// which the strip's own drag draws.
    func tabDragMoved(_ tab: ClaudeTab, from: TabSurface) -> TabDrop<ObjectIdentifier> {
        let mouse = NSEvent.mouseLocation
        let drop = dropTarget(from: from, at: mouse)
        let name = tab.name ?? tab.focused.label
        switch drop {
        case .ownStrip:
            tabDrag.point(at: nil, ghost: nil, near: mouse)
        case .strip(let id):
            let target = surfaces.first { ObjectIdentifier($0) == id } ?? panelSurface
            tabDrag.point(at: showsTabs(on: target) ? target.strip : nil, ghost: (name, "Move into " + describe(target)), near: mouse)
        case .newWindow:
            let display = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }?.localizedName
            tabDrag.point(at: nil, ghost: (name, display.map { "New window on " + $0 } ?? "New window here"), near: mouse)
        }
        return drop
    }

    /// The drag ended with the tab let go: false when that is a reorder (or nothing), true when it moves the tab into another window or into a window of its own, which
    /// happens a turn later, once the gesture that called this has ended. Nothing ends: it is `move(_:to:)`, as the move picker's.
    func dropTab(_ tab: ClaudeTab, from: TabSurface) -> Bool {
        let mouse = NSEvent.mouseLocation
        switch dropTarget(from: from, at: mouse) {
        case .ownStrip:
            return false
        case .strip(let id):
            guard let target = surfaces.first(where: { ObjectIdentifier($0) == id }), target !== from else { return false }
            DispatchQueue.main.async { [weak self] in self?.move(tab, to: target) }
        case .newWindow:
            guard let wanted = TabWindowPlacement.dropped(at: (x: Double(mouse.x), y: Double(mouse.y)), among: Self.currentDisplays()) else { return false }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.move(tab, to: self.openWindow(wanted: wanted))
            }
        }
        return true
    }

    /// Esc while a tab is being dragged: the drag goes on to its end and drops nothing. False when there is no drag to cancel.
    func cancelTabDrag(_ event: NSEvent) -> Bool {
        guard Int(event.keyCode) == kVK_Escape, event.modifierFlags.intersection(KeyCombo.relevant).isEmpty, tabDrag.isActive else { return false }
        tabDrag.cancel()
        return true
    }
}
